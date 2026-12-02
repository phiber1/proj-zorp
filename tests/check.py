#!/usr/bin/env python3
"""check.py: headless checks of PLANET ZORP! in the VMC10 emulator.

    VMC10=~/vmc10-linux python3 tests/check.py build/zorp.c10

Needs a test build (DEBUG=1: the game writes markers to the debug port
$BE00, and V ends a WAVE at once) and the emulator's headless harness
(VMC10/build/headless, with roms/MC10.BIN).  Addresses come from the
build's listing (build/zorp.lst), so they follow the code.

Each run loads the cassette (CLOADM, EXEC), presses SPACE at the title,
then puts the picture in place the way a player would (S and A, a
scanline a press) until the top event falls on scanline 23, the VDG's
first picture line.  Then:

  picture   the top event on scanline 23 after calibrating
  soak      random play, normal WAVEs: the program counter stays in the
            code, ROM, the hook or the sprite jump; the stack in its
            place; no illegal instructions; the frame counter moving
  boss      the same, through to the mothership's stages (V three times)
  over      GAME OVER: "GAME OVER" and the score, right-justified
  bonus     an extra ship at 5000 points, the next at 10000
  crash     a crash lasts 2 seconds (120 frames)
  flare     the engines flare going ahead, unlit stopped
  mother    WAVE 8's mothership: its upper hull's yellow and red swapped
  timing    with sound playing, every display event's write in its own
            scanline, frame after frame (a tone's toggles are fitted
            around them, never the other way)
  tones     the start's doot-doot dooooo: its square waves' irregular
            half-periods (toggles moved by a display event: heard as a
            crackle) no more than now
"""
import os
import random
import re
import subprocess
import sys

VMC10 = os.path.expanduser(os.environ.get("VMC10", "~/vmc10-linux"))
PROG = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else "build/zorp.c10")
LST = os.path.join(os.path.dirname(PROG), "zorp.lst")

SYM = {}
for m in re.finditer(r"(\S+) :\s+([0-9A-F]+) \S? \|", open(LST).read()):
    SYM[m[1]] = int(m[2], 16)
for m in re.finditer(r"=\$([0-9A-F]+)\s+(\w+) equ", open(LST).read()):
    SYM.setdefault(m[2], int(m[1], 16))


def sym(name):
    return SYM[name]


BASE = [os.path.join(VMC10, "build/headless"), "roms/MC10.BIN", "ram:20",
        "dbgport:BE00", "frames:60", "tape:" + PROG, "type:CLOADM\\n",
        "until-tape", "type:EXEC\\n", "frames:200", "type: ", "frames:60"]


def emu(cmds):
    return subprocess.run(BASE + cmds, capture_output=True, text=True,
                          cwd=VMC10).stdout


def top_line(out):
    """the top event's scanline: a CG6 write ($2C) followed 120 scanlines
    (6840 cycles) later by the next display event"""
    dbg = [l for l in out.splitlines() if l.startswith("DBG")]
    tops = [dbg[i] for i in range(len(dbg) - 1) if "val=$2C" in dbg[i]
            and abs(int(re.search(r"dt=(\d+)", dbg[i + 1])[1]) - 6840) < 20]
    m = re.search(r"line=(\d+) .*cyc=(\d+)", tops[-1])
    return int(m[1])


def calibrate():
    cmds = []
    for _ in range(4):
        dl = (23 - top_line(emu(cmds))) % 262
        if dl > 131:
            dl -= 262
        if dl == 0:
            return cmds
        key = "S" if dl > 0 else "A"
        cmds += ["type:" + key * abs(dl), "frames:%d" % (10 * abs(dl) + 100)]
    raise SystemExit("calibration didn't converge")


def mems(out):
    return [bytes.fromhex(l.split(":", 1)[1]) for l in out.splitlines()
            if l.startswith("mem ")]


def text(b):
    """status-line bytes as text (6847 codes: $00-$1F @A-Z..., bit 6
    inverse)"""
    return "".join(chr((c & 0x3F) + 64) if (c & 0x3F) < 32 else chr(c & 0x3F)
                   for c in b)


def hexw(v):
    return "%04X" % v


FAILS = []


def check(name, ok, detail=""):
    print("%-8s %s %s" % (name, "ok" if ok else "FAIL", detail))
    if not ok:
        FAILS.append(name)


CAL = calibrate()
START = CAL + ["type: ", "frames:300"]    # PRESS SPACE: the game

# picture
check("picture", top_line(emu(CAL)) == 23)


# soak / boss
def soak(seed, rounds, boss):
    random.seed(seed)
    cmds = START[:]
    keys = "WWWWWWZZZAAAASSSS          "
    for i in range(rounds):
        s = "".join(random.choice(keys) for _ in range(12))
        if boss and i % 40 == 5:
            s += "V"
        elif random.random() < 0.02:
            s += random.choice("12345")
        cmds += ["type:" + s, "frames:100", "regs", "mem:%s,1" % hexw(sym("sp_frame"))]
    out = emu(cmds)
    regs = [l for l in out.splitlines() if l.startswith("VDG=")]
    frames = [m[0] for m in mems(out)]
    jmp = sym("sp_jmp")
    bad, prev = [], None
    for r, f in zip(regs, frames):
        pc = int(re.search(r"PC=(\w+)", r)[1], 16)
        sp = int(re.search(r"SP=(\w+)", r)[1], 16)
        il = int(re.search(r"illegal=(\d+)", r)[1])
        inside = (0x5000 <= pc < 0x8C00 or pc >= 0xE000 or
                  jmp <= pc < jmp + 3 or 0x4206 <= pc <= 0x4208)
        if not inside or not 0x8E00 <= sp <= 0x8FFF or il or f == prev:
            bad.append(r)
        prev = f
    return len(regs), bad


for name, boss in (("soak", False), ("boss", True)):
    for seed in (1, 2):
        n, bad = soak(seed, 150, boss)
        check(name, n == 150 and not bad, "seed %d: %d samples%s" %
              (seed, n, ", " + bad[0] if bad else ""))

SCORE, SHIPS, CRASH = sym("sp_score"), sym("sp_ships"), sym("sp_crash")
LINE = sym("SCORE")

# over: a crash with no ships left, the score 15258 (the next extra ship
# put at 20000)
out = emu(START + ["poke:%s,3B9A" % hexw(SCORE), "poke:%s,4E20" % hexw(sym("sp_nextb")),
                   "poke:%s,00" % hexw(SHIPS),
                   "poke:%s,02" % hexw(CRASH), "frames:200",
                   "mem:%s,32" % hexw(LINE)])
line = text(mems(out)[0])
check("over", line == "GAME OVER            SCORE 15258", repr(line))

# bonus: 5000 points: a ship more, the next at 10000
NEXTB = sym("sp_nextb")
out = emu(START + ["mem:%s,5" % hexw(SCORE), "poke:%s,1388" % hexw(SCORE),
                   "frames:5", "mem:%s,5" % hexw(SCORE), "frames:20",
                   "mem:%s,32" % hexw(LINE)])
m = mems(out)
check("bonus", m[1][4] == m[0][4] + 1 and m[1][2:4] == b"\x27\x10" and
      "EXTRA SHIP!" in text(m[2]), "ships %d -> %d" % (m[0][4], m[1][4]))

# crash: 120 frames
out = emu(START + ["poke:%s,78" % hexw(CRASH), "frames:80",
                   "mem:%s,1" % hexw(CRASH), "frames:45",
                   "mem:%s,1" % hexw(CRASH)])
m = mems(out)
check("crash", 30 <= m[0][0] <= 50 and m[1][0] == 0,
      "left after 80 frames: %d" % m[0][0])

# flare: the engines' bytes differ going ahead and stopped
SPEED = sym("sp_speed")
ROW = sym("SCREEN") + (sym("SHIP_Y") + 11) * 32
out = emu(START + ["poke:%s,0030" % hexw(SPEED), "frames:3",
                   "mem:%s,32" % hexw(ROW), "poke:%s,0000" % hexw(SPEED),
                   "frames:3", "mem:%s,32" % hexw(ROW)])
m = mems(out)
check("flare", m[0] != m[1])

# mother: WAVE 4's and WAVE 8's motherships (level 3 / 7, then V)
LEVEL = sym("sp_level")
HULL = sym("SCREEN") + (sym("MS_Y") + 12) * 32 + sym("MS_X") + 1  # (past
                                                # ... the moon)
pics = []
for lv in ("03", "07"):
    out = emu(START + ["poke:%s,%s" % (hexw(LEVEL), lv),
                       "poke:%s,09" % hexw(SHIPS), "type:V", "frames:400",
                       "mem:%s,15" % hexw(HULL)])
    pics.append(mems(out)[0])
a, b = pics
swapped = bytes(x ^ ((x & 0x55) << 1) for x in a)
check("mother", a != b and swapped == b)

# timing: 30 seconds of play with sound: each display event's write in
# one scanline (the CG6 band's top, the ground, the status line, the
# border), whatever the sound
out = emu(START + ["type:" + "W" * 20 + " " * 30 + "SSAA  ", "frames:900",
                   "type:" + " " * 40 + "ZZZZ", "frames:900"])
modes = ("2C", "04", "00", "08", "0C", "24", "6C")
ev = []
for l in out.splitlines():
    m = re.search(r"frame=(\d+) line=(\d+) .*val=\$(\w+)$", l)
    if l.startswith("DBG") and m and m[3] in modes:
        ev.append((int(m[1]), int(m[2])))
last = ev[-1][0]
lines = {}
for f, ln in ev:
    if f > last - 1750:                 # (the play only: not the picture
        lines[ln] = lines.get(ln, 0) + 1    # ... being put in place)
main = sorted(lines, key=lines.get, reverse=True)[:4]
stray = sum(n for ln, n in lines.items() if ln not in main)
check("timing", sorted(main) == [23, 143, 203, 216] and stray == 0,
      "lines %s, %d stray" % (sorted(main), stray))

# tones: the start's notes, recorded: zero crossings whose spacing jumps
# against both neighbors (by more than 3 samples, ~60 cycles)
import array
import tempfile
raw = os.path.join(tempfile.mkdtemp(), "a.raw")
emu(CAL + ["audio:" + raw, "type: ", "frames:200"])
smp = array.array("h", open(raw, "rb").read())
xs = [i for i in range(1, len(smp)) if (smp[i - 1] < 0) != (smp[i] < 0)]
iv = [xs[i + 1] - xs[i] for i in range(len(xs) - 1)]
odd = sum(1 for i in range(1, len(iv) - 1)
          if abs(iv[i] - iv[i - 1]) > 3 and abs(iv[i] - iv[i + 1]) > 3)
check("tones", odd < 230, "%d irregular of %d half-periods" % (odd, len(iv)))

print("%d failed" % len(FAILS) if FAILS else "all passed")
sys.exit(1 if FAILS else 0)
