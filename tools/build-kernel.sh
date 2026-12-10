#!/bin/sh
# Build the mooneye kernel the way AsteroidOS does (meta-smartwatch linux-mooneye_o.bb), plus our
# patches, and pack it into a boot image with the ramdisk of the AsteroidOS nightly boot image.
#
# Needs, under src/ (not in git):
#   src/kernel-mooneye   git clone of https://android.googlesource.com/kernel/mediatek at
#                        faeb8c03bca6 (android-mediatek-mooneye-4.4-oreo-wear-dr), with the AsteroidOS
#                        patches applied (src/asteroid-kernel/0*.patch, from meta-smartwatch) and ours
#                        (kernel-patches/*.patch) on top, on branch mooneye-release (debug patches: mooneye-debug).
#   src/asteroid-kernel  defconfig from meta-smartwatch meta-mooneye/recipes-kernel/linux/linux-mooneye/
#   src/toolchain        ARM GNU toolchain 8.3-2019.03 arm-linux-gnueabihf (AsteroidOS: "gcc >= 9
#                        doesn't boot").
#
# Output: images/build/boot.img. Test it without flashing:  fastboot boot images/build/boot.img
set -eu

HERE=$(cd "$(dirname "$0")/.." && pwd)
KSRC=$HERE/src/kernel-mooneye
KOUT=$HERE/src/kbuild
TC=$HERE/src/toolchain/gcc-arm-8.3-2019.03-x86_64-arm-linux-gnueabihf/bin/arm-linux-gnueabihf-
OUT=$HERE/images/build
JOBS=$(nproc)

mkdir -p "$KOUT" "$OUT"
# Host programs (scripts/dtc, kconfig) are old code built with the PC's current gcc.
HOSTFLAGS="HOSTCFLAGS=-fcommon -std=gnu89 -Wno-error"
cp "$HERE/src/asteroid-kernel/defconfig" "$KOUT/defconfig.in"
make -C "$KSRC" O="$KOUT" ARCH=arm CROSS_COMPILE="$TC" "$HOSTFLAGS" \
    KCONFIG_ALLCONFIG="$KOUT/defconfig.in" alldefconfig >/dev/null
if ! make -C "$KSRC" O="$KOUT" ARCH=arm CROSS_COMPILE="$TC" "$HOSTFLAGS" -j"$JOBS" zImage >"$KOUT/build.log" 2>&1; then
    grep -E "error:" -A3 "$KOUT/build.log" | head -n 40
    echo "kernel build failed, see $KOUT/build.log" >&2
    exit 1
fi
ls -la "$KOUT/arch/arm/boot/zImage"

python3 -I "$HERE/tools/mkbootimg.py" \
    --base "$HERE/images/asteroidos-nightly/asteroid-mooneye-boot.img" \
    --kernel "$KOUT/arch/arm/boot/zImage" --out "$OUT/boot.img"
ls -la "$OUT/boot.img"
