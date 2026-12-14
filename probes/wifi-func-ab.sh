#!/bin/sh
# wifi-func-ab.sh (probes/): does the combo chip's Wi-Fi function cost anything while Wi-Fi is "off"?
# With Wi-Fi off in connman, wlan0 is only down: mooneye-wifi-on powered the chip's Wi-Fi function at boot
# (/dev/wmtWifi), and the WMT status keeps showing it on ("w:2"). The Bluetooth link costs 2 mA (4 vs 2 mA) that
# its radio events don't explain; the chip only clocks down when every function lets it.
# On the cradle under fake_unplug, phone connected at start. Phases (currlog every 60 s, 8 samples each):
#   base   link up, Wi-Fi function on (as now)
#   wfoff  link up, Wi-Fi function off (echo 0 > /dev/wmtWifi)
#   btoff  Wi-Fi function off, Bluetooth powered off (bluetoothctl power off: keeps the bond)
# then Bluetooth back on, Wi-Fi function back on (echo 1), WMT status lines of the run.
# Output: /home/ceres/standby/wf-*. Run as root with systemd-run.
D=/home/ceres/standby; L=$D/wf-log.txt; FU=/sys/devices/platform/battery/fake_unplug; . /home/ceres/.config/mooneye-probes.env
mkdir -p $D
export CURRLOG_HOLD=wf-cl CURRLOG_RELEASE=wf  # currlog drops our lock once its alarm is armed
lock() { echo wf > /sys/power/wake_lock; echo wf-cl > /sys/power/wake_unlock 2>/dev/null; }
conn() { bluetoothctl info $PHONE | grep -c 'Connected: yes'; }
wlan() { [ -e /sys/class/net/wlan0 ] && echo wlan0 || echo no-wlan0; }
mark() { echo "wifi-func-ab: $1" > /dev/kmsg; echo "$1 $(date +%T) conn=$(conn) $(wlan) $(sh /tmp/awake.sh)" >> $L; }
lock
t0=$(date '+%Y-%m-%d %H:%M:%S')
echo "# armed $t0" > $L
until [ "$(conn)" -gt 0 ]; do sleep 3; done
echo 3600 > $FU
/tmp/currlog 60 2 > /dev/null; lock
phase() { mark "begin $1"; /tmp/currlog 60 8 > $D/wf-$1.txt; lock; mark "end $1"; }
phase base
echo 0 > /dev/wmtWifi; sleep 5
/tmp/currlog 60 1 > /dev/null; lock
phase wfoff
bluetoothctl power off > /dev/null; sleep 3
/tmp/currlog 60 1 > /dev/null; lock
phase btoff
bluetoothctl power on > /dev/null
t=$(date +%s); until [ "$(conn)" -gt 0 ] || [ $(( $(date +%s) - t )) -gt 400 ]; do sleep 3; done
echo 1 > /dev/wmtWifi; sleep 5
mark restored
echo 0 > $FU
journalctl -k --no-pager -o short-monotonic --since "$t0" | grep -E "wifi-func-ab:|func_state|WIFI_write" > $D/wf-dmesg.txt
echo "# end $(date) conn=$(conn) $(wlan)" >> $L
echo wf > /sys/power/wake_unlock
true
