# k30bt.sh (probes/): waits until the watch is off the charger, then 30 min of currlog (phone connected, screen off) with awake.sh lines around it. Copy to /tmp on the watch with awake.sh and currlog, run as root.
O=/tmp/k30bt.txt
charging() { for f in /sys/class/power_supply/*/online; do [ "$(cat $f)" = 1 ] && return 0; done; return 1; }
while charging; do sleep 5; done
sleep 60
echo "begin k30bt $(sh /tmp/awake.sh)" > $O
/tmp/currlog 15 120 > /tmp/k30bt-currlog.txt
echo "end k30bt $(sh /tmp/awake.sh)" >> $O
