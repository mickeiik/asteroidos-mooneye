#!/bin/sh
# fu-check.sh (probes/): first check of the fake_unplug switch (kernel patch 0012) with the watch on the cradle.
# Turns it on for 600 s and lets the kernel's alarm end it, so USB only comes back if that alarm works. Logs, before
# and during: the switch, gauge status and current, the usb/ac supplies, deep idle count, suspends, wake locks; and
# currlog every 30 s, 14 samples, during the unplug (/home/ceres/standby/fu-check*.txt). Copy awake.sh and currlog to
# /tmp on the watch first; run as root with systemd-run, screen off.
D=/home/ceres/standby; L=$D/fu-check.txt; G=/sys/class/power_supply/bq27421-0; P=/sys/class/power_supply
FU=/sys/devices/platform/battery/fake_unplug
mkdir -p $D
export CURRLOG_HOLD=fu-check-cl CURRLOG_RELEASE=fu-check  # currlog drops our lock once its alarm is armed
lock() { echo fu-check > /sys/power/wake_lock; echo fu-check-cl > /sys/power/wake_unlock 2>/dev/null; }
unlock() { echo fu-check > /sys/power/wake_unlock; }
wait_s() { /tmp/currlog $1 1 > /dev/null; lock; }
dp() { awk -F'[]=,[]' '/^dpidle_cnt/ {s += $4} END {print s}' /sys/power/idle_state; }
st() { echo "$1 $(date +%T) fu=$(cat $FU) gauge=$(cat $G/status) I=$(cat $G/current_now) usb=$(cat $P/usb/online)" \
	"ac=$(cat $P/ac/online) bat=$(cat $P/battery/status) dp=$(dp) $(sh /tmp/awake.sh) wl=$(cat /sys/power/wake_lock)" >> $L; }
lock
echo "# armed $(date)" > $L
st before
echo 600 > $FU
wait_s 30
st on
/tmp/currlog 30 14 > $D/fu-check-currlog.txt; lock
st after-currlog
dmesg | grep -E 'fake_unplug|charger NOT exist|charger exist' | tail -n 10 >> $L
unlock
true
