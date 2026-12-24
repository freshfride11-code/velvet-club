#!/usr/bin/env python3
"""Replace blocky venue skylines with detailed towers and drop old parked cars."""
from __future__ import annotations

import os
import shutil
import tempfile
import zipfile

from pxr import Sdf, Usd, UsdUtils

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "Velvet Club", "Assets3D")
SKY = "/tmp/detailed-skyline"


def unpack(usdz, dest):
    os.makedirs(dest, exist_ok=True)
    with zipfile.ZipFile(usdz) as archive:
        archive.extractall(dest)
    for name in os.listdir(dest):
        if name.endswith((".usdc", ".usda", ".usd")):
            return os.path.join(dest, name)
    raise FileNotFoundError(usdz)


def copy_tree_files(src, dst):
    if not os.path.isdir(src):
        return
    os.makedirs(dst, exist_ok=True)
    for name in os.listdir(src):
        s = os.path.join(src, name)
        d = os.path.join(dst, name)
        if os.path.isfile(s):
            shutil.copy2(s, d)


def compose(venue_name, skyline_name, remove_paths):
    work = tempfile.mkdtemp(prefix="compose-")
    venue_dir = os.path.join(work, "venue")
    sky_dir = os.path.join(work, "sky")
    venue_layer = unpack(os.path.join(ASSETS, venue_name), venue_dir)
    sky_layer = unpack(os.path.join(SKY, skyline_name), sky_dir)
    copy_tree_files(os.path.join(sky_dir, "textures"), os.path.join(venue_dir, "textures"))

    stage = Usd.Stage.Open(venue_layer)
    for path in remove_paths:
        if stage.GetPrimAtPath(path):
            stage.RemovePrim(path)
            print("removed", path)

    sky = Usd.Stage.Open(sky_layer)
    sky_root = sky.GetDefaultPrim() or sky.GetPrimAtPath("/root")
    dest_root = stage.GetDefaultPrim() or stage.GetPrimAtPath("/root")
    holder = stage.DefinePrim(dest_root.GetPath().AppendChild("DetailedSkyline"), "Xform")
    for child in sky_root.GetChildren():
        dest = holder.GetPath().AppendChild(child.GetName())
        Sdf.CopySpec(sky.GetRootLayer(), child.GetPath(), stage.GetRootLayer(), dest)
        print("copied", child.GetPath(), "->", dest)
    stage.GetRootLayer().Save()

    out = os.path.join(work, venue_name)
    UsdUtils.CreateNewUsdzPackage(venue_layer, out)
    shutil.copy2(out, os.path.join(ASSETS, venue_name))
    print("composed", venue_name, os.path.getsize(os.path.join(ASSETS, venue_name)))


def main():
    compose(
        "venue-rooftop.usdz",
        "skyline-rooftop.usdz",
        ["/root/RoofSkyline", "/root/RoofWindows", "/root/DetailedSkyline"],
    )
    compose(
        "venue-street.usdz",
        "skyline-street.usdz",
        ["/root/StreetSkyline", "/root/StreetCars", "/root/DetailedSkyline"],
    )


if __name__ == "__main__":
    main()
