#!/bin/sh
# hr-rail-ab.sh (probes/): do the heart-rate sensor's rails cost anything while the watch sleeps?
# The sensor hub driver (CwMcuSensor.c, CWMCU_probe) turns on VCN33 (3.3 V, through its "BT" enable bit,
# "hrsensorcore") and VGP3 (1.8 V, "hrsensorio") at boot and never turns them off. Phases: on (as booted) and off
# (MT6323 ANALDO_CON16 0x416: RG_VCN33_EN_BT bit 7 cleared, 0x90 -> 0x10; DIGLDO_CON9 0x50E: RG_VGP3_EN bit 15
# cleared, 0x8000 -> 0x0000), two rounds; 60 s settle, then currlog every 30 s, 10 samples
# (/home/ceres/standby/hrr-<phase>.txt). Ends with both rails on. On the cradle under fake_unplug, S10+ connected.
# The register values before, during and after are in hrr-log.txt, the sensor hub's kernel messages in
# hrr-dmesg.txt (journal). Run as root with systemd-run.
D=/home/ceres/standby; L=$D/hrr-log.txt; FU=/sys/devices/platform/battery/fake_unplug
PA=/sys/devices/platform/mt-pmic/pmic_access
mkdir -p $D
export CURRLOG_HOLD=hrr-cl CURRLOG_RELEASE=hrr  # currlog drops our lock once its alarm is armed
lock() { echo hrr > /sys/power/wake_lock; echo hrr-cl > /sys/power/wake_unlock 2>/dev/null; }
unlock() { echo hrr > /sys/power/wake_unlock; }
rd() { echo $1 > $PA; printf '%s=0x%x ' $1 $(cat $PA); }
regs() { rd 0416; rd 0418; rd 050E; }
rails() { # $1 on|off
	if [ $1 = off ]; then echo "0416 0010" > $PA; echo "050E 0000" > $PA
	else echo "0416 0090" > $PA; echo "050E 8000" > $PA; fi
}
lock
echo "# armed $(date) $(regs)" > $L
T0=$(date "+%Y-%m-%d %H:%M:%S")
echo 3000 > $FU
/tmp/currlog 120 1 > /dev/null; lock
phase() { # $1 on|off, $2 label
	rails $1
	/tmp/currlog 60 1 > /dev/null; lock
	echo "begin $2 $(date +%T) fu=$(cat $FU) $(regs) $(sh /tmp/awake.sh)" >> $L
	/tmp/currlog 30 10 > $D/hrr-$2.txt; lock
	echo "end $2 $(date +%T) fu=$(cat $FU) $(regs) $(sh /tmp/awake.sh)" >> $L
}
for r in 1 2; do
	phase on on-$r
	phase off off-$r
done
rails on
echo 0 > $FU
journalctl -k --no-pager --since "$T0" | grep -i 'cwmcu\|cywee\|sensorhub\|sensor_hub\|i2c' > $D/hrr-dmesg.txt
echo "# end $(date) $(regs)" >> $L
unlock
true
