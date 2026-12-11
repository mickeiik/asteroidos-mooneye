#!/bin/sh
# wallpaper-ab.sh (probes/): what the default animated wallpaper costs with the screen on. One off-cradle session,
# release kernel, Wi-Fi and the phone link as in daily use, watch lying still. The default wallpaper,
# wallpapers/full/000-flatmesh.qml, is qml-asteroid's FlatMesh: a 90 ms timer moves its mesh and redraws the whole
# screen about 11 times a second while it is visible. The same image ships as a still picture,
# 000-flatmesh.jpg. currlog every 15 s (/tmp/wallpaper-currlog.txt), phases of 3 min with awake.sh counters at
# their ends (/tmp/wallpaper-ab.txt), 2 rounds of: screen on with the animated mesh, screen on with the still
# picture (mce never-blank, brightness as set by mce). Ends with the wallpaper setting reset to its default and
# never-blank off. Copy to /tmp on the watch with awake.sh, bsleep and currlog; run as root (systemd-run).
O=/tmp/wallpaper-ab.txt; A=/tmp/awake.sh; BS=/tmp/bsleep; T=180; BL=/sys/class/leds/lcd-backlight/brightness
K=/desktop/asteroid/background-filename; W=file:///usr/share/asteroid-launcher/wallpapers/full
dc() { su ceres -c "DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus dconf $*"; }
gpu() { awk '/Mali_PP0 *$/ {print $2}' /proc/interrupts; }
phase() { # $1 condition, $2 wallpaper file
	dc write $K "\"'$W/$2'\""
	mcetool -j enabled > /dev/null; mcetool -U > /dev/null; sleep 5
	echo "begin $1 $(sh $A) bl=$(cat $BL) gpu=$(gpu)" >> $O
	$BS $T
	echo "end $1 $(sh $A) bl=$(cat $BL) gpu=$(gpu)" >> $O
}
echo "# start $(date)" > $O
/tmp/currlog 15 100 > /tmp/wallpaper-currlog.txt &
CL=$!
i=0; while [ $i -lt 2 ]; do
	phase mesh 000-flatmesh.qml
	phase still 000-flatmesh.jpg
	i=$((i+1))
done
dc reset $K
mcetool -j disabled > /dev/null; mcetool -n > /dev/null
echo "# end $(date) $(dc read $K)" >> $O
kill $CL
