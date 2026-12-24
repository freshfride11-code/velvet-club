#!/usr/bin/env python3
"""Remove the flat yellow and orange flame cones from venue-rooftop.usdz.

The cones live as FlameOrange and FlameYellow geom subsets inside RoofNeon.
The Ember subset stays, and its material is boosted into a glowing charcoal bed.
"""
from __future__ import annotations

import os
import shutil
import tempfile
import zipfile

from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, UsdUtils, Vt

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "Velvet Club", "Assets3D")
VENUE = os.path.join(ASSETS, "venue-rooftop.usdz")
FLAME_SUBSETS = ("FlameOrange", "FlameYellow")


def unpack(usdz, dest):
    os.makedirs(dest, exist_ok=True)
    with zipfile.ZipFile(usdz) as archive:
        archive.extractall(dest)
    for name in os.listdir(dest):
        if name.endswith((".usdc", ".usda", ".usd")):
            return os.path.join(dest, name)
    raise FileNotFoundError(usdz)


def face_ranges(counts):
    starts = []
    cursor = 0
    for count in counts:
        starts.append(cursor)
        cursor += count
    return starts


def strip_mesh(stage):
    prim = stage.GetPrimAtPath("/root/RoofNeon/RoofNeon")
    mesh = UsdGeom.Mesh(prim)
    counts = list(mesh.GetFaceVertexCountsAttr().Get())
    indices = list(mesh.GetFaceVertexIndicesAttr().Get())
    starts = face_ranges(counts)
    remove = set()
    for name in FLAME_SUBSETS:
        child = prim.GetChild(name)
        if child:
            remove.update(int(i) for i in UsdGeom.Subset(child).GetIndicesAttr().Get())
    if not remove:
        print("flame faces already removed")
        return 0

    keep = [i for i in range(len(counts)) if i not in remove]
    remap = {old: new for new, old in enumerate(keep)}

    new_counts = [counts[i] for i in keep]
    new_indices = []
    for face in keep:
        start = starts[face]
        new_indices.extend(indices[start:start + counts[face]])

    # Drop points that no kept face uses, then rewrite indices.
    used = sorted(set(new_indices))
    point_remap = {old: new for new, old in enumerate(used)}
    points = mesh.GetPointsAttr().Get()
    mesh.GetPointsAttr().Set(Vt.Vec3fArray([points[i] for i in used]))
    mesh.GetFaceVertexCountsAttr().Set(Vt.IntArray(new_counts))
    mesh.GetFaceVertexIndicesAttr().Set(Vt.IntArray([point_remap[i] for i in new_indices]))

    primvars = UsdGeom.PrimvarsAPI(prim)
    for primvar in primvars.GetPrimvars():
        interp = primvar.GetInterpolation()
        values = primvar.Get()
        if values is None:
            continue
        if interp == UsdGeom.Tokens.faceVarying:
            rebuilt = []
            for face in keep:
                start = starts[face]
                rebuilt.extend(values[start:start + counts[face]])
            primvar.Set(type(values)(rebuilt))
        elif interp == UsdGeom.Tokens.vertex:
            primvar.Set(type(values)([values[i] for i in used]))
        elif interp == UsdGeom.Tokens.uniform:
            primvar.Set(type(values)([values[i] for i in keep]))

    normals = mesh.GetNormalsAttr().Get()
    if normals:
        interpolation = mesh.GetNormalsInterpolation()
        if interpolation == UsdGeom.Tokens.faceVarying:
            rebuilt = []
            for face in keep:
                start = starts[face]
                rebuilt.extend(normals[start:start + counts[face]])
            mesh.GetNormalsAttr().Set(Vt.Vec3fArray(rebuilt))
        elif interpolation == UsdGeom.Tokens.vertex:
            mesh.GetNormalsAttr().Set(Vt.Vec3fArray([normals[i] for i in used]))

    for child in list(prim.GetChildren()):
        if child.GetTypeName() != "GeomSubset":
            continue
        if child.GetName() in FLAME_SUBSETS:
            stage.RemovePrim(child.GetPath())
            continue
        subset = UsdGeom.Subset(child)
        old = [int(i) for i in subset.GetIndicesAttr().Get()]
        subset.GetIndicesAttr().Set(Vt.IntArray([remap[i] for i in old if i in remap]))

    print("removed flame faces", len(remove), "kept", len(keep))
    return len(remove)


def boost_embers(stage):
    mat = stage.GetPrimAtPath("/root/_materials/Ember")
    shader = UsdShade.Shader(mat.GetChild("Principled_BSDF"))
    if not shader:
        shader = UsdShade.Shader(list(mat.GetChildren())[0])
    shader.CreateInput("diffuseColor", Sdf.ValueTypeNames.Color3f).Set(Gf.Vec3f(0.08, 0.02, 0.01))
    shader.CreateInput("emissiveColor", Sdf.ValueTypeNames.Color3f).Set(Gf.Vec3f(4.6, 1.15, 0.12))
    shader.CreateInput("roughness", Sdf.ValueTypeNames.Float).Set(0.92)
    print("boosted ember bed")


def main():
    work = tempfile.mkdtemp(prefix="fire-")
    layer = unpack(VENUE, work)
    stage = Usd.Stage.Open(layer)
    strip_mesh(stage)
    boost_embers(stage)
    stage.GetRootLayer().Save()
    out = os.path.join(work, "venue-rooftop.usdz")
    UsdUtils.CreateNewUsdzPackage(layer, out)
    shutil.copy2(out, VENUE)
    print("wrote", VENUE, os.path.getsize(VENUE))


if __name__ == "__main__":
    main()
