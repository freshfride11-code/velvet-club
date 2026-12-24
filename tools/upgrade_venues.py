#!/usr/bin/env python3
"""Apply mobile PBR texture sets to Street, Rooftop and Club USDZ files."""
from __future__ import annotations

import os
import shutil

import bpy

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "Velvet Club", "Assets3D")
LOOK = os.path.join(ROOT, "Velvet Club", "AssetsLook")
PBR = "/tmp/pbr-src"
WORK = "/tmp/venue-upgrade"
os.makedirs(WORK, exist_ok=True)


def pbr_path(spec: str, kind: str) -> str | None:
    folder = os.path.join(PBR, spec)
    name = f"{spec}_{kind}_1k.jpg"
    path = os.path.join(folder, name)
    return path if os.path.isfile(path) else None


def load_image(path: str, non_color=False):
    img = bpy.data.images.load(path, check_existing=True)
    if non_color:
        img.colorspace_settings.name = "Non-Color"
    return img


def ensure_uv(obj):
    if obj.type != "MESH":
        return
    mesh = obj.data
    if mesh.uv_layers:
        return
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=66.0, island_margin=0.02)
    bpy.ops.object.mode_set(mode="OBJECT")
    obj.select_set(False)


def principled(mat):
    mat.use_nodes = True
    nt = mat.node_tree
    node = next((n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if node is None:
        node = nt.nodes.new("ShaderNodeBsdfPrincipled")
        out = next((n for n in nt.nodes if n.type == "OUTPUT_MATERIAL"), None)
        if out is None:
            out = nt.nodes.new("ShaderNodeOutputMaterial")
        nt.links.new(node.outputs[0], out.inputs[0])
    return node


def clear_input_links(nt, node, input_name):
    sock = node.inputs.get(input_name)
    if sock is None:
        return
    for link in list(sock.links):
        nt.links.remove(link)


def apply_maps(mat, spec, tint=None, roughness=None, metallic=None, scale=4.0,
               emission=None, emission_strength=0.0, alpha=None, coat=None):
    node = principled(mat)
    nt = mat.node_tree
    diff = pbr_path(spec, "diff")
    nor = pbr_path(spec, "nor_gl")
    rough = pbr_path(spec, "rough")
    ao = pbr_path(spec, "ao")

    texcoord = nt.nodes.new("ShaderNodeTexCoord")
    mapping = nt.nodes.new("ShaderNodeMapping")
    mapping.inputs["Scale"].default_value = (scale, scale, scale)
    nt.links.new(texcoord.outputs["UV"], mapping.inputs["Vector"])

    if diff:
        img = nt.nodes.new("ShaderNodeTexImage")
        img.image = load_image(diff)
        nt.links.new(mapping.outputs["Vector"], img.inputs["Vector"])
        colour_out = img.outputs["Color"]
        if ao:
            ao_img = nt.nodes.new("ShaderNodeTexImage")
            ao_img.image = load_image(ao, non_color=True)
            nt.links.new(mapping.outputs["Vector"], ao_img.inputs["Vector"])
            mix = nt.nodes.new("ShaderNodeMix")
            mix.data_type = "RGBA"
            mix.blend_type = "MULTIPLY"
            mix.inputs["Factor"].default_value = 0.65
            nt.links.new(colour_out, mix.inputs["A"])
            nt.links.new(ao_img.outputs["Color"], mix.inputs["B"])
            colour_out = mix.outputs["Result"]
        if tint:
            tint_mix = nt.nodes.new("ShaderNodeMix")
            tint_mix.data_type = "RGBA"
            tint_mix.blend_type = "MULTIPLY"
            tint_mix.inputs["Factor"].default_value = 0.55
            tint_mix.inputs["B"].default_value = (*tint, 1)
            nt.links.new(colour_out, tint_mix.inputs["A"])
            colour_out = tint_mix.outputs["Result"]
        clear_input_links(nt, node, "Base Color")
        nt.links.new(colour_out, node.inputs["Base Color"])
    elif tint:
        node.inputs["Base Color"].default_value = (*tint, 1)

    if nor:
        nimg = nt.nodes.new("ShaderNodeTexImage")
        nimg.image = load_image(nor, non_color=True)
        nt.links.new(mapping.outputs["Vector"], nimg.inputs["Vector"])
        nmap = nt.nodes.new("ShaderNodeNormalMap")
        nt.links.new(nimg.outputs["Color"], nmap.inputs["Color"])
        clear_input_links(nt, node, "Normal")
        nt.links.new(nmap.outputs["Normal"], node.inputs["Normal"])

    if rough:
        rimg = nt.nodes.new("ShaderNodeTexImage")
        rimg.image = load_image(rough, non_color=True)
        nt.links.new(mapping.outputs["Vector"], rimg.inputs["Vector"])
        clear_input_links(nt, node, "Roughness")
        nt.links.new(rimg.outputs["Color"], node.inputs["Roughness"])
    elif roughness is not None:
        node.inputs["Roughness"].default_value = roughness

    if metallic is not None:
        node.inputs["Metallic"].default_value = metallic
    if coat is not None and "Coat Weight" in node.inputs:
        node.inputs["Coat Weight"].default_value = coat
        if "Coat Roughness" in node.inputs:
            node.inputs["Coat Roughness"].default_value = 0.06
    if emission is not None:
        if "Emission Color" in node.inputs:
            node.inputs["Emission Color"].default_value = (*emission, 1)
        if "Emission Strength" in node.inputs:
            node.inputs["Emission Strength"].default_value = emission_strength
    if alpha is not None:
        node.inputs["Alpha"].default_value = alpha
        mat.blend_method = "BLEND"
        mat.shadow_method = "HASHED"
        if hasattr(mat, "use_screen_refraction"):
            mat.use_screen_refraction = True


def apply_image(mat, path, emission=False, strength=4.0, roughness=0.35, metallic=0.0):
    node = principled(mat)
    nt = mat.node_tree
    img = nt.nodes.new("ShaderNodeTexImage")
    img.image = load_image(path)
    clear_input_links(nt, node, "Base Color")
    nt.links.new(img.outputs["Color"], node.inputs["Base Color"])
    node.inputs["Roughness"].default_value = roughness
    node.inputs["Metallic"].default_value = metallic
    if emission:
        if "Emission Color" in node.inputs:
            clear_input_links(nt, node, "Emission Color")
            nt.links.new(img.outputs["Color"], node.inputs["Emission Color"])
        if "Emission Strength" in node.inputs:
            node.inputs["Emission Strength"].default_value = strength


def classify(name: str) -> str:
    n = name.lower()
    rules = [
        ("wetasphalt", "asphalt"),
        ("asphalt", "asphalt"),
        ("roadpaint", "keep"),
        ("sidewalk", "concrete"),
        ("curbstone", "stone"),
        ("stonedark", "stone"),
        ("facadebrick", "brick"),
        ("brick", "brick"),
        ("facadestone", "stone"),
        ("facadeconcrete", "concrete"),
        ("facadestucco", "plaster"),
        ("facadeglass", "glass"),
        ("tower", "concrete"),
        ("glass", "glass"),
        ("window", "window"),
        ("neon", "keep"),
        ("carpaint", "carpaint"),
        ("chrome", "chrome"),
        ("goldtrim", "gold"),
        ("brass", "gold"),
        ("floordark", "marble"),
        ("tile_", "marble"),
        ("dance", "marble"),
        ("walldark", "ribbed"),
        ("wallpanel", "ribbed"),
        ("sofavelvet", "velvet"),
        ("sofalvelvet", "velvet"),
        ("velvet", "velvet"),
        ("leather", "leather"),
        ("seatleather", "leather"),
        ("poolwater", "pool"),
        ("pooltile", "marbletile"),
        ("deckwood", "wetstone"),
        ("fabric", "velvet"),
        ("wood", "wood"),
        ("leaf", "keep"),
        ("palm", "keep"),
        ("bark", "keep"),
        ("soil", "keep"),
        ("contactshadow", "keep"),
        ("ledwall", "led"),
        ("ledvisual", "led"),
        ("interior", "window"),
        ("matteblack", "metalplate"),
        ("trimdark", "metalplate"),
    ]
    for key, kind in rules:
        if key in n:
            return kind
    return "generic"


def upgrade_material(mat, venue: str):
    kind = classify(mat.name)
    if kind == "keep":
        node = principled(mat)
        if "neon" in mat.name.lower() or "window" in mat.name.lower():
            colour = node.inputs["Base Color"].default_value
            if "Emission Color" in node.inputs:
                node.inputs["Emission Color"].default_value = colour
            if "Emission Strength" in node.inputs:
                node.inputs["Emission Strength"].default_value = max(
                    node.inputs["Emission Strength"].default_value, 4.0
                )
        return
    if kind == "asphalt":
        apply_maps(mat, "asphalt_02", tint=(0.08, 0.08, 0.10), metallic=0.08,
                   scale=18.0, coat=0.85)
        principled(mat).inputs["Roughness"].default_value = 0.18
    elif kind == "concrete":
        apply_maps(mat, "concrete_wall_007", scale=8.0, roughness=0.62, metallic=0.0)
    elif kind == "brick":
        apply_maps(mat, "brick_4", scale=6.0, roughness=0.7, metallic=0.0)
    elif kind == "stone":
        apply_maps(mat, "plaster_brick_01", scale=5.0, roughness=0.55, metallic=0.0)
    elif kind == "plaster":
        apply_maps(mat, "painted_plaster_wall", scale=4.0, roughness=0.58, metallic=0.0)
    elif kind == "glass":
        node = principled(mat)
        node.inputs["Base Color"].default_value = (0.55, 0.72, 0.82, 1)
        node.inputs["Roughness"].default_value = 0.04
        node.inputs["Metallic"].default_value = 0.0
        node.inputs["Alpha"].default_value = 0.22
        if "Transmission Weight" in node.inputs:
            node.inputs["Transmission Weight"].default_value = 0.85
        mat.blend_method = "BLEND"
    elif kind == "window":
        node = principled(mat)
        colour = tuple(node.inputs["Base Color"].default_value)
        if "Emission Color" in node.inputs:
            node.inputs["Emission Color"].default_value = colour
        if "Emission Strength" in node.inputs:
            node.inputs["Emission Strength"].default_value = 6.0
        node.inputs["Roughness"].default_value = 0.2
    elif kind == "carpaint":
        node = principled(mat)
        node.inputs["Metallic"].default_value = 0.16
        node.inputs["Roughness"].default_value = 0.14
        if "Coat Weight" in node.inputs:
            node.inputs["Coat Weight"].default_value = 1.0
            node.inputs["Coat Roughness"].default_value = 0.04
    elif kind == "chrome":
        node = principled(mat)
        node.inputs["Metallic"].default_value = 1.0
        node.inputs["Roughness"].default_value = 0.08
    elif kind == "gold":
        apply_maps(mat, "metal_plate", tint=(0.95, 0.74, 0.28), metallic=1.0,
                   roughness=0.22, scale=3.0)
    elif kind == "marble":
        path = os.path.join(LOOK, "club-marble.jpg")
        apply_image(mat, path, roughness=0.06, metallic=0.18)
        if "Coat Weight" in principled(mat).inputs:
            principled(mat).inputs["Coat Weight"].default_value = 0.7
    elif kind == "ribbed":
        path = os.path.join(LOOK, "club-ribbed.jpg")
        apply_image(mat, path, roughness=0.48, metallic=0.08)
    elif kind == "velvet":
        apply_maps(mat, "velour_velvet", scale=3.5, roughness=0.72, metallic=0.0)
    elif kind == "leather":
        apply_maps(mat, "fabric_leather_01", scale=3.0, roughness=0.45, metallic=0.0)
    elif kind == "pool":
        node = principled(mat)
        node.inputs["Base Color"].default_value = (0.05, 0.55, 0.62, 1)
        node.inputs["Roughness"].default_value = 0.04
        node.inputs["Metallic"].default_value = 0.0
        node.inputs["Alpha"].default_value = 0.78
        if "Emission Color" in node.inputs:
            node.inputs["Emission Color"].default_value = (0.05, 0.85, 0.9, 1)
        if "Emission Strength" in node.inputs:
            node.inputs["Emission Strength"].default_value = 3.5
        if "Transmission Weight" in node.inputs:
            node.inputs["Transmission Weight"].default_value = 0.55
        mat.blend_method = "BLEND"
    elif kind == "marbletile":
        apply_maps(mat, "marble_tiles", tint=(0.2, 0.55, 0.58), scale=6.0,
                   roughness=0.18, metallic=0.05, coat=0.4)
    elif kind == "wetstone":
        apply_maps(mat, "concrete_wall_007", tint=(0.18, 0.16, 0.15), scale=10.0,
                   roughness=0.22, metallic=0.04, coat=0.7)
    elif kind == "wood":
        apply_maps(mat, "wood_floor", scale=4.0, roughness=0.4, metallic=0.0)
    elif kind == "led":
        path = os.path.join(LOOK, "led-wall.png")
        apply_image(mat, path, emission=True, strength=8.0, roughness=0.25)
    elif kind == "metalplate":
        apply_maps(mat, "metal_plate", tint=(0.08, 0.08, 0.1), scale=5.0,
                   roughness=0.35, metallic=0.7)
    else:
        node = principled(mat)
        node.inputs["Metallic"].default_value = min(
            node.inputs["Metallic"].default_value, 0.15
        )
        if venue == "street" and "facade" in mat.name.lower():
            apply_maps(mat, "painted_plaster_wall", scale=4.0)


def lift_if_needed(name_substr: str, dz: float):
    for obj in bpy.data.objects:
        if obj.type == "MESH" and name_substr.lower() in obj.name.lower():
            obj.location.z += dz


def upgrade_file(filename: str, venue: str):
    src = os.path.join(ASSETS, filename)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.usd_import(filepath=src)
    for obj in list(bpy.data.objects):
        ensure_uv(obj)
    for mat in bpy.data.materials:
        upgrade_material(mat, venue)
    if venue == "street":
        lift_if_needed("StreetCars", 0.08)
    out = os.path.join(WORK, filename)
    bpy.ops.wm.usd_export(
        filepath=out,
        export_materials=True,
        generate_preview_surface=True,
        export_textures=True,
        export_uvmaps=True,
        export_normals=True,
        export_animation=False,
        convert_orientation=True,
        export_global_forward_selection="Y",
        export_global_up_selection="Z",
        relative_paths=True,
    )
    shutil.copy2(out, src)
    print("upgraded", filename, "->", os.path.getsize(src))


def main():
    upgrade_file("venue-street.usdz", "street")
    upgrade_file("venue-rooftop.usdz", "rooftop")
    upgrade_file("velvet-club-opt.usdz", "club")


if __name__ == "__main__":
    main()
