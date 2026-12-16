#!/bin/sh
# vusb-ab.sh (probes/): does the USB PHY's VUSB LDO stay on on battery, and what does it cost?
# mt_usb_init() calls hwPowerOn(LDO_VUSB, "VUSB_LDO") at boot and never powers it down; hw_charger_type_detection()
# releases only its own reference, so DIGLDO_CON2 (0x502) bit 14 (RG_VUSB_EN) stays 1 off the cradle as well.
# Under fake_unplug (USB already disconnected) toggle bit 14 off and back on, two rounds of on/off, 60 s settle,
# currlog every 30 s, 8 samples per phase (/home/ceres/standby/vusb-<phase>.txt). Ends with VUSB on and the fake
# unplug off. Stop sensorlogd first (it would wake 10 min into the run); run as root with systemd-run.
D=/home/ceres/standby; L=$D/vusb-log.txt; FU=/sys/devices/platform/battery/fake_unplug
PA=/sys/devices/platform/mt-pmic/pmic_access
mkdir -p $D
export CURRLOG_HOLD=vusb-cl CURRLOG_RELEASE=vusb
lock() { echo vusb > /sys/power/wake_lock; echo vusb-cl > /sys/power/wake_unlock 2>/dev/null; }
unlock() { echo vusb > /sys/power/wake_unlock; }
rd() { echo $1 > $PA; printf '%s=0x%x ' $1 $(cat $PA); }
vusb() { if [ $1 = off ]; then echo "0502 8001" > $PA; else echo "0502 c001" > $PA; fi; }
sleep 5
lock
echo "# armed $(date) $(rd 0502) status=$(cat /sys/devices/platform/mt-pmic/LDO_VUSB_STATUS)" > $L
echo 1800 > $FU
# The launcher's nightstand delay counts awake time only: hold the lock 8 s so it turns the dim face off before
# the first phase, or the first minutes read 3 mA high (nightstand ambient face).
sleep 8
/tmp/currlog 60 1 > /dev/null; lock
phase() { # $1 on|off, $2 label
	vusb $1
	/tmp/currlog 30 1 > /dev/null; lock
	echo "begin $2 $(date +%T) fu=$(cat $FU) $(rd 0502) status=$(cat /sys/devices/platform/mt-pmic/LDO_VUSB_STATUS) $(sh /tmp/awake.sh)" >> $L
	/tmp/currlog 30 8 > $D/vusb-$2.txt; lock
	echo "end $2 $(date +%T) fu=$(cat $FU) $(rd 0502) status=$(cat /sys/devices/platform/mt-pmic/LDO_VUSB_STATUS) $(sh /tmp/awake.sh)" >> $L
}
for r in 1 2; do
	phase on on-$r
	phase off off-$r
done
vusb on
echo 0 > $FU
echo "# end $(date) $(rd 0502) status=$(cat /sys/devices/platform/mt-pmic/LDO_VUSB_STATUS)" >> $L
unlock
true
