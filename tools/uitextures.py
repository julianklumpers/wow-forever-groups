#!/usr/bin/env python3
"""Writes the design system's corner textures to media/ui/ (white with alpha;
the addon tints them). The icons beside them (icon-*.tga) come from the
design itself; this does not touch them.

- corner-fill.tga: a quarter disc, the round corner of a filled box.
- corner-ring-<r>.tga: a quarter ring one screen pixel thick at radius r,
  the round corner of a box's 1 px edge.
- glow-soft.tga: a white, blurred oval, the soft halo behind titles.
- icon-check.tga: a check mark (shown 10-20 px), on a killed boss's badge.
- icon-clock.tga: a clock face with two hands (shown about 12 px), before
  the time left to accept a group.
- icon-pin.tga: a map pin (shown about 10 px), before a place on the Raids
  tab.
- icon-note.tga: a page with a folded corner and text lines (shown about
  12 px), before a Group Finder listing's note on a group's card.
- circle-ring.tga, circle-fill.tga: a solid ring (shown about 26 px wide,
  1 px line) and a disc, a boss's number in the bosses list.
- circle-dashed.tga: a dashed ring (shown about 24 px wide, 1 px line, 16
  dashes), around the + of an open spot of a raid leader's plan.
- glow-corner.tga, glow-edge.tga: a soft glow outside a box with round
  corners (GLOW_MARGIN wide, around corners of GLOW_RADIUS), in nine pieces.
- glow-round.tga: a disc fading out softly, the shade behind a party
  composer's round portrait (shown about 1.5 times the portrait).
- portrait-ring.tga, portrait-dashed.tga: a solid and a dashed ring around a
  round portrait (shown about 80 px wide, 2 and 1.2 px lines).
- portrait-vignette.tga: a disc clear in the middle and dark towards its
  edge, the inner shade of a round portrait.

Run: python3 tools/uitextures.py
"""
import math
import os
import struct

SIZE = 64
SAMPLES = 4
OUT = os.path.join(os.path.dirname(__file__), "..", "media", "ui")


def write_tga(path, size, alpha_at):
    pixels = bytearray()
    # TGA rows go bottom-up.
    for row in range(size - 1, -1, -1):
        for col in range(size):
            a = max(0, min(255, int(round(alpha_at(col, row) * 255))))
            pixels += bytes((255, 255, 255, a))
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, size, size, 32, 8)
    with open(path, "wb") as out:
        out.write(header)
        out.write(pixels)


def coverage(col, row, inside):
    hits = 0
    for sy in range(SAMPLES):
        for sx in range(SAMPLES):
            x = col + (sx + 0.5) / SAMPLES
            y = row + (sy + 0.5) / SAMPLES
            if inside(x, y):
                hits += 1
    return hits / (SAMPLES * SAMPLES)


def corner_fill():
    # The top-left corner: the circle's centre is the tile's bottom-right.
    def inside(x, y):
        return math.hypot(SIZE - x, SIZE - y) <= SIZE
    return lambda col, row: coverage(col, row, inside)


def corner_ring(radius):
    # Shown radius px wide, so one screen pixel is SIZE / radius texels.
    thickness = SIZE / radius

    def inside(x, y):
        d = math.hypot(SIZE - x, SIZE - y)
        return SIZE - thickness <= d <= SIZE
    return lambda col, row: coverage(col, row, inside)


def write_glow(path, width, height):
    pixels = bytearray()
    for row in range(height - 1, -1, -1):
        for col in range(width):
            dx = (col + 0.5 - width / 2) / (width / 2)
            dy = (row + 0.5 - height / 2) / (height / 2)
            a = math.exp(-3.2 * (dx * dx + dy * dy))
            a = max(0.0, a - 0.04) / 0.96
            pixels += bytes((255, 255, 255, int(round(a * 255))))
    header = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, width, height, 32, 8)
    with open(path, "wb") as out:
        out.write(header)
        out.write(pixels)


GLOW_MARGIN = 12
GLOW_RADIUS = 8


def glow_at(distance):
    if distance <= 0:
        return 0.0
    return math.exp(-((distance / (GLOW_MARGIN * 0.46)) ** 2))


def glow_corner():
    # The top-left corner: the box's corner circle ends at the tile's
    # bottom-right; the glow lies outside it.
    tile = GLOW_MARGIN + GLOW_RADIUS
    scale = tile / SIZE

    def alpha(col, row):
        x, y = (col + 0.5) * scale, (row + 0.5) * scale
        return glow_at(math.hypot(tile - x, tile - y) - GLOW_RADIUS)
    return alpha


def glow_edge():
    # The left edge: the box starts GLOW_MARGIN in from the tile's left.
    tile = GLOW_MARGIN + GLOW_RADIUS
    scale = tile / SIZE

    def alpha(col, row):
        x = (col + 0.5) * scale
        return glow_at(GLOW_MARGIN - x)
    return alpha


def circle_ring():
    shown = 26
    thickness = SIZE / shown * 1.0
    centre = SIZE / 2

    def inside(x, y):
        d = math.hypot(x - centre, y - centre)
        return centre - thickness <= d <= centre
    return lambda col, row: coverage(col, row, inside)


def circle_dashed():
    shown = 24
    thickness = SIZE / shown * 1.0
    dashes = 16
    centre = SIZE / 2

    def inside(x, y):
        d = math.hypot(x - centre, y - centre)
        if not (centre - thickness <= d <= centre):
            return False
        angle = (math.atan2(y - centre, x - centre) + math.pi) / (2 * math.pi)
        return (angle * dashes) % 1 < 0.55
    return lambda col, row: coverage(col, row, inside)


def circle_fill():
    centre = SIZE / 2

    def inside(x, y):
        return math.hypot(x - centre, y - centre) <= centre
    return lambda col, row: coverage(col, row, inside)


BIG = 128


def big_coverage(col, row, inside):
    hits = 0
    for sy in range(SAMPLES):
        for sx in range(SAMPLES):
            if inside(col + (sx + 0.5) / SAMPLES, row + (sy + 0.5) / SAMPLES):
                hits += 1
    return hits / (SAMPLES * SAMPLES)


def glow_round():
    centre = BIG / 2

    def alpha(col, row):
        d = math.hypot(col + 0.5 - centre, row + 0.5 - centre) / centre
        if d >= 1:
            return 0.0
        fade = math.exp(-((max(0.0, d - 0.62) / 0.2) ** 2))
        return max(0.0, fade - 0.03) / 0.97
    return alpha


def portrait_ring(line):
    shown = 80
    thickness = BIG / shown * line
    centre = BIG / 2

    def inside(x, y):
        d = math.hypot(x - centre, y - centre)
        return centre - thickness <= d <= centre
    return lambda col, row: big_coverage(col, row, inside)


def portrait_dashed():
    shown = 80
    thickness = BIG / shown * 1.2
    dashes = 52
    centre = BIG / 2

    def inside(x, y):
        d = math.hypot(x - centre, y - centre)
        if not (centre - thickness <= d <= centre):
            return False
        angle = (math.atan2(y - centre, x - centre) + math.pi) / (2 * math.pi)
        return (angle * dashes) % 1 < 0.55
    return lambda col, row: big_coverage(col, row, inside)


def portrait_vignette():
    centre = BIG / 2

    def alpha(col, row):
        d = math.hypot(col + 0.5 - centre, row + 0.5 - centre) / centre
        edge = max(0.0, min(1.0, (centre - d * centre) + 0.5))
        shade = max(0.0, (d - 0.45) / 0.55) ** 1.6
        return edge * min(1.0, shade)
    return alpha


def icon_check():
    # Two strokes, round ends, about an eighth of the tile thick.
    points = [(0.22, 0.53), (0.42, 0.72), (0.79, 0.32)]
    width = 0.09 * SIZE

    def near_segment(x, y, a, b):
        ax, ay = a[0] * SIZE, a[1] * SIZE
        bx, by = b[0] * SIZE, b[1] * SIZE
        dx, dy = bx - ax, by - ay
        t = max(0.0, min(1.0, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)))
        return math.hypot(x - (ax + t * dx), y - (ay + t * dy)) <= width

    def inside(x, y):
        return near_segment(x, y, points[0], points[1]) or near_segment(x, y, points[1], points[2])
    return lambda col, row: coverage(col, row, inside)


def icon_clock():
    centre = SIZE / 2
    width = 0.085 * SIZE
    radius = SIZE / 2 - width
    hands = [(0.5, 0.5, 0.5, 0.27), (0.5, 0.5, 0.66, 0.6)]

    def near_segment(x, y, ax, ay, bx, by):
        ax, ay, bx, by = ax * SIZE, ay * SIZE, bx * SIZE, by * SIZE
        dx, dy = bx - ax, by - ay
        t = max(0.0, min(1.0, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)))
        return math.hypot(x - (ax + t * dx), y - (ay + t * dy)) <= width * 0.9

    def inside(x, y):
        d = math.hypot(x - centre, y - centre)
        if abs(d - radius) <= width:
            return True
        return any(near_segment(x, y, *hand) for hand in hands)
    return lambda col, row: coverage(col, row, inside)


def icon_pin():
    # A map pin: a disc narrowing to a point below, with a hole in its head.
    cx, cy, r = 0.5 * SIZE, 0.38 * SIZE, 0.27 * SIZE
    tip = 0.94 * SIZE
    hole = 0.1 * SIZE
    # Where the sides leave the disc: tangent from the tip.
    d = tip - cy
    angle = math.asin(r / d)

    def inside(x, y):
        dx, dy = x - cx, y - cy
        if math.hypot(dx, dy) <= hole:
            return False
        if math.hypot(dx, dy) <= r:
            return True
        if y < cy or y > tip:
            return False
        return abs(x - cx) <= (tip - y) * math.tan(angle)
    return lambda col, row: coverage(col, row, inside)


def icon_note():
    # A page outline with its top right corner folded, and three text lines.
    width = 0.07 * SIZE
    left, right, top, bottom = 0.2 * SIZE, 0.8 * SIZE, 0.08 * SIZE, 0.92 * SIZE
    fold = 0.22 * SIZE
    segments = [
        (left, top, right - fold, top), (right - fold, top, right, top + fold),
        (right, top + fold, right, bottom), (right, bottom, left, bottom), (left, bottom, left, top),
        (right - fold, top, right - fold, top + fold), (right - fold, top + fold, right, top + fold),
        (0.33 * SIZE, 0.45 * SIZE, 0.67 * SIZE, 0.45 * SIZE),
        (0.33 * SIZE, 0.61 * SIZE, 0.67 * SIZE, 0.61 * SIZE),
        (0.33 * SIZE, 0.77 * SIZE, 0.55 * SIZE, 0.77 * SIZE),
    ]

    def near_segment(x, y, ax, ay, bx, by):
        dx, dy = bx - ax, by - ay
        t = max(0.0, min(1.0, ((x - ax) * dx + (y - ay) * dy) / (dx * dx + dy * dy)))
        return math.hypot(x - (ax + t * dx), y - (ay + t * dy)) <= width / 2

    def inside(x, y):
        return any(near_segment(x, y, *segment) for segment in segments)
    return lambda col, row: coverage(col, row, inside)


def main():
    os.makedirs(OUT, exist_ok=True)
    write_tga(os.path.join(OUT, "corner-fill.tga"), SIZE, corner_fill())
    for radius in (4, 5, 6, 7, 8, 9, 10, 11, 12):
        write_tga(os.path.join(OUT, "corner-ring-%d.tga" % radius), SIZE, corner_ring(radius))
    write_glow(os.path.join(OUT, "glow-soft.tga"), 128, 64)
    write_tga(os.path.join(OUT, "circle-ring.tga"), SIZE, circle_ring())
    write_tga(os.path.join(OUT, "circle-fill.tga"), SIZE, circle_fill())
    write_tga(os.path.join(OUT, "circle-dashed.tga"), SIZE, circle_dashed())
    write_tga(os.path.join(OUT, "icon-check.tga"), SIZE, icon_check())
    write_tga(os.path.join(OUT, "icon-clock.tga"), SIZE, icon_clock())
    write_tga(os.path.join(OUT, "icon-pin.tga"), SIZE, icon_pin())
    write_tga(os.path.join(OUT, "icon-note.tga"), SIZE, icon_note())
    write_tga(os.path.join(OUT, "glow-corner.tga"), SIZE, glow_corner())
    write_tga(os.path.join(OUT, "glow-edge.tga"), SIZE, glow_edge())
    write_tga(os.path.join(OUT, "glow-round.tga"), BIG, glow_round())
    write_tga(os.path.join(OUT, "portrait-ring.tga"), BIG, portrait_ring(2))
    write_tga(os.path.join(OUT, "portrait-dashed.tga"), BIG, portrait_dashed())
    write_tga(os.path.join(OUT, "portrait-vignette.tga"), BIG, portrait_vignette())


if __name__ == "__main__":
    main()
