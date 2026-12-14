#!/bin/sh
# Build asteroid-sensorlogd's daemon (/usr/bin/sensorlogd, the health logger) from the tree checked out in
# src/sensorlogd-src/sensorlogd, the way the nightly feed built it (meta-asteroid-community recipe
# asteroid-sensorlogd_v0.91.bb, qt6-cmake). Only the daemon: the QML plugin is for asteroid-health.
#
# Needs, under src/sensorlogd-src/ (not in git):
#   sensorlogd/     git clone of https://github.com/AsteroidOS/asteroid-sensorlogd
#   dl/x/           the nightly feed's qtbase-dev 6.11.3-r0, qtsensors-dev 6.11.3-r0 (with AsteroidOS's QHrmSensor
#                   and QStepCounterSensor) and mlite-dev +git0+387404e357-r1 (armv7vehf-neon), unpacked; the
#                   watch has the same versions; libkeepalive-dev +git0+c38d05b5eb-r1 for branches that use
#                   BackgroundActivity (same version as the watch's libkeepalive1)
#   watch/lib/      copied from the watch's /usr/lib (linked against): libQt6Core.so.6 libQt6DBus.so.6
#                   libQt6Sensors.so.6 libmlite6.so.0 libkeepalive.so.1
#   watch/sensorlogd.feed   the feed's binary (0.91+git0+bdc9f0bb0f-r1), to compare against
# moc from src/hwc-src/dl/tools (Debian qt6-base-dev-tools 6.11.2; moc's output format is the same in 6.11.x) and
# src/toolchain/arm-gnu-toolchain-15.2.rel1 (GCC 15 like the image's libstdc++).
#
# When the checked-out commit is the feed's (bdc9f0bb0f), the build fails unless the binary imports exactly the
# symbols the feed's does and needs the same libraries.
#
# Usage: tools/build-sensorlogd.sh [OUT]   (default images/build/sensorlogd)
set -eu
HERE=$(cd "$(dirname "$0")/.." && pwd)
H=$HERE/src/sensorlogd-src
S=$H/sensorlogd
X=$H/dl/x/usr/include
W=$H/watch/lib
MOC=$HERE/src/hwc-src/dl/tools/usr/lib/qt6/libexec/moc
T=$HERE/src/toolchain/arm-gnu-toolchain-15.2.rel1-x86_64-arm-none-linux-gnueabihf/bin/arm-none-linux-gnueabihf-
FEED_COMMIT=bdc9f0bb0fd6ef39f08fb01697d95cb2b98c86b6
OUT=$(realpath -m "${1:-$HERE/images/build/sensorlogd}")
B=$(mktemp -d)
trap 'rm -rf "$B"' EXIT
mkdir -p "$(dirname "$OUT")"

DEFS="-DQT_CORE_LIB -DQT_DBUS_LIB -DQT_SENSORS_LIB -DQT_NO_DEBUG"
INCS="-I$S/daemon -I$S -I$B -I$X -I$X/QtCore -I$X/QtDBus -I$X/QtSensors -I$X/mlite6"

# moc: the headers with Q_OBJECT (CMake's AUTOMOC)
MOCS=
for h in daemon/logger.h daemon/sensorPlugins/barometerSensor.h daemon/sensorPlugins/heartrateSensor.h \
         daemon/sensorPlugins/stepCounter.h; do
  m=$B/moc_$(basename "$h" .h).cpp
  "$MOC" $DEFS $INCS "$S/$h" -o "$m"
  MOCS="$MOCS $m"
done

OBJS=
for src in $S/daemon/sensorlogd.cpp $S/daemon/logger.cpp $S/daemon/sensorPlugins/stepCounter.cpp \
           $S/daemon/sensorPlugins/heartrateSensor.cpp $S/daemon/sensorPlugins/barometerSensor.cpp $S/common.cpp $MOCS; do
  o=$B/$(basename "$src" .cpp).o
  "${T}g++" -c -std=gnu++17 -O2 -pipe -march=armv7ve -mtune=cortex-a7 -mfpu=neon -mfloat-abi=hard \
    -D_TIME_BITS=64 -D_FILE_OFFSET_BITS=64 -D_FORTIFY_SOURCE=2 \
    -ffile-prefix-map="$S=/usr/src/debug/asteroid-sensorlogd" -ffile-prefix-map="$B=/build" \
    $DEFS $INCS -w -Wno-psabi -o "$o" "$src"
  OBJS="$OBJS $o"
done

"${T}g++" -no-pie -s -o "$OUT" $OBJS -Wl,-O1 -Wl,--hash-style=gnu -Wl,--as-needed -Wl,-z,relro,-z,now \
  -Wl,--dynamic-linker=/usr/lib/ld-linux-armhf.so.3 \
  "$W/libkeepalive.so.1" "$W/libQt6DBus.so.6" "$W/libQt6Sensors.so.6" "$W/libmlite6.so.0" "$W/libQt6Core.so.6" -Wl,--allow-shlib-undefined
chmod 0755 "$OUT"

if [ "$(git -C "$S" rev-parse HEAD)" = "$FEED_COMMIT" ]; then
  imports() { "${T}nm" -D --undefined-only --with-symbol-versions "$1" | awk '{print $NF}' |
    grep -vE '^(__|_ITM_|_Jv_)|@GLIBC_|@GCC_|@CXXABI_ARM' | sort -u; }
  needed() { "${T}readelf" -d "$1" | grep NEEDED | awk '{print $NF}'; }
  imports "$H/watch/sensorlogd.feed" > "$B/feed.imp"; imports "$OUT" > "$B/new.imp"
  needed "$H/watch/sensorlogd.feed" > "$B/feed.need"; needed "$OUT" > "$B/new.need"
  if ! diff -u "$B/feed.imp" "$B/new.imp" || ! diff -u "$B/feed.need" "$B/new.need"; then
    echo "differs from the feed's binary" >&2
    exit 1
  fi
  echo "same imports and libraries as the feed's binary ($(wc -l < "$B/new.imp") symbols)"
fi
ls -la "$OUT"
