//
//  CityChunkStreamer.swift
//  Velvet City
//
//  Sims-mobile 80 m chunk streaming for the expanded
//  districts. RealityKit occlusion culling needs iOS 27
//  and this game targets iOS 26, so chunks attach and
//  detach explicitly. Active chunk plus neighbours keep
//  full detail, the next ring is cheap shells, far
//  distance is skyline plus dusk haze. At most one
//  chunk loads per frame, gated by MemoryBudget and
//  thermal state. Mesh and material instances are
//  shared so Medium stays inside the RAM budget.
//

import Foundation
import RealityKit
import UIKit
import simd

enum CityChunkLOD: Int, Sendable {
    case unloaded = 0
    case skyline = 1
    case shell = 2
    case full = 3
}

@MainActor
final class CityMeshBank {

    private var boxes: [String: MeshResource] = [:]
    private var planes: [String: MeshResource] = [:]
    private var cylinders: [String: MeshResource] = [:]

    let asphalt: PhysicallyBasedMaterial
    let sidewalk: PhysicallyBasedMaterial
    let facadeWarm: PhysicallyBasedMaterial
    let facadeCool: PhysicallyBasedMaterial
    let facadeBrick: PhysicallyBasedMaterial
    let windowGlow: PhysicallyBasedMaterial
    let neonPink: PhysicallyBasedMaterial
    let neonGold: PhysicallyBasedMaterial
    let neonCyan: PhysicallyBasedMaterial
    let neonPurple: PhysicallyBasedMaterial
    let signalRed: PhysicallyBasedMaterial
    let signalYellow: PhysicallyBasedMaterial
    let signalGreen: PhysicallyBasedMaterial
    let coneOrange: PhysicallyBasedMaterial
    let lampGlow: PhysicallyBasedMaterial
    let foliage: PhysicallyBasedMaterial
    let bark: PhysicallyBasedMaterial
    let metal: PhysicallyBasedMaterial
    let water: PhysicallyBasedMaterial
    let mural: PhysicallyBasedMaterial
    let railing: PhysicallyBasedMaterial
    let plazaStone: PhysicallyBasedMaterial
    let sand: PhysicallyBasedMaterial
    let grass: PhysicallyBasedMaterial
    let lotPad: PhysicallyBasedMaterial
    let curb: PhysicallyBasedMaterial
    let lanePaint: PhysicallyBasedMaterial
    let yellowPaint: PhysicallyBasedMaterial
    let facadePastel: PhysicallyBasedMaterial
    let facadeGlass: PhysicallyBasedMaterial
    let storefront: PhysicallyBasedMaterial
    let redCarpet: PhysicallyBasedMaterial
    let pergola: PhysicallyBasedMaterial
    let haze: UnlitMaterial

    init() {
        asphalt = Self.texturedPBR(
            colorName: "tex-asphalt-color",
            roughnessName: "tex-asphalt-rough",
            normalName: "tex-asphalt-normal",
            fallbackColor: UIColor(red: 0.36, green: 0.37, blue: 0.39, alpha: 1),
            fallbackRoughness: Float(VelvetPackStore.number("road.roughness", 0.72)),
            metallic: Float(VelvetPackStore.number("road.metallic", 0.02)))
        sidewalk = Self.texturedPBR(
            colorName: "tex-sidewalk-color",
            roughnessName: "tex-sidewalk-rough",
            normalName: "tex-sidewalk-normal",
            fallbackColor: UIColor(red: 0.85, green: 0.83, blue: 0.79, alpha: 1),
            fallbackRoughness: 0.74,
            metallic: 0.0)
        facadeWarm = Self.pbr(
            UIColor(red: 0.94, green: 0.86, blue: 0.78, alpha: 1),
            roughness: 0.65, metallic: 0)
        facadeCool = Self.pbr(
            UIColor(red: 0.90, green: 0.93, blue: 0.96, alpha: 1),
            roughness: 0.58, metallic: 0.04)
        facadeBrick = Self.pbr(
            UIColor(red: 0.92, green: 0.76, blue: 0.70, alpha: 1),
            roughness: 0.68, metallic: 0)
        facadePastel = Self.pbr(
            UIColor(red: 0.96, green: 0.86, blue: 0.88, alpha: 1),
            roughness: 0.58, metallic: 0)
        facadeGlass = Self.pbr(
            UIColor(red: 0.58, green: 0.78, blue: 0.88, alpha: 1),
            roughness: 0.14, metallic: 0.22)
        storefront = Self.pbr(
            UIColor(red: 0.24, green: 0.34, blue: 0.42, alpha: 1),
            roughness: 0.20, metallic: 0.10)
        sand = Self.pbr(
            UIColor(red: 0.93, green: 0.88, blue: 0.76, alpha: 1),
            roughness: 0.92, metallic: 0)
        grass = Self.texturedPBR(
            colorName: "tex-grass-color",
            roughnessName: nil,
            normalName: nil,
            fallbackColor: UIColor(red: 0.24, green: 0.58, blue: 0.24, alpha: 1),
            fallbackRoughness: 0.86,
            metallic: 0.0)
        lotPad = Self.pbr(
            UIColor(red: 0.80, green: 0.78, blue: 0.74, alpha: 1),
            roughness: 0.80, metallic: 0)
        curb = Self.pbr(
            UIColor(red: 0.88, green: 0.87, blue: 0.84, alpha: 1),
            roughness: 0.74, metallic: 0)
        lanePaint = Self.pbr(
            UIColor(red: 0.96, green: 0.96, blue: 0.94, alpha: 1),
            roughness: 0.56, metallic: 0)
        yellowPaint = Self.pbr(
            UIColor(red: 0.95, green: 0.76, blue: 0.16, alpha: 1),
            roughness: 0.54, metallic: 0)
        redCarpet = Self.pbr(
            UIColor(red: 0.68, green: 0.08, blue: 0.16, alpha: 1),
            roughness: 0.78, metallic: 0)
        pergola = Self.pbr(
            UIColor(red: 0.92, green: 0.90, blue: 0.86, alpha: 1),
            roughness: 0.65, metallic: 0)
        windowGlow = Self.emissive(
            UIColor(red: 1.0, green: 0.84, blue: 0.52, alpha: 1),
            glow: Float(VelvetPackStore.number("stream.windowGlowIntensity", 1.4)))
        neonPink = Self.emissive(
            UIColor(red: 1.0, green: 0.28, blue: 0.64, alpha: 1),
            glow: Float(VelvetPackStore.number("stream.neonPinkIntensity", 2.4)))
        neonGold = Self.emissive(
            UIColor(red: 0.14, green: 0.92, blue: 0.88, alpha: 1),
            glow: Float(VelvetPackStore.number("stream.neonGoldIntensity", 2.2)))
        neonCyan = Self.emissive(
            UIColor(red: 0.10, green: 0.85, blue: 1.0, alpha: 1),
            glow: Float(VelvetPackStore.number("stream.neonCyanIntensity", 2.4)))
        neonPurple = Self.emissive(
            UIColor(red: 0.62, green: 0.25, blue: 1.0, alpha: 1),
            glow: Float(VelvetPackStore.number("stream.neonPurpleIntensity", 2.4)))
        signalRed = Self.emissive(
            UIColor(red: 1.0, green: 0.12, blue: 0.10, alpha: 1),
            glow: Float(VelvetPackStore.number("strip.signalGlow", 2.6)))
        signalYellow = Self.emissive(
            UIColor(red: 1.0, green: 0.72, blue: 0.10, alpha: 1),
            glow: Float(VelvetPackStore.number("strip.signalGlow", 2.6)))
        signalGreen = Self.emissive(
            UIColor(red: 0.15, green: 1.0, blue: 0.35, alpha: 1),
            glow: Float(VelvetPackStore.number("strip.signalGlow", 2.6)))
        coneOrange = Self.pbr(
            UIColor(red: 0.98, green: 0.42, blue: 0.08, alpha: 1),
            roughness: 0.55, metallic: 0)
        lampGlow = Self.emissive(
            UIColor(red: 1.0, green: 0.88, blue: 0.62, alpha: 1),
            glow: Float(VelvetPackStore.number("stream.lampGlowIntensity", 2.2)))
        foliage = Self.pbr(
            UIColor(red: 0.18, green: 0.48, blue: 0.22, alpha: 1),
            roughness: 0.82, metallic: 0)
        bark = Self.pbr(
            UIColor(red: 0.36, green: 0.28, blue: 0.22, alpha: 1),
            roughness: 0.9, metallic: 0)
        metal = Self.pbr(
            UIColor(red: 0.74, green: 0.76, blue: 0.79, alpha: 1),
            roughness: 0.30, metallic: 0.75)
        water = Self.texturedPBR(
            colorName: "tex-water-color",
            roughnessName: nil,
            normalName: "tex-water-normal",
            fallbackColor: UIColor(red: 0.08, green: 0.64, blue: 0.69, alpha: 1),
            fallbackRoughness: 0.12,
            metallic: 0.16)
        mural = Self.texturedPBR(
            colorName: "tex-miami-mural",
            roughnessName: nil,
            normalName: nil,
            fallbackColor: UIColor(red: 0.14, green: 0.72, blue: 0.92, alpha: 1),
            fallbackRoughness: 0.62,
            metallic: 0.0)
        railing = Self.pbr(
            UIColor(red: 0.86, green: 0.87, blue: 0.89, alpha: 1),
            roughness: 0.38, metallic: 0.45)
        plazaStone = Self.pbr(
            UIColor(red: 0.86, green: 0.84, blue: 0.78, alpha: 1),
            roughness: 0.68, metallic: 0)
        var hazeMaterial = UnlitMaterial(
            color: UIColor(red: 0.64, green: 0.82, blue: 0.96, alpha: 1))
        hazeMaterial.blending = .transparent(
            opacity: .init(floatLiteral: Float(VelvetPackStore.number("stream.hazeMaterialOpacity", 0.16))))
        hazeMaterial.opacityThreshold = 0
        hazeMaterial.faceCulling = .none
        hazeMaterial.readsDepth = true
        hazeMaterial.writesDepth = false
        haze = hazeMaterial
    }

    func box(_ size: SIMD3<Float>) -> MeshResource {
        let sx: Float = size.x.isFinite ? max(size.x, 0.01) : 0.01
        let sy: Float = size.y.isFinite ? max(size.y, 0.01) : 0.01
        let sz: Float = size.z.isFinite ? max(size.z, 0.01) : 0.01
        let safe = SIMD3<Float>(sx, sy, sz)
        let key = String(format: "b%.2f_%.2f_%.2f", sx, sy, sz)
        if let cached = boxes[key] { return cached }
        let mesh = MeshResource.generateBox(size: safe)
        boxes[key] = mesh
        return mesh
    }

    func plane(width: Float, depth: Float) -> MeshResource {
        let w: Float = width.isFinite ? max(width, 0.01) : 0.01
        let d: Float = depth.isFinite ? max(depth, 0.01) : 0.01
        let key = String(format: "p%.2f_%.2f", w, d)
        if let cached = planes[key] { return cached }
        let mesh = MeshResource.generatePlane(width: w, depth: d)
        planes[key] = mesh
        return mesh
    }

    func cylinder(height: Float, radius: Float) -> MeshResource {
        let h: Float = height.isFinite ? max(height, 0.01) : 0.01
        let r: Float = radius.isFinite ? max(radius, 0.01) : 0.01
        let key = String(format: "c%.2f_%.2f", h, r)
        if let cached = cylinders[key] { return cached }
        let mesh = MeshResource.generateCylinder(
            height: h, radius: r)
        cylinders[key] = mesh
        return mesh
    }

    func entity(mesh: MeshResource,
                material: RealityKit.Material,
                at position: SIMD3<Float>,
                name: String) -> ModelEntity {
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.position = position
        entity.name = name
        return entity
    }

    private static func pbr(_ color: UIColor,
                            roughness: Float,
                            metallic: Float) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: color)
        material.roughness = .init(floatLiteral: roughness)
        material.metallic = .init(floatLiteral: metallic)
        return material
    }

    private static func texturedPBR(
        colorName: String,
        roughnessName: String?,
        normalName: String? = nil,
        fallbackColor: UIColor,
        fallbackRoughness: Float,
        metallic: Float
    ) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        if let url = textureURL(named: colorName),
           let colorTex = try? TextureResource.load(
               contentsOf: url,
               withName: colorName,
               options: .init(semantic: .color)) {
            material.baseColor = .init(tint: .white, texture: .init(colorTex))
        } else {
            material.baseColor = .init(tint: fallbackColor)
        }
        if let roughnessName,
           let url = textureURL(named: roughnessName),
           let roughTex = try? TextureResource.load(
               contentsOf: url,
               withName: roughnessName,
               options: .init(semantic: .raw)) {
            material.roughness = .init(scale: 1.0, texture: .init(roughTex))
        } else {
            material.roughness = .init(floatLiteral: fallbackRoughness)
        }
        if let normalName,
           let url = textureURL(named: normalName),
           let normalTex = try? TextureResource.load(
               contentsOf: url,
               withName: normalName,
               options: .init(semantic: .normal)) {
            material.normal = .init(texture: .init(normalTex))
        }
        material.metallic = .init(floatLiteral: metallic)
        return material
    }

    private static func textureURL(named name: String) -> URL? {
        VelvetPackStore.textureURL(named: name)
            ?? Bundle.main.url(forResource: name, withExtension: "jpg")
            ?? Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "AssetsLook")
            ?? Bundle.main.url(forResource: name, withExtension: "png")
            ?? Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "AssetsLook")
    }

    private static func emissive(_ color: UIColor,
                                 glow: Float) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: color)
        material.roughness = .init(floatLiteral: 0.35)
        material.metallic = .init(floatLiteral: 0.0)
        material.emissiveColor = .init(color: color)
        material.emissiveIntensity = glow
        return material
    }
}

@MainActor
final class CityChunkStreamer {

    let root = Entity()

    private struct Record {
        var lod: CityChunkLOD
        var entity: Entity?
    }

    private var records: [Int: Record] = [:]
    private var pending: [(key: Int, lod: CityChunkLOD, dist: Float)] = []
    private var bank = CityMeshBank()
    private var baseGround: Entity?
    private var skylineRoot: Entity?
    private var hazeRoot: Entity?
    private var railRoot: Entity?
    private let skyLife = CitySkyLife()
    private var attached = false
    private var lastPlayerChunk = -1
    private var glowWindows: [ModelEntity] = []
    private var glowLamps: [ModelEntity] = []
    private var glowNeon: [ModelEntity] = []
    private var hazeBand: ModelEntity?
    private var glowCacheDirty = true
    private var lastGlowBucket = -1
    private var atmosphereTimer: Float = 0
    private var lastAtmosphere: CityAtmosphereSample?

    init() {
        root.name = "cityChunkStreamer"
        root.isEnabled = false
    }

    /// districtDefs["street"] multipliers; a field
    /// only applies when positive, else the matching
    /// district.street.* number (default 1).
    private static var districtPropDensity: Float {
        if let def = VelvetPackStore.config
            .districtDefs["street"],
           Float(def.propDensity ?? 0) > 0 {
            return Float(def.propDensity ?? 1)
        }
        return Float(VelvetPackStore.number(
            "district.street.propDensity", 1))
    }

    private static var districtLightScale: Float {
        if let def = VelvetPackStore.config
            .districtDefs["street"],
           Float(def.lightScale ?? 0) > 0 {
            return Float(def.lightScale ?? 1)
        }
        return Float(VelvetPackStore.number(
            "district.street.lightScale", 1))
    }

    /// Absolute fog override from districtDefs when
    /// positive, else nil (sample haze is used).
    private static var districtFogDensity: Float? {
        if let def = VelvetPackStore.config
            .districtDefs["street"],
           Float(def.fogDensity ?? 0) > 0 {
            return Float(def.fogDensity ?? 0)
        }
        let tuned = Float(VelvetPackStore.number(
            "district.street.fogDensity", 0))
        return tuned > 0 ? tuned : nil
    }

    func attach(to parent: Entity) {
        if root.parent == nil {
            parent.addChild(root)
        }
        attached = true
        root.isEnabled = true
        glowCacheDirty = true
        if baseGround == nil {
            let baseHolder = Entity()
            baseHolder.name = "cityBaseGround"
            let ground = bank.entity(
                mesh: bank.plane(width: Float(VelvetPackStore.number("stream.groundWidth", 540)), depth: Float(VelvetPackStore.number("stream.groundDepth", 420))),
                material: bank.lotPad,
                at: SIMD3<Float>(0, -0.06, -24),
                name: "cityLandBase")
            baseHolder.addChild(ground)
            // Sparkling turquoise Atlantic Ocean stretching all the way to the horizon
            let seaHorizon = bank.entity(
                mesh: bank.plane(width: Float(VelvetPackStore.number("stream.seaWidth", 960)), depth: Float(VelvetPackStore.number("stream.seaDepth", 420))),
                material: bank.water,
                at: SIMD3<Float>(0, -0.025, 396),
                name: "atlanticHorizonWater")
            baseHolder.addChild(seaHorizon)
            root.addChild(baseHolder)
            baseGround = baseHolder
        }
        if skylineRoot == nil,
           VelvetPackStore.flag("stream.skylineEnabled", true) {
            skylineRoot = makeSkyline()
            if let skylineRoot { root.addChild(skylineRoot) }
        }
        if hazeRoot == nil,
           VelvetPackStore.flag("stream.hazeEnabled", true) {
            hazeRoot = makeHaze()
            if let hazeRoot { root.addChild(hazeRoot) }
        }
        if railRoot == nil {
            railRoot = makePerimeterRailings()
            if let railRoot { root.addChild(railRoot) }
        }
        if VelvetPackStore.flag("stream.skyLifeEnabled", true) {
            skyLife.attach(to: root)
        }
    }

    /// Pack applied: rebuild the material bank so pack
    /// textures load pack-first on the next chunk build.
    /// Live chunk entities keep the materials they were
    /// built with until they unload and restream.
    func reloadPackMaterials() {
        bank = CityMeshBank()
    }

    func unload() {
        pending.removeAll()
        skyLife.unload()
        for child in Array(root.children) {
            child.removeFromParent()
        }
        records.removeAll()
        CityColliderRegistry.clearAll()
        baseGround = nil
        skylineRoot = nil
        hazeRoot = nil
        railRoot = nil
        lastPlayerChunk = -1
        glowWindows.removeAll()
        glowLamps.removeAll()
        glowNeon.removeAll()
        hazeBand = nil
        glowCacheDirty = true
        lastGlowBucket = -1
        root.isEnabled = false
        attached = false
        AssetLoader.purgeRigidCache()
    }

    /// Call once per frame on the street. Loads or
    /// upgrades at most one chunk, then culls chunks
    /// that fell outside the skyline ring.
    func update(playerPosition: SIMD3<Float>,
                venue: Venue,
                footprintMB: Double,
                dt: Float) {
        guard venue == .street, attached else {
            root.isEnabled = false
            skyLife.update(dt: dt, active: false)
            return
        }
        root.isEnabled = true
        updateHaze()
        skyLife.update(dt: dt, active: VelvetPackStore.flag("stream.skyLifeEnabled", true))

        let coord = CityMap.chunkCoord(for: playerPosition)
        let playerKey = pack(coord.ix, coord.iz)
        if records[playerKey]?.entity == nil {
            // Always build the player's own chunk immediately
            // so the street never opens into an empty sky void.
            apply(key: playerKey, lod: .full)
        }
        if playerKey != lastPlayerChunk {
            lastPlayerChunk = playerKey
            rebuildPending(around: coord)
        } else if pending.isEmpty {
            rebuildPending(around: coord)
        }

        streamOneChunk(footprintMB: footprintMB)
        atmosphereTimer += dt
        if let lastAtmosphere {
            applyAtmosphere(lastAtmosphere, force: false)
        }
    }

    /// Ramps chunk windows, lamps, neon and horizon
    /// haze with the city clock. Walks cached glow
    /// entities only; never rebuilds chunk geometry.
    func applyAtmosphere(_ sample: CityAtmosphereSample,
                         force: Bool) {
        lastAtmosphere = sample
        guard attached, root.isEnabled else { return }
        if glowCacheDirty {
            rebuildGlowCache()
        }
        let bucket = Int(sample.windowGlow * 20)
            + Int(sample.lampGlow * 20) * 32
            + Int(sample.neonGlow * 20) * 1024
        guard force || bucket != lastGlowBucket
                || atmosphereTimer >= Float(VelvetPackStore.number("stream.atmosphereRefreshSeconds", 0.35)) else { return }
        atmosphereTimer = 0
        lastGlowBucket = bucket
        paintGlow(glowWindows, glow: sample.windowGlow,
                  day: SIMD3<Float>(0.42, 0.52, 0.64),
                  night: SIMD3<Float>(1.0, 0.78, 0.42),
                  peak: Float(VelvetPackStore.number("stream.windowGlowPeak", 1.7)) * Self.districtLightScale)
        paintGlow(glowLamps, glow: sample.lampGlow,
                  day: SIMD3<Float>(0.46, 0.48, 0.50),
                  night: SIMD3<Float>(1.0, 0.84, 0.52),
                  peak: Float(VelvetPackStore.number("stream.lampGlowPeak", 2.4)) * Self.districtLightScale)
        paintGlow(glowNeon, glow: sample.neonGlow,
                  day: SIMD3<Float>(0.72, 0.38, 0.52),
                  night: SIMD3<Float>(1.0, 0.42, 0.68),
                  peak: Float(VelvetPackStore.number("stream.neonGlowPeak", 2.2)) * Self.districtLightScale)
        paintHaze(sample)
    }

    // MARK: - Streaming

    private func rebuildPending(around coord: (ix: Int, iz: Int)) {
        pending.removeAll(keepingCapacity: true)
        // stream.radius / stream.shellRadius override
        // the device budget radii when positive.
        let radiusOverride = Float(VelvetPackStore.number("stream.radius", 0))
        let shellOverride = Float(VelvetPackStore.number("stream.shellRadius", 0))
        let fullR = radiusOverride > 0 ? radiusOverride
            : DeviceProfile.budget.chunkFullRadius
                * Float(VelvetPackStore.number("stream.radiusScale", 1))
        let shellR = shellOverride > 0 ? shellOverride
            : DeviceProfile.budget.chunkShellRadius
                * Float(VelvetPackStore.number("stream.shellRadiusScale", 1))
        let thermal = PerformanceGovernor.shared.appliedThermal
        let fullLimit = thermal == .serious || thermal == .critical
            ? CityMap.chunkSize * Float(VelvetPackStore.number("stream.thermalFullRadiusScale", 0.6)) : fullR
        let shellLimit = thermal == .critical
            ? fullLimit : shellR

        for iz in 0..<CityMap.chunkCountZ {
            for ix in 0..<CityMap.chunkCountX {
                let centre = CityMap.chunkCentre(ix: ix, iz: iz)
                let player = CityMap.chunkCentre(
                    ix: coord.ix, iz: coord.iz)
                let dx = centre.x - player.x
                let dz = centre.z - player.z
                let distance = sqrt(dx * dx + dz * dz)
                let wanted: CityChunkLOD
                if distance <= fullLimit {
                    wanted = .full
                } else if distance <= shellLimit {
                    wanted = .shell
                } else {
                    wanted = .skyline
                }
                let key = pack(ix, iz)
                let current = records[key]?.lod ?? .unloaded
                if current != wanted {
                    pending.append((key, wanted, distance))
                }
            }
        }
        pending.sort { lhs, rhs in
            if abs(lhs.dist - rhs.dist) > 1 {
                return lhs.dist < rhs.dist
            }
            return lhs.lod.rawValue > rhs.lod.rawValue
        }
    }

    private func streamOneChunk(footprintMB: Double) {
        guard !pending.isEmpty else { return }
        let next = pending.removeFirst()
        let immediateNeighbor = next.dist <= CityMap.chunkSize * Float(VelvetPackStore.number("stream.immediateNeighborScale", 1.5))
        if !immediateNeighbor {
            if PerformanceGovernor.shared.pauseBackgroundStreaming {
                return
            }
            if next.lod == .full || next.lod == .shell {
                if !MemoryBudget.allows(.cityChunks, footprintMB: footprintMB) {
                    if next.lod == .full {
                        pending.insert((next.key, .shell, next.dist), at: 0)
                    }
                    return
                }
            }
        }
        apply(key: next.key, lod: next.lod)
    }

    private func apply(key: Int, lod: CityChunkLOD) {
        let ix = key / 1000
        let iz = key % 1000
        // Footprints belong to the chunk holder being
        // replaced; drop them before rebuilding so a
        // downgraded chunk leaves no invisible walls.
        CityColliderRegistry.clear(
            owner: "cityChunkFull_\(ix)_\(iz)")
        CityColliderRegistry.clear(
            owner: "cityChunkShell_\(ix)_\(iz)")
        records[key]?.entity?.removeFromParent()
        if lod == .skyline || lod == .unloaded {
            records[key] = Record(lod: .skyline, entity: nil)
            return
        }
        let entity = lod == .full
            ? makeFullChunk(ix: ix, iz: iz)
            : makeShellChunk(ix: ix, iz: iz)
        root.addChild(entity)
        records[key] = Record(lod: lod, entity: entity)
        glowCacheDirty = true
        lastGlowBucket = -1
        if let lastAtmosphere {
            applyAtmosphere(lastAtmosphere, force: true)
        }
    }

    // MARK: - Chunk builders

    private func makeShellChunk(ix: Int, iz: Int) -> Entity {
        let holder = Entity()
        holder.name = "cityChunkShell_\(ix)_\(iz)"
        let origin = CityMap.chunkOrigin(ix: ix, iz: iz)
        holder.position = origin
        VenueBuilder.buildChunk(
            holder: holder, origin: origin, bank: bank, full: false)
        return holder
    }

    private func makeFullChunk(ix: Int, iz: Int) -> Entity {
        let holder = Entity()
        holder.name = "cityChunkFull_\(ix)_\(iz)"
        let origin = CityMap.chunkOrigin(ix: ix, iz: iz)
        holder.position = origin
        VenueBuilder.buildChunk(
            holder: holder, origin: origin, bank: bank, full: true)
        return holder
    }

    /// Long roads split every 6 m so evening asphalt
    /// reflects softly without stretched-quad streaks.
    private func addRoadTiles(to holder: Entity,
                              origin: SIMD3<Float>,
                              detailed: Bool) {
        let tile: Float = Float(VelvetPackStore.number("stream.roadTileSize", 6))
        var z: Float = 0
        while z < CityMap.chunkSize {
            var x: Float = 0
            while x < CityMap.chunkSize {
                let world = SIMD3<Float>(
                    origin.x + x + tile * 0.5, 0,
                    origin.z + z + tile * 0.5)
                if isRoad(world) {
                    let roughnessJitter = 0.58
                        + 0.10 * abs(sin(world.x * 0.17 + world.z * 0.11))
                    var material = bank.asphalt
                    material.roughness = .init(
                        floatLiteral: min(0.68, roughnessJitter))
                    let road = bank.entity(
                        mesh: bank.plane(width: tile, depth: tile),
                        material: material,
                        at: SIMD3<Float>(x + tile * 0.5, 0.015,
                                         z + tile * 0.5),
                        name: "asphaltTile")
                    holder.addChild(road)
                } else if detailed && isWalkPad(world)
                            && !isBoulevardCore(world) {
                    let pad = bank.entity(
                        mesh: bank.plane(width: tile, depth: tile),
                        material: bank.sidewalk,
                        at: SIMD3<Float>(x + tile * 0.5, 0.012,
                                         z + tile * 0.5),
                        name: "sidewalkTile")
                    holder.addChild(pad)
                }
                x += tile
            }
            z += tile
        }
    }

    private func addBuildingShells(to holder: Entity,
                                   origin: SIMD3<Float>,
                                   full: Bool) {
        let lots: [(Float, Float, Float, Float, Float)] = [
            (-196, -156, -148, -124, 14),
            (-100, -72, -148, -124, 12),
            (88, 128, -148, -124, 13),
            (-196, -156, -204, -184, 16),
            (88, 128, -204, -184, 15),
            (-196, -148, 40, 68, 11),
            (88, 136, 40, 68, 12),
            (-196, -156, 124, 148, 10),
            (-148, -108, 124, 148, 11),
            (-196, -156, 180, 200, 9),
            (-100, -60, 180, 200, 10),
            (64, 104, 124, 148, 12),
            (116, 156, 124, 148, 13),
            (64, 104, 180, 200, 11),
            (164, 200, 180, 200, 12)
        ]
        for lot in lots {
            let cx = (lot.0 + lot.1) * 0.5
            let cz = (lot.2 + lot.3) * 0.5
            guard contains(origin: origin, x: cx, z: cz) else { continue }
            let width = lot.1 - lot.0
            let depth = lot.3 - lot.2
            let height = lot.4
            let local = SIMD3<Float>(cx - origin.x, height * 0.5, cz - origin.z)
            let material = abs(Int(cx + cz)) % 2 == 0
                ? bank.facadeWarm : bank.facadeCool
            let shell = bank.entity(
                mesh: bank.box(SIMD3<Float>(width, height, depth)),
                material: material,
                at: local,
                name: "districtShell")
            holder.addChild(shell)
            if full {
                var fallbacks: [Entity] = [shell]
                fallbacks.append(contentsOf: addWindows(
                    to: holder, local: local,
                    width: width, height: height, depth: depth))
                let variants = ["city-building-a", "city-building-b", "city-building-c"]
                let count = max(1, min(Int(VelvetPackStore.number("stream.maxShellBuildingsPerLot", 3)), Int((width / Float(VelvetPackStore.number("stream.shellBuildingWidth", 12.0))).rounded(.down))))
                let spacing = width / Float(count)
                let startX = (lot.0 - origin.x) + spacing * 0.5
                let baseIndex = abs(Int(cx) + Int(cz))
                for i in 0..<count {
                    let pick = variants[(baseIndex + i) % variants.count]
                    let pos = SIMD3<Float>(
                        startX + Float(i) * spacing, 0, cz - origin.z)
                    upgradeWithUSDZ(
                        named: pick,
                        into: holder,
                        at: pos,
                        yaw: cz < 0 ? 0 : Float.pi,
                        replacing: i == 0 ? fallbacks : [])
                }
            }
        }
    }

    @discardableResult
    private func addWindows(to holder: Entity,
                            local: SIMD3<Float>,
                            width: Float, height: Float, depth: Float) -> [Entity] {
        var added: [Entity] = []
        let rows = max(1, Int(height / Float(VelvetPackStore.number("stream.windowRowHeight", 3.2))))
        for row in 0..<rows {
            let y = 1.6 + Float(row) * 3.0
            let window = bank.entity(
                mesh: bank.box(SIMD3<Float>(width * 0.62, 0.7, 0.08)),
                material: bank.windowGlow,
                at: SIMD3<Float>(local.x, y, local.z + depth * 0.5 + 0.05),
                name: "litWindow")
            holder.addChild(window)
            added.append(window)
        }
        return added
    }

    private func addStreetFurniture(to holder: Entity,
                                    origin: SIMD3<Float>) {
        var x = origin.x + 8
        while x < origin.x + CityMap.chunkSize {
            for zOff: Float in [-96, 92, 4.4] {
                let world = SIMD3<Float>(x, 0, zOff)
                guard contains(origin: origin, x: world.x, z: world.z)
                else { continue }
                addLamp(to: holder, origin: origin, world: world)
            }
            x += max(1, Float(VelvetPackStore.number("stream.furnitureSpacing", 16))
                / max(Self.districtPropDensity, 0.05))
        }
        if origin.z > 20 && origin.z < 100 {
            addTree(to: holder, origin: origin,
                    world: SIMD3<Float>(origin.x + 18, 0, origin.z + 22))
        }
    }

    private func addLamp(to holder: Entity,
                         origin: SIMD3<Float>,
                         world: SIMD3<Float>) {
        let local = SIMD3<Float>(
            world.x - origin.x, 0, world.z - origin.z)
        let pole = bank.entity(
            mesh: bank.cylinder(height: Float(VelvetPackStore.number("stream.lampHeight", 5.2)), radius: 0.08),
            material: bank.metal,
            at: SIMD3<Float>(local.x, 2.6, local.z),
            name: "lampPole")
        let head = bank.entity(
            mesh: bank.box(SIMD3<Float>(0.38, 0.18, 0.38)),
            material: bank.lampGlow,
            at: SIMD3<Float>(local.x, 5.3, local.z),
            name: "StreetLampHeads")
        holder.addChild(pole)
        holder.addChild(head)
        upgradeWithUSDZ(
            named: "city-lamp",
            into: holder,
            at: local,
            replacing: [pole, head])
    }

    private func addTree(to holder: Entity,
                         origin: SIMD3<Float>,
                         world: SIMD3<Float>) {
        guard contains(origin: origin, x: world.x, z: world.z) else { return }
        let localX = world.x - origin.x
        let localZ = world.z - origin.z
        let trunk = bank.entity(
            mesh: bank.cylinder(height: 2.4, radius: 0.16),
            material: bank.bark,
            at: SIMD3<Float>(localX, 1.2, localZ),
            name: "treeTrunk")
        let crown = bank.entity(
            mesh: bank.cylinder(height: 2.2, radius: 1.15),
            material: bank.foliage,
            at: SIMD3<Float>(localX, 3.1, localZ),
            name: "treeCrown")
        holder.addChild(trunk)
        holder.addChild(crown)
        upgradeWithUSDZ(
            named: "city-palm",
            into: holder,
            at: SIMD3<Float>(localX, 0, localZ),
            yaw: Float(abs(Int(world.x * 7 + world.z * 3)) % 6),
            replacing: [trunk, crown])
    }

    private func addVenuesIfPresent(to holder: Entity,
                                    origin: SIMD3<Float>) {
        for venue in CityMap.venues {
            guard contains(origin: origin,
                           x: venue.buildingCentre.x,
                           z: venue.buildingCentre.z) else { continue }
            addVenueBuilding(to: holder, origin: origin, venue: venue)
        }
    }

    private func addVenueBuilding(to holder: Entity,
                                  origin: SIMD3<Float>,
                                  venue: CityVenueSpot) {
        let local = SIMD3<Float>(
            venue.buildingCentre.x - origin.x, 0,
            venue.buildingCentre.z - origin.z)
        let size: SIMD3<Float>
        let glow: PhysicallyBasedMaterial
        switch venue.id {
        case "cafe":
            size = SIMD3<Float>(32, 8, 20)
            glow = bank.neonGold
        case "bistro":
            size = SIMD3<Float>(28, 10, 22)
            glow = bank.neonPink
        case "burger":
            size = SIMD3<Float>(32, 7.5, 20)
            glow = bank.neonGold
        default:
            size = SIMD3<Float>(50, 18, 52)
            glow = bank.neonPink
        }
        let venueScale = Float(VelvetPackStore.number("venue.buildingScale", 1))
        let scaledSize = size * venueScale
        holder.addChild(bank.entity(
            mesh: bank.box(scaledSize),
            material: bank.facadeBrick,
            at: SIMD3<Float>(local.x, scaledSize.y * 0.5, local.z),
            name: "venueBody_\(venue.id)"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(size.x * 0.7, 1.1, 0.18)),
            material: glow,
            at: SIMD3<Float>(local.x, size.y - 0.8, local.z + size.z * 0.5 + 0.12),
            name: "venueSign_\(venue.id)"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(size.x * 0.55, 1.6, 0.1)),
            material: bank.windowGlow,
            at: SIMD3<Float>(local.x, 2.2, local.z + size.z * 0.5 + 0.08),
            name: "venueWindow_\(venue.id)"))
        let counterLocal = SIMD3<Float>(
            venue.counter.x - origin.x, 0.55,
            venue.counter.z - origin.z)
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(4.8, 1.1, 1.2)),
            material: bank.metal,
            at: counterLocal,
            name: "venueCounter_\(venue.id)"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(4.8, 0.08, 1.2)),
            material: glow,
            at: SIMD3<Float>(counterLocal.x, 1.14, counterLocal.z),
            name: "venueCounterGlow_\(venue.id)"))
        if venue.id == "cafe" || venue.id == "bistro" || venue.id == "burger" {
            for offsetX: Float in [-5.5, 5.5] {
                upgradeWithUSDZ(
                    named: "city-cafe-table",
                    into: holder,
                    at: SIMD3<Float>(counterLocal.x + offsetX, 0, counterLocal.z + 3.2),
                    replacing: [])
            }
        }
    }

    private func addPlazaIfPresent(to holder: Entity,
                                   origin: SIMD3<Float>) {
        let centre = CityMap.plazaDanceCentre
        guard contains(origin: origin, x: centre.x, z: centre.z)
        else { return }
        let local = SIMD3<Float>(
            centre.x - origin.x, 0, centre.z - origin.z)
        holder.addChild(bank.entity(
            mesh: bank.plane(width: 48, depth: 48),
            material: bank.plazaStone,
            at: SIMD3<Float>(local.x, 0.02, local.z),
            name: "plazaPad"))
        holder.addChild(bank.entity(
            mesh: bank.cylinder(height: 0.55, radius: 3.0),
            material: bank.plazaStone,
            at: SIMD3<Float>(local.x, 0.28, local.z),
            name: "fountainBasin"))
        holder.addChild(bank.entity(
            mesh: bank.cylinder(height: 0.18, radius: 2.3),
            material: bank.water,
            at: SIMD3<Float>(local.x, 0.58, local.z),
            name: "fountainWater"))
        holder.addChild(bank.entity(
            mesh: bank.cylinder(height: 1.6, radius: 0.22),
            material: bank.metal,
            at: SIMD3<Float>(local.x, 1.2, local.z),
            name: "fountainSpout"))
        for offset: SIMD2<Float> in [
            SIMD2<Float>(-12, -12), SIMD2<Float>(12, -12),
            SIMD2<Float>(-12, 12), SIMD2<Float>(12, 12)
        ] {
            addTree(to: holder, origin: origin,
                    world: SIMD3<Float>(centre.x + offset.x, 0,
                                        centre.z + offset.y))
            addLamp(to: holder, origin: origin,
                    world: SIMD3<Float>(centre.x + offset.x * 0.6, 0,
                                        centre.z + offset.y * 0.6))
        }
        for bench: SIMD2<Float> in [
            SIMD2<Float>(-7, -11.4), SIMD2<Float>(15, -11.4),
            SIMD2<Float>(-7, 11.2), SIMD2<Float>(15, 11.2)
        ] {
            let benchPos = SIMD3<Float>(local.x + bench.x, 0, local.z + bench.y)
            let fallback = bank.entity(
                mesh: bank.box(SIMD3<Float>(2.2, 0.42, 0.55)),
                material: bank.bark,
                at: SIMD3<Float>(benchPos.x, 0.28, benchPos.z),
                name: "plazaBench")
            holder.addChild(fallback)
            upgradeWithUSDZ(
                named: "city-bench",
                into: holder,
                at: benchPos,
                yaw: bench.y < 0 ? 0 : Float.pi,
                replacing: [fallback])
        }
    }

    /// Asynchronously swaps a procedural city prop or facade
    /// with its shared USDZ prototype clone when present in
    /// the app bundle. Keeps the fallback if absent or unloaded.
    private func upgradeWithUSDZ(
        named assetName: String,
        into holder: Entity,
        at local: SIMD3<Float>,
        yaw: Float = 0,
        targetFootprint: SIMD2<Float>? = nil,
        replacing fallbacks: [Entity]
    ) {
        guard CityAssetCatalog.shared.exists(assetName) else {
            return
        }
        VenueBuilder.registerCollider(
            assetName: assetName, holder: holder,
            local: local, yaw: yaw,
            fitFootprint: targetFootprint)
        Task { @MainActor in
            guard holder.parent != nil,
                  let clone = await AssetLoader.loadRigidClone(named: assetName),
                  holder.parent != nil else { return }
            if let footprint = targetFootprint {
                let bounds = clone.visualBounds(relativeTo: nil)
                let sx = bounds.extents.x > 0.5 ? footprint.x / bounds.extents.x : 1
                let sz = bounds.extents.z > 0.5 ? footprint.y / bounds.extents.z : 1
                let uniform = min(max(min(sx, sz), 0.5), 2.5)
                clone.scale = SIMD3<Float>(repeating: uniform)
            }
            clone.position = local
            clone.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
            holder.addChild(clone)
            for item in fallbacks {
                item.removeFromParent()
            }
        }
    }

    private func addStadiumIfPresent(to holder: Entity,
                                     origin: SIMD3<Float>) {
        let centre = SIMD3<Float>(206, 0, -128)
        guard contains(origin: origin, x: centre.x, z: centre.z)
        else { return }
        let local = SIMD3<Float>(
            centre.x - origin.x, 0, centre.z - origin.z)
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(50, 16, 52)),
            material: bank.facadeCool,
            at: SIMD3<Float>(local.x, 8, local.z),
            name: "arenaBowl"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(54, 1.2, 8)),
            material: bank.neonPink,
            at: SIMD3<Float>(local.x, 16.4, local.z + 22),
            name: "arenaMarquee"))
        for tower: SIMD2<Float> in [
            SIMD2<Float>(-38, -22), SIMD2<Float>(32, -22),
            SIMD2<Float>(-38, 20), SIMD2<Float>(32, 20)
        ] {
            holder.addChild(bank.entity(
                mesh: bank.cylinder(height: 18, radius: 0.35),
                material: bank.metal,
                at: SIMD3<Float>(local.x + tower.x, 9,
                                 local.z + tower.y),
                name: "floodTower"))
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(2.4, 0.5, 1.1)),
                material: bank.lampGlow,
                at: SIMD3<Float>(local.x + tower.x, 18.2,
                                 local.z + tower.y),
                name: "floodHead"))
        }
        holder.addChild(bank.entity(
            mesh: bank.plane(width: 70, depth: 36),
            material: bank.plazaStone,
            at: SIMD3<Float>(
                176 - origin.x, 0.02, -82 - origin.z),
            name: "concoursePlaza"))
    }

    private func addSignposts(to holder: Entity,
                              origin: SIMD3<Float>) {
        for post in CityMap.signposts {
            guard contains(origin: origin,
                           x: post.position.x,
                           z: post.position.z) else { continue }
            let local = SIMD3<Float>(
                post.position.x - origin.x, 0,
                post.position.z - origin.z)
            holder.addChild(bank.entity(
                mesh: bank.cylinder(height: 3.2, radius: 0.08),
                material: bank.metal,
                at: SIMD3<Float>(local.x, 1.6, local.z),
                name: "signPole"))
            let board = bank.entity(
                mesh: bank.box(SIMD3<Float>(3.4, 0.7, 0.1)),
                material: bank.neonGold,
                at: SIMD3<Float>(local.x, 3.1, local.z),
                name: "districtSign")
            board.orientation = simd_quatf(
                angle: post.yaw, axis: SIMD3<Float>(0, 1, 0))
            holder.addChild(board)
            let textMesh = MeshResource.generateText(
                post.title,
                extrusionDepth: 0.04,
                font: .systemFont(ofSize: 0.28, weight: .bold),
                alignment: .center)
            let label = ModelEntity(
                mesh: textMesh,
                materials: [bank.neonPink])
            label.name = "districtSign"
            label.position = SIMD3<Float>(
                local.x, 3.05, local.z + 0.08)
            label.orientation = board.orientation
            holder.addChild(label)
        }
    }

    private func makeSkyline() -> Entity {
        let holder = Entity()
        holder.name = "citySkyline"
        let catalog = CityAssetCatalog.shared
        // Cap the permanent horizon ring to 8 bright white/aqua-glass Miami skyscraper prototypes
        // strictly OUTSIDE the playable road grid (|x| >= 274 or z <= -206 or offshore z >= 260)
        // so the Brickell & South Beach skyline towers gleamingly in every direction.
        let skylinePool = Array(catalog.miamiSkyscrapers.prefix(max(1, Int(VelvetPackStore.number("stream.skylinePoolSize", 8)))))
        let towers: [(x: Float, z: Float, yaw: Float, scale: Float, seed: Int, special: String?)] = [
            // East Brickell & South Beach high-rise wall
            (276, -42, 0, 1.55, 101, nil),
            (282, -16, Float.pi * 0.5, 1.75, 102, nil),
            (292, 12, Float.pi, 1.85, 103, nil),
            (280, 38, -Float.pi * 0.5, 1.65, 104, nil),
            (284, 72, 0, 1.60, 105, nil),
            (310, -28, 0, 1.70, 106, "landmark-observation-tower"),
            (314, 24, Float.pi, 1.65, 107, nil),
            // West Brickell high-rise canyon wall
            (-276, -42, 0, 1.60, 201, nil),
            (-284, -14, Float.pi * 0.5, 1.80, 202, nil),
            (-294, 14, Float.pi, 1.75, 203, nil),
            (-280, 42, -Float.pi * 0.5, 1.62, 204, nil),
            (-284, 74, 0, 1.58, 205, nil),
            (-312, -24, 0, 1.72, 206, nil),
            (-314, 26, Float.pi, 1.60, 207, nil),
            // North Downtown Miami skyline behind Brickell Avenue
            (-168, -214, 0, 1.55, 301, nil),
            (-116, -218, 0, 1.70, 302, nil),
            (-64, -222, 0, 1.82, 303, nil),
            (-12, -224, 0, 1.90, 304, nil),
            (42, -220, 0, 1.74, 305, nil),
            (96, -216, 0, 1.80, 306, nil),
            (152, -212, 0, 1.64, 307, nil),
            // South outer coastal condo wings (outside roads, framing Biscayne Bay)
            (-276, 134, Float.pi, 1.50, 401, nil),
            (276, 134, Float.pi, 1.50, 402, nil),
            // Cruise ship sailing far offshore on the open turquoise Atlantic Ocean
            (-135, 295, Float.pi * 0.5, 1.0, 501, "sea-cruise-ship"),
        ]
        if !skylinePool.isEmpty {
            for t in towers {
                let pick: String
                if let special = t.special, catalog.exists(special) {
                    pick = special
                } else {
                    pick = catalog.pick(from: skylinePool, seed: t.seed) ?? skylinePool[0]
                }
                Task { @MainActor in
                    guard holder.parent != nil,
                          let clone = await AssetLoader.loadRigidClone(named: pick),
                          holder.parent != nil else { return }
                    let bounds = clone.visualBounds(relativeTo: nil)
                    var pos = SIMD3<Float>(t.x, 0, t.z)
                    if bounds.min.y.isFinite && abs(bounds.min.y) > 0.02 {
                        pos.y -= bounds.min.y * t.scale
                    }
                    clone.position = pos
                    clone.orientation = simd_quatf(angle: t.yaw, axis: SIMD3<Float>(0, 1, 0))
                    clone.scale = clone.scale * SIMD3<Float>(repeating: t.scale * Float(VelvetPackStore.number("stream.skylineScale", 1)))
                    holder.addChild(clone)
                }
            }
            return holder
        }
        for t in towers {
            let h: Float = Float(VelvetPackStore.number("stream.skylineFallbackHeight", 36)) * t.scale * Float(VelvetPackStore.number("stream.skylineScale", 1))
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(18, h, 14)),
                material: bank.facadeCool,
                at: SIMD3<Float>(t.x, h * 0.5, t.z),
                name: "skylineBlock"))
        }
        return holder
    }

    private func makeHaze() -> Entity {
        let holder = Entity()
        holder.name = "duskHorizonHaze"
        var skyHaze = UnlitMaterial(
            color: UIColor(red: 0.74, green: 0.86, blue: 0.98, alpha: 1))
        skyHaze.blending = .transparent(opacity: .init(floatLiteral: Float(VelvetPackStore.number("stream.hazeOpacity", 0.10))))
        skyHaze.opacityThreshold = 0
        skyHaze.faceCulling = .none
        skyHaze.readsDepth = true
        skyHaze.writesDepth = false
        let band = bank.entity(
            mesh: bank.cylinder(height: Float(VelvetPackStore.number("stream.hazeHeight", 26)), radius: Float(VelvetPackStore.number("stream.hazeRadius", 248))),
            material: skyHaze,
            at: SIMD3<Float>(0, 10, 0),
            name: "hazeBand")
        holder.addChild(band)
        hazeBand = band
        return holder
    }

    private func updateHaze() {
        hazeRoot?.isEnabled = true
    }

    private func makePerimeterRailings() -> Entity {
        let holder = Entity()
        holder.name = "cityPerimeterRailings"
        let minX = CityMap.minX + CityMap.railingInset
        let maxX = CityMap.maxX - CityMap.railingInset
        let minZ = CityMap.minZ + CityMap.railingInset
        let maxZ = CityMap.ocean.minZ - 0.6
        let height: Float = Float(VelvetPackStore.number("stream.railingHeight", 1.15))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(maxX - minX, height, 0.18)),
            material: bank.railing,
            at: SIMD3<Float>(0, height * 0.5, minZ),
            name: "railNorth"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(0.18, height, maxZ - minZ)),
            material: bank.railing,
            at: SIMD3<Float>(minX, height * 0.5, (minZ + maxZ) * 0.5),
            name: "railWest"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(0.18, height, maxZ - minZ)),
            material: bank.railing,
            at: SIMD3<Float>(maxX, height * 0.5, (minZ + maxZ) * 0.5),
            name: "railEast"))
        return holder
    }

    // MARK: - Spatial helpers

    private func contains(origin: SIMD3<Float>,
                          x: Float, z: Float) -> Bool {
        x >= origin.x && x < origin.x + CityMap.chunkSize
            && z >= origin.z && z < origin.z + CityMap.chunkSize
    }

    private func isBoulevardCore(_ world: SIMD3<Float>) -> Bool {
        CityMap.boulevard.contains(x: world.x, z: world.z)
    }

    private func isRoad(_ world: SIMD3<Float>) -> Bool {
        CityMap.isRoad(x: world.x, z: world.z)
    }

    private func isWalkPad(_ world: SIMD3<Float>) -> Bool {
        CityMap.walkAreas.contains {
            $0.contains(SIMD2<Float>(world.x, world.z), radius: 0)
        }
    }

    private func pack(_ ix: Int, _ iz: Int) -> Int {
        ix * 1000 + iz
    }

    private func rebuildGlowCache() {
        glowWindows.removeAll(keepingCapacity: true)
        glowLamps.removeAll(keepingCapacity: true)
        glowNeon.removeAll(keepingCapacity: true)
        walkGlow(root)
        glowCacheDirty = false
    }

    private func walkGlow(_ entity: Entity) {
        if let model = entity as? ModelEntity {
            let name = model.name
            if name == "litWindow" || name.hasPrefix("venueWindow_") {
                glowWindows.append(model)
            } else if name == "StreetLampHeads" || name == "floodHead" {
                glowLamps.append(model)
            } else if name.hasPrefix("venueSign_")
                        || name.hasPrefix("venueCounterGlow_")
                        || name == "arenaMarquee"
                        || name == "districtSign" {
                glowNeon.append(model)
            } else if name == "hazeBand" {
                hazeBand = model
            }
        }
        for child in entity.children {
            walkGlow(child)
        }
    }

    private func paintGlow(_ entities: [ModelEntity],
                           glow: Float,
                           day: SIMD3<Float>,
                           night: SIMD3<Float>,
                           peak: Float) {
        let colour = day + (night - day) * glow
        let ui = UIColor(
            red: CGFloat(colour.x),
            green: CGFloat(colour.y),
            blue: CGFloat(colour.z),
            alpha: 1)
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: ui)
        material.roughness = .init(floatLiteral: 0.32)
        material.metallic = .init(floatLiteral: 0)
        if glow > 0.04 {
            material.emissiveColor = .init(color: ui)
            material.emissiveIntensity = Float(VelvetPackStore.number("stream.glowEmissiveBase", 0.12)) + glow * peak
        }
        for entity in entities {
            entity.model?.materials = [material]
        }
    }

    private func paintHaze(_ sample: CityAtmosphereSample) {
        guard let hazeBand else { return }
        var material = UnlitMaterial(
            color: UIColor(
                red: CGFloat(sample.hazeColor.x),
                green: CGFloat(sample.hazeColor.y),
                blue: CGFloat(sample.hazeColor.z),
                alpha: 1))
        let fog = Self.districtFogDensity
            ?? sample.hazeOpacity * Float(VelvetPackStore.number("weather.fogDensity", 1))
        material.blending = .transparent(
            opacity: .init(floatLiteral: fog))
        material.opacityThreshold = 0
        material.faceCulling = .none
        material.readsDepth = true
        material.writesDepth = false
        hazeBand.model?.materials = [material]
    }
}
