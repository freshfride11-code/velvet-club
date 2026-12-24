# Velvet City performance streaming

Launch crash fix, 24 Dec 2026. No content deleted. Every
asset, venue, car, crowd member and feature stays in the
bundle and in the game. Load is staged and streamed.

## Audit

- Assets3D: 52 USDZ, 128.6 MB in bundle.
- Player bodies: 8 files, 44.7 MB. Both genders loaded at
  launch before this fix.
- Crowd: 12 files, 22.3 MB, 36 skinned instances.
- Traffic cars: 2.2 MB of files, but 27 instances loaded
  at launch (13 moving, 14 parked) plus 11 showroom and
  owned car instances, all while the club was loading.
- Venue street alone is 15 MB and stayed cached forever
  after first visit, beside every other visited venue.
- HDRI image based lighting compiled in a parallel task
  at launch, on top of club, cast and crowd parsing.
- Dynamic lights: club rig 12, traffic headlights 13
  point lights, street lamps, sun shadow map.

## Strategy

1. One USDZ at a time. AssetLoader yields a frame after
   every parse so the render loop and memory reclaim
   keep up.
2. Launch sequence is staged: club, HDRI, table props,
   cast, signs, selected player body, crowd in batches
   of 3 with yields. Crowd animation starts only in the
   club.
3. The unselected player body streams in after launch
   load settles.
4. Traffic, parked cars, showroom and owned car load
   only on street entry, sequentially, with loading text.
   Buying a car from a sheet outside the street loads no
   meshes.
5. Leaving a venue frees its holder. Leaving the street
   frees all traffic and car entities. Everything
   reloads from bundle files on next entry. The club
   home scene stays resident, disabled outside, because
   cast, crowd and jobs live there.
6. Venue NPC casts load in one sequential task, not
   parallel tasks per NPC.
7. Traffic headlights are real point lights only for
   nearby cars at night.
8. Hidden systems already guard their updates by venue;
   traffic update returns immediately outside the street.

## Remaining risk

- Club plus cast plus 36 crowd plus HDRI is still the
  peak. If launch still crashes, next step is crowd
  streaming in two halves after first playable frame,
  then texture downscale copies for crowd files. No
  content removal needed for either.
- Street entry now takes longer: venue 15 MB, then
  traffic, then showroom, sequential with loading text.
- Compilation and phone proof still required.
