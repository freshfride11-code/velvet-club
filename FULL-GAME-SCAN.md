# Velvet City full game load/crash scan

After crowd removal. Nothing below removed or lowered yet.
Allen chooses per item: keep, lower to low, or remove.

## Ranked risk

1. Street venue: 348,852 tris, 15 MB USDZ, one file.
   Loads on street entry only. Biggest single parse and
   draw load in the game. Options: split districts and
   stream, lower building/tree geometry, remove far
   districts.
2. Club venue: 76,066 tris, 33 meshes, 40 materials,
   3.0 MB. Loads at launch, stage Building the club.
   Options: merge materials, lower geometry, keep.
3. Player character: 17,231 tris female, 16,754 male,
   65 bones, idle plus walk resident, dance/sit on
   demand. Launch stage Loading your character.
   Options: lower to about 10k, keep.
4. Named cast: 6 NPCs, 4,368 to 6,664 tris each,
   80 bones, idle plus walk/signWalk resident.
   Launch stage Loading the cast, the stage in
   Allen screenshot at 63 percent. Options: fewer
   resident clips, lower geometry, keep.
5. Club dynamic lights: 10 real lights (4 moving
   spots, 2 uplights, 4 points) plus emissive rig.
   Every frame in club. Options: lower to 6, keep.
6. Traffic: 13 moving plus parked/showroom cars,
   10 kinds 178 to 272 KB each, about 10k to 12.9k
   tris each. Street entry only. Options: fewer
   moving cars, lower geometry, keep.
7. Rooftop: 2.1 MB USDZ, palms leaf cards, fire.
   Entry only. Options: lower, keep.
8. Chapel 954 KB, boutique 789 KB, apartment 462 KB.
   Entry only, low risk. Keep.
9. Sign boards: 6,810 tris each, 337 KB, two loaded
   at launch with cast. Low now. Keep or remove.
10. Sky: 18 PNGs 556 KB, 62 cloud sprites, 110 star
    sprites, dome. Street/rooftop only, transparent
    overdraw. Options: fewer sprites, keep.
11. Audio: 5 WAVs 1.5 MB, loops crossfaded. Low.
12. HDRI: off by default, file not in bundle. No load.
13. Jobs, chat, creator, economy: code and UserDefaults
    only, no asset load. Creator gender swap streams
    idle plus walk on demand. Low.
14. Crowd files: 12 USDZ still in bundle unused after
    removal. No load, only app size. Options: keep
    for later, remove from bundle to shrink IPA.

## Totals

Assets3D 66 MB, AssetsAudio 1.5 MB, AssetsSky 556 KB.
Launch resident now: club, player idle/walk, cast
idle/walk/signWalk, sign boards, table props.
No crowd real, impostor, upgrade or loading stage.
