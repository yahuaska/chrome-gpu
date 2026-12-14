// legacy_metal_shim: lets Chrome's ANGLE Metal backend start on pre-Mac2 GPUs (OCLP).
// Only in the GPU process:
//   1. IORegistryEntryCreateCFProperty("model") -> $LMS_MODEL (default MacBookPro13,3),
//      to get past ANGLE's model-based Metal gate;
//   2. -[MTLDevice supportsFamily:MTLGPUFamilyMac2] -> YES.
// Log: $LMS_LOG (optional).
#import <Metal/Metal.h>
#import <objc/runtime.h>
#include <IOKit/IOKitLib.h>
#include <crt_externs.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

#define DYLD_INTERPOSE(_r, _o) \
  __attribute__((used)) static struct { const void *r; const void *o; } _interpose_##_o \
  __attribute__((section("__DATA,__interpose"))) = { (const void *)(unsigned long)&_r, (const void *)(unsigned long)&_o };

static int isGPU;
static FILE *logfp;
static void L(const char *fmt, ...) {
  if (!logfp) return;
  va_list ap; va_start(ap, fmt);
  fprintf(logfp, "[pid %d] ", getpid()); vfprintf(logfp, fmt, ap); fputc('\n', logfp); fflush(logfp);
  va_end(ap);
}

typedef BOOL (*FamIMP)(id, SEL, MTLGPUFamily);
static NSMutableDictionary<NSString *, NSValue *> *origFam;

static BOOL hookFam(id self, SEL _cmd, MTLGPUFamily f) {
  FamIMP o;
  @synchronized(origFam) { o = (FamIMP)[origFam[NSStringFromClass(object_getClass(self))] pointerValue]; }
  BOOL r = o ? o(self, _cmd, f) : NO;
  BOOL out = r || f == MTLGPUFamilyMac2;
  if (out != r) L("supportsFamily(%ld): %d -> %d", (long)f, r, out);
  return out;
}

static void hookClass(Class c) {
  if (!c) return;
  NSString *k = NSStringFromClass(c);
  @synchronized(origFam) {
    if (origFam[k]) return;
    Method m = class_getInstanceMethod(c, @selector(supportsFamily:));
    if (!m) return;
    origFam[k] = [NSValue valueWithPointer:method_getImplementation(m)];
    class_replaceMethod(c, @selector(supportsFamily:), (IMP)hookFam, method_getTypeEncoding(m));
  }
  L("hooked %s", k.UTF8String);
}

// Both Metal functions return +1 objects: keep that contract (NS_RETURNS_RETAINED).
id<MTLDevice> lms_MTLCreateSystemDefaultDevice(void) NS_RETURNS_RETAINED;
id<MTLDevice> lms_MTLCreateSystemDefaultDevice(void) {
  id<MTLDevice> d = MTLCreateSystemDefaultDevice();
  if (isGPU && d) hookClass(object_getClass(d));
  return d;
}
DYLD_INTERPOSE(lms_MTLCreateSystemDefaultDevice, MTLCreateSystemDefaultDevice)

NSArray<id<MTLDevice>> *lms_MTLCopyAllDevices(void) NS_RETURNS_RETAINED;
NSArray<id<MTLDevice>> *lms_MTLCopyAllDevices(void) {
  NSArray<id<MTLDevice>> *a = MTLCopyAllDevices();
  if (isGPU) for (id d in a) hookClass(object_getClass(d));
  return a;
}
DYLD_INTERPOSE(lms_MTLCopyAllDevices, MTLCopyAllDevices)

// CF "Create" rule: returns +1, no ARC involvement.
CFTypeRef lms_IORegistryEntryCreateCFProperty(io_registry_entry_t e, CFStringRef key, CFAllocatorRef al, IOOptionBits o) {
  CFTypeRef r = IORegistryEntryCreateCFProperty(e, key, al, o);
  if (isGPU && r && key && CFStringCompare(key, CFSTR("model"), 0) == kCFCompareEqualTo &&
      CFGetTypeID(r) == CFDataGetTypeID()) {
    const char *sp = getenv("LMS_MODEL"); if (!sp || !*sp) sp = "MacBookPro13,3";
    L("model %.*s -> %s", (int)CFDataGetLength(r), CFDataGetBytePtr(r), sp);
    CFRelease(r);
    r = CFDataCreate(al, (const UInt8 *)sp, strlen(sp) + 1);
  }
  return r;
}
DYLD_INTERPOSE(lms_IORegistryEntryCreateCFProperty, IORegistryEntryCreateCFProperty)

__attribute__((constructor)) static void lms_init(void) {
  char **a = *_NSGetArgv();
  for (int i = 0; i < *_NSGetArgc(); i++) if (strcmp(a[i], "--type=gpu-process") == 0) isGPU = 1;
  if (!isGPU) return;
  const char *p = getenv("LMS_LOG");
  if (p) logfp = fopen(p, "a");
  origFam = [NSMutableDictionary new];
  L("legacy_metal_shim active");
}
