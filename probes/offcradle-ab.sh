#!/bin/sh
# offcradle-ab.sh: one off-cradle session, debug kernel, screen off. currlog samples the current every 15 s for the
# whole session (/tmp/ab-currlog.txt). First the drop-other-BSS A/B (rfcr-ab.sh: 4 rounds of 10 min clear / set),
# then DTIM: 2 rounds of 10 min each with the AP's DTIM period (0), 4 and 10, bit 17 set. Phase boundaries with
# awake.sh counters in /tmp/rfcr-ab.txt and /tmp/dtim-ab.txt. Ends with DTIM 0 and bit 17 set.
O=/tmp/dtim-ab.txt; A=/tmp/awake.sh; BS=/tmp/bsleep
rm -f /tmp/rfcr-ab.txt $O
charging() { for f in /sys/class/power_supply/*/online; do [ "$(cat $f)" = 1 ] && return 0; done; return 1; }
while charging; do sleep 5; done
/tmp/currlog 15 640 > /tmp/ab-currlog.txt &
CL=$!
sh /tmp/rfcr-ab.sh 4 600
echo "# start $(date)" > $O
i=0; while [ $i -lt 2 ]; do
	for n in 0 4 10; do
		mtk-wifi-cmd wlan0 "DTIM $n" > /dev/null
		echo "begin dtim=$n $(sh $A)" >> $O
		$BS 600
		echo "end dtim=$n $(sh $A)" >> $O
	done
	i=$((i+1))
done
mtk-wifi-cmd wlan0 "DTIM 0" > /dev/null
echo "# end $(date) $(dmesg | grep 'mwl: dtim set' | tail -n 1)" >> $O
kill $CL
