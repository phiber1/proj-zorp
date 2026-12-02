#!/usr/bin/env python3
"""shots.py: the one-pager's pictures (docs/img/*.png), taken from the
game itself in the VMC10 headless emulator.

    VMC10=~/vmc10-linux python3 tools/shots.py build/phase/0/zorp.c10

A test build (it can end a WAVE at once with V, to reach the
mothership).  The phase 0 build of make check: the picture put in place
where the status line shows as it should in the emulator.

Public domain (Unlicense)."""
import os
import sys

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..")
IMG = os.path.join(ROOT, "docs", "img")
TMP = os.path.join(ROOT, "build", "shots")
FRAME = (32, 24, 288, 216)      # (the 256x192 picture in the 320x240 frame)

prog = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else "build/phase/0/zorp.c10")
src = open(os.path.join(ROOT, "tests", "check.py")).read().split("CAL = calibrate()")[0]
src = src.replace('sys.argv[1] if len(sys.argv) > 1 else "build/zorp.c10"', repr(prog))
g = {"__name__": "shots"}
exec(src, g)
emu, sym, hexw = g["emu"], g["sym"], g["hexw"]


def save(name):
    im = Image.open(os.path.join(TMP, name + ".ppm")).crop(FRAME)
    im = im.resize((im.width * 2, im.height * 2), Image.NEAREST)
    im.save(os.path.join(IMG, name + ".png"))


def main():
    os.makedirs(IMG, exist_ok=True)
    os.makedirs(TMP, exist_ok=True)
    t = lambda n: "ppm:" + os.path.join(TMP, n + ".ppm")
    # the title: the load, before its SPACE (BASE ends with that SPACE)
    base = g["BASE"]
    g["BASE"] = base[:base.index("type: ")]
    emu([t("title")])
    g["BASE"] = base
    save("title")
    # lining up the picture: the screen as it comes up
    emu([t("lineup")])
    save("lineup")
    cal = g["calibrate"]()
    start = cal + ["type: "]
    # play: the first WAVE, saucers coming in (held from firing: the ship
    # still there), one swooping in close
    play = start + ["frames:200"]
    for f in range(8):
        play += ["poke:%s,FF" % hexw(sym("sp_grace")), "type:" + ("W" if f < 3 else ""),
                 "frames:40"]
    emu(play + [t("play")])
    save("play")
    # the mothership: WAVE 4
    emu(start + ["frames:200", "poke:%s,03" % hexw(sym("sp_level")),
                 "poke:%s,03" % hexw(sym("sp_ships")), "type:V", "frames:500",
                 t("mother")])
    save("mother")
    print("pictures in docs/img")


if __name__ == "__main__":
    main()
