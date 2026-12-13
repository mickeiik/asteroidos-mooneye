#!/bin/sh
# fu-mce.sh (probes/): does mce see a fake unplug when the watch suspends right after it?
# On 2026-12-13 19:16 (probes/wifi-func-ab.sh) the watch suspended right after fake_unplug went on, and mce kept
# charger_state on (so nightstand kept the dim face) until a real unplug at 19:20. mce sets the charger on when any
# charger device reports online/present or any battery reports "Full". This logs every power supply's status,
# online and present, and mce's charger and battery state, before the fake unplug and after each 30 s sleep.
# On the cradle, watch idle. Output: /home/ceres/standby/fumce-log.txt. Run as root with systemd-run.
D=/home/ceres/standby; L=$D/fumce-log.txt; FU=/sys/devices/platform/battery/fake_unplug; P=/sys/class/power_supply
mkdir -p $D
export CURRLOG_HOLD=fumce-cl CURRLOG_RELEASE=fumce
lock() { echo fumce > /sys/power/wake_lock; echo fumce-cl > /sys/power/wake_unlock 2>/dev/null; }
snap() {
  s="$1 $(date +%T)"
  for d in $P/*; do
    s="$s | $(basename $d): st=$(cat $d/status 2>/dev/null) on=$(cat $d/online 2>/dev/null) pr=$(cat $d/present 2>/dev/null)"
  done
  echo "$s | mce: $(mcetool | grep -E '^(Charger state|Battery status|Use low power mode)' | tr -s ' ' | tr '\n' ' ')" >> $L
}
lock
t0=$(date '+%Y-%m-%d %H:%M:%S')
echo "# start $t0" > $L
snap before
echo 300 > $FU
i=1
while [ $i -le 6 ]; do
  /tmp/currlog 30 1 > /dev/null; lock
  snap "sleep$i"
  i=$((i + 1))
done
echo 0 > $FU
sleep 5
snap after
echo "# mce:" >> $L
journalctl --no-pager -o short-iso --since "$t0" | grep -E "mcebat_update|fake_unplug|chrdet" >> $L
echo "# end $(date)" >> $L
echo fumce > /sys/power/wake_unlock
true
