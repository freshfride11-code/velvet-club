#!/usr/bin/env python3
"""Stage 2 west extension: Little Havana, Marlins Park,
Miami River bend + canal cuts, Coral Way diagonal full,
The Roads 45-degree grid, Coral Gables edge diagonals and
circles, SR-836, MIA satellite (terminal/tower/runways
incl. diagonal 12/30), Overtown/Civic Center.

Appends to the Stage 0+1 north manifest (never
regenerates, never shrinks): bounds minX -1200 -> -3440
(160 m chunk grid). Existing filler lots that sat on the
new Coral Way / SR-836 diagonals, inside The Roads patch
or under west hero footprints are removed and replaced
by the new district lots; every other lot survives.

Usage: extend_west_v79.py <in.json> <out.json>
Refuses to run twice on an already-extended manifest.
"""
import json
import math
import sys

# Hero placements (pack v79 sceneOps). Lots keep clear
# of these footprints. (x, z, clear radius)
HERO_CLEARINGS = [
    (-1720, -80, 98),    # Marlins stadium
    (-3050, -540, 82),   # MIA terminal
    (-2920, -540, 20),   # MIA control tower (shape)
    (-2880, -500, 32),   # plane at gate
    (-2880, -640, 32),   # plane at gate
    (-2700, -360, 40),   # MIA hotel
    (-2700, -700, 42),   # MIA rental car centre
    (-3250, -200, 44),   # MIA cargo south
    (-3050, -1550, 46),  # MIA cargo north
    (-2820, -1550, 40),  # MIA cargo north 2
    (-2500, -470, 42),   # Miami Intermodal Center
    (-1320, -380, 50),   # Civic hospital
    (-1320, -130, 44),   # Civic clinic
    (-1220, -520, 38),   # Civic metrorail station
    (-1250, 60, 42),     # Civic school
    (-880, -140, 40),    # Lyric Theatre, Overtown
    (-900, -340, 40),    # Historic Overtown station
    (-740, -60, 38),     # Overtown apartment
    (-1750, 430, 36),    # Calle Ocho store
    (-1950, 430, 36),    # Tower Theater
    (-2350, 430, 36),    # Versailles restaurant
    (-1550, 430, 38),    # Little Havana hotel
    (-1750, 620, 38),    # Little Havana apartment
    (-1980, 620, 34),    # Little Havana townhouse
    (-2150, 640, 36),    # Little Havana villa
    (-2250, 820, 42),    # Miracle Mile shopping
    (-2050, 820, 38),    # Miracle Mile department store
    (-1850, 820, 38),    # Coral Gables hotel
    (-2520, 820, 38),    # Coral Gables City Hall
    (-2380, 1120, 42),   # Biltmore hotel
    (-2050, 1020, 36),   # Gables villa
    (-1850, 1080, 34),   # Gables townhouse
    (-1750, 960, 38),    # Gables apartment
    (-2100, -820, 44),   # Allapattah shopping
    (-1680, -820, 40),   # Allapattah department store
    (-1960, -760, 32),   # Allapattah gas station
    (-2300, -1520, 44),  # Allapattah school
    (-1680, -1520, 44),  # Allapattah university
    (-2100, -2150, 40),  # Hialeah edge library
    (-3000, 430, 36),    # Flagami store
    (-2820, 430, 34),    # Flagami restaurant
    (-3000, 640, 40),    # Flagami apartment
    (-3220, 640, 34),    # Flagami townhouse
    (-2820, 860, 36),    # Flagami villa
    (-3220, 180, 40),    # Flagami hotel
]

CORAL_WAY = [[-148, 700], [-300, 748], [-560, 830],
             [-900, 875], [-1250, 895], [-1700, 905],
             [-2100, 900], [-2450, 895], [-2580, 890]]
SR836 = [[-2580, -520], [-2300, -575], [-1900, -610],
         [-1500, -625], [-1060, -640], [-820, -560],
         [-650, -430], [-560, -300]]
GRANADA = [[-2580, 760], [-2300, 980], [-2050, 1180],
           [-1900, 1296]]
AIRPORT_LOOP = [[-2580, -520], [-2750, -500],
                [-2920, -430], [-3050, -430],
                [-3120, -540], [-3050, -650],
                [-2900, -660], [-2750, -600],
                [-2580, -560]]


def circle(cx, cz, r, n=18):
    pts = [[round(cx + r * math.cos(2 * math.pi * i / n), 1),
            round(cz + r * math.sin(2 * math.pi * i / n), 1)]
           for i in range(n)]
    pts.append(list(pts[0]))
    return pts


def roads_diagonals():
    """The Roads: 45-degree grid clipped to its patch."""
    x0, x1, z0, z1 = -1020, -380, 800, 1160
    polys = []
    # NW-SE roads: x - z = c
    for i, c in enumerate(range(-1990, -1319, 155)):
        pts = []
        for x, z in [(x0, x0 - c), (x1, x1 - c),
                     (z0 + c, z0), (z1 + c, z1)]:
            if x0 - 1 <= x <= x1 + 1 and z0 - 1 <= z <= z1 + 1:
                p = [round(x, 1), round(z, 1)]
                if p not in pts:
                    pts.append(p)
        if len(pts) == 2:
            polys.append({
                "name": f"The Roads NW-SE {i + 1}",
                "kind": "local", "halfWidth": 5.5,
                "points": pts})
    # NE-SW avenues: x + z = s
    for i, s in enumerate(range(-60, 621, 155)):
        pts = []
        for x, z in [(x0, s - x0), (x1, s - x1),
                     (s - z0, z0), (s - z1, z1)]:
            if x0 - 1 <= x <= x1 + 1 and z0 - 1 <= z <= z1 + 1:
                p = [round(x, 1), round(z, 1)]
                if p not in pts:
                    pts.append(p)
        if len(pts) == 2:
            polys.append({
                "name": f"The Roads NE-SW {i + 1}",
                "kind": "local", "halfWidth": 5.5,
                "points": pts})
    polys.append({"name": "The Roads Circle",
                  "kind": "local", "halfWidth": 5.5,
                  "points": circle(-700, 980, 30)})
    polys.append({"name": "The Roads South Circle",
                  "kind": "local", "halfWidth": 5.5,
                  "points": circle(-855, 905, 26)})
    return polys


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
    if m["bounds"]["minX"] <= -3440:
        raise SystemExit("already extended; refusing")
    assert m["bounds"] == {
        "minX": -1200.0, "maxX": 2400.0,
        "minZ": -2420.0, "maxZ": 1300.0,
        "chunkSize": 160.0}, m["bounds"]

    m["bounds"]["minX"] = -3440.0

    # --- Land / water polygons -------------------------
    m["landPolygons"].append({
        "name": "West Miami", "kind": "mainland",
        "points": [[-3436, -2416], [-1196, -2416],
                   [-1196, 1296], [-3436, 1296]]})
    # Little River continues west across the new land.
    for poly in m["waterPolygons"]:
        if poly["name"] == "Little River":
            poly["points"] = [
                [-3436, -1972], [-2600, -1962],
                [-1800, -1978], [-1200, -1978],
                [-700, -1962], [-200, -1988],
                [190, -1952], [230, -1938],
                [190, -1918], [-200, -1932],
                [-700, -1908], [-1200, -1922],
                [-1800, -1922], [-2600, -1908],
                [-3436, -1918]]
    m["waterPolygons"] += [
        # Miami River bend: NW from the straight reach,
        # past Marlins Park, to the MIA south canal.
        {"name": "Miami River Bend", "kind": "river",
         "points": [[-1196, 273], [-1450, 198],
                    [-1750, 103], [-2050, 18],
                    [-2350, -52], [-2650, -107],
                    [-2950, -142], [-3436, -172],
                    [-3436, -118], [-2950, -88],
                    [-2650, -53], [-2350, 2],
                    [-2050, 72], [-1750, 157],
                    [-1450, 252], [-1196, 327]]},
        # Tamiami Canal south of Calle Ocho.
        {"name": "Tamiami Canal", "kind": "river",
         "points": [[-3436, 518], [-1140, 518],
                    [-1140, 546], [-3436, 546]]},
        # MIA perimeter canal east of LeJeune Rd.
        {"name": "MIA Perimeter Canal", "kind": "river",
         "points": [[-2565, -1240], [-2535, -1240],
                    [-2535, -160], [-2565, -160]]},
        # Coral Gables Waterway to the south edge.
        {"name": "Coral Gables Waterway", "kind": "river",
         "points": [[-2620, 1142], [-2300, 1177],
                    [-2000, 1207], [-1700, 1237],
                    [-1400, 1278], [-1400, 1296],
                    [-1700, 1273], [-2000, 1243],
                    [-2300, 1213], [-2620, 1178]]},
        {"name": "Venetian Pool", "kind": "river",
         "points": [[-2195, 1105], [-2105, 1105],
                    [-2105, 1165], [-2195, 1165]]},
    ]

    # --- Bridge capsule decks over every cut -----------
    caps = []

    def cap(name, ax, az, bx, bz, hw=11):
        caps.append({"name": name, "kind": "bridge",
                     "ax": ax, "az": az, "bx": bx,
                     "bz": bz, "halfWidth": hw})

    # NS avenues over Little River (z ~ -1950).
    for x in (-1450, -1900, -2300, -2580):
        cap(f"Little River Bridge {x}", x, -2005, x, -1895)
    # NS avenues over the Miami River bend.
    for x, cz in [(-1450, 225), (-1900, 88),
                  (-2300, -13), (-2580, -68)]:
        cap(f"Miami River Bridge {x}",
            x, cz - 58, x, cz + 58)
    # NS avenues over the Tamiami Canal.
    for x in (-3050, -2580, -2300, -1900, -1450):
        cap(f"Tamiami Canal Bridge {x}", x, 498, x, 566)
    # NS avenues over the Coral Gables Waterway.
    for x, cz in [(-2580, 1160), (-2450, 1178),
                  (-2300, 1195)]:
        cap(f"Gables Waterway Bridge {x}",
            x, cz - 52, x, cz + 52)
    cap("Granada Waterway Bridge",
        -2075, 1150, -1965, 1290)
    # EW roads + SR-836 over the MIA perimeter canal.
    for name, z in [("NW 26th", -972), ("NW 36th", -712),
                    ("Flagler", -212)]:
        cap(f"MIA Canal Bridge {name}",
            -2595, z, -2505, z)
    cap("SR-836 MIA Canal Bridge",
        -2620, -512, -2480, -548, hw=13)
    m["capsuleAreas"] += caps

    # --- Grid roads west -------------------------------
    # Flagship EW stays first (CityMap.boulevard).
    m["eastWestRoads"] += [
        {"minX": -2580, "maxX": -1140, "minZ": -2058,
         "maxZ": -2042, "name": "NW 54th St West",
         "kind": "avenue"},
        {"minX": -2580, "maxX": -1140, "minZ": -980,
         "maxZ": -964, "name": "NW 26th St / Allapattah",
         "kind": "avenue"},
        {"minX": -2580, "maxX": -1140, "minZ": -720,
         "maxZ": -704, "name": "NW 36th St",
         "kind": "arterial"},
        {"minX": -2580, "maxX": -1140, "minZ": -220,
         "maxZ": -204, "name": "Flagler St West",
         "kind": "arterial"},
        {"minX": -3400, "maxX": -1140, "minZ": 480,
         "maxZ": 496, "name": "Calle Ocho / SW 8th St",
         "kind": "arterial"},
    ]
    m["northSouthRoads"] += [
        {"x": -1450, "minZ": -2280, "maxZ": 980,
         "halfWidth": 7.2, "name": "NW/SW 17th Ave"},
        {"x": -1900, "minZ": -2280, "maxZ": 1180,
         "halfWidth": 7.2, "name": "NW/SW 27th Ave"},
        {"x": -2300, "minZ": -2280, "maxZ": 1296,
         "halfWidth": 7.2,
         "name": "NW/SW 37th Ave / Douglas Rd"},
        {"x": -2580, "minZ": -2280, "maxZ": 1296,
         "halfWidth": 7.6,
         "name": "LeJeune Rd / NW 42nd Ave"},
        {"x": -2450, "minZ": 760, "maxZ": 1296,
         "halfWidth": 6.8, "name": "Ponce de Leon Blvd"},
        {"x": -3050, "minZ": -80, "maxZ": 1240,
         "halfWidth": 7.0, "name": "SW 57th Ave"},
        {"x": -3300, "minZ": 100, "maxZ": 1000,
         "halfWidth": 6.4, "name": "SW 67th Ave"},
    ]

    # --- Diagonal polylines ----------------------------
    # Coral Way full diagonal replaces the north stub;
    # eligible-traffic kinds come first (follower order).
    for poly in m["roadPolylines"]:
        if poly["name"] == "Coral Way":
            poly["points"] = CORAL_WAY
    m["roadPolylines"] += [
        {"name": "SR-836 Dolphin Expressway",
         "kind": "expressway", "halfWidth": 8.5,
         "points": SR836},
        {"name": "Granada Blvd", "kind": "arterial",
         "halfWidth": 6.4, "points": GRANADA},
        {"name": "MIA Terminal Loop", "kind": "arterial",
         "halfWidth": 6.4, "points": AIRPORT_LOOP},
        {"name": "Alhambra Circle", "kind": "local",
         "halfWidth": 6.0,
         "points": circle(-2250, 1050, 90)},
        {"name": "Sevilla Ave", "kind": "local",
         "halfWidth": 5.8,
         "points": [[-2450, 760], [-2250, 900],
                    [-2050, 1040]]},
        {"name": "Palermo Ave", "kind": "local",
         "halfWidth": 5.8,
         "points": [[-1900, 760], [-2100, 920],
                    [-2300, 1080]]},
        {"name": "Coral Way Circle", "kind": "local",
         "halfWidth": 6.0,
         "points": circle(-2450, 895, 30)},
        {"name": "MIA Runway 12/30", "kind": "runway",
         "halfWidth": 19,
         "points": [[-3360, -1020], [-2720, -300]]},
    ] + roads_diagonals()

    # --- Parks / promenades ----------------------------
    m["parks"] += [
        {"minX": -1690, "maxX": -1590, "minZ": 375,
         "maxZ": 460, "name": "Domino Park",
         "kind": "park"},
        {"minX": -2380, "maxX": -2260, "minZ": 580,
         "maxZ": 700, "name": "Little Havana Park",
         "kind": "park"},
        {"minX": -1980, "maxX": -1800, "minZ": 980,
         "maxZ": 1120, "name": "Coral Gables Canopy Park",
         "kind": "park"},
        {"minX": -2220, "maxX": -2080, "minZ": 1080,
         "maxZ": 1190, "name": "Venetian Pool Gardens",
         "kind": "park"},
        {"minX": -3436, "maxX": -2620, "minZ": -1240,
         "maxZ": -180, "name": "MIA Airfield",
         "kind": "park"},
        {"minX": -3436, "maxX": -2620, "minZ": -2416,
         "maxZ": -1300, "name": "MIA North Cargo Field",
         "kind": "park"},
        {"minX": -2080, "maxX": -1960, "minZ": -1280,
         "maxZ": -1160, "name": "Allapattah Park",
         "kind": "park"},
        {"minX": -3150, "maxX": -3000, "minZ": 760,
         "maxZ": 900, "name": "Flagami Park",
         "kind": "park"},
        {"minX": -1020, "maxX": -920, "minZ": 60,
         "maxZ": 180, "name": "Overtown Park",
         "kind": "park"},
    ]
    m["promenades"] += [
        {"minX": -1870, "maxX": -1570, "minZ": -200,
         "maxZ": 75, "name": "Marlins Park Parking",
         "kind": "promenade"},
        {"minX": -3240, "maxX": -2760, "minZ": -720,
         "maxZ": -360, "name": "MIA Apron",
         "kind": "promenade"},
        {"minX": -3380, "maxX": -2660, "minZ": -1000,
         "maxZ": -962, "name": "MIA Runway 8L/26R",
         "kind": "promenade"},
        {"minX": -3380, "maxX": -2660, "minZ": -850,
         "maxZ": -812, "name": "MIA Runway 8R/26L",
         "kind": "promenade"},
        {"minX": -3380, "maxX": -2660, "minZ": -300,
         "maxZ": -262, "name": "MIA Runway 9/27",
         "kind": "promenade"},
        {"minX": -2560, "maxX": -1140, "minZ": 462,
         "maxZ": 478, "name": "Calle Ocho Walk of Fame",
         "kind": "promenade"},
    ]

    # --- District zones --------------------------------
    m["districtZones"] += [
        {"id": "mia", "name": "Miami International Airport",
         "minX": -3440, "maxX": -2580, "minZ": -2420,
         "maxZ": -120, "priority": 60},
        {"id": "marlinsPark", "name": "loanDepot Park",
         "minX": -1950, "maxX": -1500, "minZ": -340,
         "maxZ": 180, "priority": 55},
        {"id": "coralGables", "name": "Coral Gables",
         "minX": -2620, "maxX": -1680, "minZ": 760,
         "maxZ": 1300, "priority": 50},
        {"id": "theRoads", "name": "The Roads",
         "minX": -1080, "maxX": -320, "minZ": 760,
         "maxZ": 1220, "priority": 50},
        {"id": "littleHavana", "name": "Little Havana",
         "minX": -2620, "maxX": -1140, "minZ": 180,
         "maxZ": 760, "priority": 45},
        {"id": "civicCenter", "name": "Civic Center",
         "minX": -1520, "maxX": -1140, "minZ": -650,
         "maxZ": 180, "priority": 45},
        {"id": "overtown", "name": "Overtown",
         "minX": -1140, "maxX": -650, "minZ": -650,
         "maxZ": 260, "priority": 45},
        {"id": "allapattah", "name": "Allapattah",
         "minX": -2620, "maxX": -1140, "minZ": -1850,
         "maxZ": -650, "priority": 40},
        {"id": "flagami", "name": "Flagami",
         "minX": -3440, "maxX": -2620, "minZ": -120,
         "maxZ": 1300, "priority": 40},
        {"id": "allapattah", "name": "Allapattah / Hialeah",
         "minX": -2620, "maxX": -1140, "minZ": -2420,
         "maxZ": -1850, "priority": 35},
    ]

    m["pins"] += [
        {"id": "littleHavana", "name": "Little Havana",
         "x": -1750, "z": 488, "kind": "plaza"},
        {"id": "marlinsPark", "name": "Marlins Park",
         "x": -1720, "z": -80, "kind": "stadium"},
        {"id": "dominoPark", "name": "Domino Park",
         "x": -1640, "z": 420, "kind": "plaza"},
        {"id": "coralGables", "name": "Coral Gables",
         "x": -2250, "z": 900, "kind": "plaza"},
        {"id": "biltmore", "name": "Biltmore Hotel",
         "x": -2380, "z": 1120, "kind": "plaza"},
        {"id": "theRoads", "name": "The Roads",
         "x": -700, "z": 980, "kind": "plaza"},
        {"id": "mia", "name": "Miami Intl Airport",
         "x": -3050, "z": -540, "kind": "plaza"},
        {"id": "overtown", "name": "Overtown",
         "x": -880, "z": -140, "kind": "plaza"},
        {"id": "civicCenter", "name": "Civic Center",
         "x": -1320, "z": -380, "kind": "plaza"},
        {"id": "allapattah", "name": "Allapattah",
         "x": -2100, "z": -820, "kind": "plaza"},
        {"id": "flagami", "name": "Flagami",
         "x": -3000, "z": 488, "kind": "plaza"},
        {"id": "sr836", "name": "SR-836 Dolphin Expy",
         "x": -1900, "z": -610, "kind": "plaza"},
    ]
    m["signposts"] += [
        {"x": -1160, "z": 462, "yaw": 1.5707963267948966,
         "title": "LITTLE HAVANA"},
        {"x": -1640, "z": 462, "yaw": 0.0,
         "title": "CALLE OCHO"},
        {"x": -1640, "z": 368, "yaw": 0.0,
         "title": "DOMINO PARK"},
        {"x": -1950, "z": 462, "yaw": 0.0,
         "title": "TOWER THEATER"},
        {"x": -1720, "z": 88, "yaw": 0.0,
         "title": "MARLINS PARK"},
        {"x": -1900, "z": -582, "yaw": 0.0,
         "title": "SR-836 DOLPHIN EXPY"},
        {"x": -2600, "z": -470, "yaw": 1.5707963267948966,
         "title": "MIA AIRPORT"},
        {"x": -3050, "z": -352, "yaw": 0.0,
         "title": "MIAMI INTERNATIONAL"},
        {"x": -2100, "z": 868, "yaw": 0.0,
         "title": "MIRACLE MILE"},
        {"x": -2450, "z": 800, "yaw": 0.0,
         "title": "CORAL GABLES"},
        {"x": -2380, "z": 1064, "yaw": 0.0,
         "title": "BILTMORE"},
        {"x": -2150, "z": 1072, "yaw": 0.0,
         "title": "VENETIAN POOL"},
        {"x": -700, "z": 812, "yaw": 0.7853981633974483,
         "title": "THE ROADS"},
        {"x": -1250, "z": 868, "yaw": 0.0,
         "title": "CORAL WAY"},
        {"x": -880, "z": -196, "yaw": 0.0,
         "title": "OVERTOWN"},
        {"x": -1320, "z": -452, "yaw": 0.0,
         "title": "CIVIC CENTER"},
        {"x": -2100, "z": -748, "yaw": 0.0,
         "title": "ALLAPATTAH"},
        {"x": -3000, "z": 462, "yaw": 0.0,
         "title": "FLAGAMI"},
        {"x": -2564, "z": 820, "yaw": 1.5707963267948966,
         "title": "LEJEUNE RD"},
        {"x": -2434, "z": 980, "yaw": 1.5707963267948966,
         "title": "PONCE DE LEON"},
    ]
    for x, z, h in [(-1320, -540, 52), (-1720, -260, 34),
                    (-2250, 840, 38), (-2380, 1180, 44),
                    (-3050, -760, 42), (-2100, -900, 30),
                    (-1750, 560, 28), (-880, -220, 36)]:
        m["skylineTowers"].append(
            {"x": x, "z": z, "w": 30, "d": 30, "h": h,
             "tint": None})

    # --- Remove filler lots on new diagonals / heroes --
    water_polys = m["waterPolygons"]
    new_parks = [(p["minX"], p["maxX"], p["minZ"],
                  p["maxZ"]) for p in m["parks"]
                 if p["minX"] < -900]
    kept, removed = [], 0
    for lot in m["lots"]:
        cx = (lot["minX"] + lot["maxX"]) / 2
        cz = (lot["minZ"] + lot["maxZ"]) / 2
        drop = False
        if -1020 <= cx <= -380 and 790 <= cz <= 1180:
            drop = True  # The Roads patch, rebuilt rotated
        if any(math.hypot(cx - hx, cz - hz) < hr + 16
               for hx, hz, hr in HERO_CLEARINGS):
            drop = True
        for line, hw in [(CORAL_WAY, 26), (SR836, 28)]:
            if any(seg_dist(cx, cz, a, b) < hw
                   for a, b in zip(line, line[1:])):
                drop = True
        if any(in_poly(cx, cz, p["points"])
               for p in water_polys):
            drop = True
        rect = (lot["minX"], lot["maxX"],
                lot["minZ"], lot["maxZ"])
        if any(overlaps(rect, p, -2) for p in new_parks):
            drop = True
        if drop:
            removed += 1
        else:
            kept.append(lot)
    m["lots"] = kept

    # --- New district lots -----------------------------
    ew = [(r["minX"], r["maxX"], r["minZ"], r["maxZ"])
          for r in m["eastWestRoads"]]
    ns = [(r["x"] - r["halfWidth"], r["x"] + r["halfWidth"],
           r["minZ"], r["maxZ"])
          for r in m["northSouthRoads"]]
    parks = [(p["minX"], p["maxX"], p["minZ"], p["maxZ"])
             for p in m["parks"]]
    proms = [(p["minX"], p["maxX"], p["minZ"], p["maxZ"])
             for p in m["promenades"]]
    water = [(w["minX"], w["maxX"], w["minZ"], w["maxZ"])
             for w in m["waterRects"]]
    existing = [(l["minX"], l["maxX"], l["minZ"],
                 l["maxZ"]) for l in m["lots"]]

    def clear(rect, poly_pad=14):
        if any(overlaps(rect, r, 5)
               for r in ew + ns + parks + proms + water):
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
        if any(in_poly(px, pz, p["points"])
               for px, pz in corners
               for p in water_polys):
            return False
        for poly in m["roadPolylines"]:
            pts = poly["points"]
            for a, b in zip(pts, pts[1:]):
                if rect_seg_dist(rect, a, b) < \
                        poly["halfWidth"] + poly_pad:
                    return False
        return True

    districts = [
        # name, style, x0, x1, z0, z1, w, d, stepx, stepz,
        # h0, h1
        ("littleHavana", "brick", -2560, -1180, 360, 720,
         30, 34, 44, 52, 10, 26),
        ("civicCenter", "downtown", -1500, -1180,
         -600, 160, 32, 38, 54, 66, 24, 70),
        ("allapattah", "brick", -2560, -1180,
         -1820, -700, 32, 36, 80, 94, 10, 30),
        ("allapattah", "deco", -2560, -1180,
         -2380, -1880, 32, 36, 80, 94, 10, 26),
        ("flagami", "deco", -3380, -2660, -60, 1240,
         32, 36, 80, 94, 10, 28),
        ("coralGables", "deco", -2560, -1720, 780, 1240,
         30, 34, 46, 54, 12, 32),
    ]
    added = 0
    for (name, style, x0, x1, z0, z1, w, d, sx, sz,
         h0, h1) in districts:
        row = 0
        z = z0
        while z + d <= z1:
            x = x0 + (18 if row % 2 else 0)
            while x + w <= x1:
                rect = (x, x + w, z, z + d)
                seed = abs(int(x * 7 + z * 13)) % 97
                pad = 10 if name == "coralGables" else 14
                if seed % 11 != 0 and clear(rect, poly_pad=pad):
                    height = h0 + (h1 - h0) * (
                        (seed * 37 % 100) / 100.0)
                    m["lots"].append({
                        "minX": x, "maxX": x + w,
                        "minZ": z, "maxZ": z + d,
                        "height": round(height, 1),
                        "style": style, "district": name})
                    existing.append(rect)
                    added += 1
                x += sx
            z += sz
            row += 1

    # The Roads rotated lots: square lots yawed 45
    # degrees in the diagonal cells, clear of the
    # diagonal streets, circles and Coral Way.
    roads_added = 0
    # Four small rotated houses per diagonal cell:
    # centres offset in (x+z, x-z) space from the cell
    # centre, still clear of both street families.
    for iu in range(-4, 5):
        for iv in range(-4, 5):
            for ds in (-38, 38):
                for dc in (-38, 38):
                    ssum = 327.5 + 155 * iu + ds
                    cdiff = -1602.5 + 155 * iv + dc
                    cx = (ssum + cdiff) / 2
                    cz = (ssum - cdiff) / 2
                    if not (-990 <= cx <= -410
                            and 830 <= cz <= 1130):
                        continue
                    rect = (cx - 10, cx + 10,
                            cz - 10, cz + 10)
                    if not clear(rect, poly_pad=7):
                        continue
                    seed = abs(int(cx * 7 + cz * 13)) % 97
                    if seed % 9 == 0:
                        continue
                    m["lots"].append({
                        "minX": cx - 10, "maxX": cx + 10,
                        "minZ": cz - 10, "maxZ": cz + 10,
                        "height": round(12 + seed % 16, 1),
                        "style": "deco",
                        "district": "theRoads",
                        "yaw": 0.7853981633974483})
                    existing.append(rect)
                    roads_added += 1

    json.dump(m, open(dst, "w"), indent=1)
    print(f"bounds {m['bounds']} lots -{removed} "
          f"+{added} roads+{roads_added} "
          f"total {len(m['lots'])} pins {len(m['pins'])} "
          f"polylines {len(m['roadPolylines'])} "
          f"zones {len(m['districtZones'])}")


if __name__ == "__main__":
    main()
