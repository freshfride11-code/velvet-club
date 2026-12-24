#!/usr/bin/env python3
"""Studio preview of one converted traffic USDZ."""
from __future__ import annotations

import math
import os
import sys

import bpy
from mathutils import Euler, Vector

KIND = os.environ.get("CAR_PREVIEW_KIND", "luxury-suv")
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "Velvet Club", "Assets3D", f"traffic-{KIND}.usdz")
OUT = os.environ.get("CAR_PREVIEW_OUT", f"/tmp/car-preview/{KIND}_usd.png")


def look_at(obj, target):
    direction = Vector(target) - obj.location
    obj.rotation_euler = direction.to_track_quat("-Z", "Y").to_euler()


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.usd_import(filepath=SRC)
    world = bpy.data.worlds.new("Studio")
    bpy.context.scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.62, 0.63, 0.66, 1)
    bg.inputs["Strength"].default_value = 0.85

    sun = bpy.data.lights.new("Key", "SUN")
    sun.energy = 3.2
    sun.color = (1.0, 0.98, 0.94)
    sun_obj = bpy.data.objects.new("Key", sun)
    bpy.context.collection.objects.link(sun_obj)
    sun_obj.rotation_euler = Euler((math.radians(48), 0, math.radians(35)))

    fill = bpy.data.lights.new("Fill", "AREA")
    fill.energy = 250
    fill.size = 4
    fill_obj = bpy.data.objects.new("Fill", fill)
    bpy.context.collection.objects.link(fill_obj)
    fill_obj.location = (-3.5, -4.0, 2.4)

    bpy.ops.mesh.primitive_plane_add(size=18, location=(0, 0, 0))
    ground = bpy.context.active_object
    mat = bpy.data.materials.new("Ground")
    mat.use_nodes = True
    node = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    node.inputs["Base Color"].default_value = (0.55, 0.55, 0.56, 1)
    node.inputs["Roughness"].default_value = 0.7
    ground.data.materials.append(mat)

    cam_data = bpy.data.cameras.new("Cam")
    cam_data.lens = 50
    cam = bpy.data.objects.new("Cam", cam_data)
    bpy.context.collection.objects.link(cam)
    cam.location = (6.4, -6.8, 2.15)
    look_at(cam, (0.2, 0.0, 0.7))
    scene = bpy.context.scene
    scene.camera = cam
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = 32
    scene.cycles.use_denoising = True
    scene.render.resolution_x = 1280
    scene.render.resolution_y = 720
    scene.render.filepath = OUT
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "Filmic"
    bpy.ops.render.render(write_still=True)
    print("WROTE", OUT, flush=True)


if __name__ == "__main__":
    main()
