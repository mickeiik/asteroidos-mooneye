#!/bin/sh
# bt-ab.sh (probes/): what the Bluetooth link costs while the watch sleeps. On the cradle under fake_unplug (kernel
# patch 0012), Wi-Fi/GPS/always-on face off, lying still. Two rounds of three phases: "conn" (S10+ connected),
# "adv" (the phone blocked with bluetoothctl block: no link, the watch advertises, as with the phone out of range)
# and "off" (bluetoothctl power off: no radio). After each round, power on and unblock, then wait for the phone to
# reconnect (about 30 s when tried by hand). Each phase settles 60 s, then currlog every 30 s, 14 samples
# (/home/ceres/standby/bt-<phase>-<round>.txt). Ends with Bluetooth on, the phone unblocked, the fake unplug ended.
# Copy awake.sh and currlog to /tmp; run as root with systemd-run.
D=/home/ceres/standby; L=$D/bt-log.txt; FU=/sys/devices/platform/battery/fake_unplug; . /home/ceres/.config/mooneye-probes.env
mkdir -p $D
export CURRLOG_HOLD=bt-ab-cl CURRLOG_RELEASE=bt-ab  # currlog drops our lock once its alarm is armed
lock() { echo bt-ab > /sys/power/wake_lock; echo bt-ab-cl > /sys/power/wake_unlock 2>/dev/null; }
unlock() { echo bt-ab > /sys/power/wake_unlock; }
wait_s() { /tmp/currlog $1 1 > /dev/null; lock; }
conn() { bluetoothctl info $PHONE | grep -c 'Connected: yes'; }
dp() { awk -F'[]=,[]' '/^dpidle_cnt/ {s += $4} END {print s}' /sys/power/idle_state; }
lock
echo "# armed $(date)" > $L
until [ "$(conn)" -gt 0 ]; do sleep 3; done
mcetool -n > /dev/null
echo 3600 > $FU
wait_s 180
echo "# settled $(date +%T) fu=$(cat $FU) bat=$(cat /sys/class/power_supply/battery/status)" >> $L
phase() { # $1 label
	wait_s 60
	echo "begin $1 $(date +%T) fu=$(cat $FU) dp=$(dp) conn=$(conn)" \
		"$(bluetoothctl show | grep -E 'Powered' | tr -d '\t') $(sh /tmp/awake.sh)" >> $L
	/tmp/currlog 30 14 > $D/bt-$1.txt; lock
	echo "end $1 $(date +%T) fu=$(cat $FU) dp=$(dp) conn=$(conn) $(sh /tmp/awake.sh) wl=$(cat /sys/power/wake_lock)" >> $L
}
for r in 1 2; do
	phase conn-$r
	bluetoothctl block $PHONE > /dev/null
	phase adv-$r
	bluetoothctl power off > /dev/null
	phase off-$r
	bluetoothctl power on > /dev/null
	bluetoothctl unblock $PHONE > /dev/null
	t=$(date +%s)
	until [ "$(conn)" -gt 0 ] || [ $(( $(date +%s) - t )) -gt 180 ]; do sleep 2; done
	echo "# round $r: phone back=$(conn) after $(( $(date +%s) - t )) s" >> $L
done
echo 0 > $FU
echo "# end $(date) conn=$(conn)" >> $L
unlock
true
