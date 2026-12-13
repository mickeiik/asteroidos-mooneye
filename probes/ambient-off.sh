#!/bin/sh
# ambient-off.sh (probes/): does the ambient face go off when it is disabled while the display is asleep?
# On the cradle nightstand mode keeps the always-on face; a (fake) unplug makes the launcher disable it. With the
# stock compositor plugin the panel stayed in doze (touch driver is_ambient_mode 1, -7 mA instead of -4) until the
# next wake. hwc-patches/0001 turns the panel off when ambient mode is disabled while it dozes.
# Start with the display off in ambient mode (dmesg "change is_ambient_mode to 1" last). Fake unplug for 6 min,
# currlog every 60 s, 4 samples, the touch driver's ambient lines and the compositor's lines of the run.
# Output: /home/ceres/standby/ambient-log.txt and ambient-currlog.txt. Run as root with systemd-run.
D=/home/ceres/standby; L=$D/ambient-log.txt; FU=/sys/devices/platform/battery/fake_unplug
mkdir -p $D
export CURRLOG_HOLD=amb-cl CURRLOG_RELEASE=amb  # currlog drops our lock once its alarm is armed
echo amb > /sys/power/wake_lock
t0=$(date '+%Y-%m-%d %H:%M:%S')
echo "# start $t0 $(sh /tmp/awake.sh)" > $L
echo "before: $(mcetool | grep -E 'Display state|low power mode' | tr -s ' ' | tr '\n' ' ')" >> $L
echo "before: $(dmesg | grep 'mxt: change is_ambient_mode' | tail -1)" >> $L
echo 360 > $FU
sleep 15
echo "fake on +15 s: $(mcetool | grep -E 'Display state|low power mode' | tr -s ' ' | tr '\n' ' ')" >> $L
echo "# touch driver since the unplug:" >> $L
dmesg | grep 'mxt: change is_ambient_mode' | tail -3 >> $L
/tmp/currlog 60 4 > $D/ambient-currlog.txt
echo amb > /sys/power/wake_lock; echo amb-cl > /sys/power/wake_unlock
echo "before fake off: fu=$(cat $FU) $(sh /tmp/awake.sh)" >> $L
echo 0 > $FU
sleep 5
echo "# touch driver at the end:" >> $L
dmesg | grep 'mxt: change is_ambient_mode' | tail -4 >> $L
echo "# launcher and mce:" >> $L
journalctl --no-pager -o short-iso --since "$t0" | grep -E "asteroid-launcher\[|use_low_power_mode|lpm" >> $L
echo "# end $(date)" >> $L
echo amb > /sys/power/wake_unlock
true
