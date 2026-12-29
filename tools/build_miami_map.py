#!/usr/bin/env python3
"""Compile real-scale Miami geography into Velvet Club/miami-world.json.

Supports two data sources producing the exact same runtime schema:
  1. --source osm     Downloads live OpenStreetMap data for Brickell, Downtown,
                      Bayfront Park, MacArthur & Venetian Causeways, and
                      South Beach via Overpass API and projects WGS84 (lat/lon)
                      into Velvet City metres anchored at Velvet Club.
  2. --source curated Generates a verified 3,600 m x 2,600 m (~9.4 km^2)
                      real-Miami geographic layout with 1:1 human-scale streets,
                      districts, causeways, islands, and building lots (default
                      when offline).

App coordinate convention (matching CityMap.swift):
  +X = East, -X = West, -Z = North, +Z = South, +Y = Up.
  Origin (0, 0) = Velvet Club on Biscayne Blvd / Downtown Miami
                  (25.7745 N, 80.1875 W).
"""
from __future__ import annotations

import argparse
import json
import math
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT_PATH = ROOT / "Velvet Club" / "miami-world.json"

ORIGIN_LAT = 25.7745
ORIGIN_LON = -80.1875
METERS_PER_DEG_LAT = 111_132.0
METERS_PER_DEG_LON = 111_320.0 * math.cos(math.radians(ORIGIN_LAT))

# World extent: 3,600 m East-West x 2,600 m North-South (~9.36 km^2)
WORLD_MIN_X = -1200.0
WORLD_MAX_X = 2400.0
WORLD_MIN_Z = -1300.0
WORLD_MAX_Z = 1300.0
CHUNK_SIZE = 160.0


def latlon_to_xz(lat: float, lon: float) -> tuple[float, float]:
    """Project WGS84 latitude/longitude into local Velvet City metres."""
    x = (lon - ORIGIN_LON) * METERS_PER_DEG_LON
    z = -(lat - ORIGIN_LAT) * METERS_PER_DEG_LAT
    return round(x, 2), round(z, 2)


def rect(min_x: float, max_x: float, min_z: float, max_z: float,
         name: str = "", kind: str = "") -> dict:
    d = {
        "minX": round(min_x, 2),
        "maxX": round(max_x, 2),
        "minZ": round(min_z, 2),
        "maxZ": round(max_z, 2),
    }
    if name:
        d["name"] = name
    if kind:
        d["kind"] = kind
    return d


def lot(min_x: float, max_x: float, min_z: float, max_z: float,
        height: float, style: str, district: str = "") -> dict:
    d = {
        "minX": round(min_x, 2),
        "maxX": round(max_x, 2),
        "minZ": round(min_z, 2),
        "maxZ": round(max_z, 2),
        "height": round(height, 1),
        "style": style,
    }
    if district:
        d["district"] = district
    return d


def build_curated_miami() -> dict:
    """Build the 3.6 km x 2.6 km real-proportioned Miami world manifest.

    District geography (true 1:1 scale):
      Mainland Miami (X = -1200 .. +250):
        - Wynwood & Midtown Arts District (Z = -1220 .. -470)
        - Downtown Miami, Velvet Strip, Dining Plaza, Arena, Bayfront Park (Z = -470 .. +264)
        - Miami River channel (Z = +264 .. +336, 72 m wide)
        - Brickell Financial High-Rise District (Z = +336 .. +1220)
      Biscayne Bay (X = +250 .. +1460, 1,210 m open turquoise bay):
        - MacArthur Causeway I-395 (Z = 4.2 .. 16.8, X = 240 .. 1470)
        - Venetian Causeway (Z = -462 .. -446, X = 240 .. 1470)
        - Watson Island Marina (X = 470 .. 730, Z = -150 .. +170)
        - Star Island Luxury Mansions (X = 910 .. 1210, Z = -180 .. +170)
        - Venetian Islands (X = 500 .. 750 and 950 .. 1210, Z = -590 .. -320)
      South Beach / Miami Beach (X = +1460 .. +2245):
        - Alton Rd, Washington Ave, Collins Ave, Ocean Drive
        - Art Deco Historic District, Lummus Park, Boardwalk
        - Wide Atlantic Beach (X = 2165 .. 2255) & Open Atlantic Ocean (X = 2255 .. 2400)
    """
    # Major East-West roads (asphalt rectangles)
    ew_roads = [
        # Flagship 4-lane Biscayne Blvd / Velvet Strip -> MacArthur Causeway -> 5th St South Beach
        rect(-1140, 2100, 4.2, 16.8, "Biscayne Blvd / MacArthur I-395 / 5th St", "boulevard"),
        # Venetian Causeway corridor: Midtown NE 14th -> Venetian Islands -> Lincoln Rd / 16th St
        rect(-1140, 2100, -462, -446, "NE 14th St / Venetian Causeway / Lincoln Rd", "arterial"),
        # Mainland East-West avenues
        rect(-1140, 240, -980, -964, "Wynwood NW 26th St", "avenue"),
        rect(-1140, 240, -720, -704, "Midtown NE 19th St", "avenue"),
        rect(-1140, 240, -220, -204, "Flagler St / Downtown", "avenue"),
        rect(-1140, 240, 232, 248, "Miami Riverwalk North / SE 2nd St", "avenue"),
        rect(-1140, 240, 480, 496, "Brickell SE 7th St", "avenue"),
        rect(-1140, 240, 740, 756, "Brickell City Centre SE 10th St", "avenue"),
        rect(-1140, 240, 1000, 1016, "Brickell South SE 14th St", "avenue"),
        # South Beach East-West streets (1st St through 24th St)
        rect(1470, 2100, -980, -964, "24th St / Collins Park", "avenue"),
        rect(1470, 2100, -720, -704, "20th St / Miami Beach", "avenue"),
        rect(1470, 2100, -220, -204, "10th St / Art Deco", "avenue"),
        rect(1470, 2100, 232, 248, "3rd St / SoFi", "avenue"),
        rect(1470, 2100, 480, 496, "South Pointe Dr", "avenue"),
        rect(1470, 2100, 740, 756, "South Pointe Park Loop", "avenue"),
        # Island cross-loops on Watson & Star Islands
        rect(500, 700, -110, -96, "Watson Island Dr N", "local"),
        rect(500, 700, 110, 124, "Watson Island Marina Dr", "local"),
        rect(940, 1180, -130, -116, "Star Island Loop N", "local"),
        rect(940, 1180, 120, 134, "Star Island Loop S", "local"),
    ]

    # Major North-South avenues: (xCentre, minZ, maxZ, halfWidth, name)
    ns_roads = [
        # Mainland avenues (span Wynwood -> Downtown -> Miami River bridges -> Brickell)
        {"x": -1060, "minZ": -1160, "maxZ": 1160, "halfWidth": 7.6, "name": "I-95 West Corridor"},
        {"x": -820,  "minZ": -1160, "maxZ": 1160, "halfWidth": 7.2, "name": "NW 2nd Ave / Wynwood"},
        {"x": -560,  "minZ": -1160, "maxZ": 1160, "halfWidth": 7.2, "name": "S Miami Ave"},
        {"x": -300,  "minZ": -1160, "maxZ": 1160, "halfWidth": 7.2, "name": "NE 1st Ave / Brickell W"},
        {"x": -140,  "minZ": -1160, "maxZ": 1160, "halfWidth": 7.2, "name": "Brickell Ave"},
        {"x": 60,    "minZ": -1160, "maxZ": 1160, "halfWidth": 7.4, "name": "Biscayne Waterfront Ave"},
        {"x": 220,   "minZ": -1160, "maxZ": 1160, "halfWidth": 7.2, "name": "Bayfront Seawall Blvd"},
        # Causeway island connectors
        {"x": 600,   "minZ": -560,  "maxZ": 150,  "halfWidth": 6.4, "name": "Watson / Venetian Link"},
        {"x": 1060,  "minZ": -560,  "maxZ": 150,  "halfWidth": 6.4, "name": "Star Island Bridge"},
        # South Beach North-South avenues
        {"x": 1540,  "minZ": -1140, "maxZ": 880,  "halfWidth": 7.4, "name": "Alton Rd"},
        {"x": 1740,  "minZ": -1140, "maxZ": 880,  "halfWidth": 7.4, "name": "Washington Ave"},
        {"x": 1920,  "minZ": -1140, "maxZ": 880,  "halfWidth": 7.6, "name": "Collins Ave"},
        {"x": 2088,  "minZ": -1140, "maxZ": 880,  "halfWidth": 7.2, "name": "Ocean Drive"},
    ]

    # Water bodies (Biscayne Bay, Miami River, Atlantic Ocean, South Bay)
    water_rects = [
        # Biscayne Bay (between Mainland seawall X=250 and South Beach west shore X=1460)
        rect(250, 1460, -1300, 1300, "Biscayne Bay", "bay"),
        # Miami River cutting east-west between Downtown & Brickell
        rect(-1200, 260, 264, 336, "Miami River", "river"),
        # Atlantic Ocean along the entire east side of South Beach
        rect(2255, 2400, -1300, 1300, "Atlantic Ocean", "ocean"),
        # Government Cut / South Pointe inlet south of South Beach
        rect(1450, 2400, 920, 1300, "Government Cut", "ocean"),
    ]

    # Walkable / drivable land areas (islands, mainland north/south of river, South Beach, causeways & bridges)
    land_areas = [
        # Mainland North (Wynwood + Midtown + Downtown + Bayfront)
        rect(-1196, 250, -1296, 264, "Mainland Downtown & Wynwood", "mainland"),
        # Mainland South (Brickell Financial District)
        rect(-1196, 250, 336, 1296, "Brickell Mainland", "mainland"),
        # South Beach barrier island (west shore to Atlantic water line)
        rect(1460, 2254, -1296, 920, "South Beach", "island"),
        # Watson Island (off MacArthur Causeway)
        rect(470, 730, -150, 170, "Watson Island", "island"),
        # Star Island (luxury villas off MacArthur Causeway)
        rect(910, 1210, -180, 170, "Star Island", "island"),
        # Venetian Islands West & East (off Venetian Causeway)
        rect(500, 750, -590, -320, "San Marco / Venetian West", "island"),
        rect(950, 1210, -590, -320, "Di Lido / Venetian East", "island"),
        # MacArthur Causeway I-395 bridge deck (road + walkways across Biscayne Bay)
        rect(240, 1470, -2.5, 23.5, "MacArthur Causeway I-395", "causeway"),
        # Venetian Causeway bridge deck (road + walkways across Biscayne Bay)
        rect(240, 1470, -469, -439, "Venetian Causeway", "causeway"),
        # Island connector bridges (Watson -> Venetian West, Star -> Venetian East)
        rect(589, 611, -325, -145, "Venetian-Watson Bridge", "bridge"),
        rect(1049, 1071, -325, -175, "Venetian-Star Bridge", "bridge"),
    ]
    # Add Miami River bridge decks for every Mainland N-S avenue
    for ns in ns_roads:
        if ns["x"] <= 230:
            hw = ns["halfWidth"] + 3.6
            land_areas.append(rect(ns["x"] - hw, ns["x"] + hw, 260, 340,
                                   f"{ns['name']} Bridge", "bridge"))

    # Parks & beaches
    parks = [
        rect(80, 236, 36, 214, "Bayfront Park", "park"),
        rect(2104, 2166, -700, 650, "Lummus Park", "park"),
        rect(1485, 2150, 770, 895, "South Pointe Park", "park"),
        rect(488, 712, -135, -12, "Watson Island Park", "park"),
        rect(-800, -580, -680, -485, "Wynwood Walls Plaza", "park"),
    ]
    beaches = [
        rect(2166, 2255, -1260, 920, "South Beach Atlantic Sand", "beach"),
        rect(1460, 2255, 895, 920, "South Pointe Beach", "beach"),
    ]
    promenades = [
        rect(2096, 2106, -1140, 880, "Ocean Drive Boardwalk", "promenade"),
        rect(236, 250, -1140, 1140, "Biscayne Baywalk Seawall", "promenade"),
    ]

    # Generate clean, setback-verified 1:1 city building lots across every district
    lots: list[dict] = []

    # 1) Velvet Club hero lot (preserved at exact legacy coordinates so doors & spawn match)
    lots.append(lot(-16, 10, -28, -10, 18, "club", "boulevard"))

    # Helper to place setback lots inside a city block (minX..maxX, minZ..maxZ)
    def fill_block(bx1: float, bx2: float, bz1: float, bz2: float,
                   style: str, district: str, base_h: float,
                   skip_zones: list[tuple[float, float, float, float]] | None = None):
        pad = 14.0
        x1, x2 = bx1 + pad, bx2 - pad
        z1, z2 = bz1 + pad, bz2 - pad
        if x2 - x1 < 24 or z2 - z1 < 24:
            return
        # Subdivide large blocks into 2-4 architectural parcels with clean internal alleys
        nx = 2 if (x2 - x1) > 130 else 1
        nz = 2 if (z2 - z1) > 130 else 1
        alley = 10.0
        cw = (x2 - x1 - alley * (nx - 1)) / nx
        cd = (z2 - z1 - alley * (nz - 1)) / nz
        for ix in range(nx):
            for iz in range(nz):
                lx1 = x1 + ix * (cw + alley)
                lx2 = lx1 + cw
                lz1 = z1 + iz * (cd + alley)
                lz2 = lz1 + cd
                cx = 0.5 * (lx1 + lx2)
                cz = 0.5 * (lz1 + lz2)
                if skip_zones:
                    if any(lx2 > sx1 and lx1 < sx2 and lz2 > sz1 and lz1 < sz2
                           for sx1, sx2, sz1, sz2 in skip_zones):
                        continue
                # Deterministic architectural height variation
                h_var = ((abs(int(cx * 13 + cz * 29)) % 7) - 3) * (base_h * 0.11)
                h = max(10.0, base_h + h_var)
                lots.append(lot(lx1, lx2, lz1, lz2, h, style, district))

    # Reserved hero / open plaza zones on Mainland
    mainland_skips = [
        (-40, 40, -45, 30),       # Velvet Club forecourt & Strip spawn
        (70, 250, 26, 224),       # Bayfront Park waterfront
        (-290, -150, -435, -230), # Dining Plaza open courtyard
        (72, 210, -435, -230),    # Velvet Arena waterfront bowl
        (-810, -570, -695, -475), # Wynwood Walls plaza
        (-126, -24, -46, -8),     # Velvet Strip west Art Deco block
    ]

    # Mainland grid bands
    mainland_x_cols = [
        (-1060, -820), (-820, -560), (-560, -300),
        (-300, -140), (-140, 60), (60, 220),
    ]
    mainland_z_rows = [
        (-1160, -980, "brick",    "wynwood",   20.0),
        (-964,  -720, "brick",    "wynwood",   24.0),
        (-704,  -462, "deco",     "midtown",   36.0),
        (-446,  -220, "downtown", "downtown",  68.0),
        (-204,   4.2, "downtown", "downtown",  76.0),
        (16.8,   232, "downtown", "downtown",  72.0),
        (340,    480, "downtown", "brickell",  95.0),
        (496,    740, "downtown", "brickell", 118.0),
        (756,   1000, "downtown", "brickell", 104.0),
        (1016,  1160, "downtown", "brickell",  78.0),
    ]
    for bx1, bx2 in mainland_x_cols:
        for bz1, bz2, style, dist, base_h in mainland_z_rows:
            fill_block(bx1, bx2, bz1, bz2, style, dist, base_h, mainland_skips)

    # Velvet Strip north/south hero flanking lots (clear of Velvet Club -16..10 & showroom bays)
    lots.append(lot(-120, -28, -42, -12, 26, "deco", "boulevard"))
    lots.append(lot(16, 48, -42, -12, 24, "deco", "boulevard"))

    # Dining Plaza venue buildings (3 distinct venues on the north edge of the plaza)
    lots.append(lot(-276, -242, -418, -386, 12, "venue", "diningRow"))
    lots.append(lot(-232, -198, -422, -390, 14, "venue", "diningRow"))
    lots.append(lot(-188, -156, -418, -386, 12, "venue", "diningRow"))

    # Velvet Arena (Miami waterfront arena north of Bayfront Park)
    lots.append(lot(90, 198, -412, -264, 28, "venue", "stadium"))

    # Star Island & Venetian Island luxury waterfront villas
    for ix1, ix2, iz1, iz2 in [
        (936, 1040, -108, -14), (1080, 1184, -108, -14),
        (936, 1040, 28, 112),   (1080, 1184, 28, 112),
        (518, 586, -572, -478), (618, 732, -572, -478),
        (518, 586, -432, -338), (618, 732, -432, -338),
        (968, 1040, -572, -478), (1080, 1192, -572, -478),
        (968, 1040, -432, -338), (1080, 1192, -432, -338),
        (510, 584, 28, 100),    (616, 706, 28, 100),
    ]:
        lots.append(lot(ix1, ix2, iz1, iz2, 13.0, "deco", "islands"))

    # South Beach blocks (Alton Rd -> Washington Ave -> Collins Ave -> Ocean Drive)
    sb_cols = [
        (1540, 1740, "downtown", 42.0), # West Ave / Alton bayside condos
        (1740, 1920, "deco",     24.0), # Washington Ave nightlife & boutiques
        (1920, 2088, "deco",     16.0), # Iconic pastel Ocean Drive Art Deco row
    ]
    sb_rows = [
        (-1120, -980), (-964, -720), (-704, -462),
        (-446, -220), (-204, 4.2), (16.8, 232),
        (248, 480), (496, 740),
    ]
    for bx1, bx2, style, base_h in sb_cols:
        for bz1, bz2 in sb_rows:
            # High-rise luxury towers in SoFi (South of Fifth)
            h = 66.0 if (bz1 >= 248 and bx1 < 1920) else base_h
            st = "downtown" if (bz1 >= 248 and bx1 < 1920) else style
            fill_block(bx1, bx2, bz1, bz2, st, "southBeach", h)

    # Major iconic skyline silhouettes visible from 2-3 km away across Biscayne Bay
    skyline_towers = [
        # Brickell Financial Canyon (towering glass wall visible from MacArthur & South Beach)
        {"x": -110, "z": 420,  "w": 42, "d": 36, "h": 145, "tint": "glass"},
        {"x": -220, "z": 580,  "w": 46, "d": 38, "h": 168, "tint": "glass"},
        {"x": -70,  "z": 620,  "w": 48, "d": 40, "h": 182, "tint": "aqua"},
        {"x": 120,  "z": 560,  "w": 44, "d": 38, "h": 158, "tint": "glass"},
        {"x": 140,  "z": 720,  "w": 50, "d": 42, "h": 190, "tint": "aqua"},
        {"x": -200, "z": 860,  "w": 44, "d": 36, "h": 152, "tint": "glass"},
        {"x": -30,  "z": 910,  "w": 48, "d": 40, "h": 164, "tint": "glass"},
        {"x": 130,  "z": 960,  "w": 42, "d": 36, "h": 140, "tint": "aqua"},
        {"x": -420, "z": 640,  "w": 40, "d": 36, "h": 128, "tint": "glass"},
        # Downtown Miami Waterfront Skyline (rising behind Bayfront Park & Velvet Club)
        {"x": -90,  "z": -120, "w": 42, "d": 36, "h": 134, "tint": "glass"},
        {"x": 10,   "z": -145, "w": 46, "d": 38, "h": 154, "tint": "aqua"},
        {"x": -220, "z": -160, "w": 44, "d": 36, "h": 138, "tint": "glass"},
        {"x": -80,  "z": -340, "w": 46, "d": 38, "h": 148, "tint": "glass"},
        {"x": 140,  "z": -560, "w": 42, "d": 36, "h": 126, "tint": "aqua"},
        {"x": -40,  "z": -610, "w": 44, "d": 36, "h": 118, "tint": "glass"},
        # South Beach South-of-Fifth (SoFi) luxury oceanfront towers
        {"x": 1640, "z": 580,  "w": 38, "d": 34, "h": 118, "tint": "warm"},
        {"x": 1820, "z": 620,  "w": 40, "d": 34, "h": 126, "tint": "aqua"},
        {"x": 1660, "z": 360,  "w": 36, "d": 32, "h": 102, "tint": "warm"},
        {"x": 1620, "z": -120, "w": 36, "d": 32, "h": 92,  "tint": "warm"},
        {"x": 1640, "z": -580, "w": 38, "d": 34, "h": 108, "tint": "warm"},
        {"x": 1840, "z": -840, "w": 40, "d": 34, "h": 114, "tint": "aqua"},
    ]

    # Map pins across the entire extended Miami
    pins = [
        {"id": "club",       "name": "Velvet Club",      "x": 0,    "z": -8,   "kind": "club"},
        {"id": "plaza",      "name": "Bayfront Park",    "x": 158,  "z": 125,  "kind": "plaza"},
        {"id": "stadium",    "name": "Velvet Arena",     "x": 144,  "z": -338, "kind": "stadium"},
        {"id": "cafe",       "name": "Velvet Cafe",      "x": -258, "z": -402, "kind": "cafe"},
        {"id": "restaurant", "name": "Velvet Bistro",    "x": -215, "z": -406, "kind": "restaurant"},
        {"id": "fastFood",   "name": "Velvet Burger",    "x": -172, "z": -402, "kind": "fastFood"},
        {"id": "brickell",   "name": "Brickell",         "x": -40,  "z": 620,  "kind": "plaza"},
        {"id": "causeway",   "name": "MacArthur I-395",  "x": 830,  "z": 10,   "kind": "plaza"},
        {"id": "starIsland", "name": "Star Island",      "x": 1060, "z": -20,  "kind": "plaza"},
        {"id": "beach",      "name": "South Beach",      "x": 2120, "z": -120, "kind": "beach"},
    ]

    # Venues (dining + arena counters)
    venues = [
        {"id": "cafe", "name": "Velvet Cafe", "prompt": "Order",
         "bx": -258, "bz": -402, "cx": -258, "cz": -378, "yaw": 0.0, "district": "diningRow"},
        {"id": "bistro", "name": "Velvet Bistro", "prompt": "Order",
         "bx": -215, "bz": -406, "cx": -215, "cz": -382, "yaw": 0.0, "district": "diningRow"},
        {"id": "burger", "name": "Velvet Burger", "prompt": "Order",
         "bx": -172, "bz": -402, "cx": -172, "cz": -378, "yaw": 0.0, "district": "diningRow"},
        {"id": "arena", "name": "Velvet Arena", "prompt": "Buy Ticket",
         "bx": 144, "bz": -338, "cx": 144, "cz": -250, "yaw": math.pi, "district": "stadium"},
    ]

    # Spaced-out Miami road & district signposts (hundreds of metres apart, never stacked!)
    signposts = [
        {"x": -120, "z": -4,    "yaw": 0.0,             "title": "BRICKELL AVE"},
        {"x": 85,   "z": 28,    "yaw": math.pi,         "title": "BAYFRONT PARK"},
        {"x": 248,  "z": -3,    "yaw": -math.pi * 0.5,  "title": "MACARTHUR I-395 -> SOUTH BEACH"},
        {"x": 580,  "z": -4,    "yaw": 0.0,             "title": "WATSON ISLAND MARINA"},
        {"x": 1040, "z": -4,    "yaw": 0.0,             "title": "STAR ISLAND"},
        {"x": 1480, "z": -4,    "yaw": math.pi * 0.5,   "title": "WELCOME TO SOUTH BEACH"},
        {"x": 2076, "z": -40,   "yaw": math.pi * 0.5,   "title": "OCEAN DRIVE"},
        {"x": 2076, "z": -440,  "yaw": math.pi * 0.5,   "title": "LINCOLN RD / VENETIAN"},
        {"x": -130, "z": 350,   "yaw": 0.0,             "title": "BRICKELL FINANCIAL"},
        {"x": 144,  "z": -240,  "yaw": 0.0,             "title": "VELVET ARENA"},
        {"x": -215, "z": -360,  "yaw": 0.0,             "title": "DOWNTOWN DINING"},
        {"x": -700, "z": -500,  "yaw": 0.0,             "title": "WYNWOOD ARTS"},
    ]

    return {
        "schemaVersion": 1,
        "city": "Miami, FL",
        "source": "curated-real-miami-1to1",
        "originLat": ORIGIN_LAT,
        "originLon": ORIGIN_LON,
        "bounds": {
            "minX": WORLD_MIN_X,
            "maxX": WORLD_MAX_X,
            "minZ": WORLD_MIN_Z,
            "maxZ": WORLD_MAX_Z,
            "chunkSize": CHUNK_SIZE,
        },
        "eastWestRoads": ew_roads,
        "northSouthRoads": ns_roads,
        "roadPolylines": curated_miami_road_polylines(),
        "waterRects": water_rects,
        "landAreas": land_areas,
        "parks": parks,
        "beaches": beaches,
        "promenades": promenades,
        "lots": lots,
        "skylineTowers": skyline_towers,
        "pins": pins,
        "venues": venues,
        "signposts": signposts,
    }


def simplify_polyline(
    pts: list[tuple[float, float]], tol: float = 1.5
) -> list[tuple[float, float]]:
    """Douglas-Peucker simplification to keep real road curves smooth & compact."""
    if len(pts) <= 2:
        return pts
    ax, az = pts[0]
    bx, bz = pts[-1]
    dx, dz = bx - ax, bz - az
    denom = math.hypot(dx, dz)
    best_dist = -1.0
    best_idx = 0
    for i in range(1, len(pts) - 1):
        px, pz = pts[i]
        if denom < 1e-6:
            d = math.hypot(px - ax, pz - az)
        else:
            d = abs(dz * px - dx * pz + bx * az - bz * ax) / denom
        if d > best_dist:
            best_dist = d
            best_idx = i
    if best_dist > tol:
        left = simplify_polyline(pts[: best_idx + 1], tol)
        right = simplify_polyline(pts[best_idx:], tol)
        return left[:-1] + right
    return [pts[0], pts[-1]]


def curated_miami_road_polylines() -> list[dict]:
    """Real WGS84 GPS centerlines of Miami's signature curved arteries."""
    gps_roads = [
        # Biscayne Blvd (US-1) curving north-south along Bayfront Park & Freedom Tower
        ("Biscayne Blvd", "boulevard", 8.2, [
            (25.7702, -80.1889), (25.7720, -80.1881), (25.7742, -80.1875),
            (25.7768, -80.1877), (25.7798, -80.1882), (25.7832, -80.1887),
            (25.7865, -80.1892),
        ]),
        # Brickell Ave iconic diagonal curve south of the Miami River
        ("Brickell Ave", "boulevard", 7.8, [
            (25.7712, -80.1892), (25.7695, -80.1894), (25.7672, -80.1897),
            (25.7646, -80.1904), (25.7618, -80.1914), (25.7590, -80.1924),
        ]),
        # Brickell Bay Dr curving along the waterfront towers
        ("Brickell Bay Dr", "arterial", 6.2, [
            (25.7698, -80.1878), (25.7678, -80.1876), (25.7654, -80.1882),
            (25.7628, -80.1894), (25.7602, -80.1906), (25.7586, -80.1912),
        ]),
        # SE 2nd Ave / Bayfront Plaza curve
        ("SE 2nd Ave", "arterial", 6.4, [
            (25.7752, -80.1897), (25.7734, -80.1896), (25.7714, -80.1898),
            (25.7696, -80.1902),
        ]),
        # Flagler St commercial spine into Downtown Miami
        ("E Flagler St", "arterial", 6.2, [
            (25.7741, -80.1968), (25.7741, -80.1932), (25.7742, -80.1900),
            (25.7743, -80.1875),
        ]),
        # NE 2nd Ave curving toward Wynwood / Midtown
        ("NE 2nd Ave", "arterial", 6.0, [
            (25.7742, -80.1896), (25.7776, -80.1901), (25.7815, -80.1908),
            (25.7858, -80.1914),
        ]),
        # MacArthur Causeway I-395 sweep from Downtown to South Beach 5th St
        ("MacArthur Causeway", "causeway", 8.0, [
            (25.7852, -80.1888), (25.7848, -80.1820), (25.7825, -80.1745),
            (25.7785, -80.1650), (25.7758, -80.1540), (25.7742, -80.1430),
            (25.7744, -80.1355),
        ]),
        # Ocean Drive Art Deco curve along Lummus Park
        ("Ocean Dr", "boulevard", 6.2, [
            (25.7688, -80.1322), (25.7730, -80.1316), (25.7775, -80.1308),
            (25.7822, -80.1301), (25.7862, -80.1296),
        ]),
        # Collins Ave parallel coastal sweep
        ("Collins Ave", "arterial", 6.8, [
            (25.7688, -80.1336), (25.7735, -80.1329), (25.7785, -80.1321),
            (25.7835, -80.1313), (25.7875, -80.1305),
        ]),
    ]
    out: list[dict] = []
    for name, kind, half_w, coords in gps_roads:
        pts = [list(latlon_to_xz(lat, lon)) for lat, lon in coords]
        out.append({
            "name": name,
            "kind": kind,
            "halfWidth": half_w,
            "points": pts,
        })
    return out


def fetch_osm_miami(bbox: tuple[float, float, float, float]) -> dict:
    """Download real OpenStreetMap buildings and curved roads for Miami via Overpass API.

    Tries multiple public Overpass mirrors, filters out any footprint overlapping
    playable roads, parks, or water, extracts real road centerlines + widths,
    extracts the tallest real Brickell/Downtown/South Beach towers for the
    far-horizon skyline, and caps lots to keep miami-world.json fast on iPhone.
    """
    south, west, north, east = bbox
    query = f"""
    [out:json][timeout:90];
    (
      way["building"]({south},{west},{north},{east});
      way["highway"~"^(trunk|primary|secondary|tertiary|residential)$"]({south},{west},{north},{east});
    );
    out body;
    >;
    out skel qt;
    """
    mirrors = [
        "https://overpass-api.de/api/interpreter",
        "https://overpass.kumi.systems/api/interpreter",
        "https://maps.mail.ru/osm/tools/overpass/api/interpreter",
    ]
    data = urllib.parse.urlencode({"data": query}).encode("utf-8")
    osm = None
    last_err: Exception | None = None
    for url in mirrors:
        try:
            req = urllib.request.Request(
                url, data=data,
                headers={"User-Agent": "VelvetCityMiamiBuilder/2.0"})
            with urllib.request.urlopen(req, timeout=90) as resp:
                osm = json.loads(resp.read().decode("utf-8"))
                break
        except Exception as exc:
            last_err = exc
    if osm is None:
        raise RuntimeError(f"All Overpass mirrors failed: {last_err}")

    nodes = {el["id"]: (el["lat"], el["lon"])
             for el in osm.get("elements", []) if el.get("type") == "node"}

    base = build_curated_miami()
    road_boxes = base["eastWestRoads"]
    ns_roads = base["northSouthRoads"]
    water_boxes = base["waterRects"]
    park_boxes = base["parks"]
    islands = [a for a in base["landAreas"] if a.get("kind") == "island"]

    candidates: list[tuple[float, dict]] = []
    road_candidates: list[tuple[float, dict]] = []
    highway_half_widths = {
        "trunk": 8.6,
        "primary": 7.6,
        "secondary": 6.4,
        "tertiary": 5.4,
        "residential": 4.5,
    }

    for el in osm.get("elements", []):
        if el.get("type") != "way":
            continue
        tags = el.get("tags", {})
        if "highway" in tags and tags["highway"] in highway_half_widths:
            hw = tags["highway"]
            raw_pts = [latlon_to_xz(*nodes[nid]) for nid in el.get("nodes", []) if nid in nodes]
            # Keep points inside the playable world bounds
            pts = [
                p for p in raw_pts
                if WORLD_MIN_X + 16 <= p[0] <= WORLD_MAX_X - 16
                and WORLD_MIN_Z + 16 <= p[1] <= WORLD_MAX_Z - 16
            ]
            if len(pts) >= 2:
                simp = simplify_polyline(pts, tol=1.5)
                total_len = sum(
                    math.hypot(simp[i + 1][0] - simp[i][0], simp[i + 1][1] - simp[i][1])
                    for i in range(len(simp) - 1)
                )
                if total_len >= 18.0:
                    half_w = highway_half_widths[hw]
                    try:
                        lanes = float(str(tags.get("lanes", "")).split(";")[0])
                        if 1 <= lanes <= 8:
                            half_w = max(4.2, min(10.5, lanes * 1.85))
                    except Exception:
                        pass
                    kind = "boulevard" if hw in ("trunk", "primary") else (
                        "arterial" if hw == "secondary" else "street"
                    )
                    priority = total_len * (3.0 if hw in ("trunk", "primary") else 1.5 if hw == "secondary" else 1.0)
                    road_candidates.append((priority, {
                        "name": tags.get("name", hw.title()),
                        "kind": kind,
                        "halfWidth": round(half_w, 2),
                        "points": [[round(p[0], 2), round(p[1], 2)] for p in simp],
                    }))
            continue
        if "building" not in tags:
            continue
        pts = [latlon_to_xz(*nodes[nid]) for nid in el.get("nodes", []) if nid in nodes]
        if len(pts) < 3:
            continue
        xs = [p[0] for p in pts]
        zs = [p[1] for p in pts]
        lx1, lx2 = min(xs), max(xs)
        lz1, lz2 = min(zs), max(zs)
        w, d = lx2 - lx1, lz2 - lz1
        if w < 10.0 or d < 10.0 or w > 160.0 or d > 160.0:
            continue
        if lx1 < WORLD_MIN_X + 24 or lx2 > WORLD_MAX_X - 24:
            continue
        if lz1 < WORLD_MIN_Z + 24 or lz2 > WORLD_MAX_Z - 24:
            continue
        # Keep Velvet Club spawn & forecourt clear
        if lx2 > -36 and lx1 < 36 and lz2 > -42 and lz1 < 32:
            continue
        # Keep all EW & NS roads and parks clear
        if any(lx2 > r["minX"] - 3 and lx1 < r["maxX"] + 3
               and lz2 > r["minZ"] - 3 and lz1 < r["maxZ"] + 3 for r in road_boxes):
            continue
        if any(lx2 > r["x"] - r["halfWidth"] - 3 and lx1 < r["x"] + r["halfWidth"] + 3
               and lz2 > r["minZ"] - 3 and lz1 < r["maxZ"] + 3 for r in ns_roads):
            continue
        if any(lx2 > p["minX"] and lx1 < p["maxX"]
               and lz2 > p["minZ"] and lz1 < p["maxZ"] for p in park_boxes):
            continue
        cx, cz = 0.5 * (lx1 + lx2), 0.5 * (lz1 + lz2)
        on_island = any(i["minX"] <= cx <= i["maxX"] and i["minZ"] <= cz <= i["maxZ"] for i in islands)
        if not on_island and any(wb["minX"] <= cx <= wb["maxX"] and wb["minZ"] <= cz <= wb["maxZ"] for wb in water_boxes):
            continue

        # Parse real OSM height or building:levels
        raw_h = tags.get("height", "").replace("m", "").strip()
        try:
            height = float(raw_h.split()[0])
        except Exception:
            try:
                levels = float(tags.get("building:levels", "3"))
                height = max(10.0, levels * 3.6)
            except Exception:
                height = 20.0
        height = max(10.0, min(220.0, height))

        if cx > 1460:
            style, dist = ("deco" if height < 32 else "downtown"), "southBeach"
        elif cz > 336:
            style, dist = "downtown", "brickell"
        elif cz < -470:
            style, dist = "brick", "wynwood"
        else:
            style, dist = ("downtown" if height >= 28 else "deco"), "downtown"
        score = height * 10.0 + w * d * 0.05
        candidates.append((score, lot(lx1, lx2, lz1, lz2, height, style, dist)))

    # Preserve all curated Downtown/Velvet Strip hero blocks and merge
    # non-overlapping live OSM buildings on top so spawn never turns into
    # an empty desert or leaves venue signs floating.
    def _lot_overlaps(a: dict, b: dict, pad: float = 1.5) -> bool:
        return not (
            a["maxX"] + pad <= b["minX"]
            or a["minX"] - pad >= b["maxX"]
            or a["maxZ"] + pad <= b["minZ"]
            or a["minZ"] - pad >= b["maxZ"]
        )

    candidates.sort(key=lambda pair: pair[0], reverse=True)
    osm_lots = list(base["lots"])
    for _, item in candidates:
        if len(osm_lots) >= 1000:
            break
        if any(_lot_overlaps(item, existing_lot) for existing_lot in osm_lots):
            continue
        osm_lots.append(item)

    # Keep top 280 real curved OSM roads by prominence/length
    road_candidates.sort(key=lambda pair: pair[0], reverse=True)
    if road_candidates:
        base["roadPolylines"] = [item for _, item in road_candidates[:280]]

    # Build far-horizon skyline from the tallest 28 real Miami OSM towers
    tall = sorted(
        [l for l in osm_lots if l["height"] >= 55.0],
        key=lambda l: l["height"],
        reverse=True,
    )[:28]
    if len(tall) >= 12:
        base["skylineTowers"] = [
            {
                "x": round(0.5 * (t["minX"] + t["maxX"]), 1),
                "z": round(0.5 * (t["minZ"] + t["maxZ"]), 1),
                "w": round(min(54.0, max(22.0, t["maxX"] - t["minX"])), 1),
                "d": round(min(54.0, max(22.0, t["maxZ"] - t["minZ"])), 1),
                "h": round(t["height"], 1),
                "tint": "warm" if t["minX"] > 1460 else ("aqua" if i % 2 == 0 else "glass"),
            }
            for i, t in enumerate(tall)
        ]

    base["source"] = "openstreetmap-overpass-miami"
    base["lots"] = osm_lots
    return base


def main() -> None:
    parser = argparse.ArgumentParser(description="Build miami-world.json for Velvet City")
    parser.add_argument(
        "--source",
        choices=("curated", "osm", "enrich-roads", "merge-curated"),
        default="curated",
    )
    parser.add_argument("--out", type=Path, default=OUT_PATH)
    args = parser.parse_args()

    if args.source == "osm":
        # Brickell -> Downtown/Bayfront -> MacArthur/Venetian -> South Beach
        world = fetch_osm_miami((25.758, -80.200, 25.792, -80.125))
    elif args.source == "enrich-roads" and args.out.exists():
        world = json.loads(args.out.read_text(encoding="utf-8"))
        world["roadPolylines"] = curated_miami_road_polylines()
    elif args.source == "merge-curated" and args.out.exists():
        existing = json.loads(args.out.read_text(encoding="utf-8"))
        world = build_curated_miami()
        merged = list(world["lots"])
        for item in existing.get("lots", []):
            if any(
                not (
                    item["maxX"] + 1.5 <= m["minX"]
                    or item["minX"] - 1.5 >= m["maxX"]
                    or item["maxZ"] + 1.5 <= m["minZ"]
                    or item["minZ"] - 1.5 >= m["maxZ"]
                )
                for m in merged
            ):
                continue
            merged.append(item)
        world["lots"] = merged
        if existing.get("skylineTowers"):
            world["skylineTowers"] = existing["skylineTowers"]
        if existing.get("roadPolylines"):
            world["roadPolylines"] = existing["roadPolylines"]
        world["source"] = existing.get("source", "openstreetmap-overpass-miami")
    else:
        world = build_curated_miami()

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_text(json.dumps(world, separators=(",", ":")), encoding="utf-8")
    b = world["bounds"]
    area_km2 = (b["maxX"] - b["minX"]) * (b["maxZ"] - b["minZ"]) / 1_000_000.0
    print(
        f"Wrote {args.out} ({args.out.stat().st_size:,} bytes): "
        f"{b['maxX'] - b['minX']:.0f}m x {b['maxZ'] - b['minZ']:.0f}m ({area_km2:.2f} km^2), "
        f"{len(world['eastWestRoads'])} EW roads, {len(world['northSouthRoads'])} NS avenues, "
        f"{len(world.get('roadPolylines', []))} curved road polylines, "
        f"{len(world['lots'])} building lots, {len(world['skylineTowers'])} skyline towers."
    )


if __name__ == "__main__":
    main()
