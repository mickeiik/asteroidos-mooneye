#!/bin/sh
# sensorlogd-wake.sh (probes/): does a sensorlogd build with BackgroundActivity (src/sensorlogd-src, branch
# mooneye-hr-keepalive, tools/build-sensorlogd.sh) record while the watch sleeps, and does the heart-rate sensor go
# off after its timeout when no reading comes? On the cradle, not worn: the fake unplug stops the charger keeping
# the watch awake (ends by itself after 900 s). Intervals 2 min for heart rate and steps, heart-rate timeout 30 s
# (the default), barometer off. The installed sensorlogd stays stopped (masked); the build runs from /tmp as ceres
# in the unit slg-wake with timestamps in /tmp/slgw-out.txt (standby/ is root's). A wake lock is held only until it has
# started. Every 20 s while the watch is awake, the hub's enabled list goes to slgw-hub.txt (bit 4 heart rate, 15
# step counter). Stop with: systemctl stop slg-wake slg-hub; then put back slgw-conf.orig.
# Usage (root, systemd-run): sensorlogd-wake.sh /tmp/sensorlogd-hrka [INTERVAL_MS=120000]
BIN=${1:-/tmp/sensorlogd-hrka}
IV=${2:-120000}
D=/home/ceres/standby
CONF=/home/ceres/.config/asteroid/sensorlogd.conf
E=/sys/devices/virtual/cywee_sensorhub/sensor_hub/enable
mkdir -p $D
echo slgw > /sys/power/wake_lock
[ -f $D/slgw-conf.orig ] || cp $CONF $D/slgw-conf.orig
{ cat $D/slgw-conf.orig; printf '\n[heartrateSensor]\ninterval=%s\n\n[stepCounter]\ninterval=%s\n\n[barometer]\nenabled=false\n' $IV $IV; } > $CONF
chown ceres:ceres $CONF
echo 900 > /sys/devices/platform/battery/fake_unplug
systemd-run --unit=slg-hub -q sh -c "while true; do echo \"\$(date +%T) \$(cat $E)\"; sleep 20; done > $D/slgw-hub.txt"
systemd-run --uid=ceres --unit=slg-wake -q -E XDG_RUNTIME_DIR=/run/user/1000 \
    -E DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus \
    -E 'QT_MESSAGE_PATTERN=%{time yyyy-MM-dd hh:mm:ss.zzz} %{message}' \
    sh -c "$BIN > /tmp/slgw-out.txt 2>&1"
sleep 3
echo "# started $(date +%T) pid $(pidof $(basename $BIN))" > $D/slgw-log.txt
echo slgw > /sys/power/wake_unlock
