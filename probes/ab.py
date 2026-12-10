#!/usr/bin/env python3
"""ab.py CURRLOG PHASEFILE...: per-condition figures of an off-cradle A/B session.

PHASEFILE lines (from the session scripts): "begin|end <condition> ... boot=S mono_ns=N suspends=N wifi_irq=N (or sdio_irq=N)
foreign=N ...", one pair per phase. For each phase: wall time, fraction awake (CLOCK_MONOTONIC over CLOCK_BOOTTIME),
suspends, Wi-Fi interrupts and foreign group action frames per minute, and the currlog samples taken inside it: mean
of all samples (the watch's average draw, wakes included) and of the quiet ones (asleep the whole interval but for
currlog's own wake, see quiet.py). Then the same per condition, phases pooled.
"""
import math
import re
import sys


def kv(line):
    d = {k: v for k, v in re.findall(r'(\w+)=(\S+)', line)}
    # Release kernels have no /proc/mwl_stats: count the SDIO host's interrupts (sdio_irq=) instead, no AWDL count.
    d.setdefault('wifi_irq', d.get('sdio_irq', '0'))
    d.setdefault('foreign', '0')
    return d


def stats(v):
    if not v:
        return 'n=0'
    m = sum(v) / len(v)
    se = math.sqrt(sum((x - m) ** 2 for x in v) / (len(v) - 1) / len(v)) if len(v) > 1 else 0
    return f'{m:7.2f} ±{se:4.2f} mA (n={len(v)})'


rows = []
for line in open(sys.argv[1]):
    if line.startswith('#') or not line.strip():
        continue
    f = line.split()
    rows.append((float(f[0]), float(f[1]), float(f[2]), int(f[5]), 'hold' in f[6:]))

pool = {}
for path in sys.argv[2:]:
    begin = None
    for line in open(path):
        f = line.split()
        if not f or f[0] not in ('begin', 'end'):
            continue
        d = kv(line)
        if f[0] == 'begin':
            begin, cond = d, f[1]
            continue
        b0, b1 = float(begin['boot']), float(d['boot'])
        wall = b1 - b0
        awake = (int(d['mono_ns']) - int(begin['mono_ns'])) / 1e9
        per_min = lambda k: (int(d[k]) - int(begin[k])) / wall * 60
        inside = [r for r in rows if b0 < r[0] <= b1]
        every = [r[2] for r in inside]
        quiet = [c[2] for p, c in zip(inside, inside[1:])
                 if c[3] - p[3] <= 1 and not c[4] and c[1] - p[1] < 0.5]
        rfcr = (begin.get('rfcr', ''), d.get('rfcr', ''))
        print(f'{path.split("/")[-1]:12s} {cond:9s} {wall:5.0f}s awake {awake / wall * 100:5.1f}% '
              f'susp/min {per_min("suspends"):5.1f} irq/min {per_min("wifi_irq"):5.1f} '
              f'foreign/min {per_min("foreign"):5.1f}  all {stats(every)}  quiet {stats(quiet)}'
              + (f'  rfcr {rfcr[0]}->{rfcr[1]}' if rfcr[0] else ''))
        p = pool.setdefault(cond, {'wall': 0, 'awake': 0, 'susp': 0, 'irq': 0, 'foreign': 0, 'all': [], 'quiet': []})
        p['wall'] += wall
        p['awake'] += awake
        for k, key in (('susp', 'suspends'), ('irq', 'wifi_irq'), ('foreign', 'foreign')):
            p[k] += int(d[key]) - int(begin[key])
        p['all'] += every
        p['quiet'] += quiet

print()
for cond, p in pool.items():
    w = p['wall']
    print(f'{cond:9s} {w / 60:5.0f} min awake {p["awake"] / w * 100:5.1f}% susp/min {p["susp"] / w * 60:5.1f} '
          f'irq/min {p["irq"] / w * 60:5.1f} foreign/min {p["foreign"] / w * 60:5.1f}  '
          f'all {stats(p["all"])}  quiet {stats(p["quiet"])}')
