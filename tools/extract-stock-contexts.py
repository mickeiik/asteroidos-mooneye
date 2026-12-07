#!/usr/bin/env python3
"""Pull the SELinux service context files out of the stock boot image.

Android's servicemanager and hwservicemanager abort without them, and the
AsteroidOS rootfs does not have them. They live in the ramdisk of the stock
`boot` partition (backed up by tools/backup-partitions.sh).

Usage: python3 -I tools/extract-stock-contexts.py backup/<date>/boot.img images/stock-contexts
"""
import gzip
import os
import struct
import sys

WANTED = {
    "plat_service_contexts",
    "nonplat_service_contexts",
    "plat_hwservice_contexts",
    "nonplat_hwservice_contexts",
    "vndservice_contexts",
}
MTK_MAGIC = b"\x88\x16\x88\x58"


def ramdisk(boot):
    if boot[:8] != b"ANDROID!":
        sys.exit("not an Android boot image")
    kernel_size, _, ramdisk_size = struct.unpack_from("<III", boot, 8)
    page = struct.unpack_from("<I", boot, 36)[0]
    start = page * (1 + (kernel_size + page - 1) // page)
    data = boot[start:start + ramdisk_size]
    if data[:4] == MTK_MAGIC:  # MediaTek wraps the ramdisk in a 512-byte header
        data = data[512:]
    return gzip.decompress(data)


def cpio_files(cpio):
    """Yield (name, data) from a newc cpio archive."""
    pos = 0
    while pos + 110 <= len(cpio):
        hdr = cpio[pos:pos + 110]
        if hdr[:6] != b"070701":
            sys.exit(f"bad cpio header at {pos}")
        size = int(hdr[54:62], 16)
        namesize = int(hdr[94:102], 16)
        name = cpio[pos + 110:pos + 110 + namesize - 1].decode()
        pos = (pos + 110 + namesize + 3) & ~3
        data = cpio[pos:pos + size]
        pos = (pos + size + 3) & ~3
        if name == "TRAILER!!!":
            return
        yield name, data


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    boot = open(sys.argv[1], "rb").read()
    out = sys.argv[2]
    os.makedirs(out, exist_ok=True)
    found = set()
    for name, data in cpio_files(ramdisk(boot)):
        base = name.lstrip("./")
        if base in WANTED:
            with open(os.path.join(out, base), "wb") as f:
                f.write(data)
            found.add(base)
            print(f"{base}: {len(data)} bytes")
    missing = WANTED - found
    if missing:
        sys.exit(f"missing from the ramdisk: {', '.join(sorted(missing))}")


if __name__ == "__main__":
    main()
