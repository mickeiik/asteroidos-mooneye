#!/bin/sh
# interval-long-ab.sh (probes/): link cost at longer LE connection intervals.
# interval-ab.sh measured 67.5 ms (phone's own) vs 498.75 ms (asked 320-400): 4.0 vs 2.4-2.5 mA. On sleep the link
# costs in proportion to connection events; how much more can a 1 s or 2 s interval save? The watch asks for debugfs
# hci0 conn_min_interval..conn_max_interval, latency and supervision_timeout when a central changes the link's
# parameters (kernel patch 0015); each phase writes them, drops the link from the watch (bluetoothctl disconnect:
# never "block") and lets Gadgetbridge reconnect, staying awake until the new link has held 60 s (up to 6 min).
# On the cradle under fake_unplug, S10+ connected. Phases: i400 (320-400: 400-500 ms, the current default),
# i800 (640-800: 800-1000 ms), i1900 (1520-1900: 1.9-2.375 s; supervision timeout 5 s allows up to 2.5 s), 60 s
# settle, currlog every 30 s, 10 samples (/home/ceres/standby/ilong-<phase>.txt). Ends at 320-400, latency 0, and
# the kernel's timeout. The phone's onConnectionUpdated lines are in the host's adb logcat. Stop sensorlogd first;
# run as root with systemd-run.
D=/home/ceres/standby; L=$D/ilong-log.txt; FU=/sys/devices/platform/battery/fake_unplug; . /home/ceres/.config/mooneye-probes.env
H=/sys/kernel/debug/bluetooth/hci0
mkdir -p $D
export CURRLOG_HOLD=ilong-cl CURRLOG_RELEASE=ilong
lock() { echo ilong > /sys/power/wake_lock; echo ilong-cl > /sys/power/wake_unlock 2>/dev/null; }
unlock() { echo ilong > /sys/power/wake_unlock; }
wait_s() { /tmp/currlog $1 1 > /dev/null; lock; }
conn() { bluetoothctl info $PHONE | grep -c 'Connected: yes'; }
params() { # $1 min, $2 max, $3 latency
	if [ $1 -gt $(cat $H/conn_max_interval) ]; then
		echo $2 > $H/conn_max_interval; echo $1 > $H/conn_min_interval
	else
		echo $1 > $H/conn_min_interval; echo $2 > $H/conn_max_interval
	fi
	echo $3 > $H/conn_latency
}
relink() {
	bluetoothctl disconnect $PHONE > /dev/null; sleep 3
	t=$(date +%s); held=0
	while [ $(( $(date +%s) - t )) -lt 360 ]; do
		until [ "$(conn)" -gt 0 ] || [ $(( $(date +%s) - t )) -gt 360 ]; do sleep 2; done
		c0=$(date +%s); while [ "$(conn)" -gt 0 ] && [ $(( $(date +%s) - c0 )) -lt 60 ]; do sleep 2; done
		[ "$(conn)" -gt 0 ] && { held=1; break; }
	done
	echo "# relink $(cat $H/conn_min_interval)-$(cat $H/conn_max_interval) lat $(cat $H/conn_latency) held=$held after $(( $(date +%s) - t )) s $(date +%T)" >> $L
}
sleep 5
lock
echo "# armed $(date)" > $L
until [ "$(conn)" -gt 0 ]; do sleep 3; done
echo 3600 > $FU
sleep 8
wait_s 60
phase() { # $1 min, $2 max, $3 latency, $4 label
	params $1 $2 $3
	relink
	wait_s 60
	echo "begin $4 $(date +%T) fu=$(cat $FU) conn=$(conn) $(cat $H/conn_min_interval)-$(cat $H/conn_max_interval) lat=$(cat $H/conn_latency) $(sh /tmp/awake.sh)" >> $L
	/tmp/currlog 30 10 > $D/ilong-$4.txt; lock
	echo "end $4 $(date +%T) fu=$(cat $FU) conn=$(conn) $(cat $H/conn_min_interval)-$(cat $H/conn_max_interval) lat=$(cat $H/conn_latency) $(sh /tmp/awake.sh)" >> $L
}
phase 320 400 0 i400
phase 640 800 0 i800
phase 1520 1900 0 i1900
params 320 400 0
relink
dmesg | grep -i 'asking for\|refused the connection\|hardware error' > $D/ilong-dmesg.txt
echo 0 > $FU
echo "# end $(date) conn=$(conn) $(cat $H/conn_min_interval)-$(cat $H/conn_max_interval) lat $(cat $H/conn_latency)" >> $L
unlock
true
