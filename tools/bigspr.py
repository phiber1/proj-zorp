#!/usr/bin/env python3
"""bigspr.py: the big CG6 sprites for src/zorp.asm (build/zorp_spr.inc).

CG6: 4 pixels a byte, 2 bits each: 0 green, 1 yellow, 2 blue (the sky),
3 red.  Art below: '.' sky, G Y R; each drawn as its left half, mirrored.

Each sprite is compiled, for each of the 4 pixel shifts within a byte, to
straight-line code: entered with X = the screen address of its top-left
byte, it stores its bytes with LDD #/STD n,X (LDAA #/STAA n,X for a lone
byte), moving X on by 224 every 7 rows.  Uses A, B, X.

  ship  the player's ship from behind: 32x16, with a column of sky either
        side, so a move of up to 4 pixels a frame erases itself: every byte
        is stored.  Only shifts 0 and 2: the ship moves 2 pixels at a time,
        always at an even x.
  al    an alien saucer, 32x16 at its nearest, scaled to 8x4, 12x6, 16x8,
        24x12 and 32x16 as it approaches; bytes all sky are skipped, and
        each image has an erasing routine too, storing sky where it
        stores (the program erases every object's old place first).
  ps    your shots, 8x4 at their nearest.
  as    the aliens' bombs: round, 6x12 at their nearest.
  x     an explosion, two frames, at the alien's sizes, on whole bytes.
  moon  the moon in the sky, around the ROM's interrupt hook (see there),
        and stars (redrawn every frame: a few bytes).

  sh    the ship again at the alien's five sizes (skipping sky), for the
        end of a level, as it pulls away.

And the approach: an object's nearness step 0-63, far to near: its size
and the scale of its offsets (256 / distance); and sin64, for the aliens'
loops.

    python3 tools/bigspr.py > build/zorp_spr.inc
"""

SHIP = [                            # gull wings through wingtip fins (a
                                    # ... taller pair standing inside), a
    "..R............R",             # ... canopy and fin, twin engines
    "..R............Y",             # ... flaring (SHIP_OFF: unlit)
    "R.R...........GY",
    "R.R..........GGY",
    "RYR.........GYGY",
    "RYY.........GGGY",
    "RYYY.......YYYYY",
    "RRYYY....YYYYYYY",
    "R.RYYYYYYYYYYYYY",
    "R.RRRYYYYYYGGGYY",
    "R.R..RRYYYGRRRGY",
    "R......RRYGRYRGY",
    "R........YGRYRGY",
    ".........YGRRRGY",
    "..........YGGGYY",
    "...........RYR..",
]
SHIP_OFF = [r for r in SHIP]        # the engines unlit: red cores, no flame
for _y in (11, 12):
    SHIP_OFF[_y] = SHIP_OFF[_y][:12] + "R" + SHIP_OFF[_y][13:]
SHIP_OFF[15] = "." * 16
ALIEN = [
    "...........GGGGG",
    ".........GGGGGGG",
    "........GGYYGGGG",
    "........GYYYYGGG",
    ".....RRRRRRRRRRR",
    "...RRRRRRRRRRRRR",
    ".RRRYYRRRYYRRRYY",
    "RRRRYYRRRYYRRRYY",
    ".RRRRRRRRRRRRRRR",
    "...RRRRRRRRRRRRR",
    ".....GG....GG...",
    "....GG.....GG...",
    "...GG......GG...",
    "..GG.......GG...",
    ".GG........GG...",
    "GG.........GG...",
]
PSHOT = [                           # your shot, 8x4 at its nearest
    "..RY",
    ".RYY",
    ".RYY",
    "..RY",
]
BOMB = [                            # an alien's bomb: round (as tall in
    "..RR..",                       # ... scanlines as twice its width in
    ".RYYR.",                       # ... pixels, CG6's being 2 wide),
    "RYYYYR",                       # ... glowing; the program blinks it
    "RYYYYR",
    "RYYYYR",
    "RYYYYR",
    "RYYYYR",
    "RYYYYR",
    "RYYYYR",
    "RYYYYR",
    ".RYYR.",
    "..RR..",
]
EX1 = [                             # an explosion, its first frame
    "................................",
    "................................",
    "..............R..R..............",
    "..........RRR..RR..RRR..........",
    ".......R.R.RRR.RR.RRR.R.R.......",
    ".......RRRRRRR.YY.RRRRRRR.......",
    "......R..RYYYYYYYYYYYYR..R......",
    "......RRRYRYYYYYYYYYYRYRRR......",
    ".....RRR.YYRYYYYYYYYRYY.RRR.....",
    ".....RR.RRYRYYYYYYYYRYRR.RR.....",
    "......RRR.YYRYYRRYYRYY.RRR......",
    ".......RR...YY.RR.YY...RR.......",
    ".........RR.RRRRRRRR.RR.........",
    "..............RRRR..............",
    "................................",
    "................................",
]
EX2 = [                             # ... and its second
    "............RR....RR............",
    "............R......R............",
    ".........RR...YYYY...RR.........",
    "...R.R...RYYYYRYYRYYYYR...R.R...",
    ".......RYYYRYYYYYYYYRYYYR.......",
    "......RYRYRRRY.YY.YRRRYRYR......",
    ".RR...R...RYYYY..YYYYR...R...RR.",
    ".RR....RYYYYYYY..YYYYYYYR....RR.",
    "..R...YYR..Y.YYYYYY.Y..RYY...R..",
    "..R..YYR.RRY.YYYYYY.YRR.RYY..R..",
    ".....RYYYRYRRYYYYYYRRYRYYYR.....",
    "....R.RR.RR.R.YYYY.R.RR.RR.R....",
    "......RRRYYRYRRRRRRYRYYRRR......",
    "..........R...YYYY...R..........",
    ".......R..R.RR....RR.R..R.......",
    "...........R.R....R.R...........",
]
MOTHER = [                          # the mothership, its left half
    "...............................Y",
    "...............................G",
    "...............................G",
    "..........................YYYYYY",
    "........................RYYYYYYY",
    ".......................RYYYYYYYY",
    ".......................YYYYYYYYY",
    "......................GRRRYYRRRY",
    "......................YRRRYYRRRY",
    ".....................GRRRRRRRRRR",
    ".................GRRRRRYYYYYYYYY",
    ".................RYYYYYYYYYYYYYY",
    "..............YYYYYYYYYYYYYYYYYY",
    "...........RYYYYYYYYRYYYYYRYYYYR",
    ".........GGYYYYYYYYYYYYYYYYYYYYY",
    "........YYYYYYYYYYYYYYYYYYYYYYYY",
    ".....GRYYYYYYYYYYYYYYYYYYYYYYYYY",
    "...GYYYYYYYYYYYYYYYYYYYYYYYYYYYY",
    "......GGGGGGGGGGGGGGGGGGGGGGGGGG",
    "......GGGGGGGGGGGGGGGGGGGGGGGGGG",
    "........GGGGGGGGGGGGGGGGGGGGGGGG",
    ".........GGGGGGGGGGGGGGGGGGGGGGG",
    "...........GGGGGGGGGGGGGGGGGGGGG",
    ".........RRR.GGGGGGGGGGGGGGGGGGG",
    ".........YYY...GGGGGGGGGGGGGGGGG",
    ".........RYR.....GGGGGRRRRRRRRRR",
    "...................RRRRRRRRRRRRR",
    "...................RRRYRRYYRRYRR",
    "....................GRRRRRRRRRRR",
    ".....................GRRRRRRRRRR",
    "...................RRRGGGGGGGGGG",
    "...................YYY....GGGRGG",
    "...................RYR.......RRR",
    ".............................YYY",
    ".............................RYY",
]
MS_X, MS_Y = 8, 8                   # its place: byte across, scanline down
SKY = 2
COL = {'.': SKY, 'G': 0, 'Y': 1, 'R': 3}
SIZES = [8, 12, 16, 24, 32]         # the alien's widths (heights half)


def full(half):
    return [[COL[c] for c in row + row[::-1]] for row in half]


def scale(img, w, h):
    """w x h: each pixel the commonest non-sky color of its source block
    (sky if the block is mostly sky)"""
    H, W = len(img), len(img[0])
    out = []
    for y in range(h):
        row = []
        for x in range(w):
            y0, y1 = y * H // h, max(y * H // h + 1, (y + 1) * H // h)
            x0, x1 = x * W // w, max(x * W // w + 1, (x + 1) * W // w)
            cnt = {}
            for yy in range(y0, y1):
                for xx in range(x0, x1):
                    cnt[img[yy][xx]] = cnt.get(img[yy][xx], 0) + 1
            n = (y1 - y0) * (x1 - x0)
            sky = cnt.pop(SKY, 0)
            row.append(SKY if not cnt or sky * 2 > n else max(cnt, key=cnt.get))
        out.append(row)
    return out


def shifted(img, s, wb):
    """rows of wb bytes: img shifted s pixels right, sky around"""
    rows = []
    for r in img:
        px = [SKY] * s + r + [SKY] * (wb * 4 - s - len(r))
        rows.append([(px[i] << 6) | (px[i + 1] << 4) | (px[i + 2] << 2) | px[i + 3]
                     for i in range(0, wb * 4, 4)])
    return rows


def wbytes(w):
    """bytes stored for a sprite w pixels wide, at any of the 4 shifts"""
    return (w + 3 + 3) // 4


def compile_erase(name, rows):
    """name: sky ($AA) where the sprite's code stores a byte"""
    sky = SKY * 0x55
    print(f"{name}:")
    print("                ldd     #$AAAA")
    base = 0
    for y, r in enumerate(rows):
        if y and y % 7 == 0:
            print("                ldab    #224")
            print("                abx")
            print("                ldab    #$AA")
            base += 224
        off = y * 32 - base
        i = 0
        while i < len(r):
            if r[i] == sky:
                i += 1
                continue
            if i + 1 < len(r) and r[i + 1] != sky:
                print(f"                std     {off + i},x")
                i += 2
            else:
                print(f"                staa    {off + i},x")
                i += 1
    print("                rts")


def compile_patch(name, rows, mask):
    """name: stores only rows' bytes where mask is set (X as compile_)"""
    print(f"{name}:")
    base = 0
    for y, r in enumerate(rows):
        if y and y % 7 == 0:
            print("                ldab    #224")
            print("                abx")
            base += 224
        off = y * 32 - base
        i = 0
        while i < len(r):
            if not mask[y][i]:
                i += 1
            elif i + 1 < len(r) and mask[y][i + 1]:
                print(f"                ldd     #${r[i]:02X}{r[i + 1]:02X}")
                print(f"                std     {off + i},x")
                i += 2
            else:
                print(f"                ldaa    #${r[i]:02X}")
                print(f"                staa    {off + i},x")
                i += 1
    print("                rts")


def compile_(name, rows, skip_sky):
    sky = SKY * 0x55
    print(f"{name}:")
    base = 0
    for y, r in enumerate(rows):
        if y and y % 7 == 0:
            print("                ldab    #224")
            print("                abx")
            base += 224
        off = y * 32 - base
        i = 0
        while i < len(r):
            if skip_sky and r[i] == sky:
                i += 1
                continue
            if i + 1 < len(r) and not (skip_sky and r[i + 1] == sky):
                print(f"                ldd     #${r[i]:02X}{r[i + 1]:02X}")
                print(f"                std     {off + i},x")
                i += 2
            else:
                print(f"                ldaa    #${r[i]:02X}")
                print(f"                staa    {off + i},x")
                i += 1
    print("                rts")


print("; zorp_spr.inc: made by tools/bigspr.py: the big sprites (see the tool)")
ship = full(SHIP)
ship = [[SKY] * 4 + r + [SKY] * 4 for r in ship]     # a column of sky each side
SHIP_WB = 11
for s in (0, 2):                    # (the ship moves 2 pixels at a time
    compile_(f"ship_s{s}", shifted(ship, s, SHIP_WB), False)   # ... from an
print("ship_tab:       fdb     ship_s0,ship_s0,ship_s2,ship_s2")
ship_off = full(SHIP_OFF)
ship_off = [[SKY] * 4 + r + [SKY] * 4 for r in ship_off]
for s in (0, 2):                    # the engines going unlit: only the
    on = shifted(ship, s, SHIP_WB)  # ... bytes that differ, over the ship
    off = shifted(ship_off, s, SHIP_WB)
    compile_patch(f"ship_u{s}", off, [[a != b for a, b in zip(x, y)] for x, y in zip(on, off)])
print("ship_utab:      fdb     ship_u0,ship_u0,ship_u2,ship_u2")  # even x: shifts
                                    # ... 1 and 3 never come up; mapped to
                                    # ... their neighbors, for safety)
print(f"SHIP_W          equ     {len(ship[0])}            ; pixels, with its sky columns")
print(f"SHIP_H          equ     {len(ship)}")

def pad(lab):
    return lab + ":" + " " * max(1, 15 - len(lab))


def sized(name, img, sizes=SIZES, imgs2=None, tall=False, shifts=(0, 1, 2, 3)):
    """name<k>_s<s>: img at each of sizes (width; height half), for each
    shift (sky bytes skipped), and name<k>_e<s> its erasing; the tables,
    and name_desc: fdb name_tab, name_w, name_wb, name_h, name_etab.

    With imgs2 (a second image, or "same": a two-frame sprite drawn on
    whole bytes only, to save room): name<k>a / name<k>b draw the frames at shift 0,
    name<k>e erases either (their bytes together); name_atab / name_btab
    list each four times (every shift lands on the byte), and there are
    two descs, name_adesc and name_bdesc.  tall: heights twice the widths
    (round on the screen), not half.  shifts: those compiled (with (0, 2)
    an odd x is drawn a pixel left: half the code, for small sprites)."""
    hgt = (lambda w: 2 * w) if tall else (lambda w: max(1, w // 2))
    if imgs2 is None:
        for k, w in enumerate(sizes):
            sim = scale(img, w, hgt(w))
            for s in shifts:
                rows = shifted(sim, s, wbytes(w))
                compile_(f"{name}{k}_s{s}", rows, True)
                compile_erase(f"{name}{k}_e{s}", rows)
        use = [max(t for t in shifts if t <= s) for s in range(4)]
        for t, suf in (("tab", "s"), ("etab", "e")):
            print(f"{name}_{t}:")
            for k in range(len(sizes)):
                print("                fdb     " + ",".join(f"{name}{k}_{suf}{use[s]}" for s in range(4)))
        tabs = [("desc", f"{name}_tab")]
        wb = [wbytes(w) for w in sizes]
    else:
        sky = SKY * 0x55
        for k, w in enumerate(sizes):
            ra = shifted(scale(img, w, max(1, w // 2)), 0, w // 4)
            compile_(f"{name}{k}a", ra, True)
            if imgs2 == "same":         # (one frame: b is a)
                rb = ra
                print(f"{name}{k}b      equ     {name}{k}a")
            else:
                rb = shifted(scale(imgs2, w, max(1, w // 2)), 0, w // 4)
                compile_(f"{name}{k}b", rb, True)
            union = [[sky if a == sky and b == sky else 0 for a, b in zip(x, y)]
                     for x, y in zip(ra, rb)]
            compile_erase(f"{name}{k}e", union)
        for t, suf in (("atab", "a"), ("btab", "b"), ("etab", "e")):
            print(f"{name}_{t}:")
            for k in range(len(sizes)):
                print("                fdb     " + ",".join([f"{name}{k}{suf}"] * 4))
        tabs = [("adesc", f"{name}_atab"), ("bdesc", f"{name}_btab")]
        wb = [w // 4 for w in sizes]
    print(pad(f"{name}_w") + "fcb     " + ",".join(str(w) for w in sizes))
    print(pad(f"{name}_wb") + "fcb     " + ",".join(str(b) for b in wb))
    print(pad(f"{name}_h") + "fcb     " + ",".join(str(hgt(w)) for w in sizes))
    for d, t in tabs:
        print(pad(f"{name}_{d}") + f"fdb     {t},{name}_w,{name}_wb,{name}_h,{name}_etab")


sized("sh", full(SHIP), imgs2="same")         # the ship pulling away
                                # ... (the level's end: whole bytes)

sized("al", full(ALIEN), shifts=(0, 2))   # the aliens (even pixels)
sized("ps", full(PSHOT), [2, 2, 4, 6, 8], shifts=(0, 2))   # the shots
sized("as", [[COL[c] for c in r] for r in BOMB], [2, 2, 3, 4, 6], tall=True, shifts=(0, 2))
sized("x", [[COL[c] for c in r] for r in EX1],     # explosions (whole bytes)
      imgs2=[[COL[c] for c in r] for r in EX2])

# the approach: distance 4 (far) to 1 (near); width 32 / distance
size, recip = [], []
for z in range(64):
    d = 4 - 3 * z / 63
    w = 32 / d
    size.append(min(range(len(SIZES)), key=lambda k: abs(SIZES[k] - w)))
    recip.append(min(255, round(256 / d)))
for name, t in (("pz_size", size), ("pz_recip", recip)):
    print(f"{name}:")
    for i in range(0, 64, 16):
        print("                fcb     " + ",".join(str(v) for v in t[i:i + 16]))

# the moon: drawn (when aliens have passed in front) at fixed places,
# round (13 pixels by 24 scanlines), lit from the left, its right limb in
# red.  On a stock ROM the timer interrupt's hook, JMP $8AAA, lies in the
# screen at scanline 16, bytes 6-8: 7E 8A AA, yellow red red sky, sky
# green sky sky, sky x 4.  The moon is placed so its limb is those first
# four pixels, and the green one is a star: the moon stores exactly those
# bytes there, so redrawing it never changes the hook, even for an instant.
MOON = {}
for y in range(4, 30):
    xs = [x for x in range(8, 30) if ((x - 20.0) / 6.6) ** 2 + ((y - 16.5) / 12.0) ** 2 <= 1.0]
    for x in xs:
        MOON[(x, y)] = 'Y'
    if xs:
        MOON[(xs[-1], y)] = MOON[(xs[-2], y)] = 'R'
for x, y in ((17, 10), (18, 10), (19, 20), (20, 20), (16, 24), (21, 13)):   # craters
    MOON[(x, y)] = 'R'
MOON[(29, 16)] = 'G'                # (the hook's star)
STARS = [(100, 8), (60, 64), (44, 46), (116, 52), (6, 40), (88, 70)]


def fixed(name, pix):
    """name: code storing the bytes of pix ((x, y): color) at their places"""
    bytes_ = {}
    for (x, y), c in pix.items():
        bytes_.setdefault((y, x // 4), [SKY] * 4)[x % 4] = COL[c]
    print(f"{name}:")
    for (y, b) in sorted(bytes_):
        p = bytes_[(y, b)]
        v = (p[0] << 6) | (p[1] << 4) | (p[2] << 2) | p[3]
        print(f"                ldaa    #${v:02X}")
        print(f"                staa    SCREEN+{y * 32 + b}")
    print("                rts")
    return bytes_


mb = fixed("moon_draw", MOON)
assert mb[(16, 6)] == [1, 3, 3, SKY] and mb[(16, 7)] == [SKY, 0, SKY, SKY], "moon/hook"
print(f"MOON_LIM        equ     SCREEN+{(max(y for (x, y) in MOON) + 1) * 32}   ; (below: clear of it)")
fixed("stars_draw", {p: 'G' for p in STARS})

# the mothership: 64x32, run-length coded a row at a time: pairs N, BYTE
# (N bytes of BYTE; sky bytes, $AA, are skipped, not stored), 16 bytes a
# row.  It hovers, so it's drawn once and touched up when something
# passes in front (as the moon is).  It must not store over the ROM's
# hook (scanline 16, bytes 6-8).
ms = [[COL[c] for c in r + r[::-1]] for r in MOTHER]
print(f"MS_X            equ     {MS_X}")
print(f"MS_Y            equ     {MS_Y}")
print(f"MS_ROWS         equ     {len(ms)}")
print("ms_data:")
nbytes = 0
for y, row in enumerate(ms):
    bs = [(row[i] << 6) | (row[i + 1] << 4) | (row[i + 2] << 2) | row[i + 3] for i in range(0, 64, 4)]
    if MS_Y + y == 16:
        for b in range(16):
            assert not (6 <= MS_X + b <= 8 and bs[b] != SKY * 0x55), "mothership over the hook"
    runs = []
    for b in bs:
        if runs and runs[-1][1] == b:
            runs[-1][0] += 1
        else:
            runs.append([1, b])
    print("                fcb     " + ",".join(f"{n},${b:02X}" for n, b in runs))
    nbytes += 2 * len(runs)
print(f"; ({nbytes} bytes)")

# its lights: the five yellow weapon pods hanging under its hull, the
# weak points.  For each: its first byte's address (its cap's row; its
# two yellow rows follow, 32 on), how many bytes (1-2), and its bytes in
# each state, lit (yellow), damaged or flashing (red), gone (sky): three
# rows of two each (a lone byte: the second unused); then its middle
# across (pixels), its place in the world (across, and a height just
# under it: its bombs, its burst), and the underside where it hung once
# it's gone (the 2-pixel columns: first, how many; the scanline).
# (each: its yellow rows, two, from the first; its columns across the
# whole width): the weapon pods hanging under the hull
PODS = [(24, 9, 11), (31, 19, 21), (33, 29, 34), (31, 42, 44), (24, 52, 54)]
BOSS_NZ = 16
dist = 4 - 3 * BOSS_NZ / 63
rc = min(255, round(256 / dist))
print(f"BOSS_NZ         equ     {BOSS_NZ}            ; the mothership's nearness")
bottom = MS_Y + len(MOTHER)
print(f"BOSS_STOP       equ     {MS_Y + 22}            ; a rising shot meets its underside")
print(f"BOSS_BH         equ     {round((56 - bottom) * 256 / (2 * rc))}            ; its bombs start: height (under it)")
print(f"MS_LEFT         equ     {MS_X * 4 + 6}")
print(f"MS_RIGHT        equ     {MS_X * 4 + 58}")
print("lights:")
full_rows = [r + r[::-1] for r in MOTHER]
for r0, c0, c1 in PODS:
    g = list(range(c0, c1 + 1))
    PROWS = (r0 - 1, r0, r0 + 1)            # its cap, its two yellow rows
    b0, b1 = (MS_X * 4 + g[0]) // 4, (MS_X * 4 + g[-1]) // 4
    n = b1 - b0 + 1
    out = []
    for state in ('lit', 'red', 'gone'):
        for r in PROWS:
            row = [COL[c] for c in full_rows[r]]
            for x in g:
                if state == 'red' and row[x] == COL['Y']:
                    row[x] = COL['R']
                if state == 'gone':
                    row[x] = SKY
            vals = []
            for b in range(b0, b0 + 2):
                i = (b - MS_X) * 4
                vals.append((row[i] << 6) | (row[i + 1] << 4) | (row[i + 2] << 2) | row[i + 3]
                            if b <= b1 else 0)
            out += vals
    mid = MS_X * 4 + (g[0] + g[-1]) / 2
    wx = round((mid - 64) * 256 / (2 * rc))
    wh = round((56 - (MS_Y + r0 + 3)) * 256 / (2 * rc))     # (a burst just under it)
    # the underside where it hung, once it's gone: the hull above (the
    # deepest of its columns: a shot must never stop over the hull)
    cs, ce = c0 // 2, c1 // 2
    hull = 0
    for c in range(cs * 2, ce * 2 + 2):
        rows = [y for y, rr in enumerate(full_rows) if rr[c] != '.' and not (y >= r0 - 1 and c0 <= c <= c1)]
        hull = max(hull, MS_Y + max(rows) + 1 if rows else 0)
    print(f"                fdb     SCREEN+{(r0 - 1) * 32 + MS_Y * 32 + b0}")
    print(f"                fcb     {n}," + ",".join(f"${v:02X}" for v in out)
          + f",{round(mid)},{wx & 0xFF},{wh & 0xFF},{cs},{ce - cs + 1},{hull}")
# its underside: for each 2-pixel column across its width, the scanline
# just under its lowest pixel there (a climbing shot stops there; past its
# edges, 0: no hull).  The game keeps a copy that opens up as pods go.
under = []
for c in range(0, 64, 2):
    rows = [y for y, r in enumerate(full_rows) if r[c] != '.' or r[c + 1] != '.']
    under.append(MS_Y + max(rows) + 1 if rows else 0)
print("ms_under:")
for i in range(0, 32, 16):
    print("                fcb     " + ",".join(str(v) for v in under[i:i + 16]))
LT_SZ = 2 + 1 + 18 + 2 + 1 + 3
print(f"LT_SZ           equ     {LT_SZ}")

# sin64: 64 sin(2 pi i / 256), signed bytes (the aliens' loops)
import math
print("sin64:")
for i in range(0, 256, 16):
    print("                fcb     " + ",".join(str(round(64 * math.sin(2 * math.pi * j / 256)) & 0xFF)
                                          for j in range(i, i + 16)))
