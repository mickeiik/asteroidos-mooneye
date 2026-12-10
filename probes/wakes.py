#!/usr/bin/env python3
"""wakes.py TRACE: where the awake time goes, from an ftrace text dump (probes/trace-wakes.sh on the watch).

Splits the trace into awake stretches (from the end of one machine_suspend to the beginning of the next), then
reports: stretch durations, time per suspend phase (power:suspend_resume begin/end pairs), CPU time per task
(sched:sched_switch, CPU running something other than idle), active time per wakeup source, and IRQ counts.
"""
import collections
import re
import sys

LINE = re.compile(r'^\s*(?P<task>.+?)-(?P<pid>\d+)\s+(?:\(\s*[\d-]+\)\s+)?\[(?P<cpu>\d+)\]\s+\S+\s+'
                  r'(?P<ts>\d+\.\d+): (?P<ev>[\w:]+): (?P<body>.*)$')


def kv(body):
    return dict(re.findall(r'(\w+)=(\S+)', body))


def main(path):
    phase_open, phase_time, phase_n = {}, collections.Counter(), collections.Counter()
    cpu_task = collections.Counter()
    running = {}                    # cpu -> (comm, since)
    ws_open, ws_time, ws_n = {}, collections.Counter(), collections.Counter()
    irqs = collections.Counter()
    stretches, awake_from, t_first, t_last = [], None, None, None
    asleep = False

    for line in open(path, errors='replace'):
        m = LINE.match(line)
        if not m:
            continue
        ts, ev, body, cpu = float(m['ts']), m['ev'], m['body'], int(m['cpu'])
        t_first = ts if t_first is None else t_first
        t_last = ts
        if ev == 'suspend_resume':
            mm = re.match(r'(\w+)\[(-?\d+)\] (begin|end)', body)
            if not mm:
                continue
            name, state = mm[1], mm[3]
            if state == 'begin':
                phase_open[name] = ts
            elif name in phase_open:
                phase_time[name] += ts - phase_open.pop(name)
                phase_n[name] += 1
            if name == 'machine_suspend':
                if state == 'begin':
                    if awake_from is not None:
                        stretches.append(ts - awake_from)
                    asleep = True
                    # close CPU accounting at sleep
                    for c, (comm, since) in list(running.items()):
                        cpu_task[comm] += ts - since
                        running[c] = (comm, None)
                else:
                    awake_from = ts
                    asleep = False
                    for c, (comm, since) in list(running.items()):
                        running[c] = (comm, ts)
        elif ev == 'sched_switch':
            d = dict(re.findall(r'(prev_comm|next_comm)=(.+?) (?:prev_pid|next_pid)=', body))
            prev, nxt = d.get('prev_comm'), d.get('next_comm')
            if cpu in running and running[cpu][1] is not None:
                comm, since = running[cpu]
                cpu_task[comm] += ts - since
            running[cpu] = (nxt, None if asleep else ts)
        elif ev == 'wakeup_source_activate':
            name = body.split(' state=')[0].strip()
            ws_open.setdefault(name, ts)
            ws_n[name] += 1
        elif ev == 'wakeup_source_deactivate':
            name = body.split(' state=')[0].strip()
            if name in ws_open:
                ws_time[name] += ts - ws_open.pop(name)
        elif ev == 'irq_handler_entry':
            irqs[kv(body).get('name', body)] += 1

    span = (t_last or 0) - (t_first or 0)
    awake = sum(stretches)
    print(f'trace span {span:.1f} s (clock may stop in suspend), awake stretches {len(stretches)}, '
          f'total {awake * 1000:.0f} ms, mean {awake / max(1, len(stretches)) * 1000:.1f} ms')
    if stretches:
        s = sorted(stretches)
        print('stretch ms: min %.1f  median %.1f  p90 %.1f  max %.1f' % (
            s[0] * 1000, s[len(s) // 2] * 1000, s[int(len(s) * .9)] * 1000, s[-1] * 1000))
    print('\nsuspend phases (total ms, count, mean ms):')
    for name, t in phase_time.most_common():
        print(f'  {name:28s} {t * 1000:9.1f} {phase_n[name]:6d} {t / phase_n[name] * 1000:8.2f}')
    print('\nCPU time per task (ms), top 25:')
    for comm, t in cpu_task.most_common(26):
        if comm.startswith('swapper'):
            continue
        print(f'  {comm:24s} {t * 1000:9.1f}')
    print('\nwakeup sources (active ms, activations), top 15:')
    for name, t in ws_time.most_common(15):
        print(f'  {name:28s} {t * 1000:9.1f} {ws_n[name]:6d}')
    print('\nIRQs, top 10:')
    for name, n in irqs.most_common(10):
        print(f'  {name:28s} {n:6d}')


if __name__ == '__main__':
    main(sys.argv[1])
