#!/usr/bin/env python3
"""Generate the MyNote app icon set (no external dependencies).

Renders a rounded gradient square with a white note card and accent lines,
supersampled for anti-aliasing, and writes every size Xcode expects.
"""
import math
import os
import struct
import zlib

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ICONSET = os.path.join(ROOT, "macOS", "Resources", "Assets.xcassets", "AppIcon.appiconset")

SIZES = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]

TOP = (0x5B, 0x8C, 0xFF)
BOTTOM = (0x6D, 0x5D, 0xFC)


def rounded_rect_distance(x, y, x0, y0, x1, y1, r):
    """Signed distance from point to rounded rect (negative inside)."""
    cx = min(max(x, x0 + r), x1 - r)
    cy = min(max(y, y0 + r), y1 - r)
    return math.hypot(x - cx, y - cy) - r


def coverage(dist, samples=4):
    """Approximate anti-aliased coverage from a distance in pixels."""
    # supersampling inside the caller instead; here dist is already averaged
    if dist <= -1:
        return 1.0
    if dist >= 1:
        return 0.0
    return max(0.0, min(1.0, 0.5 - dist))


def render(size):
    ss = 4 if size <= 128 else 2  # supersampling factor
    w = size * ss
    # geometry in supersampled pixels
    pad = w * 0.08
    radius = w * 0.22
    outer = (pad, pad, w - pad, w - pad, radius)

    note_w = w * 0.44
    note_h = w * 0.52
    nx0 = (w - note_w) / 2
    ny0 = (w - note_h) / 2
    note = (nx0, ny0, nx0 + note_w, ny0 + note_h, w * 0.045)

    line_h = max(1.5 * ss, w * 0.018)
    lines = []
    for i in range(3):
        ly = ny0 + note_h * (0.30 + i * 0.20)
        lines.append((nx0 + note_w * 0.18, ly, nx0 + note_w * (0.82 if i < 2 else 0.62), ly + line_h))

    # accumulate supersampled RGBA
    acc = [[[0.0, 0.0, 0.0, 0.0] for _ in range(size)] for _ in range(size)]
    for sy in range(w):
        for sx in range(w):
            x, y = sx + 0.5, sy + 0.5
            d = rounded_rect_distance(x, y, *outer)
            if d >= 0:
                continue
            t = (y - pad) / max(1.0, (w - 2 * pad))
            t = min(1.0, max(0.0, t))
            r = int(TOP[0] + (BOTTOM[0] - TOP[0]) * t)
            g = int(TOP[1] + (BOTTOM[1] - TOP[1]) * t)
            b = int(TOP[2] + (BOTTOM[2] - TOP[2]) * t)

            dn = rounded_rect_distance(x, y, *note)
            if dn < 0:
                r, g, b = 255, 255, 255
                for (lx0, ly0, lx1, ly1) in lines:
                    if lx0 <= x <= lx1 and ly0 <= y <= ly1:
                        r, g, b = 0x5B, 0x7C, 0xFA
                        break
            px = acc[sy // ss][sx // ss]
            px[0] += r
            px[1] += g
            px[2] += b
            px[3] += 255

    count = ss * ss
    raw = bytearray()
    for y in range(size):
        raw.append(0)
        for x in range(size):
            r, g, b, a = acc[y][x]
            if a == 0:
                raw.extend((0, 0, 0, 0))
            else:
                # premultiplied average over the supersample block
                n = max(1, a / 255.0)
                raw.extend((int(r / n), int(g / n), int(b / n), int(a / count)))
    return bytes(raw)


def write_png(path, size, raw):
    def chunk(tag, data):
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    header = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


def main():
    os.makedirs(ICONSET, exist_ok=True)
    cache = {}
    for name, size in SIZES:
        if size not in cache:
            cache[size] = render(size)
        write_png(os.path.join(ICONSET, name), size, cache[size])
        print("wrote", name)


if __name__ == "__main__":
    main()
