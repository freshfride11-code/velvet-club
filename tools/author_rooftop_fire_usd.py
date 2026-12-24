#!/usr/bin/env python3
"""Write rooftop ember beds and flame tongues as a Z-up USDZ.

Used when Blender is busy. Coordinates match venue-rooftop.usdz:
pits at (0.5, 1.5) and (5.5, -2.5), bowl rim near Z=0.64.
Flame meshes are named RooftopFlame* so the app can hide them.
"""
from __future__ import annotations

import math
import os
import random

from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, UsdUtils, Vt

OUT = "/tmp/rooftop-fire.usdz"
PITS = (("A", 0.5, 1.5), ("B", 5.5, -2.5))


def material(stage, name, diffuse, emissive, roughness=0.6, opacity=1.0):
    mat = UsdShade.Material.Define(stage, f"/root/_materials/{name}")
    shader = UsdShade.Shader.Define(stage, f"/root/_materials/{name}/PreviewSurface")
    shader.CreateIdAttr("UsdPreviewSurface")
    shader.CreateInput("diffuseColor", Sdf.ValueTypeNames.Color3f).Set(Gf.Vec3f(*diffuse))
    shader.CreateInput("emissiveColor", Sdf.ValueTypeNames.Color3f).Set(Gf.Vec3f(*emissive))
    shader.CreateInput("roughness", Sdf.ValueTypeNames.Float).Set(roughness)
    shader.CreateInput("metallic", Sdf.ValueTypeNames.Float).Set(0.0)
    shader.CreateInput("opacity", Sdf.ValueTypeNames.Float).Set(opacity)
    mat.CreateSurfaceOutput().ConnectToSource(shader.ConnectableAPI(), "surface")
    return mat


def bind(prim, mat):
    UsdShade.MaterialBindingAPI(prim).Bind(mat)


def mesh(stage, path, points, counts, indices, mat):
    geom = UsdGeom.Mesh.Define(stage, path)
    geom.CreatePointsAttr(Vt.Vec3fArray([Gf.Vec3f(*p) for p in points]))
    geom.CreateFaceVertexCountsAttr(Vt.IntArray(counts))
    geom.CreateFaceVertexIndicesAttr(Vt.IntArray(indices))
    geom.CreateSubdivisionSchemeAttr("none")
    bind(geom.GetPrim(), mat)
    return geom


def cylinder(stage, path, cx, cy, z, radius, depth, mat, sides=20):
    points = []
    counts = []
    indices = []
    hz = depth * 0.5
    for ring_z in (z - hz, z + hz):
        for i in range(sides):
            ang = i * math.tau / sides
            points.append((cx + math.cos(ang) * radius, cy + math.sin(ang) * radius, ring_z))
    bottom_center = len(points)
    points.append((cx, cy, z - hz))
    top_center = len(points)
    points.append((cx, cy, z + hz))
    for i in range(sides):
        j = (i + 1) % sides
        counts.append(4)
        indices.extend([i, j, sides + j, sides + i])
        counts.append(3)
        indices.extend([bottom_center, j, i])
        counts.append(3)
        indices.extend([top_center, sides + i, sides + j])
    return mesh(stage, path, points, counts, indices, mat)


def ico(stage, path, cx, cy, cz, radius, mat, squash=0.5):
    # Octahedron is enough for a charcoal lump.
    pts = [
        (cx, cy, cz + radius * squash),
        (cx, cy, cz - radius * squash),
        (cx + radius, cy, cz),
        (cx - radius, cy, cz),
        (cx, cy + radius, cz),
        (cx, cy - radius, cz),
    ]
    faces = [
        (0, 2, 4), (0, 4, 3), (0, 3, 5), (0, 5, 2),
        (1, 4, 2), (1, 3, 4), (1, 5, 3), (1, 2, 5),
    ]
    counts = [3] * len(faces)
    indices = [i for face in faces for i in face]
    return mesh(stage, path, pts, counts, indices, mat)


def flame(stage, path, origin, yaw, height, width, lean, mat):
    rings = 7
    sides = 6
    ox, oy, oz = origin
    points = []
    for ring in range(rings):
        t = ring / (rings - 1)
        radius = width * (1.0 - t) ** 1.15 * (0.55 + 0.45 * math.sin(t * math.pi))
        z = oz + height * t
        bend = lean * (t ** 1.4)
        cx = ox + math.cos(yaw) * bend
        cy = oy + math.sin(yaw) * bend
        if ring == rings - 1:
            points.append((cx, cy, z))
            continue
        for side in range(sides):
            ang = yaw + side * math.tau / sides
            points.append((
                cx + math.cos(ang) * radius,
                cy + math.sin(ang) * radius * 0.72,
                z,
            ))
    counts = []
    indices = []
    for ring in range(rings - 2):
        for side in range(sides):
            a = ring * sides + side
            b = ring * sides + (side + 1) % sides
            c = (ring + 1) * sides + (side + 1) % sides
            d = (ring + 1) * sides + side
            counts.append(4)
            indices.extend([a, b, c, d])
    tip = len(points) - 1
    base = (rings - 2) * sides
    for side in range(sides):
        counts.append(3)
        indices.extend([base + side, base + (side + 1) % sides, tip])
    return mesh(stage, path, points, counts, indices, mat)


def main():
    stage = Usd.Stage.CreateNew("/tmp/rooftop-fire.usda")
    UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.z)
    UsdGeom.SetStageMetersPerUnit(stage, 1.0)
    root = UsdGeom.Xform.Define(stage, "/root")
    stage.SetDefaultPrim(root.GetPrim())
    UsdGeom.Scope.Define(stage, "/root/_materials")

    mats = {
        "charcoal": material(stage, "RooftopCharcoal", (0.025, 0.016, 0.012), (0.22, 0.04, 0.01), 0.96),
        "ember": material(stage, "RooftopEmberGlow", (0.28, 0.05, 0.01), (4.8, 1.4, 0.18), 0.82),
        "core": material(stage, "RooftopFlameCore", (1.0, 0.78, 0.28), (8.0, 5.4, 1.6), 0.28, 0.78),
        "mid": material(stage, "RooftopFlameMid", (1.0, 0.40, 0.06), (6.2, 1.8, 0.18), 0.32, 0.58),
        "outer": material(stage, "RooftopFlameOuter", (0.90, 0.18, 0.03), (4.4, 0.7, 0.08), 0.38, 0.40),
        "tip": material(stage, "RooftopFlameTip", (0.62, 0.10, 0.02), (2.6, 0.28, 0.04), 0.42, 0.24),
    }
    rng = random.Random(4)
    tongues = (
        (0.00, 0.78, 0.11, 0.00, "core"),
        (0.70, 0.70, 0.10, 0.04, "mid"),
        (1.40, 0.62, 0.09, -0.03, "outer"),
        (2.10, 0.74, 0.10, 0.05, "mid"),
        (2.80, 0.58, 0.08, -0.04, "tip"),
        (3.50, 0.66, 0.09, 0.03, "core"),
        (4.20, 0.52, 0.07, -0.02, "outer"),
        (4.90, 0.60, 0.08, 0.04, "mid"),
        (5.60, 0.46, 0.06, 0.00, "tip"),
    )
    for tag, cx, cy in PITS:
        cylinder(stage, f"/root/RooftopEmberBed_{tag}", cx, cy, 0.615, 0.40, 0.05, mats["charcoal"])
        for i in range(18):
            ang = rng.random() * math.tau
            rad = rng.random() * 0.30
            mat = mats["ember"] if i % 2 == 0 else mats["charcoal"]
            ico(
                stage,
                f"/root/RooftopCoal_{tag}_{i}",
                cx + math.cos(ang) * rad,
                cy + math.sin(ang) * rad,
                0.655,
                0.028 + rng.random() * 0.028,
                mat,
            )
        for i, (yaw, height, width, lean, key) in enumerate(tongues):
            flame(
                stage,
                f"/root/RooftopFlame_{tag}_{i}",
                (cx + math.cos(yaw) * 0.06, cy + math.sin(yaw) * 0.06, 0.66),
                yaw,
                height,
                width,
                lean,
                mats[key],
            )
    stage.GetRootLayer().Save()
    UsdUtils.CreateNewUsdzPackage("/tmp/rooftop-fire.usda", OUT)
    print("wrote", OUT, os.path.getsize(OUT))


if __name__ == "__main__":
    main()
