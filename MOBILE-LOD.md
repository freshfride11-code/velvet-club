# Velvet City mobile LOD tier

Aggressive resolution and geometry tier after launch crashes persisted
through streaming, texture pool and loading screen budgets. No content
deleted. Originals backed up at
`~/workspace/velvet-club-assets/pre-lod-backup/` (Assets3D + AssetsSky).

## Texture caps (same filenames)

- Player: diffuse 512, normal 256. GPU texture per clip 13.3 -> 3.3 MB
  female, 12.0 -> 3.0 MB male.
- NPC: colour/opacity 256, normal 128. Per clip 3.7 -> 1.2 MB female,
  3.3 -> 0.8 MB male.
- Crowd: colour/opacity 128, normal 64. Per person 1.2 -> 0.3 MB
  female, 0.8 -> 0.2 MB male.
- Club/venue/street/rooftop: max 256, hero LED sign 512 wide.
  Street 18.0 -> 5.0 MB, rooftop 7.3 -> 2.3 MB, club 2.0 -> 0.5 MB.
- Sky: all 18 PNGs halved each dimension, 1.4 MB -> 556 KB.
- Total embedded GPU texture across textured USDZ: 190 -> 50.5 MB.
- Assets3D on disk: 87 -> 67 MB.

## Geometry LOD (skinned decimation, Blender)

- Player female 45,741 -> 17,231 tris, male 46,566 -> 16,754 tris,
  all 8 clips. Bounds unchanged, 65 bones, actions intact, vertex
  groups and creator material names preserved (Ch07_body_warm,
  Ch07_hair, DressSatin, LegSkin, HeelPatent; Ch31_body_warm,
  Ch31_hair, ClubTopBlack, ClubJeansBlack, SneakerWhite).
- NPC female 9,874/10,254 -> 6,418/6,664 tris, male 6,722/6,740 ->
  4,368/4,380 tris, all 14 clips, 80 bones, actions intact.
- Crowd kept at 4,200 tris, already the LOD tier.
- Proof render `shot-lod-player-proof.png`: original left, LOD right,
  near identical at game distance, slight knee softening close up.
- Scripts: `decimate-characters.py`, `optimize-lod-textures.py`,
  report `lod-texture-report.json`.

## Code budget

- Crowd real tier 18 -> 12 resident, 24 impostors, club still shows
  36 people. Impostor upgrades only under 520 MB resident (was 620).
- HDRI image based lighting off by default. Environment compile is a
  launch spike; spot/point rig carries the club. Function kept in
  RenderPolish for a later opt-in quality tier.
- Club dynamic lights: 4 real moving spots (was 6, other two fixtures
  emissive only, gobo pools still sweep), 2 stage uplights, 4 points.
  12 -> 10 real dynamic lights in club.
- Render scale: RealityView has no safe public render-scale API found;
  not faked. Texture/geometry/light budgets carry the tier.

## Verification

- All 52 USDZ zip integrity pass.
- Blender re-opens player/NPC/club/street; tris, bones, actions,
  material names read back above.
- Collision suite 0 failures, collision code untouched.
- Swift delimiter balance clean on GameViewModel and ClubScene.

## Remaining risk

Compilation and phone proof required. Street geometry is still
348,852 tris in one file; if street entry crashes, split street into
district chunks streamed by distance. If club launch still crashes,
next lever is club material/entity merge and crowd real tier to 8.
