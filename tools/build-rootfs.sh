#!/bin/sh
# Build a patched AsteroidOS rootfs for mooneye from the nightly image:
# copy it, apply overlay/ and the unit changes below, then make a sparse
# image to flash with:  fastboot flash userdata images/build/rootfs.simg
#
# Needs no root: the ext4 image is edited with debugfs.
set -eu

HERE=$(cd "$(dirname "$0")/.." && pwd)
SRC=$HERE/images/asteroidos-nightly/asteroid-image-mooneye.rootfs.ext4
OUT=$HERE/images/build
IMG=$OUT/rootfs.ext4

mkdir -p "$OUT"
cp --reflink=auto "$SRC" "$IMG"

CMDS=$OUT/debugfs.cmds
: >"$CMDS"

# Stage: overlay/, plus what is built or specific to this watch (not in git).
STAGE=$OUT/stage
rm -rf "$STAGE"
cp -a "$HERE/overlay" "$STAGE"

# dconf system defaults (overlay/etc/dconf/db/mooneye.d keyfiles, read through /etc/dconf/profile/user) → the
# binary database the dconf client reads. dconf from the build host; the format doesn't depend on the CPU.
dconf compile "$STAGE/etc/dconf/db/mooneye" "$STAGE/etc/dconf/db/mooneye.d"

# native/*.c → static ARM binaries in /usr/sbin (zig from mise.toml).
mkdir -p "$STAGE/usr/sbin"
for c in "$HERE"/native/*.c; do
    bin=$(basename "$c" .c)
    (cd "$HERE" && mise exec -- zig cc -target arm-linux-musleabihf -mcpu=cortex_a7 -Os -static \
        -o "$STAGE/usr/sbin/$bin" "$c")
    echo "built $bin"
done

# native/bionic/*.c → shared objects loadable by Android's bionic linker (no libc).
LIBDIR=$STAGE/usr/libexec/hal-droid/system/lib
mkdir -p "$LIBDIR"
for c in "$HERE"/native/bionic/*.c; do
    so=$(basename "$c" .c).so
    (cd "$HERE" && mise exec -- zig cc -target arm-linux-musleabi -mcpu=cortex_a7 -Os -shared -fPIC \
        -nostdlib -Wl,-soname,"$so" -o "$LIBDIR/$so" "$c")
    chmod 0644 "$LIBDIR/$so"
    echo "built $so"
done

# mce's display module with mce-patches/ (pending ambient mode request leaked a wakelock: some boots never
# suspended). Sources under src/mce-src, see tools/build-mce-display.sh.
mkdir -p "$STAGE/usr/lib/mce/modules"
"$HERE/tools/build-mce-display.sh" "$STAGE/usr/lib/mce/modules/display.so"

# The compositor's platform plugin with hwc-patches/ (the ambient face stayed on after nightstand mode ended until
# the next wake). Sources under src/hwc-src, see tools/build-hwc-plugin.sh.
mkdir -p "$STAGE/usr/lib/plugins/platforms"
"$HERE/tools/build-hwc-plugin.sh" "$STAGE/usr/lib/plugins/platforms/libhwcomposer.so"

# asteroid-sensorlogd's daemon from the local branch (wakeups for recordings, heart-rate timeout, skip while
# charging; see sensorlogd-patches/). Sources under src/sensorlogd-src, see tools/build-sensorlogd.sh; the user
# unit is in overlay/ and is enabled below.
mkdir -p "$STAGE/usr/bin"
"$HERE/tools/build-sensorlogd.sh" "$STAGE/usr/bin/sensorlogd"

# SELinux service contexts from the stock boot ramdisk, from tools/extract-stock-contexts.py.
if [ -d "$HERE/images/stock-contexts" ]; then
    cp "$HERE"/images/stock-contexts/* "$STAGE/"
    chmod 0644 "$STAGE"/*_contexts
else
    echo "warning: no images/stock-contexts; servicemanager will abort and there will be no audio" >&2
fi

# This watch's factory NVRAM files, from tools/extract-nvram.py.
if [ -d "$HERE/images/nvram" ]; then
    mkdir -p "$STAGE/usr/share/mooneye/nvram"
    cp "$HERE"/images/nvram/* "$STAGE/usr/share/mooneye/nvram/"
    chmod 0644 "$STAGE"/usr/share/mooneye/nvram/*
    # The kernel's hci_stp driver reads /data/BT_Addr (same layout as the NVRAM
    # record) at each Bluetooth power-on and sends its address and radio
    # settings to the chip. Without it, it writes defaults to
    # /data/bluetooth/BT.cfg, and fails when that folder is missing.
    # Like stock libbluetooth_mtk, replace sleep bytes 1-4 (record offset 19-22)
    # with ro.mediatek.bt.sleep=0x00100010: 03 40 1f 40 1f -> 03 10 00 10 00.
    # These made LE links fail until mt6630-ble-fix; see README.
    python3 -I - "$HERE/images/nvram/BT_Addr" "$STAGE/data/BT_Addr" <<'PY'
import sys
r = bytearray(open(sys.argv[1], 'rb').read())
r[19:23] = bytes([0x10, 0x00, 0x10, 0x00])
open(sys.argv[2], 'wb').write(r)
PY
    chmod 0644 "$STAGE/data/BT_Addr"
else
    echo "warning: no images/nvram; Wi-Fi will get a new MAC at every boot" >&2
fi

# Every staged file replaces the one at the same path, owned by root.
cd "$STAGE"
find . -type f | sed 's|^\./||' | while read -r f; do
    mode=$(stat -c %a "$f")
    # Create missing parent folders, top-down; "mkdir" of an existing one only warns.
    d=$(dirname "/$f")
    parents=""
    while [ "$d" != "/" ]; do
        parents="$d $parents"
        d=$(dirname "$d")
    done
    for p in $parents; do echo "mkdir $p" >>"$CMDS"; done
    echo "rm /$f" >>"$CMDS"
    echo "write $STAGE/$f /$f" >>"$CMDS"
    echo "sif /$f mode 0100$mode" >>"$CMDS"
    echo "sif /$f uid 0" >>"$CMDS"
    echo "sif /$f gid 0" >>"$CMDS"
done

W=/etc/systemd/system
cat >>"$CMDS" <<EOF
symlink $W/multi-user.target.wants/mooneye-usb-net.service $W/mooneye-usb-net.service
symlink $W/multi-user.target.wants/mooneye-sshd.service $W/mooneye-sshd.service
symlink $W/multi-user.target.wants/mooneye-wifi-on.service $W/mooneye-wifi-on.service
symlink $W/multi-user.target.wants/mooneye-wifi-screen.service $W/mooneye-wifi-screen.service
mkdir $W/timers.target.wants
mkdir $W/sysinit.target.wants
symlink /etc/systemd/user/basic.target.wants/asteroid-sensorlogd.service /usr/lib/systemd/user/asteroid-sensorlogd.service
symlink $W/sysinit.target.wants/asteroid-launcher-ambient-fix.service ../asteroid-launcher-ambient-fix.service
symlink $W/sysinit.target.wants/asteroid-flatmesh-still.service ../asteroid-flatmesh-still.service
mkdir /data/bluetooth
symlink $W/timers.target.wants/mooneye-gps-epo.timer $W/mooneye-gps-epo.timer
symlink $W/timers.target.wants/mooneye-gps-guard.timer $W/mooneye-gps-guard.timer
rm $W/basic.target.wants/android-tools-adbd.service
symlink $W/usb-moded.service /dev/null
symlink $W/android-tools-adbd.service /dev/null
symlink $W/adbd-prepare.service /dev/null
EOF

# debugfs reports "file not found" for an rm of a path that is not there; that is fine.
debugfs -w -f "$CMDS" "$IMG" 2>&1 | grep -vE '^debugfs [0-9]' || true

echo "--- check"
for p in /usr/sbin/mooneye-usb-net $W/mooneye-usb-net.service /etc/connman/main.conf \
    $W/multi-user.target.wants/mooneye-usb-net.service $W/usb-moded.service \
    /usr/sbin/wmt-wifi-nvram /usr/share/mooneye/nvram/WIFI /init.rc /plat_service_contexts \
    /usr/libexec/hal-droid/system/lib/libselinux_stubs.so /etc/udev/rules.d/66-mooneye-audio.rules \
    /usr/bin/sensorlogd /usr/lib/systemd/user/asteroid-sensorlogd.service \
    /etc/systemd/user/basic.target.wants/asteroid-sensorlogd.service; do
    debugfs -R "stat $p" "$IMG" 2>/dev/null | head -1 | sed "s|^|$p: |"
done
e2fsck -fn "$IMG" >/dev/null && echo "fsck: clean"

python3 -I "$HERE/tools/raw-simg.py" "$IMG" "$OUT/rootfs.simg"
ls -la "$OUT/rootfs.simg"
