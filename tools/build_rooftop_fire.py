#!/usr/bin/env python3
"""Author glowing ember beds and layered fire for the two rooftop pits.

Coordinates are the venue USDZ contract: Z-up, metres. Pit centres match
the Ember subsets at (0.5, 1.5) and (5.5, -2.5). Flame tongues are named
RooftopFlame so the app can hide them and play live particles instead.
"""
from __future__ import annotations

import math
import os
import random

import bpy

OUT = "/tmp/rooftop-fire.usdz"
PITS = (("A", 0.5, 1.5), ("B", 5.5, -2.5))


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def principled(mat):
    mat.use_nodes = True
    return next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")


def make_mat(name, colour, emit, strength, roughness=0.7, alpha=1.0):
    mat = bpy.data.materials.new(name)
    node = principled(mat)
    node.inputs["Base Color"].default_value = (*colour, 1)
    node.inputs["Roughness"].default_value = roughness
    node.inputs["Metallic"].default_value = 0.0
    node.inputs["Alpha"].default_value = alpha
    if "Emission Color" in node.inputs:
        node.inputs["Emission Color"].default_value = (*emit, 1)
    if "Emission Strength" in node.inputs:
        node.inputs["Emission Strength"].default_value = strength
    if alpha < 1:
        mat.blend_method = "BLEND"
        if hasattr(mat, "shadow_method"):
            mat.shadow_method = "NONE"
        if hasattr(mat, "use_backface_culling"):
            mat.use_backface_culling = False
    return mat


def link_mesh(name, mesh, mat, location):
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.location = location
    mesh.materials.append(mat)
    return obj


def flame_tongue(name, mat, origin, yaw, height, width, lean, rng):
    """A tapered, slightly bent flame tongue, not a flat triangle."""
    rings = 7
    sides = 6
    verts = []
    faces = []
    for ring in range(rings):
        t = ring / (rings - 1)
        radius = width * (1.0 - t) ** 1.15 * (0.55 + 0.45 * math.sin(t * math.pi))
        z = height * t
        bend = lean * (t ** 1.4)
        wobble = 0.012 * math.sin(t * 9.0 + yaw)
        cx = math.cos(yaw) * bend + wobble
        cy = math.sin(yaw) * bend
        if ring == rings - 1:
            verts.append((cx, cy, z))
            continue
        for side in range(sides):
            ang = yaw + side * math.tau / sides
            verts.append((
                cx + math.cos(ang) * radius,
                cy + math.sin(ang) * radius * 0.72,
                z,
            ))
    for ring in range(rings - 2):
        for side in range(sides):
            a = ring * sides + side
            b = ring * sides + (side + 1) % sides
            c = (ring + 1) * sides + (side + 1) % sides
            d = (ring + 1) * sides + side
            faces.append((a, b, c, d))
    tip = len(verts) - 1
    base = (rings - 2) * sides
    for side in range(sides):
        faces.append((base + side, base + (side + 1) % sides, tip))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = link_mesh(name, mesh, mat, origin)
    obj.rotation_euler[2] = rng.random() * 0.4
    return obj


def build_pit(tag, cx, cy, mats, rng):
    bpy.ops.mesh.primitive_cylinder_add(
        radius=0.40, depth=0.05, location=(cx, cy, 0.615), vertices=22)
    bed = bpy.context.active_object
    bed.name = f"RooftopEmberBed_{tag}"
    bed.data.materials.append(mats["charcoal"])

    for i in range(18):
        ang = rng.random() * math.tau
        rad = rng.random() * 0.30
        bpy.ops.mesh.primitive_ico_sphere_add(
            radius=0.028 + rng.random() * 0.028,
            location=(cx + math.cos(ang) * rad, cy + math.sin(ang) * rad, 0.655),
            subdivisions=1,
        )
        coal = bpy.context.active_object
        coal.name = f"RooftopCoal_{tag}_{i}"
        coal.scale = (1.05, 0.85, 0.48)
        bpy.ops.object.transform_apply(scale=True)
        coal.data.materials.append(mats["ember"] if i % 2 == 0 else mats["charcoal"])

    tongues = (
        (0.00, 0.78, 0.11, 0.00, mats["flame_core"]),
        (0.70, 0.70, 0.10, 0.04, mats["flame_mid"]),
        (1.40, 0.62, 0.09, -0.03, mats["flame_outer"]),
        (2.10, 0.74, 0.10, 0.05, mats["flame_mid"]),
        (2.80, 0.58, 0.08, -0.04, mats["flame_tip"]),
        (3.50, 0.66, 0.09, 0.03, mats["flame_core"]),
        (4.20, 0.52, 0.07, -0.02, mats["flame_outer"]),
        (4.90, 0.60, 0.08, 0.04, mats["flame_mid"]),
        (5.60, 0.46, 0.06, 0.00, mats["flame_tip"]),
    )
    for i, (yaw, height, width, lean, mat) in enumerate(tongues):
        ox = cx + math.cos(yaw) * 0.06
        oy = cy + math.sin(yaw) * 0.06
        flame_tongue(
            f"RooftopFlame_{tag}_{i}",
            mat,
            (ox, oy, 0.66),
            yaw,
            height,
            width,
            lean,
            rng,
        )


def main():
    reset()
    rng = random.Random(4)
    mats = {
        "charcoal": make_mat("RooftopCharcoal", (0.025, 0.016, 0.012), (0.22, 0.04, 0.01), 0.6, 0.96),
        "ember": make_mat("RooftopEmberGlow", (0.28, 0.05, 0.01), (1.0, 0.32, 0.05), 10.0, 0.82),
        "flame_core": make_mat("RooftopFlameCore", (1.0, 0.78, 0.28), (1.0, 0.82, 0.32), 22.0, 0.28, 0.78),
        "flame_mid": make_mat("RooftopFlameMid", (1.0, 0.40, 0.06), (1.0, 0.36, 0.05), 14.0, 0.32, 0.58),
        "flame_outer": make_mat("RooftopFlameOuter", (0.90, 0.18, 0.03), (0.98, 0.20, 0.03), 8.0, 0.38, 0.40),
        "flame_tip": make_mat("RooftopFlameTip", (0.62, 0.10, 0.02), (0.78, 0.12, 0.02), 5.0, 0.42, 0.24),
    }
    for tag, cx, cy in PITS:
        build_pit(tag, cx, cy, mats, rng)
    bpy.ops.wm.usd_export(
        filepath=OUT,
        export_materials=True,
        generate_preview_surface=True,
        export_textures=False,
        export_normals=True,
        convert_orientation=True,
        export_global_forward_selection="Y",
        export_global_up_selection="Z",
    )
    print("wrote", OUT, os.path.getsize(OUT))


if __name__ == "__main__":
    main()
