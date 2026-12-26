#!/usr/bin/env python3
"""Measure the reference screenshots the way docs/visual-specification.md does.

The numbers in that document were produced with this script.  It is a
read-only measuring aid: it opens images you point it at, prints numbers and
writes nothing.

    tools/measure-reference.py panels  shot.jpg     # ground, pills, padding
    tools/measure-reference.py text    shot.jpg     # glyph boxes -> font size
    tools/measure-reference.py dots    shot.jpg     # pager dots of the centre pill
    tools/measure-reference.py dock    shot.jpg     # dock items at the bottom
    tools/measure-reference.py colors  shot.jpg     # panel fill / alpha / base
    tools/measure-reference.py all     shot.jpg

Requires Pillow (`python-pillow`).  The screenshots are *not* part of this
repository - supply your own copy of the reference capture.

How to read a result
--------------------
"observable" values are read straight off the pixels.  Several properties are
*not* observable in a static capture and must not be quoted as measurements:
the dock's distance to the screen edge (the captures crop the desktop below
the icons), hover magnification, animation timing, and anything that happens
outside the captured frames.  The specification marks those as estimates.
"""

from __future__ import annotations

import statistics as st
import sys

try:
    from PIL import Image
except ImportError:  # pragma: no cover - dependency check
    sys.exit("Pillow is required: sudo pacman -S --needed python-pillow")


# A panel pixel: much darker than the wallpaper far below it in the same column.
def panel_mask(im, y0=0, y1=80, drop=45):
    px = im.convert("RGB").load()
    w, h = im.size
    mask = {}
    for y in range(y0, y1):
        row = []
        for x in range(w):
            r, g, b = px[x, y]
            rr, rg, rb = px[x, min(h - 1, y + 300)]
            if (r + g + b) < (rr + rg + rb) - drop:
                row.append(x)
        mask[y] = row
    return mask


def runs(values, gap=6, minimum=20):
    out, start, prev = [], None, None
    for v in values:
        if start is None:
            start = prev = v
        elif v - prev > gap:
            out.append((start, prev))
            start = prev = v
        else:
            prev = v
    if start is not None:
        out.append((start, prev))
    return [(a, b) for a, b in out if b - a >= minimum]


def cmd_panels(path):
    im = Image.open(path)
    mask = panel_mask(im)
    best = max(mask, key=lambda y: len(mask[y]))
    spans = runs(mask[best])
    print(f"image            {path}  {im.size[0]}x{im.size[1]}")
    print(f"widest row       y={best}  (fill broken up by glyphs)")
    for a, b in spans:
        print(f"  fill run       x {a}..{b}  width {b - a + 1}")
    rows = [y for y in mask if len(mask[y]) > 100]
    if rows:
        print(f"panel rows       y {min(rows)}..{max(rows)}  height {max(rows) - min(rows) + 1}")
        print(f"top margin       {min(rows)} px")
    print("\nnote: a pill edge is only a pill edge if it borders a gap; glyph ink")
    print("      inside a pill splits the fill into several runs.")


def cmd_text(path, x0, x1, y0, y1, threshold=430):
    im = Image.open(path).convert("RGB")
    px = im.load()
    cols = {}
    for y in range(y0, y1):
        for x in range(x0, x1):
            r, g, b = px[x, y]
            if r + g + b > threshold:
                cols.setdefault(x, []).append(y)
    xs = sorted(cols)
    if not xs:
        print("no glyphs found in that region")
        return
    for a, b in runs(xs, gap=4, minimum=1):
        ys = [y for x in range(a, b + 1) for y in cols.get(x, [])]
        height = max(ys) - min(ys) + 1
        colour = px[(a + b) // 2, min(ys)]
        print(f"  glyph x {a:4d}..{b:4d} w={b - a + 1:2d}  y {min(ys)}..{max(ys)} "
              f"h={height:2d}  sample #{colour[0]:02x}{colour[1]:02x}{colour[2]:02x}")
    print("\ndigit cap height h -> font size ~= h / 0.72 (FiraCode digits)")


def cmd_dots(path, x0=578, x1=701, y=30, threshold=300):
    im = Image.open(path).convert("RGB")
    px = im.load()
    bright = [x for x in range(x0, x1) if sum(px[x, y]) > threshold]
    print(f"row y={y}: bright runs (active dot only at this threshold)")
    for a, b in runs(bright, gap=2, minimum=3):
        print(f"  dot x {a}..{b}  diameter {b - a + 1}")
    print("active dot centre:", runs(bright, gap=2, minimum=3))


def cmd_colors(path, x_in=300, x_out=1160, y0=2, y1=8):
    """Fit the panel fill alpha from two columns with different wallpapers.

    The wallpaper is sampled immediately *above* the panel (the only place a
    capture is guaranteed to show it) and the fill inside the pill.
    """
    im = Image.open(path).convert("RGB")
    px = im.load()
    width = im.size[0]

    def sample(x, a, b):
        return tuple(int(st.median([px[x, y][c] for y in range(a, b)])) for c in range(3))

    def show(label, x):
        fill = sample(x, 12, 46)
        bg = sample(x, y0, y1)
        print(f"  x={x:4d} fill #{fill[0]:02x}{fill[1]:02x}{fill[2]:02x} {fill}"
              f"   wallpaper above #{bg[0]:02x}{bg[1]:02x}{bg[2]:02x} {bg}")
        return fill, bg

    print("samples (fill inside the pill, wallpaper just above it):")
    fill_a, bg_a = show("A", x_in)
    fill_b, bg_b = show("B", min(x_out, width - 1))
    d_out = max(abs(fill_a[i] - fill_b[i]) for i in range(3))
    d_bg = max(abs(bg_a[i] - bg_b[i]) for i in range(3))
    print(f"max |d fill| = {d_out}, max |d wallpaper| = {d_bg}")
    if d_bg < 4:
        print("the two columns have (almost) the same wallpaper - cannot fit an alpha;")
        print("pick two columns with visibly different backgrounds (x_in / x_out).")
        return
    alpha = 1.0 - d_out / d_bg
    base = tuple(round((fill_a[i] - (1 - alpha) * bg_a[i]) / alpha) for i in range(3))
    print(f"=> fitted alpha  ~ {alpha:.2f}")
    print(f"=> fitted base   #{base[0]:02x}{base[1]:02x}{base[2]:02x}  {base}")
    print("   (image compression makes the digits wobble by ~1; quote one decimal)")


def cmd_dock(path, y0=None, y1=None, x0=350, x1=950, threshold=380):
    """Locate the dock items at the bottom of a capture.

    The Reddit caption bar of the supplied images starts at an unpredictable
    row, so caption text can bleed into the band.  Only groups that are tall
    enough to be an icon (>= 18 rows) and narrow enough to be one item
    (14..45 px) are reported.
    """
    im = Image.open(path).convert("RGB")
    px = im.load()
    w, h = im.size
    y0 = y0 if y0 is not None else max(0, h - 170)
    y1 = y1 if y1 is not None else max(0, h - 60)
    cols = {}
    for y in range(y0, y1):
        for x in range(x0, x1):
            if sum(px[x, y]) > threshold:
                cols.setdefault(x, []).append(y)
    xs = sorted(cols)
    items = []
    for a, b in runs(xs, gap=5, minimum=7):
        ys = [y for x in range(a, b + 1) for y in cols.get(x, [])]
        height = max(ys) - min(ys) + 1
        if 14 <= b - a + 1 <= 45 and height >= 18:
            items.append((a, b, height))
    if not items:
        print(f"no dock items found in y {y0}..{y1} (x {x0}..{x1}).")
        print("Pass an explicit band: measure-reference.py dock IMAGE Y0 Y1")
        return
    print(f"band y {y0}..{y1}: {len(items)} dock item(s)")
    for a, b, height in items:
        print(f"  item x {a:4d}..{b:4d}  width {b - a + 1:2d}  ink height {height}")
    span = items[-1][1] - items[0][0] + 1
    print(f"span {span} px, centre {(items[0][0] + items[-1][1]) // 2} "
          f"(image centre {w // 2})")
    print("pitch:", [items[i + 1][0] - items[i][0] for i in range(len(items) - 1)])
    print("\nthe desktop is cropped below the items in the supplied captures:")
    print("the distance to the screen edge is NOT measurable from them.")


def main(argv):
    if len(argv) < 2:
        print(__doc__)
        return 2
    command, path = argv[0], argv[1]
    rest = argv[2:]
    if command == "panels":
        cmd_panels(path)
    elif command == "text":
        bounds = [int(v) for v in rest] if len(rest) == 4 else [108, 567, 10, 49]
        cmd_text(path, *bounds)
    elif command == "dots":
        cmd_dots(path)
    elif command == "colors":
        cmd_colors(path)
    elif command == "dock":
        band = [int(v) for v in rest] if len(rest) >= 2 else []
        cmd_dock(path, *band)
    elif command == "all":
        cmd_panels(path)
        print("\n-- text (left pill) --")
        cmd_text(path, 108, 567, 10, 49)
        print("\n-- pager dots --")
        cmd_dots(path)
        print("\n-- panel fill --")
        cmd_colors(path)
        print("\n-- dock --")
        cmd_dock(path)
    else:
        print(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
