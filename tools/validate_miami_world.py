#!/usr/bin/env python3
"""Validate miami-world.json (+ optional pack.json).

Checks: bounds contain geometry; lots clear of roads and
water; road graph connected club -> every pin; pack mapData
bounds/segments match the manifest; banned/lists/spawn
arrays never shrink vs a previous pack; every sceneOp
scaleXYZ uniform. Exit 1 on any failure.

Usage: validate_miami_world.py manifest.json [pack.json
       [previous-pack.json]]
"""
import json
import math
import sys
from collections import deque

FAIL = []


def check(ok, msg):
    print(("PASS " if ok else "FAIL ") + msg)
    if not ok:
        FAIL.append(msg)


def seg_dist(px, pz, a, b):
    dx, dz = b[0] - a[0], b[1] - a[1]
    ls = dx * dx + dz * dz
    t = 0 if ls == 0 else max(
        0, min(1, ((px - a[0]) * dx + (pz - a[1]) * dz) / ls))
    return math.hypot(px - (a[0] + dx * t),
                      pz - (a[1] + dz * t))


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
    m = json.load(open(sys.argv[1]))
    b = m["bounds"]
    check(b["minX"] <= -3440 and b["maxX"] >= 2720
          and b["minZ"] <= -2420 and b["maxZ"] >= 3380,
          f"bounds never shrink {b}")

    def inside(x, z):
        return (b["minX"] - 1 <= x <= b["maxX"] + 1
                and b["minZ"] - 1 <= z <= b["maxZ"] + 1)

    bad = [l for l in m["lots"]
           if not (inside(l["minX"], l["minZ"])
                   and inside(l["maxX"], l["maxZ"]))]
    check(not bad, f"lots inside bounds ({len(bad)} out)")
    bad = [p for p in m["pins"] if not inside(p["x"], p["z"])]
    check(not bad, f"pins inside bounds ({len(bad)} out)")

    # Land/water model mirroring CityMap.isLand/isWater.
    def is_bridge(x, z):
        for a in m["landAreas"]:
            if a.get("kind") in ("causeway", "bridge") and \
                    a["minX"] <= x <= a["maxX"] and \
                    a["minZ"] <= z <= a["maxZ"]:
                return True
        for c in m.get("capsuleAreas", []):
            if seg_dist(x, z, (c["ax"], c["az"]),
                        (c["bx"], c["bz"])) <= c["halfWidth"]:
                return True
        return False

    def is_land(x, z):
        if is_bridge(x, z):
            return True
        for p in m.get("waterPolygons", []):
            if in_poly(x, z, p["points"]):
                return False
        for a in m["landAreas"]:
            if a["minX"] <= x <= a["maxX"] and \
                    a["minZ"] <= z <= a["maxZ"]:
                return True
        for p in m.get("landPolygons", []):
            if in_poly(x, z, p["points"]):
                return True
        return False

    def is_water(x, z):
        if is_bridge(x, z):
            return False
        for p in m.get("waterPolygons", []):
            if in_poly(x, z, p["points"]):
                return True
        for w in m["waterRects"]:
            if w["minX"] <= x <= w["maxX"] and \
                    w["minZ"] <= z <= w["maxZ"]:
                if any(in_poly(x, z, p["points"])
                       for p in m.get("landPolygons", [])):
                    return False
                if any(a.get("kind") == "island"
                       and a["minX"] <= x <= a["maxX"]
                       and a["minZ"] <= z <= a["maxZ"]
                       for a in m["landAreas"]):
                    return False
                return True
        return False

    # New lots (north + west + south districts) clear.
    ew = [(r["minX"], r["maxX"], r["minZ"], r["maxZ"])
          for r in m["eastWestRoads"]]
    ns = [(r["x"] - r["halfWidth"], r["x"] + r["halfWidth"],
           r["minZ"], r["maxZ"])
          for r in m["northSouthRoads"]]
    north = [l for l in m["lots"]
             if l["maxZ"] < -1100 or l["minX"] < -1100
             or l["minZ"] > 1100
             or l.get("district") in (
                 "littleHavana", "civicCenter",
                 "allapattah", "flagami",
                 "coralGables", "theRoads",
                 "coconutGrove", "keyBiscayne",
                 "fisherIsland", "southMiami",
                 "pinecrest", "kendall")]
    bad = []
    for l in north:
        cx, cz = (l["minX"] + l["maxX"]) / 2, \
            (l["minZ"] + l["maxZ"]) / 2
        if is_water(cx, cz) or not is_land(cx, cz):
            bad.append((l, "water/off-land"))
            continue
        for r in ew + ns:
            if l["minX"] < r[1] and l["maxX"] > r[0] and \
                    l["minZ"] < r[3] and l["maxZ"] > r[2]:
                bad.append((l, "road overlap"))
                break
        for poly in m["roadPolylines"]:
            pts = poly["points"]
            if any(seg_dist(cx, cz, a, bb)
                   < poly["halfWidth"] + 8
                   for a, bb in zip(pts, pts[1:])):
                bad.append((l, "polyline overlap"))
                break
    check(not bad,
          f"new lots clear ({len(north)} lots, "
          f"{len(bad)} bad {bad[:3]})")

    # Lot-lot overlap in new districts.
    bad = 0
    for i, a in enumerate(north):
        for c in north[i + 1:]:
            if a["minX"] < c["maxX"] and a["maxX"] > c["minX"] \
                    and a["minZ"] < c["maxZ"] \
                    and a["maxZ"] > c["minZ"]:
                bad += 1
    check(bad == 0, f"new lot overlaps = {bad}")

    # Road graph: segments split at intersections, BFS.
    segs = []
    for r in m["eastWestRoads"]:
        cz = (r["minZ"] + r["maxZ"]) / 2
        segs.append(((r["minX"], cz), (r["maxX"], cz)))
    for r in m["northSouthRoads"]:
        segs.append(((r["x"], r["minZ"]), (r["x"], r["maxZ"])))
    for poly in m["roadPolylines"]:
        if poly.get("kind") == "runway":
            continue
        pts = [tuple(p) for p in poly["points"]]
        segs += list(zip(pts, pts[1:]))

    def crossings(a, bb):
        hits = []
        r = (bb[0] - a[0], bb[1] - a[1])
        for c, d in segs:
            s = (d[0] - c[0], d[1] - c[1])
            den = r[0] * s[1] - r[1] * s[0]
            if abs(den) < 1e-4:
                continue
            qp = (c[0] - a[0], c[1] - a[1])
            t = (qp[0] * s[1] - qp[1] * s[0]) / den
            u = (qp[0] * r[1] - qp[1] * r[0]) / den
            if 0.001 < t < 0.999 and -0.001 < u < 1.001:
                hits.append((t, (a[0] + r[0] * t,
                                 a[1] + r[1] * t)))
        return [p for _, p in sorted(hits)]

    nodes, adj = [], {}

    def node(p):
        key = (round(p[0], 1), round(p[1], 1))
        if key not in adj:
            adj[key] = set()
            nodes.append(key)
        return key

    for a, bb in segs:
        # Sub-segment must stay on land/deck to join.
        steps = max(2, int(math.hypot(bb[0] - a[0],
                                      bb[1] - a[1]) / 16))
        if not all(is_land(a[0] + (bb[0] - a[0]) * i / steps,
                           a[1] + (bb[1] - a[1]) * i / steps)
                   for i in range(steps + 1)):
            continue
        chain = [node(a)] + [node(p) for p in crossings(a, bb)] \
            + [node(bb)]
        for x, y in zip(chain, chain[1:]):
            adj[x].add(y)
            adj[y].add(x)

    def nearest(p):
        return min(nodes, key=lambda n: math.hypot(
            n[0] - p[0], n[1] - p[1]))

    start = nearest((0, 10))
    seen, queue = {start}, deque([start])
    while queue:
        cur = queue.popleft()
        for nxt in adj[cur]:
            if nxt not in seen:
                seen.add(nxt)
                queue.append(nxt)
    for pin in m["pins"]:
        check(nearest((pin["x"], pin["z"])) in seen,
              f"route club -> {pin['id']}")
    print(f"graph nodes {len(nodes)} reachable {len(seen)}")

    # Chunk stats.
    cs = b["chunkSize"]
    cx = math.ceil((b["maxX"] - b["minX"]) / cs)
    cz = math.ceil((b["maxZ"] - b["minZ"]) / cs)
    per = {}
    for l in m["lots"]:
        key = (int(((l["minX"] + l["maxX"]) / 2
                    - b["minX"]) // cs),
               int(((l["minZ"] + l["maxZ"]) / 2
                    - b["minZ"]) // cs))
        per[key] = per.get(key, 0) + 1
    print(f"chunks {cx}x{cz}={cx * cz} max lots/chunk "
          f"{max(per.values())}")
    check(max(per.values()) <= 12,
          "chunk lot budget <= 12")

    # Stage 4 life/QA: venue counters and signposts
    # stand on land, off asphalt (dining counters are
    # interiors, checked on land only). Pins on land.
    def road_clear(x, z, pad=0.5):
        for r in ew + ns:
            if r[0] - pad < x < r[1] + pad and \
                    r[2] - pad < z < r[3] + pad:
                return False
        for poly in m["roadPolylines"]:
            if poly.get("kind") == "runway":
                continue
            pts = poly["points"]
            if any(seg_dist(x, z, a, bb)
                   < poly["halfWidth"] + pad
                   for a, bb in zip(pts, pts[1:])):
                return False
        return True

    dining = {"cafe", "bistro", "burger",
              "versailles", "flagamiCafe",
              "noNameHarbor"}
    bad = []
    for v in m["venues"]:
        if not is_land(v["cx"], v["cz"]) or \
                is_water(v["cx"], v["cz"]):
            bad.append((v["id"], "counter off land"))
        elif v["id"] not in dining and \
                v["id"] != "arena" and \
                not road_clear(v["cx"], v["cz"]):
            bad.append((v["id"], "counter on road"))
    check(not bad, f"venue counters clear {bad}")
    bad = [(s["title"],) for s in m["signposts"]
           if not is_land(s["x"], s["z"])
           or is_water(s["x"], s["z"])
           or not road_clear(s["x"], s["z"], pad=1.5)]
    check(not bad, f"signposts on sidewalk {bad}")
    bad = [(p["id"],) for p in m["pins"]
           if is_water(p["x"], p["z"])
           or not is_land(p["x"], p["z"])]
    check(not bad, f"pins on land {bad}")

    if len(sys.argv) > 2:
        pack = json.load(open(sys.argv[2]))
        md = pack["mapData"]
        check(md["bounds"] == [b["minX"], b["maxX"],
                               b["minZ"], b["maxZ"]],
              f"pack bounds == manifest {md['bounds']}")
        want = len(m["eastWestRoads"]) \
            + len(m["northSouthRoads"]) \
            + len(m["roadPolylines"])
        check(len(md["roadSegments"]) == want,
              f"pack segments {len(md['roadSegments'])} "
              f"== manifest {want}")
        bad = [op["id"] for op in pack.get("sceneOps", [])
               if op.get("scaleXYZ")
               and max(op["scaleXYZ"])
               - min(op["scaleXYZ"]) > 1e-6]
        check(not bad, f"sceneOp uniform scale {bad}")
        check(pack.get("minBuild", 0) > 0,
              f"pack minBuild {pack.get('minBuild')}")
    if len(sys.argv) > 3:
        prev = json.load(open(sys.argv[3]))
        pack = json.load(open(sys.argv[2]))
        for key in ("bannedKinds", "bannedAssets"):
            check(len(pack["car"][key])
                  >= len(prev["car"][key]),
                  f"car.{key} never shrinks")
            check(set(prev["car"][key])
                  <= set(pack["car"][key]),
                  f"car.{key} restated in full")
        for key, val in prev["lists"].items():
            check(set(val) <= set(pack["lists"].get(key, [])),
                  f"lists.{key} restated")
        for key, val in prev["spawnTables"].items():
            check(len(pack["spawnTables"].get(key, []))
                  >= len(val), f"spawnTables.{key} restated")

    print("RESULT", "FAIL" if FAIL else "OK", len(FAIL))
    return 1 if FAIL else 0


if __name__ == "__main__":
    sys.exit(main())
