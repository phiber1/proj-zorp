#!/usr/bin/env python3
"""sync.py: the picture's switches held to their scanlines, wherever the
events fall in a scanline.

    VMC10=~/vmc10-linux python3 tests/sync.py build/phase/*/zorp.c10

Each build moves the display events a few cycles (PHASE: as a player's
SPACE at the title does, by chance).  Each is put in place, then played
through the start's notes and a few seconds' sound: every display
event's VDG write must fall in the same place every frame (the four
switches: the CG6 band's top, the ground, the status line, the border),
wandering no more than SPREAD cycles, counted on across a scanline's end
(a write in the blanking shows from the next scanline, just as one a
cycle into it does).  More, and the next scanline is torn: part of a
line in the wrong mode.
"""
import os
import re
import sys
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
MODES = ("2C", "04", "00", "08", "0C", "24", "6C")
SPREAD = 12     # (cycles a switch may wander: the old ISR's interrupt
                # ... latency, up to about 9)
SRC = open(os.path.join(HERE, "check.py")).read().split("CAL = calibrate()")[0]
PROG_FROM = 'sys.argv[1] if len(sys.argv) > 1 else "build/zorp.c10"'
assert PROG_FROM in SRC


def one(prog):
    g = {"__name__": "sync"}            # (check.py's helpers, for this
    exec(SRC.replace(PROG_FROM, repr(prog)), g)     # ... program)
    cal = g["calibrate"]()
    out = g["emu"](cal + ["type: ", "frames:400",
                          "type:" + "W" * 20 + " " * 30 + "SSAA  ", "frames:600"])
    ev = []
    for l in out.splitlines():
        m = re.search(r"frame=(\d+) line=(\d+) .*cyc=(\d+) .*val=\$(\w+)$", l)
        if l.startswith("DBG") and m and m[4] in MODES:
            ev.append((int(m[1]), int(m[2]), int(m[3])))
    last = ev[-1][0]
    ev = [e for e in ev if e[0] > last - 1000]     # (the play only)
    lines = {}
    for e in ev:
        lines[e[1]] = lines.get(e[1], 0) + 1
    top = max((ln for ln in lines if ln < 60), key=lines.get)
    worst, where = 0, []
    for m in (top, top + 120, top + 180, top + 193):
        # each switch's writes, in cycles from its scanline's start,
        # counted on across the scanline's end (a write a cycle or two
        # into the next is the same switch, a little later)
        t = [(e[1] - m) * 57 + e[2] for e in ev if abs(e[1] - m) <= 1]
        n = sum(1 for e in ev if abs(e[1] - m) <= 1)
        spread = max(t) - min(t)
        worst = max(worst, spread)
        where.append("%d:%d-%d" % (m, min(t), max(t)))
    total = sum(lines.values())
    near = sum(n for ln, n in lines.items()
               if any(abs(ln - m) <= 1 for m in (top, top + 120, top + 180, top + 193)))
    ok = top in (22, 23) and worst <= SPREAD and near == total
    return ok, "%-26s switches (line:cycles) %s, %d elsewhere" % (
        prog, " ".join(where), total - near)


with ThreadPoolExecutor(int(os.environ.get("JOBS", "8"))) as ex:
    res = list(ex.map(one, sys.argv[1:]))
bad = 0
for ok, msg in res:
    print("sync     %s %s" % ("ok" if ok else "FAIL", msg))
    bad += not ok
print("%d out of sync" % bad if bad else "all in sync")
sys.exit(1 if bad else 0)
