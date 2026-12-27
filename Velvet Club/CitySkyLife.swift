//
//  CitySkyLife.swift
//  Velvet City
//
//  Living sky atmosphere for the open-world street:
//  - Flocks of gliding, wing-flapping birds soaring across the golden-hour sky.
//  - A patrolling city helicopter with spinning main/tail rotors and blinking
//    navigation strobe (auto-upgrades to `city-helicopter.usdz` when bundled).
//

import Foundation
import RealityKit
import UIKit
import simd

@MainActor
final class CitySkyLife {

    let root = Entity()

    private struct Bird {
        let holder: Entity
        let leftWing: Entity
        let rightWing: Entity
        let center: SIMD2<Float>
        let radiusX: Float
        let radiusZ: Float
        let altitude: Float
        let angularSpeed: Float
        let phase: Float
        let flapSpeed: Float
        let flapPhase: Float
    }

    private var birds: [Bird] = []
    private var helicopterHolder: Entity?
    private var mainRotor: Entity?
    private var tailRotor: Entity?
    private var navLight: ModelEntity?
    private var blimpHolder: Entity?
    private var jetHolder: Entity?
    private var heliAngle: Float = 0.4
    private var blimpAngle: Float = 2.1
    private var jetProgress: Float = 0
    private var elapsed: Float = 0
    private var built = false

    init() {
        root.name = "citySkyLife"
        root.isEnabled = false
    }

    /// spawnTables["sky"] entry for a craft kind
    /// (helicopter/blimp/jet/bird), by kind or id.
    private static func skySpawn(
        _ kind: String
    ) -> VelvetPackStore.Config.SpawnEntry? {
        (VelvetPackStore.config.spawnTables["sky"] ?? [])
            .first { ($0.kind ?? "") == kind
                || ($0.id ?? "") == kind }
    }

    /// Angular/linear speed for a craft: spawn entry
    /// speed when positive, else the authored default,
    /// scaled by sky.<kind>SpeedScale.
    private static func skySpeed(_ kind: String,
                                 default fallback: Float) -> Float {
        let base: Float
        if let entry = skySpawn(kind),
           Double(entry.speed ?? 0) > 0 {
            base = Float(entry.speed ?? 0)
        } else {
            base = fallback
        }
        return base * Float(VelvetPackStore.number(
            "sky.\(kind)SpeedScale", 1))
    }

    func attach(to parent: Entity) {
        if root.parent == nil {
            parent.addChild(root)
        }
        if !built {
            built = true
            if VelvetPackStore.flag("sky.birdsEnabled", true) {
                buildBirdFlocks()
            }
            if VelvetPackStore.flag(
                "sky.helicopterEnabled", true) {
                buildHelicopter()
            }
            buildBlimpAndJet()
        }
        root.isEnabled = true
    }

    func unload() {
        root.isEnabled = false
    }

    func update(dt: Float, active: Bool) {
        root.isEnabled = active
        guard active else { return }
        elapsed += dt

        // Animate bird flocks gliding & flapping across the sky
        for bird in birds {
            let angle = bird.phase + elapsed * bird.angularSpeed
            let x = bird.center.x + cos(angle) * bird.radiusX
            let z = bird.center.y + sin(angle) * bird.radiusZ
            let bob = sin(elapsed * Float(VelvetPackStore.number("sky.birdBobSpeed", 1.4)) + bird.flapPhase) * Float(VelvetPackStore.number("sky.birdBobAmount", 0.9))
            bird.holder.position = SIMD3<Float>(x, bird.altitude + bob, z)

            // Tangent direction along the ellipse
            let dx = -sin(angle) * bird.radiusX * bird.angularSpeed
            let dz = cos(angle) * bird.radiusZ * bird.angularSpeed
            let yaw = atan2(dx, dz)
            bird.holder.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))

            // Smooth periodic flap + glide cycle
            let glideCycle = sin(elapsed * Float(VelvetPackStore.number("sky.birdGlideSpeed", 0.65)) + bird.flapPhase)
            let flapAmp: Float = glideCycle > -0.25 ? Float(VelvetPackStore.number("sky.birdFlapAmplitude", 0.58)) : Float(VelvetPackStore.number("sky.birdGlideAmplitude", 0.12))
            let flap = sin(elapsed * bird.flapSpeed + bird.flapPhase) * flapAmp
            bird.leftWing.orientation = simd_quatf(angle: flap, axis: SIMD3<Float>(0, 0, 1))
            bird.rightWing.orientation = simd_quatf(angle: -flap, axis: SIMD3<Float>(0, 0, 1))
        }

        // Animate patrolling city helicopter over Velvet Strip
        if let heli = helicopterHolder {
            heliAngle += dt * Self.skySpeed("helicopter", default: 0.085)
            let rx: Float = Float(VelvetPackStore.number("sky.helicopterRadiusX", 96))
            let rz: Float = Float(VelvetPackStore.number("sky.helicopterRadiusZ", 54))
            let hx = cos(heliAngle) * rx
            let hz = -16 + sin(heliAngle) * rz
            let hy: Float = Float(VelvetPackStore.number("sky.helicopterAltitude", 44)) + sin(elapsed * 0.6) * Float(VelvetPackStore.number("sky.helicopterBobAmount", 1.6))
            heli.position = SIMD3<Float>(hx, hy, hz)

            let dx = -sin(heliAngle) * rx
            let dz = cos(heliAngle) * rz
            let yaw = atan2(dx, dz)
            let bank = simd_quatf(angle: -0.14, axis: SIMD3<Float>(0, 0, 1))
            let pitch = simd_quatf(angle: 0.06, axis: SIMD3<Float>(1, 0, 0))
            heli.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0)) * bank * pitch

            mainRotor?.orientation = simd_quatf(
                angle: elapsed * Float(VelvetPackStore.number("sky.helicopterMainRotorSpeed", 24)), axis: SIMD3<Float>(0, 1, 0))
            tailRotor?.orientation = simd_quatf(
                angle: elapsed * Float(VelvetPackStore.number("sky.helicopterTailRotorSpeed", 34)), axis: SIMD3<Float>(1, 0, 0))

            if let light = navLight {
                let blinkOn = (elapsed.truncatingRemainder(dividingBy: Float(VelvetPackStore.number("sky.helicopterBlinkPeriod", 1.1)))) < Float(VelvetPackStore.number("sky.helicopterBlinkDuty", 0.22))
                light.isEnabled = blinkOn
            }
        }

        // Slow-drifting neon blimp high over downtown
        if let blimp = blimpHolder {
            blimpAngle += dt * Self.skySpeed("blimp", default: 0.022)
            let blimpRx = Float(VelvetPackStore.number("sky.blimpRadiusX", 145))
            let blimpRz = Float(VelvetPackStore.number("sky.blimpRadiusZ", 95))
            let bx = cos(blimpAngle) * blimpRx
            let bz = Float(VelvetPackStore.number("sky.blimpCentreZ", -45)) + sin(blimpAngle) * blimpRz
            blimp.position = SIMD3<Float>(bx, Float(VelvetPackStore.number("sky.blimpAltitude", 74)) + sin(elapsed * 0.35) * Float(VelvetPackStore.number("sky.blimpBobAmount", 1.8)), bz)
            let dx = -sin(blimpAngle) * blimpRx
            let dz = cos(blimpAngle) * blimpRz
            blimp.orientation = simd_quatf(angle: atan2(dx, dz), axis: SIMD3<Float>(0, 1, 0))
        }

        // High-altitude executive jet flyover along the sunset horizon
        if let jet = jetHolder {
            jetProgress = (jetProgress + dt * Self.skySpeed("jet", default: 22)).truncatingRemainder(dividingBy: Float(VelvetPackStore.number("sky.jetRange", 560)))
            let jx = Float(VelvetPackStore.number("sky.jetStartX", -280)) + jetProgress
            jet.position = SIMD3<Float>(jx, Float(VelvetPackStore.number("sky.jetAltitude", 96)), Float(VelvetPackStore.number("sky.jetZ", -120)))
            jet.orientation = simd_quatf(angle: Float.pi * 0.5, axis: SIMD3<Float>(0, 1, 0))
        }
    }

    // MARK: - Birds

    private func buildBirdFlocks() {
        var darkFeather = SimpleMaterial(
            color: UIColor(red: 0.14, green: 0.13, blue: 0.17, alpha: 1),
            roughness: 0.8, isMetallic: false)
        darkFeather.faceCulling = .none
        var gullWhite = SimpleMaterial(
            color: UIColor(red: 0.90, green: 0.88, blue: 0.85, alpha: 1),
            roughness: 0.75, isMetallic: false)
        gullWhite.faceCulling = .none

        let bodyMesh = MeshResource.generateBox(
            size: SIMD3<Float>(0.14, 0.10, 0.42), cornerRadius: 0.04)
        let wingMesh = MeshResource.generateBox(
            size: SIMD3<Float>(0.48, 0.025, 0.18), cornerRadius: 0.01)

        // 3 distinct flocks circling above Velvet Strip, Palms Park, and the skyline
        let authoredFlocks: [(center: SIMD2<Float>, rx: Float, rz: Float, alt: Float, count: Int, speed: Float, white: Bool)] = [
            (SIMD2<Float>(18, 6), 46, 26, Float(VelvetPackStore.number("sky.flock0Altitude", 20)), max(0, Int(VelvetPackStore.number("sky.flock0Count", 7))), Float(VelvetPackStore.number("sky.flock0Speed", 0.24)), false),
            (SIMD2<Float>(-36, -12), 54, 30, Float(VelvetPackStore.number("sky.flock1Altitude", 26)), max(0, Int(VelvetPackStore.number("sky.flock1Count", 6))), Float(VelvetPackStore.number("sky.flock1Speed", -0.20)), true),
            (SIMD2<Float>(12, 68), 44, 34, Float(VelvetPackStore.number("sky.flock2Altitude", 22)), max(0, Int(VelvetPackStore.number("sky.flock2Count", 5))), Float(VelvetPackStore.number("sky.flock2Speed", 0.22)), true),
        ]
        // spawnTables["birds"]: each entry is a flock,
        // count birds at entry speed (sign kept from the
        // authored slot when speed is a magnitude),
        // cycling authored centres/radii/altitudes.
        let birdTable = VelvetPackStore.config
            .spawnTables["birds"] ?? []
        let flocks: [(center: SIMD2<Float>, rx: Float, rz: Float, alt: Float, count: Int, speed: Float, white: Bool)]
        if birdTable.isEmpty {
            flocks = authoredFlocks
        } else {
            flocks = birdTable.enumerated().map { index, entry in
                let slot = authoredFlocks[
                    index % authoredFlocks.count]
                let speed = Double(entry.speed ?? 0) > 0
                    ? Float(entry.speed ?? 0)
                        * (slot.speed < 0 ? -1 : 1)
                    : slot.speed
                return (center: slot.center, rx: slot.rx,
                        rz: slot.rz, alt: slot.alt,
                        count: max(0, Int(entry.count ?? slot.count)),
                        speed: speed, white: slot.white)
            }
        }

        for (fi, flock) in flocks.enumerated() {
            let mat = flock.white ? gullWhite : darkFeather
            for i in 0..<flock.count {
                let holder = Entity()
                holder.name = "skyBird_\(fi)_\(i)"

                let body = ModelEntity(mesh: bodyMesh, materials: [mat])
                holder.addChild(body)

                let leftPivot = Entity()
                leftPivot.position = SIMD3<Float>(-0.06, 0.02, 0.02)
                let leftWing = ModelEntity(mesh: wingMesh, materials: [mat])
                leftWing.position = SIMD3<Float>(-0.24, 0, 0)
                leftPivot.addChild(leftWing)
                holder.addChild(leftPivot)

                let rightPivot = Entity()
                rightPivot.position = SIMD3<Float>(0.06, 0.02, 0.02)
                let rightWing = ModelEntity(mesh: wingMesh, materials: [mat])
                rightWing.position = SIMD3<Float>(0.24, 0, 0)
                rightPivot.addChild(rightWing)
                holder.addChild(rightPivot)

                root.addChild(holder)
                let spread = Float(i) * 0.22
                birds.append(Bird(
                    holder: holder,
                    leftWing: leftPivot,
                    rightWing: rightPivot,
                    center: flock.center + SIMD2<Float>(
                        Float(i % 3 - 1) * 2.4,
                        Float(i / 3) * 2.0),
                    radiusX: flock.rx + Float(i % 4) * 2.2,
                    radiusZ: flock.rz + Float((i + 1) % 3) * 1.8,
                    altitude: flock.alt + Float(i % 3) * 1.4,
                    angularSpeed: flock.speed * Float(VelvetPackStore.number("sky.birdSpeedScale", 1)),
                    phase: Float(fi) * 2.1 + spread,
                    flapSpeed: Float(VelvetPackStore.number("sky.birdFlapSpeed", 7.5)) + Float(i % 3) * Float(VelvetPackStore.number("sky.birdFlapSpeedStep", 0.8)),
                    flapPhase: Float(i) * 1.3 + Float(fi) * 0.7))
            }
        }
    }

    // MARK: - Patrolling Helicopter

    private func buildHelicopter() {
        let holder = Entity()
        holder.name = "cityPatrolHelicopter"
        root.addChild(holder)
        helicopterHolder = holder

        let darkHull = SimpleMaterial(
            color: UIColor(red: 0.10, green: 0.11, blue: 0.14, alpha: 1),
            roughness: 0.35, isMetallic: true)
        let glassMat = SimpleMaterial(
            color: UIColor(red: 0.16, green: 0.22, blue: 0.30, alpha: 1),
            roughness: 0.12, isMetallic: true)
        let rotorMat = SimpleMaterial(
            color: UIColor(red: 0.08, green: 0.08, blue: 0.10, alpha: 1),
            roughness: 0.5, isMetallic: true)
        let redBeacon = UnlitMaterial(
            color: UIColor(red: 1.0, green: 0.18, blue: 0.14, alpha: 1))

        var fallbacks: [Entity] = []
        // Fuselage
        let cabin = ModelEntity(
            mesh: .generateBox(size: SIMD3<Float>(1.5, 1.35, 3.6), cornerRadius: 0.45),
            materials: [darkHull])
        holder.addChild(cabin)
        fallbacks.append(cabin)

        let canopy = ModelEntity(
            mesh: .generateBox(size: SIMD3<Float>(1.36, 0.72, 1.4), cornerRadius: 0.28),
            materials: [glassMat])
        canopy.position = SIMD3<Float>(0, 0.18, 1.25)
        holder.addChild(canopy)
        fallbacks.append(canopy)

        // Tail boom + fin
        let boom = ModelEntity(
            mesh: .generateBox(size: SIMD3<Float>(0.34, 0.36, 4.2), cornerRadius: 0.10),
            materials: [darkHull])
        boom.position = SIMD3<Float>(0, 0.18, -3.4)
        holder.addChild(boom)
        fallbacks.append(boom)

        let fin = ModelEntity(
            mesh: .generateBox(size: SIMD3<Float>(0.12, 1.15, 0.65), cornerRadius: 0.04),
            materials: [darkHull])
        fin.position = SIMD3<Float>(0, 0.55, -5.3)
        holder.addChild(fin)
        fallbacks.append(fin)

        // Landing skids
        for sx: Float in [-0.75, 0.75] {
            let skid = ModelEntity(
                mesh: .generateBox(size: SIMD3<Float>(0.08, 0.08, 3.2)),
                materials: [rotorMat])
            skid.position = SIMD3<Float>(sx, -0.92, 0.2)
            holder.addChild(skid)
            fallbacks.append(skid)
        }

        // Spinning main rotor
        let mainPivot = Entity()
        mainPivot.position = SIMD3<Float>(0, 0.96, 0.1)
        let bladeA = ModelEntity(
            mesh: .generateBox(size: SIMD3<Float>(7.4, 0.04, 0.26)),
            materials: [rotorMat])
        let bladeB = ModelEntity(
            mesh: .generateBox(size: SIMD3<Float>(0.26, 0.04, 7.4)),
            materials: [rotorMat])
        mainPivot.addChild(bladeA)
        mainPivot.addChild(bladeB)
        holder.addChild(mainPivot)
        mainRotor = mainPivot

        // Spinning tail rotor
        let tailPivot = Entity()
        tailPivot.position = SIMD3<Float>(0.16, 0.45, -5.35)
        let tailBlade = ModelEntity(
            mesh: .generateBox(size: SIMD3<Float>(0.04, 1.35, 0.12)),
            materials: [rotorMat])
        tailPivot.addChild(tailBlade)
        holder.addChild(tailPivot)
        tailRotor = tailPivot

        // Blinking red anti-collision beacon
        let beacon = ModelEntity(
            mesh: .generateSphere(radius: 0.14),
            materials: [redBeacon])
        beacon.position = SIMD3<Float>(0, -0.78, -0.5)
        holder.addChild(beacon)
        navLight = beacon

        // Auto-upgrade to real 3D USDZ helicopter if bundled
        let heliPreferred = VelvetPackStore.text(
            "sky.helicopterAsset", "sky-vip-heli")
        let heliName = CityAssetCatalog.shared.exists(heliPreferred)
            ? heliPreferred : "city-helicopter"
        if CityAssetCatalog.shared.exists(heliName) {
            Task { @MainActor in
                guard holder.parent != nil,
                      let clone = await AssetLoader.loadRigidClone(named: heliName),
                      holder.parent != nil else { return }
                holder.addChild(clone)
                for item in fallbacks { item.removeFromParent() }
            }
        }
    }

    private func buildBlimpAndJet() {
        let catalog = CityAssetCatalog.shared
        let blimpPreferred = VelvetPackStore.text(
            "sky.blimpAsset", "sky-blimp-neon")
        let blimpAsset = !VelvetPackStore.flag(
                "sky.blimpEnabled", true) ? nil
            : catalog.exists(blimpPreferred) ? blimpPreferred
            : (catalog.exists("sky-blimp") ? "sky-blimp" : nil)
        if let blimpAsset {
            let holder = Entity()
            holder.name = "citySkyBlimp"
            root.addChild(holder)
            blimpHolder = holder
            Task { @MainActor in
                guard holder.parent != nil,
                      let clone = await AssetLoader.loadRigidClone(named: blimpAsset),
                      holder.parent != nil else { return }
                holder.addChild(clone)
            }
        }

        let jetPreferred = VelvetPackStore.text(
            "sky.jetAsset", "sky-bizjet-g650")
        let jetAsset = !VelvetPackStore.flag(
                "sky.jetEnabled", true) ? nil
            : catalog.exists(jetPreferred) ? jetPreferred
            : (catalog.exists("city-airplane") ? "city-airplane" : nil)
        if let jetAsset {
            let holder = Entity()
            holder.name = "citySkyJet"
            root.addChild(holder)
            jetHolder = holder
            Task { @MainActor in
                guard holder.parent != nil,
                      let clone = await AssetLoader.loadRigidClone(named: jetAsset),
                      holder.parent != nil else { return }
                holder.addChild(clone)
            }
        }
    }
}
