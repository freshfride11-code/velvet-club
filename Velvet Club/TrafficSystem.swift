//
//  TrafficSystem.swift
//  Velvet City
//
//  Moving traffic for Velvet Street. Sculpted Mint cars
//  from traffic-<kind> USDZ, including the luxury lineup
//  (coupe, luxury-suv, luxury-sedan) plus the rest of the
//  painted fleet. Two lanes with right-hand traffic:
//  eastbound at z 8.1, westbound at z 5.9, parked cars
//  at both curbs. Wheels spin from road speed, headlights
//  come on at night,
//  brake lights brighten when slowing, cars queue behind
//  each other, stop at the three cross-street intersections on red, and
//  brake plus honk when the player steps in front.
//
//  Collision interface for the player/NPC collision batch:
//  dynamicObstacles gives three circles per moving car in
//  shared Collider form, and resolve(_:) does the
//  tighter oriented-box push-out. Call either after
//  VenueLayout.Layout.resolve. Street venue only.
//

import Foundation
import RealityKit
import simd
import UIKit

@MainActor
final class TrafficSystem {

    let root = Entity()

    private struct Car {
        var entity: Entity
        var wheels: [AssetLoader.WheelRig] = []
        var brakeLights: [ModelEntity] = []
        var headlight: Entity?
        var kind: String
        var direction: Float          // +1 east, -1 west
        var laneZ: Float
        var x: Float
        var speed: Float = 0
        var cruiseSpeed: Float
        var length: Float
        var wheelRadius: Float
        var wheelSpin: Float = 0
        var honkCooldown: Float = 0
        var passedPlayer = false
        var lastBraking: Bool? = nil
        var lastHeadlightBucket: Int = -1
    }

    private var cars: [Car] = []
    private var crossCars: [CrossCar] = []
    private var polyCars: [PolyCar] = []
    private var parkedColliders: [Collider] = []
    // Staged streaming state. Cars load one file at a
    // time after the street is already playable: first
    // wave capped at six moving cars, the rest and the
    // parked cars staggered behind gameplay. The
    // generation token cancels a load whose street
    // visit already ended, so a late file can never
    // re-add cars after unload.
    private var loadGeneration = 0
    private var nextMovingIndex = 0
    private var nextParkedIndex = 0
    private var loadingWave = false
    private(set) var fullyLoaded = false

    // Lane and intersection contract, app coordinates.
    // 4-lane Velvet Strip spans z = 4.2..16.8 (double-yellow median at 10.5):
    //   North curb parking: z = 5.25  |  Westbound lane: z = 8.3
    //   Eastbound lane:     z = 12.7  |  South curb parking: z = 15.75
    static var eastboundLaneZ: Float { Float(VelvetPackStore.number("traffic.eastboundLaneZ", 12.7)) }
    static var westboundLaneZ: Float { Float(VelvetPackStore.number("traffic.westboundLaneZ", 8.3)) }
    // Stop lines derived directly from CityMap.northSouthCentres so every
    // car stops cleanly before the zebra crosswalks, never mid-block.
    static var eastboundStopXs: [Float] {
        CityMap.northSouthCentres.map {
            $0 - CityMap.northSouthHalfWidth
                - Float(VelvetPackStore.number("traffic.stopLineOffset", 3.4))
        }
    }
    static var westboundStopXs: [Float] {
        CityMap.northSouthCentres.map {
            $0 + CityMap.northSouthHalfWidth
                + Float(VelvetPackStore.number("traffic.stopLineOffset", 3.4))
        }
    }
    // Boulevard traffic runs across Mainland Biscayne Blvd, MacArthur Causeway I-395, and South Beach 5th St.
    private var minX: Float { Float(VelvetPackStore.number("traffic.minX", Double(CityMap.minX + 80))) }
    private var maxX: Float { Float(VelvetPackStore.number("traffic.maxX", Double(CityMap.maxX - 320))) }
    private var minZ: Float { Float(VelvetPackStore.number("traffic.minZ", Double(CityMap.minZ + 160))) }
    private var maxZ: Float { Float(VelvetPackStore.number("traffic.maxZ", Double(CityMap.maxZ - 160))) }
    // Right-hand north-south lanes on Brickell Ave (x = -140) and Biscayne Waterfront Ave (x = 60).
    // Heading north (-z) rides east side (+2.6); heading south (+z) rides west side (-2.6).
    static var northboundLaneX: Float { Float(VelvetPackStore.number("traffic.northboundLaneX", -137.4)) }
    static var southboundLaneX: Float { Float(VelvetPackStore.number("traffic.southboundLaneX", -142.6)) }
    static var stadiumNorthLaneX: Float { Float(VelvetPackStore.number("traffic.stadiumNorthLaneX", 62.6)) }
    static var stadiumSouthLaneX: Float { Float(VelvetPackStore.number("traffic.stadiumSouthLaneX", 57.4)) }

    init() {
        root.name = "trafficSystem"
        root.isEnabled = false
    }

    /// Frees every traffic and parked car entity when
    /// leaving the street. Files stay in the bundle and
    /// reload on next entry, so no content is lost.
    /// Bumping the generation cancels any staged load
    /// still in flight from this visit.
    func unload() {
        loadGeneration += 1
        for child in Array(root.children) {
            child.removeFromParent()
        }
        cars = []
        crossCars = []
        polyCars = []
        parkedColliders = []
        nextMovingIndex = 0
        nextParkedIndex = 0
        loadingWave = false
        fullyLoaded = false
        root.isEnabled = false
        AssetLoader.purgeCarCache()
    }

    // kind, direction, start x, cruise m/s, length, wheel r.
    // Lengths measured from the sculpted Mint USDZ files.
    // Luxury kinds are the PR #2 painted cars: candy-red
    // coupe, pearl luxury SUV, burgundy luxury sedan.
    private struct MovingSpec {
        var kind: String
        var direction: Float
        var x: Float
        var cruise: Float
        var length: Float
        var wheelRadius: Float
    }

    private static let authoredMovingSpecs: [MovingSpec] = [
        MovingSpec(kind: "supercar", direction: -1, x: 24,
                   cruise: 10.6, length: 4.70, wheelRadius: 0.35),
        MovingSpec(kind: "supercar", direction: 1, x: -16,
                   cruise: 10.2, length: 4.65, wheelRadius: 0.34),
        MovingSpec(kind: "luxury-sedan", direction: 1, x: 14,
                   cruise: 8.4, length: 5.10, wheelRadius: 0.355),
        MovingSpec(kind: "convertible-luxury", direction: -1, x: -12,
                   cruise: 9.2, length: 4.75, wheelRadius: 0.35),
        MovingSpec(kind: "luxury-suv", direction: 1, x: -42,
                   cruise: 8.0, length: 5.20, wheelRadius: 0.42),
        MovingSpec(kind: "sedan-executive", direction: -1, x: 54,
                   cruise: 8.6, length: 5.05, wheelRadius: 0.355),
        MovingSpec(kind: "taxi", direction: 1, x: 46,
                   cruise: 8.4, length: 4.95, wheelRadius: 0.38),
        MovingSpec(kind: "luxury-suv", direction: -1, x: 92,
                   cruise: 9.0, length: 5.05, wheelRadius: 0.39),
        MovingSpec(kind: "race", direction: -1, x: -46,
                   cruise: 10.4, length: 4.70, wheelRadius: 0.35),
        MovingSpec(kind: "van-luxury", direction: 1, x: 82,
                   cruise: 6.8, length: 10.2, wheelRadius: 0.46),
        MovingSpec(kind: "race", direction: 1, x: -82,
                   cruise: 9.4, length: 4.70, wheelRadius: 0.35),
        MovingSpec(kind: "luxury-suv", direction: -1, x: -78,
                   cruise: 8.4, length: 5.05, wheelRadius: 0.40),
        MovingSpec(kind: "convertible-luxury", direction: -1, x: 128,
                   cruise: 9.8, length: 4.65, wheelRadius: 0.35),
        MovingSpec(kind: "van-luxury", direction: 1, x: -148,
                   cruise: 7.8, length: 5.40, wheelRadius: 0.38),
        MovingSpec(kind: "luxury-sedan", direction: 1, x: 148,
                   cruise: 8.8, length: 5.10, wheelRadius: 0.355),
        MovingSpec(kind: "gwagon", direction: -1, x: 188,
                   cruise: 8.2, length: 5.20, wheelRadius: 0.42),
        MovingSpec(kind: "van-luxury", direction: -1, x: -188,
                   cruise: 7.6, length: 5.10, wheelRadius: 0.38)
    ]

    /// Live moving specs. spawnTables["traffic"] (or
    /// "moving") replaces the fleet: each entry expands
    /// by count (<=0 counts as one), kind comes from
    /// kind or the asset name, speed overrides cruise
    /// when positive, weight orders entries first.
    /// Positions, directions, lengths and wheel radii
    /// cycle the authored slots so lanes and spacing
    /// stay safe. Without a spawn table, traffic.kinds
    /// cycles kinds over the authored specs. Banned
    /// kinds (incl. coupe-classic) never spawn.
    /// traffic.maxCars caps the fleet (authored: 17)
    /// and traffic.cruiseScale scales every cruise.
    private static var movingSpecs: [MovingSpec] {
        let authored = authoredMovingSpecs
        let cruiseScale = Float(VelvetPackStore.number(
            "traffic.cruiseScale", 1))
        let maxCars = max(0, Int(VelvetPackStore.number(
            "traffic.maxCars", Double(authored.count))))
        let table = VelvetPackStore.config
            .spawnTables["traffic"]
            ?? VelvetPackStore.config.spawnTables["moving"]
            ?? []
        var specs: [MovingSpec] = []
        if !table.isEmpty {
            let ordered = table.sorted {
                Double($0.weight ?? 0) > Double($1.weight ?? 0)
            }
            for entry in ordered {
                let kind = Self.spawnKind(entry)
                guard let kind else { continue }
                let copies = max(1, Int(entry.count ?? 1))
                for _ in 0..<copies {
                    let slot = authored[specs.count % authored.count]
                    let cruise = Double(entry.speed ?? 0) > 0
                        ? Float(entry.speed ?? 0)
                        : slot.cruise
                    specs.append(MovingSpec(
                        kind: kind, direction: slot.direction,
                        x: slot.x, cruise: cruise * cruiseScale,
                        length: slot.length,
                        wheelRadius: slot.wheelRadius))
                    if specs.count >= maxCars { break }
                }
                if specs.count >= maxCars { break }
            }
            return specs
        }
        let kinds = VelvetPackStore.list("traffic.kinds", [])
            .filter { !$0.contains("coupe")
                && !VelvetPackStore.isBannedCar($0) }
        specs = authored.enumerated().map { index, spec in
            var tuned = spec
            if !kinds.isEmpty {
                tuned.kind = kinds[index % kinds.count]
            }
            tuned.cruise = spec.cruise * cruiseScale
            return tuned
        }
        return Array(specs.prefix(maxCars))
    }

    /// Kind for a spawn entry: explicit kind, else the
    /// asset name minus a traffic- prefix. Nil for
    /// empty or banned entries.
    private static func spawnKind(
        _ entry: VelvetPackStore.Config.SpawnEntry
    ) -> String? {
        var kind = entry.kind ?? ""
        if kind.isEmpty, let asset = entry.asset, !asset.isEmpty {
            kind = asset.hasPrefix("traffic-")
                ? String(asset.dropFirst("traffic-".count))
                : asset
        }
        guard !kind.isEmpty, !kind.contains("coupe"),
              !VelvetPackStore.isBannedCar(kind)
        else { return nil }
        return kind
    }

    static var maxParkedCars: Int {
        max(0, Int(VelvetPackStore.number(
            "traffic.maxParkedCars", 14)))
    }

    /// Loading order: nearest the club-door spawn first,
    /// so the first wave is the traffic the player sees.
    private static var movingLoadOrder: [MovingSpec] {
        movingSpecs.sorted { abs($0.x) < abs($1.x) }
    }

    /// Loads moving cars one file at a time until
    /// `limit` moving cars are resident, yielding
    /// between files so the street stays playable.
    /// First call caps at six; a later call with a
    /// larger limit streams the rest, staggered.
    /// Breadcrumb fires before each file loads, so a
    /// crash names the exact car file. Never clones:
    /// each car owns its hierarchy and wheel pivots.
    func loadMovingWave(
        limit: Int, staggerMs: UInt64,
        breadcrumb: @escaping @MainActor (String) -> Void,
        shouldContinue: @escaping @MainActor () -> Bool
    ) async {
        guard !loadingWave,
              VelvetPackStore.flag("traffic.enabled", true)
        else { return }
        loadingWave = true
        let generation = loadGeneration
        let order = Self.movingLoadOrder
        while nextMovingIndex < min(limit, order.count) {
            guard generation == loadGeneration,
                  shouldContinue() else { break }
            let spec = order[nextMovingIndex]
            if VelvetPackStore.isBannedCar(spec.kind) {
                nextMovingIndex += 1
                continue
            }
            breadcrumb("Street traffic "
                + "\(nextMovingIndex + 1)/\(order.count): "
                + "traffic-\(spec.kind).usdz")
            let holder = Entity()
            holder.name = "trafficCar_\(spec.kind)"
            if let model = await AssetLoader.loadCarInstance(
                named: "traffic-\(spec.kind)") {
                RenderPolish.preserveCarPaint(
                    model, kind: spec.kind,
                    seed: Int(spec.x))
                holder.addChild(model)
            } else {
                // No boxy fallback cars ever: a missing
                // asset means no car, not a cardboard one.
                nextMovingIndex += 1
                continue
            }
            // Street visit ended while the file parsed:
            // drop the entity, never add it after unload.
            guard generation == loadGeneration,
                  shouldContinue() else { break }
            var car = Car(
                entity: holder, kind: spec.kind,
                direction: spec.direction,
                laneZ: spec.direction > 0
                    ? Self.eastboundLaneZ
                    : Self.westboundLaneZ,
                x: freeSlotX(for: spec),
                cruiseSpeed: spec.cruise,
                length: spec.length,
                wheelRadius: spec.wheelRadius)
            car.speed = spec.cruise
            collectWheels(in: holder, into: &car)
            addLights(to: &car)
            place(car)
            root.addChild(holder)
            cars.append(car)
            nextMovingIndex += 1
            if crossCars.isEmpty {
                spawnCrossTraffic()
            }
            if polyCars.isEmpty {
                spawnPolyTraffic()
            }
            try? await Task.sleep(
                nanoseconds: staggerMs * 1_000_000)
        }
        loadingWave = false
        updateFullyLoaded()
    }

    /// A late-streamed car must not pop in on top of a
    /// car already driving its lane. Nudge its start
    /// slot forward until the lane is clear there.
    private func freeSlotX(for spec: MovingSpec) -> Float {
        var x = spec.x
        for _ in 0..<10 {
            let blocked = cars.contains { other in
                other.direction == spec.direction
                    && abs(other.x - x)
                        < (other.length + spec.length) / 2 + 3
            }
            if !blocked { return x }
            x += spec.direction * 14
            if x > maxX { x = minX + 4 }
            if x < minX { x = maxX - 4 }
        }
        return x
    }

    /// Parked cars along both Velvet Street curbs,
    /// streamed one file at a time after the moving
    /// traffic. North-curb spots sit in the gaps
    /// between Velvet Auto showroom bays (bays at
    /// x -72 + 15.5n, z 9.95); the old spots shared
    /// bays with showroom cars and doubled up.
    /// Each loaded parked car adds its own collider,
    /// so nobody walks through the six spots the
    /// static street layout never covered.
    func loadParkedCars(
        staggerMs: UInt64,
        breadcrumb: @escaping @MainActor (String) -> Void,
        shouldContinue: @escaping @MainActor () -> Bool
    ) async {
        guard !loadingWave,
              VelvetPackStore.flag("traffic.parkedEnabled", true)
        else { return }
        loadingWave = true
        let generation = loadGeneration
        // kind, x, z, yaw, length — strictly inside asphalt curb bays (z = 5.25 north, 15.75 south),
        // >= 18 m clear of every cross street, Velvet Club forecourt, and south showroom bays.
        let spots: [(String, Float, Float, Float, Float)] = [
            ("supercar", -26.0, 5.25, 0, 4.70),
            ("luxury-suv", -42.0, 5.25, 0, 5.20),
            ("sedan-executive", 40.0, 5.25, 0, 5.05),
            ("convertible-luxury", 62.0, 5.25, 0, 4.75),
            ("luxury-suv", 82.0, 5.25, 0, 5.05),
            ("luxury-sedan", -82.0, 5.25, 0, 5.10),
            ("supercar", -104.0, 5.25, 0, 4.62),
            ("luxury-sedan", -122.0, 5.25, 0, 4.70),
            ("supercar", 124.0, 5.25, 0, 4.70),
            ("convertible-luxury", 156.0, 5.25, 0, 4.65),
            ("taxi", -168.0, 5.25, 0, 4.95),
            ("supercar", 124.0, 15.75, .pi, 4.65),
            ("luxury-sedan", 156.0, 15.75, .pi, 5.10),
            ("luxury-suv", -172.0, 15.75, .pi, 5.20)
        ]
        // traffic.parkedKinds / spawnTables["parked"]
        // cycle kinds over the authored curb spots.
        let parkedKinds: [String] = {
            let table = VelvetPackStore.config
                .spawnTables["parked"] ?? []
            let fromTable = table.flatMap { entry in
                Array(repeating: Self.spawnKind(entry) ?? "",
                      count: max(1, Int(entry.count ?? 1)))
            }.filter { !$0.isEmpty }
            if !fromTable.isEmpty { return fromTable }
            return VelvetPackStore.list("traffic.parkedKinds", [])
                .filter { !$0.contains("coupe")
                    && !VelvetPackStore.isBannedCar($0) }
        }()
        let tunedSpots = spots.enumerated().map { index, spot in
            parkedKinds.isEmpty ? spot
                : (parkedKinds[index % parkedKinds.count],
                   spot.1, spot.2, spot.3, spot.4)
        }
        let parkedCap = min(tunedSpots.count,
            DeviceProfile.budget.maxParkedCars,
            Self.maxParkedCars)
        while nextParkedIndex < parkedCap {
            guard generation == loadGeneration,
                  shouldContinue() else { break }
            let spot = tunedSpots[nextParkedIndex]
            if VelvetPackStore.isBannedCar(spot.0) {
                nextParkedIndex += 1
                continue
            }
            breadcrumb("Street parked "
                + "\(nextParkedIndex + 1)/\(spots.count): "
                + "traffic-\(spot.0).usdz")
            let holder = Entity()
            holder.name = "parkedCar_\(spot.0)_\(nextParkedIndex)"
            if let model = await AssetLoader.loadCarInstance(
                named: "traffic-\(spot.0)") {
                RenderPolish.preserveCarPaint(
                    model, kind: spot.0,
                    seed: Int(spot.1))
                holder.addChild(model)
            } else {
                nextParkedIndex += 1
                continue
            }
            guard generation == loadGeneration,
                  shouldContinue() else { break }
            holder.position = SIMD3<Float>(spot.1, 0, spot.2)
            holder.orientation = simd_quatf(
                angle: spot.3, axis: SIMD3<Float>(0, 1, 0))
            root.addChild(holder)
            // Visual length runs about 0.45 m past the
            // body spec (splitter, plates, exhaust), so
            // the collider covers the bumpers too.
            let half = (spot.4 + Float(VelvetPackStore.number("traffic.parkedLengthPad", 0.45))) / 2
            let parkedHalfWidth = Float(VelvetPackStore.number("traffic.parkedHalfWidth", 1.0))
            parkedColliders.append(.box(
                minX: spot.1 - half, maxX: spot.1 + half,
                minZ: spot.2 - parkedHalfWidth,
                maxZ: spot.2 + parkedHalfWidth))
            nextParkedIndex += 1
            try? await Task.sleep(
                nanoseconds: staggerMs * 1_000_000)
        }
        loadingWave = false
        updateFullyLoaded()
    }

    private func updateFullyLoaded() {
        fullyLoaded = nextMovingIndex
                >= Self.movingSpecs.count
            && nextParkedIndex >= min(14, DeviceProfile.budget.maxParkedCars, Self.maxParkedCars)
    }

    private func collectWheels(in root: Entity, into car: inout Car) {
        car.wheels = AssetLoader.collectWheelRigs(in: root)
    }

    /// Headlight point light at the nose plus brake light
    /// boxes at the rear. Local +x is the nose in the
    /// exported car assets.
    private func addLights(to car: inout Car) {
        let head = Entity()
        head.name = "trafficHeadlight"
        head.position = SIMD3<Float>(car.length / 2 + 0.25, 0.65, 0)
        head.components.set(PointLightComponent(
            color: UIColor(red: 1.0, green: 0.93, blue: 0.78, alpha: 1),
            intensity: 0, attenuationRadius: Float(VelvetPackStore.number("traffic.headlightRadius", 10))))
        car.entity.addChild(head)
        car.headlight = head
    }

    private func place(_ car: Car) {
        let y = CityMap.bridgeHeight(x: car.x, z: car.laneZ)
        car.entity.position = SIMD3<Float>(car.x, y > 0.01 ? y + 0.05 : 0, car.laneZ)
        let pitch = CityMap.bridgePitch(
            x: car.x, z: car.laneZ,
            forwardX: car.direction, forwardZ: 0)
        let qYaw = simd_quatf(
            angle: car.direction > 0 ? 0 : .pi,
            axis: SIMD3<Float>(0, 1, 0))
        let qPitch = simd_quatf(
            angle: pitch,
            axis: SIMD3<Float>(0, 0, 1))
        car.entity.orientation = qYaw * qPitch
    }

    // MARK: - Collision interface

    /// Three circles per moving car, shared Collider form.
    var dynamicObstacles: [Collider] {
        var result: [Collider] = []
        for car in cars {
            let circleOffset = Float(VelvetPackStore.number("traffic.colliderCircleOffset", 1.45))
            for offset in [-circleOffset, 0, circleOffset] as [Float] {
                result.append(.circle(
                    x: car.x + car.direction * offset,
                    z: car.laneZ,
                    radius: Float(VelvetPackStore.number("traffic.colliderRadius", 1.12))))
            }
        }
        return result
    }

    /// One axis-aligned box per moving car in the shared
    /// Collision.swift form. Batch A movement can append
    /// these to the street static colliders each frame:
    /// Collision.move(..., colliders: layout.colliders
    /// + traffic.dynamicColliders, ...).
    var dynamicColliders: [Collider] {
        // Moving boxes cover the visual bumpers, about
        // 0.22 m past the body spec at each end.
        let bumperPad = Float(VelvetPackStore.number("traffic.bumperPad", 0.22))
        let halfWidth = Float(VelvetPackStore.number("traffic.halfWidth", 0.98))
        return cars.map { car in
            Collider.box(
                minX: car.x - car.length / 2 - bumperPad,
                maxX: car.x + car.length / 2 + bumperPad,
                minZ: car.laneZ - halfWidth,
                maxZ: car.laneZ + halfWidth)
        } + crossCars.map { car in
            Collider.box(
                minX: car.x - halfWidth,
                maxX: car.x + halfWidth,
                minZ: car.z - car.length / 2 - bumperPad,
                maxZ: car.z + car.length / 2 + bumperPad)
        } + polyCars.map { car in
            Collider.obb(
                cx: car.x, cz: car.z,
                halfW: halfWidth,
                halfD: car.length / 2 + bumperPad,
                yaw: car.yaw)
        } + parkedColliders
    }

    /// Oriented-box push-out: the player cannot stand
    /// inside any moving boulevard or cross-street car.
    func resolve(_ position: SIMD3<Float>) -> SIMD3<Float> {
        var result = position
        for car in cars {
            let dx = result.x - car.x
            let dz = result.z - car.laneZ
            let halfLength = car.length / 2 + Float(VelvetPackStore.number("traffic.collisionPadding", 0.38))
            let halfWidth: Float = Float(VelvetPackStore.number("traffic.halfWidth", 0.98)) + Float(VelvetPackStore.number("traffic.collisionPadding", 0.38))
            guard abs(dx) < halfLength, abs(dz) < halfWidth
            else { continue }
            let pushX = halfLength - abs(dx)
            let pushZ = halfWidth - abs(dz)
            if pushZ <= pushX {
                result.z = car.laneZ
                    + (dz >= 0 ? halfWidth : -halfWidth)
            } else {
                result.x = car.x
                    + (dx >= 0 ? halfLength : -halfLength)
            }
        }
        for car in crossCars {
            let dx = result.x - car.x
            let dz = result.z - car.z
            let halfWidth: Float = Float(VelvetPackStore.number("traffic.halfWidth", 0.98)) + Float(VelvetPackStore.number("traffic.collisionPadding", 0.38))
            let halfLength = car.length / 2 + Float(VelvetPackStore.number("traffic.collisionPadding", 0.38))
            guard abs(dx) < halfWidth, abs(dz) < halfLength
            else { continue }
            let pushX = halfWidth - abs(dx)
            let pushZ = halfLength - abs(dz)
            if pushX <= pushZ {
                result.x = car.x
                    + (dx >= 0 ? halfWidth : -halfWidth)
            } else {
                result.z = car.z
                    + (dz >= 0 ? halfLength : -halfLength)
            }
        }
        for car in polyCars {
            let pushed = Collider.obb(
                cx: car.x, cz: car.z,
                halfW: Float(VelvetPackStore.number("traffic.halfWidth", 0.98)) + Float(VelvetPackStore.number("traffic.collisionPadding", 0.38)),
                halfD: car.length / 2 + Float(VelvetPackStore.number("traffic.collisionPadding", 0.38)),
                yaw: car.yaw)
                .pushOut(
                    SIMD2<Float>(result.x, result.z),
                    radius: 0.34)
            result.x = pushed.x
            result.z = pushed.y
        }
        result.y = position.y
        return result
    }

    // MARK: - Update

    /// Advances traffic. trafficGreen is the east-west
    /// phase from CityEnvironmentController. Audio hooks
    /// fire honk and pass-by at the player. Every vehicle
    /// yields and hard-stops for the player, all street
    /// NPCs, the player's car, and intersecting vehicles.
    func update(dt: Float, venue: Venue,
                playerPosition: SIMD3<Float>,
                daylight: Float, trafficGreen: Bool,
                audio: CityAudio?,
                playerCarPosition: SIMD3<Float>? = nil,
                npcPositions: [SIMD3<Float>] = [],
                cameraYaw: Float = 0) {
        root.isEnabled = venue == .street
            && (!cars.isEmpty || !crossCars.isEmpty
                || !polyCars.isEmpty
                || !parkedColliders.isEmpty)
        guard venue == .street, !cars.isEmpty else { return }
        let night = 1 - daylight
        let followGap = Float(VelvetPackStore.number("traffic.followGap", 10))
        let followStopGap = Float(VelvetPackStore.number("traffic.followStopGap", 2.4))
        let followEmergencyGap = Float(VelvetPackStore.number("traffic.followEmergencyGap", 1.2))
        let redApproach = Float(VelvetPackStore.number("traffic.redApproachDistance", 14))
        let obstacleAhead = Float(VelvetPackStore.number("traffic.obstacleAheadDistance", 13))
        let emergencyRate = Float(VelvetPackStore.number("traffic.emergencyBrakeRate", 24.0))
        let brakeRate = Float(VelvetPackStore.number("traffic.brakeRate", 11.5))
        let accelRate = Float(VelvetPackStore.number("traffic.accelerationRate", 2.4))
        let honkEnabled = VelvetPackStore.flag(
            "traffic.honkEnabled", true)

        // Build shared pedestrian + vehicle obstacle list once per frame.
        var obstacles: [(x: Float, z: Float, halfLength: Float, lateral: Float, isPlayer: Bool)] = [
            (playerPosition.x, playerPosition.z, 0.55, 1.85, true)
        ]
        if let pc = playerCarPosition {
            obstacles.append((pc.x, pc.z, 2.75, 2.25, true))
        }
        for npc in npcPositions {
            obstacles.append((npc.x, npc.z, 0.55, 1.85, false))
        }
        for cross in crossCars where cross.z > 2.0 && cross.z < 19.0 {
            obstacles.append((cross.x, cross.z, 1.35, 2.4, false))
        }

        for index in cars.indices {
            var car = cars[index]
            car.honkCooldown = max(0, car.honkCooldown - dt)

            // Target speed: cruise, limited by the car
            // ahead in this lane, the intersection stop
            // line on red, and any pedestrian or car ahead.
            var target = car.cruiseSpeed
            var emergencyStop = false
            var brakingForPlayer = false
            for other in cars where other.direction == car.direction
                && other.x != car.x {
                let gap = (other.x - car.x) * car.direction
                    - (other.length + car.length) / 2
                if gap > -0.5 && gap < followGap {
                    target = min(target,
                                 max(0, other.speed * gap / followGap))
                    if gap < followStopGap { target = 0 }
                    if gap < followEmergencyGap { emergencyStop = true }
                }
            }
            let stopLines: [Float] = car.direction > 0 ? Self.eastboundStopXs : Self.westboundStopXs
            var toStop: Float = .infinity
            for stopX in stopLines {
                let distance: Float = (stopX - car.x) * car.direction - car.length / 2
                if distance > -0.6 && distance < toStop {
                    toStop = distance
                }
            }
            if !trafficGreen && toStop < redApproach {
                target = min(target, max(0, toStop * 0.55))
                if toStop < 0.45 { target = 0 }
            }
            // Brake firmly for the player, every NPC, the
            // owned car, and any cross-street vehicle in
            // the intersection: traffic never drives into anyone.
            for obstacle in obstacles {
                let ahead = (obstacle.x - car.x)
                    * car.direction - car.length / 2
                    - obstacle.halfLength
                let lateral = abs(obstacle.z - car.laneZ)
                if ahead > -0.8 && ahead < obstacleAhead
                    && lateral < obstacle.lateral {
                    target = min(target, max(0, ahead * Float(VelvetPackStore.number("traffic.obstacleBrakeFactor", 0.45))))
                    if ahead < Float(VelvetPackStore.number("traffic.obstacleStopDistance", 2.2)) { target = 0 }
                    if ahead < Float(VelvetPackStore.number("traffic.obstacleEmergencyDistance", 1.4)) { emergencyStop = true }
                    if obstacle.isPlayer && car.speed > 2.2
                        && target < car.speed - 1.2 {
                        brakingForPlayer = true
                    }
                }
            }

            // Responsive braking and smooth acceleration; brake lights follow deceleration.
            let rate: Float = emergencyStop ? emergencyRate : (target < car.speed ? brakeRate : accelRate)
            let oldSpeed = car.speed
            if emergencyStop {
                car.speed = 0
            } else {
                car.speed += max(-rate * dt,
                                 min(rate * dt, target - car.speed))
                car.speed = max(0, car.speed)
            }
            let braking = car.speed < oldSpeed - 0.02 || emergencyStop
            if car.lastBraking != braking {
                car.lastBraking = braking
                for brake in car.brakeLights {
                    brake.model?.materials = [UnlitMaterial(color:
                        braking
                        ? UIColor(red: 1.0, green: 0.08, blue: 0.05, alpha: 1)
                        : UIColor(red: 0.55, green: 0.03, blue: 0.03, alpha: 1))]
                }
            }
            if honkEnabled && brakingForPlayer && car.honkCooldown <= 0 {
                let dist = simd_distance(
                    SIMD2<Float>(car.x, car.laneZ),
                    SIMD2<Float>(playerPosition.x, playerPosition.z))
                audio?.honk(
                    volume: max(0.18, min(0.92, 16 / max(dist, 1))),
                    pan: Self.stereoPan(
                        from: playerPosition,
                        to: SIMD3<Float>(car.x, 0, car.laneZ),
                        cameraYaw: cameraYaw),
                    distance: dist,
                    urgent: true)
                car.honkCooldown = Float(VelvetPackStore.number("traffic.honkCooldown", 2.5))
            }

            car.x += car.direction * car.speed * dt
            // Player-proximity traffic bubble: recycle distant cars (>260 m away)
            // smoothly onto the nearest active Miami east-west corridor so Biscayne Blvd,
            // MacArthur Causeway I-395, Venetian Causeway, and Brickell stay lively at zero extra RAM.
            let activeRoad = Self.nearestEastWestCorridor(for: playerPosition)
            let targetLaneZ = car.direction > 0
                ? activeRoad.centreZ + 2.2
                : activeRoad.centreZ - 2.2
            let distToPlayerX = abs(car.x - playerPosition.x)
            let distToPlayerZ = abs(car.laneZ - playerPosition.z)
            if distToPlayerX > 260 || distToPlayerZ > 180 || car.x > activeRoad.maxX || car.x < activeRoad.minX {
                let spawnOffset: Float = (index % 2 == 0 ? 1 : -1) * (135 + Float(index % 5) * 24)
                let candidateX = min(max(playerPosition.x + spawnOffset, activeRoad.minX + 12), activeRoad.maxX - 12)
                let crowded = cars.enumerated().contains { otherIdx, other in
                    otherIdx != index
                        && abs(other.laneZ - targetLaneZ) < 1.5
                        && abs(other.x - candidateX) < 18
                }
                if !crowded && abs(candidateX - playerPosition.x) > 65 {
                    car.x = candidateX
                    car.laneZ = targetLaneZ
                    car.speed = car.cruiseSpeed
                    car.passedPlayer = false
                } else {
                    if car.x > maxX { car.x = minX }
                    if car.x < minX { car.x = maxX }
                }
            }

            // Pass-by whoosh as the car crosses the player.
            let crossed = (playerPosition.x - car.x) * car.direction
            if crossed > 0 && !car.passedPlayer && car.speed > 3 {
                car.passedPlayer = true
                let dist = simd_distance(
                    SIMD2<Float>(car.x, car.laneZ),
                    SIMD2<Float>(playerPosition.x, playerPosition.z))
                if dist < Float(VelvetPackStore.number("traffic.passByDistance", 16)) {
                    audio?.carPass(
                        volume: max(0.12, min(0.82, 9 / max(dist, 1))),
                        pan: Self.stereoPan(
                            from: playerPosition,
                            to: SIMD3<Float>(car.x, 0, car.laneZ),
                            cameraYaw: cameraYaw),
                        distance: dist)
                }
            } else if crossed < -6 {
                car.passedPlayer = false
            }

            // Wheels roll from road speed around their axle.
            let radius = max(car.wheelRadius, 0.05)
            car.wheelSpin -= car.speed / radius * dt
            if !car.wheelSpin.isFinite { car.wheelSpin = 0 }
            let rollAngle = car.wheelSpin
                * VelvetPackStore.config.car.wheelRollSign
            for wheel in car.wheels {
                wheel.apply(rollAngle: rollAngle)
            }

            if let head = car.headlight {
                // Cap live headlights: only nearby cars at
                // night carry a real point light. Intensity
                // writes are bucketed so the component is
                // not rebuilt every frame.
                let headDistance: Float = abs(car.x - playerPosition.x)
                let lit = VelvetPackStore.flag("traffic.headlightsEnabled", true) && night > Float(VelvetPackStore.number("traffic.headlightNightThreshold", 0.35)) && headDistance < Float(VelvetPackStore.number("traffic.headlightDistance", 38))
                head.isEnabled = lit
                if lit {
                    let bucket = Int((night * 8).rounded())
                    if car.lastHeadlightBucket != bucket {
                        car.lastHeadlightBucket = bucket
                        head.components.set(PointLightComponent(
                            color: UIColor(red: 1.0, green: 0.93,
                                           blue: 0.78, alpha: 1),
                            intensity: Float(VelvetPackStore.number("traffic.headlightBaseIntensity", 60)) + Float(VelvetPackStore.number("traffic.headlightIntensity", 1100)) * night,
                            attenuationRadius: Float(VelvetPackStore.number("traffic.headlightRadius", 10))))
                    }
                }
            }
            place(car)
            cars[index] = car
        }
        updateCrossTraffic(dt: dt, playerPosition: playerPosition,
                           playerCarPosition: playerCarPosition,
                           npcPositions: npcPositions,
                           trafficGreen: trafficGreen,
                           audio: audio, cameraYaw: cameraYaw)
        updatePolyTraffic(dt: dt,
                          playerPosition: playerPosition,
                          playerCarPosition: playerCarPosition,
                          npcPositions: npcPositions)
    }

    // MARK: - Polyline (diagonal) traffic

    /// Arc-length follower on a manifest road polyline:
    /// state is polyline + s + direction, lane offset is
    /// right-hand, heading/pitch come from the tangent and
    /// bridge gradient. Same braking rules as cross
    /// traffic, in heading space.
    private struct PolyCar {
        var entity: Entity
        var wheels: [AssetLoader.WheelRig] = []
        var wheelSpin: Float = 0
        var polyIndex: Int
        var s: Float
        var direction: Float
        var speed: Float
        var cruise: Float
        var length: Float
        var x: Float = 0
        var z: Float = 0
        var yaw: Float = 0
    }

    private func spawnPolyTraffic() {
        let generation = loadGeneration
        // Diagonal traffic drives every manifest
        // polyline except the MIA runway: boulevards,
        // causeways, arterials, expressway and the
        // local diagonals (Grove winding streets, The
        // Roads, Gables circles, Key Biscayne lanes).
        // Spawn spreads one car per road first, then
        // the opposite direction, and updatePolyTraffic
        // relocates far cars onto roads near the
        // player, so the same cap covers all districts.
        let polys = Self.polyTrafficRoads
        guard !polys.isEmpty,
              VelvetPackStore.flag(
                "traffic.polylineEnabled", true)
        else { return }
        let cap = max(0, Int(VelvetPackStore.number(
            "traffic.polylineMaxCars", 10)))
        Task { @MainActor in
            let kinds = ["luxury-sedan", "supercar",
                         "luxury-suv", "taxi",
                         "convertible-luxury"]
                .filter { !VelvetPackStore.isBannedCar($0) }
            guard !kinds.isEmpty else { return }
            var made = 0
            for direction: Float in [1, -1] {
                for (index, poly) in polys.enumerated() {
                    guard made < cap,
                          generation == self.loadGeneration
                    else { return }
                    let kind = kinds[
                        made % kinds.count]
                    guard let model =
                        await AssetLoader.loadCarInstance(
                            named: "traffic-\(kind)"),
                          generation == self.loadGeneration
                    else { continue }
                    RenderPolish.preserveCarPaint(
                        model, kind: kind, seed: made * 13)
                    let holder = Entity()
                    holder.name = "polyTraffic_\(made)"
                    holder.addChild(model)
                    let wheels = AssetLoader
                        .collectWheelRigs(in: holder)
                    let total = poly.totalLength
                    let startS = total
                        * (0.18 + 0.22 * Float(made % 4))
                    var car = PolyCar(
                        entity: holder, wheels: wheels,
                        polyIndex: index, s: startS,
                        direction: direction, speed: 7.5,
                        cruise: 7.5
                            + Float(made % 3) * 0.8,
                        length: 4.8)
                    self.placePolyCar(&car)
                    self.root.addChild(holder)
                    self.polyCars.append(car)
                    made += 1
                }
            }
        }
    }

    private static let polyTrafficRoads:
        [CityRoadPolyline] = CityMap.roadPolylines.filter {
            $0.kind != "runway"
        }

    private func placePolyCar(_ car: inout PolyCar) {
        let poly = Self.polyTrafficRoads[car.polyIndex]
        let sample = poly.sample(at: car.s)
        let forward = sample.tangent * car.direction
        // Right-hand lane: right of forward in xz.
        let right = SIMD2<Float>(-forward.y, forward.x)
        let lane = min(2.6, poly.halfWidth - 1.2)
        let pos = sample.position + right * lane
        car.x = pos.x
        car.z = pos.y
        car.yaw = atan2(forward.x, forward.y)
        let y = CityMap.bridgeHeight(x: car.x, z: car.z)
        car.entity.position = SIMD3<Float>(
            car.x, y > 0.01 ? y + 0.05 : 0, car.z)
        let pitch = CityMap.bridgePitch(
            x: car.x, z: car.z,
            forwardX: forward.x, forwardZ: forward.y)
        // Car model forward is +x at yaw 0 (boulevard
        // eastbound); convert heading to that frame.
        let modelYaw = atan2(-forward.y, forward.x)
        let qYaw = simd_quatf(
            angle: modelYaw, axis: SIMD3<Float>(0, 1, 0))
        let qPitch = simd_quatf(
            angle: pitch, axis: SIMD3<Float>(0, 0, 1))
        car.entity.orientation = qYaw * qPitch
    }

    private func updatePolyTraffic(
        dt: Float, playerPosition: SIMD3<Float>,
        playerCarPosition: SIMD3<Float>?,
        npcPositions: [SIMD3<Float>]
    ) {
        guard !polyCars.isEmpty else { return }
        var obstacles: [SIMD2<Float>] = [
            SIMD2<Float>(playerPosition.x, playerPosition.z)
        ]
        if let pc = playerCarPosition {
            obstacles.append(SIMD2<Float>(pc.x, pc.z))
        }
        for npc in npcPositions {
            obstacles.append(SIMD2<Float>(npc.x, npc.z))
        }
        for index in polyCars.indices {
            var car = polyCars[index]
            // District coverage at fixed budget: a car
            // far from the player reassigns to the
            // nearest polyline road, entering 70-150 m
            // away so it never pops in on camera. One
            // relocation check per car per frame over
            // ~39 roads is cheap; most cars are near.
            let distToPlayer = hypot(
                car.x - playerPosition.x,
                car.z - playerPosition.z)
            if distToPlayer > 520 {
                var bestIndex: Int?
                var bestS: Float = 0
                var bestDist: Float = 300
                for (pi, road) in Self.polyTrafficRoads
                    .enumerated() {
                    let dist = road.distanceToCenterline(
                        x: playerPosition.x,
                        z: playerPosition.z)
                    if dist < bestDist {
                        bestDist = dist
                        bestIndex = pi
                        bestS = road.nearestArcLength(
                            x: playerPosition.x,
                            z: playerPosition.z)
                    }
                }
                if let bestIndex {
                    let road = Self.polyTrafficRoads[bestIndex]
                    car.polyIndex = bestIndex
                    car.direction = index % 2 == 0 ? 1 : -1
                    let entry = bestS + car.direction
                        * Float(80 + (index % 4) * 22)
                    car.s = min(max(entry, 4),
                                max(4, road.totalLength - 4))
                    car.speed = car.cruise
                    placePolyCar(&car)
                }
            }
            let poly = Self.polyTrafficRoads[car.polyIndex]
            let sample = poly.sample(at: car.s)
            let forward = sample.tangent * car.direction
            var target = car.cruise
            // Brake for people/player car ahead in lane.
            for obstacle in obstacles {
                let rel = obstacle
                    - SIMD2<Float>(car.x, car.z)
                let ahead = simd_dot(rel, forward)
                    - car.length / 2
                let lateral = abs(
                    simd_dot(rel,
                             SIMD2<Float>(-forward.y,
                                          forward.x)))
                if ahead > -0.8, ahead < 13, lateral < 1.9 {
                    target = min(target,
                                 max(0, ahead * 0.45))
                    if ahead < 2.2 { target = 0 }
                }
            }
            // Follow same-polyline, same-direction cars.
            for other in polyCars
            where other.polyIndex == car.polyIndex
                && other.direction == car.direction
                && other.s != car.s {
                var gap = (other.s - car.s) * car.direction
                if gap < 0 { gap += poly.totalLength }
                if gap > 0, gap < 16 {
                    target = min(
                        target,
                        max(0, (gap - 7) * 0.6))
                }
            }
            let rate: Float = target < car.speed ? 11.0 : 2.6
            car.speed += max(-rate * dt,
                             min(rate * dt,
                                 target - car.speed))
            car.speed = max(0, car.speed)
            car.s += car.direction * car.speed * dt
            let total = poly.totalLength
            if car.s > total { car.s -= total }
            if car.s < 0 { car.s += total }
            placePolyCar(&car)
            car.wheelSpin -= car.speed / 0.35 * dt
            if !car.wheelSpin.isFinite { car.wheelSpin = 0 }
            let roll = car.wheelSpin
                * VelvetPackStore.config.car.wheelRollSign
            for wheel in car.wheels {
                wheel.apply(rollAngle: roll, steerAngle: 0)
            }
            polyCars[index] = car
        }
    }

    private struct CrossCar {
        var entity: Entity
        var wheels: [AssetLoader.WheelRig] = []
        var wheelSpin: Float = 0
        var x: Float
        var z: Float
        var direction: Float
        var speed: Float
        var cruise: Float
        var length: Float
        var honkCooldown: Float = 0
        var passedPlayer = false
    }

    /// North-south traffic on Dining Row (x = -60) and Stadium (x = 22)
    /// avenues using true right-hand lanes: south (+z) on west lane, north (-z) on east lane.
    private func spawnCrossTraffic() {
        let generation = loadGeneration
        Task { @MainActor in
            // Built inside the task: an array of tuples
            // is not Sendable, so capturing it (and its
            // iterator) in this @Sendable closure fails
            // strict concurrency checking.
            let authored: [(x: Float, z: Float, dir: Float, cruise: Float, kind: String)] = [
                (Self.southboundLaneX, -48, 1, 7.0, "luxury-sedan"),
                (Self.northboundLaneX, 54, -1, 6.8, "supercar"),
                (Self.stadiumSouthLaneX, -70, 1, 6.8, "luxury-suv"),
                (Self.stadiumNorthLaneX, 62, -1, 6.6, "luxury-sedan")
            ]
            // spawnTables["crossTraffic"] / traffic.crossKinds
            // cycle kinds (and spawn speeds) over the four
            // authored avenue slots; traffic.crossMaxCars
            // caps the result (authored: 4).
            let crossScale = Float(VelvetPackStore.number(
                "traffic.crossCruiseScale", 1))
            let crossCap = max(0, Int(VelvetPackStore.number(
                "traffic.crossMaxCars", Double(authored.count))))
            let table = VelvetPackStore.config
                .spawnTables["crossTraffic"] ?? []
            var specs: [(x: Float, z: Float, dir: Float, cruise: Float, kind: String)] = []
            if !table.isEmpty {
                for entry in table.sorted(by: {
                    Double($0.weight ?? 0) > Double($1.weight ?? 0)
                }) {
                    guard let kind = Self.spawnKind(entry)
                    else { continue }
                    for _ in 0..<max(1, Int(entry.count ?? 1)) {
                        let slot = authored[specs.count % authored.count]
                        let cruise = Double(entry.speed ?? 0) > 0
                            ? Float(entry.speed ?? 0) : slot.cruise
                        specs.append((slot.x, slot.z, slot.dir,
                                      cruise * crossScale, kind))
                        if specs.count >= crossCap { break }
                    }
                    if specs.count >= crossCap { break }
                }
            } else {
                let kinds = VelvetPackStore.list(
                    "traffic.crossKinds", []).filter {
                    !$0.contains("coupe")
                        && !VelvetPackStore.isBannedCar($0)
                }
                specs = authored.enumerated().map { index, slot in
                    (slot.x, slot.z, slot.dir,
                     slot.cruise * crossScale,
                     kinds.isEmpty ? slot.kind
                        : kinds[index % kinds.count])
                }
                specs = Array(specs.prefix(crossCap))
            }
            guard VelvetPackStore.flag(
                "traffic.crossEnabled", true) else { return }
            for (index, spec) in specs.enumerated() {
                guard generation == self.loadGeneration else { return }
                guard let model = await AssetLoader.loadCarInstance(
                    named: "traffic-\(spec.kind)"),
                      generation == self.loadGeneration else { continue }
                RenderPolish.preserveCarPaint(
                    model, kind: spec.kind, seed: index * 7)
                let holder = Entity()
                holder.name = "crossTraffic_\(index)"
                holder.addChild(model)
                let crossWheels = AssetLoader.collectWheelRigs(in: holder)
                holder.position = SIMD3<Float>(spec.x, 0, spec.z)
                holder.orientation = simd_quatf(
                    angle: spec.dir > 0 ? -.pi / 2 : .pi / 2,
                    axis: SIMD3<Float>(0, 1, 0))
                self.root.addChild(holder)
                self.crossCars.append(CrossCar(
                    entity: holder, wheels: crossWheels,
                    x: spec.x, z: spec.z,
                    direction: spec.dir, speed: spec.cruise,
                    cruise: spec.cruise, length: 4.6,
                    honkCooldown: Float(index) * 0.4,
                    passedPlayer: false))
            }
        }
    }

    private func updateCrossTraffic(dt: Float,
                                    playerPosition: SIMD3<Float>,
                                    playerCarPosition: SIMD3<Float>?,
                                    npcPositions: [SIMD3<Float>],
                                    trafficGreen: Bool,
                                    audio: CityAudio?,
                                    cameraYaw: Float) {
        let nsGreen = !trafficGreen
        var obstacles: [(x: Float, z: Float, halfLength: Float, lateral: Float, isPlayer: Bool)] = [
            (playerPosition.x, playerPosition.z, 0.55, 1.9, true)
        ]
        if let pc = playerCarPosition {
            obstacles.append((pc.x, pc.z, 2.5, 2.3, true))
        }
        for npc in npcPositions {
            obstacles.append((npc.x, npc.z, 0.55, 1.9, false))
        }
        for bCar in cars {
            obstacles.append((bCar.x, bCar.laneZ, 1.35, bCar.length * 0.5 + 1.2, false))
        }

        for index in crossCars.indices {
            var car = crossCars[index]
            car.honkCooldown = max(0, car.honkCooldown - dt)
            var target = car.cruise
            var emergencyStop = false
            var brakingForPlayer = false

            // Stop cleanly BEFORE Velvet Strip (never mid-intersection!) when light is red.
            if !nsGreen {
                let stopOffset = Float(VelvetPackStore.number("traffic.crossStopOffset", 3.2))
                let stopZ: Float = car.direction > 0
                    ? CityMap.boulevard.minZ - stopOffset
                    : CityMap.boulevard.maxZ + stopOffset
                let toStop = (stopZ - car.z) * car.direction - car.length / 2
                if toStop > -0.5 && toStop < Float(VelvetPackStore.number("traffic.crossRedApproachDistance", 14)) {
                    target = min(target, max(0, toStop * 0.5))
                    if toStop < Float(VelvetPackStore.number("traffic.crossStopDistance", 0.6)) { target = 0 }
                }
            }

            // Brake and hard-stop for player, every NPC, owned car, and boulevard traffic.
            for obstacle in obstacles {
                let ahead = (obstacle.z - car.z) * car.direction
                    - car.length / 2 - obstacle.halfLength
                let lateral = abs(obstacle.x - car.x)
                if ahead > -0.8 && ahead < Float(VelvetPackStore.number("traffic.crossObstacleAheadDistance", 12)) && lateral < obstacle.lateral {
                    target = min(target, max(0, ahead * 0.45))
                    if ahead < Float(VelvetPackStore.number("traffic.obstacleStopDistance", 2.2)) { target = 0 }
                    if ahead < Float(VelvetPackStore.number("traffic.obstacleEmergencyDistance", 1.4)) { emergencyStop = true }
                    if obstacle.isPlayer && car.speed > 2.2 {
                        brakingForPlayer = true
                    }
                }
            }

            if emergencyStop {
                car.speed = 0
            } else {
                let rate: Float = target < car.speed ? Float(VelvetPackStore.number("traffic.crossBrakeRate", 11.0)) : Float(VelvetPackStore.number("traffic.crossAccelerationRate", 2.6))
                car.speed += max(-rate * dt, min(rate * dt, target - car.speed))
                car.speed = max(0, car.speed)
            }
            car.z += car.direction * car.speed * dt
            // Keep north-south avenue traffic active
            // around the player in every district: the
            // two manifest NS avenues nearest the player
            // whose span covers the player, right-hand
            // lanes (southbound west, northbound east).
            // Falls back to the Brickell/Biscayne pair
            // where no avenue covers the player (Key
            // Biscayne, Grove diagonals: polyline cars
            // carry those roads).
            let covering = CityMap.northSouthRoads.filter {
                playerPosition.z >= $0.minZ - 40
                    && playerPosition.z <= $0.maxZ + 40
            }.sorted {
                abs($0.x - playerPosition.x)
                    < abs($1.x - playerPosition.x)
            }
            let lanePair: (southX: Float, northX: Float)
            if covering.count >= 2 {
                let road = covering[index % 2]
                lanePair = (road.x - 2.6, road.x + 2.6)
            } else if covering.count == 1 {
                lanePair = (covering[0].x - 2.6,
                            covering[0].x + 2.6)
            } else {
                lanePair = index % 2 == 0
                    ? (Self.southboundLaneX, Self.northboundLaneX)
                    : (Self.stadiumSouthLaneX, Self.stadiumNorthLaneX)
            }
            let desiredX = car.direction > 0 ? lanePair.southX : lanePair.northX
            let zMinBound: Float = minZ
            let zMaxBound: Float = maxZ
            if abs(car.x - desiredX) > 20 || abs(car.z - playerPosition.z) > 260
                || car.z > zMaxBound || car.z < zMinBound {
                let offset: Float = (index % 2 == 0 ? -1 : 1) * (120 + Float(index % 4) * 28)
                let candZ = min(max(playerPosition.z + offset, zMinBound + 16), zMaxBound - 16)
                if abs(candZ - playerPosition.z) > 65 {
                    car.x = desiredX
                    car.z = candZ
                    car.speed = car.cruise
                    car.passedPlayer = false
                } else {
                    if car.z > zMaxBound { car.z = zMinBound }
                    if car.z < zMinBound { car.z = zMaxBound }
                }
            }
            let crossY = CityMap.bridgeHeight(x: car.x, z: car.z)
            car.entity.position = SIMD3<Float>(car.x, crossY > 0.01 ? crossY + 0.05 : 0, car.z)
            let crossPitch = CityMap.bridgePitch(
                x: car.x, z: car.z,
                forwardX: 0, forwardZ: car.direction)
            let crossYaw = simd_quatf(
                angle: car.direction > 0 ? -.pi / 2 : .pi / 2,
                axis: SIMD3<Float>(0, 1, 0))
            let crossPitchQ = simd_quatf(
                angle: crossPitch,
                axis: SIMD3<Float>(0, 0, 1))
            car.entity.orientation = crossYaw * crossPitchQ
            // Rigged wheels: roll from road speed, front
            // pair steers into the intersection approach.
            car.wheelSpin -= car.speed / Float(VelvetPackStore.number("traffic.crossWheelRadius", 0.35)) * dt
            if !car.wheelSpin.isFinite { car.wheelSpin = 0 }
            let rollAngle = car.wheelSpin
                * VelvetPackStore.config.car.wheelRollSign
            let steerAngle: Float = car.speed > 0.5 && !nsGreen ? Float(VelvetPackStore.number("traffic.crossSteerAngle", 0.12)) : 0
            for wheel in car.wheels {
                wheel.apply(rollAngle: rollAngle,
                            steerAngle: steerAngle)
            }

            let dist = simd_distance(
                SIMD2<Float>(car.x, car.z),
                SIMD2<Float>(playerPosition.x, playerPosition.z))
            let pan = Self.stereoPan(
                from: playerPosition,
                to: SIMD3<Float>(car.x, 0, car.z),
                cameraYaw: cameraYaw)
            if VelvetPackStore.flag("traffic.honkEnabled", true)
                && brakingForPlayer && car.honkCooldown <= 0 {
                audio?.honk(
                    volume: max(0.16, min(0.88, 15 / max(dist, 1))),
                    pan: pan, distance: dist, urgent: true)
                car.honkCooldown = Float(VelvetPackStore.number("traffic.crossHonkCooldown", 2.8))
            }
            let crossed = (playerPosition.z - car.z) * car.direction
            if crossed > 0 && !car.passedPlayer && car.speed > 3 {
                car.passedPlayer = true
                if dist < 16 {
                    audio?.carPass(
                        volume: max(0.12, min(0.80, 9 / max(dist, 1))),
                        pan: pan, distance: dist)
                }
            } else if crossed < -6 {
                car.passedPlayer = false
            }
            crossCars[index] = car
        }
    }

    /// Selects the nearest major Miami east-west corridor to keep traffic
    /// flowing around the player in Downtown, Brickell, Wynwood, Causeways, and South Beach.
    private static func nearestEastWestCorridor(for position: SIMD3<Float>) -> CityRect {
        var best = CityMap.boulevard
        var bestDist = abs(position.z - best.centreZ)
        for road in CityMap.eastWestRoads {
            guard road.width >= 400,
                  position.x >= road.minX - 180 && position.x <= road.maxX + 180 else { continue }
            let d = abs(position.z - road.centreZ)
            if d < bestDist {
                bestDist = d
                best = road
            }
        }
        return best
    }

    /// Stereo pan from the listener to a world point,
    /// using camera yaw so left/right matches the view.
    private static func stereoPan(from listener: SIMD3<Float>,
                                  to source: SIMD3<Float>,
                                  cameraYaw: Float) -> Float {
        let dx = source.x - listener.x
        let dz = source.z - listener.z
        let rightX = cos(cameraYaw)
        let rightZ = -sin(cameraYaw)
        let lateral = dx * rightX + dz * rightZ
        return min(max(lateral / 14, -1), 1)
    }

}
