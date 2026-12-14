#!/bin/sh
# notif-wake.sh (probes/): what keeps the watch awake after a phone notification?
# Off the cradle each Gadgetbridge notification was followed by 52-109 s awake (README, "Asleep, it draws 4.5 mA").
# On the cradle under fake_unplug, S10+ connected: snapshot the wakeup sources, start a fake unplug of $1 s
# (default 420) and exit, holding nothing, so the watch sleeps unless something else holds it. The host posts the
# notification(s) on the phone meanwhile (USB networking is down during the fake unplug). After it ends, run
# "notif-wake.sh after" to snapshot again; compare nw-before.txt / nw-after.txt and the kernel log's suspend
# entries/exits (journalctl -k) for the awake spans. Run as root with systemd-run.
D=/home/ceres/standby; FU=/sys/devices/platform/battery/fake_unplug
WS=/sys/kernel/debug/wakeup_sources
mkdir -p $D
if [ "$1" = after ]; then
	{ date +%s; cat /proc/uptime; cat $WS; } > $D/nw-after.txt
	exit 0
fi
{ date +%s; cat /proc/uptime; cat $WS; } > $D/nw-before.txt
echo "# start $(date) $(sh /tmp/awake.sh)" > $D/nw-log.txt
echo ${1:-420} > $FU
