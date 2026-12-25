#!/usr/bin/env python3
"""Extend Velvet Street into a longer dusk boulevard.

The playable strip used to end around x -85 to 99, so the
dead-end building wall sat right ahead of the spawn camera.
This rewrite keeps the venue core (club, boutique, apartment,
rooftop, chapel doors) and tiles the outer west and east
districts further down the road, with matching ground,
windows, lamps, furniture, plants, neon and skyline.

Every mesh keeps its original materials and geom subsets.
The package is rewritten uncompressed and 64-byte aligned.
"""
from __future__ import annotations

import shutil
import tempfile
from pathlib import Path

from pxr import Gf, Sdf, Usd, UsdGeom, Vt

from harden_usdz import aligned_usdz, extract_usdz

ROOT = Path(__file__).resolve().parents[1]
ASSET = ROOT / "Velvet Club" / "Assets3D" / "venue-street.usdz"

# Outer district modules, USD x. Venue doors sit near origin
# and are never copied.
WEST_RANGE = (-114.0, -46.0)
EAST_RANGE = (46.0, 126.0)
WEST_SHIFTS = (-80.0, -160.0)
EAST_SHIFTS = (80.0, 160.0)

SKIP_MESHES = set()


def _as_list(value):
    if value is None:
        return []
    return list(value)


def _face_slices(counts):
    slices = []
    cursor = 0
    for count in counts:
        slices.append((cursor, int(count)))
        cursor += int(count)
    return slices


def _centroid_x(points, ids):
    return sum(points[i][0] for i in ids) / max(len(ids), 1)


def duplicate_mesh_strips(mesh: UsdGeom.Mesh) -> int:
    prim = mesh.GetPrim()
    points = _as_list(mesh.GetPointsAttr().Get())
    counts = [int(c) for c in _as_list(mesh.GetFaceVertexCountsAttr().Get())]
    indices = [int(i) for i in _as_list(mesh.GetFaceVertexIndicesAttr().Get())]
    if not points or not counts:
        return 0

    normals = _as_list(mesh.GetNormalsAttr().Get())
    normals_interp = mesh.GetNormalsInterpolation()
    st = UsdGeom.PrimvarsAPI(prim).GetPrimvar("st")
    st_values = []
    st_indices = []
    st_indexed = False
    st_interp = None
    if st and st.HasValue():
        st_interp = st.GetInterpolation()
        st_values = _as_list(st.Get())
        st_indexed = bool(st.IsIndexed())
        if st_indexed:
            st_indices = [int(i) for i in _as_list(st.GetIndices())]

    subsets = []
    face_subset = [-1] * len(counts)
    for child in prim.GetChildren():
        if child.GetTypeName() != "GeomSubset":
            continue
        subset = UsdGeom.Subset(child)
        face_ids = [int(i) for i in _as_list(subset.GetIndicesAttr().Get())]
        subsets.append({"prim": child, "faces": face_ids})
        for face_id in face_ids:
            if 0 <= face_id < len(face_subset):
                face_subset[face_id] = len(subsets) - 1

    slices = _face_slices(counts)
    copies = [(WEST_RANGE, dx) for dx in WEST_SHIFTS]
    copies += [(EAST_RANGE, dx) for dx in EAST_SHIFTS]

    added_faces = 0
    new_points = list(points)
    new_counts = list(counts)
    new_indices = list(indices)
    new_normals = list(normals)
    new_st = list(st_values)
    new_st_indices = list(st_indices)
    new_subset_faces = [list(item["faces"]) for item in subsets]

    for (x0, x1), dx in copies:
        for face_id, (cursor, count) in enumerate(slices):
            ids = indices[cursor:cursor + count]
            if not ids:
                continue
            cx = _centroid_x(points, ids)
            if cx < x0 or cx > x1:
                continue
            remap = {}
            new_ids = []
            for local, old in enumerate(ids):
                if old not in remap:
                    src = points[old]
                    remap[old] = len(new_points)
                    new_points.append(Gf.Vec3f(src[0] + dx, src[1], src[2]))
                    if normals and normals_interp == UsdGeom.Tokens.vertex:
                        new_normals.append(normals[old])
                new_ids.append(remap[old])
                if normals and normals_interp == UsdGeom.Tokens.faceVarying:
                    new_normals.append(normals[cursor + local])
                if st_values and st_interp == UsdGeom.Tokens.faceVarying:
                    if st_indexed:
                        new_st_indices.append(st_indices[cursor + local])
                    else:
                        new_st.append(st_values[cursor + local])
                elif st_values and st_interp == UsdGeom.Tokens.vertex:
                    if st_indexed:
                        new_st_indices.append(st_indices[old])
                    else:
                        new_st.append(st_values[old])
            new_counts.append(count)
            new_indices.extend(new_ids)
            new_face_id = len(new_counts) - 1
            subset_index = face_subset[face_id]
            if subset_index >= 0:
                new_subset_faces[subset_index].append(new_face_id)
            added_faces += 1
            if normals and normals_interp == UsdGeom.Tokens.uniform:
                new_normals.append(normals[face_id])
            if st_values and st_interp == UsdGeom.Tokens.uniform:
                if st_indexed:
                    new_st_indices.append(st_indices[face_id])
                else:
                    new_st.append(st_values[face_id])

    if added_faces == 0:
        return 0

    mesh.GetPointsAttr().Set(Vt.Vec3fArray(new_points))
    mesh.GetFaceVertexCountsAttr().Set(Vt.IntArray(new_counts))
    mesh.GetFaceVertexIndicesAttr().Set(Vt.IntArray(new_indices))
    if normals:
        mesh.GetNormalsAttr().Set(Vt.Vec3fArray(new_normals))
        mesh.SetNormalsInterpolation(normals_interp)
    if st_values:
        st.Set(Vt.Vec2fArray(new_st))
        if st_indexed:
            st.SetIndices(Vt.IntArray(new_st_indices))
    for item, faces in zip(subsets, new_subset_faces):
        UsdGeom.Subset(item["prim"]).GetIndicesAttr().Set(Vt.IntArray(faces))

    extent = UsdGeom.Boundable.ComputeExtentFromPlugins(mesh, Usd.TimeCode.Default())
    if not extent:
        xs = [p[0] for p in new_points]
        ys = [p[1] for p in new_points]
        zs = [p[2] for p in new_points]
        extent = Vt.Vec3fArray([
            Gf.Vec3f(min(xs), min(ys), min(zs)),
            Gf.Vec3f(max(xs), max(ys), max(zs)),
        ])
    mesh.GetExtentAttr().Set(extent)
    return added_faces


def process_stage(stage: Usd.Stage) -> dict:
    report = {"meshes": {}, "added_faces": 0, "tris_before": 0, "tris_after": 0}

    def count_tris() -> int:
        total = 0
        for prim in stage.Traverse():
            if prim.IsA(UsdGeom.Mesh):
                counts = UsdGeom.Mesh(prim).GetFaceVertexCountsAttr().Get() or []
                total += sum(max(0, int(c) - 2) for c in counts)
        return total

    report["tris_before"] = count_tris()
    for prim in list(stage.Traverse()):
        if not prim.IsA(UsdGeom.Mesh):
            continue
        if prim.GetName() in SKIP_MESHES:
            continue
        added = duplicate_mesh_strips(UsdGeom.Mesh(prim))
        report["meshes"][str(prim.GetPath())] = added
        report["added_faces"] += added
    report["tris_after"] = count_tris()

    bbox = UsdGeom.BBoxCache(
        Usd.TimeCode.Default(), [UsdGeom.Tokens.default_]
    ).ComputeWorldBound(stage.GetPseudoRoot())
    rng = bbox.ComputeAlignedRange()
    report["bounds"] = {
        "min": [rng.GetMin()[i] for i in range(3)],
        "max": [rng.GetMax()[i] for i in range(3)],
    }
    return report


def main() -> None:
    work = Path(tempfile.mkdtemp(prefix="extend-street-"))
    try:
        first = extract_usdz(ASSET, work)
        usd_path = work / first
        stage = Usd.Stage.Open(str(usd_path))
        report = process_stage(stage)
        stage.GetRootLayer().Save()
        aligned_usdz(work, ASSET, first)
        print(report)
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    main()
