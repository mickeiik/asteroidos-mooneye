#!/bin/sh
# sensorlogd-ab.sh (probes/): what asteroid-sensorlogd (the health logger, from the nightly feed) costs while the
# watch sleeps. Started, it turns on the heart-rate sensor (hub handle 4) and the step counter (15), and both stay on
# with the screen off. The heart-rate sensor is stopped only after a reading with good accuracy, which never comes
# off the wrist, so on the cradle it stays on: the worst case.
# On the cradle under fake_unplug, 2 rounds of three phases: off (sensorlogd stopped), hr+steps (its defaults),
# steps (heartrateSensor/enabled=false). The barometer is off in both (mooneye has none; sensorfw refuses it). Each
# phase settles 60 s (after a 3 min settle at the start), then currlog every 30 s, 8 samples (/home/ceres/standby/slg-<phase>-<round>.txt); the hub's
# enabled list (sensor_hub/enable: bit 4 heart rate, 15 step counter, 27 wrist tilt) and the phone link go to
# slg-log.txt. Ends with sensorlogd stopped and its settings file as found. Copy currlog to /tmp; run as root with
# systemd-run.
D=/home/ceres/standby; L=$D/slg-log.txt; FU=/sys/devices/platform/battery/fake_unplug
. /home/ceres/.config/mooneye-probes.env
E=/sys/devices/virtual/cywee_sensorhub/sensor_hub/enable
CONF=/home/ceres/.config/asteroid/sensorlogd.conf
mkdir -p $D
cp $CONF $D/slg-conf.orig
export CURRLOG_HOLD=slg-cl CURRLOG_RELEASE=slg
lock() { echo slg > /sys/power/wake_lock; echo slg-cl > /sys/power/wake_unlock 2>/dev/null; }
unlock() { echo slg > /sys/power/wake_unlock; }
svc() { systemctl --user -M ceres@ "$@" asteroid-sensorlogd; }
# settings: the found file plus the sensors' enabled keys (QSettings INI)
conf() {
    { cat $D/slg-conf.orig; printf '\n[heartrateSensor]\nenabled=%s\n\n[barometer]\nenabled=false\n' "$1"; } > $CONF
    chown ceres:ceres $CONF
}
phase() {
    svc stop
    case $1 in
        off) ;;
        hr+steps) conf true; svc start ;;
        steps) conf false; svc start ;;
    esac
    /tmp/currlog 60 1 > /dev/null; lock
    echo "$1-$2 $(date +%T) sensorlogd=$(svc is-active) hub=$(cat $E) phone=$(bluetoothctl info $PHONE | grep -c 'Connected: yes')" >> $L
    /tmp/currlog 30 8 > $D/slg-$1-$2.txt; lock
}
lock
echo "# armed $(date)" > $L
echo 2400 > $FU  # seconds; the run takes about 34 min
/tmp/currlog 180 1 > /dev/null; lock  # the first minutes after the unplug read high (5 vs 2 mA in the first run)
for r in 1 2; do
    for p in off hr+steps steps; do phase $p $r; done
done
svc stop
cp $D/slg-conf.orig $CONF; chown ceres:ceres $CONF
echo 0 > $FU
echo "# end $(date) hub=$(cat $E)" >> $L
unlock
true
