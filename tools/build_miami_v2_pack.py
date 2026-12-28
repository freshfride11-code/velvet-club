#!/usr/bin/env python3
"""
tools/build_miami_v2_pack.py

Builds or upgrades a Velvet Club Cloudflare remote pack (e.g. server-updates-v71.zip)
for the extended 3.6 km x 2.6 km Miami v2 world (`flags["world.miamiV2"] = true`).

Modes:
  1. Upgrade an existing legacy pack (keeps all indoor sceneOps, car/prop USDZs,
     textures, audio, UI, dialogue, and economy tuning, while stripping the old
     535 m diorama street sceneOps and double-scaled v29-taxi props and updating
     all world/traffic/camera/delivery-bay bounds to Miami v2):
       python3 tools/build_miami_v2_pack.py \
         --from-pack server-updates-v68.zip \
         --version 71 \
         --out server-updates-v71.zip

  2. Generate a clean standalone Miami v2 config-only pack (v71) from scratch:
       python3 tools/build_miami_v2_pack.py \
         --version 71 \
         --out server-updates-v71.zip

Prints a ready-to-paste Cloudflare manifest.json entry with SHA-256 and byte size.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import pathlib
import zipfile
from typing import Any

MIAMI_V2_FLAGS: dict[str, bool] = {
    "world.miamiV2": True,
    "stream.skylineEnabled": True,
    "stream.hazeEnabled": True,
    "stream.skyLifeEnabled": True,
    "miami.enabled": True,
    "miami.decoTrimEnabled": False,
    "miami.neonBoardsEnabled": False,
    "miami.awningsEnabled": False,
    "miami.stringLightsEnabled": False,
    "miami.beachPropsEnabled": True,
    "miami.skylineEnabled": True,
    "miami.palmUplightsEnabled": True,
    "miami.propsEnabled": True,
    "strip.storefrontsEnabled": False,
    "strip.dressingEnabled": True,
    "strip.signalsEnabled": True,
    "strip.conesEnabled": False,
    "venue.furnitureEnabled": True,
    "venue.muralsEnabled": True,
    "venue.signpostsEnabled": True,
    "traffic.enabled": True,
    "traffic.crossEnabled": True,
    "traffic.parkedEnabled": True,
    "scene.dslEnabled": True,
}

MIAMI_V2_NUMBERS: dict[str, float] = {
    "camera.far": 2800.0,
    "car.deliveryBayX": 84.0,
    "car.deliveryBayZ": 15.75,
    "car.displayBayZ": 15.75,
    "traffic.minX": -1120.0,
    "traffic.maxX": 2080.0,
    "traffic.minZ": -1140.0,
    "traffic.maxZ": 1140.0,
    "traffic.northboundLaneX": -137.4,
    "traffic.southboundLaneX": -142.6,
    "traffic.stadiumNorthLaneX": 62.6,
    "traffic.stadiumSouthLaneX": 57.4,
    "stream.groundWidth": 3600.0,
    "stream.groundDepth": 2600.0,
    "stream.seaWidth": 7200.0,
    "stream.seaDepth": 5600.0,
    "stream.hazeRadius": 960.0,
    "venue.groundTileSize": 16.0,
    "venue.roadSegmentLength": 16.0,
    "venue.sidewalkTileSize": 8.0,
    "map.radarHalfSpan": 320.0,
    "crowd.streetMaxWalkers": 8.0,
}

LEGACY_KEYS_TO_REMOVE: set[str] = {
    "stream.radius",
    "stream.shellRadius",
    "stream.skylinePoolSize",
    "ferris.x",
    "ferris.z",
    "ferris.yaw",
    "cityGen.coreMinX",
    "cityGen.coreMaxX",
    "cityGen.coreMinZ",
    "cityGen.coreMaxZ",
    "cityGen.generatedOps",
}

LEGACY_TEXTS_TO_REMOVE: set[str] = {
    "catalog.buildingPrefix",
    "catalog.skyscrapersPrefix",
    "catalog.shopsPrefix",
    "catalog.landmarksPrefix",
    "catalog.villasPrefix",
    "catalog.trafficCarsPrefix",
    "catalog.airportsPrefix",
    "catalog.campusesPrefix",
    "catalog.harborsPrefix",
    "catalog.transitsPrefix",
}

LEGACY_LISTS_TO_REMOVE: set[str] = {
    "catalog.excludedAssets",
    "catalog.miamiArtDeco",
    "catalog.miamiSkyscrapers",
    "catalog.miamiVillas",
    "strip.crosswalkXs",
    "car.displayBayXs",
}


def upgrade_pack_json(raw: dict[str, Any], version: int, pack_id: str) -> tuple[dict[str, Any], int]:
    pack = dict(raw)
    pack["schemaVersion"] = max(int(pack.get("schemaVersion", 5) or 5), 5)
    pack["schema"] = max(int(pack.get("schema", 5) or 5), 5)
    pack["id"] = pack_id
    pack["version"] = version
    pack["name"] = f"Velvet Club Miami v2 Pack v{version}"

    flags = dict(pack.get("flags") or {})
    flags.update(MIAMI_V2_FLAGS)
    pack["flags"] = flags

    numbers = dict(pack.get("numbers") or {})
    for key in LEGACY_KEYS_TO_REMOVE:
        numbers.pop(key, None)
    numbers.update(MIAMI_V2_NUMBERS)
    pack["numbers"] = numbers

    if isinstance(pack.get("texts"), dict):
        texts = dict(pack["texts"])
        for key in LEGACY_TEXTS_TO_REMOVE:
            texts.pop(key, None)
        pack["texts"] = texts

    if isinstance(pack.get("lists"), dict):
        lists = dict(pack["lists"])
        for key in LEGACY_LISTS_TO_REMOVE:
            lists.pop(key, None)
        pack["lists"] = lists

    # Drop legacy street layout overrides (old 535 m diorama walkAreas/colliders)
    if isinstance(pack.get("venueLayoutOverrides"), dict):
        overrides = dict(pack["venueLayoutOverrides"])
        overrides.pop("street", None)
        pack["venueLayoutOverrides"] = overrides

    # Strip pre-v2 street sceneOps (including double-scaled v29-taxi props)
    # while keeping every indoor venue op intact.
    stripped_ops = 0
    if isinstance(pack.get("scene"), dict) and isinstance(pack["scene"].get("ops"), list):
        kept_ops = []
        for op in pack["scene"]["ops"]:
            if isinstance(op, dict) and op.get("venue") == "street":
                stripped_ops += 1
                continue
            kept_ops.append(op)
        scene_copy = dict(pack["scene"])
        scene_copy["ops"] = kept_ops
        pack["scene"] = scene_copy

    return pack, stripped_ops


def build_pack(from_pack: pathlib.Path | None, version: int, out_path: pathlib.Path) -> None:
    pack_id = f"server-updates-v{version}"
    stripped_ops = 0
    copied_files = 0

    out_path.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out_path, "w", compression=zipfile.ZIP_DEFLATED) as zout:
        if from_pack is not None:
            with zipfile.ZipFile(from_pack, "r") as zin:
                raw_pack = json.loads(zin.read("pack.json")) if "pack.json" in zin.namelist() else {}
                upgraded, stripped_ops = upgrade_pack_json(raw_pack, version, pack_id)
                zout.writestr("pack.json", json.dumps(upgraded, indent=2))
                for info in zin.infolist():
                    if info.filename == "pack.json":
                        continue
                    zout.writestr(info, zin.read(info.filename))
                    copied_files += 1
        else:
            upgraded, stripped_ops = upgrade_pack_json({}, version, pack_id)
            zout.writestr("pack.json", json.dumps(upgraded, indent=2))

    data = out_path.read_bytes()
    sha256 = hashlib.sha256(data).hexdigest()
    print(f"Wrote {out_path} ({len(data):,} bytes, {copied_files} bundled asset files kept, {stripped_ops} legacy street ops stripped)")
    print("Cloudflare manifest.json entry:")
    manifest_entry = {
        "id": pack_id,
        "version": version,
        "schemaVersion": 5,
        "file": out_path.name,
        "sha256": sha256,
        "size": len(data),
        "miamiV2": True,
    }
    print(json.dumps(manifest_entry, indent=2))


def main() -> None:
    parser = argparse.ArgumentParser(description="Build or upgrade a Velvet Club Cloudflare pack for Miami v2.")
    parser.add_argument("--from-pack", type=pathlib.Path, default=None, help="Optional legacy pack zip (e.g. server-updates-v68.zip) to upgrade.")
    parser.add_argument("--version", type=int, default=71, help="Target pack version number (default: 71).")
    parser.add_argument("--out", type=pathlib.Path, required=True, help="Output zip path (e.g. server-updates-v71.zip).")
    args = parser.parse_args()
    build_pack(args.from_pack, args.version, args.out)


if __name__ == "__main__":
    main()
