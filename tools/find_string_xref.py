#!/usr/bin/env python3
"""Finds x86_64 code that loads a C string (lea reg, [rip+disp]) in a thin Mach-O.

  lipo -thin x86_64 "<Chrome Framework>" -output /tmp/cf_x86
  find_string_xref.py /tmp/cf_x86 "Metal platform is unsupported."
Then: objdump -d --x86-asm-syntax=intel --start-address=0x... --stop-address=0x... /tmp/cf_x86
"""
import re, struct, sys

path, needle = sys.argv[1], sys.argv[2].encode()
data = open(path, "rb").read()
assert struct.unpack_from("<I", data, 0)[0] == 0xFEEDFACF, "need a thin 64-bit Mach-O (use lipo -thin)"
ncmds, off, secs = struct.unpack_from("<I", data, 16)[0], 32, []
for _ in range(ncmds):
    cmd, size = struct.unpack_from("<II", data, off)
    if cmd == 0x19:  # LC_SEGMENT_64
        for i in range(struct.unpack_from("<I", data, off + 64)[0]):
            s = off + 72 + i * 80
            name = data[s:s + 16].rstrip(b"\0").decode()
            addr, sz, fo = struct.unpack_from("<QQI", data, s + 32)
            secs.append((name, addr, sz, fo))
    off += size

def file_to_va(fo):
    for _, addr, sz, o in secs:
        if o <= fo < o + sz:
            return addr + fo - o

i = data.find(needle + b"\0")
if i < 0:
    sys.exit("string not found")
while i > 0 and data[i - 1] != 0:
    i -= 1
sva = file_to_va(i)
print("string at", hex(sva))
_, taddr, tsz, tfo = next(x for x in secs if x[0] == "__text")
text = data[tfo:tfo + tsz]
for m in re.finditer(rb"[\x48\x4c]\x8d[\x05\x0d\x15\x1d\x25\x2d\x35\x3d]", text):
    p = m.start()
    if taddr + p + 7 + struct.unpack_from("<i", text, p + 3)[0] == sva:
        print("lea at", hex(taddr + p))
