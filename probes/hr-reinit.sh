#!/bin/sh
# hr-reinit.sh (probes/): after hr-rail-ab.sh power-cycled the heart-rate sensor, the watch drew -12 mA asleep.
# Does activating and deactivating the heart-rate sensors through the HAL (the hub then configures the chip) bring
# it back? On the cradle under fake_unplug: 60 s settle, currlog every 30 s, 6 samples (hri-before.txt); stop
# sensorfwd, sensor-probe heart-rate touch (5) and heart rate (4) for 8 s each, start sensorfwd; again
# (hri-after.txt). Log in hri-log.txt. Run as root with systemd-run.
D=/home/ceres/standby; L=$D/hri-log.txt; FU=/sys/devices/platform/battery/fake_unplug
mkdir -p $D
export CURRLOG_HOLD=hri-cl CURRLOG_RELEASE=hri
lock() { echo hri > /sys/power/wake_lock; echo hri-cl > /sys/power/wake_unlock 2>/dev/null; }
unlock() { echo hri > /sys/power/wake_unlock; }
lock
echo "# armed $(date)" > $L
echo 1200 > $FU
/tmp/currlog 60 1 > /dev/null; lock
/tmp/currlog 30 6 > $D/hri-before.txt; lock
systemctl stop sensorfwd
echo "touch: $(/tmp/sensor-probe 5 8 2>&1 | grep 'sensor=5 ' | sed -n 1p)" >> $L
echo "hr: $(/tmp/sensor-probe 4 8 2>&1 | grep -c 'sensor=4 ') events" >> $L
systemctl start sensorfwd
echo "sensorfwd $(systemctl is-active sensorfwd) $(date +%T)" >> $L
/tmp/currlog 60 1 > /dev/null; lock
/tmp/currlog 30 6 > $D/hri-after.txt; lock
echo 0 > $FU
echo "# end $(date)" >> $L
unlock
true
