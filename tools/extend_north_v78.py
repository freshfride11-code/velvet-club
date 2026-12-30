#!/usr/bin/env python3
"""Stage 0+1: diagonal/polygon infra data + north extension.

Appends to the shipped miami-world.json (never regenerates
from scratch, so OSM lots/towers/pins survive verbatim):
bounds minZ -1300 -> -2420 (160 m chunk grid), Edgewater /
Design District / Little Haiti / Mid-Beach land, roads,
lots, pins, signposts; game-frame road polylines replacing
the GPS-frame set; water/land polygons (bay shoreline,
Little River) and capsule bridge/causeway decks; district
zones consumed by CityMap.district(at:).

Usage: extend_north_v78.py <in.json> <out.json>
Refuses to run twice on an already-extended manifest.
"""
import json
import math
import sys

# Hero Mint placements (pack v78 sceneOps). Lots keep clear
# of these footprints so nothing overlaps the buildings.
HERO_CLEARINGS = [
    (175, -1580, 34),    # Edgewater apartment
    (2010, -1620, 38),   # Mid-Beach luxury hotel
    (-430, -1520, 40),   # Design District shopping mall
    (-215, -1400, 34),   # Design District department store
    (-215, -1620, 34),   # Design District museum
    (-700, -2150, 36),   # Little Haiti library
    (-950, -2150, 34),   # Little Haiti townhouse
    (1620, -2150, 34),   # Mid-Beach villa
    (-20, -1560, 30),    # Edgewater townhouse
]

POLYLINES = [
    # Biscayne Blvd north tilt, downtown dogleg across the
    # river, Brickell Ave south curve: one S-curve spine.
    {"name": "Biscayne Blvd / Brickell Ave", "kind": "boulevard",
     "halfWidth": 7.6,
     "points": [[210, -2280], [190, -2050], [150, -1750],
                [110, -1450], [70, -1160], [60, -700],
                [60, -200], [35, -40], [10, 20],
                [-80, 160], [-110, 330], [-140, 480],
                [-145, 700], [-150, 950],
                [-148, 1150]]},
    {"name": "Coral Way", "kind": "arterial", "halfWidth": 6.8,
     "points": [[-160, 748], [-1060, 748],
                [-1140, 820]]},
    {"name": "MacArthur Causeway I-395", "kind": "causeway",
     "halfWidth": 8.0,
     "points": [[240, 10], [700, 2], [1100, -4],
                [1470, 2], [1740, 10]]},
    {"name": "Venetian Causeway", "kind": "causeway",
     "halfWidth": 7.0,
     "points": [[240, -454], [600, -462], [1060, -470],
                [1470, -462], [1740, -454]]},
    {"name": "Julia Tuttle Causeway I-195", "kind": "causeway",
     "halfWidth": 8.0,
     "points": [[150, -1750], [600, -1762], [1100, -1770],
                [1540, -1758], [1920, -1750]]},
]


def seg_dist(px, pz, ax, az, bx, bz):
    dx, dz = bx - ax, bz - az
    length_sq = dx * dx + dz * dz
    t = 0.0 if length_sq == 0 else max(
        0.0, min(1.0, ((px - ax) * dx + (pz - az) * dz) / length_sq))
    return math.hypot(px - (ax + dx * t), pz - (az + dz * t))


def rect_seg_dist(rect, a, b):
    # Sample the rect boundary + centre; lots are small.
    pts = [(rect[0], rect[2]), (rect[1], rect[2]),
           (rect[0], rect[3]), (rect[1], rect[3]),
           ((rect[0] + rect[1]) / 2, (rect[2] + rect[3]) / 2),
           ((rect[0] + rect[1]) / 2, rect[2]),
           ((rect[0] + rect[1]) / 2, rect[3]),
           (rect[0], (rect[2] + rect[3]) / 2),
           (rect[1], (rect[2] + rect[3]) / 2)]
    return min(seg_dist(px, pz, a[0], a[1], b[0], b[1])
               for px, pz in pts)


def overlaps(a, b, pad=0.0):
    return (a[0] - pad < b[1] and a[1] + pad > b[0]
            and a[2] - pad < b[3] and a[3] + pad > b[2])


def main():
    src, dst = sys.argv[1], sys.argv[2]
    m = json.load(open(src))
    if m["bounds"]["minZ"] <= -2420:
        raise SystemExit("already extended; refusing to re-run")
    assert m["bounds"] == {"minX": -1200.0, "maxX": 2400.0,
                           "minZ": -1300.0, "maxZ": 1300.0,
                           "chunkSize": 160.0}, m["bounds"]

    m["bounds"]["minZ"] = -2420.0

    # Water rects grow north; shoreline/river shape is polygon.
    for w in m["waterRects"]:
        if w["kind"] in ("bay", "ocean") and w["minZ"] == -1300:
            w["minZ"] = -2420
    m["waterPolygons"] = [
        {"name": "Biscayne Bay North Shore", "kind": "bay",
         "points": [[250, -1296], [250, -2420], [120, -2420],
                    [150, -2000], [180, -1750], [205, -1500]]},
        {"name": "Little River", "kind": "river",
         "points": [[-1200, -1978], [-700, -1962],
                    [-200, -1988], [190, -1952], [230, -1938],
                    [190, -1918], [-200, -1932], [-700, -1908],
                    [-1200, -1922]]},
    ]
    m["landPolygons"] = [
        {"name": "Edgewater / Design / Little Haiti",
         "kind": "mainland",
         "points": [[-1196, -1296], [250, -1296], [205, -1500],
                    [180, -1750], [150, -2000], [120, -2420],
                    [-1196, -2420]]},
    ]
    # Capsule decks: walkable/drivable over water cuts.
    m["capsuleAreas"] = [
        {"name": "Biscayne Little River Bridge", "kind": "bridge",
         "ax": 185, "az": -2020, "bx": 158, "bz": -1820,
         "halfWidth": 11},
        {"name": "Biscayne-Brickell Dogleg Bridge",
         "kind": "bridge", "ax": 10, "az": 20,
         "bx": -140, "bz": 480, "halfWidth": 11},
        {"name": "Julia Tuttle Causeway Deck",
         "kind": "causeway", "ax": 240, "az": -1756,
         "bx": 1470, "bz": -1764, "halfWidth": 15},
        {"name": "MacArthur Causeway Deck", "kind": "causeway",
         "ax": 240, "az": 10, "bx": 1470, "bz": 2,
         "halfWidth": 15},
        {"name": "Venetian Causeway Deck", "kind": "causeway",
         "ax": 240, "az": -454, "bx": 1470, "bz": -462,
         "halfWidth": 14},
    ]

    # Land rects: Mid-Beach island + Julia Tuttle deck +
    # Little River bridge decks at each NS crossing.
    m["landAreas"] += [
        {"minX": 1460, "maxX": 2254, "minZ": -2420,
         "maxZ": -1296, "name": "Mid-Beach", "kind": "island"},
        {"minX": 240, "maxX": 1470, "minZ": -1779,
         "maxZ": -1735, "name": "Julia Tuttle Causeway I-195",
         "kind": "causeway"},
    ]
    for x in (-1060, -820, -560, -300):
        m["landAreas"].append(
            {"minX": x - 11, "maxX": x + 11, "minZ": -1995,
             "maxZ": -1905,
             "name": f"Little River Bridge {x}",
             "kind": "bridge"})

    # Roads. Flagship EW stays first (CityMap.boulevard).
    m["eastWestRoads"] += [
        {"minX": -1140, "maxX": 210, "minZ": -1458,
         "maxZ": -1442, "name": "NE 29th St / Edgewater",
         "kind": "avenue"},
        {"minX": -1140, "maxX": 2100, "minZ": -1758,
         "maxZ": -1742,
         "name": "NE 36th St / Julia Tuttle / 41st St",
         "kind": "arterial"},
        {"minX": -1140, "maxX": 180, "minZ": -2058,
         "maxZ": -2042, "name": "NE 54th St / Little Haiti",
         "kind": "avenue"},
        {"minX": 1470, "maxX": 2100, "minZ": -2258,
         "maxZ": -2242, "name": "63rd St / Mid-Beach",
         "kind": "avenue"},
        {"minX": 1470, "maxX": 2100, "minZ": -1458,
         "maxZ": -1442, "name": "29th St / Miami Beach",
         "kind": "avenue"},
    ]
    ns_extend = {"I-95 West Corridor": -2280,
                 "NW 2nd Ave / Wynwood": -2200,
                 "S Miami Ave": -2200,
                 "NE 1st Ave / Brickell W": -2280,
                 "Alton Rd": -2340, "Collins Ave": -2340}
    for road in m["northSouthRoads"]:
        if road["name"] in ns_extend:
            road["minZ"] = ns_extend[road["name"]]
        if road["name"] == "Brickell Ave":
            # South of z 900 the S-curve polyline owns the
            # road; the straight grid segment would fork it.
            road["maxZ"] = 900

    m["roadPolylines"] = POLYLINES

    # Two Wynwood lots sat where the extended NE 1st Ave
    # and I-95 corridors now run; shift them east clear of
    # the road, same size/height/district.
    for lot in m["lots"]:
        if abs(lot["minX"] + 302.73) < 0.01:
            lot["minX"] += 92
            lot["maxX"] += 92
        if abs(lot["minX"] + 1073.95) < 0.01:
            lot["minX"] += 34
            lot["maxX"] += 34

    m["parks"] += [
        {"minX": 192, "maxX": 240, "minZ": -1420,
         "maxZ": -1330, "name": "Margaret Pace Park",
         "kind": "park"},
        {"minX": -500, "maxX": -360, "minZ": -1390,
         "maxZ": -1330, "name": "Design District Plaza",
         "kind": "park"},
        {"minX": -620, "maxX": -480, "minZ": -1890,
         "maxZ": -1820, "name": "Little Haiti Park",
         "kind": "park"},
        {"minX": 1560, "maxX": 1880, "minZ": -1980,
         "maxZ": -1820, "name": "Miami Beach Golf Club",
         "kind": "park"},
    ]
    m["beaches"].append(
        {"minX": 2166, "maxX": 2255, "minZ": -2420,
         "maxZ": -1260, "name": "Mid-Beach Atlantic Sand",
         "kind": "beach"})
    m["promenades"] += [
        {"minX": 2096, "maxX": 2106, "minZ": -2100,
         "maxZ": -1140, "name": "Mid-Beach Boardwalk",
         "kind": "promenade"},
        {"minX": 226, "maxX": 242, "minZ": -1750,
         "maxZ": -1140, "name": "Edgewater Baywalk",
         "kind": "promenade"},
    ]

    m["districtZones"] = [
        {"id": "midBeach", "name": "Mid-Beach", "minX": 1460,
         "maxX": 2400, "minZ": -2420, "maxZ": -1296,
         "priority": 40},
        {"id": "littleHaiti", "name": "Little Haiti",
         "minX": -1200, "maxX": -350, "minZ": -2420,
         "maxZ": -1800, "priority": 40},
        {"id": "designDistrict", "name": "Miami Design District",
         "minX": -700, "maxX": -150, "minZ": -1800,
         "maxZ": -1296, "priority": 40},
        {"id": "edgewater", "name": "Edgewater", "minX": -150,
         "maxX": 260, "minZ": -1800, "maxZ": -1100,
         "priority": 40},
    ]

    m["pins"] += [
        {"id": "edgewater", "name": "Edgewater", "x": 120,
         "z": -1500, "kind": "plaza"},
        {"id": "designDistrict", "name": "Design District",
         "x": -430, "z": -1520, "kind": "plaza"},
        {"id": "littleHaiti", "name": "Little Haiti",
         "x": -700, "z": -2100, "kind": "plaza"},
        {"id": "midBeach", "name": "Mid-Beach", "x": 2010,
         "z": -1620, "kind": "beach"},
        {"id": "juliaTuttle", "name": "Julia Tuttle Causeway",
         "x": 855, "z": -1760, "kind": "plaza"},
    ]
    m["signposts"] += [
        {"x": 96, "z": -1432, "yaw": 0.0, "title": "EDGEWATER"},
        {"x": -316, "z": -1432, "yaw": 0.0,
         "title": "DESIGN DISTRICT"},
        {"x": -316, "z": -2032, "yaw": 0.0,
         "title": "LITTLE HAITI"},
        {"x": 1526, "z": -1732, "yaw": 1.5707963267948966,
         "title": "WELCOME TO MID-BEACH"},
        {"x": 1906, "z": -1732, "yaw": 1.5707963267948966,
         "title": "41ST ST / JULIA TUTTLE"},
        {"x": 226, "z": -1732, "yaw": -1.5707963267948966,
         "title": "JULIA TUTTLE -> MIAMI BEACH"},
        {"x": -170, "z": 760, "yaw": 0.6, "title": "CORAL WAY"},
    ]
    for i, (x, z, h) in enumerate([
            (185, -1450, 130), (160, -1680, 110),
            (-430, -1400, 36), (-650, -1600, 30),
            (-900, -2100, 26), (-500, -2250, 24),
            (1980, -1500, 120), (2050, -1900, 100),
            (1900, -2200, 90), (1600, -1600, 60)]):
        m["skylineTowers"].append(
            {"x": x, "z": z, "w": 30, "d": 30, "h": h,
             "tint": None})

    # Lots for the new districts, clear of roads, water,
    # parks, hero footprints and every existing lot.
    ew = [(r["minX"], r["maxX"], r["minZ"], r["maxZ"])
          for r in m["eastWestRoads"]]
    ns = [(r["x"] - r["halfWidth"], r["x"] + r["halfWidth"],
           r["minZ"], r["maxZ"]) for r in m["northSouthRoads"]]
    parks = [(p["minX"], p["maxX"], p["minZ"], p["maxZ"])
             for p in m["parks"]]
    existing = [(l["minX"], l["maxX"], l["minZ"], l["maxZ"])
                for l in m["lots"]]
    water = [(w["minX"], w["maxX"], w["minZ"], w["maxZ"])
             for w in m["waterRects"]]

    def clear(rect):
        if any(overlaps(rect, r, 5) for r in ew + ns + parks
               + water):
            return False
        if any(overlaps(rect, r, 2) for r in existing):
            return False
        cx, cz = (rect[0] + rect[1]) / 2, (rect[2] + rect[3]) / 2
        if any(math.hypot(cx - hx, cz - hz) < hr + 26
               for hx, hz, hr in HERO_CLEARINGS):
            return False
        # Little River band and bay shoreline wedge.
        if -2005 < cz < -1895 and cx < 260:
            return False
        if 120 < cx < 400 and cz < -1296 and cx > (
                250 - max(0.0, (-1296 - cz)) * 0.12):
            return False
        for poly in POLYLINES:
            pts = poly["points"]
            for a, b in zip(pts, pts[1:]):
                if rect_seg_dist(rect, a, b) < poly["halfWidth"] + 6:
                    return False
        return True

    districts = [
        # district, style, x0, x1, z0, z1, lot w, d, step x, z,
        # height range
        ("edgewater", "downtown", -110, 225, -1720, -1180,
         34, 40, 54, 66, 55, 150),
        ("designDistrict", "deco", -690, -160, -1720, -1330,
         30, 34, 48, 56, 12, 30),
        ("littleHaiti", "brick", -1120, -380, -2350, -1820,
         30, 34, 48, 56, 10, 24),
        ("midBeach", "deco", 1500, 2140, -2350, -1330,
         34, 40, 56, 68, 24, 95),
    ]
    added = 0
    for (name, style, x0, x1, z0, z1, w, d, sx, sz,
         h0, h1) in districts:
        row = 0
        z = z0
        while z + d <= z1:
            col = 0
            x = x0 + (18 if row % 2 else 0)
            while x + w <= x1:
                rect = (x, x + w, z, z + d)
                seed = abs(int(x * 7 + z * 13)) % 97
                if seed % 11 != 0 and clear(rect):
                    height = h0 + (h1 - h0) * (
                        (seed * 37 % 100) / 100.0)
                    if name == "midBeach" and x > 1850:
                        height = min(130, height * 1.35)
                    m["lots"].append({
                        "minX": x, "maxX": x + w, "minZ": z,
                        "maxZ": z + d, "height": round(height, 1),
                        "style": style, "district": name})
                    existing.append(rect)
                    added += 1
                x += sx
                col += 1
            z += sz
            row += 1

    json.dump(m, open(dst, "w"), indent=1)
    print(f"bounds {m['bounds']} lots +{added} "
          f"total {len(m['lots'])} pins {len(m['pins'])} "
          f"polylines {len(m['roadPolylines'])}")


if __name__ == "__main__":
    main()
