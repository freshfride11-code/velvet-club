#!/usr/bin/env python3
"""Harden shipped USDZ files for RealityKit on iOS.

Fixes that keep the dusk look:
- strip embedded DomeLight prims that compile IBL per instance
- replace EXR swatches with PNG (USDZ on iOS is PNG/JPEG)
- cap skin influences at 4 (RealityKit GPU skinning limit)
- downscale textures above 512
- merge rigid traffic-car meshes by material, keep wheel pivots
- rewrite every package uncompressed and 64-byte aligned
"""
from __future__ import annotations

import io
import os
import shutil
import struct
import tempfile
import zipfile
from collections import defaultdict
from pathlib import Path

from PIL import Image
from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, UsdSkel, UsdUtils, Vt

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "Velvet Club" / "Assets3D"
MAX_TEX = 512
ALIGN = 64


def aligned_usdz(src_dir: Path, dest: Path, first_file: str) -> None:
    """Write an uncompressed USDZ whose every payload is 64-byte aligned."""
    files = []
    for path in sorted(src_dir.rglob("*")):
        if path.is_file():
            rel = path.relative_to(src_dir).as_posix()
            files.append((rel, path.read_bytes()))
    files.sort(key=lambda item: (item[0] != first_file, item[0]))

    buf = io.BytesIO()
    central = []
    for name, data in files:
        name_b = name.encode("utf-8")
        offset = buf.tell()
        # Local header is 30 + name + extra. Data starts after that.
        header_len = 30 + len(name_b)
        pad = (ALIGN - ((offset + header_len) % ALIGN)) % ALIGN
        extra = b"\x00" * pad
        crc = zipfile.crc32(data) & 0xFFFFFFFF
        buf.write(struct.pack(
            "<IHHHHHIIIHH",
            0x04034B50, 20, 0, 0, 0, 0,
            crc, len(data), len(data), len(name_b), len(extra)))
        buf.write(name_b)
        buf.write(extra)
        data_off = buf.tell()
        if data_off % ALIGN != 0:
            raise RuntimeError(f"{dest.name}:{name} data offset {data_off} not aligned")
        buf.write(data)
        central.append((name_b, crc, len(data), offset, len(extra)))

    cd_start = buf.tell()
    for name_b, crc, size, offset, extra_len in central:
        buf.write(struct.pack(
            "<IHHHHHHIIIHHHHHII",
            0x02014B50, 20, 20, 0, 0, 0, 0,
            crc, size, size, len(name_b), extra_len, 0, 0, 0, 0, offset))
        buf.write(name_b)
        buf.write(b"\x00" * extra_len)
    cd_end = buf.tell()
    buf.write(struct.pack(
        "<IHHHHIIH",
        0x06054B50, 0, 0, len(central), len(central),
        cd_end - cd_start, cd_start, 0))
    dest.write_bytes(buf.getvalue())


def extract_usdz(path: Path, dest: Path) -> str:
    dest.mkdir(parents=True, exist_ok=True)
    first = None
    with zipfile.ZipFile(path) as zf:
        for info in zf.infolist():
            if first is None:
                first = info.filename
            target = dest / info.filename
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(zf.read(info.filename))
    if not first:
        raise RuntimeError(f"empty usdz {path}")
    return first


def cap_skin_influences(stage: Usd.Stage, limit: int = 4) -> int:
    changed = 0
    for prim in stage.Traverse():
        if not prim.HasAPI(UsdSkel.BindingAPI):
            continue
        api = UsdSkel.BindingAPI(prim)
        idx_pv = api.GetJointIndicesPrimvar()
        wt_pv = api.GetJointWeightsPrimvar()
        if not idx_pv or not wt_pv:
            continue
        indices = idx_pv.Get()
        weights = wt_pv.Get()
        es = idx_pv.GetElementSize() or 1
        if not indices or not weights or es <= 0:
            continue
        n = min(len(indices), len(weights)) // es
        needs = es > limit
        if not needs:
            for i in range(n):
                nz = sum(1 for k in range(es) if weights[i * es + k] > 1e-6)
                if nz > limit:
                    needs = True
                    break
        if not needs:
            continue
        new_idx = []
        new_wt = []
        for i in range(n):
            pairs = [
                (float(weights[i * es + k]), int(indices[i * es + k]))
                for k in range(es)
            ]
            pairs.sort(key=lambda p: p[0], reverse=True)
            kept = pairs[:limit]
            total = sum(max(0.0, w) for w, _ in kept)
            if total <= 1e-8:
                kept = [(1.0, pairs[0][1] if pairs else 0)]
                total = 1.0
            while len(kept) < limit:
                kept.append((0.0, 0))
            for w, j in kept:
                new_wt.append(max(0.0, w) / total)
                new_idx.append(j)
        idx_pv.Set(Vt.IntArray(new_idx))
        wt_pv.Set(Vt.FloatArray(new_wt))
        idx_pv.SetElementSize(limit)
        wt_pv.SetElementSize(limit)
        changed += 1
    return changed


def strip_lights(stage: Usd.Stage) -> int:
    removed = 0
    paths = []
    for prim in stage.Traverse():
        name = prim.GetTypeName()
        if name in {
            "DomeLight", "SphereLight", "RectLight", "DistantLight",
            "CylinderLight", "DiskLight", "GeometryLight",
        } or prim.GetName() == "env_light":
            paths.append(prim.GetPath())
    for path in paths:
        stage.RemovePrim(path)
        removed += 1
    return removed


def rewrite_exr_to_png(extract_dir: Path, stage: Usd.Stage) -> int:
    converted = 0
    mapping = {}
    for path in list(extract_dir.rglob("*.exr")):
        stem = path.stem  # color_0C0C0C
        rgb = (12, 12, 12)
        if stem.startswith("color_") and len(stem) >= 12:
            hexpart = stem.split("_", 1)[1]
            if len(hexpart) >= 6:
                rgb = tuple(int(hexpart[i:i + 2], 16) for i in (0, 2, 4))
        png_path = path.with_suffix(".png")
        Image.new("RGB", (4, 4), rgb).save(png_path, format="PNG")
        mapping[path.name] = png_path.name
        path.unlink()
        converted += 1
    if not mapping:
        return 0
    for prim in stage.Traverse():
        if not prim.IsA(UsdShade.Shader):
            continue
        shader = UsdShade.Shader(prim)
        for inp in shader.GetInputs():
            value = inp.Get()
            if value is None or not hasattr(value, "path"):
                continue
            asset = value.path
            base = os.path.basename(asset)
            if base in mapping:
                new_path = asset[: -len(base)] + mapping[base]
                inp.Set(Sdf.AssetPath(new_path))
    return converted


def downscale_textures(extract_dir: Path, max_dim: int = MAX_TEX) -> int:
    changed = 0
    for path in extract_dir.rglob("*"):
        if path.suffix.lower() not in {".png", ".jpg", ".jpeg"}:
            continue
        try:
            im = Image.open(path)
        except Exception:
            continue
        w, h = im.size
        if max(w, h) <= max_dim:
            continue
        scale = max_dim / float(max(w, h))
        nw, nh = max(1, int(round(w * scale))), max(1, int(round(h * scale)))
        im = im.resize((nw, nh), Image.Resampling.LANCZOS)
        if path.suffix.lower() in {".jpg", ".jpeg"}:
            if im.mode not in ("RGB", "L"):
                im = im.convert("RGB")
            im.save(path, format="JPEG", quality=90, optimize=True)
        else:
            im.save(path, format="PNG", optimize=True)
        changed += 1
    return changed


def _prim_under_wheel(prim: Usd.Prim) -> bool:
    current = prim
    while current and not current.IsPseudoRoot():
        if current.GetName().startswith("TrafficWheel"):
            return True
        current = current.GetParent()
    return False


def _material_key(prim: Usd.Prim) -> str:
    binding = UsdShade.MaterialBindingAPI(prim).ComputeBoundMaterial()[0]
    if binding:
        return str(binding.GetPath())
    return ""


def _as_vec3(value):
    return Gf.Vec3f(float(value[0]), float(value[1]), float(value[2]))


def _merge_mesh_group(stage, cache, meshes, parent_prim, name_prefix, index,
                      relative_to=None):
        points = []
        normals = []
        sts = []
        counts = []
        indices = []
        any_normals = False
        any_st = False
        vert_base = 0
        parent_inv = None
        if relative_to is not None:
            parent_inv = cache.GetLocalToWorldTransform(relative_to).GetInverse()
        for mesh_prim in meshes:
            mesh = UsdGeom.Mesh(mesh_prim)
            local_pts = mesh.GetPointsAttr().Get() or []
            face_counts = list(mesh.GetFaceVertexCountsAttr().Get() or [])
            face_indices = list(mesh.GetFaceVertexIndicesAttr().Get() or [])
            if not local_pts or not face_counts:
                continue
            xform = cache.GetLocalToWorldTransform(mesh_prim)
            if parent_inv is not None:
                xform = xform * parent_inv
            n_attr = mesh.GetNormalsAttr().Get()
            n_interp = mesh.GetNormalsInterpolation()
            st = UsdGeom.PrimvarsAPI(mesh_prim).GetPrimvar("st")
            st_vals = st.Get() if st else None
            st_interp = st.GetInterpolation() if st else None
            rot = xform.ExtractRotationMatrix()
            for pt in local_pts:
                world = xform.Transform(_as_vec3(pt))
                points.append(Gf.Vec3f(world[0], world[1], world[2]))
            corner = 0
            for count in face_counts:
                for _c in range(count):
                    vi = face_indices[corner]
                    if n_attr:
                        any_normals = True
                        if n_interp == UsdGeom.Tokens.faceVarying and corner < len(n_attr):
                            src_n = n_attr[corner]
                        elif n_interp == UsdGeom.Tokens.vertex and vi < len(n_attr):
                            src_n = n_attr[vi]
                        else:
                            src_n = n_attr[min(corner, len(n_attr) - 1)]
                        wn = rot * _as_vec3(src_n)
                        if wn.GetLength() > 1e-8:
                            wn.Normalize()
                        normals.append(Gf.Vec3f(wn[0], wn[1], wn[2]))
                    else:
                        normals.append(Gf.Vec3f(0, 1, 0))
                    if st_vals:
                        any_st = True
                        if st_interp == UsdGeom.Tokens.faceVarying and corner < len(st_vals):
                            uv = st_vals[corner]
                        elif st_interp == UsdGeom.Tokens.vertex and vi < len(st_vals):
                            uv = st_vals[vi]
                        else:
                            uv = st_vals[min(corner, len(st_vals) - 1)]
                        sts.append(Gf.Vec2f(float(uv[0]), float(uv[1])))
                    else:
                        sts.append(Gf.Vec2f(0, 0))
                    corner += 1
            counts.extend(face_counts)
            indices.extend(i + vert_base for i in face_indices)
            vert_base += len(local_pts)
        if not points or not counts:
            return False
        dest = UsdGeom.Mesh.Define(
            stage, parent_prim.GetPath().AppendChild(f"{name_prefix}_{index:02d}"))
        dest.CreatePointsAttr(Vt.Vec3fArray(points))
        dest.CreateFaceVertexCountsAttr(Vt.IntArray(counts))
        dest.CreateFaceVertexIndicesAttr(Vt.IntArray(indices))
        dest.CreateSubdivisionSchemeAttr("none")
        if any_normals and len(normals) == len(indices):
            dest.CreateNormalsAttr(Vt.Vec3fArray(normals))
            dest.SetNormalsInterpolation(UsdGeom.Tokens.faceVarying)
        if any_st and len(sts) == len(indices):
            pv = UsdGeom.PrimvarsAPI(dest).CreatePrimvar(
                "st", Sdf.ValueTypeNames.TexCoord2fArray,
                UsdGeom.Tokens.faceVarying)
            pv.Set(Vt.Vec2fArray(sts))
        mat_path = _material_key(meshes[0])
        if mat_path:
            mat = UsdShade.Material(stage.GetPrimAtPath(mat_path))
            if mat:
                UsdShade.MaterialBindingAPI.Apply(dest.GetPrim()).Bind(mat)
        return True


def merge_car_meshes(stage: Usd.Stage) -> int:
    """Join rigid car meshes by material. Wheel pivots stay separate."""
    root = stage.GetDefaultPrim() or stage.GetPrimAtPath("/root")
    if not root:
        return 0
    groups = defaultdict(list)
    remove_paths = []
    for prim in list(stage.Traverse()):
        if not prim.IsA(UsdGeom.Mesh):
            continue
        if _prim_under_wheel(prim):
            continue
        groups[_material_key(prim)].append(prim)
        remove_paths.append(prim.GetPath())

    cache = UsdGeom.XformCache()
    merged = 0
    if sum(len(v) for v in groups.values()) > 8:
        for index, (mat_path, meshes) in enumerate(sorted(groups.items())):
            if _merge_mesh_group(stage, cache, meshes, root, "MergedBody", index):
                merged += 1
        for path in remove_paths:
            if stage.GetPrimAtPath(path):
                stage.RemovePrim(path)

    # Merge each wheel's child meshes under the named pivot so
    # spin still works and draw calls drop from ~10 to a few.
    wheel_prims = [
        prim for prim in stage.Traverse()
        if prim.GetName().startswith("TrafficWheel")
        and prim.GetTypeName() == "Xform"
    ]
    for wheel in wheel_prims:
        wheel_groups = defaultdict(list)
        wheel_remove = []
        for prim in Usd.PrimRange(wheel):
            if prim == wheel or not prim.IsA(UsdGeom.Mesh):
                continue
            wheel_groups[_material_key(prim)].append(prim)
            wheel_remove.append(prim.GetPath())
        if len(wheel_remove) <= 2:
            continue
        cache = UsdGeom.XformCache()
        for index, (_mat, meshes) in enumerate(sorted(wheel_groups.items())):
            if _merge_mesh_group(
                    stage, cache, meshes, wheel, "MergedWheel", index,
                    relative_to=wheel):
                merged += 1
        for path in wheel_remove:
            if stage.GetPrimAtPath(path):
                stage.RemovePrim(path)
        # Drop empty leftover wheel child xforms.
        for child in list(wheel.GetChildren()):
            if child.GetTypeName() in {"Xform", "Scope"} and len(child.GetChildren()) == 0:
                stage.RemovePrim(child.GetPath())

    if merged == 0:
        return 0
    # Drop empty Xforms that are not wheels, materials, or root.
    changed = True
    while changed:
        changed = False
        for prim in list(stage.Traverse()):
            if prim == root or prim.IsPseudoRoot():
                continue
            if prim.GetName() in {"_materials"} or prim.GetName().startswith("TrafficWheel"):
                continue
            if _prim_under_wheel(prim):
                continue
            if prim.GetTypeName() in {"Xform", "Scope"} and len(prim.GetChildren()) == 0:
                stage.RemovePrim(prim.GetPath())
                changed = True
    return merged


def flatten_stage(usdc_path: Path) -> None:
    stage = Usd.Stage.Open(str(usdc_path))
    stage.GetRootLayer().Export(str(usdc_path))


def process_file(path: Path) -> dict:
    report = {
        "file": path.name,
        "before": path.stat().st_size,
        "lights": 0,
        "exr": 0,
        "skin": 0,
        "tex": 0,
        "merged": 0,
    }
    with tempfile.TemporaryDirectory() as tmp:
        extract_dir = Path(tmp) / "pkg"
        first = extract_usdz(path, extract_dir)
        usdc_files = list(extract_dir.rglob("*.usdc")) + list(extract_dir.rglob("*.usda"))
        if not usdc_files:
            raise RuntimeError(f"no usd layer in {path.name}")
        usdc = usdc_files[0]
        stage = Usd.Stage.Open(str(usdc))
        report["lights"] = strip_lights(stage)
        report["exr"] = rewrite_exr_to_png(extract_dir, stage)
        if path.name.startswith(("player-", "npc-", "crowd-")):
            report["skin"] = cap_skin_influences(stage)
        if path.name.startswith("traffic-"):
            # Sculpted Mint cars already ship 5-6 meshes with
            # intact wheel pivots. Merging is only for the old
            # procedural 100-mesh exports, and even then it
            # must keep TrafficWheel transforms untouched.
            mesh_count = sum(1 for prim in stage.Traverse()
                             if prim.IsA(UsdGeom.Mesh))
            if mesh_count > 12:
                report["merged"] = merge_car_meshes(stage)
        report["tex"] = downscale_textures(extract_dir)
        stage.GetRootLayer().Save()
        # Re-open exported crate so unused specs drop.
        stage = None
        out = Path(tmp) / path.name
        aligned_usdz(
            extract_dir, out,
            first_file=usdc.relative_to(extract_dir).as_posix())
        shutil.copy2(out, path)
    report["after"] = path.stat().st_size
    return report


def main() -> None:
    reports = []
    for path in sorted(ASSETS.glob("*.usdz")):
        reports.append(process_file(path))
        r = reports[-1]
        print(
            f"{r['file']:32} {r['before']:8} -> {r['after']:8} "
            f"lights={r['lights']} exr={r['exr']} skin={r['skin']} "
            f"tex={r['tex']} merged={r['merged']}"
        )
    print("processed", len(reports), "files")


if __name__ == "__main__":
    main()
