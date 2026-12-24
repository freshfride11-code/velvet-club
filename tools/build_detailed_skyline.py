#!/usr/bin/env python3
"""Author detailed skyline towers that replace the blocky venue boxes."""
from __future__ import annotations

import math
import os
import random

import bpy

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.environ.get(
    "SKYLINE_SOURCE_ASSETS",
    os.path.join(ROOT, "Velvet Club", "Assets3D"),
)
PBR = "/tmp/pbr-src"
OUT = "/tmp/detailed-skyline"
os.makedirs(OUT, exist_ok=True)


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def load_img(path, non_color=False):
    img = bpy.data.images.load(path, check_existing=True)
    if non_color:
        img.colorspace_settings.name = "Non-Color"
    img.pack()
    return img


def principled(mat):
    mat.use_nodes = True
    node = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if node is None:
        node = mat.node_tree.nodes.new("ShaderNodeBsdfPrincipled")
        out = next((n for n in mat.node_tree.nodes if n.type == "OUTPUT_MATERIAL"), None)
        if out is None:
            out = mat.node_tree.nodes.new("ShaderNodeOutputMaterial")
        mat.node_tree.links.new(node.outputs[0], out.inputs[0])
    return node


def make_mat(name, spec, tint, metallic=0.0, roughness=0.55, scale=3.5,
             emission=None, emit=0.0, alpha=1.0, coat=0.0):
    mat = bpy.data.materials.new(name)
    node = principled(mat)
    nt = mat.node_tree
    node.inputs["Metallic"].default_value = metallic
    node.inputs["Roughness"].default_value = roughness
    node.inputs["Base Color"].default_value = (*tint, 1)
    node.inputs["Alpha"].default_value = alpha
    if coat and "Coat Weight" in node.inputs:
        node.inputs["Coat Weight"].default_value = coat
        node.inputs["Coat Roughness"].default_value = 0.06
    if emission is not None:
        if "Emission Color" in node.inputs:
            node.inputs["Emission Color"].default_value = (*emission, 1)
        if "Emission Strength" in node.inputs:
            node.inputs["Emission Strength"].default_value = emit
    if spec:
        diff = os.path.join(PBR, spec, f"{spec}_diff_1k.jpg")
        nor = os.path.join(PBR, spec, f"{spec}_nor_gl_1k.jpg")
        if os.path.isfile(diff):
            tex = nt.nodes.new("ShaderNodeTexImage")
            tex.image = load_img(diff)
            mapping = nt.nodes.new("ShaderNodeMapping")
            mapping.inputs["Scale"].default_value = (scale, scale, scale)
            coord = nt.nodes.new("ShaderNodeTexCoord")
            nt.links.new(coord.outputs["UV"], mapping.inputs["Vector"])
            nt.links.new(mapping.outputs["Vector"], tex.inputs["Vector"])
            mix = nt.nodes.new("ShaderNodeMix")
            mix.data_type = "RGBA"
            mix.blend_type = "MULTIPLY"
            mix.inputs["Factor"].default_value = 0.82
            mix.inputs["B"].default_value = (*tint, 1)
            nt.links.new(tex.outputs["Color"], mix.inputs["A"])
            nt.links.new(mix.outputs["Result"], node.inputs["Base Color"])
            if os.path.isfile(nor):
                ntex = nt.nodes.new("ShaderNodeTexImage")
                ntex.image = load_img(nor, True)
                nt.links.new(mapping.outputs["Vector"], ntex.inputs["Vector"])
                nmap = nt.nodes.new("ShaderNodeNormalMap")
                nt.links.new(ntex.outputs["Color"], nmap.inputs["Color"])
                nt.links.new(nmap.outputs["Normal"], node.inputs["Normal"])
    if alpha < 1:
        mat.blend_method = "BLEND"
    return mat


def box(name, loc, size, mat, uv=False):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = size
    bpy.ops.object.transform_apply(scale=True)
    obj.data.materials.append(mat)
    if uv:
        bpy.ops.object.mode_set(mode="EDIT")
        bpy.ops.mesh.select_all(action="SELECT")
        bpy.ops.uv.smart_project(angle_limit=66, island_margin=0.02)
        bpy.ops.object.mode_set(mode="OBJECT")
    return obj


def cyl(name, loc, radius, depth, mat):
    bpy.ops.mesh.primitive_cylinder_add(radius=radius, depth=depth, location=loc, vertices=10)
    obj = bpy.context.active_object
    obj.name = name
    obj.data.materials.append(mat)
    return obj


def cluster_towers(obj, cell=7.0):
    mw = obj.matrix_world
    pts = [mw @ v.co for v in obj.data.vertices]
    buckets = {}
    for p in pts:
        key = (int(math.floor(p.x / cell)), int(math.floor(p.y / cell)))
        buckets.setdefault(key, []).append(p)
    towers = []
    for group in buckets.values():
        xs = [p.x for p in group]
        ys = [p.y for p in group]
        zs = [p.z for p in group]
        sx = max(xs) - min(xs)
        sy = max(ys) - min(ys)
        sz = max(zs) - min(zs)
        if max(sx, sy) < 3.5 or sz < 8:
            continue
        towers.append({
            "cx": (min(xs) + max(xs)) * 0.5,
            "cy": (min(ys) + max(ys)) * 0.5,
            "z0": min(zs),
            "z1": max(zs),
            "sx": max(sx * 0.90, 6.0),
            "sy": max(sy * 0.90, 6.0),
        })
    return towers


def build_tower(prefix, tower, mats, rng):
    cx, cy = tower["cx"], tower["cy"]
    z0, z1 = tower["z0"], tower["z1"]
    sx, sy = tower["sx"], tower["sy"]
    height = max(z1 - z0, 12.0)
    box(f"{prefix}_shaft", (cx, cy, z0 + height * 0.5), (sx, sy, height), rng.choice(mats["bodies"]), uv=True)
    box(f"{prefix}_plinth", (cx, cy, z0 + 0.45), (sx + 0.55, sy + 0.55, 0.9), mats["stone"], uv=True)
    box(f"{prefix}_cornice", (cx, cy, z1 - 0.25), (sx + 0.45, sy + 0.45, 0.38), mats["trim"])
    floors = max(4, int(height / 3.15))
    for i in range(floors):
        z = z0 + 1.6 + i * ((height - 2.8) / max(floors, 1))
        box(f"{prefix}_ledge_{i}", (cx, cy, z), (sx + 0.22, sy + 0.22, 0.14), mats["trim"])
    cols_x = max(2, int(sx / 2.2))
    cols_y = max(2, int(sy / 2.2))
    rows = max(3, int((height - 3.4) / 2.55))
    for row in range(rows):
        z = z0 + 2.15 + row * 2.5
        if z > z1 - 1.8:
            continue
        for col in range(cols_y):
            t = (col + 0.5) / cols_y - 0.5
            lit = rng.random()
            mat = mats["warm"] if lit > 0.42 else (mats["cool"] if lit > 0.18 else mats["glass"])
            y = cy + t * sy * 0.78
            for side in (-1.0, 1.0):
                x = cx + side * (sx * 0.5 + 0.02)
                box(f"{prefix}_wx", (x, y, z), (0.12, 1.18, 1.58), mat)
                box(f"{prefix}_mx", (x + side * 0.03, y, z), (0.04, 0.05, 1.58), mats["mullion"])
        for col in range(cols_x):
            t = (col + 0.5) / cols_x - 0.5
            lit = rng.random()
            mat = mats["warm"] if lit > 0.42 else (mats["cool"] if lit > 0.18 else mats["glass"])
            x = cx + t * sx * 0.78
            for side in (-1.0, 1.0):
                y = cy + side * (sy * 0.5 + 0.02)
                box(f"{prefix}_wy", (x, y, z), (1.18, 0.12, 1.58), mat)
    box(f"{prefix}_parapet", (cx, cy, z1 + 0.42), (sx + 0.18, sy + 0.18, 0.84), mats["stone"], uv=True)
    box(f"{prefix}_pent", (cx - sx * 0.08, cy, z1 + 1.55), (sx * 0.36, sy * 0.34, 1.7), mats["bodies"][0], uv=True)
    box(f"{prefix}_hvac", (cx + sx * 0.22, cy + sy * 0.12, z1 + 1.15), (1.4, 1.1, 0.7), mats["metal"])
    cyl(f"{prefix}_ant", (cx + sx * 0.18, cy - sy * 0.16, z1 + 3.5), 0.06, 3.4, mats["metal"])


def materials():
    return {
        "bodies": [
            make_mat("TowerConcrete", "concrete_wall_007", (0.10, 0.09, 0.11), scale=2.8, roughness=0.72),
            make_mat("TowerBrick", "brick_4", (0.16, 0.08, 0.06), scale=3.4, roughness=0.68),
            make_mat("TowerStone", "plaster_brick_01", (0.11, 0.10, 0.12), scale=2.6, roughness=0.64),
            make_mat("TowerPlaster", "painted_plaster_wall", (0.09, 0.08, 0.12), scale=2.4, roughness=0.70),
        ],
        "stone": make_mat("TowerPlinth", "concrete_wall_007", (0.07, 0.065, 0.07), scale=3.0, roughness=0.74),
        "trim": make_mat("TowerTrim", "metal_plate", (0.06, 0.055, 0.06), metallic=0.55, roughness=0.34, scale=2.0),
        "metal": make_mat("TowerMetal", "metal_plate", (0.22, 0.23, 0.25), metallic=0.9, roughness=0.24),
        "mullion": make_mat("TowerMullion", None, (0.03, 0.03, 0.035), metallic=0.75, roughness=0.26),
        "warm": make_mat("TowerWinWarm", None, (1.0, 0.72, 0.34), emission=(1.0, 0.62, 0.22), emit=14.0, roughness=0.14),
        "cool": make_mat("TowerWinCool", None, (0.42, 0.66, 1.0), emission=(0.28, 0.55, 1.0), emit=9.0, roughness=0.12),
        "glass": make_mat("TowerGlass", None, (0.03, 0.045, 0.06), roughness=0.04, metallic=0.18, alpha=0.55, coat=1.0),
    }


def join_by_material():
    groups = {}
    for obj in list(bpy.data.objects):
        if obj.type != "MESH" or not obj.data.materials:
            continue
        groups.setdefault(obj.data.materials[0].name, []).append(obj)
    for mat_name, objs in groups.items():
        if len(objs) < 2:
            continue
        bpy.ops.object.select_all(action="DESELECT")
        for obj in objs:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        bpy.ops.object.join()
        objs[0].name = mat_name


def export_usd(path):
    join_by_material()
    bpy.ops.file.pack_all()
    bpy.ops.wm.usd_export(
        filepath=path,
        export_materials=True,
        generate_preview_surface=True,
        export_textures=True,
        export_uvmaps=True,
        export_normals=True,
        convert_orientation=True,
        export_global_forward_selection="Y",
        export_global_up_selection="Z",
        relative_paths=True,
    )


def measure(venue, skyline, cell):
    reset()
    bpy.ops.wm.usd_import(filepath=os.path.join(ASSETS, venue))
    towers = cluster_towers(bpy.data.objects[skyline], cell=cell)
    print(venue, "towers", len(towers), flush=True)
    for t in towers:
        print(" ", t, flush=True)
    return towers


def main():
    roof = measure("venue-rooftop.usdz", "RoofSkyline", 7.0)
    street = measure("venue-street.usdz", "StreetSkyline", 8.0)

    reset()
    mats = materials()
    rng = random.Random(11)
    for i, tower in enumerate(roof):
        print("roof tower", i, flush=True)
        build_tower(f"RoofSkyline_{i:02d}", tower, mats, rng)
    export_usd(os.path.join(OUT, "skyline-rooftop.usdz"))
    print("wrote rooftop skyline", flush=True)

    reset()
    mats = materials()
    rng = random.Random(23)
    for i, tower in enumerate(street):
        print("street tower", i, flush=True)
        build_tower(f"StreetSkyline_{i:02d}", tower, mats, rng)
    export_usd(os.path.join(OUT, "skyline-street.usdz"))
    print("skyline assets ready", flush=True)


if __name__ == "__main__":
    main()
