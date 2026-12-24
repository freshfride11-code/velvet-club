#!/bin/sh
# Copies club, Phase 2 venues, cast, crowd and prop
# assets into the app. Missing venue files are reported and
# the app shows its procedural fallback room for that venue.
# File-system-synchronized Xcode group: no project edit needed.
# Run from velvet-club-ios before building. Local integration only.
set -e
SRC="../velvet-club-assets"
CAST="$SRC/final_characters"
REALISM="$SRC/realism"
DST="Velvet Club/Assets3D"
mkdir -p "$DST"

# Remove stale files no longer shipped, so bundle size stays honest.
rm -f "$DST"/crowd-f1-c-dance.usdz "$DST"/crowd-f2-c-dance.usdz \
      "$DST"/character-female-opt.usdz "$DST"/character-male-opt.usdz \
      "$DST"/character-female-idle.usdz "$DST"/character-female-dance.usdz \
      "$DST"/character-male-idle.usdz "$DST"/character-male-dance.usdz \
      "$DST"/club-env-1024.png "$DST"/club-env-1024.exr \
      "$DST"/fx-haze-lasers.usdz

copy_one() {
    src="$1"
    name="$2"
    if [ -f "$src" ]; then
        cp "$src" "$DST/$name"
        echo "copied $name"
    else
        echo "missing $src, app fallback will cover $name"
    fi
}

# Big 40 by 30 club. USDZ goes in bundle resources, not rkassets.
copy_one "$SRC/velvet-club-opt.usdz" "velvet-club-opt.usdz"

# Phase 2 venues, one USDZ each at contract size. Names
# must match Venue.assetName in VenueLayout.swift.
for name in venue-street.usdz venue-rooftop.usdz \
            venue-boutique.usdz venue-apartment.usdz \
            venue-chapel.usdz; do
    copy_one "$SRC/$name" "$name"
done

# Named NPCs: final files, idle dance walk each.
for name in npc-f1-idle.usdz npc-f1-dance.usdz npc-f1-walk.usdz \
            npc-f2-idle.usdz npc-f2-dance.usdz npc-f2-walk.usdz \
            npc-m1-idle.usdz npc-m1-dance.usdz npc-m1-walk.usdz \
            npc-m2-idle.usdz npc-m2-dance.usdz npc-m2-walk.usdz; do
    copy_one "$CAST/$name" "$name"
done

# Player: hires files keep the same bundle names as before.
for name in player-female-idle.usdz player-female-dance.usdz \
            player-female-walk.usdz \
            player-male-idle.usdz player-male-dance.usdz \
            player-male-walk.usdz; do
    copy_one "$REALISM/hires/$name" "$name"
done

# Crowd: 8 dance variants plus 4 idle variants, bundle budget.
for name in crowd-f1-a-dance.usdz crowd-f1-b-dance.usdz \
            crowd-f2-a-dance.usdz crowd-f2-b-dance.usdz \
            crowd-m1-a-dance.usdz crowd-m1-b-dance.usdz \
            crowd-m2-a-dance.usdz crowd-m2-b-dance.usdz \
            crowd-f1-a-idle.usdz crowd-f2-a-idle.usdz \
            crowd-m1-a-idle.usdz crowd-m2-a-idle.usdz; do
    copy_one "$REALISM/crowd/$name" "$name"
done

# Props and sign and sit clips.
copy_one "$CAST/sign-board.usdz" "sign-board.usdz"
copy_one "$CAST/npc-f1-signwalk.usdz" "npc-f1-signwalk.usdz"
copy_one "$CAST/npc-f2-signwalk.usdz" "npc-f2-signwalk.usdz"
copy_one "$CAST/player-female-sit.usdz" "player-female-sit.usdz"
copy_one "$CAST/player-male-sit.usdz" "player-male-sit.usdz"
copy_one "$CAST/bottle-bucket.usdz" "bottle-bucket.usdz"

echo "Assets3D total:"
du -sh "$DST"
ls "$DST" | wc -l
