#!/usr/bin/env python3
"""Compile 16 realistic, non-cartoon Miami architectural USDZ buildings using:
- Real rectified architectural facade photographs (1024x4096 / 2048x2048)
- Automatically derived PBR roughness & subtle warm dusk window emissive maps
- True 3D architectural geometry: stepped podiums, 3D structural lobby columns,
  recessed glass storefronts, projecting canopies, 3D wraparound Miami balcony
  slabs + tinted glass railings, vertical architectural fins, Art Deco eyebrow
  visors, and rooftop mechanical penthouses / crowns.
- Native Apple RealityKit 64-byte-aligned uncompressed USDZ packaging.

Usage:
    python3 tools/build_real_miami_usdz.py
"""
from __future__ import annotations

import io
import math
import os
import random
import sys
import tempfile
import zipfile
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont
from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade

sys.path.insert(0, str(Path(__file__).resolve().parent))
from glb_to_usdz import write_aligned_usdz

ROOT = Path(__file__).resolve().parents[1]
ASSETS_DIR = ROOT / "Velvet Club" / "Assets3D"
CITY_DEMO_ZIP = Path("/tmp/research_check/city_demo.zip")

MIAMI_ADS = [
    ("VELVET CLUB", "BRICKELL ROOFTOP  |  VIP TABLES NIGHTLY", (24, 14, 38), (225, 48, 138), (255, 212, 130)),
    ("SOLARIS YACHTS", "BISCAYNE BAY PRIVATE CHARTERS  |  MIAMI", (10, 34, 48), (44, 178, 198), (242, 216, 152)),
    ("AURELIA GENEVE", "FINE TIMEPIECES  |  BRICKELL CITY CENTRE", (16, 16, 20), (196, 158, 86), (248, 240, 224)),
    ("THE RESIDENCE", "WATERFRONT SKY PENTHOUSES  |  BRICKELL AVE", (28, 32, 40), (210, 178, 128), (252, 248, 242)),
    ("OCEAN DRIVE GRAND", "SOUTH BEACH LUXURY RESORT & ROOFTOP SPA", (22, 36, 54), (248, 122, 92), (112, 228, 232)),
    ("MAISON RIVIERA", "RESORT COUTURE  |  MIAMI DESIGN DISTRICT", (34, 24, 22), (218, 184, 136), (250, 244, 236)),
    ("APEX MOTORS MIAMI", "EXOTIC RENTALS  |  DELIVERED TO YOUR DOOR", (18, 20, 24), (218, 38, 48), (244, 246, 250)),
    ("CAFE PALOMA", "ESPRESSO  |  BRUNCH  |  BISCAYNE BLVD", (40, 26, 20), (224, 142, 86), (254, 246, 232)),
    ("MIAMI SKYLINE LIVE", "SUMMER CONCERT SERIES  |  BAYFRONT PARK", (16, 28, 56), (62, 164, 252), (255, 196, 88)),
    ("VERDANT WELLNESS", "PRIVATE MEMBERS CLUB & SPA  |  BRICKELL", (16, 36, 32), (186, 162, 102), (242, 246, 240)),
]


def _load_font(size: int, bold: bool = True) -> ImageFont.FreeTypeFont:
    path = (
        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
        if bold
        else "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
    )
    return ImageFont.truetype(path, size)


def make_podium_stone_texture(color: tuple[float, float, float], seed: int) -> Image.Image:
    """Crisp architectural ashlar granite/travertine stone cladding texture with panel joints."""
    w, h = 512, 256
    rng = np.random.default_rng(seed + 700)
    base = np.zeros((h, w, 3), dtype=np.float32)
    base[:, :, 0] = color[0]
    base[:, :, 1] = color[1]
    base[:, :, 2] = color[2]
    # Subtle natural stone grain
    grain = rng.normal(0.0, 0.022, size=(h, w, 1)).astype(np.float32)
    base = np.clip(base + grain, 0.05, 0.98)

    # Architectural stone panel courses (6 rows x 8 cols with staggered joints)
    rows, cols = 6, 8
    rh, cw = h // rows, w // cols
    for r in range(rows):
        y = r * rh
        tone = float(rng.uniform(-0.028, 0.028))
        base[y : y + rh, :, :] = np.clip(base[y : y + rh, :, :] + tone, 0.05, 0.98)
        base[max(0, y) : min(h, y + 2), :, :] *= 0.72
        offset = (cw // 2) if (r % 2 == 1) else 0
        for c in range(cols + 1):
            x = (c * cw + offset) % w
            base[y : min(h, y + rh), max(0, x) : min(w, x + 2), :] *= 0.76
    return Image.fromarray((base * 255).astype(np.uint8), mode="RGB")


def make_lobby_interior_texture(seed: int) -> Image.Image:
    """Warm backlit luxury lobby & boutique window interior depth texture."""
    w, h = 512, 256
    rng = np.random.default_rng(seed + 900)
    y_grad = np.linspace(0.0, 1.0, h, dtype=np.float32)[:, None]
    img = np.zeros((h, w, 3), dtype=np.float32)
    # Warm ceiling downlights fading into rich dark lobby interior floor
    img[:, :, 0] = 0.78 * (1.0 - 0.55 * y_grad) + 0.14
    img[:, :, 1] = 0.60 * (1.0 - 0.60 * y_grad) + 0.10
    img[:, :, 2] = 0.38 * (1.0 - 0.66 * y_grad) + 0.08
    # Add 4 vertical architectural storefront bays with warm pendant spotlights
    for bay in range(4):
        x0 = bay * 128
        cx = x0 + 64
        xs = np.arange(w, dtype=np.float32)[None, :]
        spot = np.exp(-(((xs - cx) / 38.0) ** 2 + ((y_grad - 0.24) / 0.30) ** 2))
        img[:, :, 0] += spot * 0.34
        img[:, :, 1] += spot * 0.24
        img[:, :, 2] += spot * 0.12
        # Dark interior wall divider & display counter silhouette
        img[:, x0 : x0 + 6, :] *= 0.32
        img[int(h * 0.72) :, x0 + 18 : x0 + 110, :] *= 0.52 + 0.08 * float(rng.random())
    return Image.fromarray((np.clip(img, 0.0, 1.0) * 255).astype(np.uint8), mode="RGB")


def make_miami_billboard_texture(seed: int) -> Image.Image:
    """Crisp modern Miami luxury digital LED billboard ad texture."""
    title, subtitle, bg, accent, text_col = MIAMI_ADS[seed % len(MIAMI_ADS)]
    w, h = 512, 256
    arr = np.zeros((h, w, 3), dtype=np.float32)
    xs = np.linspace(0.0, 1.0, w, dtype=np.float32)[None, :]
    ys = np.linspace(0.0, 1.0, h, dtype=np.float32)[:, None]
    for c in range(3):
        c0 = bg[c] / 255.0
        c1 = min(1.0, (bg[c] * 0.65 + accent[c] * 0.42) / 255.0)
        arr[:, :, c] = c0 * (1.0 - 0.65 * xs) + c1 * (0.65 * xs) * (1.0 - 0.25 * ys)
    im = Image.fromarray((np.clip(arr, 0.0, 1.0) * 255).astype(np.uint8), mode="RGB")
    draw = ImageDraw.Draw(im)

    # Modern luxury architectural graphic accents (sleek right-edge diagonal bar + crisp border)
    draw.polygon([(w - 86, 0), (w, 0), (w, h), (w - 42, h)], fill=accent)
    draw.polygon([(w - 100, 0), (w - 90, 0), (w - 46, h), (w - 56, h)], fill=text_col)
    draw.rectangle([10, 10, w - 11, h - 11], outline=accent, width=3)
    draw.rectangle([28, 160, 290, 165], fill=accent)

    f_title = _load_font(29, bold=True)
    f_sub = _load_font(13, bold=False)
    f_tag = _load_font(13, bold=True)
    draw.text((28, 42), "MIAMI  •  FEATURED", fill=accent, font=f_tag)
    draw.text((28, 92), title, fill=text_col, font=f_title)
    draw.text((28, 184), subtitle, fill=text_col, font=f_sub)
    return im


# ---------------------------------------------------------------------------
# Lightweight Mesh Builder (clean outward normals + world-meter UVs)
# ---------------------------------------------------------------------------
class MeshBuilder:
    """Accumulates quad/box geometry grouped by material name."""

    def __init__(self) -> None:
        self.groups: dict[str, dict[str, list]] = {}

    def _grp(self, mat: str) -> dict[str, list]:
        if mat not in self.groups:
            self.groups[mat] = {"pts": [], "nrm": [], "uv": [], "idx": []}
        return self.groups[mat]

    def add_quad(
        self,
        mat: str,
        p0: tuple[float, float, float],
        p1: tuple[float, float, float],
        p2: tuple[float, float, float],
        p3: tuple[float, float, float],
        uv0: tuple[float, float],
        uv1: tuple[float, float],
        uv2: tuple[float, float],
        uv3: tuple[float, float],
    ) -> None:
        g = self._grp(mat)
        v0 = np.array(p0, dtype=np.float64)
        v1 = np.array(p1, dtype=np.float64)
        v2 = np.array(p2, dtype=np.float64)
        n = np.cross(v1 - v0, v2 - v0)
        nl = np.linalg.norm(n)
        if nl < 1e-8:
            return
        n = n / nl
        n_tup = (float(n[0]), float(n[1]), float(n[2]))
        base = len(g["pts"])
        g["pts"].extend([p0, p1, p2, p3])
        g["nrm"].extend([n_tup, n_tup, n_tup, n_tup])
        g["uv"].extend([uv0, uv1, uv2, uv3])
        g["idx"].extend([base, base + 1, base + 2, base, base + 2, base + 3])

    def add_box(
        self,
        mat: str,
        cx: float,
        y0: float,
        cz: float,
        w: float,
        h: float,
        d: float,
        *,
        top_mat: str | None = None,
        uv_tile_x: float = 1.0,
        uv_tile_y: float = 1.0,
        uv_mode: str = "fit",
        skip_bottom: bool = True,
    ) -> None:
        x0, x1 = cx - w * 0.5, cx + w * 0.5
        y1 = y0 + h
        z0, z1 = cz - d * 0.5, cz + d * 0.5

        if uv_mode == "world":
            u_x = w / max(0.5, uv_tile_x)
            u_z = d / max(0.5, uv_tile_x)
            v_h = h / max(0.5, uv_tile_y)
        else:
            u_x = uv_tile_x
            u_z = uv_tile_x * (d / max(0.5, w))
            v_h = uv_tile_y

        # +Z front
        self.add_quad(
            mat,
            (x0, y0, z1),
            (x1, y0, z1),
            (x1, y1, z1),
            (x0, y1, z1),
            (0.0, 0.0),
            (u_x, 0.0),
            (u_x, v_h),
            (0.0, v_h),
        )
        # -Z back
        self.add_quad(
            mat,
            (x1, y0, z0),
            (x0, y0, z0),
            (x0, y1, z0),
            (x1, y1, z0),
            (0.0, 0.0),
            (u_x, 0.0),
            (u_x, v_h),
            (0.0, v_h),
        )
        # +X right
        self.add_quad(
            mat,
            (x1, y0, z1),
            (x1, y0, z0),
            (x1, y1, z0),
            (x1, y1, z1),
            (0.0, 0.0),
            (u_z, 0.0),
            (u_z, v_h),
            (0.0, v_h),
        )
        # -X left
        self.add_quad(
            mat,
            (x0, y0, z0),
            (x0, y0, z1),
            (x0, y1, z1),
            (x0, y1, z0),
            (0.0, 0.0),
            (u_z, 0.0),
            (u_z, v_h),
            (0.0, v_h),
        )
        # +Y top
        tmat = top_mat or mat
        self.add_quad(
            tmat,
            (x0, y1, z1),
            (x1, y1, z1),
            (x1, y1, z0),
            (x0, y1, z0),
            (0.0, 0.0),
            (1.0, 0.0),
            (1.0, 1.0),
            (0.0, 1.0),
        )
        if not skip_bottom:
            self.add_quad(
                tmat,
                (x0, y0, z0),
                (x1, y0, z0),
                (x1, y0, z1),
                (x0, y0, z1),
                (0.0, 0.0),
                (1.0, 0.0),
                (1.0, 1.0),
                (0.0, 1.0),
            )


# ---------------------------------------------------------------------------
# Real Architectural Photograph PBR Map Generator
# ---------------------------------------------------------------------------
def load_real_facade_photo(zf: zipfile.ZipFile, filename: str, target_w: int, target_h: int) -> Image.Image:
    matches = [
        n
        for n in zf.namelist()
        if n.endswith("/" + filename) and "/.thumbs/" not in n
    ]
    if not matches:
        raise FileNotFoundError(f"Texture {filename} not found in {CITY_DEMO_ZIP}")
    im = Image.open(io.BytesIO(zf.read(matches[0]))).convert("RGB")
    # Trim 1.5% border to eliminate any photogrammetry seam lines
    w, h = im.size
    mx = max(2, int(w * 0.015))
    my = max(2, int(h * 0.015))
    im = im.crop((mx, my, w - mx, h - my))
    im = im.resize((target_w, target_h), Image.Resampling.LANCZOS)
    # Subtle contrast & crispness polish without oversaturating
    im = ImageEnhance.Contrast(im).enhance(1.06)
    im = ImageEnhance.Sharpness(im).enhance(1.12)
    return im


def derive_pbr_maps(
    albedo: Image.Image,
    *,
    is_glass_heavy: bool,
    seed: int,
    emissive_strength: float = 0.24,
) -> tuple[Image.Image, Image.Image, Image.Image]:
    """Derive physically grounded roughness, metallic, and subtle warm dusk window emissive maps."""
    arr = np.asarray(albedo, dtype=np.float32) / 255.0
    lum = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    blue_bias = arr[:, :, 2] - 0.5 * (arr[:, :, 0] + arr[:, :, 1])

    # Identify glass panes: darker or cooler-blue pixels compared to stone/concrete mullions
    thresh = np.percentile(lum, 62 if is_glass_heavy else 44)
    glass_mask = ((lum < thresh) | (blue_bias > 0.035)).astype(np.float32)

    # Roughness: glass ~0.09 (reflects Miami sunset HDRI), concrete/stone ~0.78
    rough = np.where(glass_mask > 0.5, 0.09 + 0.08 * lum, 0.72 + 0.14 * lum)
    rough = np.clip(rough, 0.06, 0.92)
    rough_img = Image.fromarray((rough * 255).astype(np.uint8), mode="L").filter(
        ImageFilter.GaussianBlur(radius=0.6)
    )

    # Metallic: glass/anodized mullions get subtle specular metallic boost (0.38), masonry stays ~0.03
    metal = np.where(glass_mask > 0.5, 0.36 if is_glass_heavy else 0.22, 0.03)
    metal_img = Image.fromarray((metal * 255).astype(np.uint8), mode="L")

    # Subtle warm dusk lit office/apartment windows (block-coherent grid modulated by glass_mask)
    rng = np.random.default_rng(seed)
    h, w = lum.shape
    grid_h = max(8, h // 24)
    grid_w = max(6, w // 24)
    lit_cells = (rng.random((grid_h, grid_w)) < 0.26).astype(np.float32)
    lit_intensity = lit_cells * rng.uniform(0.55, 1.0, size=(grid_h, grid_w)).astype(np.float32)
    lit_map = np.asarray(
        Image.fromarray((lit_intensity * 255).astype(np.uint8), mode="L").resize(
            (w, h), Image.Resampling.NEAREST
        ),
        dtype=np.float32,
    ) / 255.0

    # Keep only interior glass pixels lit, never bright concrete/mullions
    pane_lit = glass_mask * lit_map * emissive_strength
    emissive = np.zeros_like(arr)
    emissive[:, :, 0] = pane_lit * 1.00
    emissive[:, :, 1] = pane_lit * 0.78
    emissive[:, :, 2] = pane_lit * 0.48
    emissive_img = Image.fromarray((np.clip(emissive, 0.0, 1.0) * 255).astype(np.uint8), mode="RGB")

    return rough_img, metal_img, emissive_img


# ---------------------------------------------------------------------------
# Architectural Building Archetypes (16 Distinct Real-Life Miami Designs)
# ---------------------------------------------------------------------------
@dataclass
class MiamiBuildingSpec:
    name: str
    category: str  # "skyscraper" or "urban"
    facade_file: str
    roof_file: str
    width: float
    depth: float
    height: float
    podium_h: float
    archetype: str
    trim_color: tuple[float, float, float]
    podium_color: tuple[float, float, float]
    glass_tint: tuple[float, float, float]
    accent_glow: tuple[float, float, float]
    is_glass_heavy: bool
    balcony_step: float = 0.0
    fin_count: int = 0
    seed: int = 1


SPECS: list[MiamiBuildingSpec] = [
    # --- 8 Tall Miami Skyscrapers & Brickell Luxury Condo Towers ---
    MiamiBuildingSpec(
        name="city-miami-real-brickell-condo",
        category="skyscraper",
        facade_file="u_f022_t014_Residential_000.jpg",
        roof_file="flatRoof_10.jpg",
        width=20.0, depth=18.0, height=74.0, podium_h=8.0,
        archetype="balcony_condo",
        trim_color=(0.90, 0.91, 0.92),
        podium_color=(0.82, 0.80, 0.76),
        glass_tint=(0.14, 0.36, 0.44),
        accent_glow=(1.0, 0.86, 0.62),
        is_glass_heavy=True,
        balcony_step=4.2,
        seed=101,
    ),
    MiamiBuildingSpec(
        name="city-miami-real-aqua-glass",
        category="skyscraper",
        facade_file="u_f017_t018_Office_000.jpg",
        roof_file="flatRoof_14.jpg",
        width=20.0, depth=20.0, height=84.0, podium_h=8.5,
        archetype="stepped_glass_tower",
        trim_color=(0.76, 0.82, 0.88),
        podium_color=(0.24, 0.27, 0.31),
        glass_tint=(0.12, 0.32, 0.46),
        accent_glow=(0.55, 0.84, 1.0),
        is_glass_heavy=True,
        fin_count=5,
        seed=102,
    ),
    MiamiBuildingSpec(
        name="city-miami-real-obsidian-tower",
        category="skyscraper",
        facade_file="u_f048_t013_Office_000.jpg",
        roof_file="flatRoof_12.jpg",
        width=21.0, depth=19.0, height=92.0, podium_h=9.0,
        archetype="supertall_setback",
        trim_color=(0.20, 0.23, 0.27),
        podium_color=(0.18, 0.20, 0.23),
        glass_tint=(0.09, 0.16, 0.24),
        accent_glow=(0.72, 0.88, 1.0),
        is_glass_heavy=True,
        fin_count=4,
        seed=103,
    ),
    MiamiBuildingSpec(
        name="city-miami-real-silver-spire",
        category="skyscraper",
        facade_file="u_f030_t010_Office_000.jpg",
        roof_file="flatRoof_15.jpg",
        width=20.0, depth=20.0, height=88.0, podium_h=8.5,
        archetype="crowned_financial",
        trim_color=(0.74, 0.77, 0.81),
        podium_color=(0.30, 0.32, 0.35),
        glass_tint=(0.18, 0.28, 0.38),
        accent_glow=(1.0, 0.90, 0.72),
        is_glass_heavy=True,
        fin_count=4,
        seed=104,
    ),
    MiamiBuildingSpec(
        name="city-miami-real-white-terrace",
        category="skyscraper",
        facade_file="u_f034_t011_Office_000.jpg",
        roof_file="flatRoof_11.jpg",
        width=22.0, depth=18.0, height=68.0, podium_h=7.5,
        archetype="balcony_condo",
        trim_color=(0.93, 0.94, 0.95),
        podium_color=(0.86, 0.85, 0.82),
        glass_tint=(0.16, 0.38, 0.48),
        accent_glow=(1.0, 0.88, 0.68),
        is_glass_heavy=True,
        balcony_step=4.6,
        seed=105,
    ),
    MiamiBuildingSpec(
        name="city-miami-real-bronze-exec",
        category="skyscraper",
        facade_file="u_f024_t015_Office_000.jpg",
        roof_file="flatRoof_16.jpg",
        width=20.0, depth=19.0, height=78.0, podium_h=8.0,
        archetype="stepped_glass_tower",
        trim_color=(0.36, 0.29, 0.23),
        podium_color=(0.76, 0.71, 0.63),
        glass_tint=(0.22, 0.18, 0.14),
        accent_glow=(1.0, 0.78, 0.48),
        is_glass_heavy=True,
        fin_count=4,
        seed=106,
    ),
    MiamiBuildingSpec(
        name="city-miami-real-supertall-glass",
        category="skyscraper",
        facade_file="u_f045_t011_Office_000.jpg",
        roof_file="flatRoof_17.jpg",
        width=21.0, depth=21.0, height=98.0, podium_h=9.0,
        archetype="supertall_setback",
        trim_color=(0.28, 0.34, 0.40),
        podium_color=(0.22, 0.25, 0.29),
        glass_tint=(0.10, 0.20, 0.30),
        accent_glow=(0.64, 0.86, 1.0),
        is_glass_heavy=True,
        fin_count=5,
        seed=107,
    ),
    MiamiBuildingSpec(
        name="city-miami-real-limestone-deco",
        category="skyscraper",
        facade_file="u_f029_t012_Residential_000.jpg",
        roof_file="flatRoof_18.jpg",
        width=20.0, depth=18.0, height=72.0, podium_h=8.0,
        archetype="crowned_financial",
        trim_color=(0.84, 0.80, 0.72),
        podium_color=(0.78, 0.73, 0.65),
        glass_tint=(0.18, 0.24, 0.28),
        accent_glow=(1.0, 0.82, 0.56),
        is_glass_heavy=False,
        fin_count=5,
        seed=108,
    ),
    # --- 8 Realistic Miami Urban Mid-Rises, Art Deco Hotels & Retail Buildings ---
    MiamiBuildingSpec(
        name="city-miami-real-midrise-glass",
        category="urban",
        facade_file="u_f031_t009_Office_000.jpg",
        roof_file="flatRoof_19.jpg",
        width=20.0, depth=17.0, height=34.0, podium_h=6.0,
        archetype="urban_commercial",
        trim_color=(0.40, 0.42, 0.45),
        podium_color=(0.26, 0.28, 0.31),
        glass_tint=(0.16, 0.26, 0.34),
        accent_glow=(1.0, 0.84, 0.60),
        is_glass_heavy=True,
        fin_count=3,
        seed=201,
    ),
    MiamiBuildingSpec(
        name="city-miami-real-midrise-condo",
        category="urban",
        facade_file="u_f021_t009_Residential_000.jpg",
        roof_file="flatRoof_20.jpg",
        width=21.0, depth=17.0, height=38.0, podium_h=6.0,
        archetype="balcony_midrise",
        trim_color=(0.91, 0.91, 0.90),
        podium_color=(0.84, 0.82, 0.78),
        glass_tint=(0.16, 0.34, 0.42),
        accent_glow=(1.0, 0.86, 0.64),
        is_glass_heavy=False,
        balcony_step=3.8,
        seed=202,
    ),
    MiamiBuildingSpec(
        name="city-miami-real-deco-hotel",
        category="urban",
        facade_file="u_f019_t024_Public_000.jpg",
        roof_file="flatRoof_21.jpg",
        width=20.0, depth=16.0, height=24.0, podium_h=5.5,
        archetype="art_deco_hotel",
        trim_color=(0.94, 0.92, 0.88),
        podium_color=(0.88, 0.84, 0.78),
        glass_tint=(0.14, 0.34, 0.40),
        accent_glow=(0.45, 0.92, 0.96),
        is_glass_heavy=False,
        seed=203,
    ),
    MiamiBuildingSpec(
        name="city-miami-real-coral-deco",
        category="urban",
        facade_file="u_f009_t023_Utility_000.jpg",
        roof_file="flatRoof_22.jpg",
        width=20.0, depth=16.0, height=26.0, podium_h=5.5,
        archetype="art_deco_hotel",
        trim_color=(0.90, 0.83, 0.74),
        podium_color=(0.84, 0.76, 0.66),
        glass_tint=(0.18, 0.28, 0.34),
        accent_glow=(1.0, 0.62, 0.56),
        is_glass_heavy=False,
        seed=204,
    ),
    MiamiBuildingSpec(
        name="city-miami-real-plaza-tower",
        category="urban",
        facade_file="u_f034_t012_Office_000.jpg",
        roof_file="flatRoof_23.jpg",
        width=21.0, depth=18.0, height=44.0, podium_h=6.5,
        archetype="urban_commercial",
        trim_color=(0.78, 0.80, 0.82),
        podium_color=(0.34, 0.36, 0.39),
        glass_tint=(0.16, 0.26, 0.34),
        accent_glow=(1.0, 0.88, 0.70),
        is_glass_heavy=True,
        fin_count=4,
        seed=205,
    ),
    MiamiBuildingSpec(
        name="city-miami-real-historic-hotel",
        category="urban",
        facade_file="u_f020_t013_Office_000.jpg",
        roof_file="flatRoof_24.jpg",
        width=20.0, depth=17.0, height=36.0, podium_h=6.0,
        archetype="art_deco_hotel",
        trim_color=(0.85, 0.80, 0.71),
        podium_color=(0.76, 0.70, 0.62),
        glass_tint=(0.18, 0.24, 0.30),
        accent_glow=(1.0, 0.82, 0.54),
        is_glass_heavy=False,
        seed=206,
    ),
    MiamiBuildingSpec(
        name="city-miami-real-silver-midrise",
        category="urban",
        facade_file="u_f047_t010_Office_000.jpg",
        roof_file="flatRoof_25.jpg",
        width=20.0, depth=17.0, height=40.0, podium_h=6.5,
        archetype="urban_commercial",
        trim_color=(0.72, 0.74, 0.76),
        podium_color=(0.28, 0.30, 0.33),
        glass_tint=(0.18, 0.28, 0.36),
        accent_glow=(1.0, 0.86, 0.64),
        is_glass_heavy=True,
        fin_count=3,
        seed=207,
    ),
    MiamiBuildingSpec(
        name="city-miami-real-gallery-loft",
        category="urban",
        facade_file="u_f027_t030_Residential_000.jpg",
        roof_file="flatRoof_26.jpg",
        width=20.0, depth=16.0, height=22.0, podium_h=5.5,
        archetype="balcony_midrise",
        trim_color=(0.74, 0.75, 0.77),
        podium_color=(0.24, 0.25, 0.28),
        glass_tint=(0.14, 0.24, 0.30),
        accent_glow=(1.0, 0.84, 0.58),
        is_glass_heavy=False,
        balcony_step=4.0,
        seed=208,
    ),
]


def add_podium_with_lobby(mb: MeshBuilder, spec: MiamiBuildingSpec) -> None:
    """Real 3D double-height street podium with ashlar stone columns, storefront
    mullions, warm backlit boutique/lobby glass, architectural frieze trim,
    projecting entrance canopy, and flush-mounted Miami digital ad billboards."""
    w, d, ph = spec.width, spec.depth, spec.podium_h

    # Solid recessed core slightly inset so 3D columns & storefront glass have real depth
    mb.add_box("podium_stone", 0, 0.0, 0, w - 0.9, ph, d - 0.9, top_mat="roof", uv_mode="world", uv_tile_x=6.0, uv_tile_y=3.5)

    # Warm backlit luxury lobby & retail display interior behind the storefront glass
    mb.add_box("lobby_glow", 0, 0.45, 0, w - 0.50, ph - 1.25, d - 0.50, top_mat="podium_stone", uv_tile_x=2.0, uv_tile_y=1.0)

    # Outer reflective dark lobby glass panes recessed inside the structural columns
    mb.add_box("glass_rail", 0, 0.42, 0, w - 0.36, ph - 1.05, d - 0.36, top_mat="podium_stone")

    # Crisp 3D ground-floor stone plinth, dark-bronze horizontal storefront transom, & upper cornice
    mb.add_box("podium_stone", 0, 0.0, 0, w + 0.16, 0.48, d + 0.16, top_mat="podium_stone", uv_mode="world", uv_tile_x=6.0, uv_tile_y=3.5)
    mb.add_box("dark_metal", 0, 3.25, 0, w - 0.22, 0.14, d - 0.22, top_mat="dark_metal")
    mb.add_box("dark_metal", 0, ph - 1.05, 0, w + 0.14, 0.24, d + 0.14, top_mat="dark_metal")
    mb.add_box("trim", 0, ph - 0.72, 0, w + 0.52, 0.72, d + 0.52, top_mat="roof")

    # 3D structural perimeter columns around all 4 sides with subtle bronze cap bands
    col_w = 0.76
    nx = max(4, int(round(w / 4.2)))
    nz = max(4, int(round(d / 4.2)))
    for i in range(nx + 1):
        x = -w * 0.5 + (w * i / nx)
        mb.add_box("podium_stone", x, 0.42, d * 0.5 - 0.16, col_w, ph - 1.08, col_w, uv_mode="world", uv_tile_x=4.0, uv_tile_y=3.5)
        mb.add_box("podium_stone", x, 0.42, -d * 0.5 + 0.16, col_w, ph - 1.08, col_w, uv_mode="world", uv_tile_x=4.0, uv_tile_y=3.5)
        mb.add_box("dark_metal", x, ph - 1.25, d * 0.5 - 0.16, col_w + 0.12, 0.16, col_w + 0.12)
        mb.add_box("dark_metal", x, ph - 1.25, -d * 0.5 + 0.16, col_w + 0.12, 0.16, col_w + 0.12)
    for j in range(1, nz):
        z = -d * 0.5 + (d * j / nz)
        mb.add_box("podium_stone", w * 0.5 - 0.16, 0.42, z, col_w, ph - 1.08, col_w, uv_mode="world", uv_tile_x=4.0, uv_tile_y=3.5)
        mb.add_box("podium_stone", -w * 0.5 + 0.16, 0.42, z, col_w, ph - 1.08, col_w, uv_mode="world", uv_tile_x=4.0, uv_tile_y=3.5)

    # Projecting modern entrance canopy on front (+Z) and back (-Z)
    canopy_w = min(w * 0.54, 10.6)
    canopy_y = min(ph - 1.5, 4.15)
    mb.add_box("dark_metal", 0, canopy_y, d * 0.5 + 1.05, canopy_w, 0.30, 2.25, top_mat="dark_metal")
    mb.add_box("dark_metal", 0, canopy_y, -d * 0.5 - 1.05, canopy_w, 0.30, 2.25, top_mat="dark_metal")
    mb.add_box("accent_glow", 0, canopy_y - 0.06, d * 0.5 + 0.95, canopy_w - 0.8, 0.08, 1.45)

    # Flush-mounted Miami digital LED ad billboards in sleek dark-steel bezel frames
    if (spec.seed % 3) != 0:
        ad_w = min(w * 0.44, 8.2)
        ad_h = ad_w * 0.50
        ad_y0 = ph + 0.55
        # Mount flush on front (+Z) lower tower podium band & side (+X) street face
        fz = d * 0.5 - 0.35
        mb.add_box("dark_metal", 0, ad_y0 - 0.18, fz + 0.16, ad_w + 0.36, ad_h + 0.36, 0.28)
        mb.add_quad(
            "ad_billboard",
            (-ad_w * 0.5, ad_y0, fz + 0.32),
            (ad_w * 0.5, ad_y0, fz + 0.32),
            (ad_w * 0.5, ad_y0 + ad_h, fz + 0.32),
            (-ad_w * 0.5, ad_y0 + ad_h, fz + 0.32),
            (0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0),
        )
        # Matching side street digital ad screen on +X face
        fx = w * 0.5 - 0.35
        side_w = min(d * 0.44, 7.6)
        side_h = side_w * 0.50
        mb.add_box("dark_metal", fx + 0.16, ad_y0 - 0.18, 0, 0.28, side_h + 0.36, side_w + 0.36)
        mb.add_quad(
            "ad_billboard",
            (fx + 0.32, ad_y0, side_w * 0.5),
            (fx + 0.32, ad_y0, -side_w * 0.5),
            (fx + 0.32, ad_y0 + side_h, -side_w * 0.5),
            (fx + 0.32, ad_y0 + side_h, side_w * 0.5),
            (0.0, 0.0), (1.0, 0.0), (1.0, 1.0), (0.0, 1.0),
        )


def add_rooftop_mechanical(mb: MeshBuilder, cx: float, top_y: float, cz: float, w: float, d: float, tall: bool) -> None:
    """Realistic rooftop parapet wall, mechanical penthouse, and cooling units."""
    # Parapet rim around roof edge
    par_h = 1.25 if tall else 0.95
    t = 0.45
    mb.add_box("trim", cx, top_y, cz + d * 0.5 - t * 0.5, w, par_h, t)
    mb.add_box("trim", cx, top_y, cz - d * 0.5 + t * 0.5, w, par_h, t)
    mb.add_box("trim", cx + w * 0.5 - t * 0.5, top_y, cz, t, par_h, d)
    mb.add_box("trim", cx - w * 0.5 + t * 0.5, top_y, cz, t, par_h, d)

    # Mechanical penthouse box
    pw = w * 0.46
    pd = d * 0.42
    ph = 3.8 if tall else 2.4
    mb.add_box("podium_stone", cx - w * 0.06, top_y, cz - d * 0.04, pw, ph, pd, top_mat="roof")
    # Louvered HVAC units
    mb.add_box("dark_metal", cx + w * 0.24, top_y, cz + d * 0.14, w * 0.18, 1.6, d * 0.16)
    mb.add_box("dark_metal", cx + w * 0.24, top_y, cz - d * 0.12, w * 0.16, 1.3, d * 0.14)


def build_architecture(spec: MiamiBuildingSpec) -> MeshBuilder:
    mb = MeshBuilder()
    w, d, h, ph = spec.width, spec.depth, spec.height, spec.podium_h
    add_podium_with_lobby(mb, spec)

    shaft_h = h - ph

    if spec.archetype in ("balcony_condo", "balcony_midrise"):
        # Recessed main residential tower wrapped in real 3D projecting Miami balcony slabs & glass railings
        tw = w * 0.88
        td = d * 0.86
        mb.add_box("facade", 0, ph, 0, tw, shaft_h * 0.86, td, top_mat="roof", uv_tile_x=1.0, uv_tile_y=1.0)
        # Upper penthouse setback tier
        tier2_y = ph + shaft_h * 0.86
        tier2_h = shaft_h * 0.14
        mb.add_box("facade", 0, tier2_y, 0, tw * 0.78, tier2_h, td * 0.78, top_mat="roof", uv_tile_x=1.0, uv_tile_y=0.35)

        step = spec.balcony_step if spec.balcony_step > 0 else 4.2
        y = ph + 2.6
        slab_idx = 0
        while y < tier2_y - 1.5:
            # Subtle Miami alternating terrace projection for crisp shadow rhythm
            overhang = 1.45 if (slab_idx % 2 == 0) else 1.10
            bw = tw + overhang * 2.0
            bd = td + overhang * 2.0
            # Crisp white concrete balcony slab
            mb.add_box("trim", 0, y, 0, bw, 0.34, bd, top_mat="trim")
            # Tinted glass balcony railing strips on all 4 edges
            rail_h = 1.05
            rt = 0.08
            mb.add_box("glass_rail", 0, y + 0.34, bd * 0.5 - rt, bw - 0.1, rail_h, rt)
            mb.add_box("glass_rail", 0, y + 0.34, -bd * 0.5 + rt, bw - 0.1, rail_h, rt)
            mb.add_box("glass_rail", bw * 0.5 - rt, y + 0.34, 0, rt, rail_h, bd - 0.1)
            mb.add_box("glass_rail", -bw * 0.5 + rt, y + 0.34, 0, rt, rail_h, bd - 0.1)
            y += step
            slab_idx += 1

        # Illuminated subtle dusk crown rim
        mb.add_box("accent_glow", 0, h - 0.45, 0, tw * 0.80, 0.32, td * 0.80)
        add_rooftop_mechanical(mb, 0, h, 0, tw * 0.78, td * 0.78, tall=(spec.category == "skyscraper"))

    elif spec.archetype == "stepped_glass_tower":
        # Two-tier modern glass curtain-wall skyscraper with 3D vertical architectural fins
        tw1, td1 = w * 0.92, d * 0.90
        h1 = shaft_h * 0.76
        mb.add_box("facade", 0, ph, 0, tw1, h1, td1, top_mat="roof", uv_tile_x=1.0, uv_tile_y=1.0)

        # Mid-height architectural mechanical band
        mb.add_box("dark_metal", 0, ph + h1 - 1.4, 0, tw1 + 0.25, 1.4, td1 + 0.25, top_mat="roof")

        # Upper setback tier
        tw2, td2 = tw1 * 0.76, td1 * 0.76
        h2 = shaft_h * 0.24
        mb.add_box("facade", 0, ph + h1, 0, tw2, h2, td2, top_mat="roof", uv_tile_x=1.0, uv_tile_y=0.45)

        # 3D vertical architectural aluminum/stone fins along front/back & sides
        fins = max(3, spec.fin_count)
        for i in range(fins):
            t = -0.42 + 0.84 * (i / max(1, fins - 1))
            mb.add_box("trim", t * tw1, ph, td1 * 0.5 + 0.16, 0.42, h1, 0.38)
            mb.add_box("trim", t * tw1, ph, -td1 * 0.5 - 0.16, 0.42, h1, 0.38)
            mb.add_box("trim", tw1 * 0.5 + 0.16, ph, t * td1, 0.38, h1, 0.42)
            mb.add_box("trim", -tw1 * 0.5 - 0.16, ph, t * td1, 0.38, h1, 0.42)

        # Crisp glowing crown strip + rooftop penthouse + spire mast
        mb.add_box("accent_glow", 0, h - 0.5, 0, tw2 + 0.18, 0.36, td2 + 0.18)
        add_rooftop_mechanical(mb, 0, h, 0, tw2, td2, tall=True)
        mb.add_box("dark_metal", 0, h + 3.6, 0, 0.32, 9.5, 0.32)

    elif spec.archetype == "supertall_setback":
        # 3-tier dramatic tapering Miami supertall with corner steel piers & crown
        t1_h = shaft_h * 0.55
        t2_h = shaft_h * 0.28
        t3_h = shaft_h * 0.17
        w1, d1 = w * 0.94, d * 0.92
        w2, d2 = w * 0.80, d * 0.78
        w3, d3 = w * 0.64, d * 0.62

        mb.add_box("facade", 0, ph, 0, w1, t1_h, d1, top_mat="roof", uv_tile_x=1.0, uv_tile_y=0.75)
        mb.add_box("trim", 0, ph + t1_h - 0.55, 0, w1 + 0.36, 0.55, d1 + 0.36, top_mat="roof")

        mb.add_box("facade", 0, ph + t1_h, 0, w2, t2_h, d2, top_mat="roof", uv_tile_x=1.0, uv_tile_y=0.50)
        mb.add_box("trim", 0, ph + t1_h + t2_h - 0.5, 0, w2 + 0.32, 0.5, d2 + 0.32, top_mat="roof")

        mb.add_box("facade", 0, ph + t1_h + t2_h, 0, w3, t3_h, d3, top_mat="roof", uv_tile_x=1.0, uv_tile_y=0.35)

        # 3D corner structural piers climbing tiers 1 & 2
        for sx in (-1, 1):
            for sz in (-1, 1):
                mb.add_box("trim", sx * (w1 * 0.5 - 0.15), ph, sz * (d1 * 0.5 - 0.15), 0.9, t1_h, 0.9)
                mb.add_box("trim", sx * (w2 * 0.5 - 0.15), ph + t1_h, sz * (d2 * 0.5 - 0.15), 0.75, t2_h, 0.75)

        # Illuminated upper crown frame + twin spires
        mb.add_box("accent_glow", 0, h - 0.55, 0, w3 + 0.24, 0.42, d3 + 0.24)
        add_rooftop_mechanical(mb, 0, h, 0, w3, d3, tall=True)
        mb.add_box("dark_metal", -w3 * 0.18, h + 3.5, 0, 0.26, 11.0, 0.26)
        mb.add_box("dark_metal", w3 * 0.18, h + 3.5, 0, 0.26, 8.5, 0.26)

    elif spec.archetype == "crowned_financial":
        # Classic Miami financial / Art Deco high-rise with fluted pilasters & stepped crown
        w1, d1 = w * 0.92, d * 0.88
        h1 = shaft_h * 0.80
        h2 = shaft_h * 0.13
        h3 = shaft_h * 0.07

        mb.add_box("facade", 0, ph, 0, w1, h1, d1, top_mat="roof", uv_tile_x=1.0, uv_tile_y=1.0)
        mb.add_box("facade", 0, ph + h1, 0, w1 * 0.78, h2, d1 * 0.78, top_mat="roof", uv_tile_x=1.0, uv_tile_y=0.30)
        mb.add_box("trim", 0, ph + h1 + h2, 0, w1 * 0.56, h3, d1 * 0.56, top_mat="roof")

        # Vertical limestone/steel pilasters
        fins = max(4, spec.fin_count)
        for i in range(fins):
            t = -0.44 + 0.88 * (i / max(1, fins - 1))
            mb.add_box("trim", t * w1, ph, d1 * 0.5 + 0.18, 0.55, h1, 0.42)
            mb.add_box("trim", t * w1, ph, -d1 * 0.5 - 0.18, 0.55, h1, 0.42)

        # Horizontal setback cornice bands + crown glow
        mb.add_box("trim", 0, ph + h1 - 0.5, 0, w1 + 0.5, 0.55, d1 + 0.5, top_mat="roof")
        mb.add_box("accent_glow", 0, ph + h1 + h2 - 0.35, 0, w1 * 0.80, 0.30, d1 * 0.80)
        add_rooftop_mechanical(mb, 0, h, 0, w1 * 0.56, d1 * 0.56, tall=True)
        mb.add_box("trim", 0, h + 3.6, 0, 0.45, 7.5, 0.45)

    elif spec.archetype == "art_deco_hotel":
        # Authentic Miami Beach / Ocean Drive Art Deco hotel:
        # symmetrical side wings, raised central tower pylon, 3D eyebrow window visors, subtle neon trim
        w1, d1 = w * 0.94, d * 0.90
        mb.add_box("facade", 0, ph, 0, w1, shaft_h, d1, top_mat="roof", uv_tile_x=1.0, uv_tile_y=0.85)

        # Signature raised central Art Deco vertical pylon
        pylon_w = w1 * 0.32
        pylon_h = shaft_h + 3.4
        mb.add_box("trim", 0, ph, d1 * 0.5 + 0.22, pylon_w, pylon_h, 0.65, top_mat="trim")
        mb.add_box("trim", 0, ph, -d1 * 0.5 - 0.22, pylon_w, pylon_h, 0.65, top_mat="trim")
        # Vertical recessed glass stairwell slot inside the central pylon
        mb.add_box("glass_rail", 0, ph + 1.0, d1 * 0.5 + 0.56, pylon_w * 0.34, pylon_h - 2.6, 0.10)

        # Authentic 3D horizontal Art Deco "eyebrow" sun visors across each floor
        y = ph + 3.4
        while y < h - 1.2:
            mb.add_box("trim", 0, y, d1 * 0.5 + 0.34, w1 + 0.4, 0.26, 0.72)
            mb.add_box("trim", 0, y, -d1 * 0.5 - 0.34, w1 + 0.4, 0.26, 0.72)
            y += 3.6

        # Crisp stepped parapet + signature subtle Ocean Drive neon accent line
        mb.add_box("trim", 0, h - 0.4, 0, w1 + 0.45, 0.85, d1 + 0.45, top_mat="roof")
        mb.add_box("accent_glow", 0, h + 0.18, d1 * 0.5 + 0.25, w1 + 0.2, 0.18, 0.16)
        mb.add_box("accent_glow", 0, ph + pylon_h - 0.5, d1 * 0.5 + 0.58, pylon_w + 0.1, 0.20, 0.14)
        add_rooftop_mechanical(mb, 0, h + 0.45, 0, w1, d1, tall=False)

    else:  # urban_commercial
        # Clean contemporary Miami mid-rise office / commercial building
        w1, d1 = w * 0.94, d * 0.90
        h1 = shaft_h * 0.84
        h2 = shaft_h * 0.16
        mb.add_box("facade", 0, ph, 0, w1, h1, d1, top_mat="roof", uv_tile_x=1.0, uv_tile_y=0.9)
        mb.add_box("facade", 0, ph + h1, 0, w1 * 0.84, h2, d1 * 0.84, top_mat="roof", uv_tile_x=1.0, uv_tile_y=0.35)

        fins = max(3, spec.fin_count)
        for i in range(fins):
            t = -0.42 + 0.84 * (i / max(1, fins - 1))
            mb.add_box("trim", t * w1, ph, d1 * 0.5 + 0.14, 0.38, h1, 0.34)
            mb.add_box("trim", t * w1, ph, -d1 * 0.5 - 0.14, 0.38, h1, 0.34)

        mb.add_box("trim", 0, ph + h1 - 0.42, 0, w1 + 0.4, 0.45, d1 + 0.4, top_mat="roof")
        mb.add_box("accent_glow", 0, h - 0.35, 0, w1 * 0.86, 0.22, d1 * 0.86)
        add_rooftop_mechanical(mb, 0, h, 0, w1 * 0.84, d1 * 0.84, tall=False)

    return mb


# ---------------------------------------------------------------------------
# OpenUSD Material & Stage Compiler
# ---------------------------------------------------------------------------
def define_solid_material(
    stage: Usd.Stage,
    path: str,
    color: tuple[float, float, float],
    roughness: float,
    metallic: float,
    emissive: tuple[float, float, float] | None = None,
    opacity: float | None = None,
) -> UsdShade.Material:
    mat = UsdShade.Material.Define(stage, path)
    pbr = UsdShade.Shader.Define(stage, f"{path}/PBR")
    pbr.CreateIdAttr("UsdPreviewSurface")
    pbr.CreateInput("useSpecularWorkflow", Sdf.ValueTypeNames.Int).Set(0)
    pbr.CreateInput("diffuseColor", Sdf.ValueTypeNames.Color3f).Set(Gf.Vec3f(*color))
    pbr.CreateInput("roughness", Sdf.ValueTypeNames.Float).Set(float(roughness))
    pbr.CreateInput("metallic", Sdf.ValueTypeNames.Float).Set(float(metallic))
    pbr.CreateInput("ior", Sdf.ValueTypeNames.Float).Set(1.5)
    if opacity is not None and opacity < 0.999:
        pbr.CreateInput("opacity", Sdf.ValueTypeNames.Float).Set(float(opacity))
    if emissive is not None:
        pbr.CreateInput("emissiveColor", Sdf.ValueTypeNames.Color3f).Set(Gf.Vec3f(*emissive))
    mat.CreateSurfaceOutput().ConnectToSource(pbr.ConnectableAPI(), "surface")
    return mat


def define_textured_facade_material(
    stage: Usd.Stage,
    path: str,
    albedo_rel: str,
    rough_rel: str,
    metal_rel: str,
    emissive_rel: str,
) -> UsdShade.Material:
    mat = UsdShade.Material.Define(stage, path)
    pbr = UsdShade.Shader.Define(stage, f"{path}/PBR")
    pbr.CreateIdAttr("UsdPreviewSurface")
    pbr.CreateInput("useSpecularWorkflow", Sdf.ValueTypeNames.Int).Set(0)
    pbr.CreateInput("ior", Sdf.ValueTypeNames.Float).Set(1.52)

    st_reader = UsdShade.Shader.Define(stage, f"{path}/stReader")
    st_reader.CreateIdAttr("UsdPrimvarReader_float2")
    st_reader.CreateInput("varname", Sdf.ValueTypeNames.Token).Set("st")
    st_out = st_reader.CreateOutput("result", Sdf.ValueTypeNames.Float2)

    def add_tex(node_name: str, rel_path: str, color_space: str, out_chan: str, out_type):
        tex = UsdShade.Shader.Define(stage, f"{path}/{node_name}")
        tex.CreateIdAttr("UsdUVTexture")
        tex.CreateInput("file", Sdf.ValueTypeNames.Asset).Set(rel_path)
        tex.CreateInput("sourceColorSpace", Sdf.ValueTypeNames.Token).Set(color_space)
        tex.CreateInput("wrapS", Sdf.ValueTypeNames.Token).Set("repeat")
        tex.CreateInput("wrapT", Sdf.ValueTypeNames.Token).Set("repeat")
        tex.CreateInput("st", Sdf.ValueTypeNames.Float2).ConnectToSource(st_out)
        return tex.CreateOutput(out_chan, out_type)

    diff_rgb = add_tex("DiffuseTex", albedo_rel, "sRGB", "rgb", Sdf.ValueTypeNames.Float3)
    rough_r = add_tex("RoughTex", rough_rel, "raw", "r", Sdf.ValueTypeNames.Float)
    metal_r = add_tex("MetalTex", metal_rel, "raw", "r", Sdf.ValueTypeNames.Float)
    emis_rgb = add_tex("EmissiveTex", emissive_rel, "sRGB", "rgb", Sdf.ValueTypeNames.Float3)

    pbr.CreateInput("diffuseColor", Sdf.ValueTypeNames.Color3f).ConnectToSource(diff_rgb)
    pbr.CreateInput("roughness", Sdf.ValueTypeNames.Float).ConnectToSource(rough_r)
    pbr.CreateInput("metallic", Sdf.ValueTypeNames.Float).ConnectToSource(metal_r)
    pbr.CreateInput("emissiveColor", Sdf.ValueTypeNames.Color3f).ConnectToSource(emis_rgb)

    mat.CreateSurfaceOutput().ConnectToSource(pbr.ConnectableAPI(), "surface")
    return mat


def define_roof_material(stage: Usd.Stage, path: str, roof_rel: str) -> UsdShade.Material:
    mat = UsdShade.Material.Define(stage, path)
    pbr = UsdShade.Shader.Define(stage, f"{path}/PBR")
    pbr.CreateIdAttr("UsdPreviewSurface")
    pbr.CreateInput("useSpecularWorkflow", Sdf.ValueTypeNames.Int).Set(0)
    pbr.CreateInput("roughness", Sdf.ValueTypeNames.Float).Set(0.86)
    pbr.CreateInput("metallic", Sdf.ValueTypeNames.Float).Set(0.02)

    st_reader = UsdShade.Shader.Define(stage, f"{path}/stReader")
    st_reader.CreateIdAttr("UsdPrimvarReader_float2")
    st_reader.CreateInput("varname", Sdf.ValueTypeNames.Token).Set("st")
    st_out = st_reader.CreateOutput("result", Sdf.ValueTypeNames.Float2)

    tex = UsdShade.Shader.Define(stage, f"{path}/RoofTex")
    tex.CreateIdAttr("UsdUVTexture")
    tex.CreateInput("file", Sdf.ValueTypeNames.Asset).Set(roof_rel)
    tex.CreateInput("sourceColorSpace", Sdf.ValueTypeNames.Token).Set("sRGB")
    tex.CreateInput("wrapS", Sdf.ValueTypeNames.Token).Set("repeat")
    tex.CreateInput("wrapT", Sdf.ValueTypeNames.Token).Set("repeat")
    tex.CreateInput("st", Sdf.ValueTypeNames.Float2).ConnectToSource(st_out)
    pbr.CreateInput("diffuseColor", Sdf.ValueTypeNames.Color3f).ConnectToSource(
        tex.CreateOutput("rgb", Sdf.ValueTypeNames.Float3)
    )
    mat.CreateSurfaceOutput().ConnectToSource(pbr.ConnectableAPI(), "surface")
    return mat


def define_textured_simple_material(
    stage: Usd.Stage,
    path: str,
    tex_rel: str,
    roughness: float,
    metallic: float,
    emissive_tex_rel: str | None = None,
) -> UsdShade.Material:
    mat = UsdShade.Material.Define(stage, path)
    pbr = UsdShade.Shader.Define(stage, f"{path}/PBR")
    pbr.CreateIdAttr("UsdPreviewSurface")
    pbr.CreateInput("useSpecularWorkflow", Sdf.ValueTypeNames.Int).Set(0)
    pbr.CreateInput("roughness", Sdf.ValueTypeNames.Float).Set(float(roughness))
    pbr.CreateInput("metallic", Sdf.ValueTypeNames.Float).Set(float(metallic))

    st_reader = UsdShade.Shader.Define(stage, f"{path}/stReader")
    st_reader.CreateIdAttr("UsdPrimvarReader_float2")
    st_reader.CreateInput("varname", Sdf.ValueTypeNames.Token).Set("st")
    st_out = st_reader.CreateOutput("result", Sdf.ValueTypeNames.Float2)

    tex = UsdShade.Shader.Define(stage, f"{path}/ColorTex")
    tex.CreateIdAttr("UsdUVTexture")
    tex.CreateInput("file", Sdf.ValueTypeNames.Asset).Set(tex_rel)
    tex.CreateInput("sourceColorSpace", Sdf.ValueTypeNames.Token).Set("sRGB")
    tex.CreateInput("wrapS", Sdf.ValueTypeNames.Token).Set("repeat")
    tex.CreateInput("wrapT", Sdf.ValueTypeNames.Token).Set("repeat")
    tex.CreateInput("st", Sdf.ValueTypeNames.Float2).ConnectToSource(st_out)
    rgb_out = tex.CreateOutput("rgb", Sdf.ValueTypeNames.Float3)
    pbr.CreateInput("diffuseColor", Sdf.ValueTypeNames.Color3f).ConnectToSource(rgb_out)

    if emissive_tex_rel is not None:
        etex = UsdShade.Shader.Define(stage, f"{path}/EmissiveTex")
        etex.CreateIdAttr("UsdUVTexture")
        etex.CreateInput("file", Sdf.ValueTypeNames.Asset).Set(emissive_tex_rel)
        etex.CreateInput("sourceColorSpace", Sdf.ValueTypeNames.Token).Set("sRGB")
        etex.CreateInput("wrapS", Sdf.ValueTypeNames.Token).Set("repeat")
        etex.CreateInput("wrapT", Sdf.ValueTypeNames.Token).Set("repeat")
        etex.CreateInput("st", Sdf.ValueTypeNames.Float2).ConnectToSource(st_out)
        pbr.CreateInput("emissiveColor", Sdf.ValueTypeNames.Color3f).ConnectToSource(
            etex.CreateOutput("rgb", Sdf.ValueTypeNames.Float3)
        )

    mat.CreateSurfaceOutput().ConnectToSource(pbr.ConnectableAPI(), "surface")
    return mat


def compile_building_usdz(zf: zipfile.ZipFile, spec: MiamiBuildingSpec) -> Path:
    mb = build_architecture(spec)
    tex_w = 512
    tex_h = 1024 if spec.category == "skyscraper" else 512
    albedo = load_real_facade_photo(zf, spec.facade_file, tex_w, tex_h)
    rough_img, metal_img, emissive_img = derive_pbr_maps(
        albedo, is_glass_heavy=spec.is_glass_heavy, seed=spec.seed
    )
    roof_img = load_real_facade_photo(zf, spec.roof_file, 256, 256)
    podium_img = make_podium_stone_texture(spec.podium_color, spec.seed)
    lobby_img = make_lobby_interior_texture(spec.seed)
    ad_img = make_miami_billboard_texture(spec.seed)
    ad_emis_img = ImageEnhance.Brightness(ad_img).enhance(0.45)

    dest = ASSETS_DIR / f"{spec.name}.usdz"
    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        tex_dir = tmp_dir / "textures"
        tex_dir.mkdir(parents=True, exist_ok=True)

        albedo.save(tex_dir / "facade_albedo.jpg", format="JPEG", quality=86, optimize=True)
        rough_img.save(tex_dir / "facade_rough.png", format="PNG", optimize=True)
        metal_img.save(tex_dir / "facade_metal.png", format="PNG", optimize=True)
        emissive_img.save(tex_dir / "facade_emissive.jpg", format="JPEG", quality=82, optimize=True)
        roof_img.save(tex_dir / "roof_albedo.jpg", format="JPEG", quality=82, optimize=True)
        podium_img.save(tex_dir / "podium_albedo.jpg", format="JPEG", quality=85, optimize=True)
        lobby_img.save(tex_dir / "lobby_albedo.jpg", format="JPEG", quality=85, optimize=True)
        ad_img.save(tex_dir / "ad_albedo.jpg", format="JPEG", quality=88, optimize=True)
        ad_emis_img.save(tex_dir / "ad_emissive.jpg", format="JPEG", quality=80, optimize=True)

        usdc_name = f"{spec.name}.usdc"
        stage = Usd.Stage.CreateNew(str(tmp_dir / usdc_name))
        UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.y)
        UsdGeom.SetStageMetersPerUnit(stage, 1.0)

        root = UsdGeom.Xform.Define(stage, "/Building")
        stage.SetDefaultPrim(root.GetPrim())
        UsdGeom.Scope.Define(stage, "/Building/Materials")

        mats = {
            "facade": define_textured_facade_material(
                stage,
                "/Building/Materials/Facade",
                "textures/facade_albedo.jpg",
                "textures/facade_rough.png",
                "textures/facade_metal.png",
                "textures/facade_emissive.jpg",
            ),
            "roof": define_roof_material(stage, "/Building/Materials/Roof", "textures/roof_albedo.jpg"),
            "trim": define_solid_material(stage, "/Building/Materials/Trim", spec.trim_color, 0.56, 0.12),
            "podium_stone": define_textured_simple_material(
                stage,
                "/Building/Materials/Podium",
                "textures/podium_albedo.jpg",
                0.68,
                0.04,
            ),
            "dark_metal": define_solid_material(stage, "/Building/Materials/DarkMetal", (0.14, 0.16, 0.19), 0.30, 0.72),
            "glass_rail": define_solid_material(
                stage,
                "/Building/Materials/GlassRail",
                (spec.glass_tint[0] * 0.75, spec.glass_tint[1] * 0.78, spec.glass_tint[2] * 0.82),
                0.06,
                0.42,
                opacity=0.52,
            ),
            "lobby_glow": define_textured_simple_material(
                stage,
                "/Building/Materials/LobbyGlow",
                "textures/lobby_albedo.jpg",
                0.35,
                0.0,
                emissive_tex_rel="textures/lobby_albedo.jpg",
            ),
            "ad_billboard": define_textured_simple_material(
                stage,
                "/Building/Materials/AdBillboard",
                "textures/ad_albedo.jpg",
                0.22,
                0.05,
                emissive_tex_rel="textures/ad_emissive.jpg",
            ),
            "accent_glow": define_solid_material(
                stage,
                "/Building/Materials/AccentGlow",
                spec.accent_glow,
                0.25,
                0.1,
                emissive=tuple(c * 0.65 for c in spec.accent_glow),
            ),
        }

        total_tris = 0
        for mat_key, g in mb.groups.items():
            if not g["idx"]:
                continue
            mesh_prim = UsdGeom.Mesh.Define(stage, f"/Building/Part_{mat_key}")
            mesh_prim.CreateSubdivisionSchemeAttr().Set(UsdGeom.Tokens.none)
            mesh_prim.CreateOrientationAttr().Set(UsdGeom.Tokens.rightHanded)
            mesh_prim.CreatePointsAttr([Gf.Vec3f(*p) for p in g["pts"]])
            tri_count = len(g["idx"]) // 3
            total_tris += tri_count
            mesh_prim.CreateFaceVertexCountsAttr([3] * tri_count)
            mesh_prim.CreateFaceVertexIndicesAttr(g["idx"])
            mesh_prim.CreateNormalsAttr([Gf.Vec3f(*n) for n in g["nrm"]])
            mesh_prim.SetNormalsInterpolation(UsdGeom.Tokens.vertex)

            primvars = UsdGeom.PrimvarsAPI(mesh_prim)
            st = primvars.CreatePrimvar("st", Sdf.ValueTypeNames.TexCoord2fArray, UsdGeom.Tokens.vertex)
            st.Set([Gf.Vec2f(*u) for u in g["uv"]])

            UsdShade.MaterialBindingAPI.Apply(mesh_prim.GetPrim()).Bind(mats[mat_key])

        stage.GetRootLayer().Save()
        write_aligned_usdz(tmp_dir, dest, usdc_name)
        print(
            f"  [OK] {dest.name:38s} "
            f"{spec.width:.0f}x{spec.depth:.0f}x{spec.height:.0f}m  "
            f"{total_tris:5d} tris  {dest.stat().st_size / 1024:6.1f} KB"
        )
    return dest


def main() -> None:
    if not CITY_DEMO_ZIP.exists():
        raise FileNotFoundError(
            f"Missing {CITY_DEMO_ZIP}. Download NVIDIA AECO_CityDemoPack_NVD@10011.zip first."
        )
    ASSETS_DIR.mkdir(parents=True, exist_ok=True)
    print(f"Compiling {len(SPECS)} realistic Miami OpenUSD buildings into {ASSETS_DIR} ...")
    with zipfile.ZipFile(CITY_DEMO_ZIP, "r") as zf:
        for spec in SPECS:
            compile_building_usdz(zf, spec)
    print("Done compiling all 16 realistic Miami USDZ buildings.")


if __name__ == "__main__":
    main()
