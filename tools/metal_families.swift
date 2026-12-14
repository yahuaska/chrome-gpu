// Prints the Metal GPU families each GPU reports. ANGLE needs MTLGPUFamilyMac2 (2002).
// Run: swift tools/metal_families.swift
import Metal
for d in MTLCopyAllDevices() {
    let fams: [(String, MTLGPUFamily)] = [("Common1", .common1), ("Common2", .common2), ("Common3", .common3),
                                          ("Mac1", .mac1), ("Mac2", .mac2), ("Metal3", .metal3)]
    print("\(d.name)  lowPower=\(d.isLowPower)")
    print("  " + fams.map { "\($0.0)=\(d.supportsFamily($0.1) ? "yes" : "no")" }.joined(separator: "  "))
    print("  argumentBuffersTier=\(d.argumentBuffersSupport.rawValue + 1)  readWriteTextureTier=\(d.readWriteTextureSupport.rawValue)")
}
