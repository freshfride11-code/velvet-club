#!/usr/bin/env python3
"""Fail if any sceneOp scaleXYZ in a pack is non-uniform.

Usage: python3 tools/check_uniform_scale.py <pack.json> [...]

A scaleXYZ whose largest/smallest axis ratio exceeds
1.02 squashes the model (the v75 coast-guard sy 10.5
against sx 26.3 molded look). Asset and target ops are
also collapsed to the geometric mean at runtime by
ServerSceneDSL.scaleVector; this check keeps packs
authored uniform in the first place. Bare shape ops
are checked too: shapes carry size, so stretch scale
on them is authoring noise.
"""
import json
import sys

MAX_RATIO = 1.02


def check(path):
    with open(path) as f:
        pack = json.load(f)
    failures = []
    checked = 0
    for op in pack.get("sceneOps", []):
        xyz = op.get("scaleXYZ")
        if not xyz:
            continue
        checked += 1
        values = [float(v) for v in xyz]
        if len(values) != 3 or min(values) <= 0:
            failures.append(
                f"{op.get('id', '?')}: scaleXYZ {xyz} "
                "is not three positive numbers")
            continue
        ratio = max(values) / min(values)
        if ratio > MAX_RATIO:
            failures.append(
                f"{op.get('id', '?')}: scaleXYZ {xyz} "
                f"ratio {ratio:.3f} > {MAX_RATIO}")
    label = f"{path}: {checked} scaleXYZ ops checked"
    if failures:
        print(f"FAIL {label}")
        for failure in failures:
            print(f"  {failure}")
        return 1
    print(f"OK {label}, all uniform within {MAX_RATIO}")
    return 0


if __name__ == "__main__":
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(2)
    sys.exit(max(check(path) for path in sys.argv[1:]))
