#!/usr/bin/env python3
"""Generate crisp, game-ready Miami highway gantry signs, South Beach Art Deco
hotel blades, Bayfront amphitheater LED marquee, and Wynwood street-art murals.

Outputs PNG textures into Velvet Club/MiamiSigns/ (auto-bundled by Xcode's
file-system-synchronized Velvet Club folder).
"""
from __future__ import annotations

import math
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
OUT_DIR = ROOT / "Velvet Club" / "MiamiSigns"

FONT_BOLD = "/usr/share/fonts/truetype/freefont/FreeSansBold.ttf"
FONT_REG = "/usr/share/fonts/truetype/freefont/FreeSans.ttf"
if not Path(FONT_BOLD).exists():
    FONT_BOLD = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
    FONT_REG = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"


def font(size: int, bold: bool = True) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(FONT_BOLD if bold else FONT_REG, size)


def draw_interstate_shield(draw: ImageDraw.ImageDraw, cx: int, cy: int,
                           size: int, route: str = "395") -> None:
    """Draw an authentic US Interstate shield (red top bar, blue body, white border)."""
    w, h = size, int(size * 1.05)
    x0, y0 = cx - w // 2, cy - h // 2
    x1, y1 = cx + w // 2, cy + h // 2
    # Outer white border
    draw.rounded_rectangle([x0 - 5, y0 - 5, x1 + 5, y1 + 5], radius=22, fill=(255, 255, 255))
    # Blue body
    draw.rounded_rectangle([x0, y0, x1, y1], radius=18, fill=(10, 62, 148))
    # Red top crown
    crown_h = int(h * 0.28)
    draw.rounded_rectangle([x0, y0, x1, y0 + crown_h], radius=14, fill=(196, 26, 36))
    draw.rectangle([x0, y0 + crown_h - 10, x1, y0 + crown_h + 2], fill=(196, 26, 36))
    # White divider line
    draw.rectangle([x0, y0 + crown_h, x1, y0 + crown_h + 4], fill=(255, 255, 255))
    # INTERSTATE header
    f_hdr = font(max(14, int(size * 0.14)), bold=True)
    bbox = draw.textbbox((0, 0), "INTERSTATE", font=f_hdr)
    tw = bbox[2] - bbox[0]
    draw.text((cx - tw // 2, y0 + int(crown_h * 0.20)), "INTERSTATE", fill=(255, 255, 255), font=f_hdr)
    # Route number
    f_num = font(max(24, int(size * 0.42)), bold=True)
    bbox2 = draw.textbbox((0, 0), route, font=f_num)
    tw2, th2 = bbox2[2] - bbox2[0], bbox2[3] - bbox2[1]
    draw.text((cx - tw2 // 2, y0 + crown_h + (h - crown_h - th2) // 2 - 4),
              route, fill=(255, 255, 255), font=f_num)


def draw_down_arrow(draw: ImageDraw.ImageDraw, cx: int, cy: int, scale: int = 1) -> None:
    s = scale
    pts = [
        (cx - 10 * s, cy - 22 * s),
        (cx + 10 * s, cy - 22 * s),
        (cx + 10 * s, cy + 2 * s),
        (cx + 24 * s, cy + 2 * s),
        (cx, cy + 26 * s),
        (cx - 24 * s, cy + 2 * s),
        (cx - 10 * s, cy + 2 * s),
    ]
    draw.polygon(pts, fill=(255, 255, 255))


def make_highway_sign(filename: str, badge: str | None, direction: str,
                      line1: str, line2: str, arrows: int = 2,
                      bg: tuple[int, int, int] = (0, 107, 66)) -> None:
    w, h = 1024, 384
    img = Image.new("RGB", (w, h), bg)
    draw = ImageDraw.Draw(img)
    # Subtle reflective vertical gradient
    for y in range(h):
        shade = 1.0 + 0.08 * math.cos(y / h * math.pi)
        col = tuple(min(255, int(c * shade)) for c in bg)
        draw.line([(0, y), (w, y)], fill=col)

    # Reflective white highway border
    draw.rounded_rectangle([14, 14, w - 14, h - 14], radius=24, outline=(248, 250, 248), width=8)

    text_left = 72
    if badge:
        draw_interstate_shield(draw, 136, 132, 132, badge)
        f_dir = font(34, bold=True)
        bbox = draw.textbbox((0, 0), direction, font=f_dir)
        draw.text((136 - (bbox[2] - bbox[0]) // 2, 212), direction, fill=(255, 255, 255), font=f_dir)
        text_left = 248
    elif direction:
        f_dir = font(36, bold=True)
        draw.rounded_rectangle([54, 42, 340, 104], radius=12, fill=(246, 204, 36))
        bbox = draw.textbbox((0, 0), direction, font=f_dir)
        draw.text((197 - (bbox[2] - bbox[0]) // 2, 54), direction, fill=(18, 22, 20), font=f_dir)

    f1 = font(74, bold=True)
    f2 = font(50, bold=True)
    y1 = 68 if badge else 118
    y2 = 166 if badge else 206
    draw.text((text_left, y1), line1, fill=(255, 255, 255), font=f1)
    draw.text((text_left, y2), line2, fill=(234, 246, 238), font=f2)

    if arrows == 2:
        draw_down_arrow(draw, 440, 316, scale=1)
        draw_down_arrow(draw, 760, 316, scale=1)
    elif arrows == 1:
        draw_down_arrow(draw, 620, 316, scale=1)

    img.save(OUT_DIR / filename, "PNG", optimize=True)


def make_sobe_arch() -> None:
    w, h = 1024, 256
    img = Image.new("RGB", (w, h), (30, 18, 48))
    draw = ImageDraw.Draw(img)
    # Tropical sunset gradient
    for y in range(h):
        t = y / (h - 1)
        r = int(252 * (1 - t) + 64 * t)
        g = int(112 * (1 - t) + 210 * t)
        b = int(146 * (1 - t) + 214 * t)
        draw.line([(0, y), (w, y)], fill=(r, g, b))
    # Art Deco stepped frame
    draw.rectangle([16, 16, w - 16, h - 16], outline=(255, 255, 255), width=6)
    draw.rectangle([30, 30, w - 30, h - 30], outline=(102, 252, 241), width=4)
    # Dark translucent center band for crisp neon legibility
    draw.rounded_rectangle([54, 48, w - 54, h - 48], radius=16, fill=(22, 14, 42))
    draw.rounded_rectangle([54, 48, w - 54, h - 48], radius=16, outline=(255, 118, 184), width=5)

    f_top = font(32, bold=True)
    f_main = font(74, bold=True)
    t1 = "WELCOME TO"
    t2 = "SOUTH BEACH · MIAMI"
    b1 = draw.textbbox((0, 0), t1, font=f_top)
    b2 = draw.textbbox((0, 0), t2, font=f_main)
    draw.text(((w - (b1[2] - b1[0])) // 2, 62), t1, fill=(108, 248, 240), font=f_top)
    draw.text(((w - (b2[2] - b2[0])) // 2, 106), t2, fill=(255, 255, 255), font=f_main)
    img.save(OUT_DIR / "miami-sign-sobe-arch.png", "PNG", optimize=True)


def make_bayfront_stage() -> None:
    w, h = 1024, 384
    img = Image.new("RGB", (w, h), (16, 10, 36))
    draw = ImageDraw.Draw(img)
    for y in range(h):
        t = y / (h - 1)
        r = int(28 + 130 * (t ** 1.4))
        g = int(14 + 30 * (1 - t))
        b = int(68 + 90 * (1 - t))
        draw.line([(0, y), (w, y)], fill=(r, g, b))
    # Concert equalizer glow bars
    bar_colors = [(0, 240, 255), (255, 64, 178), (255, 200, 64), (160, 96, 255)]
    for i in range(32):
        bx = 32 + i * 30
        bh = int(40 + 110 * abs(math.sin(i * 0.55 + 0.8)))
        draw.rectangle([bx, h - 24 - bh, bx + 18, h - 24], fill=bar_colors[i % len(bar_colors)])
    draw.rounded_rectangle([24, 24, w - 24, h - 24], radius=18, outline=(0, 240, 255), width=6)

    f1 = font(70, bold=True)
    f2 = font(42, bold=True)
    t1 = "BAYFRONT PARK"
    t2 = "AMPHITHEATER · MIAMI LIVE"
    b1 = draw.textbbox((0, 0), t1, font=f1)
    b2 = draw.textbbox((0, 0), t2, font=f2)
    draw.text(((w - (b1[2] - b1[0])) // 2, 74), t1, fill=(255, 255, 255), font=f1)
    draw.text(((w - (b2[2] - b2[0])) // 2, 170), t2, fill=(0, 246, 255), font=f2)
    img.save(OUT_DIR / "miami-sign-bayfront-stage.png", "PNG", optimize=True)


def make_deco_blade(filename: str, letters: str, bg: tuple[int, int, int],
                    neon: tuple[int, int, int], accent: tuple[int, int, int]) -> None:
    w, h = 256, 768
    img = Image.new("RGB", (w, h), bg)
    draw = ImageDraw.Draw(img)
    # Art Deco vertical neon frame
    draw.rounded_rectangle([14, 14, w - 14, h - 14], radius=24, outline=neon, width=10)
    draw.rounded_rectangle([32, 32, w - 32, h - 32], radius=16, outline=accent, width=4)
    # Top Art Deco sunburst stripes
    for dy in range(4):
        draw.line([(50 + dy * 10, 56 + dy * 12), (w - 50 - dy * 10, 56 + dy * 12)], fill=accent, width=4)
    chars = list(letters.replace(" ", ""))
    avail_h = h - 176
    step = min(84, avail_h // max(1, len(chars)))
    f_ch = font(max(44, int(step * 0.78)), bold=True)
    total_h = step * len(chars)
    y = 112 + max(0, (avail_h - total_h) // 2)
    for ch in chars:
        bb = draw.textbbox((0, 0), ch, font=f_ch)
        tw = bb[2] - bb[0]
        draw.text(((w - tw) // 2 + 2, y + 2), ch, fill=neon, font=f_ch)
        draw.text(((w - tw) // 2, y), ch, fill=(255, 255, 255), font=f_ch)
        y += step
    img.save(OUT_DIR / filename, "PNG", optimize=True)


def make_wynwood_murals() -> None:
    w, h = 1024, 512

    # Mural 1: Tropical Pop-Art WYNWOOD
    img = Image.new("RGB", (w, h), (18, 20, 44))
    d = ImageDraw.Draw(img)
    d.polygon([(0, 0), (580, 0), (340, h), (0, h)], fill=(244, 46, 134))
    d.polygon([(580, 0), (w, 0), (w, h), (340, h)], fill=(20, 198, 214))
    d.ellipse([340, 60, 684, 404], fill=(255, 206, 48))
    for i in range(6):
        y = 210 + i * 28
        d.rectangle([340, y, 684, y + 10], fill=(244, 46, 134))
    for x in range(40, w, 90):
        d.polygon([(x, h), (x + 45, 360), (x + 90, h)], fill=(26, 22, 58))
    f_big = font(124, bold=True)
    bb = d.textbbox((0, 0), "WYNWOOD", font=f_big)
    tx = (w - (bb[2] - bb[0])) // 2
    d.text((tx + 6, 178), "WYNWOOD", fill=(18, 20, 44), font=f_big)
    d.text((tx, 172), "WYNWOOD", fill=(255, 255, 255), font=f_big)
    d.rectangle([16, 16, w - 16, h - 16], outline=(255, 255, 255), width=8)
    img.save(OUT_DIR / "miami-mural-wynwood-1.png", "PNG", optimize=True)

    # Mural 2: Miami Retrowave 305
    img = Image.new("RGB", (w, h), (28, 12, 62))
    d = ImageDraw.Draw(img)
    for y in range(h):
        t = y / (h - 1)
        d.line([(0, y), (w, y)], fill=(int(48 + 180 * t), int(14 + 48 * (1 - t)), int(96 + 120 * (1 - t))))
    for i in range(0, w + 1, 64):
        d.line([(w // 2, 260), (i, h)], fill=(0, 245, 255), width=3)
    for y in range(280, h, 28):
        d.line([(0, y), (w, y)], fill=(0, 245, 255), width=3)
    d.ellipse([372, 42, 652, 322], fill=(255, 168, 42))
    f_305 = font(140, bold=True)
    bb = d.textbbox((0, 0), "MIAMI 305", font=f_305)
    tx = (w - (bb[2] - bb[0])) // 2
    d.text((tx + 6, 134), "MIAMI 305", fill=(28, 12, 62), font=f_305)
    d.text((tx, 128), "MIAMI 305", fill=(255, 255, 255), font=f_305)
    img.save(OUT_DIR / "miami-mural-wynwood-2.png", "PNG", optimize=True)

    # Mural 3: Cubist Tropical Facets
    img = Image.new("RGB", (w, h), (15, 24, 38))
    d = ImageDraw.Draw(img)
    palette = [
        (252, 74, 126), (34, 212, 198), (255, 198, 44),
        (114, 62, 248), (64, 224, 128), (255, 118, 62),
    ]
    idx = 0
    for gx in range(0, w, 128):
        for gy in range(0, h, 128):
            c1 = palette[idx % len(palette)]
            c2 = palette[(idx + 2) % len(palette)]
            d.polygon([(gx, gy), (gx + 128, gy), (gx, gy + 128)], fill=c1)
            d.polygon([(gx + 128, gy), (gx + 128, gy + 128), (gx, gy + 128)], fill=c2)
            idx += 1
    d.rounded_rectangle([140, 150, w - 140, h - 150], radius=24, fill=(16, 18, 34))
    d.rounded_rectangle([140, 150, w - 140, h - 150], radius=24, outline=(255, 255, 255), width=8)
    f_art = font(96, bold=True)
    bb = d.textbbox((0, 0), "ARTS DISTRICT", font=f_art)
    d.text(((w - (bb[2] - bb[0])) // 2, 206), "ARTS DISTRICT", fill=(255, 255, 255), font=f_art)
    img.save(OUT_DIR / "miami-mural-wynwood-3.png", "PNG", optimize=True)


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    make_highway_sign("miami-sign-i395-east.png", "395", "EAST", "MIAMI BEACH", "OCEAN DRIVE · SOUTH BEACH", arrows=2)
    make_highway_sign("miami-sign-i395-west.png", "395", "WEST", "DOWNTOWN MIAMI", "BRICKELL · BISCAYNE BLVD", arrows=2)
    make_highway_sign("miami-sign-i395-islands.png", "395", "EXIT", "STAR & WATSON IS.", "MARINA · BISCAYNE BAY", arrows=1)
    make_highway_sign("miami-sign-i395-sobe.png", None, "5TH ST", "SOUTH BEACH", "COLLINS AVE · OCEAN DR", arrows=2)
    make_highway_sign("miami-sign-venetian.png", None, "SCENIC", "VENETIAN CSWY", "LINCOLN RD · MIAMI BEACH", arrows=2, bg=(0, 96, 122))
    make_highway_sign("miami-sign-brickell.png", None, "BRICKELL", "BRICKELL AVE", "FINANCIAL DISTRICT · MIAMI", arrows=1, bg=(18, 42, 78))

    make_sobe_arch()
    make_bayfront_stage()

    make_deco_blade("miami-deco-velvet-palms.png", "VELVET", (28, 16, 46), (255, 72, 164), (102, 252, 241))
    make_deco_blade("miami-deco-solana.png", "SOLANA", (14, 38, 52), (56, 242, 214), (255, 214, 88))
    make_deco_blade("miami-deco-flamingo.png", "FLAMINGO", (46, 14, 42), (255, 92, 148), (255, 224, 96))
    make_deco_blade("miami-deco-ocean.png", "OCEAN", (12, 34, 62), (72, 220, 255), (255, 134, 178))

    make_wynwood_murals()

    files = sorted(OUT_DIR.glob("*.png"))
    total_kb = sum(f.stat().st_size for f in files) / 1024.0
    print(f"Generated {len(files)} Miami sign/mural PNGs in {OUT_DIR} ({total_kb:.1f} KB total)")


if __name__ == "__main__":
    main()
