#!/usr/bin/env python3
"""Generate dusk HDRI, sky sprites, LED wall art and club marble maps."""
from __future__ import annotations

import math
import os
import random

from PIL import Image, ImageDraw, ImageFilter, ImageEnhance

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SKY_DIR = os.path.join(ROOT, "Velvet Club", "AssetsSky")
LOOK_DIR = os.path.join(ROOT, "Velvet Club", "AssetsLook")
SKYBOX_DIR = os.path.join(ROOT, "Velvet Club", "VelvetDusk.skybox")
os.makedirs(SKY_DIR, exist_ok=True)
os.makedirs(LOOK_DIR, exist_ok=True)
os.makedirs(SKYBOX_DIR, exist_ok=True)


def lerp(a, b, t):
    return a + (b - a) * t


def mix(c0, c1, t):
    return tuple(int(lerp(c0[i], c1[i], t)) for i in range(3))


def dusk_equirect(width=2048, height=1024) -> Image.Image:
    img = Image.new("RGB", (width, height))
    px = img.load()
    zenith = (42, 28, 92)
    mid = (168, 62, 128)
    horizon = (255, 148, 72)
    below = (28, 18, 36)
    for y in range(height):
        v = y / (height - 1)
        if v < 0.42:
            colour = mix(zenith, mid, v / 0.42)
        elif v < 0.52:
            colour = mix(mid, horizon, (v - 0.42) / 0.10)
        elif v < 0.58:
            colour = mix(horizon, (255, 186, 110), (v - 0.52) / 0.06)
        else:
            colour = mix((90, 48, 62), below, min(1.0, (v - 0.58) / 0.42))
        for x in range(width):
            # Warm sun glow on the western horizon.
            u = x / width
            glow = math.exp(-((u - 0.72) ** 2) / 0.012) * math.exp(
                -((v - 0.54) ** 2) / 0.004
            )
            r = min(255, int(colour[0] + glow * 90))
            g = min(255, int(colour[1] + glow * 40))
            b = min(255, int(colour[2] + glow * 10))
            # Magenta city bounce opposite the sun.
            bounce = math.exp(-((u - 0.22) ** 2) / 0.03) * math.exp(
                -((v - 0.56) ** 2) / 0.006
            )
            r = min(255, int(r + bounce * 50))
            b = min(255, int(b + bounce * 40))
            px[x, y] = (r, g, b)
    return img.filter(ImageFilter.GaussianBlur(radius=1.2))


def save_png(img: Image.Image, path: str):
    img.save(path, "PNG", optimize=True)
    print("wrote", path, img.size)


def cloud_sprite(path_colour: str, path_opacity: str, kind: str, seed: int):
    rng = random.Random(seed)
    w, h = (512, 256) if kind != "cirrus" else (640, 160)
    colour = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    opacity = Image.new("L", (w, h), 0)
    draw_c = ImageDraw.Draw(colour)
    draw_o = ImageDraw.Draw(opacity)
    puffs = 7 if kind == "cumulus" else 5
    for _ in range(puffs):
        cx = rng.randint(int(w * 0.18), int(w * 0.82))
        cy = rng.randint(int(h * 0.28), int(h * 0.72))
        rx = rng.randint(int(w * 0.12), int(w * 0.28))
        ry = rng.randint(int(h * 0.16), int(h * 0.34))
        shade = rng.randint(210, 255)
        draw_c.ellipse((cx - rx, cy - ry, cx + rx, cy + ry), fill=(shade, shade, 255, 255))
        draw_o.ellipse((cx - rx, cy - ry, cx + rx, cy + ry), fill=rng.randint(140, 230))
    colour = colour.filter(ImageFilter.GaussianBlur(radius=10 if kind != "cirrus" else 6))
    opacity = opacity.filter(ImageFilter.GaussianBlur(radius=12 if kind != "cirrus" else 7))
    colour.putalpha(opacity)
    colour.save(path_colour, "PNG")
    Image.merge("RGB", (opacity, opacity, opacity)).save(path_opacity, "PNG")
    print("wrote", path_colour)


def radial_sprite(path_colour: str, path_opacity: str, rgb, radius=0.42):
    size = 256
    colour = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    opacity = Image.new("L", (size, size), 0)
    pc = colour.load()
    po = opacity.load()
    cx = cy = size / 2
    for y in range(size):
        for x in range(size):
            d = math.hypot(x - cx, y - cy) / (size * radius)
            a = max(0.0, 1.0 - d)
            a = a * a
            pc[x, y] = (rgb[0], rgb[1], rgb[2], int(a * 255))
            po[x, y] = int(a * 255)
    colour.save(path_colour, "PNG")
    Image.merge("RGB", (opacity, opacity, opacity)).save(path_opacity, "PNG")
    print("wrote", path_colour)


def led_wall(path: str):
    w, h = 2048, 1024
    img = Image.new("RGB", (w, h), (8, 4, 18))
    px = img.load()
    rng = random.Random(42)
    for y in range(h):
        for x in range(w):
            nx = x / w
            ny = y / h
            v = 0.5 + 0.5 * math.sin(nx * 18 + math.sin(ny * 9) * 2.2)
            mag = int(40 + 180 * v)
            cyan = int(30 + 160 * (1 - v) * (0.4 + 0.6 * ny))
            px[x, y] = (mag, int(20 + 40 * ny), min(255, cyan + mag // 3))
    draw = ImageDraw.Draw(img, "RGBA")
    for i in range(18):
        x0 = rng.randint(0, w)
        y0 = rng.randint(0, h)
        points = [(x0, y0)]
        for _ in range(12):
            x0 += rng.randint(-80, 80)
            y0 += rng.randint(-40, 40)
            points.append((x0, y0))
        colour = (255, 40, 180, 180) if i % 2 == 0 else (40, 220, 255, 180)
        draw.line(points, fill=colour, width=rng.randint(3, 8))
    img = img.filter(ImageFilter.GaussianBlur(radius=0.6))
    img = ImageEnhance.Contrast(img).enhance(1.25)
    img.save(path, "PNG")
    print("wrote", path)


def marble(path: str, dark=True):
    w = h = 1024
    img = Image.new("RGB", (w, h))
    px = img.load()
    rng = random.Random(7)
    for y in range(h):
        for x in range(w):
            n = (
                math.sin(x * 0.013 + y * 0.007)
                + math.sin(x * 0.031 - y * 0.017)
                + math.sin((x + y) * 0.009)
            )
            vein = abs(math.sin(x * 0.02 + n * 1.7))
            if dark:
                base = 18 + int(10 * n)
                r = base + int(vein * 28)
                g = base + int(vein * 18)
                b = base + 8 + int(vein * 36)
            else:
                base = 170 + int(20 * n)
                r = min(255, base + int(vein * 40))
                g = min(255, base + int(vein * 30))
                b = min(255, base + 10)
            px[x, y] = (max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    img = img.filter(ImageFilter.SMOOTH)
    img.save(path, "JPEG", quality=88)
    print("wrote", path)


def ribbed_wall(path: str):
    w, h = 1024, 1024
    img = Image.new("RGB", (w, h))
    px = img.load()
    for y in range(h):
        for x in range(w):
            rib = 0.5 + 0.5 * math.sin(x * math.pi / 18)
            gold = 0.15 + 0.1 * math.sin(y * 0.04)
            r = int(28 + rib * 38 + gold * 40)
            g = int(18 + rib * 22 + gold * 24)
            b = int(32 + rib * 28)
            px[x, y] = (r, g, b)
    img.save(path, "JPEG", quality=88)
    print("wrote", path)


def main():
    dusk = dusk_equirect()
    save_png(dusk, os.path.join(SKYBOX_DIR, "dusk.png"))
    dusk.save(os.path.join(LOOK_DIR, "dusk-hdri.jpg"), "JPEG", quality=90)

    variants = [
        ("cloud-cumulus-a", "cumulus", 11),
        ("cloud-cumulus-b", "cumulus", 22),
        ("cloud-cumulus-c", "cumulus", 33),
        ("cloud-cirrus-a", "cirrus", 44),
        ("cloud-cirrus-b", "cirrus", 55),
        ("cloud-stratus-a", "stratus", 66),
    ]
    for name, kind, seed in variants:
        cloud_sprite(
            os.path.join(SKY_DIR, f"{name}.png"),
            os.path.join(SKY_DIR, f"{name}-opacity.png"),
            kind,
            seed,
        )
    radial_sprite(
        os.path.join(SKY_DIR, "sun-glow.png"),
        os.path.join(SKY_DIR, "sun-glow-opacity.png"),
        (255, 186, 92),
        0.48,
    )
    radial_sprite(
        os.path.join(SKY_DIR, "moon-disc.png"),
        os.path.join(SKY_DIR, "moon-disc-opacity.png"),
        (230, 236, 255),
        0.28,
    )
    radial_sprite(
        os.path.join(SKY_DIR, "star-sprite.png"),
        os.path.join(SKY_DIR, "star-sprite-opacity.png"),
        (255, 255, 255),
        0.18,
    )
    led_wall(os.path.join(LOOK_DIR, "led-wall.png"))
    marble(os.path.join(LOOK_DIR, "club-marble.jpg"), dark=True)
    ribbed_wall(os.path.join(LOOK_DIR, "club-ribbed.jpg"))


if __name__ == "__main__":
    main()
