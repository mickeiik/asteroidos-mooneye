# awake.sh: one line of counters; diff two of them for awake fraction.
# awake.sh (probes/): copy to /tmp on the watch, run as root.
mono=$(awk '/^now at/ {print $3; exit}' /proc/timer_list)
read boot idle < /proc/uptime
succ=$(awk '/^success/ {print $2}' /sys/kernel/debug/suspend_stats)
irq=$(awk '/^irq/ {print $2}' /proc/mwl_stats 2>/dev/null)
fr=$(awk '/^action_group_foreign_bss/ {print $2}' /proc/mwl_stats 2>/dev/null)
jr=$(awk '{print $14+$15}' /proc/$(pidof systemd-journald)/stat)
cap=$(dmesg | grep -o "RemainingCapacity:[0-9]*" | tail -n 1)
echo "$(date +%s) boot=$boot mono_ns=$mono suspends=$succ wifi_irq=$irq foreign=$fr journald_ticks=$jr $cap"
