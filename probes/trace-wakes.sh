#!/bin/sh
# trace-wakes.sh SECONDS: record power/sched/irq/workqueue events for SECONDS of wall time (run as root on the
# watch, through systemd-run when off the cradle); result in /run/trace.txt, then: probes/wakes.py trace.txt
T=/sys/kernel/debug/tracing
echo 0 > $T/tracing_on; echo > $T/trace; echo 8192 > $T/buffer_size_kb
echo > $T/set_event
for e in power:suspend_resume power:wakeup_source_activate power:wakeup_source_deactivate power:cpu_idle \
         sched:sched_switch sched:sched_wakeup irq:irq_handler_entry irq:irq_handler_exit \
         workqueue:workqueue_execute_start workqueue:workqueue_execute_end timer:hrtimer_expire_entry \
         mmc:mmc_blk_rw_start; do echo $e >> $T/set_event 2>/dev/null; done
cat $T/set_event > /run/trace-events.txt
echo 1 > $T/tracing_on
/tmp/bsleep $1     # probes/bsleep.c: wall time, no polling wakes
echo trace-wakes > /sys/power/wake_lock   # or the watch suspends while the trace is saved
echo 0 > $T/tracing_on
cat $T/trace > /run/trace.txt
echo > $T/set_event
echo done > /run/trace-done
echo trace-wakes > /sys/power/wake_unlock
