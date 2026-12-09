#!/bin/sh
# Assemble the asteroid-launcher ambient fix (see overlay/usr/sbin/asteroid-launcher-ambient-fix) and print
# its bytes as printf escapes. Addresses are for the launcher of the 2026-12-07 nightly
# (md5 2280ad0abb104673b6a3e14e9e8ee9fd): ambientAlarmFired() reads the alarm fd at 0x8364c,
# releaseAmbientWakeup() is at 0x816ac, the free tail of the executable segment starts at 0x166f08.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
T=$HERE/../../src/toolchain/gcc-arm-8.3-2019.03-x86_64-arm-linux-gnueabihf/bin/arm-linux-gnueabihf-
W=$(mktemp -d)
"${T}as" -march=armv7-a "$HERE/cave.S" -o "$W/cave.o"
"${T}ld" -e cave -Ttext=0x166f08 --defsym=releaseAmbientWakeup=0x816ac --defsym=epilogue=0x83670 \
    --defsym=after_hook=0x83654 "$W/cave.o" -o "$W/cave.elf"
"${T}as" -march=armv7-a "$HERE/hook.S" -o "$W/hook.o"
"${T}ld" -e 0x83650 -Ttext=0x83650 --defsym=cave=0x166f08 "$W/hook.o" -o "$W/hook.elf"
for p in hook cave; do
    "${T}objcopy" -O binary -j .text "$W/$p.elf" "$W/$p.bin"
    printf '%s (%s bytes): ' "$p" "$(wc -c < "$W/$p.bin")"
    od -An -v -to1 "$W/$p.bin" | tr -s ' \n' '  ' | sed 's/ \([0-7]\)/\\\1/g; s/ //g'
    echo
done
rm -r "$W"
