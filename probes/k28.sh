# k28.sh (probes/): 30 min of currlog on a release kernel (no /proc/mwl_stats), off the charger, screen off; awake.sh and the SDIO interrupt count around it. Copy to /tmp on the watch with awake.sh and currlog, run as root.
O=/tmp/k28.txt
echo "begin k28 sdio_irq=$(awk '$1=="59:"{print $2}' /proc/interrupts) $(sh /tmp/awake.sh)" > $O
/tmp/currlog 15 120 > /tmp/k28-currlog.txt
echo "end k28 sdio_irq=$(awk '$1=="59:"{print $2}' /proc/interrupts) $(sh /tmp/awake.sh)" >> $O
