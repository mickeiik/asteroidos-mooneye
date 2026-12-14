#!/bin/sh
# sensorlogd-cost.sh (probes/): what the sensorlogd build with BackgroundActivity and the heart-rate timeout
# (src/sensorlogd-src, branch mooneye-hr-keepalive) costs off the wrist at its defaults (heart rate and steps every
# 10 min, heart-rate timeout 30 s, barometer off: mooneye has none). Each heart-rate recording then wakes the watch
# and keeps it and the sensor on for 30 s before giving up.
# On the cradle under fake_unplug (5400 s), after a 3 min settle: off 20 min, sensorlogd 40 min, off 20 min, currlog
# every 20 s (/home/ceres/standby/slgc-<phase>.txt). The build runs from /tmp as ceres in the unit slg-cost (output
# in /tmp/slgc-out.txt). Ends with it stopped and the settings file as found. Copy currlog to /tmp; run as root with
# systemd-run: sensorlogd-cost.sh /tmp/sensorlogd-hrka
BIN=${1:-/tmp/sensorlogd-hrka}
D=/home/ceres/standby; L=$D/slgc-log.txt; FU=/sys/devices/platform/battery/fake_unplug
. /home/ceres/.config/mooneye-probes.env
E=/sys/devices/virtual/cywee_sensorhub/sensor_hub/enable
CONF=/home/ceres/.config/asteroid/sensorlogd.conf
mkdir -p $D
cp $CONF $D/slgc-conf.orig
export CURRLOG_HOLD=slgc-cl CURRLOG_RELEASE=slgc
lock() { echo slgc > /sys/power/wake_lock; echo slgc-cl > /sys/power/wake_unlock 2>/dev/null; }
unlock() { echo slgc > /sys/power/wake_unlock; }
note() { echo "$1 $(date +%T) sensorlogd=$(systemctl is-active slg-cost) hub=$(cat $E) phone=$(bluetoothctl info $PHONE | grep -c 'Connected: yes')" >> $L; }
lock
echo "# armed $(date)" > $L
{ cat $D/slgc-conf.orig; printf '\n[barometer]\nenabled=false\n'; } > $CONF
chown ceres:ceres $CONF
echo 5400 > $FU  # seconds; the run takes about 83 min
/tmp/currlog 180 1 > /dev/null; lock
note off-1; /tmp/currlog 20 60 > $D/slgc-off-1.txt; lock
systemd-run --uid=ceres --unit=slg-cost -q -E XDG_RUNTIME_DIR=/run/user/1000 \
    -E DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus \
    -E 'QT_MESSAGE_PATTERN=%{time yyyy-MM-dd hh:mm:ss.zzz} %{message}' sh -c "$BIN > /tmp/slgc-out.txt 2>&1"
sleep 3
note sensorlogd; /tmp/currlog 20 120 > $D/slgc-sensorlogd.txt; lock
systemctl stop slg-cost
note off-2; /tmp/currlog 20 60 > $D/slgc-off-2.txt; lock
cp $D/slgc-conf.orig $CONF; chown ceres:ceres $CONF
echo 0 > $FU
echo "# end $(date) hub=$(cat $E)" >> $L
unlock
true
