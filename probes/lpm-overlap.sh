#!/bin/sh
# lpm-overlap.sh (probes/): copy to /tmp on the watch, run as root. Test for mce-patches/0001.
# lpm-overlap.sh: fire overlapping ambient-mode setting changes at mce, then count mce's pending-call wakelocks
# taken and released since. The compositor (asteroid-launcher) is paused for 2 s so the requests overlap. Run as root on the watch. Prints the dbus_call locks still held.
since=$(date '+%Y-%m-%d %H:%M:%S'); sleep 1
P=$(pidof mce)
set_lpm() { dbus-send --system --type=method_call --dest=com.nokia.mce /com/nokia/mce/request \
  com.nokia.mce.request.set_config objpath:/system/osso/dsm/display/use_low_power_mode variant:boolean:$1; }
L=$(pidof asteroid-launcher)
kill -STOP $L   # a compositor that does not answer yet, as while it starts at boot
set_lpm true; set_lpm false; set_lpm true; set_lpm false
sleep 2; kill -CONT $L
sleep 5
journalctl --no-pager -o cat _PID=$P --since "$since" > /tmp/lpm-overlap.log
echo "requests: $(grep -c send_lpm_request /tmp/lpm-overlap.log)  forgotten: $(grep -c 'forget lpm request' /tmp/lpm-overlap.log)"
grep -oE "wakelock dbus_call_[0-9]+ (obtain|release)" /tmp/lpm-overlap.log | awk '{n[$2]+=($3=="obtain")?1:-1} END {h=0; for (k in n) if (n[k]>0) {printf "held: %s\n", k; h++} print "held total: " h}'
echo "final: $(mcetool | grep -i 'low power')"
