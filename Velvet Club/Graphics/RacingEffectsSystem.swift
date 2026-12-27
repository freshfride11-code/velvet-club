//
//  RacingEffectsSystem.swift
//  Velvet Club
//
//  Coordinates runtime scene and vehicle visual effects for techniques:
//    #1  Photoscanned / high-detail licensed trees, rocks, and hero aero kit
//    #6  Vehicle contact shadows (paired with tighter sun shadow tracking)
//    #7  Interactive water wake origin/age and splash droplets
//    #8  Lit 3D volumetric smoke puff pool (tire smoke + exhaust wisps)
//    #9  Exhaust flame cones and animated heat shimmer quads
//    #10 Sun-aligned 3D god ray light shafts
//    #11 Wheel-hub motion blur discs at speed (car chassis remains sharp)
//

import Foundation
import RealityKit
import UIKit
import simd

@MainActor
final class RacingEffectsSystem {

    let root = Entity()

    // #1 Scenic props (licensed assets + drop-in scan-*.usdz support)
    private let scenicRoot = Entity()
    private var scenicLoaded = false
    private var scenicLoading = false
    private var loadGeneration = 0

    // #8 Volumetric smoke pool
    private struct SmokePuff {
        let entity: ModelEntity
        var active = false
        var age: Float = 0
        var maxAge: Float = 1.0
        var velocity = SIMD3<Float>.zero
        var baseScale: Float = 0.25
    }
    private let smokeRoot = Entity()
    private var smokePool: [SmokePuff] = []
    private var smokeSpawnAccum: Float = 0
    private var nextSmokeIndex = 0
    private var lastSmokeMatRefresh: Float = 0

    // #7 Interactive water wake + splash droplet pool
    private struct SplashDrop {
        let entity: ModelEntity
        var active = false
        var age: Float = 0
        var velocity = SIMD3<Float>.zero
    }
    private let splashRoot = Entity()
    private var splashPool: [SplashDrop] = []
    private var nextSplashIndex = 0
    private(set) var wakeOrigin = SIMD2<Float>(0, 128)
    private(set) var wakeAge: Float = 99
    private(set) var wakeStrength: Float = 0
    private var splashAccum: Float = 0

    // #10 God rays
    private let godRayRoot = Entity()
    private var godRayPlanes: [ModelEntity] = []
    private var lastGodRayOpacity: Float = -1

    // Car-attached FX handles (rebuilt cleanly when owned car reloads)
    private weak var boundOwnedCar: Entity?
    private var heroAeroGroup: Entity?
    private var ownedShadowPlate: Entity?
    private var exhaustFxGroup: Entity?
    private var shimmerPlanes: [ModelEntity] = []
    private var flameCones: [ModelEntity] = []
    private var wheelBlurDiscs: [ModelEntity] = []
    private var showroomShadows: [ObjectIdentifier: Entity] = [:]

    private var lastConfig = GraphicsQualityStore.current
    private var elapsed: Float = 0
    private var cachedSmokeMaterial: RealityKit.Material?
    private var cachedShimmerMaterial: RealityKit.Material?
    private var cachedGodRayMaterial: RealityKit.Material?
    private var lastShimmerUpdate: Float = -1
    private var lastFlameActive = false
    private var lastShimmerThrottle: Float = -1

    init() {
        root.name = "racingEffectsSystem"
        scenicRoot.name = "scenicPhotoscans"
        smokeRoot.name = "volumetricSmokePool"
        splashRoot.name = "waterSplashPool"
        godRayRoot.name = "godRayShafts"
        root.addChild(scenicRoot)
        root.addChild(smokeRoot)
        root.addChild(splashRoot)
        root.addChild(godRayRoot)
        root.isEnabled = false
        buildPools()
    }

    func attach(to sceneRoot: Entity) {
        if root.parent == nil {
            sceneRoot.addChild(root)
        }
    }

    func unload() {
        loadGeneration += 1
        scenicLoading = false
        scenicLoaded = false
        for child in Array(scenicRoot.children) {
            child.removeFromParent()
        }
        for i in smokePool.indices {
            smokePool[i].active = false
            smokePool[i].entity.isEnabled = false
        }
        for i in splashPool.indices {
            splashPool[i].active = false
            splashPool[i].entity.isEnabled = false
        }
        boundOwnedCar = nil
        heroAeroGroup = nil
        ownedShadowPlate = nil
        exhaustFxGroup = nil
        shimmerPlanes = []
        flameCones = []
        wheelBlurDiscs = []
        showroomShadows.removeAll()
        cachedShimmerMaterial = nil
        lastShimmerUpdate = -1
        lastFlameActive = false
        lastShimmerThrottle = -1
        root.isEnabled = false
    }

    func applyConfig(_ config: GraphicsQualityConfig) {
        lastConfig = config
        scenicRoot.isEnabled = config.photoscannedAssets
        smokeRoot.isEnabled = config.volumetricSmoke
        splashRoot.isEnabled = config.waterRipples
        godRayRoot.isEnabled = config.godRays
        heroAeroGroup?.isEnabled = config.photoscannedAssets
        ownedShadowPlate?.isEnabled = config.cascadedShadows
        for shadow in showroomShadows.values {
            shadow.isEnabled = config.cascadedShadows
        }
        exhaustFxGroup?.isEnabled = config.heatHazeShimmer
        if !config.motionBlurApprox {
            for disc in wheelBlurDiscs {
                disc.isEnabled = false
            }
        }
    }

    // MARK: - Pools (#7 splashes, #8 smoke, #10 god rays)

    private func buildPools() {
        // #8 Reusable 3D smoke puff pool (18 puffs)
        let smokeMesh = MeshResource.generateSphere(radius: 0.45)
        let initialSmokeMat = WorldSurfaceShaders.makeSmokeMaterial(
            sunDirection: SIMD3<Float>(0.5, 0.6, 0.6),
            opacity: 0.45
        )
        cachedSmokeMaterial = initialSmokeMat
        for idx in 0..<18 {
            let entity = ModelEntity(mesh: smokeMesh, materials: [initialSmokeMat])
            entity.name = "smokePuff_\(idx)"
            entity.isEnabled = false
            smokeRoot.addChild(entity)
            smokePool.append(SmokePuff(entity: entity))
        }

        // #7 Reusable water splash droplet pool (10 drops)
        let dropMesh = MeshResource.generateSphere(radius: 0.14)
        var dropMat = PhysicallyBasedMaterial()
        dropMat.baseColor = .init(tint: UIColor(red: 0.78, green: 0.94, blue: 1.0, alpha: 0.85))
        dropMat.roughness = .init(scale: 0.12, texture: nil)
        dropMat.blending = .transparent(opacity: .init(scale: 0.72, texture: nil))
        for idx in 0..<10 {
            let drop = ModelEntity(mesh: dropMesh, materials: [dropMat])
            drop.name = "waterSplash_\(idx)"
            drop.isEnabled = false
            splashRoot.addChild(drop)
            splashPool.append(SplashDrop(entity: drop))
        }

        // #10 6 sun-aligned 3D light shaft quads
        let rayMesh = MeshResource.generatePlane(width: 9.0, depth: 34.0)
        let initialRayMat = WorldSurfaceShaders.makeGodRayMaterial(
            color: SIMD3<Float>(1.0, 0.80, 0.48),
            opacity: 0.11
        )
        cachedGodRayMaterial = initialRayMat
        for idx in 0..<6 {
            let shaft = ModelEntity(mesh: rayMesh, materials: [initialRayMat])
            shaft.name = "godRayShaft_\(idx)"
            shaft.position = SIMD3<Float>(Float(idx - 2) * 14.0, 15.0, Float((idx % 3) - 1) * 12.0)
            shaft.isEnabled = false
            godRayRoot.addChild(shaft)
            godRayPlanes.append(shaft)
        }
    }

    // MARK: - #1 Licensed Scenery & Drop-in Photoscanned Assets

    /// Spawns high-detail trees and rocks safely off all road lanes.
    /// Automatically prefers user-supplied CC0 scans named:
    ///   scan-tree-01.usdz, scan-rock-01.usdz
    /// before falling back to existing licensed assets in Assets3D/.
    func loadScenicProps(shouldContinue: @escaping @MainActor () -> Bool) {
        guard !scenicLoaded, !scenicLoading else { return }
        scenicLoading = true
        let generation = loadGeneration

        Task { @MainActor in
            defer { scenicLoading = false }
            // Placed strictly inside parks, medians, and coastal beach margins
            let placements: [(candidates: [String], pos: SIMD3<Float>, scale: Float, yaw: Float, label: String)] = [
                (["scan-rock-01", "park-boulder-garden"], SIMD3<Float>(-28, 0, 56), 1.35, 0.4, "rockWest"),
                (["scan-rock-01", "park-boulder-garden"], SIMD3<Float>(48, 0, 58), 1.15, 1.8, "rockEast"),
                (["scan-rock-01", "park-boulder-garden"], SIMD3<Float>(-82, 0, -48), 1.25, 2.7, "rockNorth"),
                (["scan-tree-01", "park-palm-queen", "city-palm-tall"], SIMD3<Float>(-22, 0, 34), 1.10, 0.3, "heroTreeW"),
                (["scan-tree-01", "park-palm-coconut-lean", "city-palm-tall"], SIMD3<Float>(38, 0, 34), 1.05, 1.4, "heroTreeE"),
                (["scan-tree-01", "park-tree-oak-live", "city-tree-street"], SIMD3<Float>(-36, 0, -34), 1.12, 2.2, "heroOakN")
            ]

            for item in placements {
                guard generation == loadGeneration, shouldContinue() else { return }
                var loaded: Entity?
                for name in item.candidates {
                    if let clone = await AssetLoader.loadRigidClone(named: name) {
                        loaded = clone
                        break
                    }
                }
                guard generation == loadGeneration, shouldContinue() else { return }
                let node: Entity
                if let loaded {
                    let bounds = loaded.visualBounds(relativeTo: nil)
                    if bounds.min.y.isFinite {
                        loaded.position.y -= bounds.min.y
                    }
                    node = loaded
                } else {
                    node = Self.makeProceduralRockCluster()
                }
                node.name = "scenic_\(item.label)"
                node.position = item.pos
                node.scale = SIMD3<Float>(repeating: item.scale)
                node.orientation = simd_quatf(angle: item.yaw, axis: SIMD3<Float>(0, 1, 0))
                scenicRoot.addChild(node)
                try? await Task.sleep(nanoseconds: 90_000_000)
            }
            scenicLoaded = true
            scenicRoot.isEnabled = lastConfig.photoscannedAssets
        }
    }

    private static func makeProceduralRockCluster() -> Entity {
        let group = Entity()
        var rockMat = PhysicallyBasedMaterial()
        rockMat.baseColor = .init(tint: UIColor(red: 0.48, green: 0.46, blue: 0.43, alpha: 1))
        rockMat.roughness = .init(floatLiteral: 0.88)
        let offsets: [(SIMD3<Float>, SIMD3<Float>)] = [
            (SIMD3<Float>(0, 0.42, 0), SIMD3<Float>(1.15, 0.56, 0.92)),
            (SIMD3<Float>(0.85, 0.28, 0.35), SIMD3<Float>(0.68, 0.42, 0.62)),
            (SIMD3<Float>(-0.72, 0.24, -0.25), SIMD3<Float>(0.60, 0.36, 0.55))
        ]
        for (pos, scl) in offsets {
            let rock = ModelEntity(mesh: .generateSphere(radius: 0.8), materials: [rockMat])
            rock.position = pos
            rock.scale = scl
            group.addChild(rock)
        }
        return group
    }

    // MARK: - Vehicle Attachments (#1 aero, #6 contact shadows, #9 exhaust shimmer, #11 wheel blur)

    func syncVehicleAttachments(
        playerCar: PlayerCarSystem,
        config: GraphicsQualityConfig
    ) {
        lastConfig = config

        // Showroom contact shadows (#6)
        for showroom in playerCar.showroomCarEntities {
            let key = ObjectIdentifier(showroom)
            if showroomShadows[key] == nil {
                let plate = makeContactShadowPlate(length: 4.9, width: 2.15)
                plate.name = "showroomContactShadow"
                showroom.addChild(plate)
                showroomShadows[key] = plate
            }
            showroomShadows[key]?.isEnabled = config.cascadedShadows
        }

        // Owned car attachments
        guard let owned = playerCar.ownedCarEntity,
              let kind = playerCar.activeKind else {
            boundOwnedCar = nil
            heroAeroGroup = nil
            ownedShadowPlate = nil
            exhaustFxGroup = nil
            shimmerPlanes = []
            flameCones = []
            wheelBlurDiscs = []
            cachedShimmerMaterial = nil
            lastShimmerUpdate = -1
            lastFlameActive = false
            lastShimmerThrottle = -1
            return
        }

        if boundOwnedCar !== owned {
            boundOwnedCar = owned
            attachOwnedDetails(to: owned, kind: kind, wheelEntities: playerCar.wheelEntities)
        }
        heroAeroGroup?.isEnabled = config.photoscannedAssets
        ownedShadowPlate?.isEnabled = config.cascadedShadows
        exhaustFxGroup?.isEnabled = config.heatHazeShimmer
    }

    private func attachOwnedDetails(
        to owned: Entity,
        kind: PlayerCarKind,
        wheelEntities: [Entity]
    ) {
        let halfL = kind.length * 0.5
        let halfW = kind.width * 0.5

        // #1 Hero car aero details (carbon front splitter, rear diffuser, dual titanium exhaust tips)
        let aero = Entity()
        aero.name = "heroAeroKit"
        var carbon = PhysicallyBasedMaterial()
        carbon.baseColor = .init(tint: UIColor(red: 0.09, green: 0.09, blue: 0.11, alpha: 1))
        carbon.roughness = .init(scale: 0.28, texture: nil)
        carbon.metallic = .init(scale: 0.35, texture: nil)

        var titanium = PhysicallyBasedMaterial()
        titanium.baseColor = .init(tint: UIColor(red: 0.72, green: 0.74, blue: 0.78, alpha: 1))
        titanium.roughness = .init(scale: 0.20, texture: nil)
        titanium.metallic = .init(scale: 0.92, texture: nil)

        let splitter = ModelEntity(
            mesh: .generateBox(size: SIMD3<Float>(0.26, 0.05, kind.width * 0.94)),
            materials: [carbon]
        )
        splitter.position = SIMD3<Float>(halfL + 0.04, 0.16, 0)
        aero.addChild(splitter)

        let diffuser = ModelEntity(
            mesh: .generateBox(size: SIMD3<Float>(0.24, 0.09, kind.width * 0.88)),
            materials: [carbon]
        )
        diffuser.position = SIMD3<Float>(-halfL - 0.02, 0.19, 0)
        aero.addChild(diffuser)

        for side in [-0.42, 0.42] as [Float] {
            let tip = ModelEntity(
                mesh: .generateCylinder(height: 0.22, radius: 0.055),
                materials: [titanium]
            )
            tip.position = SIMD3<Float>(-halfL - 0.10, 0.24, side)
            tip.orientation = simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(0, 0, 1))
            aero.addChild(tip)
        }
        owned.addChild(aero)
        heroAeroGroup = aero

        // #6 Owned car contact shadow plate
        let shadow = makeContactShadowPlate(length: kind.length * 1.06, width: kind.width * 1.12)
        shadow.name = "ownedContactShadow"
        owned.addChild(shadow)
        ownedShadowPlate = shadow

        // #9 Dual exhaust heat shimmer quads & flame cones
        let exhaust = Entity()
        exhaust.name = "exhaustHeatShimmer"
        shimmerPlanes = []
        flameCones = []
        let shimmerMesh = MeshResource.generatePlane(width: 0.44, depth: 0.72)
        let shimmerMat = WorldSurfaceShaders.makeHeatShimmerMaterial(
            throttle: 0.2, flamePop: 0.0, speedNorm: 0.0, alphaScale: 0.65
        )
        cachedShimmerMaterial = shimmerMat
        lastShimmerUpdate = -1
        lastFlameActive = false
        lastShimmerThrottle = -1
        let flameMesh = MeshResource.generateCylinder(height: 0.34, radius: 0.045)
        for side in [-0.42, 0.42] as [Float] {
            let shimmer = ModelEntity(mesh: shimmerMesh, materials: [shimmerMat])
            shimmer.position = SIMD3<Float>(-halfL - 0.50, 0.30, side)
            shimmer.orientation = simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(0, 1, 0))
            exhaust.addChild(shimmer)
            shimmerPlanes.append(shimmer)

            let flame = ModelEntity(mesh: flameMesh, materials: [shimmerMat])
            flame.position = SIMD3<Float>(-halfL - 0.30, 0.24, side)
            flame.orientation = simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(0, 0, 1))
            flame.isEnabled = false
            exhaust.addChild(flame)
            flameCones.append(flame)
        }
        owned.addChild(exhaust)
        exhaustFxGroup = exhaust

        // #11 Wheel hub motion blur discs
        wheelBlurDiscs = []
        var blurMat = UnlitMaterial(color: UIColor(white: 0.78, alpha: 0.28))
        blurMat.blending = .transparent(opacity: .init(scale: 0.28, texture: nil))
        blurMat.faceCulling = .none
        blurMat.readsDepth = true
        blurMat.writesDepth = false
        let blurMesh = MeshResource.generateCylinder(height: 0.02, radius: max(kind.wheelRadius * 0.88, 0.26))
        for wheel in wheelEntities {
            let disc = ModelEntity(mesh: blurMesh, materials: [blurMat])
            disc.name = "wheelBlurDisc"
            disc.orientation = simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(1, 0, 0))
            let outward: Float = wheel.name.hasSuffix("FR") || wheel.name.hasSuffix("RR") ? 0.14 : -0.14
            disc.position = SIMD3<Float>(0, 0, outward)
            disc.isEnabled = false
            wheel.addChild(disc)
            wheelBlurDiscs.append(disc)
        }
        _ = halfW
    }

    private func makeContactShadowPlate(length: Float, width: Float) -> Entity {
        var shadowMat = UnlitMaterial(color: UIColor(red: 0.01, green: 0.01, blue: 0.02, alpha: 0.50))
        shadowMat.blending = .transparent(opacity: .init(scale: 0.50, texture: nil))
        shadowMat.readsDepth = true
        shadowMat.writesDepth = false
        let plate = ModelEntity(
            mesh: .generatePlane(width: max(length, 1.0), depth: max(width, 0.8)),
            materials: [shadowMat]
        )
        plate.position = SIMD3<Float>(0, 0.022, 0)
        return plate
    }

    // MARK: - Per-frame update

    func update(
        dt: Float,
        venue: Venue,
        playerPosition: SIMD3<Float>,
        isDriving: Bool,
        playerCar: PlayerCarSystem,
        throttle: Float,
        brake: Float,
        sunDirection: SIMD3<Float>,
        daylight: Float,
        goldenHour: Float,
        config: GraphicsQualityConfig
    ) {
        let outdoor = venue == .street || venue == .rooftop
        root.isEnabled = outdoor
        guard outdoor else { return }

        let safeDt = min(max(dt, 0), 0.1)
        elapsed += safeDt
        lastConfig = config

        syncVehicleAttachments(playerCar: playerCar, config: config)

        let speedAbs = abs(playerCar.speed)
        let speedNorm = min(speedAbs / 24.0, 1.0)
        let focusPos = isDriving ? playerCar.position : playerPosition

        // #7 Interactive water wake & splashes near canal/ocean
        updateWaterWake(dt: safeDt, focusPos: focusPos, speedAbs: speedAbs, enabled: config.waterRipples)

        // #8 Lit 3D volumetric smoke pool (tire smoke + exhaust wisps)
        updateSmokePool(
            dt: safeDt,
            isDriving: isDriving,
            playerCar: playerCar,
            throttle: throttle,
            brake: brake,
            speedAbs: speedAbs,
            sunDirection: sunDirection,
            enabled: config.volumetricSmoke
        )

        // #9 Exhaust flame cones & heat shimmer quads
        updateExhaustShimmer(
            throttle: throttle,
            brake: brake,
            speedNorm: speedNorm,
            isDriving: isDriving,
            enabled: config.heatHazeShimmer
        )

        // #10 3D god rays
        updateGodRays(
            focusPos: focusPos,
            sunDirection: sunDirection,
            daylight: daylight,
            goldenHour: goldenHour,
            enabled: config.godRays
        )

        // #11 Wheel spin blur discs (active above ~22 km/h)
        let showBlur = config.motionBlurApprox && isDriving && (speedAbs * 3.6) > 22.0
        for disc in wheelBlurDiscs {
            disc.isEnabled = showBlur
        }
    }

    private func updateWaterWake(dt: Float, focusPos: SIMD3<Float>, speedAbs: Float, enabled: Bool) {
        guard enabled else {
            wakeStrength = 0
            for i in splashPool.indices {
                splashPool[i].active = false
                splashPool[i].entity.isEnabled = false
            }
            return
        }

        wakeAge += dt
        let nearCanal = abs(focusPos.z - 128) < 18
        let nearOcean = focusPos.z > 168
        if nearCanal || nearOcean {
            if wakeAge > 0.35 && speedAbs > 1.2 {
                wakeOrigin = SIMD2<Float>(focusPos.x, focusPos.z)
                wakeAge = 0
                wakeStrength = min(0.45 + speedAbs * 0.04, 1.0)
            }
            splashAccum += dt
            if speedAbs > 2.0 && splashAccum > 0.14 {
                splashAccum = 0
                spawnSplash(at: focusPos, speedAbs: speedAbs)
            }
        } else if wakeAge > 6.0 {
            wakeStrength = 0
        }

        for i in splashPool.indices where splashPool[i].active {
            splashPool[i].age += dt
            if splashPool[i].age > 0.65 {
                splashPool[i].active = false
                splashPool[i].entity.isEnabled = false
                continue
            }
            splashPool[i].velocity.y -= 9.5 * dt
            splashPool[i].entity.position = splashPool[i].entity.position + splashPool[i].velocity * dt
            let scale = max(0.05, 1.0 - splashPool[i].age / 0.65)
            splashPool[i].entity.scale = SIMD3<Float>(repeating: scale)
        }
    }

    private func spawnSplash(at pos: SIMD3<Float>, speedAbs: Float) {
        let idx = nextSplashIndex
        nextSplashIndex = (nextSplashIndex + 1) % splashPool.count
        splashPool[idx].active = true
        splashPool[idx].age = 0
        splashPool[idx].entity.position = SIMD3<Float>(
            pos.x + Float.random(in: -0.9...0.9),
            0.12,
            pos.z + Float.random(in: -0.9...0.9)
        )
        splashPool[idx].velocity = SIMD3<Float>(
            Float.random(in: -1.8...1.8),
            min(2.2 + speedAbs * 0.18, 4.6),
            Float.random(in: -1.8...1.8)
        )
        splashPool[idx].entity.scale = SIMD3<Float>(repeating: 1.0)
        splashPool[idx].entity.isEnabled = true
    }

    private func updateSmokePool(
        dt: Float,
        isDriving: Bool,
        playerCar: PlayerCarSystem,
        throttle: Float,
        brake: Float,
        speedAbs: Float,
        sunDirection: SIMD3<Float>,
        enabled: Bool
    ) {
        guard enabled else {
            for i in smokePool.indices {
                smokePool[i].active = false
                smokePool[i].entity.isEnabled = false
            }
            return
        }

        let drifting = isDriving && (
            (brake > 0.4 && speedAbs > 4.0)
            || (throttle > 0.5 && abs(playerCar.steeringAngle) > 0.24 && speedAbs > 5.0)
            || (throttle > 0.7 && speedAbs < 8.0)
        )
        let interval: Float = drifting ? 0.08 : 0.34
        smokeSpawnAccum += dt
        if isDriving && smokeSpawnAccum >= interval {
            smokeSpawnAccum = 0
            let rear = playerCar.position - playerCar.forward * 2.1
            let sideOffset = Float(nextSmokeIndex % 2 == 0 ? 0.65 : -0.65)
            let spawnPos = rear + playerCar.right * sideOffset + SIMD3<Float>(0, 0.24, 0)
            spawnSmoke(at: spawnPos, scale: drifting ? 0.58 : 0.28, maxAge: drifting ? 1.15 : 0.75)
        }

        if elapsed - lastSmokeMatRefresh > 0.45 {
            lastSmokeMatRefresh = elapsed
            let dir = simd_length(sunDirection) > 0.001
                ? simd_normalize(sunDirection)
                : SIMD3<Float>(0.45, 0.65, 0.60)
            let updatedMat: RealityKit.Material
            if var custom = cachedSmokeMaterial as? CustomMaterial {
                custom.custom.value = SIMD4<Float>(dir.x, dir.y, dir.z, 0.46)
                cachedSmokeMaterial = custom
                updatedMat = custom
            } else {
                let refreshed = WorldSurfaceShaders.makeSmokeMaterial(
                    sunDirection: dir,
                    opacity: 0.46
                )
                cachedSmokeMaterial = refreshed
                updatedMat = refreshed
            }
            for i in smokePool.indices where smokePool[i].active {
                smokePool[i].entity.model?.materials = [updatedMat]
            }
        }

        for i in smokePool.indices where smokePool[i].active {
            smokePool[i].age += dt
            if smokePool[i].age >= smokePool[i].maxAge {
                smokePool[i].active = false
                smokePool[i].entity.isEnabled = false
                continue
            }
            let t = smokePool[i].age / smokePool[i].maxAge
            smokePool[i].entity.position = smokePool[i].entity.position + smokePool[i].velocity * dt
            let grow = smokePool[i].baseScale * (1.0 + t * 2.1)
            smokePool[i].entity.scale = SIMD3<Float>(repeating: grow)
        }
    }

    private func spawnSmoke(at pos: SIMD3<Float>, scale: Float, maxAge: Float) {
        let idx = nextSmokeIndex
        nextSmokeIndex = (nextSmokeIndex + 1) % smokePool.count
        smokePool[idx].active = true
        smokePool[idx].age = 0
        smokePool[idx].maxAge = maxAge
        smokePool[idx].baseScale = scale
        smokePool[idx].velocity = SIMD3<Float>(
            Float.random(in: -0.45...0.45),
            Float.random(in: 0.65...1.25),
            Float.random(in: -0.45...0.45)
        )
        smokePool[idx].entity.position = pos
        smokePool[idx].entity.scale = SIMD3<Float>(repeating: scale)
        smokePool[idx].entity.isEnabled = true
    }

    private func updateExhaustShimmer(
        throttle: Float,
        brake: Float,
        speedNorm: Float,
        isDriving: Bool,
        enabled: Bool
    ) {
        guard enabled, let exhaust = exhaustFxGroup else {
            exhaustFxGroup?.isEnabled = false
            return
        }
        exhaust.isEnabled = true
        let flameActive = isDriving && (throttle > 0.62 || (brake > 0.5 && speedNorm > 0.35))
        let pulse: Float = flameActive ? (0.65 + 0.35 * sin(elapsed * 32.0)) : 0.0
        let effectiveThrottle = isDriving ? max(throttle, 0.25) : 0.12
        let alphaScale: Float = isDriving ? 0.85 : 0.42

        let stateChanged = flameActive != lastFlameActive
            || abs(effectiveThrottle - lastShimmerThrottle) > 0.05
        let intervalElapsed = lastShimmerUpdate < 0 || (elapsed - lastShimmerUpdate) >= 0.066

        if stateChanged || (intervalElapsed && (flameActive || isDriving)) {
            lastShimmerUpdate = elapsed
            lastFlameActive = flameActive
            lastShimmerThrottle = effectiveThrottle

            let updatedMat: RealityKit.Material
            if var custom = cachedShimmerMaterial as? CustomMaterial {
                custom.custom.value = SIMD4<Float>(effectiveThrottle, pulse, speedNorm, alphaScale)
                cachedShimmerMaterial = custom
                updatedMat = custom
            } else {
                let created = WorldSurfaceShaders.makeHeatShimmerMaterial(
                    throttle: effectiveThrottle,
                    flamePop: pulse,
                    speedNorm: speedNorm,
                    alphaScale: alphaScale
                )
                cachedShimmerMaterial = created
                updatedMat = created
            }
            for shimmer in shimmerPlanes {
                shimmer.model?.materials = [updatedMat]
            }
            if flameActive {
                for cone in flameCones {
                    cone.model?.materials = [updatedMat]
                }
            }
        }

        let stretch = 1.0 + (isDriving ? throttle * 0.45 : 0.0)
        for shimmer in shimmerPlanes {
            shimmer.scale = SIMD3<Float>(1.0, 1.0, stretch)
        }
        for cone in flameCones {
            cone.isEnabled = flameActive
            if flameActive {
                let len = 0.75 + pulse * 0.65
                cone.scale = SIMD3<Float>(1.0, len, 1.0)
            }
        }
    }

    private func updateGodRays(
        focusPos: SIMD3<Float>,
        sunDirection: SIMD3<Float>,
        daylight: Float,
        goldenHour: Float,
        enabled: Bool
    ) {
        let sunUp = sunDirection.y
        let visible = enabled && daylight > 0.22 && sunUp > 0.06
        godRayRoot.isEnabled = visible
        guard visible else { return }

        godRayRoot.position = SIMD3<Float>(focusPos.x, 0, focusPos.z)
        let dir = simd_length(sunDirection) > 0.001
            ? simd_normalize(sunDirection)
            : SIMD3<Float>(0.5, 0.5, 0.5)
        let beamOpacity = min(max(0.055 + goldenHour * 0.095, 0.04), 0.16)
        let beamColor = goldenHour > 0.3
            ? SIMD3<Float>(1.0, 0.76, 0.42)
            : SIMD3<Float>(1.0, 0.94, 0.80)

        if abs(beamOpacity - lastGodRayOpacity) > 0.015 {
            lastGodRayOpacity = beamOpacity
            let updatedMat: RealityKit.Material
            if var custom = cachedGodRayMaterial as? CustomMaterial {
                custom.custom.value = SIMD4<Float>(beamColor.x, beamColor.y, beamColor.z, beamOpacity)
                cachedGodRayMaterial = custom
                updatedMat = custom
            } else {
                let created = WorldSurfaceShaders.makeGodRayMaterial(color: beamColor, opacity: beamOpacity)
                cachedGodRayMaterial = created
                updatedMat = created
            }
            for shaft in godRayPlanes {
                shaft.model?.materials = [updatedMat]
            }
        }

        let tiltAngle = atan2(sqrt(dir.x * dir.x + dir.z * dir.z), max(dir.y, 0.12))
        let yaw = atan2(dir.x, dir.z)
        let rot = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
            * simd_quatf(angle: tiltAngle, axis: SIMD3<Float>(1, 0, 0))
        for (idx, shaft) in godRayPlanes.enumerated() {
            shaft.isEnabled = true
            shaft.orientation = rot
            let drift = sin(elapsed * 0.15 + Float(idx)) * 1.4
            shaft.position = SIMD3<Float>(
                Float(idx - 2) * 16.0 + dir.x * 24.0 + drift,
                14.0,
                Float((idx % 3) - 1) * 14.0 + dir.z * 24.0
            )
        }
    }
}
