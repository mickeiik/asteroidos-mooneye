#!/bin/sh
# rfcr-ab.sh ROUNDS SECONDS: off-cradle A/B of the MAC drop-other-BSS bit (RFCR 0x60140000 bit 17). Debug kernel
# (FWREAD/FWWRITE, /proc/mwl_stats), screen off. Waits until the watch is off the charger, then alternates phases
# with the bit clear and set (ROUNDS of each, SECONDS of wall time each, slept with bsleep so the watch can suspend)
# and writes one counter line (awake.sh) at every phase boundary to /tmp/rfcr-ab.txt. Run currlog alongside for
# the current. Ends with the bit set (as suspend mode wants it).
R=${1:-6}; T=${2:-600}; O=/tmp/rfcr-ab.txt; M=$((1 << 17)); A=/tmp/awake.sh; BS=/tmp/bsleep
rd() { mtk-wifi-cmd wlan0 "FWREAD 0x60140000" > /dev/null; dmesg | grep "mwl: fwread 0x60140000" | tail -n 1 | sed -E "s/.*= (0x[0-9a-f]+) .*/\1/"; }
wr() { case $1 in ''|0) echo "refusing to write RFCR=$1" >> $O; exit 1;; esac; mtk-wifi-cmd wlan0 "FWWRITE 0x60140000 $(printf 0x%08x $1)" > /dev/null; }
charging() { for f in /sys/class/power_supply/*/online; do [ "$(cat $f)" = 1 ] && return 0; done; return 1; }
echo "# rounds=$R phase=${T}s waiting for charger off $(date)" > $O
while charging; do sleep 5; done
echo "# off charger $(date)" >> $O
phase() {
	v=$(rd); case $v in 0x*) [ $((v)) -ne 0 ] || { echo "bad read $v" >> $O; exit 1; };; *) echo "bad read '$v'" >> $O; exit 1;; esac
	if [ $1 = set ]; then wr $((v | M)); else wr $((v & ~M)); fi
	echo "begin $1 rfcr=$(rd) $(sh $A)" >> $O
	$BS $T
	echo "end $1 rfcr=$(rd) $(sh $A)" >> $O
}
i=0; while [ $i -lt $R ]; do phase clear; phase set; i=$((i+1)); done
v=$(rd); [ -n "$v" ] && [ $((v)) -ne 0 ] && wr $((v | M)); echo "# end $(date) rfcr=$(rd) charging=$(charging && echo yes || echo no)" >> $O
