#!/bin/sh
# Copy every partition of the watch to backup/<date>/ over SSH, except
# userdata (AsteroidOS lives there). Also copies the eMMC boot areas
# (boot0/boot1, where the MediaTek preloader is) and the disk's head up to
# the first partition (partition table). Each file is checked against a
# sha256 computed on the watch.
#
# Needs AsteroidOS running with the mooneye-usb-net image, and "Host watch"
# in ~/.ssh/config.
set -eu

HERE=$(cd "$(dirname "$0")/.." && pwd)
OUT=$HERE/backup/$(date +%F)
mkdir -p "$OUT"
cd "$OUT"

on_watch() { ssh -n watch "echo | sudo -S -p '' sh -c '$1'"; }

dump() { # name device
    echo "--- $1 ($2)"
    on_watch "cat $2" >"$1.img"
    want=$(on_watch "sha256sum $2" | cut -d" " -f1)
    have=$(sha256sum "$1.img" | cut -d" " -f1)
    if [ "$want" = "$have" ]; then
        echo "$have  $1.img" >>SHA256SUMS
        echo "ok $(stat -c %s "$1.img") bytes"
    else
        echo "MISMATCH for $1: watch $want, here $have" >&2
        exit 1
    fi
}

: >SHA256SUMS
on_watch "ls -l /dev/disk/by-partlabel/" >partitions.txt
on_watch "cat /proc/partitions" >>partitions.txt

# Disk head: everything before the first partition.
start=$(on_watch "cat /sys/block/mmcblk0/mmcblk0p1/start")
echo "--- head (sectors 0..$start)"
on_watch "dd if=/dev/mmcblk0 bs=512 count=$start 2>/dev/null" >head.img
echo "$(sha256sum head.img | cut -d' ' -f1)  head.img" >>SHA256SUMS

dump boot0 /dev/mmcblk0boot0
dump boot1 /dev/mmcblk0boot1

on_watch "ls /dev/disk/by-partlabel/" | tr -s " \t" "\n" | grep -v '^$' | while read -r name; do
    [ "$name" = userdata ] && continue
    dump "$name" "/dev/disk/by-partlabel/$name"
done

echo "--- done: $OUT"
ls -la
