#!/usr/bin/env python3
"""Verify shipped USDZ packages, Swift crash guards, and Swift 6 isolation."""
from __future__ import annotations

import io
import json
import math
import re
import shutil
import struct
import subprocess
import sys
import zipfile
from pathlib import Path

try:
    from PIL import Image
    from pxr import Usd, UsdGeom, UsdSkel
except ImportError:  # Isolation audit can run without USD wheels.
    Image = None
    Usd = None
    UsdGeom = None
    UsdSkel = None

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "Velvet Club" / "Assets3D"
SWIFT = ROOT / "Velvet Club"
REPORT = ROOT / "crash-hardening-verify.json"

MAX_TEX = {
    "player-": 512,
    "npc-": 256,
    "crowd-": 128,
    "traffic-": 512,
    "venue-": 512,
    "velvet-": 512,
    "sign-": 512,
    "bottle-": 512,
}
MAX_TRIS = {
    "venue-street.usdz": 240_000,
    "velvet-club-opt.usdz": 90_000,
    "traffic-": 32_000,
    "player-": 20_000,
    "npc-": 8_000,
    "crowd-": 5_000,
}
ANIMATION_SUFFIXES = ("-walk.usdz", "-dance.usdz", "-sit.usdz", "-signwalk.usdz")


def is_animation_clip(name: str) -> bool:
    if not name.startswith(("npc-", "player-")):
        return False
    return any(name.endswith(suffix) for suffix in ANIMATION_SUFFIXES)


def budget_for(name: str, table: dict, default: int) -> int:
    if name in table:
        return table[name]
    for prefix, value in table.items():
        if prefix.endswith("-") and name.startswith(prefix):
            return value
    return default


def check_alignment(path: Path) -> list[str]:
    errors = []
    data = path.read_bytes()
    try:
        bad = zipfile.ZipFile(path).testzip()
        if bad:
            errors.append(f"zip integrity failed at {bad}")
    except Exception as exc:
        return [f"zip open failed: {exc}"]
    off = 0
    entries = 0
    while off + 30 <= len(data) and data[off:off + 4] == b"PK\x03\x04":
        method = struct.unpack_from("<H", data, off + 8)[0]
        namelen = struct.unpack_from("<H", data, off + 26)[0]
        extralen = struct.unpack_from("<H", data, off + 28)[0]
        compsize = struct.unpack_from("<I", data, off + 18)[0]
        name = data[off + 30:off + 30 + namelen].decode("utf-8", "replace")
        data_off = off + 30 + namelen + extralen
        if method != 0:
            errors.append(f"{name} is compressed")
        if data_off % 64:
            errors.append(f"{name} data offset {data_off} not 64-byte aligned")
        entries += 1
        off = data_off + compsize
    if entries == 0:
        errors.append("no zip entries")
    return errors


def inspect_usdz(path: Path) -> dict:
    if Image is None or Usd is None:
        return {
            "file": path.name,
            "bytes": path.stat().st_size,
            "errors": ["PIL/pxr unavailable"],
            "warnings": [],
        }
    item = {
        "file": path.name,
        "bytes": path.stat().st_size,
        "errors": [],
        "warnings": [],
    }
    item["errors"].extend(check_alignment(path))
    stage = Usd.Stage.Open(str(path))
    if not stage:
        item["errors"].append("USD stage failed to open")
        return item
    tris = 0
    meshes = 0
    lights = []
    max_inf = 0
    over4 = 0
    nan_pts = 0
    wheels = set()
    for prim in stage.Traverse():
        type_name = prim.GetTypeName()
        if "Light" in type_name or prim.GetName() == "env_light":
            lights.append(f"{prim.GetPath()}:{type_name}")
        if prim.GetName().startswith("TrafficWheel") and type_name == "Xform":
            wheels.add(prim.GetName())
        if prim.IsA(UsdGeom.Mesh):
            meshes += 1
            mesh = UsdGeom.Mesh(prim)
            pts = mesh.GetPointsAttr().Get() or []
            counts = mesh.GetFaceVertexCountsAttr().Get() or []
            indices = mesh.GetFaceVertexIndicesAttr().Get() or []
            for pt in pts:
                if any(math.isnan(c) or math.isinf(c) for c in pt):
                    nan_pts += 1
            tris += sum(max(0, c - 2) for c in counts)
            if indices and pts and (min(indices) < 0 or max(indices) >= len(pts)):
                item["errors"].append(f"index out of range on {prim.GetPath()}")
        if prim.HasAPI(UsdSkel.BindingAPI):
            api = UsdSkel.BindingAPI(prim)
            weights = api.GetJointWeightsAttr().Get()
            primvar = api.GetJointWeightsPrimvar()
            element = primvar.GetElementSize() if primvar else 0
            max_inf = max(max_inf, element or 0)
            if weights and element:
                for i in range(len(weights) // element):
                    nz = sum(
                        1 for k in range(element)
                        if weights[i * element + k] > 1e-5)
                    if nz > 4:
                        over4 += 1
    item.update(tris=tris, meshes=meshes, lights=lights,
                max_inf=max_inf, over4=over4, nan_pts=nan_pts,
                wheels=sorted(wheels))
    if lights:
        item["errors"].append("embedded lights remain: " + ", ".join(lights))
    if nan_pts:
        item["errors"].append(f"{nan_pts} NaN/Inf points")
    if over4 or max_inf > 4:
        item["errors"].append(
            f"skin influences exceed 4 (max {max_inf}, verts {over4})")
    max_tris = budget_for(path.name, MAX_TRIS, 50_000)
    if is_animation_clip(path.name):
        # iOS RealityKit only plays a clip reliably when the
        # skinned mesh, skeleton and animation ship together.
        if meshes < 1 or tris < 1:
            item["errors"].append(
                "animation clip is missing the skinned mesh RealityKit needs")
        binds = sum(1 for prim in stage.Traverse()
                    if prim.HasAPI(UsdSkel.BindingAPI))
        if binds < 1:
            item["errors"].append(
                "animation clip has no SkelBindingAPI")
        anims = sum(1 for prim in stage.Traverse()
                    if prim.IsA(UsdSkel.Animation))
        if anims < 1:
            item["errors"].append("animation clip has no SkelAnimation")
    elif tris > max_tris:
        item["errors"].append(f"triangle count {tris} exceeds {max_tris}")
    if path.name.startswith("traffic-"):
        needed = {"TrafficWheelFL", "TrafficWheelFR",
                  "TrafficWheelRL", "TrafficWheelRR"}
        if not needed.issubset(set(wheels)):
            item["errors"].append(f"missing wheel pivots {needed - set(wheels)}")
        if meshes > 12:
            item["errors"].append(f"car mesh count {meshes} is still too high")

    gpu = 0
    textures = []
    max_dim = budget_for(path.name, MAX_TEX, 512)
    with zipfile.ZipFile(path) as zf:
        for name in zf.namelist():
            low = name.lower()
            if low.endswith(".exr"):
                item["errors"].append(f"EXR texture still shipped: {name}")
            if low.endswith((".png", ".jpg", ".jpeg")):
                image = Image.open(io.BytesIO(zf.read(name)))
                textures.append(
                    {"name": name, "size": list(image.size), "mode": image.mode})
                gpu += image.size[0] * image.size[1] * 4
                if max(image.size) > max_dim:
                    item["errors"].append(
                        f"{name} is {image.size}, cap {max_dim}")
    item["textures"] = textures
    item["gpu_tex_mb"] = round(gpu / 1e6, 2)
    if is_animation_clip(path.name) and not textures:
        item["errors"].append(
            "animation clip is missing the textures RealityKit binds with the mesh")
    if path.name.startswith("traffic-"):
        if any(Path(t["name"]).name.lower() in {"diffuse.jpg", "normal.jpg", "orm.jpg"}
               for t in textures):
            item["errors"].append("generic texture filename can collide in cache")
    if item["gpu_tex_mb"] > 8:
        item["errors"].append(
            f"GPU texture estimate {item['gpu_tex_mb']} MB exceeds 8 MB")
    return item


def brace_balance(text: str) -> bool:
    stack = []
    pairs = {")": "(", "]": "[", "}": "{"}
    i = 0
    in_str = False
    while i < len(text):
        ch = text[i]
        if in_str:
            if ch == "\\":
                i += 2
                continue
            if ch == '"':
                in_str = False
            i += 1
            continue
        if ch == '"':
            in_str = True
        elif ch in "([{":
            stack.append(ch)
        elif ch in ")]}":
            if not stack or stack[-1] != pairs[ch]:
                return False
            stack.pop()
        i += 1
    return not stack and not in_str


def check_swift() -> dict:
    result = {"files": {}, "errors": []}
    required = {
        "GameViewModel.swift": [
            "stillLaunchClub",
            "launchStreamGeneration",
            "handleMemoryWarning",
            "venueNPCLoadGeneration",
            "memoryPressureActive",
            "os_proc_available_memory",
            "loadClipClone",
            "loadRigClone",
        ],
        "AssetLoader.swift": [
            "loadCarInstance",
            "purgeCarCache",
            "loadClipClone",
            "loadRigClone",
        ],
        "MemoryBudget.swift": [
            "os_proc_available_memory",
            "phys_footprint",
            "TASK_VM_INFO",
        ],
        "DeviceProfile.swift": [
            "iPhone15,3",
            "DeviceTier",
            "TierBudget",
            "thermalStateDidChangeNotification",
            "CAMetalLayer",
        ],
        "ClubScene.swift": [
            "sharedBoxMesh",
            "sharedUnlit",
        ],
        "TrafficSystem.swift": [
            "loadCarInstance",
            "purgeCarCache",
        ],
        "PlayerCar.swift": [
            "loadCarInstance",
        ],
    }
    for path in sorted(SWIFT.glob("*.swift")):
        text = path.read_text()
        info = {
            "braces": brace_balance(text),
            "force_unwraps": len(re.findall(r"(?<![=!])!(?![=])", text)),
        }
        # Count only obvious force unwraps: identifier! or )! or ]!
        unwraps = re.findall(r"[A-Za-z0-9_\)\]]!(?![=])", text)
        info["force_unwraps"] = unwraps
        if not info["braces"]:
            result["errors"].append(f"{path.name} has unbalanced delimiters")
        if unwraps:
            result["errors"].append(
                f"{path.name} still has force unwraps: {unwraps[:8]}")
        for needle in required.get(path.name, []):
            if needle not in text:
                result["errors"].append(f"{path.name} missing {needle}")
        result["files"][path.name] = {
            "braces": info["braces"],
            "force_unwraps": unwraps,
        }
    gvm = (SWIFT / "GameViewModel.swift").read_text()
    if "guard stillLaunchClub(generation)" not in gvm:
        result["errors"].append("launch stream is missing post-await club guards")
    if "currentVenue == venue" not in gvm:
        result["errors"].append("venue NPC loads lack venue guards")
    if "os_proc_available_memory" not in (
            SWIFT / "MemoryBudget.swift").read_text():
        result["errors"].append(
            "MemoryBudget.swift missing os_proc_available_memory")
    if "hasMemoryHeadroom" not in gvm:
        result["errors"].append(
            "launch stream is missing memory headroom checks")
    pbx = (ROOT / "Velvet Club.xcodeproj" / "project.pbxproj").read_text()
    for needle in (
        "DeviceProfile.swift in Sources",
        "MemoryBudget.swift in Sources",
    ):
        if needle not in pbx:
            result["errors"].append(f"project.pbxproj missing {needle}")
    for forbidden in (
        "CODE_SIGN_ENTITLEMENTS",
        "VelvetClub.entitlements",
        "com.apple.developer.kernel.increased-memory-limit",
    ):
        if forbidden in pbx:
            result["errors"].append(
                f"project.pbxproj still references {forbidden}")
    if (SWIFT / "VelvetClub.entitlements").exists():
        result["errors"].append(
            "VelvetClub.entitlements must be removed for Ad Hoc signing")
    isolation = check_swift6_isolation()
    result["isolation"] = isolation
    result["errors"].extend(isolation["errors"])
    return result


def _swift_sources() -> dict[str, str]:
    return {path.name: path.read_text() for path in sorted(SWIFT.glob("*.swift"))}


def _line_number(text: str, index: int) -> int:
    return text.count("\n", 0, index) + 1


def _find_swiftc() -> str | None:
    found = shutil.which("swiftc")
    if found:
        return found
    for candidate in (
        "/tmp/swift/usr/bin/swiftc",
        "/usr/bin/swiftc",
    ):
        if Path(candidate).exists():
            return candidate
    return None


def _extract_block(text: str, start: int) -> str:
    brace = text.find("{", start)
    if brace < 0:
        return ""
    depth = 0
    i = brace
    in_str = False
    while i < len(text):
        ch = text[i]
        if in_str:
            if ch == "\\":
                i += 2
                continue
            if ch == '"':
                in_str = False
            i += 1
            continue
        if ch == '"':
            in_str = True
        elif ch == "{":
            depth += 1
        elif ch == "}":
            depth -= 1
            if depth == 0:
                return text[brace:i + 1]
        i += 1
    return text[brace:]


def check_swift6_isolation() -> dict:
    """Static Swift 6 actor-isolation audit across every .swift file."""
    errors: list[str] = []
    files = _swift_sources()
    parsed: dict[str, str] = {}

    swiftc = _find_swiftc()
    if swiftc is None:
        errors.append("swiftc not found; cannot parse Swift sources")
    else:
        for name, _text in files.items():
            path = SWIFT / name
            proc = subprocess.run(
                [swiftc, "-parse", "-swift-version", "6", str(path)],
                capture_output=True,
                text=True,
            )
            parsed[name] = "ok" if proc.returncode == 0 else "fail"
            if proc.returncode != 0:
                detail = (proc.stderr or proc.stdout).strip().splitlines()
                snippet = detail[0] if detail else "parse failed"
                errors.append(f"{name} failed swiftc -parse: {snippet}")

    pbx = (ROOT / "Velvet Club.xcodeproj" / "project.pbxproj").read_text()
    if pbx.count("SWIFT_VERSION = 6.0;") < 2:
        errors.append("project.pbxproj must set SWIFT_VERSION = 6.0 for Debug and Release")
    if pbx.count("SWIFT_STRICT_CONCURRENCY = complete;") < 2:
        errors.append(
            "project.pbxproj must set SWIFT_STRICT_CONCURRENCY = complete")

    required_main_actor = {
        "GameViewModel.swift": "final class GameViewModel",
        "AssetLoader.swift": "enum AssetLoader",
        "ClubScene.swift": "enum ClubScene",
        "AvatarFactory.swift": "enum AvatarFactory",
        "VenueScene.swift": "enum VenueScene",
        "RenderPolish.swift": "enum RenderPolish",
        "RooftopFire.swift": "enum RooftopFire",
        "TrafficSystem.swift": "final class TrafficSystem",
        "PlayerCar.swift": "final class PlayerCarSystem",
        "CityEnvironment.swift": "final class CityEnvironmentController",
        "CityAudio.swift": "final class CityAudio",
        "PlayerAppearance.swift": "enum AppearanceTint",
        "DeviceProfile.swift": "final class PerformanceGovernor",
    }
    for name, decl in required_main_actor.items():
        text = files.get(name, "")
        idx = text.find(decl)
        if idx < 0:
            errors.append(f"{name} missing {decl}")
            continue
        prefix = text[max(0, idx - 80):idx]
        if "@MainActor" not in prefix:
            errors.append(
                f"{name}: {decl} must be isolated to @MainActor")

    gvm = files.get("GameViewModel.swift", "")
    if "@StateObject private var viewModel = GameViewModel()" not in files.get(
            "ContentView.swift", ""):
        errors.append("ContentView.swift must construct GameViewModel on the main actor")
    if "private let playerRig = CharacterRig()" not in gvm:
        errors.append("GameViewModel.swift missing playerRig CharacterRig()")
    if "@MainActor\nprivate final class CharacterRig" not in gvm:
        errors.append("CharacterRig must stay @MainActor")
    if "DeviceProfile.hudLabel" not in gvm:
        errors.append("GameViewModel.swift must still publish DeviceProfile.hudLabel")
    if "PerformanceGovernor.shared.effectiveFPS" not in gvm:
        errors.append("GameViewModel.swift must still read effectiveFPS")
    if "PerformanceGovernor.shared.start()" not in gvm:
        errors.append("GameViewModel.swift must still start PerformanceGovernor")

    # Nested brains construct CharacterRig, so they must share
    # the view model's main-actor isolation.
    for nested in ("private struct NPCBrain", "private struct VenueNPCBrain"):
        idx = gvm.find(nested)
        if idx < 0:
            errors.append(f"GameViewModel.swift missing {nested}")
            continue
        prefix = gvm[max(0, idx - 40):idx]
        if "@MainActor" not in prefix:
            errors.append(f"{nested} must be @MainActor")

    objc_main_actor_needles = (
        "PerformanceGovernor",
        "DeviceProfile.hudLabel",
        "trimResidencyForMemoryWarning",
        "applyFrameRateCap",
        "playerRig",
        "AssetLoader",
        "MemoryBudget",
        "displayLink",
        "performStep",
    )
    for name, text in files.items():
        for match in re.finditer(
                r"@objc[^\n]*func\s+(\w+)", text):
            func_name = match.group(1)
            header_start = text.rfind("\n", 0, match.start()) + 1
            header = text[header_start:text.find("{", match.start())]
            body = _extract_block(text, match.start())
            line = _line_number(text, match.start())
            if "nonisolated" not in header:
                # Isolated @objc methods cannot satisfy the
                # Objective-C selector under Swift 6.
                errors.append(
                    f"{name}:{line}: @objc {func_name} must be nonisolated")
            touches = [n for n in objc_main_actor_needles if n in body]
            hops = (
                "assumeIsolated" in body
                or "runOnMainActor" in body
                or "hopToMain" in body
                or "Task { @MainActor" in body
            )
            if touches and not hops:
                errors.append(
                    f"{name}:{line}: @objc {func_name} touches "
                    f"{touches} without a MainActor hop")

        for match in re.finditer(r"\bdeinit\s*\{", text):
            body = _extract_block(text, match.start())
            line = _line_number(text, match.start())
            forbidden = (
                "playerRig",
                "npcBrains",
                "PerformanceGovernor",
                "AssetLoader",
                "MemoryBudget",
                "traffic.",
                "cityAudio",
                "sceneRoot",
                "trimResidency",
            )
            for needle in forbidden:
                if needle in body:
                    errors.append(
                        f"{name}:{line}: deinit touches MainActor state {needle}")
            if "displayLink" in body and "assumeIsolated" not in body:
                errors.append(
                    f"{name}:{line}: deinit invalidates displayLink "
                    "without MainActor.assumeIsolated")

        if "UIScreen.main" in text:
            errors.append(
                f"{name} still references UIScreen.main, which is "
                "@MainActor on iOS 26")

        # NotificationCenter closure observers must hop before
        # touching MainActor UI / RealityKit / audio state.
        for match in re.finditer(
                r"NotificationCenter\.default\.addObserver\(", text):
            window = text[match.start():match.start() + 700]
            if "queue:" in window and "using:" in window or (
                    "queue:" in window and "{" in window):
                hops = (
                    "assumeIsolated" in window
                    or "runOnMainActor" in window
                    or "hopToMain" in window
                    or "Task { @MainActor" in window
                )
                if not hops:
                    line = _line_number(text, match.start())
                    errors.append(
                        f"{name}:{line}: NotificationCenter closure "
                        "does not hop to the main actor")

        if "DispatchQueue" in text:
            for match in re.finditer(r"DispatchQueue\.[^\n]*\{", text):
                body = _extract_block(text, match.start())
                hops = (
                    "assumeIsolated" in body
                    or "runOnMainActor" in body
                    or "hopToMain" in body
                    or "Task { @MainActor" in body
                )
                mutates = any(
                    token in body
                    for token in (
                        "self.",
                        "chatMessages",
                        "npcMemories",
                        "isTyping",
                    )
                )
                if mutates and not hops:
                    line = _line_number(text, match.start())
                    errors.append(
                        f"{name}:{line}: DispatchQueue closure mutates "
                        "MainActor state without a hop")

    memory = files.get("MemoryBudget.swift", "")
    if re.search(r"@MainActor\s*\nenum MemoryBudget", memory):
        errors.append(
            "MemoryBudget enum should stay nonisolated; only thermal "
            "gates belong on the main actor")
    for helper in (
        "nonisolated static func availableBytes()",
        "nonisolated static func availableMemoryMB()",
        "nonisolated static func physFootprintMB()",
        "nonisolated static func shouldEmergencyShed",
    ):
        if helper not in memory:
            errors.append(f"MemoryBudget.swift missing {helper}")
    if "@MainActor\n    static func allows(" not in memory:
        errors.append("MemoryBudget.allows must stay @MainActor")

    device = files.get("DeviceProfile.swift", "")
    if "enum DeviceTier: String, Sendable" not in device:
        errors.append("DeviceTier must be Sendable")
    if "struct TierBudget: Sendable" not in device:
        errors.append("TierBudget must be Sendable")
    if "static let machineIdentifier" not in device:
        errors.append("DeviceProfile.machineIdentifier missing")
    if "@MainActor\n    static var hudLabel" not in device:
        errors.append(
            "DeviceProfile.hudLabel reads live governor scale and "
            "must stay @MainActor")
    if "UIApplication.shared.connectedScenes" not in device:
        errors.append(
            "PerformanceGovernor must read scene screen scale "
            "instead of UIScreen.main")

    traffic = files.get("TrafficSystem.swift", "")
    if "purgeCarCacheOnMainActor" in traffic:
        errors.append(
            "TrafficSystem.unload should call AssetLoader directly "
            "now that TrafficSystem is @MainActor")

    audio = files.get("CityAudio.swift", "")
    if "nonisolated static func runOnMainActor" not in audio:
        errors.append(
            "CityAudio.runOnMainActor must be nonisolated so "
            "NotificationCenter closures can hop")
    if "nonisolated static func hopToMain" not in device:
        errors.append(
            "PerformanceGovernor.hopToMain must be nonisolated")

    return {
        "parsed": parsed,
        "swiftc": swiftc,
        "errors": errors,
        "files_audited": sorted(files),
    }


def main() -> int:
    swift_only = "--swift-only" in sys.argv or Image is None or Usd is None
    assets = [] if swift_only else [
        inspect_usdz(path) for path in sorted(ASSETS.glob("*.usdz"))]
    swift = check_swift()
    report = {
        "assets": assets,
        "swift": swift,
        "asset_failures": [a["file"] for a in assets if a["errors"]],
        "swift_failures": swift["errors"],
    }
    REPORT.write_text(json.dumps(report, indent=2))
    print(f"{'file':32} {'tris':>8} {'mesh':>5} {'gpuMB':>6} status")
    for item in assets:
        status = "OK" if not item["errors"] else "FAIL"
        print(f"{item['file']:32} {item.get('tris', 0):8} "
              f"{item.get('meshes', 0):5} {item.get('gpu_tex_mb', 0):6.2f} {status}")
        for err in item["errors"]:
            print("   ", err)
    print("swift errors:", swift["errors"] or "none")
    print("wrote", REPORT)
    return 1 if report["asset_failures"] or report["swift_failures"] else 0


if __name__ == "__main__":
    sys.exit(main())
