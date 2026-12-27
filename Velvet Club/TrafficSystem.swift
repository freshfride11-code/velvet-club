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
        var wheels: [(entity: Entity, base: simd_quatf)] = []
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
    static let eastboundLaneZ: Float = 12.7
    static let westboundLaneZ: Float = 8.3
    // Stop lines derived directly from CityMap.northSouthCentres so every
    // car stops cleanly before the zebra crosswalks, never mid-block.
    static let eastboundStopXs: [Float] = CityMap.northSouthCentres.map {
        $0 - CityMap.northSouthHalfWidth - 3.4
    }
    static let westboundStopXs: [Float] = CityMap.northSouthCentres.map {
        $0 + CityMap.northSouthHalfWidth + 3.4
    }
    // Boulevard traffic wraps just past both city ends.
    private let minX: Float = -258
    private let maxX: Float = 262
    private let minZ: Float = -176
    private let maxZ: Float = 172
    // Right-hand north-south lanes on x = -60 and x = 22 avenues.
    // Heading north (-z) rides east side (+2.6); heading south (+z) rides west side (-2.6).
    static let northboundLaneX: Float = -57.4
    static let southboundLaneX: Float = -62.6
    static let stadiumNorthLaneX: Float = 24.6
    static let stadiumSouthLaneX: Float = 19.4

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
        parkedColliders = []
        nextMovingIndex = 0
        nextParkedIndex = 0
        loadingWave = false
        fullyLoaded = false
        root.isEnabled = false
        CarPaintShader.clearCache()
        AssetLoader.purgeCarCache()
    }

    func refreshCarMaterials(clearcoatFlake: Bool, dynamicReflections: Bool) {
        CarPaintShader.apply(
            to: root,
            clearcoatFlake: clearcoatFlake,
            dynamicReflections: dynamicReflections,
            isHeroCar: false
        )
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

    private static let movingSpecs: [MovingSpec] = [
        MovingSpec(kind: "supercar", direction: -1, x: 24,
                   cruise: 10.6, length: 4.70, wheelRadius: 0.35),
        MovingSpec(kind: "coupe", direction: 1, x: -16,
                   cruise: 10.2, length: 4.65, wheelRadius: 0.34),
        MovingSpec(kind: "luxury-sedan", direction: 1, x: 14,
                   cruise: 8.4, length: 5.10, wheelRadius: 0.355),
        MovingSpec(kind: "convertible-luxury", direction: -1, x: -12,
                   cruise: 9.2, length: 4.75, wheelRadius: 0.35),
        MovingSpec(kind: "luxury-suv", direction: 1, x: -42,
                   cruise: 8.0, length: 5.20, wheelRadius: 0.42),
        MovingSpec(kind: "sedan-executive", direction: -1, x: 54,
                   cruise: 8.6, length: 5.05, wheelRadius: 0.355),
        MovingSpec(kind: "taxi-suv", direction: 1, x: 46,
                   cruise: 8.4, length: 4.95, wheelRadius: 0.38),
        MovingSpec(kind: "police-suv", direction: -1, x: 92,
                   cruise: 9.0, length: 5.05, wheelRadius: 0.39),
        MovingSpec(kind: "race", direction: -1, x: -46,
                   cruise: 10.4, length: 4.70, wheelRadius: 0.35),
        MovingSpec(kind: "bus", direction: 1, x: 82,
                   cruise: 6.8, length: 10.2, wheelRadius: 0.46),
        MovingSpec(kind: "sedan-sport", direction: 1, x: -82,
                   cruise: 9.4, length: 4.70, wheelRadius: 0.35),
        MovingSpec(kind: "suv-electric", direction: -1, x: -78,
                   cruise: 8.4, length: 5.05, wheelRadius: 0.40),
        MovingSpec(kind: "convertible", direction: -1, x: 128,
                   cruise: 9.8, length: 4.65, wheelRadius: 0.35),
        MovingSpec(kind: "van-luxury", direction: 1, x: -148,
                   cruise: 7.8, length: 5.40, wheelRadius: 0.38),
        MovingSpec(kind: "coupe-classic", direction: 1, x: 148,
                   cruise: 8.8, length: 4.60, wheelRadius: 0.34),
        MovingSpec(kind: "pickup", direction: -1, x: 188,
                   cruise: 8.2, length: 5.20, wheelRadius: 0.42),
        MovingSpec(kind: "van-camper", direction: -1, x: -188,
                   cruise: 7.6, length: 5.10, wheelRadius: 0.38)
    ]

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
        guard !loadingWave else { return }
        loadingWave = true
        let generation = loadGeneration
        let order = Self.movingLoadOrder
        while nextMovingIndex < min(limit, order.count) {
            guard generation == loadGeneration,
                  shouldContinue() else { break }
            let spec = order[nextMovingIndex]
            breadcrumb("Street traffic "
                + "\(nextMovingIndex + 1)/\(order.count): "
                + "traffic-\(spec.kind).usdz")
            let holder = Entity()
            holder.name = "trafficCar_\(spec.kind)"
            if let model = await AssetLoader.loadCarInstance(
                named: "traffic-\(spec.kind)") {
                RenderPolish.preserveCarPaint(model)
                holder.addChild(model)
            } else {
                holder.addChild(Self.makeFallbackCar(
                    kind: spec.kind, length: spec.length,
                    wheelRadius: spec.wheelRadius))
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
        guard !loadingWave else { return }
        loadingWave = true
        let generation = loadGeneration
        // kind, x, z, yaw, length — strictly inside asphalt curb bays (z = 5.25 north, 15.75 south),
        // >= 18 m clear of every cross street, Velvet Club forecourt, and south showroom bays.
        let spots: [(String, Float, Float, Float, Float)] = [
            ("supercar", -26.0, 5.25, 0, 4.70),
            ("luxury-suv", -42.0, 5.25, 0, 5.20),
            ("sedan-executive", 40.0, 5.25, 0, 5.05),
            ("convertible-luxury", 62.0, 5.25, 0, 4.75),
            ("suv-electric", 82.0, 5.25, 0, 5.05),
            ("luxury-sedan", -82.0, 5.25, 0, 5.10),
            ("coupe", -104.0, 5.25, 0, 4.62),
            ("sedan-sport", -122.0, 5.25, 0, 4.70),
            ("supercar", 124.0, 5.25, 0, 4.70),
            ("convertible", 156.0, 5.25, 0, 4.65),
            ("taxi-suv", -168.0, 5.25, 0, 4.95),
            ("coupe-classic", 124.0, 15.75, .pi, 4.60),
            ("luxury-sedan", 156.0, 15.75, .pi, 5.10),
            ("luxury-suv", -172.0, 15.75, .pi, 5.20)
        ]
        let parkedCap = min(spots.count, DeviceProfile.budget.maxParkedCars)
        while nextParkedIndex < parkedCap {
            guard generation == loadGeneration,
                  shouldContinue() else { break }
            let spot = spots[nextParkedIndex]
            breadcrumb("Street parked "
                + "\(nextParkedIndex + 1)/\(spots.count): "
                + "traffic-\(spot.0).usdz")
            let holder = Entity()
            holder.name = "parkedCar_\(spot.0)_\(nextParkedIndex)"
            if let model = await AssetLoader.loadCarInstance(
                named: "traffic-\(spot.0)") {
                RenderPolish.preserveCarPaint(model)
                holder.addChild(model)
            } else {
                holder.addChild(Self.makeFallbackCar(
                    kind: spot.0, length: spot.4,
                    wheelRadius: 0.36))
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
            let half = (spot.4 + 0.45) / 2
            parkedColliders.append(.box(
                minX: spot.1 - half, maxX: spot.1 + half,
                minZ: spot.2 - 1.0, maxZ: spot.2 + 1.0))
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
            && nextParkedIndex >= min(14, DeviceProfile.budget.maxParkedCars)
    }

    private func collectWheels(in root: Entity, into car: inout Car) {
        func walk(_ entity: Entity) {
            if entity.name == "TrafficWheelFL"
                || entity.name == "TrafficWheelFR"
                || entity.name == "TrafficWheelRL"
                || entity.name == "TrafficWheelRR" {
                car.wheels.append((entity, entity.orientation))
            }
            for child in entity.children { walk(child) }
        }
        walk(root)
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
            intensity: 0, attenuationRadius: 10))
        car.entity.addChild(head)
        car.headlight = head
    }

    private func place(_ car: Car) {
        car.entity.position = SIMD3<Float>(car.x, 0, car.laneZ)
        car.entity.orientation = simd_quatf(
            angle: car.direction > 0 ? 0 : .pi,
            axis: SIMD3<Float>(0, 1, 0))
    }

    // MARK: - Collision interface

    /// Three circles per moving car, shared Collider form.
    var dynamicObstacles: [Collider] {
        var result: [Collider] = []
        for car in cars {
            for offset in [-1.45, 0, 1.45] as [Float] {
                result.append(.circle(
                    x: car.x + car.direction * offset,
                    z: car.laneZ, radius: 1.12))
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
        cars.map { car in
            Collider.box(
                minX: car.x - car.length / 2 - 0.22,
                maxX: car.x + car.length / 2 + 0.22,
                minZ: car.laneZ - 0.98,
                maxZ: car.laneZ + 0.98)
        } + crossCars.map { car in
            Collider.box(
                minX: car.x - 0.98,
                maxX: car.x + 0.98,
                minZ: car.z - car.length / 2 - 0.22,
                maxZ: car.z + car.length / 2 + 0.22)
        } + parkedColliders
    }

    /// Oriented-box push-out: the player cannot stand
    /// inside any moving boulevard or cross-street car.
    func resolve(_ position: SIMD3<Float>) -> SIMD3<Float> {
        var result = position
        for car in cars {
            let dx = result.x - car.x
            let dz = result.z - car.laneZ
            let halfLength = car.length / 2 + 0.38
            let halfWidth: Float = 0.98 + 0.38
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
            let halfWidth: Float = 0.98 + 0.38
            let halfLength = car.length / 2 + 0.38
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
                || !parkedColliders.isEmpty)
        guard venue == .street, !cars.isEmpty else { return }
        let night = 1 - daylight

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
                if gap > -0.5 && gap < 10 {
                    target = min(target,
                                 max(0, other.speed * gap / 10))
                    if gap < 2.4 { target = 0 }
                    if gap < 1.2 { emergencyStop = true }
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
            if !trafficGreen && toStop < 14 {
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
                if ahead > -0.8 && ahead < 13
                    && lateral < obstacle.lateral {
                    target = min(target, max(0, ahead * 0.45))
                    if ahead < 2.2 { target = 0 }
                    if ahead < 1.4 { emergencyStop = true }
                    if obstacle.isPlayer && car.speed > 2.2
                        && target < car.speed - 1.2 {
                        brakingForPlayer = true
                    }
                }
            }

            // Responsive braking and smooth acceleration; brake lights follow deceleration.
            let rate: Float = emergencyStop ? 24.0 : (target < car.speed ? 11.5 : 2.4)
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
            if brakingForPlayer && car.honkCooldown <= 0 {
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
                car.honkCooldown = 2.5
            }

            car.x += car.direction * car.speed * dt
            if car.x > maxX { car.x = minX }
            if car.x < minX { car.x = maxX }

            // Pass-by whoosh as the car crosses the player.
            let crossed = (playerPosition.x - car.x) * car.direction
            if crossed > 0 && !car.passedPlayer && car.speed > 3 {
                car.passedPlayer = true
                let dist = simd_distance(
                    SIMD2<Float>(car.x, car.laneZ),
                    SIMD2<Float>(playerPosition.x, playerPosition.z))
                if dist < 16 {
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
            let spin = simd_quatf(angle: car.wheelSpin,
                                  axis: SIMD3<Float>(0, 0, 1))
            for wheel in car.wheels {
                wheel.entity.orientation = wheel.base * spin
            }

            if let head = car.headlight {
                // Cap live headlights: only nearby cars at
                // night carry a real point light. Intensity
                // writes are bucketed so the component is
                // not rebuilt every frame.
                let headDistance: Float = abs(car.x - playerPosition.x)
                let lit = night > 0.35 && headDistance < 38
                head.isEnabled = lit
                if lit {
                    let bucket = Int((night * 8).rounded())
                    if car.lastHeadlightBucket != bucket {
                        car.lastHeadlightBucket = bucket
                        head.components.set(PointLightComponent(
                            color: UIColor(red: 1.0, green: 0.93,
                                           blue: 0.78, alpha: 1),
                            intensity: 60 + 1100 * night,
                            attenuationRadius: 10))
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
    }

    private struct CrossCar {
        var entity: Entity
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
        let specs: [(x: Float, z: Float, dir: Float, cruise: Float, kind: String)] = [
            (Self.southboundLaneX, -48, 1, 7.0, "sedan"),
            (Self.northboundLaneX, 54, -1, 6.8, "coupe"),
            (Self.stadiumSouthLaneX, -70, 1, 6.8, "suv"),
            (Self.stadiumNorthLaneX, 62, -1, 6.6, "luxury-sedan")
        ]
        let generation = loadGeneration
        Task { @MainActor in
            for (index, spec) in specs.enumerated() {
                guard generation == self.loadGeneration else { return }
                guard let model = await AssetLoader.loadCarInstance(
                    named: "traffic-\(spec.kind)"),
                      generation == self.loadGeneration else { continue }
                RenderPolish.preserveCarPaint(model)
                let holder = Entity()
                holder.name = "crossTraffic_\(index)"
                holder.addChild(model)
                holder.position = SIMD3<Float>(spec.x, 0, spec.z)
                holder.orientation = simd_quatf(
                    angle: spec.dir > 0 ? -.pi / 2 : .pi / 2,
                    axis: SIMD3<Float>(0, 1, 0))
                self.root.addChild(holder)
                self.crossCars.append(CrossCar(
                    entity: holder, x: spec.x, z: spec.z,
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
                let stopZ: Float = car.direction > 0
                    ? CityMap.boulevard.minZ - 3.2
                    : CityMap.boulevard.maxZ + 3.2
                let toStop = (stopZ - car.z) * car.direction - car.length / 2
                if toStop > -0.5 && toStop < 14 {
                    target = min(target, max(0, toStop * 0.5))
                    if toStop < 0.6 { target = 0 }
                }
            }

            // Brake and hard-stop for player, every NPC, owned car, and boulevard traffic.
            for obstacle in obstacles {
                let ahead = (obstacle.z - car.z) * car.direction
                    - car.length / 2 - obstacle.halfLength
                let lateral = abs(obstacle.x - car.x)
                if ahead > -0.8 && ahead < 12 && lateral < obstacle.lateral {
                    target = min(target, max(0, ahead * 0.45))
                    if ahead < 2.2 { target = 0 }
                    if ahead < 1.4 { emergencyStop = true }
                    if obstacle.isPlayer && car.speed > 2.2 {
                        brakingForPlayer = true
                    }
                }
            }

            if emergencyStop {
                car.speed = 0
            } else {
                let rate: Float = target < car.speed ? 11.0 : 2.6
                car.speed += max(-rate * dt, min(rate * dt, target - car.speed))
                car.speed = max(0, car.speed)
            }
            car.z += car.direction * car.speed * dt
            if car.z > maxZ { car.z = minZ }
            if car.z < minZ { car.z = maxZ }
            car.entity.position = SIMD3<Float>(car.x, 0, car.z)

            let dist = simd_distance(
                SIMD2<Float>(car.x, car.z),
                SIMD2<Float>(playerPosition.x, playerPosition.z))
            let pan = Self.stereoPan(
                from: playerPosition,
                to: SIMD3<Float>(car.x, 0, car.z),
                cameraYaw: cameraYaw)
            if brakingForPlayer && car.honkCooldown <= 0 {
                audio?.honk(
                    volume: max(0.16, min(0.88, 15 / max(dist, 1))),
                    pan: pan, distance: dist, urgent: true)
                car.honkCooldown = 2.8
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

    /// Procedural stand-in with the same nose +x contract
    /// and named wheel pivots, only if a traffic USDZ is
    /// missing from the bundle.
    private static func makeFallbackCar(
        kind: String, length: Float,
        wheelRadius: Float
    ) -> Entity {
        let root = Entity()
        let paint = kind == "race" || kind == "supercar"
            ? UIColor(red: 0.65, green: 0.05, blue: 0.05, alpha: 1)
            : kind == "suv"
            ? UIColor(red: 0.85, green: 0.86, blue: 0.88, alpha: 1)
            : UIColor(red: 0.08, green: 0.25, blue: 0.75, alpha: 1)
        let body = ModelEntity(
            mesh: .generateBox(
                size: SIMD3<Float>(length, 0.62, 1.84),
                cornerRadius: 0.12),
            materials: [SimpleMaterial(color: paint, roughness: 0.25,
                                       isMetallic: true)])
        body.position = SIMD3<Float>(0, 0.55, 0)
        root.addChild(body)
        let cabin = ModelEntity(
            mesh: .generateBox(size: SIMD3<Float>(2.3, 0.55, 1.62),
                               cornerRadius: 0.14),
            materials: [SimpleMaterial(
                color: UIColor(red: 0.05, green: 0.1, blue: 0.16, alpha: 1),
                roughness: 0.1, isMetallic: true)])
        cabin.position = SIMD3<Float>(-0.15, 1.1, 0)
        root.addChild(cabin)
        let names = ["TrafficWheelFL", "TrafficWheelFR",
                     "TrafficWheelRL", "TrafficWheelRR"]
        let axle = length / 2 - 0.85
        let spots = [SIMD3<Float>(axle, wheelRadius, -0.86),
                     SIMD3<Float>(axle, wheelRadius, 0.86),
                     SIMD3<Float>(-axle, wheelRadius, -0.86),
                     SIMD3<Float>(-axle, wheelRadius, 0.86)]
        for (name, spot) in zip(names, spots) {
            let wheel = ModelEntity(
                mesh: .generateCylinder(
                    height: 0.26, radius: wheelRadius),
                materials: [SimpleMaterial(
                    color: UIColor(red: 0.03, green: 0.03,
                                   blue: 0.03, alpha: 1),
                    roughness: 0.9, isMetallic: false)])
            wheel.name = name
            wheel.position = spot
            wheel.orientation = simd_quatf(
                angle: .pi / 2, axis: SIMD3<Float>(1, 0, 0))
            root.addChild(wheel)
        }
        return root
    }
}
