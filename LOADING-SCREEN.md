# Velvet City loading screen and resident budget

Allen phone still crashed loading characters after the
texture pool pass. This pass adds a real loading screen
and cuts what stays resident. No content deleted, no
push, no build in this pass.

## Audit, measured from the shipped files

Club USDZ: 33 meshes, 76,066 triangles, 40 materials,
one 1024x384 texture, about 2.1 MB GPU texture.
Player clip: 7 meshes, 45,741 triangles, 65 bones,
about 14 MB GPU texture per clip file.
NPC clip: 1 mesh, 6,722 to 9,874 triangles, 80 bones,
about 3.5 to 3.8 MB GPU texture per clip file.
Crowd person: 1 mesh, 4,200 triangles, 80 bones,
about 0.9 to 1.2 MB GPU texture per instance.
Street venue textures are already capped at 512.
The dusk HDRI file is not in the bundle, so image
based lighting currently loads nothing.

Before this pass, launch eventually held resident:
club, 4 player clips, 14 cast clips, 36 crowd
instances. That is 54 skinned skeletons, about
532,000 resident triangles, about 147 MB GPU
texture, roughly 210 MB of asset residency, from
47 USDZ parses, while gameplay and input already ran.

Diagnosis: 210 MB alone should not jetsam a 6 GB
phone. The likely crash is the spike around it:
47 sequential USDZ parses, skeleton and shader
setup for 54 skinned characters, material polish
walks over every crowd person, all on the main
actor while the game loop, NPC brains and input
also ran. A loading screen alone does not fix a
resident peak. It has to gate input, sequence the
parses with yields, and hold a smaller resident set.

## What changed

1. Loading screen from the first frame: Velvet City
   title, real milestone progress bar and stage text
   (club, character, cast, lights, dance floor),
   percentage, input blocked. Gameplay step returns
   early while loading, effects and camera stay
   alive behind it. Doors open only after the core
   plus first crowd tier is resident and the memory
   watermark is read. HUD then shows resident MB.
2. Resident clips only: player idle and walk, cast
   idle and walk, sign carriers idle and signWalk.
   Dance and sit load on demand when used and
   unload after: player dance at dance end, sit on
   stand up, NPC dance 20 seconds after last use.
   Dance-floor regulars keep dance as their working
   clip. Venue cast same rule, dance on demand.
3. Crowd two tiers: all 36 people placed and
   visible, 18 real skinned, 18 three-mesh
   impostors in club colours with contact shadows.
   Impostors upgrade to the real files one by one
   behind gameplay only while resident memory stays
   under 620 MB. Under pressure they stay impostors
   and the club stays full.
4. Memory watermark: residentMemoryMB reads Mach
   task info. HDRI and crowd upgrades defer above
   the watermark instead of piling on.
5. Gender swap streams idle and walk only now.

## After, estimated

28 skinned skeletons resident at entry, about
309,000 resident triangles, about 248,000 visible
triangles in the club, about 78 MB GPU texture,
roughly 110 MB asset residency. Files parsed
before entry: 31 instead of 47. Visible draw calls
stay in the same band, roughly 130 to 170, inside
Apple guidance of under 250, because impostors are
three meshes each. If every impostor upgrades with
headroom, residency rises to roughly 150 MB, still
below the old peak, and only when the watermark
says the phone can take it.

## Files changed

- Velvet Club/GameViewModel.swift
- Velvet Club/ContentView.swift
- LOADING-SCREEN.md (this file)
- shot-loading-screen.png (mock of the screen)

No USDZ changed. All 52 USDZ pass zip integrity.
Collision suite 0 failures, collision code untouched.
Delimiter balance clean on both Swift files.

## Remaining risk

Compilation and phone proof still required. The
Mach task-info call and the loading overlay are the
new compile surface. If launch still crashes, the
HUD resident MB reading and the stage where it dies
now name the culprit instead of guessing: next lever
is player geometry LOD, 45,741 triangles is the
single biggest resident mesh, then club material
count. Neither deletes content.
