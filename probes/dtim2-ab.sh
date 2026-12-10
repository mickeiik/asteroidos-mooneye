#!/bin/sh
# dtim2-ab.sh (probes/): one off-cradle session, debug kernel (debug 0008: DTIM command), screen off, phone link as in
# daily use. Waits until the watch is off the charger, then currlog every 15 s for the whole session
# (/tmp/dtim2-currlog.txt) and phases of 8 min with awake.sh counters at their ends (/tmp/dtim2-ab.txt):
# 2 rounds of the Wi-Fi chip waking every 10 beacons (patch 0008, override 0), 20 and 30, then 8 min with Wi-Fi
# disabled. Ends with override 0 and Wi-Fi enabled. Copy to /tmp on the watch with awake.sh, bsleep and currlog;
# run as root (systemd-run).
O=/tmp/dtim2-ab.txt; A=/tmp/awake.sh; BS=/tmp/bsleep; T=480
charging() { for f in /sys/class/power_supply/*/online; do [ "$(cat $f)" = 1 ] && return 0; done; return 1; }
while charging; do sleep 5; done
sleep 60
echo "# start $(date)" > $O
/tmp/currlog 15 400 > /tmp/dtim2-currlog.txt &
CL=$!
i=0; while [ $i -lt 2 ]; do
	for n in 0 20 30; do
		mtk-wifi-cmd wlan0 "DTIM $n" > /dev/null
		c=dtim$n; [ $n = 0 ] && c=dtim10
		echo "begin $c $(sh $A)" >> $O
		$BS $T
		echo "end $c $(sh $A)" >> $O
	done
	i=$((i+1))
done
mtk-wifi-cmd wlan0 "DTIM 0" > /dev/null
connmanctl disable wifi > /dev/null
echo "begin wifioff $(sh $A)" >> $O
$BS $T
echo "end wifioff $(sh $A)" >> $O
connmanctl enable wifi > /dev/null
echo "# end $(date) $(dmesg | grep 'mwl: dtim set' | tail -n 1)" >> $O
kill $CL
