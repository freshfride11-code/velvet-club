#!/usr/bin/env python3
"""Static verifier for all 11 Velvet City mobile graphics upgrade techniques."""

from __future__ import annotations

import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
APP_DIR = ROOT / "Velvet Club"
GFX_DIR = APP_DIR / "Graphics"
PBXPROJ = ROOT / "Velvet Club.xcodeproj" / "project.pbxproj"

NEW_SWIFT_FILES = [
    GFX_DIR / "GraphicsSettings.swift",
    GFX_DIR / "CarPaintShader.swift",
    GFX_DIR / "GraphicsSettingsView.swift",
    GFX_DIR / "WorldSurfaceShaders.swift",
    GFX_DIR / "RacingEffectsSystem.swift",
]

MODIFIED_SWIFT_FILES = [
    APP_DIR / "RenderPolish.swift",
    APP_DIR / "PlayerCar.swift",
    APP_DIR / "TrafficSystem.swift",
    APP_DIR / "CityEnvironment.swift",
    APP_DIR / "CityChunkStreamer.swift",
    APP_DIR / "CityHUDViews.swift",
    APP_DIR / "ContentView.swift",
    APP_DIR / "GameViewModel.swift",
]

METAL_FILES = [
    GFX_DIR / "ClearcoatFlake.metal",
    GFX_DIR / "VelvetGraphicsShaders.metal",
]


def strip_comments_and_strings(source: str) -> str:
    out: list[str] = []
    i = 0
    n = len(source)
    block_depth = 0
    while i < n:
        ch = source[i]
        nxt = source[i + 1] if i + 1 < n else ""
        if block_depth > 0:
            if ch == "/" and nxt == "*":
                block_depth += 1
                i += 2
            elif ch == "*" and nxt == "/":
                block_depth -= 1
                i += 2
            else:
                i += 1
            continue
        if ch == "/" and nxt == "/":
            while i < n and source[i] != "\n":
                i += 1
            continue
        if ch == "/" and nxt == "*":
            block_depth = 1
            i += 2
            continue
        if source.startswith('"""', i):
            i += 3
            while i < n and not source.startswith('"""', i):
                i += 1
            i += 3
            continue
        if ch == '"':
            i += 1
            while i < n:
                if source[i] == "\\":
                    i += 2
                    continue
                if source[i] == '"':
                    i += 1
                    break
                i += 1
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def check_delimiters(path: pathlib.Path, source: str) -> list[str]:
    cleaned = strip_comments_and_strings(source)
    pairs = {")": "(", "]": "[", "}": "{"}
    stack: list[tuple[str, int]] = []
    errors: list[str] = []
    line = 1
    for ch in cleaned:
        if ch == "\n":
            line += 1
        elif ch in "([{":
            stack.append((ch, line))
        elif ch in pairs:
            if not stack or stack[-1][0] != pairs[ch]:
                errors.append(f"{path.name}:{line}: unmatched closing '{ch}'")
            else:
                stack.pop()
    for opener, open_line in stack:
        errors.append(f"{path.name}:{open_line}: unclosed '{opener}'")
    return errors


def main() -> int:
    errors: list[str] = []
    emoji_re = re.compile(
        "[\U0001F300-\U0001FAFF\U00002600-\U000027BF]",
        flags=re.UNICODE,
    )

    for path in NEW_SWIFT_FILES + MODIFIED_SWIFT_FILES + METAL_FILES:
        if not path.exists():
            errors.append(f"Missing expected file: {path}")
            continue
        text = path.read_text(encoding="utf-8")
        errors.extend(check_delimiters(path, text))

        if path in NEW_SWIFT_FILES or path in [
            APP_DIR / "RenderPolish.swift",
            APP_DIR / "PlayerCar.swift",
            APP_DIR / "CityEnvironment.swift",
            APP_DIR / "CityChunkStreamer.swift",
            APP_DIR / "CityHUDViews.swift",
            APP_DIR / "ContentView.swift",
        ]:
            unwraps = re.findall(r"[A-Za-z0-9_\)\]]!(?![=])", text)
            if unwraps:
                errors.append(f"{path.name}: contains force unwrap / trailing '!': {unwraps[:8]}")

        if path in NEW_SWIFT_FILES + METAL_FILES:
            if re.search(r"\b(TODO|FIXME)\b", text):
                errors.append(f"{path.name}: contains TODO/FIXME")
            if "\u2014" in text:
                errors.append(f"{path.name}: contains em dash")
            if emoji_re.search(text):
                errors.append(f"{path.name}: contains emoji")

    doc = ROOT / "GRAPHICS-UPGRADE.md"
    if not doc.exists():
        errors.append("Missing GRAPHICS-UPGRADE.md")
    else:
        dtext = doc.read_text(encoding="utf-8")
        if "\u2014" in dtext:
            errors.append("GRAPHICS-UPGRADE.md: contains em dash")
        if emoji_re.search(dtext):
            errors.append("GRAPHICS-UPGRADE.md: contains emoji")

    clearcoat_metal = (GFX_DIR / "ClearcoatFlake.metal").read_text(encoding="utf-8")
    world_metal = (GFX_DIR / "VelvetGraphicsShaders.metal").read_text(encoding="utf-8")
    car_swift = (GFX_DIR / "CarPaintShader.swift").read_text(encoding="utf-8")
    world_swift = (GFX_DIR / "WorldSurfaceShaders.swift").read_text(encoding="utf-8")
    settings_swift = (GFX_DIR / "GraphicsSettings.swift").read_text(encoding="utf-8")
    gvm_swift = (APP_DIR / "GameViewModel.swift").read_text(encoding="utf-8")
    cv_swift = (APP_DIR / "ContentView.swift").read_text(encoding="utf-8")

    # Metal <-> Swift contracts for all 7 shader functions
    if "#include <RealityKit/RealityKit.h>" not in clearcoat_metal:
        errors.append("ClearcoatFlake.metal missing RealityKit header")
    if "#include <RealityKit/RealityKit.h>" not in world_metal:
        errors.append("VelvetGraphicsShaders.metal missing RealityKit header")

    if "void clearcoatFlakeSurface(realitykit::surface_parameters params)" not in clearcoat_metal:
        errors.append("ClearcoatFlake.metal missing clearcoatFlakeSurface")
    if '"clearcoatFlakeSurface"' not in car_swift:
        errors.append("CarPaintShader.swift missing clearcoatFlakeSurface binding")

    world_shaders = [
        "roadParallaxSurface",
        "leafTranslucencySurface",
        "waterRippleSurface",
        "volumetricSmokeSurface",
        "heatHazeShimmerSurface",
        "godRaySurface",
    ]
    for fn in world_shaders:
        if f"void {fn}(realitykit::surface_parameters params)" not in world_metal:
            errors.append(f"VelvetGraphicsShaders.metal missing {fn}")
        if f'"{fn}"' not in world_swift:
            errors.append(f"WorldSurfaceShaders.swift missing {fn} binding")

    expected_effects = [
        "photoscannedAssets",
        "clearcoatFlakePaint",
        "dynamicReflections",
        "roadParallaxOcclusion",
        "leafTranslucency",
        "cascadedShadows",
        "waterRipples",
        "volumetricSmoke",
        "heatHazeShimmer",
        "godRays",
        "motionBlurApprox",
    ]
    for eff in expected_effects:
        if f"case {eff}" not in settings_swift:
            errors.append(f"GraphicsSettings.swift missing case {eff}")
        if f"var {eff}: Bool = true" not in settings_swift:
            errors.append(f"GraphicsSettings.swift: {eff} is not defaulted true")

    if "var status: GraphicsEffectStatus {\n        .ready\n    }" not in settings_swift:
        errors.append("GraphicsSettings.swift: not all effects marked .ready")

    for hook in ["racingEffects.attach", "racingEffects.update", "racingEffects.loadScenicProps", "DynamicIBLProbes.apply"]:
        if hook not in gvm_swift:
            errors.append(f"GameViewModel.swift missing {hook}")

    if "SpeedBlurOverlay" not in cv_swift or "GraphicsSettingsView" not in cv_swift:
        errors.append("ContentView.swift missing SpeedBlurOverlay or GraphicsSettingsView")

    pbx = PBXPROJ.read_text(encoding="utf-8")
    if "PBXFileSystemSynchronizedRootGroup" not in pbx:
        errors.append("project.pbxproj missing PBXFileSystemSynchronizedRootGroup")

    # Repo-wide pre-build safety checks across all Swift & Metal files
    leading_dot_re = re.compile(r"(?<![0-9A-Za-z_.\)\]" + "%?])\\.[0-9]+")
    for swift_path in sorted(APP_DIR.rglob("*.swift")):
        stext = swift_path.read_text(encoding="utf-8")
        cleaned = strip_comments_and_strings(stext)
        errors.extend(check_delimiters(swift_path, stext))
        bad_decimals = leading_dot_re.findall(cleaned)
        if bad_decimals:
            errors.append(f"{swift_path.name}: invalid leading-dot float literals: {bad_decimals[:8]}")
        if swift_path.name in ("ContentView.swift", "CityHUDViews.swift", "GraphicsSettingsView.swift"):
            if "DispatchQueue.main.asyncAfter" in cleaned:
                errors.append(f"{swift_path.name}: contains DispatchQueue.main.asyncAfter (use .task/Task.sleep)")

    for metal_path in METAL_FILES:
        mtext = metal_path.read_text(encoding="utf-8")
        if re.search(r"\bhalf4\s+\w+\s*=\s*params\.textures\(\)\.base_color\(\)\.sample", mtext):
            errors.append(f"{metal_path.name}: uncast half4 base_color().sample; cast to (half3)")
        if re.search(r"\bpow\s*\(\s*dist\s*-", mtext):
            errors.append(f"{metal_path.name}: fast-math unsafe pow(dist - ...); multiply instead")

    if errors:
        print("VERIFICATION FAILED:")
        for err in errors:
            print(f"  - {err}")
        return 1

    print("Graphics upgrade check OK: 11/11 effects ready & default ON, 7 Metal shaders matched, zero rule violations.")
    print("ALL CHECKS PASSED")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
