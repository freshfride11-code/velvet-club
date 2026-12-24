#!/usr/bin/env python3
"""Generate a clean twilight equirectangular sky with no real-world buildings."""
from __future__ import annotations

import math
import os
import random

from PIL import Image, ImageDraw, ImageFilter, ImageEnhance

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SKYBOX = os.path.join(ROOT, "Velvet Club", "VelvetDusk.skybox", "dusk.png")
HDRI = os.path.join(ROOT, "Velvet Club", "AssetsLook", "dusk-hdri.jpg")


def mix(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def main():
    w, h = 2048, 1024
    img = Image.new("RGB", (w, h))
    px = img.load()
    zenith = (28, 18, 72)
    high = (78, 36, 118)
    mid = (168, 62, 128)
    horizon = (255, 142, 68)
    below = (18, 12, 28)
    rng = random.Random(21)
    for y in range(h):
        v = y / (h - 1)
        if v < 0.38:
            colour = mix(zenith, high, v / 0.38)
        elif v < 0.50:
            colour = mix(high, mid, (v - 0.38) / 0.12)
        elif v < 0.56:
            colour = mix(mid, horizon, (v - 0.50) / 0.06)
        elif v < 0.62:
            colour = mix(horizon, (120, 58, 72), (v - 0.56) / 0.06)
        else:
            colour = mix((48, 24, 42), below, min(1.0, (v - 0.62) / 0.38))
        for x in range(w):
            u = x / w
            sun = math.exp(-((u - 0.70) ** 2) / 0.010) * math.exp(-((v - 0.545) ** 2) / 0.0035)
            mag = math.exp(-((u - 0.18) ** 2) / 0.028) * math.exp(-((v - 0.55) ** 2) / 0.005)
            r = min(255, int(colour[0] + sun * 95 + mag * 40))
            g = min(255, int(colour[1] + sun * 38 + mag * 8))
            b = min(255, int(colour[2] + sun * 8 + mag * 36))
            px[x, y] = (r, g, b)

    draw = ImageDraw.Draw(img, "RGBA")
    # Soft dusk cloud bands, no architecture.
    for i in range(18):
        cx = rng.randint(0, w)
        cy = rng.randint(int(h * 0.28), int(h * 0.52))
        rw = rng.randint(120, 280)
        rh = rng.randint(18, 42)
        shade = rng.randint(90, 160)
        draw.ellipse((cx - rw, cy - rh, cx + rw, cy + rh),
                     fill=(shade + 40, shade, shade + 50, 70))
    # Distant city glitter on the horizon only, abstract points.
    for i in range(220):
        x = rng.randint(0, w - 1)
        y = rng.randint(int(h * 0.545), int(h * 0.575))
        warm = rng.random() > 0.35
        col = (255, 196, 110, 180) if warm else (180, 210, 255, 150)
        draw.point((x, y), fill=col)
        if rng.random() > 0.7:
            draw.point((x, y - 1), fill=col)

    img = img.filter(ImageFilter.GaussianBlur(radius=1.1))
    img = ImageEnhance.Color(img).enhance(1.12)
    os.makedirs(os.path.dirname(SKYBOX), exist_ok=True)
    os.makedirs(os.path.dirname(HDRI), exist_ok=True)
    img.save(SKYBOX, "PNG")
    img.save(HDRI, "JPEG", quality=92)
    print("wrote", SKYBOX, os.path.getsize(SKYBOX))
    print("wrote", HDRI, os.path.getsize(HDRI))


if __name__ == "__main__":
    main()
