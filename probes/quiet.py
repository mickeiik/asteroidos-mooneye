#!/usr/bin/env python3
"""quiet.py LOG...: mean battery current over the quiet samples of currlog logs.

A quiet sample is one where the watch was asleep for the whole interval before it, except for currlog's own alarm:
one suspend since the previous sample (the one the alarm ended), no alarmtimer hold, and less than 0.5 s awake.
Its 1 s gauge average then shows the current of the sleeping watch alone, without the cost of wakes. The other
samples mix in whatever woke the watch, so the overall mean (also printed) depends on how often that happened.
"""
import math
import sys


def stats(v):
    if not v:
        return 'n=0'
    m = sum(v) / len(v)
    se = math.sqrt(sum((x - m) ** 2 for x in v) / (len(v) - 1) / len(v)) if len(v) > 1 else 0
    return f'n={len(v):3d} mean {m:7.2f} mA  stderr {se:4.2f}  min {min(v):6.1f}  max {max(v):6.1f}'


for path in sys.argv[1:]:
    rows = []
    for line in open(path):
        if line.startswith('#') or not line.strip():
            continue
        f = line.split()
        rows.append((float(f[1]), float(f[2]), int(f[5]), 'hold' in f[6:]))
    quiet, every = [], [r[1] for r in rows]
    for prev, cur in zip(rows, rows[1:]):
        if cur[2] - prev[2] <= 1 and not cur[3] and cur[0] - prev[0] < 0.5:
            quiet.append(cur[1])
    print(f'{path}\n  quiet: {stats(quiet)}\n  all:   {stats(every)}')
