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
//  Animation rule learned on device: a clip extracted from one
//  USDZ and played on a cloned entity from another file does not
//  move the character. The character stood in rest pose while the
//  HUD said the cast loaded. So each clip file now loads as its
//  own full entity instance, one instance per character per clip,
//  no cloning, and the clip plays on the exact hierarchy it was
//  loaded with. State changes swap which instance is visible.
//

import Foundation
import RealityKit
import simd

enum AssetLoader {

    static let clubName = "velvet-club-opt"

    /// Which clip a character shows right now.
    enum ClipState {
        case idle, dance, walk, sit, signWalk
    }

    /// One character with a separate loaded entity per clip.
    /// Each entity carries its own mesh, skeleton and animation,
    /// so playback never crosses files or clones. A missing clip
    /// file leaves that slot nil and the caller falls back to
    /// idle, then to the capsule.
    struct CharacterVisual {
        var idle: Entity?
        var dance: Entity?
        var walk: Entity?
        var sit: Entity?
        var signWalk: Entity?

        func entity(for state: ClipState) -> Entity? {
            switch state {
            case .idle: return idle ?? dance ?? walk
            case .dance: return dance ?? idle ?? walk
            case .walk: return walk ?? idle ?? dance
            case .sit: return sit ?? idle ?? dance
            case .signWalk: return signWalk ?? walk ?? idle
            }
        }

        var hasAny: Bool { idle != nil || dance != nil || walk != nil || sit != nil || signWalk != nil }
    }

    /// Loads idle, dance and walk entities for one character.
    /// Call this once per character on screen, never share the
    /// result between two characters: each instance owns its
    /// skeleton and animation playback.
    static func loadCharacter(idleName: String, danceName: String,
                              walkName: String? = nil,
                              sitName: String? = nil,
                              signWalkName: String? = nil) async -> CharacterVisual {
        var visual = CharacterVisual()
        visual.idle = await load(named: idleName)
        visual.dance = await load(named: danceName)
        if let walkName {
            visual.walk = await load(named: walkName)
        }
        if let sitName {
            visual.sit = await load(named: sitName)
        }
        if let signWalkName {
            visual.signWalk = await load(named: signWalkName)
        }
        return visual
    }

    /// Loads one USDZ from the bundle root. Entity loading is
    /// asynchronous in RealityKit. Returns nil when the file is
    /// absent or RealityKit cannot parse it.
    @MainActor
    static func load(named name: String) async -> Entity? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "usdz") else {
            return nil
        }
        do {
            let entity = try await Entity(contentsOf: url)
            // Yield a frame after every USDZ parse. Loading
            // dozens of skinned files back to back spikes
            // memory and starves the render loop, which
            // crashed launch on device. Content is kept,
            // it simply streams in one file at a time.
            try? await Task.sleep(nanoseconds: 16_000_000)
            return entity
        } catch {
            return nil
        }
    }

    /// Rigid car prototypes, parsed once per street visit.
    /// RealityKit can clone non-skinned meshes, so traffic,
    /// parked, showroom and owned cars share one parse per
    /// kind instead of decoding the same USDZ up to six times.
    @MainActor
    private static var carPrototypes: [String: Entity] = [:]

    @MainActor
    static func loadCarInstance(named name: String) async -> Entity? {
        if let prototype = carPrototypes[name] {
            return prototype.clone(recursive: true)
        }
        guard let loaded = await load(named: name) else { return nil }
        carPrototypes[name] = loaded
        return loaded.clone(recursive: true)
    }

    /// Drops rigid car prototypes. Isolated to the main
    /// actor because the cache stores RealityKit entities.
    /// Callers on `@objc` selectors or NotificationCenter
    /// callbacks must hop first: those contexts are
    /// `nonisolated` under Swift 6 even on the main thread.
    @MainActor
    static func purgeCarCache() {
        carPrototypes.removeAll()
    }

    /// Plays the animation that shipped inside this entity, on
    /// the exact node that owns it. Returns true when a clip
    /// started. No clip means the caller keeps procedural bob.
    @discardableResult
    static func playOwnAnimation(in entity: Entity,
                                 speed: Float = 1,
                                 timeOffset: TimeInterval = 0) -> Bool {
        return startOwnAnimation(in: entity, speed: speed,
                                 timeOffset: timeOffset) != nil
    }

    /// Same playback, returning the controller so crowd
    /// animation can be throttled by distance, the
    /// RealityKit equivalent of Unreal animation LOD.
    static func startOwnAnimation(in entity: Entity,
                                  speed: Float = 1,
                                  timeOffset: TimeInterval = 0)
        -> AnimationPlaybackController? {
        guard let found = animations(in: entity),
              let clip = found.clip else {
            return nil
        }
        let controller = found.owner.playAnimation(
            clip.repeat(), transitionDuration: 0.2)
        controller.speed = speed
        if timeOffset > 0 {
            controller.time = timeOffset
        }
        return controller
    }

    /// Finds the first node in the hierarchy carrying an
    /// animation and returns that node with its first clip.
    /// Per-clip files carry one animation each.
    static func animations(in root: Entity)
        -> (owner: Entity, clip: AnimationResource?)? {
        if let clip = root.availableAnimations.first {
            return (root, clip)
        }
        for child in root.children {
            if let found = animations(in: child) {
                return found
            }
        }
        return nil
    }

    /// Wraps a loaded club model in a holder scaled to the
    /// shared layout: room width from ClubLayout, centred on the
    /// origin, floor at y = 0. The old code scaled to a 16 metre
    /// room while characters used the same small coordinates and
    /// the club mesh sat away from them, so the room rendered
    /// empty and the cast stood in the void. Now club, cast,
    /// bounds and camera share one contract.
    /// Returns the holder and a short bounds note for the HUD,
    /// so a wrong export is visible on the phone, not guessed.
    static func makeClubHolder(from model: Entity)
        -> (holder: Entity, boundsNote: String) {
        let holder = Entity()
        holder.name = "blenderClub"
        let bounds = model.visualBounds(relativeTo: nil)
        let width = bounds.extents.x
        // Only trust bounds that look like a room. Anything else
        // keeps scale 1 and the note says so.
        var scale: Float = 1
        if width > 2 && width < 200 {
            scale = ClubLayout.roomWidth / width
        }
        model.scale = SIMD3<Float>(repeating: scale)
        // Centre x and z on the origin, floor on y = 0. Offsets
        // are clamped so a stray bounds value cannot throw the
        // club away from the characters again.
        let offsetX = clampOffset(-bounds.center.x * scale, limit: 25)
        let offsetY: Float = 0 // export floor top is y=0; bounds min included beam cones below floor and lifted the room 0.37m over everyone
        let offsetZ = clampOffset(-bounds.center.z * scale, limit: 25)
        model.position = SIMD3<Float>(offsetX, offsetY, offsetZ)
        holder.addChild(model)
        let note = String(
            format: "club %.0fx%.0fm", bounds.extents.x * scale,
            bounds.extents.z * scale)
        return (holder, note)
    }

    /// Wraps a Phase 2 venue model. The contract is local
    /// coordinates at real size, centre origin, floor top
    /// y = 0, so no bounds scaling is applied: rooftop
    /// skyline towers and street facades sit beyond the
    /// playable rectangle and would shrink the venue if
    /// bounds drove the scale. The bounds note goes to
    /// the HUD so a wrong export size is visible on the
    /// phone instead of guessed.
    static func makeVenueHolder(from model: Entity,
                                venue: Venue)
        -> (holder: Entity, boundsNote: String) {
        let holder = Entity()
        holder.name = "venueModel_\(venue.rawValue)"
        holder.addChild(model)
        let bounds = model.visualBounds(relativeTo: nil)
        let note = String(
            format: "%@ %.0fx%.0fm", venue.assetName,
            bounds.extents.x, bounds.extents.z)
        return (holder, note)
    }

    /// Wraps one character clip entity in a holder scaled to
    /// about 1.75 metres with feet at the holder origin. The
    /// exported files already stand about 1.75 metres with feet
    /// at y = 0, so bounds only correct small errors. Wild
    /// bounds values are ignored instead of moving the character
    /// off the floor.
    static func makeCharacterHolder(from model: Entity,
                                    heightScale: Float) -> Entity {
        let holder = Entity()
        let bounds = model.visualBounds(relativeTo: nil)
        var height = bounds.extents.y
        var scale = heightScale
        // Centimetre figures are about 175 to 230 units tall.
        // Convert those to metres before the 1.75 m fit.
        if height > 10 && height < 400 {
            scale = 0.01 * heightScale
            height *= 0.01
        }
        if height > 0.5 && height < 3.5 {
            scale = (1.75 / height) * heightScale
        }
        model.scale = SIMD3<Float>(repeating: scale)
        let offsetX = clampOffset(-bounds.center.x * scale, limit: 0.6)
        let offsetY = clampOffset(-bounds.min.y * scale, limit: 0.35)
        let offsetZ = clampOffset(-bounds.center.z * scale, limit: 0.6)
        model.position = SIMD3<Float>(offsetX, offsetY, offsetZ)
        holder.addChild(model)
        return holder
    }

    private static func clampOffset(_ value: Float, limit: Float) -> Float {
        if value.isNaN || value.isInfinite { return 0 }
        return min(max(value, -limit), limit)
    }
}
