"""Extract files from the MediaTek NVRAM backup region (the `nvram` partition).

Layout seen on mooneye (Wear OS 8.0):
- 0x0: u32 header size, u32 data size, ..., u32 file count at 0x10.
- 0x34: one 0x8c-byte entry per file: u32 flags, u32 offset, u32 size, char path[128].
  Unused entries are all 0xff or all zero.
- 0x20000: the data region; each file is at its offset. Each size is the file plus
  2 trailing bytes (BT_Addr 64+2, WIFI 512+2), which are dropped here.

Usage: python3 -I extract-nvram.py nvram.img OUT_DIR
Writes OUT_DIR/<last path component> for each file.
"""

import os
import struct
import sys

DATA = 0x20000
img, out = sys.argv[1], sys.argv[2]
d = open(img, "rb").read()
os.makedirs(out, exist_ok=True)

count = struct.unpack_from("<I", d, 0x10)[0]
for k in range(count):
    at = 0x34 + k * 0x8C
    flags, off, size = struct.unpack_from("<III", d, at)
    if off == 0xFFFFFFFF or size == 0:
        continue
    path = d[at + 12 : at + 12 + 128].split(b"\0")[0].decode()
    name = os.path.basename(path)
    body = d[DATA + off : DATA + off + size - 2]
    with open(os.path.join(out, name), "wb") as f:
        f.write(body)
    print(f"{name:10} {len(body):5d} bytes  from {path}")
