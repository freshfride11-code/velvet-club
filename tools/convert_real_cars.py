#!/usr/bin/env python3
"""Convert CC0 sculpted Mint car GLBs into RealityKit-ready USDZ traffic cars.

Source models: Mint.gg CC0 library (https://mint.gg), public domain.
Contract, matching TrafficSystem.swift and PlayerCar.swift:
  Blender Z-up, nose on +X, width on Y, tyres on Z = 0,
  wheel pivots named TrafficWheelFL/FR/RL/RR with local Z along the axle.
"""
from __future__ import annotations

import math
import os

import bmesh
import bpy
from mathutils import Matrix, Vector

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "Velvet Club", "Assets3D")
SRC = "/tmp/car-src/glb"

# kind -> (glb, target length in metres)
CARS = {
    "luxury-suv": ("black-suv.glb", 5.20),
    "suv": ("black-suv.glb", 5.05),
    "luxury-sedan": ("black-luxury-car.glb", 5.10),
    "sedan": ("silver-sedan-car.glb", 4.95),
    "supercar": ("supercar.glb", 4.70),
    "coupe": ("red-sports-car.glb", 4.62),
    "race": ("black-sports-car.glb", 4.85),
    "convertible": ("luxury-convertible.glb", 4.65),
    "hatchback": ("blue-hatchback-car.glb", 4.25),
    "taxi": ("yellow-taxi-cab.glb", 4.95),
    "police": ("black-and-white-police-car.glb", 5.00),
    "pickup": ("blue-pickup-truck.glb", 5.35),
    "van": ("white-delivery-van.glb", 5.15),
}


def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)


def meshes():
    return [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]


def bounds(objects):
    xs, ys, zs = [], [], []
    for obj in objects:
        for vert in obj.data.vertices:
            world = obj.matrix_world @ vert.co
            xs.append(world.x)
            ys.append(world.y)
            zs.append(world.z)
    return min(xs), min(ys), min(zs), max(xs), max(ys), max(zs)


def select_only(objects):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    if objects:
        bpy.context.view_layer.objects.active = objects[0]


def apply_transforms(objects):
    select_only(objects)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)


def weld_and_split(obj):
    select_only([obj])
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.remove_doubles(threshold=0.00015)
    bpy.ops.mesh.separate(type="LOOSE")
    bpy.ops.object.mode_set(mode="OBJECT")


def extents(obj):
    minx, miny, minz, maxx, maxy, maxz = bounds([obj])
    return (
        maxx - minx,
        maxy - miny,
        maxz - minz,
        (minx + maxx) * 0.5,
        (miny + maxy) * 0.5,
        (minz + maxz) * 0.5,
        minz,
    )


def looks_like_wheel(obj, car):
    dx, dy, dz, cx, cy, cz, minz = extents(obj)
    length = car[3] - car[0]
    width = car[4] - car[1]
    height = car[5] - car[2]
    if minz > car[2] + height * 0.18:
        return False
    # After the car faces +X, a wheel is thin across the axle (Y)
    # and nearly round in the XZ plane.
    if dy > dx * 0.72 or dy > dz * 0.72:
        return False
    if abs(dx - dz) > max(dx, dz) * 0.38:
        return False
    if dx < length * 0.08 or dx > length * 0.28:
        return False
    if abs(cx) < length * 0.12 or abs(cy) < width * 0.18:
        return False
    return True


def wheel_name(cx, cy):
    front = "F" if cx >= 0 else "R"
    side = "L" if cy < 0 else "R"
    return f"TrafficWheel{front}{side}"


def make_holder(name, hub):
    holder = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(holder)
    holder.location = hub
    # Old traffic cars use rotateXYZ (90, 0, 0) so local Z is the axle.
    holder.rotation_euler = (math.radians(90), 0, 0)
    return holder


def parent_keep_world(child, parent):
    world = child.matrix_world.copy()
    child.parent = parent
    child.matrix_world = world


def cut_wheel_faces(obj, hub, radius, half_width):
    """Separate faces that belong to one fused wheel."""
    select_only([obj])
    bpy.ops.object.mode_set(mode="EDIT")
    bm = bmesh.from_edit_mesh(obj.data)
    bm.faces.ensure_lookup_table()
    chosen = 0
    for face in bm.faces:
        centre = obj.matrix_world @ face.calc_center_median()
        radial = math.hypot(centre.x - hub[0], centre.z - hub[2])
        verts_inside = True
        for vert in face.verts:
            world = obj.matrix_world @ vert.co
            if math.hypot(world.x - hub[0], world.z - hub[2]) > radius * 1.03:
                verts_inside = False
                break
            if abs(world.y - hub[1]) > half_width:
                verts_inside = False
                break
        if verts_inside and radial <= radius * 1.01:
            face.select = True
            chosen += 1
        else:
            face.select = False
    bmesh.update_edit_mesh(obj.data)
    if chosen < 12:
        bpy.ops.object.mode_set(mode="OBJECT")
        return None
    before = set(meshes())
    bpy.ops.mesh.separate(type="SELECTED")
    bpy.ops.object.mode_set(mode="OBJECT")
    created = [item for item in meshes() if item not in before]
    wheel = created[0] if created else None
    if wheel is not None:
        clean_wheel_mesh(wheel, hub, radius, half_width)
    return wheel


def clean_wheel_mesh(obj, hub, radius, half_width):
    """Drop stray faces the fused cut pulled in from the fender or arch."""
    select_only([obj])
    bpy.ops.object.mode_set(mode="EDIT")
    bm = bmesh.from_edit_mesh(obj.data)
    bm.faces.ensure_lookup_table()
    for face in bm.faces:
        keep = True
        for vert in face.verts:
            world = obj.matrix_world @ vert.co
            if math.hypot(world.x - hub[0], world.z - hub[2]) > radius * 1.06:
                keep = False
                break
            if abs(world.y - hub[1]) > half_width * 1.08:
                keep = False
                break
        face.select = not keep
    bmesh.update_edit_mesh(obj.data)
    bpy.ops.mesh.delete(type="FACE")
    bpy.ops.object.mode_set(mode="OBJECT")


def find_fused_hubs(objects, car):
    """Locate each wheel from its tyre contact patch, then fit a cylinder.

    Averaging every low vertex near a corner pulls the hub inward and
    downward, and the old cut then sliced fender faces into the wheel.
    """
    minx, miny, minz, maxx, maxy, maxz = car
    length = maxx - minx
    width = maxy - miny
    buckets = {
        "TrafficWheelFL": [],
        "TrafficWheelFR": [],
        "TrafficWheelRL": [],
        "TrafficWheelRR": [],
    }
    for obj in objects:
        for vert in obj.data.vertices:
            world = obj.matrix_world @ vert.co
            if world.z > minz + 0.07:
                continue
            if abs(world.x) < length * 0.12 or abs(world.y) < width * 0.16:
                continue
            buckets[wheel_name(world.x, world.y)].append(world)
    hubs = {}
    for name, points in buckets.items():
        if len(points) < 12:
            raise RuntimeError(f"could not locate {name}")
        hx = (min(p.x for p in points) + max(p.x for p in points)) * 0.5
        hy = (min(p.y for p in points) + max(p.y for p in points)) * 0.5
        half_width = max(abs(p.y - hy) for p in points) + 0.02
        # Tyre crown sits on the hub centreline. Cap the search so the
        # wheel-arch lip above the tyre does not inflate the radius.
        crown = minz
        for obj in objects:
            for vert in obj.data.vertices:
                world = obj.matrix_world @ vert.co
                if abs(world.x - hx) > 0.10 or abs(world.y - hy) > half_width:
                    continue
                if world.z > minz + 0.68:
                    continue
                crown = max(crown, world.z)
        radius = max(0.26, (crown - minz) * 0.50)
        hz = minz + radius
        hubs[name] = (hx, hy, hz, radius, half_width)
        print(
            f"  hub {name} ({hx:.3f}, {hy:.3f}, {hz:.3f}) "
            f"r {hubs[name][3]:.3f} half {hubs[name][4]:.3f}",
            flush=True,
        )
    return hubs


def attach_wheel(mesh, name, hub):
    dx, dy, dz, cx, cy, cz, _minz = extents(mesh)
    holder = make_holder(name, (cx, cy, cz))
    # Move mesh origin to the hub, then parent.
    select_only([mesh])
    bpy.context.scene.cursor.location = (cx, cy, cz)
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    parent_keep_world(mesh, holder)
    mesh.name = name + "_mesh"
    return holder


def polish_materials():
    for mat in bpy.data.materials:
        if not mat.use_nodes:
            continue
        if mat.name in ("TireRubber", "AlloyRim"):
            continue
        node = next((n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
        if node is None:
            continue
        if "Coat Weight" in node.inputs:
            node.inputs["Coat Weight"].default_value = 1.0
            node.inputs["Coat Roughness"].default_value = 0.035
        if "Specular IOR Level" in node.inputs:
            node.inputs["Specular IOR Level"].default_value = 0.55


def solid_material(name, colour, metallic, roughness, coat=0.0):
    mat = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    mat.use_nodes = True
    node = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    node.inputs["Base Color"].default_value = (*colour, 1)
    node.inputs["Metallic"].default_value = metallic
    node.inputs["Roughness"].default_value = roughness
    if "Coat Weight" in node.inputs:
        node.inputs["Coat Weight"].default_value = coat
        node.inputs["Coat Roughness"].default_value = 0.08
    if "Specular IOR Level" in node.inputs:
        node.inputs["Specular IOR Level"].default_value = 0.45
    return mat


def wheel_axle_and_radius(obj):
    xs = [v.co.x for v in obj.data.vertices]
    ys = [v.co.y for v in obj.data.vertices]
    zs = [v.co.z for v in obj.data.vertices]
    spans = (
        max(xs) - min(xs),
        max(ys) - min(ys),
        max(zs) - min(zs),
    )
    axle = min(range(3), key=lambda i: spans[i])
    radius = 0.0
    for vert in obj.data.vertices:
        coords = (vert.co.x, vert.co.y, vert.co.z)
        radial = math.hypot(
            coords[(axle + 1) % 3],
            coords[(axle + 2) % 3],
        )
        radius = max(radius, radial)
    return axle, radius


# SUV and luxury-sedan rims are flat discs. Their spoke pattern lives
# in a pale atlas, so those kinds get a dedicated multi-spoke map.
# Coupe and supercar wheels already carry sculpted spokes.
PAINTED_RIM_KINDS = {"luxury-suv", "suv", "luxury-sedan", "sedan"}
SPOKE_TEXTURE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "alloy-spokes.jpg")


def write_spoke_texture(path=SPOKE_TEXTURE, spokes=10, size=1024):
    """Paint a sharp multi-spoke alloy face for flat SUV and sedan rims."""
    from PIL import Image

    image = Image.new("RGB", (size, size), (10, 10, 11))
    pixels = image.load()
    centre = (size - 1) * 0.5
    radius = size * 0.5
    for y in range(size):
        for x in range(size):
            dx = (x - centre) / radius
            dy = (y - centre) / radius
            radial = math.hypot(dx, dy)
            angle = math.atan2(dy, dx)
            if radial > 1.02:
                colour = (8, 8, 9)
            elif radial > 0.93:
                lip = 0.55 + 0.25 * math.cos(angle * spokes)
                value = int(78 + 70 * max(0.0, lip))
                colour = (value, value + 1, value + 3)
            elif radial < 0.13:
                value = 96 if radial > 0.07 else 118
                colour = (value, value + 1, value + 3)
            elif radial < 0.20:
                colour = (28, 29, 31)
            else:
                sector = ((angle + math.pi) / (2.0 * math.pi)) * spokes
                frac = abs(sector - round(sector))
                half = 0.085 + 0.045 * (1.0 - radial)
                if frac < half:
                    edge = frac / half
                    value = int(168 - 62 * edge - 18 * radial)
                    colour = (value, value + 1, min(255, value + 4))
                else:
                    recess = 16 + int(10 * radial)
                    colour = (recess, recess, recess + 1)
            pixels[x, y] = colour
    image.save(path, quality=92)
    return path


def alloy_rim_material(textured=False):
    """Dark metallic alloy. Flat SUV and sedan rims also get a spoke map."""
    name = "AlloyRimSpokes" if textured else "AlloyRim"
    existing = bpy.data.materials.get(name)
    if existing is not None:
        return existing
    if not textured:
        # Matches the approved coupe and supercar gunmetal.
        return solid_material(name, (0.10, 0.105, 0.11), 0.94, 0.20, coat=0.25)
    if not os.path.exists(SPOKE_TEXTURE):
        raise RuntimeError(f"missing spoke texture {SPOKE_TEXTURE}")
    mat = solid_material(name, (0.42, 0.43, 0.45), 0.90, 0.22, coat=0.16)
    image = bpy.data.images.load(SPOKE_TEXTURE)
    image.pack()
    tex = mat.node_tree.nodes.new("ShaderNodeTexImage")
    tex.image = image
    node = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    mat.node_tree.links.new(tex.outputs["Color"], node.inputs["Base Color"])
    return mat


def project_rim_uvs(obj, axle, radius):
    """Map the rim face onto the spoke texture from the hub centre."""
    mesh = obj.data
    if mesh.uv_layers.active is None:
        mesh.uv_layers.new(name="UVMap")
    uv_layer = mesh.uv_layers.active
    rim_index = None
    for index, slot in enumerate(obj.material_slots):
        if slot.material and slot.material.name == "AlloyRimSpokes":
            rim_index = index
    if rim_index is None:
        return
    axis_u = (axle + 1) % 3
    axis_v = (axle + 2) % 3
    span = max(radius * 0.78, 0.05)
    for poly in mesh.polygons:
        if poly.material_index != rim_index:
            continue
        for loop_index in poly.loop_indices:
            vert = mesh.vertices[mesh.loops[loop_index].vertex_index].co
            coords = (vert.x, vert.y, vert.z)
            uv_layer.data[loop_index].uv = (
                0.5 + coords[axis_u] / (2.0 * span),
                0.5 + coords[axis_v] / (2.0 * span),
            )


def dress_wheels(kind):
    """Give cut wheel meshes dark rubber tyres and metallic alloy rims.

    The source atlases paint the SUV and sedan wheels pale grey, and the
    body clearcoat then washes the rubber out. Split each wheel by radius
    so the outer band is matte tyre. Flat SUV and sedan rims take a
    dedicated spoke map; sculpted sports-car rims stay dark gunmetal.
    """
    tire = solid_material("TireRubber", (0.016, 0.016, 0.017), 0.0, 0.88)
    textured = kind in PAINTED_RIM_KINDS
    rim = alloy_rim_material(textured=textured)
    dressed = 0
    for obj in meshes():
        if "TrafficWheel" not in obj.name:
            continue
        axle, radius = wheel_axle_and_radius(obj)
        if radius < 0.05:
            continue
        obj.data.materials.clear()
        obj.data.materials.append(tire)
        obj.data.materials.append(rim)
        for poly in obj.data.polygons:
            radial = 0.0
            for index in poly.vertices:
                co = obj.data.vertices[index].co
                coords = (co.x, co.y, co.z)
                radial += math.hypot(coords[(axle + 1) % 3], coords[(axle + 2) % 3])
            radial /= max(len(poly.vertices), 1)
            poly.material_index = 0 if radial >= radius * 0.73 else 1
        if textured:
            project_rim_uvs(obj, axle, radius)
        dressed += 1
    print(f"  dressed wheels {dressed}", flush=True)


def smooth_painted_body():
    """Relax low-amplitude waves on the sedan doors and front clip.

    The source mesh carries a wavy shade across the doors and grille.
    A short smooth keeps the panel gaps and lamp openings, then weighted
    normals restore a clean clearcoat highlight.
    """
    body = next((obj for obj in meshes() if obj.name == "Body"), None)
    if body is None:
        return
    select_only([body])
    bpy.ops.object.shade_smooth()
    smooth = body.modifiers.new("PaintSmooth", "SMOOTH")
    smooth.factor = 0.35
    smooth.iterations = 6
    bpy.ops.object.modifier_apply(modifier=smooth.name)
    weighted = body.modifiers.new("PaintNormals", "WEIGHTED_NORMAL")
    weighted.keep_sharp = True
    weighted.weight = 50
    bpy.ops.object.modifier_apply(modifier=weighted.name)
    print("  smoothed sedan body", flush=True)


def soften_body_normals(strength=0.28):
    """Calm noisy tangent-space normals on large painted panels.

    The luxury sedan atlas carries a wavy normal bake on the doors and
    grille. Keep hard feature edges, and flatten low-amplitude noise so
    the clearcoat reads as smooth paint.
    """
    image = None
    for img in bpy.data.images:
        if "normal" in img.name.lower():
            image = img
            break
    if image is None:
        print("  no normal map to soften", flush=True)
        return
    pixels = list(image.pixels)
    changed = 0
    for i in range(0, len(pixels), 4):
        nx = pixels[i] * 2.0 - 1.0
        ny = pixels[i + 1] * 2.0 - 1.0
        nz = pixels[i + 2] * 2.0 - 1.0
        # Flat paint sits near +Z. Leave steep feature normals alone.
        if nz < 0.72:
            continue
        nx *= strength
        ny *= strength
        length = math.sqrt(nx * nx + ny * ny + 1.0)
        pixels[i] = (nx / length) * 0.5 + 0.5
        pixels[i + 1] = (ny / length) * 0.5 + 0.5
        pixels[i + 2] = (1.0 / length) * 0.5 + 0.5
        changed += 1
    image.pixels = pixels
    image.update()
    print(f"  softened normals {changed}", flush=True)


# Distinct luxury paint, authored as sRGB and stored linear.
# Metal stays modest so dusk lighting shows the colour instead of
# a dark reflection of the road.
PAINT_SRGB = {
    "coupe": (0.74, 0.035, 0.055),
    "supercar": (0.96, 0.40, 0.06),
    "luxury-suv": (0.91, 0.92, 0.93),
    "suv": (0.07, 0.16, 0.46),
    "luxury-sedan": (0.46, 0.045, 0.09),
}


def srgb_to_linear(channel):
    if channel <= 0.04045:
        return channel / 12.92
    return ((channel + 0.055) / 1.055) ** 2.4


def body_diffuse_image():
    for image in bpy.data.images:
        name = image.name.lower()
        if "diffuse" in name or "basecolor" in name or "albedo" in name:
            return image
    # Mint GLBs often pack the colour atlas under a generic name.
    candidates = [
        image for image in bpy.data.images
        if image.size[0] >= 512 and "normal" not in image.name.lower()
        and "orm" not in image.name.lower()
        and "rough" not in image.name.lower()
        and "metal" not in image.name.lower()
    ]
    return candidates[0] if candidates else None


def is_paint_face(kind, rgb):
    red, green, blue = rgb
    sat = 0.0 if max(rgb) == 0 else (max(rgb) - min(rgb)) / max(rgb)
    lum = 0.2126 * red + 0.7152 * green + 0.0722 * blue
    if kind == "coupe":
        return red > 60 and red > green * 1.25 and red > blue * 1.15 and sat > 0.25
    if kind == "supercar":
        return red > 70 and green > 35 and red > green and green > blue * 1.05 and sat > 0.28
    if kind in ("luxury-suv", "suv"):
        return sat < 0.20 and 38 <= lum <= 96
    if kind == "luxury-sedan":
        return sat < 0.20 and 28 <= lum <= 78
    return False


def assign_luxury_paint(kind):
    """Split body panels onto a constant clearcoat paint material.

    Glass, lamps, and trim stay on the source atlas. A geom subset is
    not enough: Blender's USD importer collapses those subsets and
    paints the whole body one colour.
    """
    if kind not in PAINT_SRGB:
        return
    body = next((obj for obj in meshes() if obj.name == "Body"), None)
    image = body_diffuse_image()
    if body is None or image is None or body.data.uv_layers.active is None:
        raise RuntimeError(f"{kind} cannot classify paint")
    width, height = image.size
    buffer = [0.0] * (width * height * 4)
    image.pixels.foreach_get(buffer)
    uv_layer = body.data.uv_layers.active
    paint_faces = []
    for poly in body.data.polygons:
        u = v = 0.0
        for loop_index in poly.loop_indices:
            uv = uv_layer.data[loop_index].uv
            u += uv.x
            v += uv.y
        count = max(len(poly.loop_indices), 1)
        u = (u / count) % 1.0
        v = (v / count) % 1.0
        x = min(width - 1, max(0, int(u * (width - 1))))
        y = min(height - 1, max(0, int(v * (height - 1))))
        offset = (y * width + x) * 4
        # Blender returns these JPEG atlas pixels in the same 0-1
        # range as the stored sRGB bytes. Thresholds are 0-255.
        rgb = tuple(buffer[offset + channel] * 255.0 for channel in range(3))
        if is_paint_face(kind, rgb):
            paint_faces.append(poly.index)
    if len(paint_faces) < 400:
        raise RuntimeError(f"{kind} paint classification too small: {len(paint_faces)}")

    select_only([body])
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="DESELECT")
    bpy.ops.object.mode_set(mode="OBJECT")
    for index in paint_faces:
        body.data.polygons[index].select = True
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.separate(type="SELECTED")
    bpy.ops.object.mode_set(mode="OBJECT")

    paint = next(
        obj for obj in meshes()
        if obj != body and "TrafficWheel" not in obj.name and obj.name != "Body"
    )
    paint.name = "BodyPaint"
    colour = tuple(srgb_to_linear(c) for c in PAINT_SRGB[kind])
    material = solid_material("CarPaint", colour, 0.28, 0.15, coat=1.0)
    node = next(n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    if "Coat Roughness" in node.inputs:
        node.inputs["Coat Roughness"].default_value = 0.04
    paint.data.materials.clear()
    paint.data.materials.append(material)
    for poly in paint.data.polygons:
        poly.material_index = 0
    print(f"  paint {kind} faces {len(paint_faces)}", flush=True)


def uniquify_textures(kind):
    """Give each car its own atlas filenames.

    Street scenes import several cars together. Shared names such as
    diffuse.jpg make later cars reuse the first car's dark atlas.
    """
    for image in bpy.data.images:
        stem = os.path.splitext(os.path.basename(image.name))[0]
        lower = stem.lower()
        if lower.startswith(kind + "-"):
            continue
        if image.size[0] > 0:
            image.name = f"{kind}-{stem}"


def drop_block_lamps():
    """Remove protruding lamp cubes left by earlier conversions."""
    for obj in list(bpy.context.scene.objects):
        if obj.name.startswith(("Headlight", "Taillight")):
            bpy.data.objects.remove(obj, do_unlink=True)


def emit_material(name, colour, strength):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    node = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    node.inputs["Base Color"].default_value = (*colour, 1)
    node.inputs["Roughness"].default_value = 0.08
    node.inputs["Metallic"].default_value = 0.0
    if "Emission Color" in node.inputs:
        node.inputs["Emission Color"].default_value = (*colour, 1)
    if "Emission Strength" in node.inputs:
        node.inputs["Emission Strength"].default_value = strength
    return mat


def add_lamp(name, location, scale, mat):
    bpy.ops.mesh.primitive_cube_add(size=1, location=location)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = scale
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    obj.data.materials.append(mat)
    return obj


def join_body(objects):
    objects = [obj for obj in objects if obj.name in bpy.context.scene.objects]
    if len(objects) <= 1:
        if objects:
            objects[0].name = "Body"
        return objects[0] if objects else None
    select_only(objects)
    bpy.ops.object.join()
    body = bpy.context.view_layer.objects.active
    body.name = "Body"
    return body


def convert(kind, filename, length):
    reset()
    path = os.path.join(SRC, filename)
    bpy.ops.import_scene.gltf(filepath=path)
    imported = meshes()
    if len(imported) != 1:
        # Join any extra import pieces before welding.
        join_body(imported)
    body = meshes()[0]
    apply_transforms([body])
    # Weld coincident corners first. Splitting the raw glTF mesh without
    # welding explodes it into a thousand UV islands and the wheel cut
    # then scars the body panels.
    weld_and_split(body)

    parts = meshes()
    # Source GLB is Z-up in Blender, length along Y, nose toward -Y.
    minx, miny, minz, maxx, maxy, maxz = bounds(parts)
    scale = length / (maxy - miny)
    root = bpy.data.objects.new("CarRoot", None)
    bpy.context.collection.objects.link(root)
    for obj in parts:
        obj.parent = root
    root.scale = (scale, scale, scale)
    root.rotation_euler[2] = math.radians(90)
    bpy.context.view_layer.update()
    # Bake the parent scale and quarter-turn into each mesh, then
    # drop the helper. Applying the child transforms alone would
    # discard the parent and leave the car at delivery size.
    for obj in parts:
        world = obj.matrix_world.copy()
        obj.parent = None
        obj.matrix_world = world
    apply_transforms(parts)
    bpy.data.objects.remove(root, do_unlink=True)

    # Centre on the origin and sit the tyres on Z = 0.
    minx, miny, minz, maxx, maxy, maxz = bounds(meshes())
    shift = Vector((-(minx + maxx) * 0.5, -(miny + maxy) * 0.5, -minz))
    for obj in meshes():
        obj.location += shift
    apply_transforms(meshes())

    car = bounds(meshes())
    print(
        f"  oriented {kind} size "
        f"{car[3]-car[0]:.3f} x {car[4]-car[1]:.3f} x {car[5]-car[2]:.3f} "
        f"z {car[2]:.3f}..{car[5]:.3f}",
        flush=True,
    )
    if abs((car[3] - car[0]) - length) > 0.08:
        raise RuntimeError(f"{kind} length {car[3]-car[0]:.3f} != {length}")
    if car[2] < -0.01 or car[2] > 0.02:
        raise RuntimeError(f"{kind} not grounded, zmin {car[2]:.3f}")

    wheel_meshes = [obj for obj in meshes() if looks_like_wheel(obj, car)]
    holders = []
    if len(wheel_meshes) == 4:
        used = set()
        for obj in wheel_meshes:
            _dx, _dy, _dz, cx, cy, cz, _minz = extents(obj)
            name = wheel_name(cx, cy)
            if name in used:
                raise RuntimeError(f"{kind} duplicate wheel {name}")
            used.add(name)
            holders.append(attach_wheel(obj, name, (cx, cy, cz)))
        print(f"  separate wheels {sorted(used)}", flush=True)
    else:
        print(f"  fused wheels, cutting from {len(meshes())} meshes", flush=True)
        hubs = find_fused_hubs(meshes(), car)
        for name, (hx, hy, hz, rad, half_width) in hubs.items():
            cut = None
            for obj in list(meshes()):
                if obj.name.startswith("TrafficWheel"):
                    continue
                cut = cut_wheel_faces(obj, (hx, hy, hz), rad, half_width)
                if cut is not None:
                    break
            if cut is None:
                raise RuntimeError(f"{kind} failed to cut {name}")
            holders.append(attach_wheel(cut, name, (hx, hy, hz)))
        print(f"  cut wheels {sorted(hubs)}", flush=True)

    body_parts = [
        obj for obj in meshes()
        if not obj.name.startswith("TrafficWheel") and not obj.name.endswith("_mesh")
    ]
    join_body(body_parts)
    drop_block_lamps()
    polish_materials()
    dress_wheels(kind)
    if kind in ("luxury-sedan", "sedan"):
        soften_body_normals()
        smooth_painted_body()
    assign_luxury_paint(kind)
    uniquify_textures(kind)

    # The sculpted meshes already carry headlamp and tail-lamp geometry.
    # Runtime TrafficSystem adds the actual night lights at the nose and tail.
    # Do not add protruding lamp cubes.
    grounded = bounds(meshes())
    if grounded[2] < -0.005:
        raise RuntimeError(f"{kind} sank, z {grounded[2]}")

    out = os.path.join(ASSETS, f"traffic-{kind}.usdz")
    bpy.ops.file.pack_all()
    bpy.ops.wm.usd_export(
        filepath=out,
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
    print("wrote", kind, os.path.getsize(out), flush=True)


def main():
    only = os.environ.get("CAR_KINDS")
    kinds = only.split(",") if only else list(CARS)
    for kind in kinds:
        filename, length = CARS[kind]
        print("convert", kind, filename, flush=True)
        convert(kind, filename, length)


if __name__ == "__main__":
    main()
