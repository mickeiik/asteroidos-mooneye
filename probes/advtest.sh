# advtest.sh ADV_INTERVAL(0.625 ms units) OFF_SECONDS: Bluetooth off for OFF_SECONDS (as in a reboot), on again with
# that advertising interval; how long until the phone reconnects (max 600 s).
# advtest.sh (probes/): run as root on the watch (systemd-run, it drops the phone link). The phone address is hard-coded.
. /home/ceres/.config/mooneye-probes.env; PH=$PHONE; D=/sys/kernel/debug/bluetooth/hci0
echo advtest > /sys/power/wake_lock
echo $1 > $D/adv_max_interval; echo $1 > $D/adv_min_interval; echo $1 > $D/adv_max_interval
bluetoothctl power off > /dev/null; sleep $2; bluetoothctl power on > /dev/null; t0=$(date +%s)
while [ $(( $(date +%s) - t0 )) -lt 600 ]; do bluetoothctl info $PH | grep -q "Connected: yes" && break; sleep 1; done
echo "adv=$1 off=$2s reconnect=$(( $(date +%s) - t0 ))s $(bluetoothctl info $PH | grep -m1 Connected) adv_now=$(cat $D/adv_min_interval)-$(cat $D/adv_max_interval)"
echo advtest > /sys/power/wake_unlock
