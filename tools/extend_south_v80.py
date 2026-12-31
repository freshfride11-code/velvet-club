#!/usr/bin/env python3
"""Stage 3 south extension: Coconut Grove winding roads,
Vizcaya, US-1/South Dixie diagonal, Brickell curve
complete, Rickenbacker Causeway, Virginia Key, Key
Biscayne village/lighthouse/Crandon/Bill Baggs,
beaches/marinas/golf, canals, Fisher Island backdrop,
Coral Gables south/South Miami/Pinecrest/Kendall edge.

Appends to the Stage 2 west manifest (never
regenerates, never shrinks): bounds maxX 2400 -> 2720,
maxZ 1300 -> 3380 (160 m chunk grid). Existing filler
lots under the Brickell curve completion, Vizcaya,
Fisher Island or south hero footprints are removed and
replaced by the new district lots; every other lot
survives.

Usage: extend_south_v80.py <in.json> <out.json>
Refuses to run twice on an already-extended manifest.
"""
import json
import math
import sys

# Hero placements (pack v80 sceneOps). Lots keep clear
# of these footprints. (x, z, clear radius)
HERO_CLEARINGS = [
    (-120, 1420, 54),    # Vizcaya Museum
    (-640, 1560, 54),    # CocoWalk
    (-780, 1470, 42),    # Grove hotel
    (-700, 1420, 38),    # Grove store
    (-560, 1660, 42),    # Dinner Key City Hall
    (-980, 1500, 38),    # Grove apartment
    (-820, 1880, 36),    # Grove villa
    (-1080, 1720, 34),   # Grove townhouse
    (-520, 1430, 42),    # Vizcaya Metrorail station
    (-980, 1820, 42),    # Coconut Grove station
    (-1750, 1980, 44),   # Douglas Road station
    (-2100, 1680, 36),   # Gables south villa
    (-1850, 1500, 38),   # Gables south apartment
    (-2100, 2320, 42),   # South Miami store
    (-2400, 2520, 42),   # South Miami hotel
    (-2850, 2850, 54),   # Kendall mall
    (-2900, 2400, 38),   # Kendall apartment
    (900, 1760, 26),     # Virginia Key beach hut
    (760, 2060, 26),     # Historic Virginia beach hut
    (1660, 2420, 28),    # Crandon beach hut
    (1560, 2380, 38),    # Crandon tennis centre
    (1580, 2680, 50),    # Ritz-Carlton Key Biscayne
    (1580, 2760, 40),    # Village retail
    (1380, 2860, 36),    # Village apartment
    (1620, 2980, 36),    # Village villa
    (1400, 3020, 42),    # Key Biscayne hotel
    (1600, 3260, 32),    # Cape Florida Lighthouse
    (1480, 3180, 28),    # Bill Baggs beach hut
    (1440, 3120, 36),    # No Name Harbor restaurant
    (1720, 1140, 38),    # Fisher Island villa
    (1620, 1140, 36),    # Fisher Island apartment
    (-1150, 2720, 28),   # Matheson Hammock beach hut
    (480, 1620, 26),     # Hobie Island beach hut
]

US1 = [[-215, 1360], [-420, 1480], [-680, 1600],
       [-950, 1740], [-1250, 1880], [-1600, 2020],
       [-1950, 2180], [-2350, 2380], [-2750, 2620],
       [-3150, 2900], [-3400, 3080]]
RICKENBACKER = [[-215, 1360], [60, 1470], [360, 1580],
                [650, 1720], [900, 1900], [1120, 2080],
                [1280, 2280], [1380, 2480], [1450, 2700],
                [1480, 2920], [1520, 3120], [1580, 3280]]
BAYSHORE = [[-40, 1240], [-180, 1360], [-360, 1480],
            [-520, 1620], [-620, 1880], [-850, 2020],
            [-1020, 2280], [-1180, 2580], [-1320, 2920],
            [-1420, 3260]]
MAIN_HWY = [[-950, 1740], [-820, 1680], [-700, 1600],
            [-640, 1500], [-560, 1400], [-420, 1340]]
GRAND_AVE = [[-1080, 1560], [-880, 1580], [-700, 1600],
             [-580, 1610], [-520, 1620]]


def circle(cx, cz, r, n=18):
    pts = [[round(cx + r * math.cos(2 * math.pi * i / n), 1),
            round(cz + r * math.sin(2 * math.pi * i / n), 1)]
           for i in range(n)]
    pts.append(list(pts[0]))
    return pts


def seg_dist(px, pz, a, b):
    dx, dz = b[0] - a[0], b[1] - a[1]
    ls = dx * dx + dz * dz
    t = 0.0 if ls == 0 else max(
        0.0, min(1.0, ((px - a[0]) * dx
                       + (pz - a[1]) * dz) / ls))
    return math.hypot(px - (a[0] + dx * t),
                      pz - (a[1] + dz * t))


def rect_seg_dist(rect, a, b):
    pts = [(rect[0], rect[2]), (rect[1], rect[2]),
           (rect[0], rect[3]), (rect[1], rect[3]),
           ((rect[0] + rect[1]) / 2, (rect[2] + rect[3]) / 2),
           ((rect[0] + rect[1]) / 2, rect[2]),
           ((rect[0] + rect[1]) / 2, rect[3]),
           (rect[0], (rect[2] + rect[3]) / 2),
           (rect[1], (rect[2] + rect[3]) / 2)]
    return min(seg_dist(px, pz, a, b) for px, pz in pts)


def overlaps(a, b, pad=0.0):
    return (a[0] - pad < b[1] and a[1] + pad > b[0]
            and a[2] - pad < b[3] and a[3] + pad > b[2])


def in_poly(x, z, pts):
    inside = False
    j = len(pts) - 1
    for i in range(len(pts)):
        a, b = pts[i], pts[j]
        if (a[1] > z) != (b[1] > z):
            if x < a[0] + (z - a[1]) / (b[1] - a[1]) * (
                    b[0] - a[0]):
                inside = not inside
        j = i
    return inside


def main():
    src, dst = sys.argv[1], sys.argv[2]
    m = json.load(open(src))
    if m["bounds"]["maxZ"] >= 3380:
        raise SystemExit("already extended; refusing")
    assert m["bounds"] == {
        "minX": -3440.0, "maxX": 2400.0,
        "minZ": -2420.0, "maxZ": 1300.0,
        "chunkSize": 160.0}, m["bounds"]

    m["bounds"]["maxX"] = 2720.0
    m["bounds"]["maxZ"] = 3380.0

    # --- Water rects extend south/east -----------------
    for w in m["waterRects"]:
        if w["name"] == "Biscayne Bay":
            w["maxZ"] = 3380
        elif w["name"] == "Atlantic Ocean":
            w["maxX"] = 2720
            w["maxZ"] = 3380
        elif w["name"] == "Government Cut":
            w["maxX"] = 2720
    m["waterRects"].append({
        "minX": 1460, "maxX": 2720, "minZ": 1300,
        "maxZ": 3380, "name": "South Atlantic / Bear Cut",
        "kind": "ocean"})

    # --- Land polygons ---------------------------------
    shore = [[250, 1296], [80, 1420], [-160, 1520],
             [-340, 1620], [-500, 1760], [-680, 1950],
             [-860, 2180], [-1020, 2450], [-1160, 2750],
             [-1280, 3050], [-1380, 3376]]
    m["landPolygons"] += [
        {"name": "South Mainland / Grove / Gables",
         "kind": "mainland",
         "points": [[-3436, 1296]] + shore
         + [[-3436, 3376]]},
        {"name": "Hobie Island", "kind": "island",
         "points": [[340, 1540], [560, 1560],
                    [620, 1640], [520, 1720],
                    [360, 1700], [300, 1600]]},
        {"name": "Virginia Key", "kind": "island",
         "points": [[620, 1680], [900, 1700],
                    [1150, 1820], [1240, 2000],
                    [1100, 2160], [820, 2180],
                    [640, 2050], [580, 1860]]},
        {"name": "Key Biscayne", "kind": "island",
         "points": [[1240, 2240], [1500, 2200],
                    [1720, 2320], [1800, 2580],
                    [1780, 2900], [1700, 3180],
                    [1580, 3370], [1420, 3340],
                    [1300, 3100], [1240, 2800],
                    [1220, 2500]]},
        {"name": "Fisher Island", "kind": "island",
         "points": [[1500, 1040], [1780, 1020],
                    [1960, 1100], [1940, 1240],
                    [1680, 1280], [1500, 1200]]},
    ]

    # --- Water polygons: south bay + canals ------------
    # Coral Gables Waterway continues from its west
    # reach to the bay south of Coconut Grove.
    for poly in m["waterPolygons"]:
        if poly["name"] == "Coral Gables Waterway":
            poly["points"] = [
                [-2620, 1142], [-2300, 1177],
                [-2000, 1207], [-1700, 1237],
                [-1400, 1278], [-1200, 1440],
                [-1050, 1610], [-900, 1810],
                [-720, 1990], [-580, 2130],
                [-660, 2180], [-800, 2050],
                [-980, 1870], [-1130, 1670],
                [-1280, 1490], [-1400, 1310],
                [-1700, 1273],
                [-2000, 1243], [-2300, 1213],
                [-2620, 1178]]
    m["waterPolygons"] += [
        # Bay west of the old bay rect, along the
        # curving Grove / Old Cutler shore.
        {"name": "South Biscayne Bay", "kind": "bay",
         "points": shore + [[250, 3376]]},
        {"name": "Snapper Creek Canal", "kind": "river",
         "points": [[-3436, 2310], [-2600, 2370],
                    [-1900, 2450], [-1300, 2570],
                    [-1040, 2710], [-1080, 2760],
                    [-1330, 2620], [-1920, 2500],
                    [-2620, 2420], [-3436, 2360]]},
        {"name": "Coral Gables Canal", "kind": "river",
         "points": [[-2580, 1738], [-1600, 1738],
                    [-1600, 1762], [-2580, 1762]]},
        {"name": "Dinner Key Basin", "kind": "bay",
         "points": [[-460, 1580], [-340, 1600],
                    [-340, 1740], [-460, 1780],
                    [-500, 1680]]},
        {"name": "Virginia Key Marina Basin",
         "kind": "bay",
         "points": [[600, 1840], [700, 1860],
                    [690, 1960], [590, 1940]]},
        {"name": "Crandon Marina Basin", "kind": "bay",
         "points": [[1240, 2320], [1360, 2340],
                    [1350, 2460], [1250, 2440]]},
        {"name": "Key Biscayne Harbor Canal",
         "kind": "river",
         "points": [[1320, 2520], [1420, 2560],
                    [1400, 2680], [1310, 2660]]},
    ]

    # --- Capsule decks: causeway + canal bridges -------
    caps = []

    def cap(name, ax, az, bx, bz, hw=11):
        caps.append({"name": name, "kind": "bridge",
                     "ax": ax, "az": az, "bx": bx,
                     "bz": bz, "halfWidth": hw})

    # Rickenbacker / Crandon deck over bay, Bear Cut
    # and the marina/harbor canal cuts.
    for i, (a, b) in enumerate(
            zip(RICKENBACKER, RICKENBACKER[1:])):
        caps.append({
            "name": f"Rickenbacker Deck {i + 1}",
            "kind": "causeway", "ax": a[0], "az": a[1],
            "bx": b[0], "bz": b[1], "halfWidth": 13})
    # US-1 over Gables Waterway + Snapper Creek.
    cap("US-1 Gables Waterway Bridge",
        -900, 1710, -1100, 1820, hw=13)
    cap("US-1 Snapper Creek Bridge",
        -2350, 2380, -2700, 2600, hw=13)
    # Bayshore / Grove lanes over the waterway.
    cap("Bayshore Waterway Bridge",
        -640, 1890, -840, 2010, hw=12)
    cap("Avocado Ave Waterway Bridge",
        -900, 1900, -790, 1790, hw=11)
    cap("Grand Ave Waterway Bridge",
        -1140, 1550, -980, 1575, hw=11)
    # NS avenues over the Gables Waterway.
    for x, cz in [(-1450, 1325), (-1900, 1225),
                  (-2300, 1195), (-2580, 1160)]:
        cap(f"Gables Waterway Bridge S {x}",
            x, cz - 55, x, cz + 55)
    # NS avenues over Coral Gables Canal (z 1750).
    for x in (-1900, -2300, -2450, -2580):
        cap(f"Gables Canal Bridge {x}", x, 1715, x, 1785)
    # NS avenues over Snapper Creek.
    for x, cz in [(-1450, 2545), (-1900, 2475),
                  (-2300, 2425), (-2580, 2395),
                  (-3050, 2355), (-3300, 2335)]:
        cap(f"Snapper Creek Bridge {x}",
            x, cz - 55, x, cz + 55)
    # EW roads over the waterway / creek diagonals.
    cap("Bird Rd Waterway Bridge", -950, 1620, -780, 1620)
    cap("Sunset Dr Snapper Bridge", -1420, 2450, -1280, 2450)
    cap("Old Cutler Snapper Bridge",
        -1180, 2580, -1320, 2920, hw=12)
    m["capsuleAreas"] += caps

    # --- Grid roads south ------------------------------
    m["eastWestRoads"] += [
        {"minX": -2580, "maxX": -300, "minZ": 1312,
         "maxZ": 1328, "name": "SW 32nd St",
         "kind": "avenue"},
        {"minX": -3400, "maxX": -700, "minZ": 1612,
         "maxZ": 1628, "name": "Bird Rd / SW 40th St",
         "kind": "arterial"},
        {"minX": -3400, "maxX": -1000, "minZ": 2042,
         "maxZ": 2058, "name": "Miller Dr / SW 56th St",
         "kind": "avenue"},
        {"minX": -3400, "maxX": -900, "minZ": 2442,
         "maxZ": 2458, "name": "Sunset Dr / SW 72nd St",
         "kind": "arterial"},
        {"minX": -3400, "maxX": -1200, "minZ": 2892,
         "maxZ": 2908, "name": "Kendall Dr / SW 88th St",
         "kind": "arterial"},
        {"minX": 700, "maxX": 1150, "minZ": 1892,
         "maxZ": 1908, "name": "Arthur Lamb Jr Rd",
         "kind": "local"},
        {"minX": 1320, "maxX": 1680, "minZ": 2612,
         "maxZ": 2628, "name": "Harbor Dr",
         "kind": "local"},
        {"minX": 1300, "maxX": 1700, "minZ": 2812,
         "maxZ": 2828, "name": "Village Green Way",
         "kind": "local"},
    ]
    # Extend existing avenues south (never shorten).
    extend_ns = {
        "I-95 West Corridor": 1750,
        "NW/SW 17th Ave": 1900,
        "NW/SW 27th Ave": 2300,
        "NW/SW 37th Ave / Douglas Rd": 2400,
        "LeJeune Rd / NW 42nd Ave": 2600,
        "Ponce de Leon Blvd": 2100,
        "SW 57th Ave": 3000,
        "SW 67th Ave": 3000,
    }
    for road in m["northSouthRoads"]:
        if road["name"] in extend_ns:
            road["maxZ"] = max(road["maxZ"],
                               extend_ns[road["name"]])

    # --- Diagonal polylines ----------------------------
    # Brickell curve completes: Brickell Ave bends SW
    # to the SE 26th Rd junction with Rickenbacker
    # (SE) and South Dixie / US-1 (SW).
    for poly in m["roadPolylines"]:
        if poly["name"] == "Biscayne Blvd / Brickell Ave":
            poly["points"] = poly["points"] + [
                [-165, 1250], [-215, 1360]]
    south_polys = [
        {"name": "Rickenbacker Causeway / Crandon Blvd",
         "kind": "causeway", "halfWidth": 8.0,
         "points": RICKENBACKER},
        {"name": "US-1 / South Dixie Hwy",
         "kind": "arterial", "halfWidth": 7.6,
         "points": US1},
        {"name": "South Bayshore Dr / Old Cutler Rd",
         "kind": "arterial", "halfWidth": 6.8,
         "points": BAYSHORE},
        {"name": "Main Highway", "kind": "arterial",
         "halfWidth": 6.4, "points": MAIN_HWY},
        {"name": "Grand Ave", "kind": "arterial",
         "halfWidth": 6.4, "points": GRAND_AVE},
        # Coconut Grove winding canopy streets.
        {"name": "Tigertail Ave", "kind": "local",
         "halfWidth": 5.5,
         "points": [[-1080, 1420], [-920, 1460],
                    [-800, 1520], [-700, 1600],
                    [-620, 1700], [-560, 1820]]},
        {"name": "Avocado Ave", "kind": "local",
         "halfWidth": 5.5,
         "points": [[-900, 1900], [-820, 1820],
                    [-760, 1720], [-700, 1600]]},
        {"name": "Mary St", "kind": "local",
         "halfWidth": 5.5,
         "points": [[-760, 1460], [-680, 1490],
                    [-600, 1520], [-540, 1600]]},
        {"name": "Shipping Ave", "kind": "local",
         "halfWidth": 5.5,
         "points": [[-880, 1760], [-780, 1760],
                    [-680, 1800], [-620, 1880]]},
        {"name": "Grove Circle", "kind": "local",
         "halfWidth": 5.5,
         "points": circle(-760, 1680, 34)},
        # Virginia Key loop + Key Biscayne locals.
        {"name": "Virginia Key Loop", "kind": "local",
         "halfWidth": 5.8,
         "points": [[650, 1720], [850, 1780],
                    [1050, 1900], [1000, 2050],
                    [800, 2080], [720, 1950],
                    [700, 1800], [650, 1720]]},
        {"name": "Ocean Lane", "kind": "local",
         "halfWidth": 5.5,
         "points": [[1450, 2700], [1580, 2720],
                    [1660, 2820], [1620, 2960],
                    [1520, 3060]]},
        {"name": "Mashta Dr", "kind": "local",
         "halfWidth": 5.5,
         "points": [[1450, 2700], [1360, 2820],
                    [1340, 2980], [1420, 3120]]},
        {"name": "Village Green Circle", "kind": "local",
         "halfWidth": 5.5,
         "points": circle(1520, 2820, 36)},
        {"name": "Fisher Island Loop", "kind": "local",
         "halfWidth": 5.5,
         "points": [[1580, 1120], [1750, 1080],
                    [1900, 1140], [1880, 1220],
                    [1700, 1250], [1580, 1200],
                    [1580, 1120]]},
    ]
    # Eligible-traffic diagonals first: insert after
    # the MIA Terminal Loop, before local circles, so
    # the polyline follower reaches the south roads.
    idx = next(i for i, p in enumerate(m["roadPolylines"])
               if p["name"] == "MIA Terminal Loop")
    m["roadPolylines"][idx + 1:idx + 1] = south_polys

    # --- Parks / beaches / promenades ------------------
    m["parks"] += [
        {"minX": -240, "maxX": 80, "minZ": 1320,
         "maxZ": 1480, "name": "Vizcaya Gardens",
         "kind": "park"},
        {"minX": -620, "maxX": -460, "minZ": 1500,
         "maxZ": 1620, "name": "Peacock Park",
         "kind": "park"},
        {"minX": -720, "maxX": -560, "minZ": 1780,
         "maxZ": 1940, "name": "Kennedy Park",
         "kind": "park"},
        {"minX": -980, "maxX": -820, "minZ": 1820,
         "maxZ": 1980, "name": "Grove Canopy Park",
         "kind": "park"},
        {"minX": -1500, "maxX": -1280, "minZ": 2920,
         "maxZ": 3120, "name": "Fairchild Gardens",
         "kind": "park"},
        {"minX": -1380, "maxX": -1080, "minZ": 2560,
         "maxZ": 2860, "name": "Matheson Hammock Park",
         "kind": "park"},
        {"minX": 700, "maxX": 1180, "minZ": 1760,
         "maxZ": 2140, "name": "Virginia Key Park",
         "kind": "park"},
        {"minX": 1500, "maxX": 1760, "minZ": 2240,
         "maxZ": 2560, "name": "Crandon Park",
         "kind": "park"},
        {"minX": 1240, "maxX": 1420, "minZ": 2280,
         "maxZ": 2620, "name": "Crandon Golf",
         "kind": "park"},
        {"minX": 1500, "maxX": 1640, "minZ": 2740,
         "maxZ": 2900, "name": "Village Green",
         "kind": "park"},
        {"minX": 1320, "maxX": 1680, "minZ": 3020,
         "maxZ": 3360, "name": "Bill Baggs State Park",
         "kind": "park"},
        {"minX": -2400, "maxX": -2200, "minZ": 2100,
         "maxZ": 2260, "name": "South Miami Park",
         "kind": "park"},
        {"minX": -3250, "maxX": -3050, "minZ": 1700,
         "maxZ": 1900, "name": "Kendall Park",
         "kind": "park"},
    ]
    m["beaches"] += [
        {"minX": 360, "maxX": 600, "minZ": 1580,
         "maxZ": 1700, "name": "Hobie Island Beach",
         "kind": "beach"},
        {"minX": 760, "maxX": 1120, "minZ": 1700,
         "maxZ": 1820, "name": "Virginia Key North Point",
         "kind": "beach"},
        {"minX": 640, "maxX": 900, "minZ": 1980,
         "maxZ": 2140,
         "name": "Historic Virginia Key Beach",
         "kind": "beach"},
        {"minX": 1620, "maxX": 1790, "minZ": 2280,
         "maxZ": 2620, "name": "Crandon Park Beach",
         "kind": "beach"},
        {"minX": 1640, "maxX": 1780, "minZ": 2620,
         "maxZ": 3000, "name": "Key Biscayne Beach",
         "kind": "beach"},
        {"minX": 1520, "maxX": 1720, "minZ": 3060,
         "maxZ": 3360, "name": "Bill Baggs Beach",
         "kind": "beach"},
        {"minX": -1240, "maxX": -1020, "minZ": 2620,
         "maxZ": 2820, "name": "Matheson Hammock Beach",
         "kind": "beach"},
        {"minX": 1780, "maxX": 1940, "minZ": 1060,
         "maxZ": 1240, "name": "Fisher Island Beach",
         "kind": "beach"},
    ]
    m["promenades"] += [
        {"minX": -560, "maxX": -420, "minZ": 1600,
         "maxZ": 1780, "name": "Dinner Key Marina",
         "kind": "promenade"},
        {"minX": 1280, "maxX": 1400, "minZ": 2320,
         "maxZ": 2480, "name": "Crandon Marina",
         "kind": "promenade"},
        {"minX": 1380, "maxX": 1520, "minZ": 3060,
         "maxZ": 3200, "name": "No Name Harbor",
         "kind": "promenade"},
        {"minX": -300, "maxX": 60, "minZ": 1480,
         "maxZ": 1520, "name": "Vizcaya Barge Terrace",
         "kind": "promenade"},
    ]

    # --- District zones --------------------------------
    m["districtZones"] += [
        {"id": "vizcaya", "name": "Vizcaya",
         "minX": -350, "maxX": 250, "minZ": 1296,
         "maxZ": 1520, "priority": 55},
        {"id": "virginiaKey", "name": "Virginia Key",
         "minX": 560, "maxX": 1280, "minZ": 1600,
         "maxZ": 2200, "priority": 55},
        {"id": "keyBiscayne", "name": "Key Biscayne",
         "minX": 1180, "maxX": 1850, "minZ": 2180,
         "maxZ": 3380, "priority": 55},
        {"id": "fisherIsland", "name": "Fisher Island",
         "minX": 1460, "maxX": 2000, "minZ": 1000,
         "maxZ": 1300, "priority": 50},
        {"id": "coconutGrove", "name": "Coconut Grove",
         "minX": -1250, "maxX": -300, "minZ": 1296,
         "maxZ": 2100, "priority": 50},
        {"id": "coralGables", "name": "Coral Gables",
         "minX": -2620, "maxX": -1250, "minZ": 1300,
         "maxZ": 2150, "priority": 45},
        {"id": "southMiami", "name": "South Miami",
         "minX": -2620, "maxX": -1000, "minZ": 2150,
         "maxZ": 3380, "priority": 45},
        {"id": "pinecrest", "name": "Pinecrest",
         "minX": -1800, "maxX": -700, "minZ": 2100,
         "maxZ": 3380, "priority": 40},
        {"id": "kendall", "name": "Kendall",
         "minX": -3440, "maxX": -2620, "minZ": 1300,
         "maxZ": 3380, "priority": 35},
        {"id": "brickell", "name": "Brickell",
         "minX": -350, "maxX": 250, "minZ": 1100,
         "maxZ": 1296, "priority": 30},
    ]

    m["pins"] += [
        {"id": "vizcaya", "name": "Vizcaya Museum",
         "x": -120, "z": 1420, "kind": "plaza"},
        {"id": "coconutGrove", "name": "Coconut Grove",
         "x": -640, "z": 1560, "kind": "plaza"},
        {"id": "dinnerKey", "name": "Dinner Key Marina",
         "x": -480, "z": 1680, "kind": "plaza"},
        {"id": "us1", "name": "US-1 South Dixie",
         "x": -950, "z": 1740, "kind": "plaza"},
        {"id": "rickenbacker",
         "name": "Rickenbacker Causeway",
         "x": 360, "z": 1580, "kind": "plaza"},
        {"id": "hobieIsland", "name": "Hobie Island Beach",
         "x": 480, "z": 1620, "kind": "beach"},
        {"id": "virginiaKey", "name": "Virginia Key",
         "x": 900, "z": 1900, "kind": "beach"},
        {"id": "crandonPark", "name": "Crandon Park",
         "x": 1600, "z": 2420, "kind": "beach"},
        {"id": "keyBiscayne", "name": "Key Biscayne Village",
         "x": 1500, "z": 2820, "kind": "plaza"},
        {"id": "billBaggs", "name": "Bill Baggs State Park",
         "x": 1500, "z": 3180, "kind": "beach"},
        {"id": "lighthouse", "name": "Cape Florida Lighthouse",
         "x": 1600, "z": 3260, "kind": "plaza"},
        {"id": "southMiami", "name": "South Miami",
         "x": -2100, "z": 2320, "kind": "plaza"},
        {"id": "mathesonHammock",
         "name": "Matheson Hammock",
         "x": -1150, "z": 2720, "kind": "beach"},
        {"id": "kendall", "name": "Kendall",
         "x": -2850, "z": 2850, "kind": "plaza"},
        {"id": "crandonGolf", "name": "Crandon Golf",
         "x": 1330, "z": 2450, "kind": "plaza"},
    ]
    m["signposts"] += [
        {"x": -215, "z": 1320, "yaw": 0.6,
         "title": "RICKENBACKER CSWY"},
        {"x": -300, "z": 1420, "yaw": 0.8,
         "title": "US-1 SOUTH DIXIE"},
        {"x": -260, "z": 1330, "yaw": 0.0,
         "title": "VIZCAYA"},
        {"x": -640, "z": 1510, "yaw": 0.0,
         "title": "COCOWALK"},
        {"x": -700, "z": 1650, "yaw": 0.7853981633974483,
         "title": "COCONUT GROVE"},
        {"x": -520, "z": 1580, "yaw": 0.0,
         "title": "DINNER KEY MARINA"},
        {"x": -950, "z": 1690, "yaw": 0.8,
         "title": "SOUTH DIXIE HWY"},
        {"x": 360, "z": 1530, "yaw": 0.6,
         "title": "HOBIE ISLAND"},
        {"x": 650, "z": 1670, "yaw": 0.6,
         "title": "VIRGINIA KEY"},
        {"x": 1120, "z": 2030, "yaw": 0.6,
         "title": "BEAR CUT BRIDGE"},
        {"x": 1380, "z": 2430, "yaw": 1.5707963267948966,
         "title": "CRANDON PARK"},
        {"x": 1450, "z": 2650, "yaw": 1.5707963267948966,
         "title": "KEY BISCAYNE"},
        {"x": 1520, "z": 2770, "yaw": 0.0,
         "title": "VILLAGE GREEN"},
        {"x": 1520, "z": 3070, "yaw": 1.5707963267948966,
         "title": "BILL BAGGS PARK"},
        {"x": 1600, "z": 3210, "yaw": 0.0,
         "title": "CAPE FLORIDA LIGHTHOUSE"},
        {"x": 1720, "z": 1090, "yaw": 0.0,
         "title": "FISHER ISLAND"},
        {"x": -2100, "z": 2270, "yaw": 0.0,
         "title": "SOUTH MIAMI"},
        {"x": -1150, "z": 2670, "yaw": 0.0,
         "title": "MATHESON HAMMOCK"},
        {"x": -2850, "z": 2800, "yaw": 0.0,
         "title": "KENDALL"},
        {"x": -1850, "z": 1450, "yaw": 0.0,
         "title": "CORAL GABLES SOUTH"},
        {"x": -620, "z": 1830, "yaw": 0.4,
         "title": "S BAYSHORE DR"},
        {"x": -820, "z": 1630, "yaw": 0.7853981633974483,
         "title": "MAIN HIGHWAY"},
    ]
    for x, z, h in [(-640, 1500, 36), (-900, 1560, 30),
                    (1580, 2620, 44), (1400, 2960, 34),
                    (-2100, 2260, 32), (-3050, 2690, 28),
                    (1720, 1080, 30)]:
        m["skylineTowers"].append(
            {"x": x, "z": z, "w": 30, "d": 30, "h": h,
             "tint": None})

    # --- Remove filler lots on new roads / heroes ------
    water_polys = m["waterPolygons"]
    ew = [(r["minX"], r["maxX"], r["minZ"], r["maxZ"])
          for r in m["eastWestRoads"]]
    ns = [(r["x"] - r["halfWidth"], r["x"] + r["halfWidth"],
           r["minZ"], r["maxZ"])
          for r in m["northSouthRoads"]]
    parks = [(p["minX"], p["maxX"], p["minZ"], p["maxZ"])
             for p in m["parks"]]
    kept, removed = [], 0
    for lot in m["lots"]:
        cx = (lot["minX"] + lot["maxX"]) / 2
        cz = (lot["minZ"] + lot["maxZ"]) / 2
        drop = False
        if cz > 1050 or (cx > 1450 and cz > 900):
            if any(math.hypot(cx - hx, cz - hz) < hr + 16
                   for hx, hz, hr in HERO_CLEARINGS):
                drop = True
            rect = (lot["minX"], lot["maxX"],
                    lot["minZ"], lot["maxZ"])
            if any(overlaps(rect, r, 2) for r in ew + ns):
                drop = True
            if any(overlaps(rect, p, -2) for p in parks):
                drop = True
            for poly in south_polys:
                pts = poly["points"]
                if any(seg_dist(cx, cz, a, b)
                       < poly["halfWidth"] + 24
                       for a, b in zip(pts, pts[1:])):
                    drop = True
            if any(in_poly(cx, cz, p["points"])
                   for p in water_polys):
                drop = True
        if drop:
            removed += 1
        else:
            kept.append(lot)
    m["lots"] = kept

    # --- New district lots -----------------------------
    proms = [(p["minX"], p["maxX"], p["minZ"], p["maxZ"])
             for p in m["promenades"]]
    beaches = [(p["minX"], p["maxX"], p["minZ"], p["maxZ"])
               for p in m["beaches"]]
    water = [(w["minX"], w["maxX"], w["minZ"], w["maxZ"])
             for w in m["waterRects"]]
    existing = [(l["minX"], l["maxX"], l["minZ"],
                 l["maxZ"]) for l in m["lots"]]
    land_polys = m["landPolygons"]

    def on_land(x, z):
        # Mirror CityMap: bridge capsules and land
        # polygons/areas are dry; water polygons cut.
        for c in m["capsuleAreas"]:
            if seg_dist(x, z, (c["ax"], c["az"]),
                        (c["bx"], c["bz"])) <= c["halfWidth"]:
                return True
        if any(in_poly(x, z, p["points"])
               for p in water_polys):
            return False
        for a in m["landAreas"]:
            if a["minX"] <= x <= a["maxX"] and \
                    a["minZ"] <= z <= a["maxZ"]:
                return True
        return any(in_poly(x, z, p["points"])
                   for p in land_polys)

    def clear(rect, poly_pad=14):
        if any(overlaps(rect, r, 5)
               for r in ew + ns + parks + proms
               + beaches):
            return False
        if any(overlaps(rect, r, 2) for r in existing):
            return False
        cx, cz = (rect[0] + rect[1]) / 2, \
            (rect[2] + rect[3]) / 2
        if any(math.hypot(cx - hx, cz - hz) < hr + 24
               for hx, hz, hr in HERO_CLEARINGS):
            return False
        corners = [(rect[0], rect[2]), (rect[1], rect[2]),
                   (rect[0], rect[3]), (rect[1], rect[3]),
                   (cx, cz)]
        if not all(on_land(px, pz) for px, pz in corners):
            return False
        for poly in m["roadPolylines"]:
            pts = poly["points"]
            for a, b in zip(pts, pts[1:]):
                if rect_seg_dist(rect, a, b) < \
                        poly["halfWidth"] + poly_pad:
                    return False
        return True

    # name, style, x0, x1, z0, z1, w, d, stepx, stepz,
    # h0, h1, yaws (rotated lots in winding districts)
    districts = [
        ("brickell", "downtown", -320, 160, 1320, 1500,
         30, 34, 52, 60, 40, 110, [0]),
        ("coconutGrove", "deco", -1240, -360, 1340, 2080,
         28, 32, 58, 66, 10, 30,
         [0, 0.4, -0.4, 0.7853981633974483]),
        ("coralGables", "deco", -2580, -1280, 1340, 2120,
         30, 34, 62, 72, 10, 30, [0]),
        ("southMiami", "brick", -2580, -1080, 2180, 2920,
         30, 34, 68, 80, 10, 32, [0]),
        ("pinecrest", "deco", -1760, -760, 2460, 3340,
         30, 34, 78, 92, 10, 24, [0, 0.4, -0.4]),
        ("kendall", "deco", -3400, -2660, 1340, 3340,
         32, 36, 84, 98, 10, 28, [0]),
        ("keyBiscayne", "deco", 1270, 1740, 2320, 3060,
         28, 32, 46, 52, 10, 34,
         [0, 0.4, -0.4, 1.5707963267948966]),
        ("fisherIsland", "deco", 1520, 1920, 1060, 1260,
         28, 32, 56, 62, 12, 36, [0, 0.4]),
    ]
    added = 0
    for (name, style, x0, x1, z0, z1, w, d, sx, sz,
         h0, h1, yaws) in districts:
        row = 0
        z = z0
        while z + d <= z1:
            x = x0 + (18 if row % 2 else 0)
            while x + w <= x1:
                rect = (x, x + w, z, z + d)
                seed = abs(int(x * 7 + z * 13)) % 97
                pad = 8 if name in ("keyBiscayne", "fisherIsland") else 10 if name == "coconutGrove" else 14
                if seed % 11 != 0 and clear(rect, poly_pad=pad):
                    height = h0 + (h1 - h0) * (
                        (seed * 37 % 100) / 100.0)
                    lot = {
                        "minX": x, "maxX": x + w,
                        "minZ": z, "maxZ": z + d,
                        "height": round(height, 1),
                        "style": style, "district": name}
                    yaw = yaws[seed % len(yaws)]
                    if yaw:
                        lot["yaw"] = yaw
                    m["lots"].append(lot)
                    existing.append(rect)
                    added += 1
                x += sx
            z += sz
            row += 1

    json.dump(m, open(dst, "w"), indent=1)
    print(f"bounds {m['bounds']} lots -{removed} "
          f"+{added} total {len(m['lots'])} "
          f"pins {len(m['pins'])} "
          f"polylines {len(m['roadPolylines'])} "
          f"zones {len(m['districtZones'])}")


if __name__ == "__main__":
    main()
