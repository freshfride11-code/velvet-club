#!/usr/bin/env python3
"""Convert any GLB (Sketchfab, TRELLIS.2, Hunyuan3D, Meshy, etc.) into a
RealityKit-ready, 64-byte-aligned iOS USDZ with clean UsdPreviewSurface PBR.

Usage:
    python3 tools/glb_to_usdz.py input.glb "Velvet Club/Assets3D/landmark-custom.usdz" \
        --target-height 80 --max-tex 1024 --boost-glass
"""
from __future__ import annotations

import argparse
import io
import os
import struct
import tempfile
import zipfile
from pathlib import Path

import numpy as np
import trimesh
from PIL import Image
from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, Vt

ALIGN = 64


def write_aligned_usdz(src_dir: Path, dest: Path, first_file: str) -> None:
    """Write an uncompressed USDZ whose every payload is 64-byte aligned for iOS RealityKit."""
    files: list[tuple[str, bytes]] = []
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
        header_len = 30 + len(name_b)
        pad = (ALIGN - ((offset + header_len) % ALIGN)) % ALIGN
        extra = b"\x00" * pad
        crc = zipfile.crc32(data) & 0xFFFFFFFF
        buf.write(
            struct.pack(
                "<IHHHHHIIIHH",
                0x04034B50,
                20,
                0,
                0,
                0,
                0,
                crc,
                len(data),
                len(data),
                len(name_b),
                len(extra),
            )
        )
        buf.write(name_b)
        buf.write(extra)
        data_off = buf.tell()
        if data_off % ALIGN != 0:
            raise RuntimeError(f"{dest.name}:{name} offset {data_off} not 64-byte aligned")
        buf.write(data)
        central.append((name_b, crc, len(data), offset, len(extra)))

    cd_start = buf.tell()
    for name_b, crc, size, offset, _ in central:
        buf.write(
            struct.pack(
                "<IHHHHHHIIIHHHHHII",
                0x02014B50,
                20,
                20,
                0,
                0,
                0,
                0,
                crc,
                size,
                size,
                len(name_b),
                0,
                0,
                0,
                0,
                0,
                offset,
            )
        )
        buf.write(name_b)
    cd_size = buf.tell() - cd_start
    buf.write(
        struct.pack(
            "<IHHHHIIH",
            0x06054B50,
            0,
            0,
            len(central),
            len(central),
            cd_size,
            cd_start,
            0,
        )
    )
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_bytes(buf.getvalue())


def save_texture(img: Image.Image, out_path: Path, max_tex: int, is_color: bool = True) -> str:
    w, h = img.size
    if max(w, h) > max_tex:
        scale = max_tex / float(max(w, h))
        img = img.resize((max(4, int(w * scale)), max(4, int(h * scale))), Image.Resampling.LANCZOS)
    if is_color:
        img = img.convert("RGB")
        img.save(out_path, format="JPEG", quality=88, optimize=True)
    else:
        img = img.convert("L")
        img.save(out_path, format="PNG", optimize=True)
    return out_path.name


def build_material(
    stage: Usd.Stage,
    mat_path: str,
    tex_dir: Path,
    base_color: tuple[float, float, float],
    roughness: float,
    metallic: float,
    albedo_img: Image.Image | None,
    max_tex: int,
    mat_idx: int,
) -> UsdShade.Material:
    mat = UsdShade.Material.Define(stage, mat_path)
    pbr = UsdShade.Shader.Define(stage, f"{mat_path}/PBRShader")
    pbr.CreateIdAttr("UsdPreviewSurface")
    pbr.CreateInput("useSpecularWorkflow", Sdf.ValueTypeNames.Int).Set(0)
    pbr.CreateInput("roughness", Sdf.ValueTypeNames.Float).Set(float(roughness))
    pbr.CreateInput("metallic", Sdf.ValueTypeNames.Float).Set(float(metallic))
    pbr.CreateInput("ior", Sdf.ValueTypeNames.Float).Set(1.5)

    if albedo_img is not None:
        tex_name = save_texture(albedo_img, tex_dir / f"mat_{mat_idx}_albedo.jpg", max_tex, True)
        st_reader = UsdShade.Shader.Define(stage, f"{mat_path}/stReader")
        st_reader.CreateIdAttr("UsdPrimvarReader_float2")
        st_reader.CreateInput("varname", Sdf.ValueTypeNames.Token).Set("st")
        st_out = st_reader.CreateOutput("result", Sdf.ValueTypeNames.Float2)

        tex = UsdShade.Shader.Define(stage, f"{mat_path}/DiffuseTex")
        tex.CreateIdAttr("UsdUVTexture")
        tex.CreateInput("file", Sdf.ValueTypeNames.Asset).Set(f"textures/{tex_name}")
        tex.CreateInput("sourceColorSpace", Sdf.ValueTypeNames.Token).Set("sRGB")
        tex.CreateInput("wrapS", Sdf.ValueTypeNames.Token).Set("repeat")
        tex.CreateInput("wrapT", Sdf.ValueTypeNames.Token).Set("repeat")
        tex.CreateInput("st", Sdf.ValueTypeNames.Float2).ConnectToSource(st_out)
        tex_rgb = tex.CreateOutput("rgb", Sdf.ValueTypeNames.Float3)
        pbr.CreateInput("diffuseColor", Sdf.ValueTypeNames.Color3f).ConnectToSource(tex_rgb)
    else:
        pbr.CreateInput("diffuseColor", Sdf.ValueTypeNames.Color3f).Set(Gf.Vec3f(*base_color))

    mat.CreateSurfaceOutput().ConnectToSource(pbr.ConnectableAPI(), "surface")
    return mat


def convert_glb_to_usdz(
    src_glb: Path,
    dest_usdz: Path,
    target_height: float | None = None,
    target_footprint: float | None = None,
    max_tex: int = 1024,
    boost_glass: bool = False,
) -> None:
    loaded = trimesh.load(str(src_glb), force="scene")
    if isinstance(loaded, trimesh.Trimesh):
        scene = trimesh.Scene([loaded])
    else:
        scene = loaded

    meshes: list[tuple[str, trimesh.Trimesh]] = []
    for node_name in scene.graph.nodes_geometry:
        transform, geom_name = scene.graph[node_name]
        geom = scene.geometry[geom_name]
        if not isinstance(geom, trimesh.Trimesh) or len(geom.faces) == 0:
            continue
        m = geom.copy()
        m.apply_transform(transform)
        meshes.append((geom_name, m))

    if not meshes:
        raise RuntimeError(f"No triangle geometry found in {src_glb}")

    all_verts = np.vstack([m.vertices for _, m in meshes])
    vmin = all_verts.min(axis=0)
    vmax = all_verts.max(axis=0)
    center_xz = np.array([(vmin[0] + vmax[0]) * 0.5, vmin[1], (vmin[2] + vmax[2]) * 0.5])
    extents = vmax - vmin

    scale = 1.0
    if target_height is not None and extents[1] > 1e-4:
        scale = target_height / float(extents[1])
    elif target_footprint is not None and max(extents[0], extents[2]) > 1e-4:
        scale = target_footprint / float(max(extents[0], extents[2]))

    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        tex_dir = tmp_dir / "textures"
        tex_dir.mkdir(parents=True, exist_ok=True)
        usdc_name = f"{dest_usdz.stem}.usdc"
        stage = Usd.Stage.CreateNew(str(tmp_dir / usdc_name))
        UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.y)
        UsdGeom.SetStageMetersPerUnit(stage, 1.0)

        root = UsdGeom.Xform.Define(stage, "/Root")
        stage.SetDefaultPrim(root.GetPrim())
        UsdGeom.Scope.Define(stage, "/Root/Materials")

        total_tris = 0
        for idx, (gname, m) in enumerate(meshes):
            verts = (m.vertices - center_xz) * scale
            faces = m.faces
            total_tris += len(faces)

            safe_name = "".join(ch if ch.isalnum() else "_" for ch in gname)[:32] or f"Mesh_{idx}"
            mesh_prim = UsdGeom.Mesh.Define(stage, f"/Root/{safe_name}_{idx}")
            mesh_prim.CreateSubdivisionSchemeAttr().Set(UsdGeom.Tokens.none)
            mesh_prim.CreateOrientationAttr().Set(UsdGeom.Tokens.rightHanded)
            mesh_prim.CreatePointsAttr([Gf.Vec3f(float(v[0]), float(v[1]), float(v[2])) for v in verts])
            mesh_prim.CreateFaceVertexCountsAttr([3] * len(faces))
            mesh_prim.CreateFaceVertexIndicesAttr(faces.reshape(-1).astype(int).tolist())

            if m.vertex_normals is not None and len(m.vertex_normals) == len(verts):
                norms = [Gf.Vec3f(float(n[0]), float(n[1]), float(n[2])) for n in m.vertex_normals]
                mesh_prim.CreateNormalsAttr(norms)
                mesh_prim.SetNormalsInterpolation(UsdGeom.Tokens.vertex)

            uv = getattr(m.visual, "uv", None)
            if uv is not None and len(uv) == len(verts):
                primvars = UsdGeom.PrimvarsAPI(mesh_prim)
                st = primvars.CreatePrimvar("st", Sdf.ValueTypeNames.TexCoord2fArray, UsdGeom.Tokens.vertex)
                st.Set([Gf.Vec2f(float(u[0]), float(u[1])) for u in uv])

            albedo_img = None
            base_color = (0.72, 0.74, 0.78)
            roughness = 0.45
            metallic = 0.1
            mat_obj = getattr(m.visual, "material", None)
            if mat_obj is not None:
                if hasattr(mat_obj, "baseColorTexture") and mat_obj.baseColorTexture is not None:
                    albedo_img = mat_obj.baseColorTexture
                elif hasattr(mat_obj, "image") and mat_obj.image is not None:
                    albedo_img = mat_obj.image
                if hasattr(mat_obj, "baseColorFactor") and mat_obj.baseColorFactor is not None:
                    cf = mat_obj.baseColorFactor
                    if len(cf) >= 3:
                        div = 255.0 if max(cf[:3]) > 1.0 else 1.0
                        base_color = (float(cf[0]) / div, float(cf[1]) / div, float(cf[2]) / div)
                if hasattr(mat_obj, "roughnessFactor") and mat_obj.roughnessFactor is not None:
                    roughness = float(mat_obj.roughnessFactor)
                if hasattr(mat_obj, "metallicFactor") and mat_obj.metallicFactor is not None:
                    metallic = float(mat_obj.metallicFactor)

            if boost_glass:
                roughness = min(roughness, 0.22)
                metallic = max(metallic, 0.25)

            usd_mat = build_material(
                stage,
                f"/Root/Materials/Mat_{idx}",
                tex_dir,
                base_color,
                roughness,
                metallic,
                albedo_img,
                max_tex,
                idx,
            )
            UsdShade.MaterialBindingAPI.Apply(mesh_prim.GetPrim()).Bind(usd_mat)

        stage.GetRootLayer().Save()
        write_aligned_usdz(tmp_dir, dest_usdz, usdc_name)
        print(f"Wrote {dest_usdz} ({dest_usdz.stat().st_size / 1024:.1f} KB, {total_tris:,} tris)")


def main() -> None:
    parser = argparse.ArgumentParser(description="Convert GLB to RealityKit-ready 64-byte aligned USDZ.")
    parser.add_argument("input_glb", type=Path)
    parser.add_argument("output_usdz", type=Path)
    parser.add_argument("--target-height", type=float, default=None)
    parser.add_argument("--target-footprint", type=float, default=None)
    parser.add_argument("--max-tex", type=int, default=1024)
    parser.add_argument("--boost-glass", action="store_true")
    args = parser.parse_args()
    convert_glb_to_usdz(
        args.input_glb,
        args.output_usdz,
        target_height=args.target_height,
        target_footprint=args.target_footprint,
        max_tex=args.max_tex,
        boost_glass=args.boost_glass,
    )


if __name__ == "__main__":
    main()
