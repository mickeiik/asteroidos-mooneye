#!/bin/sh
# reask-asleep.sh (probes/): does the watch get its LE connection interval back while it sleeps?
# After a link comes up the phone sets its own interval (Android: 48.75 ms, latency 0, about 15 s in); the watch
# asks again for its own (debugfs hci0 conn_min/max_interval, kernel patch 0015) 10 s after such a change. With a
# timer that waited for the next wakeup; the alarm must fire and wake the watch even when nothing else does.
# On the cradle under fake_unplug, S10+ connected: drop the link from the watch (bluetoothctl disconnect, never
# "block"), let it go to sleep at once, and sleep 5 min on one currlog alarm (no other wakeups from this script),
# three times. The phone's log (onConnectionUpdated, recorded on the host) shows when the interval came back; the
# kernel log has the watch's requests and any controller hardware error (reask-dmesg.txt). Wakeups per round are
# in reask-log.txt. Run as root with systemd-run.
D=/home/ceres/standby; L=$D/reask-log.txt; FU=/sys/devices/platform/battery/fake_unplug; . /home/ceres/.config/mooneye-probes.env
mkdir -p $D
export CURRLOG_HOLD=reask-cl CURRLOG_RELEASE=reask  # currlog drops our lock once its alarm is armed
lock() { echo reask > /sys/power/wake_lock; echo reask-cl > /sys/power/wake_unlock 2>/dev/null; }
unlock() { echo reask > /sys/power/wake_unlock; }
conn() { bluetoothctl info $PHONE | grep -c 'Connected: yes'; }
lock
echo "# armed $(date)" > $L
until [ "$(conn)" -gt 0 ]; do sleep 3; done
echo 1500 > $FU
for r in 1 2 3; do
	echo "round $r disconnect $(date +%T) $(sh /tmp/awake.sh)" >> $L
	bluetoothctl disconnect $PHONE > /dev/null
	/tmp/currlog 300 1 > /dev/null; lock
	echo "round $r end $(date +%T) conn=$(conn) $(sh /tmp/awake.sh)" >> $L
	grep l2cap_le_param /sys/kernel/debug/wakeup_sources >> $L
done
echo 0 > $FU
dmesg | grep -i 'asking for\|refused the connection\|hardware error' > $D/reask-dmesg.txt
echo "# end $(date) conn=$(conn)" >> $L
unlock
true
