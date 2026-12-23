# Velvet Club (working name)

Native iOS prototype of Allen's social life-sim game. One venue, the
Velvet Club. Final cast architecture, approved by Allen: Rocketbox
NPCs and a Mixamo player base, loaded from USDZ assets when present,
with a procedural RealityKit club and capsule avatars as automatic
fallback. No backend, no multiplayer yet. Chat replies are local
placeholder lines, labelled as such in the app.

## Status

First phone build velvet-adhoc-202612231918 ran on Allen's
phone 23 Dec 2026. HUD said club and cast loaded at 60 fps, but
the club rendered empty, characters stood in black void outside
it in rest pose, and the player slid without a walk animation.
Fixes after that video: one shared ClubLayout contract (40 by
30 metre room) for club mesh, cast, bounds and camera; every
character loads its own entity instance per clip and plays the
animation inside that instance, no clones and no clips played
across files; NPCs wander between bar, tables and dance floor;
animated dance floor tiles, sweeping light beams and cycling
lights in Swift; camera clamped inside the shell above the
floor. Compilation of the fixes is unverified until the next
Mac runner build. Allen stopped the push 23 Dec evening:
integration stays local, no upload or build until he approves
screenshots. Lighting and defects keep improving locally.

Big club integration, local only: 40 by 30 venue USDZ with
named tile, beam, haze, fog and LED groups; crowd of 36
(24 dancing, 12 idle) from 8 dance and 4 idle variants, each
person loads its own instance, random offset and speed;
player hires 2048 diffuse; fx-haze-lasers replaces club beam
cones; sign-board props grip at the hand joint; bottle
buckets on tables; image based lighting from
club-env-1024.exr at intensityExponent 0.6; four point
lights per REALISM.md, green key 4000, magenta and cyan
2200, warm DJ 3000, intensity pulsed on the beat, colours
fixed. Dance floor centre corrected to z -2 from venue
coordinates. Assets3D is 35 files, 87 MiB.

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
    ClubLayout.swift            shared 40 by 30 room contract: zones,
                                bounds, obstacles, waypoints
    ClubScene.swift             procedural room and animated effects:
                                tiles, beams, DJ stage, bar, VIP
                                sections, neon, lights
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

- Big club room, 40 by 30 metres, 7 metre walls: animated dance
  floor tiles cycling colour, sweeping light beams, mirror ball,
  DJ stage with big screen and speaker stacks, long bar with
  bottle shelves, drinks and stools, VIP table sections east and
  south with bottles on the tables, standing tables, neon strips.
- Player avatar with a glowing marker ring. A Female / Male creator
  toggle in the HUD picks the Mixamo player base, persists in
  UserDefaults, and swaps model and clips live. Female is default.
- Six NPCs on the dance floor, at the bar, at VIP tables and near
  the DJ stage, cycling four Rocketbox models gender-matched:
  Maya f1, Jordan m1, Sofia f2, Andre m2, Lena f1 again at a
  smaller scale, Marcus m1 again at a larger scale. They wander
  between waypoints, pause, dance, and two carry glowing
  bottle-service signs. The NPC in an open chat stops and faces
  the player.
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
- Character scale is normalised from model bounds to about 1.75
  metres with feet at the floor, offsets clamped so bad bounds
  cannot move a character off the floor. Club scale is normalised
  to the ClubLayout 40 metre room width, centred on the origin
  with floor at y = 0, and the HUD status shows the scaled club
  size so a wrong export is visible on the phone.
- Animation clips ship one USDZ per clip, because RealityKit
  collapses multiple NLA actions in one USDZ into a single baked
  animation. Each clip file loads as its own full entity instance
  per character and plays the animation inside itself. Playing a
  clip extracted from one file on a clone from another file left
  the cast in rest pose on device, so that route is gone. If no
  clip is found in any loaded cast file, the HUD status says NO
  CLIPS FOUND instead of failing silently.
- Export request for the asset worker: npc-f1-walk.usdz,
  npc-f2-walk.usdz, npc-m1-walk.usdz, npc-m2-walk.usdz, same
  Rocketbox rigs and walk cycle as the player walk, feet at
  y = 0, horizontal root motion stripped. Code already loads
  these names; until they exist NPCs move with idle visuals. Cast files, built in velvet-club-assets/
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
the big club, named NPC idle/dance/walk, player hires, crowd
variants, sign and bucket props, FX and the EXR environment
into Velvet Club/Assets3D, and removes stale files no longer
shipped. Their sources stay on disk in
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
- Capsule fallback figures are cylinder plus sphere caps.
  generateCapsule does not exist in MeshResource; that was a
  first-build compile error, fixed.
- Emissive look uses `UnlitMaterial` rather than
  `PhysicallyBasedMaterial` emissive properties, which are less
  certain across versions. Neon and tiles are unlit, so they read
  even if the scene lights are weaker than expected.
- Light values come from REALISM.md and are starting values,
  tune on device. EnvironmentResource(fromImage:) with EXR,
  ImageBasedLightComponent and receiver, AnimationPlayback
  Controller speed and time, and Entity.convert(position:from:)
  are documented RealityKit APIs, compile check still pending.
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
