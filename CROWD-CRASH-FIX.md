# Crowd crash fix

Breadcrumb evidence: last run stopped at "Filling the dance
floor" at 258 MB. Total memory was not the ceiling; the
crowd skeleton and animation setup spike in that stage is
the suspect.

## Audit, crowd vs NPC

- Same Rocketbox family: 80 bones, 1 mesh, 2 to 3
  materials. Crowd 4,200 tris, NPC 4,368 to 6,664 tris.
- Crowd textures 128 colour / 64 normal, NPC 256 / 128.
  Crowd is already the cheaper tier on every axis.
- Animation: dance 191 frames, idle 299 frames, both
  families. No crowd-only animation anomaly.
- Skin influences: crowd max 7, NPC max 6, average about
  1.5. Only a handful of verts carried more than 4.
- No embedded lights: no DomeLight, SphereLight,
  RectLight, DistantLight or CylinderLight prims in any
  of the 52 USDZ, string scan plus Blender light list.
- Alignment: all 52 USDZ entries 64-byte aligned,
  verified from local zip headers, zip integrity pass.
- Sign board was the outlier: 56,508 tris in 71 objects,
  56 spheres at 440 tris and two gold text meshes at
  14,004 tris, loaded twice before the crowd stage.

## Changes

- Entry crowd: 6 real skeletons max, 30 impostors, club
  still shows 36 people. Was 12 real.
- Upgrades start only after 30 seconds of gameplay, one
  every 2 seconds, cap 12, memory fail-closed under
  460 MB, club only. A memory warning stops upgrades for
  the session, including discarding a skeleton that was
  mid-load when the warning landed.
- Breadcrumb per crowd person before any load:
  "Filling the dance floor person N/36 <file>", and per
  upgrade "Crowd upgrade person N <file>". A death now
  names the exact person and file.
- Sign board decimated and joined per material:
  56,508 to 6,810 tris, 71 to 6 objects, bounds
  unchanged, text and materials preserved, proof render
  identical at game distance.
- Skin influences capped at 4 in all 12 crowd and 14
  NPC files. Bones, actions, materials, textures and
  triangle counts verified unchanged in Blender.
- Originals backed up outside the app at
  velvet-club-assets/pre-crowd-fix-backup. Nothing
  deleted from the game.

## Remaining risk

Compilation and phone proof still required. If it dies
again, the breadcrumb names the person and file. Next
levers: entry real tier to 0 with all impostors, crowd
animation start deferred until after first playable
frame, street split into district chunks.
