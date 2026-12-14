#!/bin/sh
# interval-ab.sh (probes/): does a longer LE connection interval lower the link's 2 mA?
# Slave latency 4 vs 24 cost the same (blelat-ab.sh), which fits a chip that listens at every connection event
# whatever the latency allows. The interval is set by the phone, so the chip cannot ignore it. The watch asks for
# debugfs hci0 conn_min_interval..conn_max_interval, conn_latency and supervision_timeout when a link comes up
# (kernel patch 0009); each phase writes them, drops the link from the watch (bluetoothctl disconnect: never
# "block") and lets Gadgetbridge reconnect, staying awake until the new link has held 60 s (up to 6 min).
# On the cradle under fake_unplug, S10+ connected. Phases, two rounds: i54 (40-56 = 50-70 ms, latency 4: as now,
# the phone picks 54) and i400 (320-400 = 400-500 ms, latency 0); 60 s settle, then currlog every 30 s, 10 samples
# (/home/ceres/standby/ival-<phase>.txt). Ends with the kernel's defaults (patch 0015: 320-400, latency 0). The
# link's actual parameters are in the phone's log (onConnectionUpdated); the watch's requests ("asking for") are
# copied from the kernel log to ival-dmesg.txt. Run as root with systemd-run.
D=/home/ceres/standby; L=$D/ival-log.txt; FU=/sys/devices/platform/battery/fake_unplug; . /home/ceres/.config/mooneye-probes.env
H=/sys/kernel/debug/bluetooth/hci0
mkdir -p $D
export CURRLOG_HOLD=ival-cl CURRLOG_RELEASE=ival  # currlog drops our lock once its alarm is armed
lock() { echo ival > /sys/power/wake_lock; echo ival-cl > /sys/power/wake_unlock 2>/dev/null; }
unlock() { echo ival > /sys/power/wake_unlock; }
wait_s() { /tmp/currlog $1 1 > /dev/null; lock; }
conn() { bluetoothctl info $PHONE | grep -c 'Connected: yes'; }
params() { # $1 min, $2 max, $3 latency; min <= max is enforced on each write, so order the writes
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
lock
echo "# armed $(date)" > $L
until [ "$(conn)" -gt 0 ]; do sleep 3; done
echo 5400 > $FU
wait_s 120
phase() { # $1 min, $2 max, $3 latency, $4 label
	params $1 $2 $3
	relink
	wait_s 60
	echo "begin $4 $(date +%T) fu=$(cat $FU) conn=$(conn) $(sh /tmp/awake.sh)" >> $L
	/tmp/currlog 30 10 > $D/ival-$4.txt; lock
	echo "end $4 $(date +%T) fu=$(cat $FU) conn=$(conn) $(sh /tmp/awake.sh)" >> $L
}
for r in 1 2; do
	phase 40 56 4 i54-$r
	phase 320 400 0 i400-$r
done
params 320 400 0
relink
dmesg | grep -i 'asking for\|refused the connection\|hardware error' > $D/ival-dmesg.txt
echo 0 > $FU
echo "# end $(date) conn=$(conn) $(cat $H/conn_min_interval)-$(cat $H/conn_max_interval) lat $(cat $H/conn_latency)" >> $L
unlock
true
