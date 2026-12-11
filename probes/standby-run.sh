#!/bin/sh
# standby-run.sh (probes/): the watch's standby floor in the planned daily setup: screen off (always-on face
# disabled, tilt-to-wake on), Wi-Fi off, GPS off (mnld and its timers stopped before this starts), phone connected
# over Bluetooth. Off the cradle, so with no remote access: everything is written to /home/ceres/standby and read
# back on the cradle. Runs until the gauge stops reporting Discharging (back on the cradle), then turns Wi-Fi, mnld
# and the GPS timers back on.
#   currlog.txt          currlog every 10 min (current in the second before the wake, gauge charge)
#   wakeup_sources.txt   awake.sh counters (with RemainingCapacity), suspend stats and wakeup sources: at the start,
#                        after the trace, every 30 min, at the end
#   interrupts.txt       /proc/interrupts at the same points
#   trace.txt            20 min of power/sched/irq events (trace-wakes.sh) after a 2 min settle: probes/wakes.py
# Copy to /tmp on the watch with awake.sh, bsleep, currlog and trace-wakes.sh; run as root (systemd-run).
D=/home/ceres/standby; T=/tmp; G=/sys/class/power_supply/bq27421-0
mkdir -p $D
snap() { # $1 label
	{ echo "### $1 $(date +%s) $(sh $T/awake.sh)"; sed -n 1,3p /sys/kernel/debug/suspend_stats
	  cat /sys/kernel/debug/wakeup_sources; } >> $D/wakeup_sources.txt
	{ echo "### $1 $(date +%s)"; cat /proc/interrupts; } >> $D/interrupts.txt
}
echo "# start $(date)" > $D/log.txt
connmanctl disable wifi >> $D/log.txt 2>&1
$T/bsleep 120
snap start
$T/currlog 600 300 > $D/currlog.txt &
CL=$!
sh $T/trace-wakes.sh 1200
cp /run/trace.txt $D/trace.txt
snap trace-end
st=Discharging
while [ "$st" = Discharging ]; do
	$T/bsleep 1800
	st=$(cat $G/status)
	snap "loop $st"
done
kill $CL
connmanctl enable wifi >> $D/log.txt 2>&1
setprop ctl.start mnld
systemctl start mooneye-gps-epo.timer mooneye-gps-guard.timer
echo "# end $(date) status=$st" >> $D/log.txt
true
