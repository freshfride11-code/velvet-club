//
//  RooftopFire.swift
//  Velvet Club
//
//  Live fire for the two rooftop lounge pits. The venue
//  USDZ keeps a glowing charcoal bed. Authored flame tongues
//  used by the offline verification render are hidden here, and
//  each pit gets rising flame particles, drifting embers,
//  and a warm point light that flickers across the lounge.
//

import RealityKit
import UIKit
import simd

@MainActor
enum RooftopFire {

    /// App coordinates, Y up. These match the rooftop fire
    /// colliders at (0.5, -1.5) and (5.5, 2.5).
    static let pits: [SIMD3<Float>] = [
        SIMD3<Float>(0.5, 0.68, -1.5),
        SIMD3<Float>(5.5, 0.68, 2.5)
    ]

    private static var lights: [Entity] = []
    private static weak var installedOn: Entity?
    private static var lastIntensityBucket: [Int] = []

    /// Call after the rooftop USDZ is loaded. Safe to call
    /// again: a second install on the same holder is ignored.
    @MainActor
    static func install(on holder: Entity) {
        hideAuthoredFlames(in: holder)
        if installedOn === holder, holder.findEntity(named: "rooftopFireRig") != nil {
            return
        }
        holder.findEntity(named: "rooftopFireRig")?.removeFromParent()
        let rig = Entity()
        rig.name = "rooftopFireRig"
        lights.removeAll()
        lastIntensityBucket = []
        for (index, pit) in pits.enumerated() {
            let fire = Entity()
            fire.name = "rooftopFire_\(index)"
            fire.position = pit
            fire.addChild(makeFlameEmitter())
            fire.addChild(makeEmberEmitter())
            let light = makeFireLight()
            fire.addChild(light)
            lights.append(light)
            rig.addChild(fire)
        }
        holder.addChild(rig)
        installedOn = holder
    }

    /// Release strong refs so the rooftop holder frees
    /// when the venue unloads.
    @MainActor
    static func uninstall() {
        lights = []
        lastIntensityBucket = []
        installedOn = nil
    }

    /// Flicker the pit lights. No-op until install has run.
    @MainActor
    static func update(elapsed: Float, venue: Venue) {
        guard venue == .rooftop else { return }
        if lastIntensityBucket.count != lights.count {
            lastIntensityBucket = Array(repeating: -1, count: lights.count)
        }
        for (index, light) in lights.enumerated() {
            let wobble = sin(elapsed * (11.0 + Float(index) * 1.7))
                + 0.45 * sin(elapsed * (23.0 + Float(index)))
            let intensity = Float(VelvetPackStore.number("effects.fireIntensity", 1400)) + wobble * Float(VelvetPackStore.number("effects.fireFlicker", 380))
            let bucket = Int((intensity / 40).rounded())
            guard lastIntensityBucket[index] != bucket else { continue }
            lastIntensityBucket[index] = bucket
            light.components.set(PointLightComponent(
                color: UIColor(red: 1.0, green: 0.48, blue: 0.16, alpha: 1),
                intensity: intensity,
                attenuationRadius: 7.5))
        }
    }

    private static func hideAuthoredFlames(in root: Entity) {
        func walk(_ entity: Entity) {
            if entity.name.hasPrefix("RooftopFlame") {
                entity.isEnabled = false
            }
            for child in entity.children { walk(child) }
        }
        walk(root)
    }

    @MainActor
    private static func makeFlameEmitter() -> Entity {
        let entity = Entity()
        entity.name = "rooftopFlameParticles"
        var particles = ParticleEmitterComponent()
        particles.emitterShape = .cone
        particles.emitterShapeSize = SIMD3<Float>(0.16, 0.22, 0.16)
        particles.birthLocation = .volume
        particles.birthDirection = .local
        particles.emissionDirection = SIMD3<Float>(0, 1, 0)
        particles.speed = 0.42
        let ember = DeviceProfile.budget.emberScale
            * PerformanceGovernor.shared.effectsScale
        particles.mainEmitter.birthRate = Float(VelvetPackStore.number("effects.flameBirthRate", 70)) * ember
        particles.mainEmitter.lifeSpan = 0.72
        particles.mainEmitter.lifeSpanVariation = 0.18
        particles.mainEmitter.birthRateVariation = 12 * ember
        particles.mainEmitter.size = 0.07
        particles.mainEmitter.sizeVariation = 0.025
        particles.mainEmitter.sizeMultiplierAtEndOfLifespan = 0.15
        particles.mainEmitter.spreadingAngle = 0.28
        particles.mainEmitter.blendMode = .additive
        particles.mainEmitter.isLightingEnabled = false
        particles.mainEmitter.noiseStrength = 0.18
        particles.mainEmitter.noiseAnimationSpeed = 0.8
        particles.mainEmitter.acceleration = SIMD3<Float>(0, 0.35, 0)
        particles.mainEmitter.color = .evolving(
            start: .single(UIColor(red: 1.0, green: 0.78, blue: 0.28, alpha: 0.95)),
            end: .single(UIColor(red: 0.75, green: 0.12, blue: 0.02, alpha: 0.0)))
        entity.components.set(particles)
        return entity
    }

    @MainActor
    private static func makeEmberEmitter() -> Entity {
        let entity = Entity()
        entity.name = "rooftopEmberParticles"
        entity.position = SIMD3<Float>(0, 0.08, 0)
        var particles = ParticleEmitterComponent()
        particles.emitterShape = .sphere
        particles.emitterShapeSize = SIMD3<Float>(0.22, 0.06, 0.22)
        particles.birthLocation = .volume
        particles.birthDirection = .local
        particles.emissionDirection = SIMD3<Float>(0, 1, 0)
        particles.speed = 0.28
        let ember = DeviceProfile.budget.emberScale
            * PerformanceGovernor.shared.effectsScale
        particles.mainEmitter.birthRate = Float(VelvetPackStore.number("effects.emberBirthRate", 18)) * ember
        particles.mainEmitter.lifeSpan = 1.1
        particles.mainEmitter.size = 0.018
        particles.mainEmitter.sizeVariation = 0.008
        particles.mainEmitter.spreadingAngle = 0.7
        particles.mainEmitter.blendMode = .additive
        particles.mainEmitter.isLightingEnabled = false
        particles.mainEmitter.color = .evolving(
            start: .single(UIColor(red: 1.0, green: 0.45, blue: 0.08, alpha: 1)),
            end: .single(UIColor(red: 0.4, green: 0.05, blue: 0.01, alpha: 0)))
        entity.components.set(particles)
        return entity
    }

    private static func makeFireLight() -> Entity {
        let light = Entity()
        light.name = "rooftopFireLight"
        light.position = SIMD3<Float>(0, 0.35, 0)
        light.components.set(PointLightComponent(
            color: UIColor(red: 1.0, green: 0.48, blue: 0.16, alpha: 1),
            intensity: 1500,
            attenuationRadius: 7.5))
        return light
    }
}
