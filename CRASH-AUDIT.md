# Velvet City crash audit, 24 Dec 2026

## Prime suspect: USDZ alignment
USDZ entries must be stored uncompressed at 64-byte aligned
offsets for mmap loading. 37 of 52 files were misaligned,
every launch file included, from the texture repack script
using plain zipfile. All 52 repacked aligned, verified
every entry offset % 64 == 0, zip integrity pass.

## Budget-defeating bugs fixed
- Crowd impostor upgrade ran outside club, memory gate
  failed open on read error, upgraded all 24. Now club
  only, fail closed under 460 MB, cap 12 upgrades.
- Light cap undone: beat pulse set SpotLight on all 6
  moving heads. Now first 4 only.
- CityEnvironment venue cache never invalidated, strong
  refs kept street alive. Now invalidated on switch.
- RooftopFire statics strong. Now weak + uninstall.
- Tint caches retained unloaded clips. Cleared on swap.
- Per-frame material allocation: strobes/blinders,
  traffic brake lights. Now state-change only.
- Player car save every frame. Now 2 s throttle.
- buildScene re-entry duplicated scene. Guarded.
- Prompt/nearest checks per frame. Now 5 Hz.
- Club layer colours per frame. Now 10 Hz.

## Crash breadcrumb
Loading stage + resident MB persisted each stage. Next
launch loading screen shows last stage if previous run
died mid-load. Memory warning sheds on-demand clips and
stops crowd upgrades.

## iOS Game Mode
Info.plist: GCSupportsGameMode, LSSupportsGameMode,
LSApplicationCategoryType games. GENERATE_INFOPLIST_FILE
is NO and INFOPLIST_FILE points at this file, so keys
survive build. Game Mode gives CPU/GPU priority and
reduces background work. It does not fix a crash.

## Sims 4 lesson
One lot active, others simplified. LOD by distance.
Texture cache with budget. Simulation tick budget:
brains staggered, prompts 5 Hz, animation LOD.
Object/interaction budget per lot. Velvet City now:
one venue resident, crowd tiers, clip residency,
light cap, material-write budget.

## Remaining suspects
- sign-board 56,508 tris x2, bottle-bucket draws.
- Street 348,852 tris, traffic car mesh counts.
- DomeLight embedded in 15 files.
- Skin influences 5-7 per vertex, cap 4 later.
- Animation sample bloat in dance files.
