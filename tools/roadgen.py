#!/usr/bin/env python3
"""roadgen.py: the road shapes for src/zorp.asm (build/zorp_road.inc).

The ground's bands fill a trapezoid: TOPW dots wide (of the screen's 256)
at the ground's top, the whole width at its bottom, centered.  A
semigraphics block is 4 dots wide (two to a character cell); it is in the
road when its middle is.  For each character row of the ground a
descriptor:

    fcb  NB, NE         black cells at each side, edge cells at each side
    fcb  left edge masks (NE), right edge masks (NE)

an edge mask holding the cell's block bits that lie in the road (SG4:
bits 3-0, two block rows; SG6: bits 5-0, three).  Between the edges the
cells are wholly in the road.  The row's cells: NB black, the left edges,
32 - 2 (NB + NE) whole, the right edges, NB black.

    python3 tools/roadgen.py > build/zorp_road.inc
"""

TOPW = 200          # the road's width at the ground's top, in dots (of 256)
LINES = 60          # the ground's scanlines


def masks(block_lines, rows_per_cell):
    rows = []
    for r in range(5):
        cells = []
        for c in range(32):
            m = 0
            for k in range(rows_per_cell):
                y = (r * rows_per_cell + k) * block_lines + block_lines / 2
                half = (TOPW + (256 - TOPW) * y / LINES) / 2
                for side in range(2):           # left block, right block
                    mid = c * 8 + side * 4 + 2
                    if 128 - half <= mid < 128 + half:
                        bit = (rows_per_cell - 1 - k) * 2 + (1 - side)
                        m |= 1 << bit
            cells.append(m)
        rows.append(cells)
    return rows


def descriptors(rows, full):
    out = []
    for cells in rows:
        nb = next(i for i, m in enumerate(cells) if m)
        ne = next(i for i, m in enumerate(cells[nb:]) if m == full)
        assert cells[nb + ne:32 - nb - ne] == [full] * (32 - 2 * (nb + ne))
        left = cells[nb:nb + ne]
        right = cells[32 - nb - ne:32 - nb]
        out.append((nb, ne, left, right))
    return out


def emit(name, descs):
    print(f"{name}:")
    for nb, ne, left, right in descs:
        b = [nb, ne] + left + right
        print("                fcb     " + ",".join(f"${x:02X}" for x in b))


print("; zorp_road.inc: made by tools/roadgen.py (TOPW %d): the road's" % TOPW)
print("; shape, a descriptor a character row (see the tool)")
print("ROAD_TOPW       equ     %d             ; dots (of 256) at the ground's top" % TOPW)
emit("road4", descriptors(masks(6, 2), 0x0F))
emit("road6", descriptors(masks(4, 3), 0x3F))
print("roadflat:")
for _ in range(5):
    print("                fcb     $00,$00")
