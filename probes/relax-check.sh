#!/bin/sh
# relax-check.sh (probes/): does the gauge status stay "Discharging" through a long quiet sleep without a charger?
# On 2026-12-13 07:52 (build #35) the bq27421 cleared DSG after a 30 min sleep, the driver reported "Charging", and
# mce lit the screen for a charger that wasn't there. Build #38 reports Discharging whenever no charger is present
# and logs "no charger, DSG clear/set" when the gauge flag changes. On the cradle under fake_unplug, phone connected:
# currlog every 300 s, 16 samples (80 min), then the kernel lines and mce's charger_state changes of the run.
# Output: /home/ceres/standby/relax-log.txt and relax-currlog.txt. Run as root with systemd-run.
D=/home/ceres/standby; L=$D/relax-log.txt; FU=/sys/devices/platform/battery/fake_unplug; B=/sys/class/power_supply
mkdir -p $D
export CURRLOG_HOLD=relax-cl CURRLOG_RELEASE=relax  # currlog drops our lock once its alarm is armed
echo relax > /sys/power/wake_lock
t0=$(date '+%Y-%m-%d %H:%M:%S')
echo "# start $t0 $(sh /tmp/awake.sh)" > $L
echo 5400 > $FU
sleep 5
echo "fake on: gauge=$(cat $B/bq27421-0/status) battery=$(cat $B/battery/status)" >> $L
/tmp/currlog 300 16 > $D/relax-currlog.txt
echo relax > /sys/power/wake_lock; echo relax-cl > /sys/power/wake_unlock
echo "before fake off: gauge=$(cat $B/bq27421-0/status) fu=$(cat $FU) $(sh /tmp/awake.sh)" >> $L
echo 0 > $FU
sleep 5
echo "fake off: gauge=$(cat $B/bq27421-0/status) battery=$(cat $B/battery/status)" >> $L
echo "# kernel:" >> $L; dmesg | grep -E "no charger, DSG|fake_unplug\]" >> $L
echo "# mce:" >> $L
journalctl --no-pager -o short-iso --since "$t0" | grep -E "charger_state:|bq27421-0.POWER_SUPPLY_STATUS" >> $L
echo "# end $(date)" >> $L
echo relax > /sys/power/wake_unlock
true
