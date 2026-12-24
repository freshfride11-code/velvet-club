#!/usr/bin/env python3
"""Copy the authored rooftop fire into venue-rooftop.usdz."""
from __future__ import annotations

import os
import shutil
import tempfile
import zipfile

from pxr import Sdf, Usd, UsdUtils

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
VENUE = os.path.join(ROOT, "Velvet Club", "Assets3D", "venue-rooftop.usdz")
FIRE = "/tmp/rooftop-fire.usdz"


def unpack(usdz, dest):
    os.makedirs(dest, exist_ok=True)
    with zipfile.ZipFile(usdz) as archive:
        archive.extractall(dest)
    for name in os.listdir(dest):
        if name.endswith((".usdc", ".usda", ".usd")):
            return os.path.join(dest, name)
    raise FileNotFoundError(usdz)


def rebind_fire_materials(stage):
    fixed = 0
    for prim in stage.Traverse():
        path = str(prim.GetPath())
        if not path.startswith("/root/RooftopFire"):
            continue
        rel = prim.GetRelationship("material:binding")
        if not rel:
            continue
        targets = []
        changed = False
        for target in rel.GetTargets():
            text = str(target)
            if text.startswith("/root/_materials/"):
                text = "/root/RooftopFire/_materials/" + text.split("/")[-1]
                changed = True
            targets.append(Sdf.Path(text))
        if changed:
            rel.SetTargets(targets)
            fixed += 1
    print("rebound fire materials", fixed)


def main():
    work = tempfile.mkdtemp(prefix="firecompose-")
    venue_layer = unpack(VENUE, os.path.join(work, "venue"))
    fire_layer = unpack(FIRE, os.path.join(work, "fire"))
    stage = Usd.Stage.Open(venue_layer)
    if stage.GetPrimAtPath("/root/RooftopFire"):
        stage.RemovePrim("/root/RooftopFire")
    fire = Usd.Stage.Open(fire_layer)
    fire_root = fire.GetDefaultPrim() or fire.GetPrimAtPath("/root")
    holder = stage.DefinePrim("/root/RooftopFire", "Xform")
    for child in fire_root.GetChildren():
        dest = holder.GetPath().AppendChild(child.GetName())
        Sdf.CopySpec(fire.GetRootLayer(), child.GetPath(), stage.GetRootLayer(), dest)
        print("copied", child.GetPath(), "->", dest)
    rebind_fire_materials(stage)
    stage.GetRootLayer().Save()
    out = os.path.join(work, "venue-rooftop.usdz")
    UsdUtils.CreateNewUsdzPackage(venue_layer, out)
    shutil.copy2(out, VENUE)
    print("composed fire", os.path.getsize(VENUE))


if __name__ == "__main__":
    main()
