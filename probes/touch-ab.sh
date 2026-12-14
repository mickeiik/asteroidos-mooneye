#!/bin/sh
# touch-ab.sh (probes/): what the touch controller's double-tap wake costs while the watch sleeps. With
# double_click_wake_enable = 1 (the driver's default), the maXTouch is left in "partial deep sleep" when the screen
# goes off (T7 ACTV/IDLE acquisition 48 ms, atmel_mxt.c mxt_stop) and keeps scanning for a tap; with 0 it is put in
# full deep sleep (T7 0/0, no scanning, its interrupt masked). The setting is applied by the driver at the next screen
# off, so each phase blanks the screen once after writing it.
# Off the cradle, lying still, phone connected, Wi-Fi/GPS/always-on face off, gauge sleep off and deadband 1 mA
# (gauge-dm). Waits for the phone link and for the watch to leave the cradle, then 2 rounds of: gesture on, gesture off;
# each phase settles 60 s, then currlog every 30 s, 14 samples (/home/ceres/standby/touch-<phase>-<round>.txt).
# Ends with the gesture back on (as found). Copy to /tmp on the watch with awake.sh and currlog; run as root
# (systemd-run).
. /home/ceres/.config/mooneye-probes.env  # PHONE=<phone-bt-address>, kept out of git
D=/home/ceres/standby; G=/sys/class/power_supply/bq27421-0
F=/sys/devices/platform/mt-i2c.0/i2c-0/0-004a/double_click_wake_enable
mkdir -p $D; L=$D/touch-log.txt
echo "# armed $(date) $(cat $F)" > $L
# Autosleep freezes this script whenever no wake lock is held, and with the phone quiet nothing may wake the watch
# for half an hour. So the script holds the touch-ab wake lock all the time, except while currlog runs: currlog's
# alarm timer wakes the watch, and with CURRLOG_HOLD it takes a 10 s wake lock before exiting, so the next
# command runs before the watch can suspend again (bsleep would wait for some other wake).
export CURRLOG_HOLD=touch-ab-cl CURRLOG_RELEASE=touch-ab  # currlog drops our lock once its alarm is armed
lock() { echo touch-ab > /sys/power/wake_lock; echo touch-ab-cl > /sys/power/wake_unlock 2>/dev/null; }
unlock() { echo touch-ab > /sys/power/wake_unlock; }
wait_s() { /tmp/currlog $1 1 > /dev/null; lock; }
lock
until bluetoothctl info $PHONE | grep -q "Connected: yes"; do sleep 3; done
until [ "$(cat $G/status)" = Discharging ]; do sleep 2; done
echo "# off the cradle, phone connected $(date)" >> $L
wait_s 60
phase() { # $1 0|1, $2 label
	echo $1 > $F
	mcetool -U > /dev/null; sleep 2; mcetool -n > /dev/null
	wait_s 60
	echo "begin $2 $(date +%T) $(cat $F) aod=$(mcetool | grep -c 'Use low power mode: *enabled') $(sh /tmp/awake.sh)" >> $L
	/tmp/currlog 30 14 > $D/touch-$2.txt; lock
	echo "end $2 $(date +%T) $(sh /tmp/awake.sh) wl=$(cat /sys/power/wake_lock)" >> $L
}
for r in 1 2; do
	phase 1 on-$r
	phase 0 off-$r
done
echo 1 > $F
mcetool -U > /dev/null; sleep 2; mcetool -n > /dev/null
echo "# end $(date) phone=$(bluetoothctl info $PHONE | grep -c 'Connected: yes')" >> $L
unlock
true
