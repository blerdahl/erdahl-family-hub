#!/usr/bin/env python3
"""Draw the Erdahl Family Hub app icon: a house with a heart, no transparency."""

import struct
import zlib
from pathlib import Path

SIZE = 1024


def chunk(tag: bytes, data: bytes) -> bytes:
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)


def blend(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def heart(px, py, cx, cy, scale):
    x = (px - cx) / scale
    y = (cy - py) / scale
    a = x * x + y * y - 1
    return a * a * a - x * x * y * y * y <= 0


def inside_triangle(px, py, points):
    (x1, y1), (x2, y2), (x3, y3) = points

    def sign(ax, ay, bx, by, cx, cy):
        return (ax - cx) * (by - cy) - (bx - cx) * (ay - cy)

    d1 = sign(px, py, x1, y1, x2, y2)
    d2 = sign(px, py, x2, y2, x3, y3)
    d3 = sign(px, py, x3, y3, x1, y1)
    has_neg = d1 < 0 or d2 < 0 or d3 < 0
    has_pos = d1 > 0 or d2 > 0 or d3 > 0
    return not (has_neg and has_pos)


def pixel(x, y):
    # Warm terracotta field, slightly deeper toward the edges.
    nx = (x - 512) / 512
    ny = (y - 512) / 512
    dist = min(1.0, (nx * nx + ny * ny) ** 0.5)
    bg = blend((232, 164, 126), (176, 92, 64), dist * 0.85)

    # Chimney, drawn before the roof so the roof overlaps its base.
    if 600 <= x <= 688 and 300 <= y <= 430:
        bg = (122, 62, 48)
    # House body.
    if 300 <= x <= 724 and 470 <= y <= 820:
        bg = (255, 246, 236)
        # A soft inner edge so the body doesn't look like a flat sticker.
        if x < 318 or x > 706 or y < 486:
            bg = (244, 228, 210)
    # Roof.
    if inside_triangle(x, y, ((236, 500), (512, 236), (788, 500))):
        roof = (122, 64, 48)
        if inside_triangle(x, y, ((268, 500), (512, 276), (756, 500))):
            roof = (138, 74, 54)
        bg = roof
    # Door.
    if 462 <= x <= 562 and 640 <= y <= 820:
        bg = (92, 56, 48)
        if 500 <= x <= 518 and 700 <= y <= 718:
            bg = (232, 196, 140)
    # Window.
    if 352 <= x <= 452 and 540 <= y <= 640:
        bg = (232, 196, 150)
        if 396 <= x <= 408 or 584 <= y <= 596:
            bg = (122, 72, 52)
        if abs(x - 402) <= 6 or abs(y - 590) <= 6:
            bg = (122, 72, 52)
    # Heart on the upper right of the house, clear of the door.
    if heart(x, y, 630, 555, 70):
        bg = (176, 64, 80)
        if heart(x, y, 622, 548, 24):
            bg = (196, 96, 104)
    return bg


def main():
    raw = bytearray()
    for y in range(SIZE):
        raw.append(0)
        for x in range(SIZE):
            raw.extend(pixel(x, y))
    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0))
    png += chunk(b"sRGB", b"\x00")
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    png += chunk(b"IEND", b"")
    destination = Path(__file__).resolve().parents[1] / "ErdahlFamilyHub" / "Assets.xcassets" / "AppIcon.appiconset" / "AppIcon.png"
    destination.write_bytes(png)
    print(f"wrote {destination} ({len(png)} bytes)")


if __name__ == "__main__":
    main()
