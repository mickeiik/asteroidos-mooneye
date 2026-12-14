#!/bin/sh
# fu-ab.sh (probes/): does a measurement under fake_unplug (kernel patch 0012) on the cradle match one really off the
# cradle? Same kernel, phone (S10+) connected, screen off, lying still. Phase "fake": on the cradle, fake_unplug on,
# settle 60 s, currlog every 30 s, 14 samples, then fake_unplug ended by the script. Phase "real": waits for the watch
# to be lifted off the cradle, settles 60 s, the same currlog. Then waits for it to be back on the cradle. Logs the
# deep idle count, suspends and awake time per phase (/home/ceres/standby/fu-ab*.txt). Run as root with systemd-run.
D=/home/ceres/standby; L=$D/fu-ab.txt; P=/sys/class/power_supply; FU=/sys/devices/platform/battery/fake_unplug
. /home/ceres/.config/mooneye-probes.env
mkdir -p $D
export CURRLOG_HOLD=fu-ab-cl CURRLOG_RELEASE=fu-ab  # currlog drops our lock once its alarm is armed
lock() { echo fu-ab > /sys/power/wake_lock; echo fu-ab-cl > /sys/power/wake_unlock 2>/dev/null; }
unlock() { echo fu-ab > /sys/power/wake_unlock; }
wait_s() { /tmp/currlog $1 1 > /dev/null; lock; }
dp() { awk -F'[]=,[]' '/^dpidle_cnt/ {s += $4} END {print s}' /sys/power/idle_state; }
st() { echo "$1 $(date +%T) fu=$(cat $FU) usb=$(cat $P/usb/online) bat=$(cat $P/battery/status) dp=$(dp)" \
	"phone=$(bluetoothctl info $PHONE | grep -c 'Connected: yes') $(sh /tmp/awake.sh) wl=$(cat /sys/power/wake_lock)" >> $L; }
lock
echo "# armed $(date)" > $L
until bluetoothctl info $PHONE | grep -q "Connected: yes"; do sleep 3; done
mcetool -n > /dev/null
echo 540 > $FU
wait_s 60
st begin-fake
/tmp/currlog 30 14 > $D/fu-ab-fake.txt; lock
st end-fake
echo 0 > $FU
until [ "$(cat $P/usb/online)" = 1 ]; do sleep 1; done
sleep 5
echo "# waiting for the lift $(date +%T)" >> $L
until [ "$(cat $P/usb/online)" = 0 ]; do sleep 1; done
echo "# lifted $(date +%T)" >> $L
mcetool -n > /dev/null
wait_s 60
st begin-real
/tmp/currlog 30 14 > $D/fu-ab-real.txt; lock
st end-real
echo "# measured, waiting for the cradle $(date +%T)" >> $L
until [ "$(cat $P/usb/online)" = 1 ]; do sleep 1; done
echo "# back on the cradle $(date +%T)" >> $L
unlock
true
