//
//  StreetCrowdSystem.swift
//  Velvet Club
//
//  RAM-safe ambient pedestrian pool that populates whichever Miami
//  district the player is currently exploring (Downtown / Velvet Strip,
//  Bayfront Park, Brickell, MacArthur & Venetian Causeway walkways,
//  Watson & Star Islands, South Beach Ocean Drive / Lummus Park /
//  Collins Ave / Atlantic Beachfront, and Wynwood Walls).
//
//  Reuses the four already-resident npc-f1/f2/m1/m2 walk and idle
//  prototypes via AssetLoader.loadRigClone so zero extra USDZ files
//  are parsed. Pool size follows DeviceProfile.budget so iPhone
//  stays smooth and crash-free across the full 3.6 km x 2.6 km city.
//

import Foundation
import RealityKit
import simd

@MainActor
final class StreetCrowdSystem {

    struct WalkCorridor: Sendable {
        let name: String
        let startX: Float
        let startZ: Float
        let endX: Float
        let endZ: Float
        let lateralHalfWidth: Float
        let allowJogger: Bool

        var length: Float {
            hypot(endX - startX, endZ - startZ)
        }

        func point(t: Float, lateral: Float) -> SIMD2<Float> {
            let clamped = min(max(t, 0), 1)
            let dx = endX - startX
            let dz = endZ - startZ
            let len = max(hypot(dx, dz), 0.001)
            let nx = -dz / len
            let nz = dx / len
            return SIMD2<Float>(
                startX + dx * clamped + nx * lateral,
                startZ + dz * clamped + nz * lateral)
        }

        func nearestT(to pos: SIMD3<Float>) -> (t: Float, distance: Float) {
            let dx = endX - startX
            let dz = endZ - startZ
            let lenSq = dx * dx + dz * dz
            guard lenSq > 0.01 else {
                return (0.5, hypot(pos.x - startX, pos.z - startZ))
            }
            let raw = ((pos.x - startX) * dx + (pos.z - startZ) * dz) / lenSq
            let t = min(max(raw, 0.05), 0.95)
            let px = startX + dx * t
            let pz = startZ + dz * t
            return (t, hypot(pos.x - px, pos.z - pz))
        }
    }

    private struct AmbientWalker {
        let root: Entity
        let walkHolder: Entity
        let walkEntity: Entity
        var idleHolder: Entity?
        var idleEntity: Entity?
        var showingWalk: Bool
        var corridorIndex: Int
        var t: Float
        var direction: Float
        var speed: Float
        var lateralOffset: Float
        var pauseRemaining: Float
        var position: SIMD3<Float>
        var yaw: Float
        var placed: Bool
    }

    /// Verified zero-overlap Miami sidewalks, boardwalks, parks,
    /// beachfront paths, and elevated bridge walkways.
    static let corridors: [WalkCorridor] = [
        // Downtown / Velvet Club Strip / Biscayne Baywalk
        WalkCorridor(name: "Downtown Velvet East", startX: 74, startZ: -1.5, endX: 206, endZ: -1.5, lateralHalfWidth: 0.75, allowJogger: false),
        WalkCorridor(name: "Downtown South Sidewalk", startX: -115, startZ: 19.6, endX: 46, endZ: 19.6, lateralHalfWidth: 0.75, allowJogger: false),
        WalkCorridor(name: "Downtown Biscayne North", startX: 70.5, startZ: -190, endX: 70.5, endZ: -18, lateralHalfWidth: 0.55, allowJogger: false),
        WalkCorridor(name: "Bayfront Park Walk", startX: 112, startZ: 138, endX: 210, endZ: 138, lateralHalfWidth: 1.4, allowJogger: true),
        WalkCorridor(name: "Bayfront Amphitheater", startX: 156, startZ: 66, endX: 156, endZ: 186, lateralHalfWidth: 1.2, allowJogger: true),
        WalkCorridor(name: "Biscayne Baywalk North", startX: 242.5, startZ: -180, endX: 242.5, endZ: -18, lateralHalfWidth: 1.0, allowJogger: true),
        WalkCorridor(name: "Biscayne Baywalk South", startX: 242.5, startZ: 32, endX: 242.5, endZ: 208, lateralHalfWidth: 1.0, allowJogger: true),
        WalkCorridor(name: "Velvet Arena Plaza", startX: 112, startZ: -245, endX: 205, endZ: -245, lateralHalfWidth: 1.1, allowJogger: false),

        // Brickell Financial District
        WalkCorridor(name: "Brickell Ave East North", startX: -129.5, startZ: 360, endX: -129.5, endZ: 470, lateralHalfWidth: 0.65, allowJogger: false),
        WalkCorridor(name: "Brickell Ave West Mid", startX: -150.5, startZ: 510, endX: -150.5, endZ: 720, lateralHalfWidth: 0.65, allowJogger: false),
        WalkCorridor(name: "Brickell Ave East Mid", startX: -129.5, startZ: 510, endX: -129.5, endZ: 720, lateralHalfWidth: 0.65, allowJogger: false),
        WalkCorridor(name: "Brickell Ave East South", startX: -129.5, startZ: 770, endX: -129.5, endZ: 980, lateralHalfWidth: 0.65, allowJogger: false),
        WalkCorridor(name: "Brickell SE 7th St", startX: -280, startZ: 476.5, endX: -155, endZ: 476.5, lateralHalfWidth: 0.65, allowJogger: false),
        WalkCorridor(name: "Brickell SE 10th St", startX: -280, startZ: 736.5, endX: -155, endZ: 736.5, lateralHalfWidth: 0.65, allowJogger: false),
        WalkCorridor(name: "Brickell Baywalk", startX: 242.5, startZ: 360, endX: 242.5, endZ: 720, lateralHalfWidth: 1.0, allowJogger: true),

        // MacArthur I-395 & Venetian Causeway Elevated Bridge Walkways
        WalkCorridor(name: "MacArthur West Bridge Walk", startX: 260, startZ: 2.0, endX: 465, endZ: 2.0, lateralHalfWidth: 0.65, allowJogger: true),
        WalkCorridor(name: "MacArthur Mid Bridge Walk", startX: 735, startZ: 19.0, endX: 905, endZ: 19.0, lateralHalfWidth: 0.65, allowJogger: true),
        WalkCorridor(name: "MacArthur East Bridge Walk", startX: 1215, startZ: 2.0, endX: 1455, endZ: 2.0, lateralHalfWidth: 0.65, allowJogger: true),
        WalkCorridor(name: "Venetian West Bridge Walk", startX: 260, startZ: -464.2, endX: 495, endZ: -464.2, lateralHalfWidth: 0.65, allowJogger: true),
        WalkCorridor(name: "Venetian Mid Bridge Walk", startX: 755, startZ: -443.8, endX: 945, endZ: -443.8, lateralHalfWidth: 0.65, allowJogger: true),

        // Biscayne Bay Islands (Watson & Star Island)
        WalkCorridor(name: "Watson Island Park West", startX: 500, startZ: -75, endX: 586, endZ: -75, lateralHalfWidth: 1.4, allowJogger: true),
        WalkCorridor(name: "Watson Island Park East", startX: 614, startZ: -75, endX: 700, endZ: -75, lateralHalfWidth: 1.4, allowJogger: true),
        WalkCorridor(name: "Star Island South Walk", startX: 1070.5, startZ: 32, endX: 1070.5, endZ: 108, lateralHalfWidth: 0.65, allowJogger: true),

        // South Beach: Ocean Drive, Lummus Park, Atlantic Beachfront, South Pointe & Collins Ave
        WalkCorridor(name: "Ocean Drive Boardwalk North", startX: 2100.5, startZ: -430, endX: 2100.5, endZ: -230, lateralHalfWidth: 1.0, allowJogger: true),
        WalkCorridor(name: "Ocean Drive Boardwalk Mid", startX: 2100.5, startZ: -195, endX: 2100.5, endZ: -12, lateralHalfWidth: 1.0, allowJogger: true),
        WalkCorridor(name: "Ocean Drive Boardwalk South", startX: 2100.5, startZ: 30, endX: 2100.5, endZ: 215, lateralHalfWidth: 1.0, allowJogger: true),
        WalkCorridor(name: "Ocean Drive Boardwalk SoFi", startX: 2100.5, startZ: 265, endX: 2100.5, endZ: 465, lateralHalfWidth: 1.0, allowJogger: true),
        WalkCorridor(name: "Lummus Park Path North", startX: 2132, startZ: -430, endX: 2132, endZ: -110, lateralHalfWidth: 1.8, allowJogger: true),
        WalkCorridor(name: "Lummus Park Path South", startX: 2132, startZ: 60, endX: 2132, endZ: 440, lateralHalfWidth: 1.8, allowJogger: true),
        WalkCorridor(name: "Atlantic Beachfront North", startX: 2195, startZ: -420, endX: 2195, endZ: -40, lateralHalfWidth: 2.2, allowJogger: true),
        WalkCorridor(name: "Atlantic Beachfront South", startX: 2195, startZ: 40, endX: 2195, endZ: 420, lateralHalfWidth: 2.2, allowJogger: true),
        WalkCorridor(name: "South Pointe Park West", startX: 1560, startZ: 825, endX: 1720, endZ: 825, lateralHalfWidth: 1.6, allowJogger: true),
        WalkCorridor(name: "South Pointe Park East", startX: 1945, startZ: 825, endX: 2070, endZ: 825, lateralHalfWidth: 1.6, allowJogger: true),
        WalkCorridor(name: "Collins Ave Walk North", startX: 1931, startZ: -430, endX: 1931, endZ: -230, lateralHalfWidth: 0.7, allowJogger: false),
        WalkCorridor(name: "Collins Ave Walk Mid", startX: 1931, startZ: -195, endX: 1931, endZ: -12, lateralHalfWidth: 0.7, allowJogger: false),
        WalkCorridor(name: "Collins Ave Walk South", startX: 1931, startZ: 30, endX: 1931, endZ: 215, lateralHalfWidth: 0.7, allowJogger: false),
        WalkCorridor(name: "Washington Ave Walk", startX: 1751, startZ: -195, endX: 1751, endZ: -15, lateralHalfWidth: 0.65, allowJogger: false),
        WalkCorridor(name: "Alton Rd Walk", startX: 1551, startZ: -195, endX: 1551, endZ: -15, lateralHalfWidth: 0.65, allowJogger: false),

        // Wynwood Walls Arts District
        WalkCorridor(name: "Wynwood Walls Plaza South", startX: -765, startZ: -510, endX: -610, endZ: -510, lateralHalfWidth: 1.4, allowJogger: false),
        WalkCorridor(name: "Wynwood Walls Plaza Center", startX: -765, startZ: -615, endX: -610, endZ: -615, lateralHalfWidth: 1.4, allowJogger: false),
        WalkCorridor(name: "Wynwood NW 2nd Ave Walk", startX: -809, startZ: -680, endX: -809, endZ: -485, lateralHalfWidth: 0.7, allowJogger: false),
        // Stage 4: every extension district gets a
        // sidewalk/plaza/beach corridor (offset off
        // asphalt, sampled clear of water in QA).
        // Relocation already picks the nearest
        // corridors, so the same pool populates
        // whichever district the player is in.
        WalkCorridor(name: "Edgewater Baywalk", startX: 168, startZ: -1680, endX: 132, endZ: -1380, lateralHalfWidth: 0.8, allowJogger: true),
        WalkCorridor(name: "Design District NE 29th", startX: -540, startZ: -1438, endX: -340, endZ: -1438, lateralHalfWidth: 0.8, allowJogger: false),
        WalkCorridor(name: "Little Haiti NE 54th", startX: -980, startZ: -2038, endX: -600, endZ: -2038, lateralHalfWidth: 0.8, allowJogger: false),
        WalkCorridor(name: "Mid-Beach Collins North", startX: 1930, startZ: -2240, endX: 1930, endZ: -1780, lateralHalfWidth: 0.8, allowJogger: true),
        WalkCorridor(name: "Mid-Beach 41st", startX: 1560, startZ: -1738, endX: 1880, endZ: -1738, lateralHalfWidth: 0.8, allowJogger: false),
        WalkCorridor(name: "Overtown NW 2nd", startX: -810, startZ: -420, endX: -810, endZ: -260, lateralHalfWidth: 0.8, allowJogger: false),
        WalkCorridor(name: "Civic Center 17th", startX: -1440, startZ: -560, endX: -1440, endZ: -280, lateralHalfWidth: 0.8, allowJogger: false),
        WalkCorridor(name: "Allapattah NW 36th", startX: -2380, startZ: -700, endX: -1680, endZ: -700, lateralHalfWidth: 0.8, allowJogger: false),
        WalkCorridor(name: "Allapattah University Walk", startX: -1800, startZ: -1486, endX: -1560, endZ: -1486, lateralHalfWidth: 0.8, allowJogger: false),
        WalkCorridor(name: "Marlins Park Plaza", startX: -1860, startZ: -8, endX: -1580, endZ: -8, lateralHalfWidth: 0.8, allowJogger: false),
        WalkCorridor(name: "Little Havana Calle Ocho", startX: -1860, startZ: 500, endX: -1480, endZ: 500, lateralHalfWidth: 0.8, allowJogger: false),
        WalkCorridor(name: "Domino Park Walk", startX: -1720, startZ: 460, endX: -1560, endZ: 460, lateralHalfWidth: 0.8, allowJogger: true),
        WalkCorridor(name: "Coral Gables Miracle Mile", startX: -2400, startZ: 916, endX: -2050, endZ: 916, lateralHalfWidth: 0.8, allowJogger: false),
        WalkCorridor(name: "Coral Gables Ponce", startX: -2440, startZ: 960, endX: -2440, endZ: 1240, lateralHalfWidth: 0.8, allowJogger: false),
        WalkCorridor(name: "The Roads Diagonal", startX: -900, startZ: 900, endX: -680, endZ: 1120, lateralHalfWidth: 0.8, allowJogger: true),
        WalkCorridor(name: "MIA Terminal Front", startX: -3160, startZ: -488, endX: -2980, endZ: -488, lateralHalfWidth: 0.8, allowJogger: false),
        WalkCorridor(name: "Flagami Calle Ocho", startX: -3200, startZ: 500, endX: -2860, endZ: 500, lateralHalfWidth: 0.8, allowJogger: false),
        WalkCorridor(name: "Grove Main Highway", startX: -709, startZ: 1595, endX: -649, endZ: 1495, lateralHalfWidth: 0.8, allowJogger: false),
        WalkCorridor(name: "CocoWalk Plaza", startX: -640, startZ: 1652, endX: -550, endZ: 1652, lateralHalfWidth: 0.8, allowJogger: false),
        WalkCorridor(name: "Vizcaya Gardens Walk", startX: -220, startZ: 1458, endX: -40, endZ: 1458, lateralHalfWidth: 0.8, allowJogger: true),
        WalkCorridor(name: "Dinner Key Baywalk", startX: -511, startZ: 1624, endX: -565, endZ: 1764, lateralHalfWidth: 0.8, allowJogger: true),
        WalkCorridor(name: "US-1 Dixie Sidewalk", startX: -766, startZ: 1624, endX: -956, endZ: 1719, lateralHalfWidth: 0.8, allowJogger: false),
        WalkCorridor(name: "Rickenbacker Walkway", startX: 56, startZ: 1480, endX: 356, endZ: 1590, lateralHalfWidth: 0.8, allowJogger: true),
        WalkCorridor(name: "Virginia Key Beach Path", startX: 760, startZ: 1780, endX: 1040, endZ: 1780, lateralHalfWidth: 0.8, allowJogger: true),
        WalkCorridor(name: "Crandon Park Path", startX: 1420, startZ: 2400, endX: 1680, endZ: 2400, lateralHalfWidth: 0.8, allowJogger: true),
        WalkCorridor(name: "Key Biscayne Village Green", startX: 1380, startZ: 2848, endX: 1640, endZ: 2848, lateralHalfWidth: 0.8, allowJogger: false),
        WalkCorridor(name: "Bill Baggs Lighthouse Path", startX: 1536, startZ: 3120, endX: 1592, endZ: 3250, lateralHalfWidth: 0.8, allowJogger: true),
        WalkCorridor(name: "Fisher Island Walk", startX: 1540, startZ: 1098, endX: 1620, endZ: 1098, lateralHalfWidth: 0.8, allowJogger: true),
        WalkCorridor(name: "South Miami Sunset", startX: -2380, startZ: 2474, endX: -2220, endZ: 2474, lateralHalfWidth: 0.8, allowJogger: false),
        WalkCorridor(name: "Pinecrest Old Cutler", startX: -1080, startZ: 2480, endX: -1160, endZ: 2620, lateralHalfWidth: 0.8, allowJogger: true),
        WalkCorridor(name: "Kendall Drive Walk", startX: -3180, startZ: 2924, endX: -2720, endZ: 2924, lateralHalfWidth: 0.8, allowJogger: false),
    ]

    let root = Entity()
    private var walkers: [AmbientWalker] = []
    private var loadGeneration = 0
    private var isLoading = false

    init() {
        root.name = "streetCrowdRoot"
        root.isEnabled = false
    }

    var targetPoolCount: Int {
        let base = DeviceProfile.budget.maxRealCrowdSkeletons
        guard base > 0 else { return 0 }
        let configured = Int(VelvetPackStore.number("crowd.streetMaxWalkers", Double(min(12, base + 2))))
        return max(0, min(12, configured))
    }

    /// Active world positions of visible ambient walkers for player
    /// separation and traffic obstacle avoidance.
    var activePositions: [SIMD3<Float>] {
        walkers.compactMap { $0.placed && $0.root.isEnabled ? $0.position : nil }
    }

    /// Streams the ambient street pedestrian pool behind gameplay using
    /// the four shared npc-f1/f2/m1/m2 prototypes.
    func loadWave(staggerMs: UInt64 = 140,
                  hasHeadroom: @escaping @MainActor () -> Bool,
                  shouldContinue: @escaping @MainActor () -> Bool) async {
        let target = targetPoolCount
        guard target > 0, !isLoading, walkers.count < target else { return }
        isLoading = true
        let generation = loadGeneration
        defer { isLoading = false }

        let models: [NPCModel] = [.f1, .m1, .f2, .m2]
        let scales: [Float] = [0.96, 1.03, 0.99, 1.05, 0.94, 1.01, 1.06, 0.97, 1.02, 0.95, 1.04, 1.0]

        while walkers.count < target {
            guard generation == loadGeneration, shouldContinue(), hasHeadroom() else { break }
            let slot = walkers.count
            let model = models[slot % models.count]
            let heightScale = scales[slot % scales.count]

            guard let walkClone = await AssetLoader.loadClipClone(
                named: "npc-\(model.rawValue)-walk") else {
                break
            }
            guard generation == loadGeneration, shouldContinue() else { break }

            let walkerRoot = Entity()
            walkerRoot.name = "streetCrowd_\(slot)"
            walkerRoot.isEnabled = false

            let walkHolder = AssetLoader.makeCharacterHolder(
                from: walkClone, heightScale: heightScale)
            walkHolder.isEnabled = true
            walkerRoot.addChild(walkHolder)

            var idleHolder: Entity?
            var idleEntity: Entity?
            if hasHeadroom(),
               let idleClone = await AssetLoader.loadRigClone(
                   named: "npc-\(model.rawValue)-idle"),
               generation == loadGeneration,
               shouldContinue() {
                let holder = AssetLoader.makeCharacterHolder(
                    from: idleClone, heightScale: heightScale)
                holder.isEnabled = false
                walkerRoot.addChild(holder)
                idleHolder = holder
                idleEntity = idleClone
            }

            let speed: Float = (slot % 4 == 3) ? 1.55 : Float(1.08 + Float(slot % 5) * 0.11)
            let animSpeed = max(0.85, min(1.35, speed / 1.25))
            let timeOffset = TimeInterval(slot) * 0.37
            _ = AssetLoader.playOwnAnimation(
                in: walkClone, speed: animSpeed, timeOffset: timeOffset)

            root.addChild(walkerRoot)
            walkers.append(AmbientWalker(
                root: walkerRoot,
                walkHolder: walkHolder,
                walkEntity: walkClone,
                idleHolder: idleHolder,
                idleEntity: idleEntity,
                showingWalk: true,
                corridorIndex: slot % Self.corridors.count,
                t: Float((slot * 37) % 100) / 100.0,
                direction: (slot % 2 == 0) ? 1 : -1,
                speed: speed,
                lateralOffset: 0,
                pauseRemaining: 0,
                position: .zero,
                yaw: 0,
                placed: false))

            if staggerMs > 0 {
                try? await Task.sleep(nanoseconds: staggerMs * 1_000_000)
            }
        }
    }

    /// Frees every ambient pedestrian when leaving the street.
    func unload() {
        loadGeneration += 1
        for walker in walkers {
            walker.root.removeFromParent()
        }
        walkers.removeAll()
        root.isEnabled = false
    }

    /// Trims ambient crowd under iOS memory pressure: drops idle
    /// clip holders first and halves the pool if needed.
    func shedForMemoryWarning() {
        loadGeneration += 1
        let keep = walkers.count / 2
        while walkers.count > keep {
            let removed = walkers.removeLast()
            removed.root.removeFromParent()
        }
        for i in walkers.indices {
            if let idle = walkers[i].idleHolder {
                idle.removeFromParent()
                walkers[i].idleHolder = nil
                walkers[i].idleEntity = nil
                walkers[i].walkHolder.isEnabled = true
                walkers[i].showingWalk = true
            }
        }
    }

    /// Marks walkers for immediate district relocation (for example
    /// right after fast-traveling to South Beach, Brickell, or Wynwood).
    func markForRelocation() {
        for i in walkers.indices {
            walkers[i].placed = false
        }
    }

    /// Advances ambient Miami pedestrians along local district
    /// sidewalks, parks, beaches, and elevated causeway walkways.
    func update(dt: Float,
                venue: Venue,
                playerPosition: SIMD3<Float>,
                playerCarPosition: SIMD3<Float>?) {
        let onStreet = venue == .street
        root.isEnabled = onStreet
        guard onStreet, !walkers.isEmpty else { return }

        let safeDt = min(max(dt, 0.001), 0.1)
        let recycleDistance: Float = 165
        let visibleDistance: Float = 152

        for i in walkers.indices {
            let distToPlayer = hypot(
                walkers[i].position.x - playerPosition.x,
                walkers[i].position.z - playerPosition.z)

            if !walkers[i].placed || distToPlayer > recycleDistance {
                relocateWalker(at: i, near: playerPosition)
            }

            guard walkers[i].placed else {
                walkers[i].root.isEnabled = false
                continue
            }

            let corridor = Self.corridors[walkers[i].corridorIndex]
            let currentDist = hypot(
                walkers[i].position.x - playerPosition.x,
                walkers[i].position.z - playerPosition.z)

            if currentDist > visibleDistance {
                walkers[i].root.isEnabled = false
                continue
            }
            walkers[i].root.isEnabled = true

            // Yield cleanly when very close to the player's car or avatar
            var blocked = false
            if let carPos = playerCarPosition {
                let dCar = hypot(
                    walkers[i].position.x - carPos.x,
                    walkers[i].position.z - carPos.z)
                if dCar < 3.4 {
                    blocked = true
                }
            }
            if currentDist < 1.55 {
                blocked = true
            }

            if blocked {
                setWalking(&walkers[i], walking: false)
            } else if walkers[i].pauseRemaining > 0 {
                walkers[i].pauseRemaining = max(0, walkers[i].pauseRemaining - safeDt)
                setWalking(&walkers[i], walking: false)
            } else {
                setWalking(&walkers[i], walking: true)
                let len = max(corridor.length, 1.0)
                let stepT = (walkers[i].speed * safeDt) / len
                walkers[i].t += walkers[i].direction * stepT
                if walkers[i].t >= 0.98 {
                    walkers[i].t = 0.98
                    walkers[i].direction = -1
                    walkers[i].pauseRemaining = Float.random(in: 1.4...4.2)
                } else if walkers[i].t <= 0.02 {
                    walkers[i].t = 0.02
                    walkers[i].direction = 1
                    walkers[i].pauseRemaining = Float.random(in: 1.4...4.2)
                }
            }

            let pt = corridor.point(
                t: walkers[i].t, lateral: walkers[i].lateralOffset)
            let groundY = CityMap.bridgeHeight(x: pt.x, z: pt.y)
            let newPos = SIMD3<Float>(pt.x, groundY, pt.y)
            let moveX = newPos.x - walkers[i].position.x
            let moveZ = newPos.z - walkers[i].position.z
            if moveX * moveX + moveZ * moveZ > 0.00001 {
                walkers[i].yaw = atan2(moveX, moveZ)
            }
            walkers[i].position = newPos
            walkers[i].root.position = newPos
            walkers[i].root.orientation = simd_quatf(
                angle: walkers[i].yaw, axis: SIMD3<Float>(0, 1, 0))
        }
    }

    private func setWalking(_ walker: inout AmbientWalker, walking: Bool) {
        guard walker.showingWalk != walking else { return }
        if !walking, let idleHolder = walker.idleHolder, let idleEntity = walker.idleEntity {
            walker.walkHolder.isEnabled = false
            idleHolder.isEnabled = true
            _ = AssetLoader.playOwnAnimation(in: idleEntity)
            walker.showingWalk = false
        } else if walking {
            walker.idleHolder?.isEnabled = false
            walker.walkHolder.isEnabled = true
            let animSpeed = max(0.85, min(1.45, walker.speed / 1.25))
            _ = AssetLoader.playOwnAnimation(in: walker.walkEntity, speed: animSpeed)
            walker.showingWalk = true
        }
    }

    /// Places a walker on one of the closest Miami corridors to the
    /// player, spaced naturally between 24 m and 125 m away so crowds
    /// feel organic without popping in right on top of the camera.
    private func relocateWalker(at index: Int, near playerPosition: SIMD3<Float>) {
        // Score corridors by proximity to player and current occupancy
        var counts = [Int](repeating: 0, count: Self.corridors.count)
        for (idx, w) in walkers.enumerated() where idx != index && w.placed {
            counts[w.corridorIndex] += 1
        }

        var candidates: [(idx: Int, t: Float, dist: Float, score: Float)] = []
        for (cIdx, corridor) in Self.corridors.enumerated() {
            let nearest = corridor.nearestT(to: playerPosition)
            guard nearest.distance < 210 else { continue }
            let occupancyPenalty = Float(counts[cIdx]) * 28.0
            candidates.append((cIdx, nearest.t, nearest.distance, nearest.distance + occupancyPenalty))
        }

        guard !candidates.isEmpty else {
            walkers[index].placed = false
            walkers[index].root.isEnabled = false
            return
        }

        candidates.sort { $0.score < $1.score }
        let pickPool = min(candidates.count, 5)
        let chosen = candidates[index % pickPool]
        let corridor = Self.corridors[chosen.idx]
        let len = max(corridor.length, 1.0)

        // Pick a t along this corridor 26..108 m away from player if possible
        let offsetMeters: Float = Float(26 + ((index * 19) % 72))
        let sign: Float = (index % 2 == 0) ? 1 : -1
        var targetT = chosen.t + sign * (offsetMeters / len)
        if targetT < 0.05 || targetT > 0.95 {
            targetT = chosen.t - sign * (offsetMeters / len)
        }
        targetT = min(max(targetT, 0.05), 0.95)

        let lateralFraction: Float = Float((index % 5) - 2) * 0.42
        let lateral = lateralFraction * corridor.lateralHalfWidth
        let pt = corridor.point(t: targetT, lateral: lateral)
        let groundY = CityMap.bridgeHeight(x: pt.x, z: pt.y)

        let isJogger = corridor.allowJogger && (index % 3 == 0)
        let speed: Float = isJogger
            ? Float(2.05 + Float(index % 3) * 0.12)
            : Float(1.08 + Float(index % 5) * 0.11)
        let dir: Float = (index % 2 == 0) ? 1 : -1
        let ahead = corridor.point(
            t: min(max(targetT + dir * 0.02, 0), 1), lateral: lateral)
        let yaw = atan2(ahead.x - pt.x, ahead.y - pt.y)

        walkers[index].corridorIndex = chosen.idx
        walkers[index].t = targetT
        walkers[index].direction = dir
        walkers[index].speed = speed
        walkers[index].lateralOffset = lateral
        walkers[index].pauseRemaining = 0
        walkers[index].position = SIMD3<Float>(pt.x, groundY, pt.y)
        walkers[index].yaw = yaw
        walkers[index].placed = true
        walkers[index].root.position = walkers[index].position
        walkers[index].root.orientation = simd_quatf(
            angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        walkers[index].root.isEnabled = true

        walkers[index].idleHolder?.isEnabled = false
        walkers[index].walkHolder.isEnabled = true
        walkers[index].showingWalk = true
        let animSpeed = max(0.85, min(1.45, speed / 1.25))
        _ = AssetLoader.playOwnAnimation(
            in: walkers[index].walkEntity,
            speed: animSpeed,
            timeOffset: TimeInterval(index) * 0.41)
    }
}
