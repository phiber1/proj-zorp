# PLANET ZORP!

A "stuff coming at you" shooter for the TRS-80 MC-10. Your ship skims the
planet's surface while saucers loop, dive and bomb you out of the sky,
and every fourth WAVE a mothership hovers overhead. Built on
[mc10-game-engine](https://github.com/phiber1/mc10-game-engine).

**Needs:** an unmodified MC-10 with Tandy's 16K RAM pack (20K in all),
loading from cassette. You can also use the
[VMC10 for Linux](https://github.com/phiber1/vmc10-linux) emulator with
`--ram 20`.

## How it draws

The MC-10's video chip sees only the internal 4K of RAM, which can't
hold a full 128x192 four-color screen. PLANET ZORP! changes the video
mode three times a frame, using the 6803's timer:

- the sky and the action in CG6 (128x120, four colors)
- the ground below in SG6 semigraphics: bands in perspective that stream
  toward you at your speed
- one row of text for the score

That fits in 4K. Because the timer can't see where the TV's beam is,
the game asks you to line the picture up once at the start (see below).

## Playing

From cassette: `CLOADM`, then `EXEC`. Press SPACE at the title screen.

**Lining up the picture:** the screen shows which way to go. Tap S or A
(a scanline per tap; hold to move faster) until the line under the sky
reads PRESS SPACE, then press SPACE. W and Z move a line at a time.

**Controls:**

| Key | Action |
| --- | --- |
| W / Z | faster / slower (a little backwards, too) |
| A / S | left / right |
| SPACE | fire |

A joystick works through a PiKey-10.

**Rules:**

- Shoot down each WAVE's quota of saucers (6, later 9) and your ship
  blasts off to the next.
- A saucer dead ahead, or one of its bombs, costs a ship. You start with
  three ships, and earn an extra ship every 5,000 points.
- Every fourth WAVE, the mothership: shoot out its five weapon pods. They
  take turns flashing and dropping bombs; a pod turns red when it's nearly
  gone. At the end of their range your shots climb straight up.

## Building

    git clone --recurse-submodules https://github.com/phiber1/proj-zorp.git
    cd proj-zorp
    make            # build/zorp.c10, the cassette image (CLOADM, EXEC)
    make run        # in the emulator (VMC10=path to vmc10-linux, default ~/vmc10-linux)
    make check      # headless checks: the picture, play, the mothership,
                    # GAME OVER, extra ships, the engines' flare, the sound;
                    # and the picture held in sync wherever its switches
                    # fall in a scanline (8 test builds)
    make release    # release/: the release build and the one-pager

You'll need:
- `asl` and `p2bin` (the Macroassembler AS)
- a C compiler and cpp
- Python 3
- Chromium, for `make docs` (the one-pager)

The default build is a test build: V ends a WAVE at once, and 1-5 set
the top speed (64-128; the game plays at 96). `make DEBUG=0`
builds without it.

The sprites are drawn as text art in `tools/bigspr.py`, which compiles
each one into straight-line stores at every pixel shift. The road's
shape comes from `tools/roadgen.py`.

## License

Public domain (Unlicense): see `LICENSE`.
