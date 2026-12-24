# Velvet City character streaming budget

Allen phone still crashed loading characters after the first
streaming fix. This pass applies the Fortnite / Unreal mobile
techniques, mapped to RealityKit limits. No content deleted.

## Why it crashed

Every clip is its own USDZ with its own copy of every texture,
and RealityKit does not share textures between files. Before:
player clip carried a 2048 diffuse plus three 1024 maps, about
37 MB of GPU texture per clip, four clips resident. Each crowd
person carried five 512 maps, about 6.7 MB, times 36 people.
Texture residency alone could pass 400 MB before geometry,
skeletons, club, lights and HDRI. Fortnite never does this:
shared skeletal mesh, shared textures in a streaming pool,
animation as lightweight data, LODs, async streaming.

## Technique mapping

- Texture streaming pool: hard caps per tier. Player diffuse
  1024, normal 512. NPC colour 512, normal and opacity 256.
  Crowd colour and opacity 256, normal 128. Same filenames,
  geometry, animation and material names untouched.
- Async level streaming: playable first. Club, player idle,
  nearest two NPC idles, then gameplay. Player walk, dance,
  sit, remaining cast, signs, HDRI, props and crowd stream
  behind play in batches with yields.
- Character budget: unselected player body never resident,
  streams on creator swap and frees the old body. Venue cast
  only for the current venue, unloads to capsules on exit.
  Crowd loads in halves with a settle pause.
- Animation LOD: crowd controllers checked four times a
  second. Full speed under 14 m, 55 percent at 14 to 24 m,
  paused beyond 24 m or outside the club. People stay
  visible, skeleton updates are budgeted.
- LOD / HLOD: crowd already decimated to about 4,200
  triangles against NPC 6,700 to 9,900 and player about
  46,000. Further skinned decimation risks skinning damage
  for small gain now textures are capped, so geometry is
  kept and the win is taken in texture residency instead.

## Measured sizes

34 character files: 97 MB to 62 MB on disk. Assets3D total
123 MB to 87 MB locally. Estimated GPU texture per resident
clip: player about 37 MB to 9 MB, NPC about 13 MB to 3 MB,
crowd person about 6.7 MB to 0.9 MB.

Originals backed up in
velvet-club-assets/original-characters-backup. Optimizer:
optimize-characters.py, report character-optimization-report.json.
Proof crops: shot-texture-budget-proof.png.

## Remaining risk

All clip holders for club cast and player stay resident once
streamed, hidden ones included. If launch still crashes, the
next step is on-demand dance and sit clips that unload after
use, keeping only idle and walk resident. Compilation and
phone proof still required.
