#!/bin/sh
# Build the Qt platform plugin /usr/lib/plugins/platforms/libhwcomposer.so (the compositor's display backend) with
# our fix (hwc-patches/), the way the AsteroidOS nightly built it: mer-hybris qt5-qpa-hwcomposer-plugin at 998956a
# + meta-asteroid's patches 0001, 0003, 0005, 0006, 0007 as of meta-asteroid 369b868, with the hwcomposer 1.x and
# 2.x backends on.
#
# Needs, under src/hwc-src/ (not in git):
#   qpa/            git clone of https://github.com/mer-hybris/qt5-qpa-hwcomposer-plugin at 998956a, meta-asteroid's
#                   recipes-qt/qt6/qt6-qpa-hwcomposer-plugin/*.patch applied (git am -p1), then hwc-patches/*.patch
#   dl/qt/          Debian armhf qt6-base-dev and qt6-base-private-dev 6.11.2+dfsg-10, unpacked (the watch has Qt
#                   6.11.3; no header the plugin uses changed between the two, `git diff v6.11.2 v6.11.3` on qtbase)
#   dl/tools/       Debian amd64 qt6-base-dev-tools 6.11.2+dfsg-10, unpacked (moc)
#   dl/qopengles2ext.h   qtbase v6.11.2 src/gui/opengl/qopengles2ext.h (an OpenGL ES header Debian doesn't ship)
#   dl/mkspecs/     qtbase v6.11.2 mkspecs/{linux-g++,common/posix,common/c89}/qplatformdefs.h (Debian ships them
#                   elsewhere)
#   dl/libhybris/   https://github.com/libhybris/libhybris at 9f61f26 (meta-asteroid's libhybris SRCREV)
#   dl/android/x/   include/ of the mooneye android tarball (meta-smartwatch android_mooneye-o.bb,
#                   system-mooneye.tar.gz, sha256 9c89cbbd...): Android 8.0 headers
#   watch/lib/      copied from the watch's /usr/lib (linked against): libQt6Core.so.6 libQt6Gui.so.6
#                   libQt6OpenGL.so.6 libEGL.so.1 libGLESv2.so.2 libhardware.so.2 libhwc2.so.1
#                   libhybris-hwcomposerwindow.so.1 libhybris-common.so.1 libsync.so.2
#   watch/libhwcomposer.so.stock   the image's plugin (md5 802d2ce7...), to compare imports against
# and src/toolchain/arm-gnu-toolchain-15.2.rel1-x86_64-arm-none-linux-gnueabihf (Arm GNU Toolchain 15.2.Rel1, GCC
# 15 like the image's libstdc++, glibc 2.42 sysroot; the watch has glibc 2.43).
#
# Debian builds Qt for desktop OpenGL with Vulkan; the watch's QtGui is OpenGL ES (it links libGLESv2, whose
# libhybris headers go up to ES 3.2) without Vulkan (no QPlatformIntegration::createPlatformVulkanInstance).
# Vulkan adds a virtual to QPlatformIntegration, so the config headers are changed to the watch's before building.
# The build fails unless the plugin imports exactly the symbols the stock one does.
#
# Usage: tools/build-hwc-plugin.sh [OUT.so]   (default images/build/libhwcomposer.so)
set -eu
HERE=$(cd "$(dirname "$0")/.." && pwd)
H=$HERE/src/hwc-src
S=$H/qpa/hwcomposer
HY=$H/dl/libhybris/hybris
AH=$H/dl/android/x/include
W=$H/watch/lib
MOC=$H/dl/tools/usr/lib/qt6/libexec/moc
T=$HERE/src/toolchain/arm-gnu-toolchain-15.2.rel1-x86_64-arm-none-linux-gnueabihf/bin/arm-none-linux-gnueabihf-
QV=6.11.2
OUT=$(realpath -m "${1:-$HERE/images/build/libhwcomposer.so}")
B=$(mktemp -d)
trap 'rm -rf "$B"' EXIT
mkdir -p "$(dirname "$OUT")"

# Qt headers, with the watch's GUI features
cp -r "$H/dl/qt/usr/include/arm-linux-gnueabihf/qt6" "$B/qt6"
Q=$B/qt6
sed -i -e 's/^#define QT_FEATURE_opengles2 -1$/#define QT_FEATURE_opengles2 1/' \
       -e 's/^#define QT_FEATURE_opengles3 -1$/#define QT_FEATURE_opengles3 1/' \
       -e 's/^#define QT_FEATURE_opengles31 -1$/#define QT_FEATURE_opengles31 1/' \
       -e 's/^#define QT_FEATURE_opengles32 -1$/#define QT_FEATURE_opengles32 1/' \
       -e 's/^#define QT_FEATURE_vulkan 1$/#define QT_FEATURE_vulkan -1/' "$Q/QtGui/qtgui-config.h"
for f in opengles2 opengles3 opengles31 opengles32; do
  grep -qx "#define QT_FEATURE_$f 1" "$Q/QtGui/qtgui-config.h"
done
grep -qx "#define QT_FEATURE_vulkan -1" "$Q/QtGui/qtgui-config.h"
cp "$H/dl/qopengles2ext.h" "$Q/QtGui/"

DEFS="-DQT_PLUGIN -DQT_SHARED -DQT_NO_DEBUG -DQT_CORE_LIB -DQT_GUI_LIB -DQT_OPENGL_LIB
  -DQEGL_EXTRA_DEBUG -DMESA_EGL_NO_X11_HEADERS -DHWC_PLUGIN_HAVE_HWCOMPOSER1_API -DHWC_PLUGIN_HAVE_HWCOMPOSER2_API"
INCS="-I$S -I$B -I$H/dl/mkspecs/linux-g++ -I$Q -I$Q/QtCore -I$Q/QtCore/$QV -I$Q/QtCore/$QV/QtCore -I$Q/QtGui -I$Q/QtGui/$QV
  -I$Q/QtGui/$QV/QtGui -I$Q/QtOpenGL -I$Q/QtOpenGL/$QV -I$Q/QtOpenGL/$QV/QtOpenGL
  -I$HY/include -I$HY/egl/platforms/hwcomposer -I$HY/egl/platforms/common -I$HY/platforms/common -I$AH"

# moc: main.cpp includes main.moc (qeglfsscreen.h has Q_OBJECT only with sensors; the .pro doesn't build
# qeglfspageflipper)
"$MOC" $DEFS $INCS "$S/main.cpp" -o "$B/main.moc"

SRCS="main.cpp hwcomposer_context.cpp hwcomposer_screeninfo.cpp hwcomposer_backend.cpp hwcomposer_backend_v0.cpp
  hwcomposer_backend_v10.cpp hwcomposer_backend_v11.cpp hwcomposer_backend_v20.cpp qeglfsintegration.cpp
  qeglfswindow.cpp qeglfsbackingstore.cpp qeglfsscreen.cpp qeglfscontext.cpp"
OBJS=
for f in $SRCS; do
  case $f in /*) src=$f ;; *) src=$S/$f ;; esac
  o=$B/$(basename "$f" .cpp).o
  "${T}g++" -c -std=gnu++17 -O2 -pipe -fPIC -march=armv7ve -mtune=cortex-a7 -mfpu=neon -mfloat-abi=hard \
    -D_TIME_BITS=64 -D_FILE_OFFSET_BITS=64 -D_FORTIFY_SOURCE=2 -fstack-protector-strong \
    -ffile-prefix-map="$H/qpa=/usr/src/debug/qt6-qpa-hwcomposer-plugin/6.3.0+git" -ffile-prefix-map="$B=/build" \
    -fvisibility-inlines-hidden $DEFS $INCS -w -Wno-psabi -o "$o" "$src"
  OBJS="$OBJS $o"
done

"${T}g++" -shared -s -o "$OUT" $OBJS -Wl,-O1 -Wl,--hash-style=gnu -Wl,--as-needed -Wl,-z,relro,-z,now \
  -Wl,--no-undefined -Wl,-soname,libhwcomposer.so \
  "$W/libhardware.so.2" "$W/libhybris-hwcomposerwindow.so.1" "$W/libsync.so.2" "$W/libhybris-common.so.1" \
  "$W/libhwc2.so.1" "$W/libGLESv2.so.2" "$W/libEGL.so.1" "$W/libQt6OpenGL.so.6" "$W/libQt6Gui.so.6" \
  "$W/libQt6Core.so.6" -Wl,--allow-shlib-undefined
chmod 0755 "$OUT"

# Same imports as the stock plugin (names and versions), apart from libc/compiler plumbing
imports() { "${T}nm" -D --undefined-only --with-symbol-versions "$1" | awk '{print $NF}' |
  grep -vE '^(__|_ITM_|_Jv_)|@GLIBC_|@GCC_|@CXXABI_ARM' | sort -u; }
imports "$H/watch/libhwcomposer.so.stock" > "$B/stock.imp"
imports "$OUT" > "$B/new.imp"
if ! diff -u "$B/stock.imp" "$B/new.imp"; then
  echo "imports differ from the stock plugin" >&2
  exit 1
fi
ls -la "$OUT"
