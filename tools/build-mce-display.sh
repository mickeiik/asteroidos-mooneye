#!/bin/sh
# Build mce's display module (/usr/lib/mce/modules/display.so) with our fix (mce-patches/), the way the AsteroidOS
# nightly built it: mce 1.109.2 (51135ea) + meta-asteroid's patches 0001-0007 as of meta-asteroid 369b868, the
# recipe of the 2026-11-30 nightly (developer logging on, other Makefile options default).
#
# Needs, under src/mce-src/ (not in git):
#   mce/          git clone of https://github.com/sailfishos/mce at tag 1.109.2, meta-asteroid's
#                 recipes-nemomobile/mce/mce/000[1-7]-*.patch applied (not "Keep-screen-on-by-default-on-emulator",
#                 not 0008), then mce-patches/*.patch
#   mce-dev/      https://github.com/sailfishos/mce-dev at 01d50d9 (headers mce/dbus-names.h, mce/mode-names.h)
#   debs/x/       Debian armhf libgio-2.0-dev and libglib2.0-dev 2.84.4-3~deb13u5, libdbus-1-dev 1.16.2-2, unpacked
#                 (glib/dbus headers with the ARM glibconfig.h and dbus-arch-deps.h)
#   watch-lib/    libglib-2.0.so.0 and libdbus-1.so.3 copied from the watch's /usr/lib (linked against)
# zig from mise.toml: glibc target with 64-bit time_t (_TIME_BITS=64, as Yocto builds 32-bit ARM; the watch has
# glibc 2.43). The module's symbols match the stock one's except libc/compiler plumbing.
#
# Usage: tools/build-mce-display.sh [OUT.so]   (default images/build/mce-display.so)
set -eu
HERE=$(cd "$(dirname "$0")/.." && pwd)
M=$HERE/src/mce-src
X=$M/debs/x
OUT=$(realpath -m "${1:-$HERE/images/build/mce-display.so}")
mkdir -p "$(dirname "$OUT")"
cd "$HERE"
mise exec -- zig cc -target arm-linux-gnueabihf.2.39 -mcpu=cortex_a7 \
  -std=c99 -O2 -fPIC -D_TIME_BITS=64 -D_FILE_OFFSET_BITS=64 -D_FORTIFY_SOURCE=2 -fstack-protector-strong \
  -s -shared -o "$OUT" "$M/mce/modules/display.c" -ffile-prefix-map="$M/mce=/usr/src/debug/mce/+git" \
  -D_GNU_SOURCE -DG_DISABLE_DEPRECATED -DOSSOLOG_COMPILE \
  -DMCE_VAR_DIR=/var/lib/mce -DMCE_RUN_DIR=/var/run/mce -DPRG_VERSION=1.109.2 \
  -DMCE_DEFAULT_MCE_MODULE_PATH=/usr/lib/mce/modules \
  -DENABLE_WAKELOCKS -DENABLE_CPU_GOVERNOR -DENABLE_HYBRIS -DENABLE_DOUBLETAP_EMULATION \
  -DENABLE_DEVEL_LOGGING -DENABLE_BATTERY_SIMULATION \
  -I"$M/mce-dev/include" -I"$X/usr/include/glib-2.0" -I"$X/usr/lib/arm-linux-gnueabihf/glib-2.0/include" \
  -I"$X/usr/include/dbus-1.0" -I"$X/usr/lib/arm-linux-gnueabihf/dbus-1.0/include" \
  -Wall -Wextra -Wno-unused-parameter -Wno-missing-field-initializers -Wno-unused-function \
  "$M/watch-lib/libglib-2.0.so.0" "$M/watch-lib/libdbus-1.so.3"
chmod 0755 "$OUT"
ls -la "$OUT"
