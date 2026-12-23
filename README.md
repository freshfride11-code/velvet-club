# Velvet Club (working name)

Native iOS prototype of Allen's social life-sim game. One venue, the
Velvet Club. Final cast architecture, approved by Allen: Rocketbox
NPCs and a Mixamo player base, loaded from USDZ assets when present,
with a procedural RealityKit club and capsule avatars as automatic
fallback. No backend, no multiplayer yet. Chat replies are local
placeholder lines, labelled as such in the app.

## Status

Scaffold written locally on a Linux machine. There is no Swift
compiler or Xcode here, so compilation is UNVERIFIED until the Mac
runner builds it. Nothing here has been pushed to GitHub and no
build has been triggered.

## Structure

Pattern followed: the Kraken Rush project layout already in use.
Plain `.xcodeproj` with a file-system-synchronized app folder
(objectVersion 77), explicit `Info.plist`, shared scheme named after
the app, Swift 5.0 language mode, deployment target iOS 26.0.
Single app target, no test targets.

```
velvet-club-ios/
  Velvet Club.xcodeproj/        project, workspace data, shared scheme
  Velvet Club/
    VelvetClubApp.swift         app entry point
    ContentView.swift           scene, HUD, controls, buttons
    GameViewModel.swift         update loop, movement, camera, chat state
    ClubScene.swift             procedural room: floor, walls, dance
                                floor tiles, DJ booth, bar, VIP tables,
                                neon strips, lights
    AvatarFactory.swift         capsule fallback figures
    AssetLoader.swift           Blender USDZ loading and scaling
    Assets3D/                   copied USDZ files, see copy-assets.sh
    NPCData.swift               six NPCs, local replies, relationship store
    ThumbstickView.swift        left virtual thumbstick
    ChatSheetView.swift         chat sheet with relationship meter
    Info.plist                  landscape only, display name Velvet Club
    Assets.xcassets/            empty AppIcon and AccentColor slots
```

Bundle ID: `com.freshfride11.velvetclub`
Scheme: `Velvet Club`
Deployment target: iOS 26.0, so it builds on the standard macos-26
SIGIL-Catch runners and runs on Allen's iPhone 14 Pro Max on iOS 27.
No iOS 27-only APIs are used.

## What the prototype does

- Dark club room, 16 by 12 metres: emissive dance floor tiles, bar
  counter with stools and glowing bottles, DJ booth with speaker
  stacks, three VIP tables, neon strips on the walls.
- Player avatar with a glowing marker ring. A Female / Male creator
  toggle in the HUD picks the Mixamo player base, persists in
  UserDefaults, and swaps model and clips live. Female is default.
- Six NPCs around the dance floor, bar, VIP tables and DJ booth,
  cycling four Rocketbox models gender-matched: Maya f1, Jordan m1,
  Sofia f2, Andre m2, Lena f1 again at a smaller scale, Marcus m1
  again at a larger scale.
- Left thumbstick moves the player on the floor plane, clamped to the
  room. Dragging elsewhere orbits the camera around the player.
  Camera follows the player and is clamped inside the room shell.
- Dance button: player dances for four seconds and every NPC joins
  in. Dance floor NPCs (Maya, Jordan) dance the whole time, the
  rest idle until then. Walk clip plays while the thumbstick moves,
  idle clip when still. Missing clips fall back to procedural
  bounce, spin, bob and sway.
- Emote button: player hops and a heart indicator shows in the HUD.
- Chat button: opens a sheet for the nearest NPC with three player
  lines, varied local replies, and a relationship meter that rises
  8 points per exchange, caps at 100, and persists in UserDefaults.
  Stage label is Stranger below 30, Friend at 30 and above.
- HUD: venue name, nearest NPC name and stage, frame counter.
- Scene builds synchronously in the RealityView make closure, so
  there is no blank first frame. Assets then load behind a loading
  label and swap in per file: velvet-club-opt.usdz replaces the
  procedural room (lights stay), Rocketbox models clone onto the
  NPC roots, the Mixamo base swaps onto the player root. The HUD
  status line shows what is live: Club and cast loaded, a partial
  fallback note, or Procedural fallback.
- Character scale is normalised from the model bounds to about
  1.75 metres with feet at the floor. Club scale is normalised to
  the 16 metre room width, matching movement clamping.
- Animation clips ship one USDZ per clip, because RealityKit
  collapses multiple NLA actions in one USDZ into a single baked
  animation. The idle file doubles as the base model; dance and
  walk clips from their own files play on it. That needs matching
  skeleton joint names across a character's files or it stays in
  rest pose. Cast files, built in velvet-club-assets/
  final_characters: npc-f1-idle, npc-f1-dance, npc-f2-idle,
  npc-f2-dance, npc-m1-idle, npc-m1-dance, npc-m2-idle,
  npc-m2-dance, player-female-idle, player-female-dance,
  player-female-walk, player-male-idle, player-male-dance,
  player-male-walk, all .usdz. Any missing file keeps the capsule
  for that character, never a blank scene.
- USDZ files go directly in bundle resources, not .rkassets,
  after reported Xcode 26.3 compile failures with Blender USDZ
  in rkassets.
- Neon emission may clamp in RealityKit, so the Swift point
  lights stay on even when the Blender club loads. Tune on
  device.

## Cast and club assets

Run `./copy-assets.sh` from this folder before building. It copies
velvet-club-opt.usdz from ../velvet-club-assets and the fourteen
cast USDZ files from ../velvet-club-assets/final_characters into
Velvet Club/Assets3D, and removes the old MPFB character files
from the bundle folder. Their sources stay on disk in
velvet-club-assets. The file-system-synchronized project group
puts the copies in the app bundle with no project edit. Any
missing or unparseable file falls back per asset, never a blank
scene.

## How it will build (SIGIL-Catch route)

Same route as Kraken Rush and Tuo: source in a private repo, the
SIGIL-Catch workflow checks it out on a GitHub macos-26 runner,
archives with the `Velvet Club` scheme, signs Ad Hoc with the
existing Apple secrets, publishes the .ipa as a public release, and
Allen installs from the Safari link. Workflow env values would be
PROJECT `velvet-src/Velvet Club.xcodeproj`, SCHEME `Velvet Club`,
BUNDLE_IDENTIFIER `com.freshfride11.velvetclub`, APP_NAME
`Velvet Club`. That push and build need Allen's go-ahead and are
not done here.

## Proven vs not proven

Proven on Linux: file layout matches the Kraken Rush pattern,
balanced-brace and delimiter sanity check passes, no iOS 27-only API
names, no TODO placeholders, no em dashes, no emoji in code or UI.

Not proven: compilation, RealityKit rendering, USDZ import,
character orientation and scale on device, lighting levels, camera
behaviour, gesture feel, frame rate on device. All of that waits
for the first Mac runner build and Allen's phone.

## API assumptions and risks

- `RealityView` with a make closure: available on iOS 18 and later,
  fine for the iOS 26.0 deployment target. It is the one API newer
  than iOS 17 in the project, and the brief asked for RealityView.
- A `PerspectiveCameraComponent` entity added to the scene is
  assumed to act as the viewpoint, positioned each frame with
  `look(at:from:relativeTo:)`. This is the standard RealityKit
  pattern but is unverified in this scaffold. If the first build
  shows a fixed or wrong camera, this is the first place to look.
- `MeshResource.generateCapsule(height:radius:)` height is assumed
  to be the total capsule height. If it is the cylinder section
  height instead, avatars will look taller than intended, not broken.
- `MeshResource.generateCylinder` was avoided because its
  availability is less certain. Discs are squashed spheres.
- Emissive look uses `UnlitMaterial` rather than
  `PhysicallyBasedMaterial` emissive properties, which are less
  certain across versions. Neon and tiles are unlit, so they read
  even if the scene lights are weaker than expected.
- Light intensities (directional 2500, point 7000, attenuation
  radius 11) are educated values, not measured. The room may render
  too dark or too bright on first run. One-line changes in
  `ClubScene.addLights`.
- `SimpleMaterial(color:roughness:isMetallic:)` and
  `PointLightComponent(color:intensity:attenuationRadius:)` are
  long-standing RealityKit APIs, expected to compile as written.
- The frame counter measures the display-link update loop, which
  tracks the render rate closely but is not a GPU frame time.
- Gesture layering: the camera drag layer sits under the HUD and
  controls. If SwiftUI routes drags differently on device, the
  thumbstick or buttons may fight the camera drag. Check on phone.
- Landscape only, matching the two-thumb control scheme. Portrait
  is an open product choice, not a technical limit.
- No app icon artwork yet. The AppIcon slot is empty, which builds
  with a warning and a blank icon.
- NPCs do not collide with furniture or the player, and the player
  can walk through tables and the bar. Bounds clamping only.
- USDZ loading uses Entity(contentsOf:) from the bundle, and
  visualBounds(relativeTo:) for scale normalisation. Both are
  long-standing RealityKit APIs. If Blender exported the club
  rotated or off-centre, bounds normalisation fixes size and
  centre but not a wrong facing direction. Check on phone: DJ
  booth should sit on the north wall, bar on the west.
- Characters may face away from their movement or facing yaw if
  the Blender export forward axis differs. One yaw offset in
  AssetLoader.makeCharacterHolder fixes it once seen on device.
- Animation lookup walks the hierarchy for availableAnimations
  and matches clip names containing idle, dance or walk. Per-clip
  files use their first animation. Untested on device until the
  final cast files land and the first build runs.
- Character height normalisation reads visual bounds of the idle
  file in rest pose. If an export bakes a posed frame into the
  bounds, scale or feet placement may be off. Check on phone.
- Walk clip speed is not matched to the 3.2 m/s move speed, so
  feet may slide. Tune clip speed or move speed on device.
- The creator toggle is a segmented picker under the HUD row. If
  it fights the camera drag on device, move it or gate it behind
  a button.
- Asset parse runs on the main actor after a short delay so the
  loading label can render. Large USDZ files may hitch briefly.
- Chat history is kept in memory per NPC and lost on relaunch.
  Relationship scores persist. Both are local only.
