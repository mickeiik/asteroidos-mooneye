#!/bin/sh
# spm-bt.sh (probes/): what the sleep controller sees from the combo chip with and without a Bluetooth link.
# Needs a debug kernel that prints "[spm-dbg]" PCM registers before each sleep and after each wake (branch
# mooneye-debug-spm in src/kernel-mooneye, RAM-booted). On the cradle under fake_unplug, phone connected at start.
# Phases (currlog every 60 s, 8 samples each): conn1 (link up), off (bluetoothctl power off: keeps the bond),
# conn2 (power on, Gadgetbridge reconnects). Phase markers go to the kernel log. Output: /home/ceres/standby/spm-*.
# Run as root with systemd-run.
D=/home/ceres/standby; L=$D/spm-log.txt; FU=/sys/devices/platform/battery/fake_unplug; . /home/ceres/.config/mooneye-probes.env
mkdir -p $D
export CURRLOG_HOLD=spm-cl CURRLOG_RELEASE=spm  # currlog drops our lock once its alarm is armed
lock() { echo spm > /sys/power/wake_lock; echo spm-cl > /sys/power/wake_unlock 2>/dev/null; }
conn() { bluetoothctl info $PHONE | grep -c 'Connected: yes'; }
mark() { echo "spm-bt: $1" > /dev/kmsg; echo "$1 $(date +%T) conn=$(conn) $(sh /tmp/awake.sh)" >> $L; }
lock
echo "# armed $(date)" > $L
until [ "$(conn)" -gt 0 ]; do sleep 3; done
echo 3600 > $FU
/tmp/currlog 60 2 > /dev/null; lock
phase() { mark "begin $1"; /tmp/currlog 60 8 > $D/spm-$1.txt; lock; mark "end $1"; }
phase conn1
bluetoothctl power off > /dev/null; sleep 3
/tmp/currlog 60 1 > /dev/null; lock
phase off
bluetoothctl power on > /dev/null
t=$(date +%s); until [ "$(conn)" -gt 0 ] || [ $(( $(date +%s) - t )) -gt 400 ]; do sleep 3; done
sleep 20
/tmp/currlog 60 1 > /dev/null; lock
phase conn2
echo 0 > $FU
journalctl -k -b --no-pager -o short-monotonic | grep -E "spm-dbg|spm-bt:" > $D/spm-dmesg.txt
echo "# end $(date) conn=$(conn)" >> $L
echo spm > /sys/power/wake_unlock
true
