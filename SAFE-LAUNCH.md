# Safe launch sequence

Regression: build with lasers, upright sign, street deferral and
30 fps cap died at Loading your character, 191 MB. The build
before it opened the club at 60 fps with cast 6.

Why: the full effect rig (25 lasers, moving heads, layered
lights, tiles) built synchronously in ClubScene.build, then the
club USDZ loaded and its materials rewrote (RenderPolish plus
tile darken and neon dim), then the first player skeleton
parsed, installed, polished, tinted and started animation in
one pile-up behind the loading screen. A software 30 Hz gate
also landed in the same build.

Fix, no content deleted:
1. ClubScene.build is geometry plus two point lights only.
2. Club USDZ geometry installs with no material polish.
3. Player enters playable on the capsule. Loading screen ends.
4. Player idle parse, install, tint, animation are separate
   breadcrumbed steps with yields. Walk follows.
5. Cast idle one by one, then walk or signWalk one by one,
   animation separated from install, no material polish.
6. Effects install group by group after cast: tiles and
   moving heads, lasers (16, three shared materials), layered
   lights, then club material polish.
7. Sign boards and table props last.
8. Software frame gate removed. Preferred 30 Hz range stays,
   dt clamp 1/20 stays.
9. Shared tile, strobe and blinder materials. Layer colour
   writes budgeted to 2 Hz.
10. Player idle and walk re-exported lighter: about 10k
    triangles, textures capped 256, influences capped 4,
    aligned USDZ. See asset report in the handoff.
11. Club return after street uses the same staggered order.

Breadcrumb names every substep and file, synchronized to disk
before the next step, so any death names its exact step.
