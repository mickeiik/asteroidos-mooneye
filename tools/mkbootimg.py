"""Replace the kernel of an Android (v0 header) boot image, keeping everything else.

    python3 -I tools/mkbootimg.py --base BASE.img --kernel zImage --out NEW.img

Addresses, page size, command line and ramdisk come from BASE.img; the kernel size and the
SHA-1 id are recomputed (same layout as AOSP mkbootimg: kernel, ramdisk and second stage
each padded to whole pages).
"""
import argparse
import hashlib
import struct

HDR = struct.Struct('<8s10I16s512s32s1024s')


def pad(b, page):
    return b + b'\0' * (-len(b) % page)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--base', required=True)
    ap.add_argument('--kernel', required=True)
    ap.add_argument('--out', required=True)
    a = ap.parse_args()

    base = open(a.base, 'rb').read()
    f = list(HDR.unpack_from(base))
    if f[0] != b'ANDROID!' or f[9] != 0:
        raise SystemExit('not a v0 Android boot image')
    ksize, rsize, ssize, page = f[1], f[3], f[5], f[8]
    off = page + len(pad(b'\0' * ksize, page))
    ramdisk = base[off:off + rsize]
    off += len(pad(b'\0' * rsize, page))
    second = base[off:off + ssize]

    kernel = open(a.kernel, 'rb').read()
    sha = hashlib.sha1()
    for blob in (kernel, ramdisk, second):
        sha.update(blob)
        sha.update(struct.pack('<I', len(blob)))
    f[1] = len(kernel)
    f[13] = sha.digest().ljust(32, b'\0')

    out = pad(HDR.pack(*f), page) + pad(kernel, page) + pad(ramdisk, page) + pad(second, page)
    open(a.out, 'wb').write(out)
    print(f'{a.out}: kernel {len(kernel)} ramdisk {len(ramdisk)} id {sha.hexdigest()}')


if __name__ == '__main__':
    main()
