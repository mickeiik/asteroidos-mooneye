#!/bin/sh
# Battery drain logger for the watch. Run as root, e.g.
#   systemd-run --unit=battlog /home/ceres/battlog.sh
# Every INTERVAL seconds it appends one line to $DIR/batt.log and saves a copy of the kernel's wakeup sources
# (debugfs) as $DIR/ws-<epoch>, so per-source wakeups can be diffed later on the PC (tools/battlog-report.py).
# Do not read /sys/power/wakeup_count here: it blocks while a wakeup event is in progress.
DIR=${DIR:-/var/log/battlog}
INTERVAL=${INTERVAL:-300}
G=/sys/class/power_supply/bq27421-0
mkdir -p "$DIR"
while true; do
    now=$(date +%s)
    up=$(cut -d' ' -f1 /proc/uptime)
    # Sum of all CPU time columns of the first "cpu" line, in USER_HZ; only grows while the system is awake.
    cpu=$(awk '/^cpu /{s=0; for(i=2;i<=8;i++) s+=$i; print s; exit}' /proc/stat)
    susp=$(awk '/^success:/{print $2}' /sys/kernel/debug/suspend_stats)
    usb=$(cat /sys/class/power_supply/usb/online)
    disp=$(cat /sys/class/leds/lcd-backlight/brightness)
    le=$(hcitool con 2>/dev/null | grep -c LE)
    echo "$now up=$up cpu=$cpu susp=$susp charge=$(cat $G/charge_now) cur=$(cat $G/current_now)" \
         "cap=$(cat $G/capacity) mv=$(($(cat $G/voltage_now) / 1000)) usb=$usb bl=$disp le=$le" >> "$DIR/batt.log"
    cat /sys/kernel/debug/wakeup_sources > "$DIR/ws-$now"
    sleep "$INTERVAL"
done
