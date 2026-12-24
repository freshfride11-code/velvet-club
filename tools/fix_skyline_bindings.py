#!/usr/bin/env python3
"""Repair DetailedSkyline material bindings after USD compose."""
from __future__ import annotations

import os
import shutil
import tempfile
import zipfile

from pxr import Sdf, Usd, UsdUtils

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "Velvet Club", "Assets3D")


def unpack(usdz, dest):
    os.makedirs(dest, exist_ok=True)
    with zipfile.ZipFile(usdz) as archive:
        archive.extractall(dest)
    for name in os.listdir(dest):
        if name.endswith((".usdc", ".usda", ".usd")):
            return os.path.join(dest, name)
    raise FileNotFoundError(usdz)


def fix(venue_name):
    work = tempfile.mkdtemp(prefix="bind-")
    layer = unpack(os.path.join(ASSETS, venue_name), work)
    stage = Usd.Stage.Open(layer)
    fixed = 0
    for prim in stage.Traverse():
        path = str(prim.GetPath())
        if not path.startswith("/root/DetailedSkyline"):
            continue
        rel = prim.GetRelationship("material:binding")
        if not rel:
            continue
        targets = []
        changed = False
        for target in rel.GetTargets():
            text = str(target)
            if text.startswith("/root/_materials/"):
                text = "/root/DetailedSkyline/_materials/" + text.split("/")[-1]
                changed = True
            targets.append(Sdf.Path(text))
        if changed:
            rel.SetTargets(targets)
            fixed += 1
    stage.GetRootLayer().Save()
    out = os.path.join(work, venue_name)
    UsdUtils.CreateNewUsdzPackage(layer, out)
    shutil.copy2(out, os.path.join(ASSETS, venue_name))
    print("fixed", venue_name, "bindings", fixed, "size", os.path.getsize(os.path.join(ASSETS, venue_name)))


def main():
    fix("venue-rooftop.usdz")
    fix("venue-street.usdz")


if __name__ == "__main__":
    main()
