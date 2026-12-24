#!/usr/bin/env python3
"""Normalize cast, crowd and traffic USDZ files for RealityKit.

- Characters authored in centimetres become metres.
- Player meshes that stand on Y inside a Z-up stage are stood on Z.
- Feet / tyres sit on Z = 0.
- Skin and cloth metallic is forced to 0; car glass becomes translucent.
Animation, skeletons and textures are preserved by editing the USD stage.
"""
from __future__ import annotations

import os
import shutil
import tempfile
import zipfile

from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, UsdUtils

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "Velvet Club", "Assets3D")

CHARACTER_PREFIXES = (
    "player-",
    "npc-",
    "crowd-",
)
CAR_PREFIXES = ("traffic-",)


def extract(path: str) -> tuple[str, str]:
    td = tempfile.mkdtemp(prefix="usdz-")
    with zipfile.ZipFile(path) as zf:
        zf.extractall(td)
    usd = None
    for root, _dirs, files in os.walk(td):
        for name in files:
            if name.endswith((".usdc", ".usda", ".usd")):
                usd = os.path.join(root, name)
                break
    if usd is None:
        raise RuntimeError(f"no usd in {path}")
    return td, usd


def pack_usdz(src_dir: str, usd_path: str, dest: str):
    # RealityKit accepts uncompressed aligned USDZ. UsdUtils handles packing.
    if os.path.exists(dest):
        os.remove(dest)
    ok = UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(usd_path), dest)
    if not ok or not os.path.exists(dest):
        # Fallback: store-only zip with the usd first.
        tmp = dest + ".tmp"
        with zipfile.ZipFile(tmp, "w", compression=zipfile.ZIP_STORED) as zf:
            rel = os.path.relpath(usd_path, src_dir)
            zf.write(usd_path, rel)
            for root, _dirs, files in os.walk(src_dir):
                for name in files:
                    full = os.path.join(root, name)
                    arc = os.path.relpath(full, src_dir)
                    if arc == rel:
                        continue
                    zf.write(full, arc)
        os.replace(tmp, dest)


def world_bounds(stage: Usd.Stage):
    cache = UsdGeom.BBoxCache(Usd.TimeCode.Default(), [UsdGeom.Tokens.default_])
    prim = stage.GetDefaultPrim() or stage.GetPseudoRoot()
    box = cache.ComputeWorldBound(prim).ComputeAlignedRange()
    return box.GetMin(), box.GetMax()


def add_xform(prim: Usd.Prim, translate=None, rotate=None, scale=None):
    xform = UsdGeom.Xformable(prim)
    ops = {op.GetOpName(): op for op in xform.GetOrderedXformOps()}
    if scale is not None:
        op = ops.get("xformOp:scale") or xform.AddScaleOp()
        op.Set(Gf.Vec3f(*scale) if not isinstance(scale, Gf.Vec3f) else scale)
    if rotate is not None:
        op = ops.get("xformOp:rotateXYZ") or xform.AddRotateXYZOp()
        op.Set(Gf.Vec3f(*rotate))
    if translate is not None:
        op = ops.get("xformOp:translate") or xform.AddTranslateOp()
        current = op.Get() or Gf.Vec3d(0, 0, 0)
        op.Set(Gf.Vec3d(current[0] + translate[0], current[1] + translate[1], current[2] + translate[2]))
    # Keep a stable op order: translate, rotate, scale.
    ordered = []
    for name in ("xformOp:translate", "xformOp:rotateXYZ", "xformOp:scale"):
        for op in xform.GetOrderedXformOps():
            if op.GetOpName() == name:
                ordered.append(op)
    extras = [op for op in xform.GetOrderedXformOps() if op not in ordered]
    xform.SetXformOpOrder(ordered + extras)


def set_metallic(stage: Usd.Stage, value: float, name_pred):
    for prim in stage.Traverse():
        if not prim.IsA(UsdShade.Shader):
            continue
        shader = UsdShade.Shader(prim)
        ident = shader.GetIdAttr().Get()
        if ident not in ("UsdPreviewSurface", None) and shader.GetShaderId() not in (
            "UsdPreviewSurface",
        ):
            # Blender writes Principled_BSDF; RealityKit still reads metallic.
            pass
        parent = prim.GetParent()
        mat_name = parent.GetName() if parent else prim.GetName()
        if not name_pred(mat_name.lower()):
            continue
        metallic = shader.GetInput("metallic")
        if metallic:
            metallic.Set(float(value))
        else:
            shader.CreateInput("metallic", Sdf.ValueTypeNames.Float).Set(float(value))


def set_opacity(stage: Usd.Stage, value: float, name_pred):
    for prim in stage.Traverse():
        if not prim.IsA(UsdShade.Shader):
            continue
        shader = UsdShade.Shader(prim)
        parent = prim.GetParent()
        mat_name = (parent.GetName() if parent else prim.GetName()).lower()
        if not name_pred(mat_name):
            continue
        opacity = shader.GetInput("opacity")
        if opacity:
            opacity.Set(float(value))
        else:
            shader.CreateInput("opacity", Sdf.ValueTypeNames.Float).Set(float(value))
        rough = shader.GetInput("roughness")
        if rough and rough.Get() is not None and rough.Get() > 0.2:
            rough.Set(0.08)


def normalize_character(path: str):
    td, usd = extract(path)
    try:
        stage = Usd.Stage.Open(usd)
        UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.z)
        UsdGeom.SetStageMetersPerUnit(stage, 1.0)
        root = stage.GetDefaultPrim()
        mn, mx = world_bounds(stage)
        size = mx - mn
        height_z = size[2]
        height_y = size[1]
        changed = False
        # Centimetre figures are ~170-230 units tall.
        tall = max(height_z, height_y)
        if tall > 10:
            add_xform(root, scale=(0.01, 0.01, 0.01))
            changed = True
            mn, mx = world_bounds(stage)
            size = mx - mn
            height_z = size[2]
            height_y = size[1]
        # Player files stand on Y inside a Z-up stage.
        if height_y > height_z * 1.25:
            add_xform(root, rotate=(-90.0, 0.0, 0.0))
            changed = True
            mn, mx = world_bounds(stage)
        # Feet on Z = 0.
        if abs(mn[2]) > 0.005:
            add_xform(root, translate=(0.0, 0.0, -float(mn[2])))
            changed = True
        set_metallic(stage, 0.0, lambda n: True)
        # Hair/skin roughness stays; just kill chrome.
        stage.GetRootLayer().Save()
        pack_usdz(td, usd, path)
        mn, mx = world_bounds(Usd.Stage.Open(path) if path.endswith(".usd") else stage)
        print(
            f"character {os.path.basename(path)} changed={changed} "
            f"boundsZ=({mn[2]:.3f},{mx[2]:.3f}) heightY={height_y:.3f} heightZ={height_z:.3f}"
        )
    finally:
        shutil.rmtree(td, ignore_errors=True)


def normalize_car(path: str):
    td, usd = extract(path)
    try:
        stage = Usd.Stage.Open(usd)
        UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.z)
        UsdGeom.SetStageMetersPerUnit(stage, 1.0)
        root = stage.GetDefaultPrim()
        mn, mx = world_bounds(stage)
        if mn[2] < -0.001:
            add_xform(root, translate=(0.0, 0.0, -float(mn[2])))
        set_opacity(stage, 0.32, lambda n: "glass" in n)
        # Car paint should read as clearcoat dielectric, not chrome.
        for prim in stage.Traverse():
            if not prim.IsA(UsdShade.Shader):
                continue
            shader = UsdShade.Shader(prim)
            parent = prim.GetParent()
            name = (parent.GetName() if parent else prim.GetName()).lower()
            if "paint" in name:
                metallic = shader.GetInput("metallic")
                if metallic:
                    metallic.Set(0.18)
                rough = shader.GetInput("roughness")
                if rough:
                    rough.Set(0.16)
                coat = shader.GetInput("clearcoat")
                if coat:
                    coat.Set(1.0)
                else:
                    shader.CreateInput("clearcoat", Sdf.ValueTypeNames.Float).Set(1.0)
        stage.GetRootLayer().Save()
        pack_usdz(td, usd, path)
        mn, mx = world_bounds(stage)
        print(f"car {os.path.basename(path)} z=({mn[2]:.3f},{mx[2]:.3f})")
    finally:
        shutil.rmtree(td, ignore_errors=True)


def main():
    for name in sorted(os.listdir(ASSETS)):
        if not name.endswith(".usdz"):
            continue
        path = os.path.join(ASSETS, name)
        if name.startswith(CHARACTER_PREFIXES):
            normalize_character(path)
        elif name.startswith(CAR_PREFIXES):
            normalize_car(path)


if __name__ == "__main__":
    main()
