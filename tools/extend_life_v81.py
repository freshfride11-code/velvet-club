#!/usr/bin/env python3
"""Stage 4 life/QA manifest edits (v81).

Adds walk-in / ticket / order venue spots for the new
districts (Marlins, MIA, school, university, museums,
library, CocoWalk, lighthouse, Versailles, Flagami
cafe, No Name Harbor) reusing the dining + arena
prompt/order systems, and moves signposts/pins that
sat in road centres or water onto sidewalks/land.
Idempotent: venues replace by id, moves set absolute
positions. Bounds, roads and lots never shrink.
"""
import json
import sys

VENUES = [
    # id, name, prompt, bx, bz, cx, cz, district
    ("marlinsPark", "loanDepot Park", "Buy Ticket",
     -1720, -80, -1720, -8, "marlinsPark"),
    ("miaTerminal", "MIA Terminal", "Check In",
     -3070, -540, -3070, -488, "mia"),
    ("civicSchool", "Civic Center School", "Enrol",
     -1250, 60, -1250, 96, "civicCenter"),
    ("allapattahUniversity", "Allapattah University",
     "Enrol", -1680, -1520, -1680, -1486, "allapattah"),
    ("vizcaya", "Vizcaya Museum", "Buy Ticket",
     -120, 1430, -120, 1458, "vizcaya"),
    ("designMuseum", "Design District Museum",
     "Buy Ticket", -215, -1620, -215, -1596,
     "designDistrict"),
    ("littleHaitiLibrary", "Little Haiti Library",
     "Borrow Book", -700, -2150, -700, -2128,
     "littleHaiti"),
    ("cocoWalk", "CocoWalk", "Shop",
     -625, 1620, -625, 1652, "coconutGrove"),
    ("lighthouse", "Cape Florida Lighthouse",
     "Buy Ticket", 1600, 3260, 1600, 3278,
     "keyBiscayne"),
    ("versailles", "Versailles Restaurant", "Order",
     -2350, 430, -2350, 422, "littleHavana"),
    ("flagamiCafe", "Flagami Cafe", "Order",
     -2820, 430, -2820, 423.5, "flagami"),
    ("noNameHarbor", "No Name Harbor", "Order",
     1445, 3120, 1445, 3114, "keyBiscayne"),
]

# Signposts that stood in a road centre or in water,
# moved to the nearest clear sidewalk/land spot.
SIGN_MOVES = {
    "WATSON ISLAND MARINA": (580, -12),
    "STAR ISLAND": (1044, -20),
    "WELCOME TO SOUTH BEACH": (1480, -16),
    "JULIA TUTTLE -> MIAMI BEACH": (246, -1736),
    "SR-836 DOLPHIN EXPY": (-1916, -582),
    "CORAL GABLES": (-2466, 800),
    "US-1 SOUTH DIXIE": (-300, 1424),
    "COCOWALK": (-640, 1522),
    "HOBIE ISLAND": (360, 1546),
    "VIRGINIA KEY": (650, 1686),
    "BILL BAGGS PARK": (1528, 3070),
    "FISHER ISLAND": (1720, 1098),
    "MATHESON HAMMOCK": (-1150, 2650),
    "MAIN HIGHWAY": (-820, 1638),
}

# Pins that sat in water or on a moved hero.
PIN_MOVES = {
    "dinnerKey": (-500, 1640),
    "mathesonHammock": (-1155, 2725),
    "crandonGolf": (1280, 2450),
    "coconutGrove": (-625, 1620),
    "vizcaya": (-120, 1430),
}


def main():
    path = sys.argv[1]
    m = json.load(open(path))
    by_id = {v["id"]: v for v in m["venues"]}
    for vid, name, prompt, bx, bz, cx, cz, dist in VENUES:
        by_id[vid] = {
            "id": vid, "name": name, "prompt": prompt,
            "bx": bx, "bz": bz, "cx": cx, "cz": cz,
            "yaw": 0.0, "district": dist,
        }
    # Keep authored order: core venues first, then new.
    order = [v["id"] for v in m["venues"]
             if v["id"] not in {v[0] for v in VENUES}]
    order += [v[0] for v in VENUES]
    m["venues"] = [by_id[i] for i in order]
    for s in m["signposts"]:
        if s["title"] in SIGN_MOVES:
            s["x"], s["z"] = SIGN_MOVES[s["title"]]
    for p in m["pins"]:
        if p["id"] in PIN_MOVES:
            p["x"], p["z"] = PIN_MOVES[p["id"]]
    json.dump(m, open(path, "w"), indent=1)
    print(f"venues {len(m['venues'])} "
          f"signposts {len(m['signposts'])} "
          f"pins {len(m['pins'])}")


if __name__ == "__main__":
    main()
