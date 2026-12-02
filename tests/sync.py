#!/usr/bin/env python3
"""sync.py: the picture's switches held to their scanlines, wherever the
events fall in a scanline.

    VMC10=~/vmc10-linux python3 tests/sync.py build/phase/*/zorp.c10

Each build moves the display events a few cycles (PHASE: as a player's
SPACE at the title does, by chance).  Each is put in place, then played
through the start's notes and a few seconds' sound: every display
event's VDG write must fall in the same scanline every frame (the four
switches: the CG6 band's top, the ground, the status line, the border).
One that wanders into the next scanline shows: a line in the wrong mode.
"""
import os
import re
import sys
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
MODES = ("2C", "04", "00", "08", "0C", "24", "6C")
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
    main = sorted(sorted(lines, key=lines.get, reverse=True)[:4])
    stray = sum(1 for e in ev if e[1] not in main)
    cyc = [e[2] for e in ev if e[1] == main[0]]
    ok = main == [23, 143, 203, 216] and stray == 0
    return ok, "%-28s lines %s, %d stray, top switch at cycles %d-%d" % (
        prog, main, stray, min(cyc), max(cyc))


with ThreadPoolExecutor(int(os.environ.get("JOBS", "8"))) as ex:
    res = list(ex.map(one, sys.argv[1:]))
bad = 0
for ok, msg in res:
    print("sync     %s %s" % ("ok" if ok else "FAIL", msg))
    bad += not ok
print("%d out of sync" % bad if bad else "all in sync")
sys.exit(1 if bad else 0)
