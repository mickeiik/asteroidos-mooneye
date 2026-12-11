#!/bin/sh
# dpidle-ab.sh (probes/): what MediaTek deep idle saves once it can run (kernel patch 0011: the UART clocks the
# preloader left on are given back, so deep idle is no longer blocked by them). One off-cradle session, release
# kernel, Wi-Fi and the phone link as in daily use, watch lying still. Deep idle is switched at runtime
# (echo dpidle 1|0 > /sys/power/dpidle_state), so both sides run on the same kernel in the same session. currlog every
# 15 s (/tmp/dpidle-currlog.txt), phases of 3 min with awake.sh counters and the deep idle count at their ends
# (/tmp/dpidle-ab.txt), 2 rounds of: screen on (mce never-blank) with deep idle on, then off; always-on face with deep
# idle on, then off. Ends with deep idle on and never-blank off. Copy to /tmp on the watch with awake.sh, bsleep and
# currlog; run as root (systemd-run).
O=/tmp/dpidle-ab.txt; A=/tmp/awake.sh; BS=/tmp/bsleep; T=180; S=/sys/power/dpidle_state
dp() { awk -F'[]=,[]' '/^dpidle_cnt/ {s += $4} END {print s}' /sys/power/idle_state; }
blk() { awk -F'=' '/by_clk/ {print $2}' $S; }
phase() { # $1 condition, $2 on|aod, $3 deep idle 1|0
	echo "dpidle $3" > $S
	mcetool -U > /dev/null; sleep 2
	if [ $2 = on ]; then mcetool -j enabled > /dev/null; else mcetool -j disabled > /dev/null; mcetool -n > /dev/null; fi
	sleep 3
	echo "begin $1 $(sh $A) dpidle=$(dp) by_clk=$(blk)" >> $O
	$BS $T
	echo "end $1 $(sh $A) dpidle=$(dp) by_clk=$(blk)" >> $O
}
echo "# start $(date)" > $O
/tmp/currlog 15 120 > /tmp/dpidle-currlog.txt &
CL=$!
i=0; while [ $i -lt 2 ]; do
	phase on-dp1 on 1
	phase on-dp0 on 0
	phase aod-dp1 aod 1
	phase aod-dp0 aod 0
	i=$((i+1))
done
echo "dpidle 1" > $S
mcetool -j disabled > /dev/null; mcetool -n > /dev/null
echo "# end $(date)" >> $O
kill $CL
true
