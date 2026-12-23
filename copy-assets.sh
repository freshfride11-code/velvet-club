#!/bin/sh
# Copies the club and final cast USDZ assets into the app folder.
# The Xcode project uses a file-system-synchronized group, so the
# files land in the app bundle with no project edit needed.
# Run from the velvet-club-ios folder before building.
set -e
SRC="../velvet-club-assets"
CAST="$SRC/final_characters"
DST="Velvet Club/Assets3D"
mkdir -p "$DST"
# USDZ goes straight into bundle resources, not .rkassets:
# reported Xcode 26.3 compile failures with Blender USDZ there.
# Old MPFB character files leave the bundle; the cast replaces
# them. Source files stay on disk in velvet-club-assets.
rm -f "$DST"/character-female-opt.usdz "$DST"/character-male-opt.usdz \
      "$DST"/character-female-idle.usdz "$DST"/character-female-dance.usdz \
      "$DST"/character-male-idle.usdz "$DST"/character-male-dance.usdz
if [ -f "$SRC/velvet-club-opt.usdz" ]; then
    cp "$SRC/velvet-club-opt.usdz" "$DST/velvet-club-opt.usdz"
    echo "copied velvet-club-opt.usdz"
else
    echo "missing $SRC/velvet-club-opt.usdz, app will use procedural fallback for it"
fi
# Rocketbox NPCs, one USDZ per clip, idle file is the base model
# Mixamo player bases, idle, dance and walk per gender
for name in npc-f1-idle.usdz npc-f1-dance.usdz \
            npc-f2-idle.usdz npc-f2-dance.usdz \
            npc-m1-idle.usdz npc-m1-dance.usdz \
            npc-m2-idle.usdz npc-m2-dance.usdz \
            player-female-idle.usdz player-female-dance.usdz \
            player-female-walk.usdz \
            player-male-idle.usdz player-male-dance.usdz \
            player-male-walk.usdz; do
    if [ -f "$CAST/$name" ]; then
        cp "$CAST/$name" "$DST/$name"
        echo "copied $name"
    else
        echo "missing $CAST/$name, app will use capsule fallback for it"
    fi
done
