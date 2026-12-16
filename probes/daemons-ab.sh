#!/bin/sh
# daemons-ab.sh (probes/): do the idle Android daemons mnld (GPS) and rild cost current while the watch sleeps?
# Phases on the cradle under fake_unplug, 8 s wake lock to let nightstand's dim face expire, then 60 s settle and
# currlog every 30 s, 6 samples per phase: normal, mnld stopped (setprop ctl.stop), rild stopped too. Both
# restarted at the end. Stop sensorlogd first; run as root with systemd-run.
D=/home/ceres/standby; L=$D/daemons-log.txt; FU=/sys/devices/platform/battery/fake_unplug
mkdir -p $D
export CURRLOG_HOLD=dm-cl CURRLOG_RELEASE=dm
lock() { echo dm > /sys/power/wake_lock; echo dm-cl > /sys/power/wake_unlock 2>/dev/null; }
unlock() { echo dm > /sys/power/wake_unlock; }
sleep 5
lock
echo "# armed $(date)" > $L
echo 1200 > $FU
sleep 8
/tmp/currlog 60 1 > /dev/null; lock
phase() { # $1 label
	/tmp/currlog 30 1 > /dev/null; lock
	echo "begin $1 $(date +%T) fu=$(cat $FU) mnld=$(pidof mnld) rild=$(pidof rild) $(sh /tmp/awake.sh)" >> $L
	/tmp/currlog 30 6 > $D/daemons-$1.txt; lock
	echo "end $1 $(date +%T) fu=$(cat $FU) mnld=$(pidof mnld) rild=$(pidof rild) $(sh /tmp/awake.sh)" >> $L
}
phase normal
setprop ctl.stop mnld
phase nogps
setprop ctl.stop rild
phase nogpsril
setprop ctl.start mnld
setprop ctl.start rild
echo 0 > $FU
echo "# end $(date) mnld=$(pidof mnld) rild=$(pidof rild)" >> $L
unlock
true
