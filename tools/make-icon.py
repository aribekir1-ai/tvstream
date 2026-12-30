#!/usr/bin/env python3
"""Generates the 1024x1024 iOS app icon (opaque RGB PNG) with no dependencies.

Usage: python tools/make-icon.py [output.png]
"""
import os
import struct
import sys
import zlib

SIZE = 1024


def chunk(tag, data):
    body = tag + data
    return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body) & 0xFFFFFFFF)


def mix(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def edge(ax, ay, bx, by, px, py):
    return (bx - ax) * (py - ay) - (by - ay) * (px - ax)


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    default = os.path.join(here, "..", "TVStreamOne", "Assets.xcassets",
                           "AppIconPhone.appiconset", "icon-1024.png")
    out = sys.argv[1] if len(sys.argv) > 1 else default

    top, bottom = (16, 22, 48), (6, 8, 18)
    glow = (74, 133, 255)
    white = (255, 255, 255)
    cx = cy = SIZE / 2.0
    ring_outer, ring_inner = 330.0, 300.0
    # Play triangle, nudged right so it looks centred.
    ax, ay = 430.0, 352.0
    bx, by = 430.0, 672.0
    tx, ty = 700.0, 512.0

    rows = bytearray()
    for y in range(SIZE):
        base = mix(top, bottom, y / (SIZE - 1.0))
        rows.append(0)
        for x in range(SIZE):
            dx, dy = x - cx, y - cy
            d = (dx * dx + dy * dy) ** 0.5
            # Soft blue glow behind the ring.
            g = max(0.0, 1.0 - d / 620.0)
            color = mix(base, glow, 0.35 * g * g)
            # Ring with a one-pixel soft edge.
            if ring_inner - 1 <= d <= ring_outer + 1:
                a = min(1.0, d - (ring_inner - 1), (ring_outer + 1) - d)
                color = mix(color, glow, max(0.0, a))
            # Triangle.
            px, py = x + 0.5, y + 0.5
            e1 = edge(ax, ay, bx, by, px, py)
            e2 = edge(bx, by, tx, ty, px, py)
            e3 = edge(tx, ty, ax, ay, px, py)
            if (e1 <= 0 and e2 <= 0 and e3 <= 0) or (e1 >= 0 and e2 >= 0 and e3 >= 0):
                color = white
            rows += bytes(color)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(rows), 9))
    png += chunk(b"IEND", b"")
    with open(out, "wb") as handle:
        handle.write(png)
    print("wrote %s (%d bytes)" % (os.path.normpath(out), len(png)))


if __name__ == "__main__":
    main()
