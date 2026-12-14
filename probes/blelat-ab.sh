#!/bin/sh
# blelat-ab.sh (probes/): what the LE slave latency the watch asks for changes in the link's 2 mA (bt-ab.sh). On the
# cradle under fake_unplug (kernel patch 0012), Wi-Fi/GPS/always-on face off, S10+ connected. The watch asks the
# phone for debugfs hci0 conn_latency (patch 0009) when a link comes up, so each phase writes it, then drops the
# link from the watch (bluetoothctl disconnect) and lets Gadgetbridge reconnect. Never "block": that made Android
# delete the bond (2026-12-12). The script stays awake until the new link has held 60 s (retrying up to 6 min).
# Then 60 s settle and currlog every 30 s, 14 samples (/home/ceres/standby/blelat-<phase>.txt). Two rounds of
# latency 4 (as now), latency 24. Ends with 4.
# The link's actual parameters are in the phone's log (onConnectionUpdated). Run as root with systemd-run.
D=/home/ceres/standby; L=$D/blelat-log.txt; FU=/sys/devices/platform/battery/fake_unplug; . /home/ceres/.config/mooneye-probes.env
H=/sys/kernel/debug/bluetooth/hci0
mkdir -p $D
export CURRLOG_HOLD=blelat-cl CURRLOG_RELEASE=blelat  # currlog drops our lock once its alarm is armed
lock() { echo blelat > /sys/power/wake_lock; echo blelat-cl > /sys/power/wake_unlock 2>/dev/null; }
unlock() { echo blelat > /sys/power/wake_unlock; }
wait_s() { /tmp/currlog $1 1 > /dev/null; lock; }
conn() { bluetoothctl info $PHONE | grep -c 'Connected: yes'; }
relink() { # $1 latency
	echo $1 > $H/conn_latency
	bluetoothctl disconnect $PHONE > /dev/null; sleep 3
	t=$(date +%s); held=0
	while [ $(( $(date +%s) - t )) -lt 360 ]; do
		until [ "$(conn)" -gt 0 ] || [ $(( $(date +%s) - t )) -gt 360 ]; do sleep 2; done
		c0=$(date +%s); while [ "$(conn)" -gt 0 ] && [ $(( $(date +%s) - c0 )) -lt 60 ]; do sleep 2; done
		[ "$(conn)" -gt 0 ] && { held=1; break; }
	done
	echo "# relink latency=$(cat $H/conn_latency) held=$held after $(( $(date +%s) - t )) s $(date +%T)" >> $L
}
lock
echo "# armed $(date)" > $L
until [ "$(conn)" -gt 0 ]; do sleep 3; done
mcetool -n > /dev/null
echo 5400 > $FU
wait_s 180
phase() { # $1 latency, $2 label
	relink $1
	wait_s 60
	echo "begin $2 $(date +%T) fu=$(cat $FU) conn=$(conn) $(sh /tmp/awake.sh)" >> $L
	/tmp/currlog 30 14 > $D/blelat-$2.txt; lock
	echo "end $2 $(date +%T) fu=$(cat $FU) conn=$(conn) $(sh /tmp/awake.sh) wl=$(cat /sys/power/wake_lock)" >> $L
}
for r in 1 2; do
	phase 4 lat4-$r
	phase 24 lat24-$r
done
relink 4
echo 0 > $FU
echo "# end $(date) conn=$(conn) latency=$(cat $H/conn_latency)" >> $L
unlock
true
