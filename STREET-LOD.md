# Velvet City street LOD

Allen directed lowering the street before build, after crowd
removal. No push, no build in this pass.

## Before and after

- Triangles: 348,852 to 114,347 (under 120k target)
- USDZ: 15,073,937 to 7,259,814 bytes
- Materials: 87 to 73
- Objects: 18 mesh objects, same names
- Bounds: identical, [-117.65, -81, -22] to [127.65, 69, 45.98]
  in Blender import space
- Textures: facade 256, leaf/bark/soil/contact shadow 128
- Every USDZ entry 64-byte aligned, zip integrity pass
- Leaf opacityThreshold 0.42 stamped for RealityKit alpha test

Per object: buildings 121,542 to 36,462; parked cars 63,888
to 12,776; plants 59,062 to 11,260; furniture 28,220 to
9,030; signs 21,484 to 11,816 (kept higher so RESIDENCE and
VELVET lettering stays readable); neon 15,712 to 5,622;
windows 14,256 to 8,552; ground 9,188 to 3,707; skyline
1,256 to 878. Named window groups, StreetLampHeads and
TrafficLightRed/Yellow/Green untouched, so CityEnvironment
day/night, lamp and traffic-light control still keys on them.

Method: collapse decimation per object, deterministic thinning
of leaf-card, plant-core, neon-bulb and road-paint faces with
far districts (|x| over 55) thinned harder than venue core,
near-identical dark/stone/wood/bottle materials merged.
Collision, seats and doors are Swift registries, untouched;
collision suite 0 failures. Apartment entrance, venue fronts
and street layout preserved, proof renders day and night.

Original backed up at
velvet-club-assets/pre-street-lod-backup/venue-street.usdz.
Scripts: lower-street.py, finalize-street-lod.py.

## Upload list

- Velvet Club/Assets3D/venue-street.usdz
- STREET-LOD.md

Plus the pending crowd-removal files from the previous pass:
Velvet Club/GameViewModel.swift, FULL-GAME-SCAN.md.

Remaining risk: phone proof still required. Street is still
the heaviest single file at 114k triangles; next lever if
street entry still crashes is splitting districts into
streamed chunks.
