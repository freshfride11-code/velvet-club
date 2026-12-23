//
//  AssetLoader.swift
//  Velvet Club
//
//  Loads the Blender USDZ assets from the app bundle. Every load is
//  optional: if a file is missing or fails to parse, the caller
//  keeps the procedural club and capsule avatars, so the scene is
//  never blank. Asset files are copied in by copy-assets.sh from
//  the velvet-club-assets folder before a build.
//

import Foundation
import RealityKit
import simd

enum AssetLoader {

    static let clubName = "velvet-club-opt"

    // Final cast, one USDZ per animation clip. RealityKit
    // collapses multiple NLA actions in a single USDZ into one
    // baked animation, so clips ship as separate files and only
    // the first animation in each file is used. The idle file
    // doubles as the base model; dance and walk clips play on
    // it, which needs matching skeleton joint names across the
    // files or the character stays in rest pose.
    // NPCs are Rocketbox models: npc-f1, npc-f2, npc-m1, npc-m2,
    // each with -idle and -dance files. The player is a Mixamo
    // base: player-female and player-male, each with -idle,
    // -dance and -walk files. Files land in
    // velvet-club-assets/final_characters and copy-assets.sh
    // copies them into the bundle. Any missing file keeps the
    // capsule fallback for that character.
    struct LoadedCharacter {
        let entity: Entity
        let idle: AnimationResource?
        let dance: AnimationResource?
        let walk: AnimationResource?
    }

    /// Loads one character from its per-clip files. The idle
    /// file is the visual base. If it is missing, the dance
    /// file stands in as the base so the character still shows.
    /// Returns nil when no file loads, keeping the capsule.
    static func loadCharacter(idleName: String, danceName: String,
                              walkName: String? = nil) async -> LoadedCharacter? {
        let idleEntity = await load(named: idleName)
        let fallbackEntity = idleEntity == nil
            ? await load(named: danceName) : nil
        guard let entity = idleEntity ?? fallbackEntity else {
            return nil
        }
        let embedded = animations(in: entity)
        let idle = idleEntity == nil
            ? nil
            : (embedded?.idle ?? entity.availableAnimations.first)
        let dance = await loadClip(named: danceName) ?? embedded?.dance
        var walk = embedded?.walk
        if let walkName, let clip = await loadClip(named: walkName) {
            walk = clip
        }
        return LoadedCharacter(entity: entity, idle: idle,
                               dance: dance, walk: walk)
    }

    /// Loads one clip USDZ and returns its first animation.
    /// The clip entity itself is discarded; the AnimationResource
    /// is played on the base character.
    static func loadClip(named name: String) async -> AnimationResource? {
        guard let entity = await load(named: name) else { return nil }
        if let clip = entity.availableAnimations.first {
            return clip
        }
        let found = animations(in: entity)
        return found?.idle ?? found?.dance ?? found?.walk
    }

    /// Loads one USDZ from the bundle root. Entity loading is
    /// asynchronous in RealityKit. Returns nil when the file is
    /// absent or RealityKit cannot parse it.
    static func load(named name: String) async -> Entity? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "usdz") else {
            return nil
        }
        do {
            return try await Entity(contentsOf: url)
        } catch {
            return nil
        }
    }

    /// Wraps a loaded club model in a holder scaled so its width
    /// matches the 16 metre room, centred on the origin with its
    /// floor at y = 0. Movement clamping already assumes that room.
    static func makeClubHolder(from model: Entity) -> Entity {
        let holder = Entity()
        holder.name = "blenderClub"
        let bounds = model.visualBounds(relativeTo: nil)
        let width = max(bounds.extents.x, 0.001)
        let scale = 16.0 / width
        model.scale = SIMD3<Float>(repeating: scale)
        model.position = SIMD3<Float>(-bounds.center.x * scale,
                                      -bounds.min.y * scale,
                                      -bounds.center.z * scale)
        holder.addChild(model)
        return holder
    }

    /// Wraps a cloned character model in a holder scaled to about
    /// 1.75 metres tall with feet at the holder origin, matching
    /// the capsule avatars it replaces. The game moves the holder;
    /// the model inside keeps its own skeleton untouched.
    static func makeCharacterHolder(from model: Entity, heightScale: Float) -> Entity {
        let holder = Entity()
        let bounds = model.visualBounds(relativeTo: nil)
        let height = max(bounds.extents.y, 0.001)
        let scale = (1.75 / height) * heightScale
        model.scale = SIMD3<Float>(repeating: scale)
        model.position = SIMD3<Float>(-bounds.center.x * scale,
                                      -bounds.min.y * scale,
                                      -bounds.center.z * scale)
        holder.addChild(model)
        return holder
    }

    /// Finds the first entity in the hierarchy that carries an
    /// animation clip and returns that clip in the idle slot.
    /// Exports without clips return nil and the caller keeps
    /// procedural bob and sway.
    static func animations(in root: Entity)
        -> (owner: Entity, idle: AnimationResource?,
            dance: AnimationResource?, walk: AnimationResource?)? {
        if !root.availableAnimations.isEmpty {
            // Per-clip files carry one animation each, so the
            // first clip is the one the file was exported for.
            // Callers assign it to idle, dance or walk by file.
            return (root, root.availableAnimations.first, nil, nil)
        }
        for child in root.children {
            if let found = animations(in: child) {
                return found
            }
        }
        return nil
    }
}
