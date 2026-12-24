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

    /// Plays the animation that shipped inside this entity, on
    /// the exact node that owns it. Returns true when a clip
    /// started. No clip means the caller keeps procedural bob.
    @discardableResult
    static func playOwnAnimation(in entity: Entity,
                                 speed: Float = 1,
                                 timeOffset: TimeInterval = 0) -> Bool {
        guard let found = animations(in: entity),
              let clip = found.clip else {
            return false
        }
        let controller = found.owner.playAnimation(
            clip.repeat(), transitionDuration: 0.2)
        controller.speed = speed
        if timeOffset > 0 {
            controller.time = timeOffset
        }
        return true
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

    /// Rotation that turns a Z-up Blender export into the
    /// Y-up RealityKit world. Applied only when the loaded
    /// bounds show the model is still lying on its side.
    /// A direct USDZ load may already have applied this.
    private static let zUpToYUp = simd_quatf(
        angle: -.pi / 2, axis: SIMD3<Float>(1, 0, 0))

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
        orientVenueIfNeeded(model, expected: SIMD3<Float>(40.4, 8.2, 30.4))
        scaleCentimetreVenueIfNeeded(model)
        let bounds = model.visualBounds(relativeTo: nil)
        let width = bounds.extents.x
        // Only trust bounds that look like a room. Anything else
        // keeps scale 1 and the note says so.
        var scale: Float = 1
        if width > 2 && width < 200 {
            scale = ClubLayout.roomWidth / width
        }
        model.scale *= SIMD3<Float>(repeating: scale)
        // Centre x and z on the origin, floor on y = 0. Offsets
        // are clamped so a stray bounds value cannot throw the
        // club away from the characters again.
        let placed = model.visualBounds(relativeTo: nil)
        let offsetX = clampOffset(-placed.center.x, limit: 25)
        let offsetY: Float = 0 // export floor top is y=0; bounds min included beam cones below floor and lifted the room 0.37m over everyone
        let offsetZ = clampOffset(-placed.center.z, limit: 25)
        model.position += SIMD3<Float>(offsetX, offsetY, offsetZ)
        holder.addChild(model)
        let sized = model.visualBounds(relativeTo: nil)
        let note = String(
            format: "club %.0fx%.0fm", sized.extents.x, sized.extents.z)
        return (holder, note)
    }

    /// Wraps a Phase 2 venue model. Cars, facades, skyline
    /// towers and indoor rooms are authored in metres. The
    /// loader stands a Z-up export upright when the bounds
    /// still match Blender axes, then leaves the metre size
    /// alone: skyline and street facades sit beyond the
    /// playable rectangle and would shrink the venue if
    /// bounds drove the scale. The bounds note goes to the
    /// HUD so a wrong export size is visible on the phone.
    static func makeVenueHolder(from model: Entity,
                                venue: Venue)
        -> (holder: Entity, boundsNote: String) {
        let holder = Entity()
        holder.name = "venueModel_\(venue.rawValue)"
        orientVenueIfNeeded(model, expected: expectedVenueExtent(venue))
        scaleCentimetreVenueIfNeeded(model)
        holder.addChild(model)
        let bounds = model.visualBounds(relativeTo: nil)
        let note = String(
            format: "%@ %.0fx%.0fm", venue.assetName,
            bounds.extents.x, bounds.extents.z)
        return (holder, note)
    }

    /// Stands a prop upright and converts a centimetre export
    /// to metres. The prop origin stays put, so a sign grip
    /// and a bucket base keep the positions the club uses.
    static func makeMeterProp(_ model: Entity) -> Entity {
        let bounds = model.visualBounds(relativeTo: nil)
        let extents = bounds.extents
        if extents.z > extents.y * 1.2 && extents.z >= extents.x * 0.8 {
            model.orientation = zUpToYUp * model.orientation
        }
        let height = model.visualBounds(relativeTo: nil).extents.y
        if height > 8 && height < 400 {
            model.scale *= SIMD3<Float>(repeating: 0.01)
        }
        return model
    }

    /// Wraps one character clip entity in a holder scaled to
    /// about 1.75 metres with feet at the holder origin.
    /// Shipped cast files are about 175 units tall, and some
    /// stand on Y while others stand on Z. The holder picks
    /// the tall axis, stands the figure up, converts
    /// centimetres to metres, and puts the feet on the floor.
    /// Wild bounds are ignored instead of moving the character
    /// off the floor.
    static func makeCharacterHolder(from model: Entity,
                                    heightScale: Float) -> Entity {
        let holder = Entity()
        standCharacterUp(model)
        var bounds = model.visualBounds(relativeTo: nil)
        var height = bounds.extents.y
        var scale = heightScale
        if height > 40 && height < 400 {
            // Centimetre figure. Convert first, then snap to
            // 1.75 m only when the bounds match a real body.
            // Inflated skeleton bounds stay on the 0.01 scale
            // so a bad box cannot shrink the visible figure.
            scale = 0.01 * heightScale
            let metres = height * 0.01
            if metres > 1.4 && metres < 2.15 {
                scale = (1.75 / height) * heightScale
            }
        } else if height > 0.5 && height < 3.5 {
            scale = (1.75 / height) * heightScale
        }
        model.scale *= SIMD3<Float>(repeating: scale)
        bounds = model.visualBounds(relativeTo: nil)
        let offsetX = clampOffset(-bounds.center.x, limit: 1.2)
        let offsetY = clampOffset(-bounds.min.y, limit: 2.5)
        let offsetZ = clampOffset(-bounds.center.z, limit: 1.2)
        model.position += SIMD3<Float>(offsetX, offsetY, offsetZ)
        holder.addChild(model)
        return holder
    }

    /// Rotates a character so its tall axis is Y. Mixamo
    /// player files already stand on Y. Rocketbox NPC and
    /// crowd files stand on Z, and a Z-up load that RealityKit
    /// already rotated is left alone.
    private static func standCharacterUp(_ model: Entity) {
        let extents = model.visualBounds(relativeTo: nil).extents
        if extents.z > extents.y * 1.15 && extents.z >= extents.x {
            model.orientation = zUpToYUp * model.orientation
        }
    }

    /// Expected Y-up size of each venue after a correct load,
    /// in metres. Used only to decide whether the file is
    /// still Z-up. Skyline and facade overshoot stay in the
    /// measurement, because they are part of the export.
    private static func expectedVenueExtent(_ venue: Venue) -> SIMD3<Float> {
        switch venue {
        case .club: return SIMD3<Float>(40.4, 8.2, 30.4)
        case .street: return SIMD3<Float>(160, 53, 110)
        case .rooftop: return SIMD3<Float>(73.3, 41, 73.8)
        case .boutique: return SIMD3<Float>(24.4, 4.6, 16.4)
        case .apartment: return SIMD3<Float>(22.4, 3.6, 16.4)
        case .chapel: return SIMD3<Float>(20.5, 8.3, 30.5)
        }
    }

    /// Rotates a venue when its bounds match the Blender Z-up
    /// export better than the Y-up contract. Width stays on X
    /// either way, so the check compares height and depth.
    private static func orientVenueIfNeeded(_ model: Entity,
                                            expected: SIMD3<Float>) {
        let extents = model.visualBounds(relativeTo: nil).extents
        let upright = extentError(extents, expected)
        let sideways = extentError(
            SIMD3<Float>(extents.x, extents.z, extents.y), expected)
        if sideways + 1 < upright {
            model.orientation = zUpToYUp * model.orientation
        }
    }

    /// A venue whose width is hundreds of units was exported
    /// in centimetres. Metre venues stay at scale 1.
    private static func scaleCentimetreVenueIfNeeded(_ model: Entity) {
        let width = model.visualBounds(relativeTo: nil).extents.x
        if width > 400 {
            model.scale *= SIMD3<Float>(repeating: 0.01)
        }
    }

    private static func extentError(_ value: SIMD3<Float>,
                                    _ expected: SIMD3<Float>) -> Float {
        abs(value.x - expected.x)
            + abs(value.y - expected.y)
            + abs(value.z - expected.z)
    }

    private static func clampOffset(_ value: Float, limit: Float) -> Float {
        if value.isNaN || value.isInfinite { return 0 }
        return min(max(value, -limit), limit)
    }
}
