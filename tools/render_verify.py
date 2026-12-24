#!/usr/bin/env python3
"""Re-import final USDZ files and render verification shots."""
from __future__ import annotations

import math
import os

import bpy
from mathutils import Euler, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "Velvet Club", "Assets3D")
SKY = os.path.join(ROOT, "Velvet Club", "VelvetDusk.skybox", "dusk.png")
OUT = "/opt/cursor/artifacts"
os.makedirs(OUT, exist_ok=True)


def look_at(obj, target):
    direction = Vector(target) - obj.location
    obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()


def setup_world():
    world = bpy.data.worlds.new("Dusk")
    bpy.context.scene.world = world
    world.use_nodes = True
    nt = world.node_tree
    nt.nodes.clear()
    env = nt.nodes.new("ShaderNodeTexEnvironment")
    env.image = bpy.data.images.load(SKY)
    bg = nt.nodes.new("ShaderNodeBackground")
    bg.inputs["Strength"].default_value = 1.05
    out = nt.nodes.new("ShaderNodeOutputWorld")
    nt.links.new(env.outputs["Color"], bg.inputs["Color"])
    nt.links.new(bg.outputs["Background"], out.inputs["Surface"])


def add_sun(energy=3.4, colour=(1.0, 0.62, 0.38), rot=(52, 0, 35)):
    light = bpy.data.lights.new("Sun", "SUN")
    light.energy = energy
    light.color = colour
    obj = bpy.data.objects.new("Sun", light)
    bpy.context.collection.objects.link(obj)
    obj.rotation_euler = Euler(tuple(math.radians(v) for v in rot))
    return obj


def add_point(name, loc, colour, energy):
    light = bpy.data.lights.new(name, "POINT")
    light.energy = energy
    light.color = colour
    obj = bpy.data.objects.new(name, light)
    bpy.context.collection.objects.link(obj)
    obj.location = loc
    return obj


def import_usd(path):
    # Blender's USD importer extracts every car atlas to the same
    # diffuse.jpg / orm.jpg / normal.jpg names and then reuses the
    # first image. Rename already-loaded maps so each car keeps its
    # own paint, glass, and ORM textures.
    for image in bpy.data.images:
        if image.name in ("diffuse.jpg", "orm.jpg", "normal.jpg", "alloy-spokes.jpg"):
            image.name = "kept-" + image.name
    before = set(bpy.data.objects)
    bpy.ops.wm.usd_import(filepath=path)
    return [obj for obj in bpy.data.objects if obj not in before]


def place_roots(objects, location, scale=1.0, yaw=0.0):
    holder = bpy.data.objects.new("PlacedAsset", None)
    bpy.context.collection.objects.link(holder)
    for obj in objects:
        if obj.parent is None:
            obj.parent = holder
    holder.location = location
    holder.scale = (scale, scale, scale)
    holder.rotation_euler[2] = yaw
    return holder


def add_scale_figure(location):
    bpy.ops.mesh.primitive_cylinder_add(
        radius=0.16, depth=1.15, location=(location[0], location[1], 0.72))
    body = bpy.context.active_object
    mat = bpy.data.materials.new("ScaleBodyMat")
    mat.use_nodes = True
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (0.07, 0.07, 0.09, 1)
    bsdf.inputs["Roughness"].default_value = 0.55
    body.data.materials.append(mat)
    bpy.ops.mesh.primitive_uv_sphere_add(
        radius=0.13, location=(location[0], location[1], 1.52))
    head = bpy.context.active_object
    skin = bpy.data.materials.new("ScaleSkin")
    skin.use_nodes = True
    sbsdf = next(n for n in skin.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    sbsdf.inputs["Base Color"].default_value = (0.55, 0.36, 0.24, 1)
    head.data.materials.append(skin)


def render(path, cam, look, lens=28, res=(1600, 900)):
    cam_data = bpy.data.cameras.new("Cam")
    cam_data.lens = lens
    cam_obj = bpy.data.objects.new("Cam", cam_data)
    bpy.context.collection.objects.link(cam_obj)
    cam_obj.location = cam
    look_at(cam_obj, look)
    scene = bpy.context.scene
    scene.camera = cam_obj
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 32
    scene.cycles.use_denoising = True
    scene.render.resolution_x = res[0]
    scene.render.resolution_y = res[1]
    scene.render.filepath = path
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "Filmic"
    scene.view_settings.look = "Medium High Contrast"
    bpy.ops.render.render(write_still=True)
    print("WROTE", path, flush=True)


def place_car(kind, location, yaw=0.0):
    objects = import_usd(os.path.join(ASSETS, f"traffic-{kind}.usdz"))
    return place_roots(objects, location, yaw=yaw)


def dress_street_cars():
    # App parked z maps to Blender y = -z. Mix SUVs, sedans, coupes.
    place_car("luxury-suv", (-8.4, -4.05, 0.0), yaw=0.0)
    place_car("luxury-sedan", (-2.6, -4.05, 0.0), yaw=0.0)
    place_car("coupe", (3.4, -4.05, 0.0), yaw=0.0)
    place_car("supercar", (8.8, -9.95, 0.0), yaw=3.1416)
    place_car("suv", (-14.2, -9.95, 0.0), yaw=3.1416)


def shot_street_wide():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    import_usd(os.path.join(ASSETS, "venue-street.usdz"))
    dress_street_cars()
    setup_world()
    add_sun()
    add_point("Neon", (0.0, 3.2, 3.4), (1.0, 0.18, 0.55), 2200)
    add_point("Lamp", (5.5, -2.7, 5.4), (1.0, 0.72, 0.38), 1100)
    add_scale_figure((1.7, 1.5, 0.0))
    render(
        os.path.join(OUT, "velvet_street_wide_v2.png"),
        cam=(12.5, -11.5, 3.4),
        look=(0.0, 2.4, 2.6),
        lens=24,
    )


def shot_street_cars():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    import_usd(os.path.join(ASSETS, "venue-street.usdz"))
    place_car("luxury-suv", (-3.6, -4.15, 0.0), yaw=0.15)
    place_car("luxury-sedan", (1.4, -4.15, 0.0), yaw=0.05)
    place_car("coupe", (6.2, -4.15, 0.0), yaw=-0.08)
    place_car("supercar", (2.2, -9.7, 0.0), yaw=3.05)
    setup_world()
    add_sun(energy=3.0)
    add_point("Neon", (0.0, 3.1, 3.2), (1.0, 0.15, 0.55), 1800)
    add_point("Lamp", (-4.0, -2.7, 5.4), (1.0, 0.72, 0.38), 900)
    add_scale_figure((-6.4, -1.6, 0.0))
    render(
        os.path.join(OUT, "velvet_street_cars_variety.png"),
        cam=(8.6, -12.4, 2.15),
        look=(1.2, -4.4, 0.85),
        lens=28,
    )


def shot_street_close():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    import_usd(os.path.join(ASSETS, "venue-street.usdz"))
    car = import_usd(os.path.join(ASSETS, "traffic-supercar.usdz"))
    place_roots(car, (2.6, -3.4, 0.0), yaw=1.57)
    player = import_usd(os.path.join(ASSETS, "player-female-idle.usdz"))
    place_roots(player, (-1.35, 0.55, 0.0), yaw=3.14)
    setup_world()
    add_sun(energy=2.8)
    add_point("Neon", (0.0, 3.1, 3.2), (1.0, 0.15, 0.55), 2400)
    add_point("Lamp", (-4.0, -2.7, 5.4), (1.0, 0.72, 0.38), 900)
    render(
        os.path.join(OUT, "velvet_street_entrance_scale.png"),
        cam=(4.8, -7.6, 1.7),
        look=(-0.2, 1.8, 1.45),
        lens=30,
    )


def shot_rooftop():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    import_usd(os.path.join(ASSETS, "venue-rooftop.usdz"))
    setup_world()
    add_sun(energy=2.8, colour=(1.0, 0.58, 0.36), rot=(62, 0, 20))
    add_point("Pool", (-12.0, -2.0, 1.4), (0.15, 0.85, 0.95), 1600)
    add_point("Lantern", (2.0, 1.0, 1.6), (1.0, 0.7, 0.35), 600)
    # USD Y is Blender Y after import of the Z-up venue. Pits sit at
    # (0.5, 1.5) and (5.5, -2.5) in the rooftop file.
    add_point("FireA", (0.5, 1.5, 1.05), (1.0, 0.42, 0.08), 900)
    add_point("FireB", (5.5, -2.5, 1.05), (1.0, 0.38, 0.06), 900)
    add_scale_figure((0.4, -6.5, 0.0))
    render(
        os.path.join(OUT, "velvet_rooftop_skyline_v2.png"),
        cam=(11.5, -15.5, 3.6),
        look=(-6.0, -1.0, 1.3),
        lens=26,
    )
    render(
        os.path.join(OUT, "velvet_rooftop_firepits.png"),
        cam=(8.4, -6.8, 1.85),
        look=(2.6, -0.4, 0.85),
        lens=32,
    )


def shot_club():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    import_usd(os.path.join(ASSETS, "velvet-club-opt.usdz"))
    setup_world()
    add_sun(energy=0.35, colour=(0.7, 0.55, 0.9), rot=(80, 0, 0))
    add_point("LED", (0.0, 12.5, 4.6), (0.85, 0.25, 1.0), 2800)
    add_point("Mag", (-6.0, 0.0, 4.5), (1.0, 0.15, 0.55), 1800)
    add_point("Cyan", (6.0, 0.0, 4.5), (0.15, 0.75, 1.0), 1800)
    add_point("Warm", (0.0, -8.0, 3.2), (1.0, 0.72, 0.4), 800)
    add_scale_figure((0.0, -6.5, 0.0))
    render(
        os.path.join(OUT, "velvet_club_interior.png"),
        cam=(0.0, -12.2, 2.15),
        look=(0.0, 12.0, 3.4),
        lens=24,
    )


if __name__ == "__main__":
    shot_street_cars()
    shot_street_wide()
    shot_rooftop()
