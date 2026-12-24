//
//  TrafficSystem.swift
//  Velvet City
//
//  Moving traffic for Velvet Street. Modelled cars from
//  traffic-<kind> USDZ, mixed luxury kinds, two
//  lanes with right-hand traffic: eastbound at z 8.1,
//  westbound at z 5.9, parked cars at both curbs. Wheels
//  spin from road speed, headlights come on at night,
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
    }

    private var cars: [Car] = []
    private var loaded = false
    private var loading = false

    // Lane and intersection contract, app coordinates.
    // Road z 3 to 11, cross street x 34 to 42.
    static let eastboundLaneZ: Float = 8.1
    static let westboundLaneZ: Float = 5.9
    // Cross streets centred x -58, 38 and 76. Stop lines
    // sit just before each cross-street walk area.
    static let eastboundStopXs: [Float] = [-65.4, 30.6, 68.6]
    static let westboundStopXs: [Float] = [-50.6, 45.4, 83.4]
    // Stretched street runs x -85 to 99; wrap just past
    // both ends so traffic covers the whole city.
    private let minX: Float = -88
    private let maxX: Float = 102

    init() {
        root.name = "trafficSystem"
        root.isEnabled = false
    }

    /// Loads one USDZ instance per car. Never clones: each
    /// car owns its hierarchy and wheel pivots. A missing
    /// file falls back to a procedural car so traffic is
    /// never invisible.
    /// Frees every traffic and parked car entity when
    /// leaving the street. Files stay in the bundle and
    /// reload on next entry, so no content is lost.
    func unload() {
        for child in Array(root.children) {
            child.removeFromParent()
        }
        cars = []
        loaded = false
        loading = false
        root.isEnabled = false
    }

    func loadIfNeeded() async {
        guard !loaded, !loading else { return }
        loading = true
        // kind, direction, start x, cruise m/s, length, wheel r
        // Lengths measured from the traffic blend files:
        // lengths per kind measured from blends.
        let specs: [(String, Float, Float, Float, Float, Float)] = [
            ("hatchback", 1, -82, 8.0, 4.25, 0.33),
            ("coupe", 1, -58, 11.2, 4.62, 0.34),
            ("luxury-suv", 1, -34, 7.4, 5.20, 0.42),
            ("taxi", 1, -10, 8.5, 4.95, 0.355),
            ("luxury-sedan", 1, 16, 8.2, 5.10, 0.355),
            ("convertible", 1, 46, 9.5, 4.65, 0.35),
            ("suv", 1, 76, 7.5, 5.05, 0.40),
            ("police", -1, 92, 9.0, 5.00, 0.37),
            ("supercar", -1, 62, 11.0, 4.70, 0.35),
            ("sedan", -1, 34, 8.5, 4.95, 0.355),
            ("luxury-suv", -1, 2, 7.4, 5.20, 0.42),
            ("coupe", -1, -30, 10.8, 4.62, 0.34),
            ("luxury-sedan", -1, -62, 8.2, 5.10, 0.355)
        ]
        for spec in specs {
            let holder = Entity()
            holder.name = "trafficCar_\(spec.0)"
            if let model = await AssetLoader.load(
                named: "traffic-\(spec.0)") {
                RenderPolish.preserveCarPaint(model)
                holder.addChild(model)
            } else {
                holder.addChild(Self.makeFallbackCar(kind: spec.0))
            }
            var car = Car(
                entity: holder, kind: spec.0, direction: spec.1,
                laneZ: spec.1 > 0 ? Self.eastboundLaneZ
                                  : Self.westboundLaneZ,
                x: spec.2, cruiseSpeed: spec.3,
                length: spec.4, wheelRadius: spec.5)
            car.speed = spec.3
            collectWheels(in: holder, into: &car)
            addLights(to: &car)
            place(car)
            root.addChild(holder)
            cars.append(car)
        }
        await loadParkedCars()
        loaded = true
        loading = false
    }

    /// Parked luxury cars along both Velvet Street curbs.
    /// The venue USDZ no longer ships the old blocky StreetCars
    /// mesh, so these USDZ instances are what the player sees.
    private func loadParkedCars() async {
        let spots: [(String, Float, Float, Float)] = [
            ("luxury-suv", -76.0, 4.05, 0),
            ("luxury-sedan", -66.0, 4.05, 0),
            ("coupe", -72.0, 9.95, .pi),
            ("supercar", 60.0, 4.05, 0),
            ("suv", 86.0, 4.05, 0),
            ("sedan", 95.0, 4.05, 0),
            ("luxury-sedan", 64.0, 9.95, .pi),
            ("coupe", 88.0, 9.95, .pi),
            ("luxury-suv", -37.5, 4.05, 0),
            ("sedan", -27.0, 9.95, .pi),
            ("supercar", 13.2, 4.05, 0),
            ("luxury-sedan", 23.5, 9.95, .pi),
            ("suv", 48.4, 4.05, 0),
            ("coupe", -12.4, 9.95, .pi)
        ]
        for (index, spot) in spots.enumerated() {
            let holder = Entity()
            holder.name = "parkedCar_\(spot.0)_\(index)"
            if let model = await AssetLoader.load(
                named: "traffic-\(spot.0)") {
                RenderPolish.preserveCarPaint(model)
                holder.addChild(model)
            } else {
                holder.addChild(Self.makeFallbackCar(kind: spot.0))
            }
            holder.position = SIMD3<Float>(spot.1, 0, spot.2)
            holder.orientation = simd_quatf(
                angle: spot.3, axis: SIMD3<Float>(0, 1, 0))
            root.addChild(holder)
        }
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
        for side in [-0.55, 0.55] as [Float] {
            let brake = ModelEntity(
                mesh: .generateBox(size: SIMD3<Float>(0.06, 0.12, 0.42)),
                materials: [UnlitMaterial(color: UIColor(
                    red: 0.55, green: 0.03, blue: 0.03, alpha: 1))])
            brake.name = "trafficBrakeLight"
            brake.position = SIMD3<Float>(
                -car.length / 2 - 0.03, 0.82, side)
            car.entity.addChild(brake)
            car.brakeLights.append(brake)
        }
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
        cars.map { car in
            Collider.box(minX: car.x - car.length / 2,
                         maxX: car.x + car.length / 2,
                         minZ: car.laneZ - 0.98,
                         maxZ: car.laneZ + 0.98)
        }
    }

    /// Oriented-box push-out: the player cannot stand
    /// inside a moving car. Player radius 0.38, car half
    /// width 0.98, half length from the model spec.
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
        result.y = position.y
        return result
    }

    // MARK: - Update

    /// Advances traffic. trafficGreen is the east-west
    /// phase from CityEnvironmentController. Audio hooks
    /// fire honk and pass-by at the player.
    func update(dt: Float, venue: Venue,
                playerPosition: SIMD3<Float>,
                daylight: Float, trafficGreen: Bool,
                audio: CityAudio?,
                playerCarPosition: SIMD3<Float>? = nil) {
        root.isEnabled = venue == .street && loaded
        guard venue == .street, loaded else { return }
        let night = 1 - daylight

        for index in cars.indices {
            var car = cars[index]
            car.honkCooldown = max(0, car.honkCooldown - dt)

            // Target speed: cruise, limited by the car
            // ahead in this lane, the intersection stop
            // line on red, and the player in the road.
            var target = car.cruiseSpeed
            var brakingForPlayer = false
            for other in cars where other.direction == car.direction
                && other.x != car.x {
                let gap = (other.x - car.x) * car.direction
                    - (other.length + car.length) / 2
                if gap > -0.5 && gap < 9 {
                    target = min(target,
                                 max(0, other.speed * gap / 9))
                    if gap < 2.2 { target = 0 }
                }
            }
            let stopLines: [Float] = car.direction > 0 ? Self.eastboundStopXs : Self.westboundStopXs
            var toStop: Float = .infinity
            for stopX in stopLines {
                let distance: Float = (stopX - car.x) * car.direction - car.length / 2
                if distance > -1 && distance < toStop {
                    toStop = distance
                }
            }
            if !trafficGreen && toStop < 14 {
                target = min(target, max(0, toStop * 0.55))
                if toStop < 0.35 { target = 0 }
            }
            // Brake for the player on foot and for the
            // owned car, parked or driven: traffic never
            // drives through either. The car obstacle is
            // longer, so its stop gap is measured from
            // its bumper, not its centre.
            let obstacles: [(x: Float, z: Float,
                             halfLength: Float,
                             lateral: Float)] = [
                (playerPosition.x, playerPosition.z, 0.4, 1.7)
            ] + (playerCarPosition.map {
                [($0.x, $0.z, 2.55, 2.1)]
            } ?? [])
            for obstacle in obstacles {
                let ahead = (obstacle.x - car.x)
                    * car.direction - car.length / 2
                    - obstacle.halfLength
                let lateral = abs(obstacle.z - car.laneZ)
                if ahead > -1 && ahead < 11
                    && lateral < obstacle.lateral {
                    target = min(target, max(0, ahead * 0.5))
                    if ahead < 1.2 { target = 0 }
                    brakingForPlayer = car.speed > 2.5
                        && target < car.speed - 1.5
                }
            }

            // Smooth accel and brake, brake lights follow
            // actual deceleration.
            let rate: Float = target < car.speed ? 5.5 : 2.2
            let oldSpeed = car.speed
            car.speed += max(-rate * dt,
                             min(rate * dt, target - car.speed))
            car.speed = max(0, car.speed)
            let braking = car.speed < oldSpeed - 0.02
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
                audio?.honk(volume: max(0.15, min(1, 14 / max(dist, 1))))
                car.honkCooldown = 2.5
            }

            car.x += car.direction * car.speed * dt
            if car.x > maxX { car.x = minX }
            if car.x < minX { car.x = maxX }

            // Pass-by whoosh as the car crosses the player.
            let crossed = (playerPosition.x - car.x) * car.direction
            if crossed > 0 && !car.passedPlayer && car.speed > 3 {
                car.passedPlayer = true
                let dist = abs(playerPosition.z - car.laneZ)
                if dist < 9 {
                    audio?.carPass(
                        volume: max(0.1, min(0.9, 7 / max(dist, 1))),
                        pan: car.direction > 0 ? 0.6 : -0.6)
                }
            } else if crossed < -6 {
                car.passedPlayer = false
            }

            // Wheels roll from road speed around their axle.
            car.wheelSpin -= car.speed / car.wheelRadius * dt
            let spin = simd_quatf(angle: car.wheelSpin,
                                  axis: SIMD3<Float>(0, 0, 1))
            for wheel in car.wheels {
                wheel.entity.orientation = wheel.base * spin
            }

            if let head = car.headlight {
                // Cap live headlights: only nearby cars at
                // night carry a real point light.
                let headDistance: Float = abs(car.x - playerPosition.x)
                head.isEnabled = night > 0.35 && headDistance < 38
                head.components.set(PointLightComponent(
                    color: UIColor(red: 1.0, green: 0.93,
                                   blue: 0.78, alpha: 1),
                    intensity: 60 + 1100 * night,
                    attenuationRadius: 10))
            }
            place(car)
            cars[index] = car
        }
    }

    /// Procedural stand-in with the same nose +x contract
    /// and named wheel pivots, only if a traffic USDZ is
    /// missing from the bundle.
    private static func makeFallbackCar(kind: String) -> Entity {
        let root = Entity()
        let paint = kind == "race" || kind == "supercar"
            ? UIColor(red: 0.65, green: 0.05, blue: 0.05, alpha: 1)
            : kind == "suv"
            ? UIColor(red: 0.85, green: 0.86, blue: 0.88, alpha: 1)
            : UIColor(red: 0.08, green: 0.25, blue: 0.75, alpha: 1)
        let body = ModelEntity(
            mesh: .generateBox(size: SIMD3<Float>(4.65, 0.62, 1.84),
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
        let spots = [SIMD3<Float>(1.48, 0.36, -0.86),
                     SIMD3<Float>(1.48, 0.36, 0.86),
                     SIMD3<Float>(-1.48, 0.36, -0.86),
                     SIMD3<Float>(-1.48, 0.36, 0.86)]
        for (name, spot) in zip(names, spots) {
            let wheel = ModelEntity(
                mesh: .generateCylinder(height: 0.26, radius: 0.36),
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
