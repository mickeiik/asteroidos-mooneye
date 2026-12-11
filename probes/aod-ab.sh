#!/bin/sh
# aod-ab.sh (probes/): one off-cradle session, release kernel, screen off, Wi-Fi and the phone link as in daily use.
# What the always-on display costs. Waits until the watch is off the charger, then currlog every 15 s for the
# whole session (/tmp/aod-currlog.txt) and phases of 8 min with awake.sh counters at their ends (/tmp/aod-ab.txt),
# 2 rounds of: always-on face at panel brightness 70 (what mce leaves it at after the screen timeout), at 20, and
# the display fully off (mce low-power mode disabled). Each phase starts by unblanking the screen for 2 s, setting
# the brightness and blanking again (the panel driver ignores brightness writes while the always-on face is up).
# Ends with low-power mode enabled and the always-on face back. Copy to /tmp on the watch with awake.sh, bsleep and
# currlog; run as root (systemd-run).
O=/tmp/aod-ab.txt; A=/tmp/awake.sh; BS=/tmp/bsleep; T=480; BL=/sys/class/leds/lcd-backlight/brightness
charging() { for f in /sys/class/power_supply/*/online; do [ "$(cat $f)" = 1 ] && return 0; done; return 1; }
phase() { # $1 condition, $2 low-power mode, $3 brightness
	mcetool --set-low-power-mode=$2 > /dev/null
	mcetool -U > /dev/null; sleep 2; echo $3 > $BL; mcetool -n > /dev/null; sleep 3
	echo "begin $1 $(sh $A) bl=$(cat $BL) $(dmesg | grep POWER_MODE | tail -n 1 | sed 's/.*POWER_MODE: //')" >> $O
	$BS $T
	echo "end $1 $(sh $A)" >> $O
}
while charging; do sleep 5; done
sleep 60
echo "# start $(date)" > $O
/tmp/currlog 15 300 > /tmp/aod-currlog.txt &
CL=$!
i=0; while [ $i -lt 2 ]; do
	phase aod70 enabled 70
	phase aod20 enabled 20
	phase off disabled 70
	i=$((i+1))
done
mcetool --set-low-power-mode=enabled > /dev/null
mcetool -U > /dev/null; sleep 2; echo 70 > $BL; mcetool -n > /dev/null
echo "# end $(date)" >> $O
kill $CL
