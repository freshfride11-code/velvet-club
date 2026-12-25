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
//  Character rule learned on device: a clip extracted from
//  one USDZ and played on a cloned idle rig from another
//  file does not move the character on iOS RealityKit.
//  Sit packages also ship a different armature path than
//  idle/walk, so cross-file AnimationResource playback
//  silently stands in rest pose. Each clip file therefore
//  loads as its own skinned entity. Prototypes parse once
//  and clone per person, so Maya and Lena share npc-f1
//  without reparsing the USDZ. Playback always uses the
//  animation that shipped inside that same entity.
//

import Foundation
import RealityKit
import simd

@MainActor
enum AssetLoader {

    nonisolated static let clubName = "velvet-club-opt"

    /// Which clip a character shows right now.
    enum ClipState: Sendable {
        case idle, dance, walk, sit, signWalk
        case talk, flirt, laugh, wave

        var fileStem: String {
            switch self {
            case .idle: return "idle"
            case .dance: return "dance"
            case .walk: return "walk"
            case .sit: return "sit"
            case .signWalk: return "signwalk"
            case .talk: return "talk"
            case .flirt: return "flirt"
            case .laugh: return "laugh"
            case .wave: return "wave"
            }
        }
    }

    /// One character with a separate skinned entity per
    /// clip. Each entity carries its own mesh, skeleton
    /// and animation, so playback never crosses files.
    struct CharacterVisual {
        var idle: Entity?
        var dance: Entity?
        var walk: Entity?
        var sit: Entity?
        var signWalk: Entity?
        var talk: Entity?
        var flirt: Entity?
        var laugh: Entity?
        var wave: Entity?

        func entity(for state: ClipState) -> Entity? {
            switch state {
            case .idle: return idle ?? dance ?? walk
            case .dance: return dance ?? idle ?? walk
            case .walk: return walk ?? idle ?? dance
            case .sit: return sit ?? idle ?? dance
            case .signWalk: return signWalk ?? walk ?? idle
            case .talk: return talk ?? idle
            case .flirt: return flirt ?? idle
            case .laugh: return laugh ?? idle
            case .wave: return wave ?? idle
            }
        }

        var hasAny: Bool {
            idle != nil || dance != nil || walk != nil
                || sit != nil || signWalk != nil
                || talk != nil || flirt != nil
                || laugh != nil || wave != nil
        }
    }

    /// Rigid and skinned prototypes, parsed once. Clones
    /// share MeshResource and textures with the prototype.
    private static var rigPrototypes: [String: Entity] = [:]
    private static var rigidPrototypes: [String: Entity] = [:]

    /// Memory-aware LRU venue cache so returning to a visited
    /// venue clones instantly instead of reparsing USDZ from disk.
    private static var venuePrototypes: [String: Entity] = [:]
    private static var venueCacheOrder: [String] = []
    private static let maxCachedVenues = 3

    /// LRU-bounded rigid building/prop prototypes so streaming
    /// across 700+ unique USDZ assets stays flat in RAM on iPhone.
    private static var rigidCacheOrder: [String] = []
    private static let maxCachedRigids = 42
    private static var inFlightRigidLoads: [String: Task<Entity?, Never>] = [:]
    private static var activeRigidParses = 0
    private static let maxConcurrentRigidParses = 3
    private static var rigidWaiters: [CheckedContinuation<Void, Never>] = []

    /// Rigid car prototypes, parsed once per street visit, LRU-capped.
    private static var carPrototypes: [String: Entity] = [:]
    private static var carCacheOrder: [String] = []
    private static let maxCachedCars = 18

    static var cachedPrototypeCount: Int {
        rigPrototypes.count + rigidPrototypes.count
            + venuePrototypes.count + carPrototypes.count
    }

    private static func acquireRigidParseSlot() async {
        if activeRigidParses < maxConcurrentRigidParses {
            activeRigidParses += 1
            return
        }
        await withCheckedContinuation { continuation in
            rigidWaiters.append(continuation)
        }
    }

    private static func releaseRigidParseSlot() {
        if !rigidWaiters.isEmpty {
            let next = rigidWaiters.removeFirst()
            next.resume()
        } else {
            activeRigidParses = max(0, activeRigidParses - 1)
        }
    }

    /// Loads one USDZ from the bundle root or Assets3D folder.
    /// Entity loading is asynchronous in RealityKit. Returns nil
    /// when the file is absent or RealityKit cannot parse it.
    static func load(named name: String) async -> Entity? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "usdz")
                ?? Bundle.main.url(forResource: name, withExtension: "usdz", subdirectory: "Assets3D") else {
            return nil
        }
        do {
            let entity = try await Entity(contentsOf: url)
            // Brief yield so the render loop and Metal reclaim keep up.
            try? await Task.sleep(nanoseconds: 24_000_000)
            return entity
        } catch {
            return nil
        }
    }

    /// Loads a venue USDZ, caching its prototype in RAM when
    /// memory headroom allows so revisiting venues is instant.
    static func loadVenueClone(named name: String) async -> Entity? {
        if let cached = venuePrototypes[name] {
            venueCacheOrder.removeAll { $0 == name }
            venueCacheOrder.append(name)
            return cached.clone(recursive: true)
        }
        guard let loaded = await load(named: name) else { return nil }
        let available = MemoryBudget.availableMemoryMB()
        let keepWarm = available == 0
            || available >= Double(MemoryBudget.availableFloorMB + 140)
        if keepWarm {
            venuePrototypes[name] = loaded
            venueCacheOrder.removeAll { $0 == name }
            venueCacheOrder.append(name)
            while venueCacheOrder.count > maxCachedVenues {
                let oldest = venueCacheOrder.removeFirst()
                venuePrototypes[oldest] = nil
            }
            return loaded.clone(recursive: true)
        }
        return loaded
    }

    /// Idle / base rig: parse once per file, clone per
    /// character. Maya and Lena share npc-f1-idle, Jordan
    /// and Marcus share npc-m1-idle, and venue cast reuse
    /// the same prototypes.
    static func loadRigClone(named name: String) async -> Entity? {
        if let prototype = rigPrototypes[name] {
            return prototype.clone(recursive: true)
        }
        guard let loaded = await load(named: name) else { return nil }
        rigPrototypes[name] = loaded
        return loaded.clone(recursive: true)
    }

    /// Walk, dance, sit and signwalk: parse once per file,
    /// clone a self-contained skinned entity per character.
    static func loadClipClone(named name: String) async -> Entity? {
        await loadRigClone(named: name)
    }

    /// Rigid props, buildings, and landmarks: deduplicated,
    /// concurrency-throttled (max 3 parses at once), and LRU-capped
    /// so streaming 700+ unique USDZ assets stays crash-free at 60 FPS.
    static func loadRigidClone(named name: String) async -> Entity? {
        if let prototype = rigidPrototypes[name] {
            rigidCacheOrder.removeAll { $0 == name }
            rigidCacheOrder.append(name)
            return prototype.clone(recursive: true)
        }
        if let existing = inFlightRigidLoads[name] {
            guard let proto = await existing.value else { return nil }
            return proto.clone(recursive: true)
        }
        let task = Task<Entity?, Never> { @MainActor in
            await acquireRigidParseSlot()
            defer { releaseRigidParseSlot() }
            if let cached = rigidPrototypes[name] {
                return cached
            }
            let available = MemoryBudget.availableMemoryMB()
            if available > 0 && available < Double(MemoryBudget.availableFloorMB + 60) {
                // Shed oldest cached rigid prototypes before parsing a new one under memory pressure.
                while rigidCacheOrder.count > 12 {
                    let oldest = rigidCacheOrder.removeFirst()
                    rigidPrototypes[oldest] = nil
                }
            }
            guard let loaded = await load(named: name) else { return nil }
            rigidPrototypes[name] = loaded
            rigidCacheOrder.removeAll { $0 == name }
            rigidCacheOrder.append(name)
            while rigidCacheOrder.count > maxCachedRigids {
                let oldest = rigidCacheOrder.removeFirst()
                rigidPrototypes[oldest] = nil
            }
            return loaded
        }
        inFlightRigidLoads[name] = task
        let result = await task.value
        inFlightRigidLoads[name] = nil
        return result?.clone(recursive: true)
    }

    static func loadCarInstance(named name: String) async -> Entity? {
        if let prototype = carPrototypes[name] {
            carCacheOrder.removeAll { $0 == name }
            carCacheOrder.append(name)
            return prototype.clone(recursive: true)
        }
        await acquireRigidParseSlot()
        let loaded = await load(named: name)
        releaseRigidParseSlot()
        guard let loaded else { return nil }
        groundCar(loaded, assetName: name)
        carPrototypes[name] = loaded
        carCacheOrder.removeAll { $0 == name }
        carCacheOrder.append(name)
        while carCacheOrder.count > maxCachedCars {
            let oldest = carCacheOrder.removeFirst()
            carPrototypes[oldest] = nil
        }
        return loaded.clone(recursive: true)
    }

    /// Drops a car so every tyre sits on y = 0. Uses persistent
    /// DeviceCache bounds when available to skip vertex walks.
    static func groundCar(_ entity: Entity, assetName: String? = nil) {
        if let assetName,
           let url = Bundle.main.url(forResource: assetName, withExtension: "usdz"),
           let cached = DeviceCache.shared.cachedBounds(for: assetName, bundleURL: url) {
            entity.position.y -= cached.minY
            return
        }
        let bounds = entity.visualBounds(relativeTo: nil)
        guard bounds.min.y.isFinite else { return }
        if let assetName,
           let url = Bundle.main.url(forResource: assetName, withExtension: "usdz") {
            DeviceCache.shared.storeBounds(
                for: assetName, bundleURL: url,
                min: bounds.min, extents: bounds.extents, center: bounds.center)
        }
        entity.position.y -= bounds.min.y
    }

    /// Drops rigid car prototypes.
    static func purgeCarCache() {
        carPrototypes.removeAll()
        carCacheOrder.removeAll()
    }

    /// Drops rigid city building/prop prototypes when leaving the street.
    static func purgeRigidCache() {
        rigidPrototypes.removeAll()
        rigidCacheOrder.removeAll()
    }

    /// Drops optional clip, venue and prop prototypes after a
    /// memory warning. Live clones already in the scene
    /// keep their shared meshes; the next stream reloads
    /// from the bundle if headroom returns.
    static func purgeOptionalCaches() {
        let optionalKeys = rigPrototypes.keys.filter { name in
            name.contains("-dance") || name.contains("-sit")
                || name.contains("-signwalk") || name.contains("-talk")
                || name.contains("-flirt") || name.contains("-laugh")
                || name.contains("-wave")
        }
        for key in optionalKeys {
            rigPrototypes[key] = nil
        }
        venuePrototypes.removeAll()
        venueCacheOrder.removeAll()
        rigidPrototypes.removeAll()
        rigidCacheOrder.removeAll()
        carPrototypes.removeAll()
        carCacheOrder.removeAll()
    }

    /// Clears every in-memory prototype cache (used by Clear Cache).
    static func purgeAllCaches() {
        rigPrototypes.removeAll()
        rigidPrototypes.removeAll()
        rigidCacheOrder.removeAll()
        venuePrototypes.removeAll()
        venueCacheOrder.removeAll()
        carPrototypes.removeAll()
        carCacheOrder.removeAll()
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
        let extents: SIMD3<Float>
        let center: SIMD3<Float>
        let url = Bundle.main.url(forResource: clubName, withExtension: "usdz")
        if let url,
           let cached = DeviceCache.shared.cachedBounds(for: clubName, bundleURL: url) {
            extents = SIMD3<Float>(cached.extentX, cached.extentY, cached.extentZ)
            center = SIMD3<Float>(cached.centerX, cached.centerY, cached.centerZ)
        } else {
            let bounds = model.visualBounds(relativeTo: nil)
            extents = bounds.extents
            center = bounds.center
            if let url {
                DeviceCache.shared.storeBounds(
                    for: clubName, bundleURL: url,
                    min: bounds.min, extents: bounds.extents, center: bounds.center)
            }
        }
        let width = extents.x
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
        let offsetX = clampOffset(-center.x * scale, limit: 25)
        let offsetY: Float = 0 // export floor top is y=0; bounds min included beam cones below floor and lifted the room 0.37m over everyone
        let offsetZ = clampOffset(-center.z * scale, limit: 25)
        model.position = SIMD3<Float>(offsetX, offsetY, offsetZ)
        holder.addChild(model)
        let note = String(
            format: "club %.0fx%.0fm", extents.x * scale,
            extents.z * scale)
        return (holder, note)
    }

    static func makeVenueHolder(from model: Entity,
                                venue: Venue)
        -> (holder: Entity, boundsNote: String) {
        let holder = Entity()
        holder.name = "venueModel_\(venue.rawValue)"
        holder.addChild(model)
        let extents: SIMD3<Float>
        let url = Bundle.main.url(forResource: venue.assetName, withExtension: "usdz")
        if let url,
           let cached = DeviceCache.shared.cachedBounds(for: venue.assetName, bundleURL: url) {
            extents = SIMD3<Float>(cached.extentX, cached.extentY, cached.extentZ)
        } else {
            let bounds = model.visualBounds(relativeTo: nil)
            extents = bounds.extents
            if let url {
                DeviceCache.shared.storeBounds(
                    for: venue.assetName, bundleURL: url,
                    min: bounds.min, extents: bounds.extents, center: bounds.center)
            }
        }
        let note = String(
            format: "%@ %.0fx%.0fm", venue.assetName,
            extents.x, extents.z)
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
