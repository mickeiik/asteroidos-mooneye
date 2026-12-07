"""Wrap an ext4 image in an Android sparse image made of one RAW chunk.

The mooneye bootloader refuses FILL chunks ("Unknown chunk type"), which img2simg emits.
The official AsteroidOS images use one RAW chunk, and so does this.

Usage: python3 -I raw-simg.py IN.ext4 OUT.simg
"""

import os
import struct
import sys

BLOCK = 4096
src, dst = sys.argv[1], sys.argv[2]
size = os.path.getsize(src)
if size % BLOCK:
    sys.exit(f"{src}: size {size} is not a multiple of {BLOCK}")
blocks = size // BLOCK

with open(src, "rb") as fin, open(dst, "wb") as fout:
    # sparse header: magic, major, minor, file header size, chunk header size,
    # block size, total blocks, total chunks, checksum
    fout.write(struct.pack("<IHHHHIIII", 0xED26FF3A, 1, 0, 28, 12, BLOCK, blocks, 1, 0))
    # chunk header: RAW, reserved, blocks in chunk, total bytes including this header
    fout.write(struct.pack("<HHII", 0xCAC1, 0, blocks, 12 + size))
    while chunk := fin.read(16 * 1024 * 1024):
        fout.write(chunk)
