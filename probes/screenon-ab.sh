#!/bin/sh
# screenon-ab.sh (probes/): what the watch draws with the screen on. One off-cradle session, release kernel, Wi-Fi
# and the phone link as in daily use, watch lying still (nobody touching it). currlog every 15 s for the whole
# session (/tmp/screenon-currlog.txt) and phases of 3 min with awake.sh counters at their ends (/tmp/screenon-ab.txt),
# 2 rounds of: always-on face (screen off, brightness 70), screen on at panel brightness 70, 150 and 255 (the
# launcher's watch face, kept on by mce's never-blank setting; its stay-on blank inhibit does not hold: the screen
# blanked after about 11 s, from the lock screen's timeout). Brightness is the panel's 0x51 level (sysfs
# lcd-backlight); mce's own setting is 30 %, which gives 114. Ends with never-blank off and the always-on face back
# at 70. Copy to /tmp on the watch with awake.sh, bsleep and currlog; run as root (systemd-run).
O=/tmp/screenon-ab.txt; A=/tmp/awake.sh; BS=/tmp/bsleep; T=180; BL=/sys/class/leds/lcd-backlight/brightness
pm() { dmesg | grep POWER_MODE | tail -n 1 | sed 's/.*POWER_MODE: //'; }
phase() { # $1 condition, $2 brightness, $3 on|aod
	mcetool -U > /dev/null; sleep 2; echo $2 > $BL
	if [ $3 = on ]; then mcetool -j enabled > /dev/null; else mcetool -j disabled > /dev/null; mcetool -n > /dev/null; fi
	sleep 3
	echo "begin $1 $(sh $A) bl=$(cat $BL) mode=$(pm | tr ' ' _)" >> $O
	$BS $T
	echo "end $1 $(sh $A) bl=$(cat $BL) mode=$(pm | tr ' ' _)" >> $O
}
echo "# start $(date)" > $O
/tmp/currlog 15 200 > /tmp/screenon-currlog.txt &
CL=$!
i=0; while [ $i -lt 2 ]; do
	phase aod 70 aod
	phase on70 70 on
	phase on150 150 on
	phase on255 255 on
	i=$((i+1))
done
mcetool -j disabled > /dev/null
mcetool -U > /dev/null; sleep 2; echo 70 > $BL; mcetool -n > /dev/null
echo "# end $(date)" >> $O
kill $CL
