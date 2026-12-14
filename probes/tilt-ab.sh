#!/bin/sh
# tilt-ab.sh (probes/): what tilt-to-wake (mce wrist_sensor_enabled: sensorfwd's wrist-gesture adaptor and the Cywee
# sensor hub's "Wrist Tilt") costs while the watch sleeps. On the cradle under fake_unplug (kernel patch 0012), the
# S10+ connected, Wi-Fi/GPS/always-on face off, lying still. Settles 180 s after the fake unplug starts (the first
# samples after charging stops read lower), then 2 rounds of: tilt on, tilt off; each phase blanks the screen once,
# settles 60 s, then currlog every 30 s, 14 samples (/home/ceres/standby/tilt-<phase>-<round>.txt). Ends with tilt
# on (as found) and the fake unplug ended. Copy awake.sh and currlog to /tmp; run as root with systemd-run.
D=/home/ceres/standby; L=$D/tilt-log.txt; FU=/sys/devices/platform/battery/fake_unplug; . /home/ceres/.config/mooneye-probes.env
mkdir -p $D
export CURRLOG_HOLD=tilt-ab-cl CURRLOG_RELEASE=tilt-ab  # currlog drops our lock once its alarm is armed
lock() { echo tilt-ab > /sys/power/wake_lock; echo tilt-ab-cl > /sys/power/wake_unlock 2>/dev/null; }
unlock() { echo tilt-ab > /sys/power/wake_unlock; }
wait_s() { /tmp/currlog $1 1 > /dev/null; lock; }
dp() { awk -F'[]=,[]' '/^dpidle_cnt/ {s += $4} END {print s}' /sys/power/idle_state; }
lock
echo "# armed $(date)" > $L
until bluetoothctl info $PHONE | grep -q "Connected: yes"; do sleep 3; done
echo 2400 > $FU
wait_s 180
echo "# settled $(date +%T) fu=$(cat $FU) bat=$(cat /sys/class/power_supply/battery/status)" >> $L
phase() { # $1 enabled|disabled, $2 label
	mcetool --set-wrist-gesture-detection=$1 > /dev/null
	mcetool -U > /dev/null; sleep 2; mcetool -n > /dev/null
	wait_s 60
	echo "begin $2 $(date +%T) fu=$(cat $FU) dp=$(dp) phone=$(bluetoothctl info $PHONE | grep -c 'Connected: yes')" \
		"aod=$(mcetool | grep -c 'Use low power mode: *enabled') $(sh /tmp/awake.sh)" >> $L
	/tmp/currlog 30 14 > $D/tilt-$2.txt; lock
	echo "end $2 $(date +%T) fu=$(cat $FU) dp=$(dp) $(sh /tmp/awake.sh) wl=$(cat /sys/power/wake_lock)" >> $L
}
for r in 1 2; do
	phase enabled on-$r
	phase disabled off-$r
done
mcetool --set-wrist-gesture-detection=enabled > /dev/null
echo 0 > $FU
echo "# end $(date) phone=$(bluetoothctl info $PHONE | grep -c 'Connected: yes')" >> $L
unlock
true
