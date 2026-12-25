#!/usr/bin/env python3
"""DO NOT strip meshes from animation-clip USDZ files.

iOS RealityKit fails to produce a playable skeletal clip, or
silently refuses to bind a clip extracted from another file,
when walk/dance/sit/signwalk packages have no skinned mesh
and SkelBindingAPI. Keep the mesh, skeleton, animation and
small textures together. This script now refuses to strip
geometry unless --i-know-this-breaks-ios-animation is passed.
"""
from __future__ import annotations

import json
import shutil
import tempfile
from pathlib import Path

from pxr import Usd, UsdGeom, UsdSkel

from harden_usdz import aligned_usdz, extract_usdz

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "Velvet Club" / "Assets3D"
REPORT = ROOT / "animation-usdz-optimize.json"

ANIMATION_MARKERS = ("-walk.usdz", "-dance.usdz", "-sit.usdz", "-signwalk.usdz")


def is_animation_clip(name: str) -> bool:
    if not name.startswith(("npc-", "player-")):
        return False
    return any(name.endswith(marker) for marker in ANIMATION_MARKERS)


def strip_to_animation(stage: Usd.Stage) -> dict:
    removed_meshes = 0
    removed_materials = 0
    mesh_paths = []
    material_paths = []
    for prim in stage.Traverse():
        if prim.IsA(UsdGeom.Mesh) or prim.GetName() in {"Mesh", "Mesh_001",
                                                         "Mesh_002", "Mesh_003",
                                                         "Mesh_004", "Mesh_006"}:
            # Collect mesh roots: Mesh xforms that only wrap a mesh.
            mesh_paths.append(prim.GetPath())
        if prim.GetName() == "_materials" or prim.GetTypeName() == "Material":
            material_paths.append(prim.GetPath())
    # Remove deepest mesh prims first, then empty Mesh xforms.
    for path in sorted(set(mesh_paths), key=lambda p: str(p).count("/"), reverse=True):
        if stage.GetPrimAtPath(path):
            stage.RemovePrim(path)
            removed_meshes += 1
    for path in sorted(set(material_paths), key=lambda p: str(p).count("/"), reverse=True):
        if stage.GetPrimAtPath(path):
            stage.RemovePrim(path)
            removed_materials += 1
    # Drop leftover empty Mesh container xforms.
    changed = True
    while changed:
        changed = False
        for prim in list(stage.Traverse()):
            if prim.GetTypeName() in {"Xform", "Scope"} and len(prim.GetChildren()) == 0:
                if prim.GetName().startswith("Mesh") or prim.GetName() == "_materials":
                    stage.RemovePrim(prim.GetPath())
                    changed = True
    anims = sum(1 for prim in stage.Traverse() if prim.IsA(UsdSkel.Animation))
    skels = sum(1 for prim in stage.Traverse() if prim.IsA(UsdSkel.Skeleton))
    meshes = sum(1 for prim in stage.Traverse() if prim.IsA(UsdGeom.Mesh))
    return {
        "removed_meshes": removed_meshes,
        "removed_materials": removed_materials,
        "remaining_meshes": meshes,
        "skeletons": skels,
        "animations": anims,
    }


def process_file(path: Path) -> dict:
    before = path.stat().st_size
    with tempfile.TemporaryDirectory() as tmp:
        extract_dir = Path(tmp) / "pkg"
        extract_usdz(path, extract_dir)
        usdc_files = list(extract_dir.rglob("*.usdc")) + list(extract_dir.rglob("*.usda"))
        if not usdc_files:
            raise RuntimeError(f"no usd layer in {path.name}")
        usdc = usdc_files[0]
        stage = Usd.Stage.Open(str(usdc))
        stats = strip_to_animation(stage)
        if stats["animations"] < 1 or stats["skeletons"] < 1:
            raise RuntimeError(f"{path.name} lost skeleton or animation")
        if stats["remaining_meshes"] != 0:
            raise RuntimeError(f"{path.name} still has meshes")
        stage.GetRootLayer().Save()
        stage = None
        textures = extract_dir / "textures"
        if textures.exists():
            shutil.rmtree(textures)
        for leftover in list(extract_dir.rglob("*")):
            if leftover.is_file() and leftover.suffix.lower() in {
                ".png", ".jpg", ".jpeg", ".exr"
            }:
                leftover.unlink()
        out = Path(tmp) / path.name
        aligned_usdz(
            extract_dir, out,
            first_file=usdc.relative_to(extract_dir).as_posix())
        shutil.copy2(out, path)
    after = path.stat().st_size
    stats.update(file=path.name, before=before, after=after)
    return stats


def main() -> None:
    if "--i-know-this-breaks-ios-animation" not in __import__("sys").argv:
        raise SystemExit(
            "Refusing to strip animation meshes. iOS RealityKit "
            "needs the skinned mesh bound to the clip. Pass "
            "--i-know-this-breaks-ios-animation only if you are "
            "deliberately rebuilding a non-playback package."
        )
    reports = []
    for path in sorted(ASSETS.glob("*.usdz")):
        if not is_animation_clip(path.name):
            continue
        reports.append(process_file(path))
        r = reports[-1]
        print(
            f"{r['file']:32} {r['before']:8} -> {r['after']:8} "
            f"meshes_removed={r['removed_meshes']} anims={r['animations']}"
        )
    REPORT.write_text(json.dumps(reports, indent=2))
    print("processed", len(reports), "animation clips")
    print("wrote", REPORT)


if __name__ == "__main__":
    main()
