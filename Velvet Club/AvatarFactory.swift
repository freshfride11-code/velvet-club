//
//  AvatarFactory.swift
//  Velvet Club
//
//  Stylized capsule figures built from RealityKit primitive meshes.
//  No external assets. MeshResource has no capsule generator, so
//  capsules are a cylinder with a sphere cap at each end, built
//  from generateCylinder and generateSphere. SimpleMaterial and
//  UnlitMaterial cover the colours.
//

import RealityKit
import simd
import UIKit

@MainActor
enum AvatarFactory {

    private static func num(_ key: String, _ def: Double) -> Float {
        Float(VelvetPackStore.number(key, def))
    }

    private static func uiColour(_ key: String,
                                 _ def: [Double]) -> UIColor {
        let rgb = VelvetPackStore.config.uiColors[key]
        guard let rgb, rgb.count >= 3 else {
            return UIColor(red: CGFloat(def[0]), green: CGFloat(def[1]),
                           blue: CGFloat(def[2]), alpha: 1)
        }
        return UIColor(red: CGFloat(rgb[0]), green: CGFloat(rgb[1]),
                       blue: CGFloat(rgb[2]),
                       alpha: rgb.count > 3 ? CGFloat(rgb[3]) : 1)
    }

    /// Builds one avatar with its feet at the entity origin.
    /// Total height is about 1.8 metres.
    static func makeAvatar(bodyColor: UIColor, skinColor: UIColor, hairColor: UIColor) -> Entity {
        let root = Entity()

        let bodyMaterial = SimpleMaterial(color: bodyColor, roughness: MaterialScalarParameter(floatLiteral: num("avatar.bodyRoughness", 0.6)), isMetallic: VelvetPackStore.flag("avatar.bodyMetallic", false))
        let skinMaterial = SimpleMaterial(color: skinColor, roughness: MaterialScalarParameter(floatLiteral: num("avatar.skinRoughness", 0.7)), isMetallic: VelvetPackStore.flag("avatar.skinMetallic", false))
        let hairMaterial = SimpleMaterial(color: hairColor, roughness: MaterialScalarParameter(floatLiteral: num("avatar.hairRoughness", 0.8)), isMetallic: VelvetPackStore.flag("avatar.hairMetallic", false))
        let legMaterial = SimpleMaterial(color: uiColour("avatar.legColour", [0.12, 0.12, 0.16]),
                                         roughness: MaterialScalarParameter(floatLiteral: num("avatar.legRoughness", 0.8)), isMetallic: VelvetPackStore.flag("avatar.legMetallic", false))

        // Legs
        for side in [-1.0, 1.0] as [Float] {
            let leg = makeCapsule(height: num("avatar.legHeight", 0.85), radius: num("avatar.legRadius", 0.11),
                                  material: legMaterial)
            leg.name = "legs"
            leg.position = SIMD3<Float>(num("avatar.legSpacing", 0.14) * side, num("avatar.legY", 0.43), 0)
            root.addChild(leg)
        }

        // Torso
        let torso = makeCapsule(height: num("avatar.torsoHeight", 0.85), radius: num("avatar.torsoRadius", 0.27),
                                material: bodyMaterial)
        torso.name = "topTorso"
        torso.position = SIMD3<Float>(0, num("avatar.torsoY", 1.12), 0)
        root.addChild(torso)

        // Arms, angled slightly away from the body
        for side in [-1.0, 1.0] as [Float] {
            let arm = makeCapsule(height: num("avatar.armHeight", 0.70), radius: num("avatar.armRadius", 0.09),
                                  material: bodyMaterial)
            arm.name = "topArm"
            arm.position = SIMD3<Float>(num("avatar.armSpacing", 0.38) * side, num("avatar.armY", 1.12), 0)
            arm.orientation = simd_quatf(angle: num("avatar.armAngle", 0.35) * side, axis: SIMD3<Float>(0, 0, 1))
            root.addChild(arm)
        }

        // Head
        let head = ModelEntity(mesh: .generateSphere(radius: num("avatar.headRadius", 0.23)), materials: [skinMaterial])
        head.name = "skinHead"
        head.position = SIMD3<Float>(0, num("avatar.headY", 1.78), 0)
        root.addChild(head)

        // Hair cap: a flattened sphere sitting high and slightly back
        let hair = ModelEntity(mesh: .generateSphere(radius: num("avatar.hairRadius", 0.245)), materials: [hairMaterial])
        hair.name = "hairCap"
        hair.position = SIMD3<Float>(0, num("avatar.hairY", 1.86), num("avatar.hairZ", -0.04))
        hair.scale = SIMD3<Float>(num("avatar.hairScaleX", 1), num("avatar.hairScaleY", 0.72), num("avatar.hairScaleZ", 1))
        root.addChild(hair)

        return root
    }

    /// Capsule from a cylinder plus a sphere cap at each end.
    /// Total height includes the caps, centred on the origin,
    /// matching the proportions the avatar layout assumes.
    private static func makeCapsule(height: Float, radius: Float,
                                    material: SimpleMaterial) -> Entity {
        let capsule = Entity()
        let cylinderHeight = max(height - radius * 2, 0.01)
        let body = ModelEntity(
            mesh: .generateCylinder(height: cylinderHeight, radius: radius),
            materials: [material])
        capsule.addChild(body)
        for end in [-1.0, 1.0] as [Float] {
            let cap = ModelEntity(mesh: .generateSphere(radius: radius),
                                  materials: [material])
            cap.position = SIMD3<Float>(0, end * cylinderHeight / 2, 0)
            capsule.addChild(cap)
        }
        return capsule
    }

    /// Flat glowing disc under the player so they are easy to spot.
    /// A squashed sphere reads as a soft ring of light.
    static func makePlayerMarker(color: UIColor) -> ModelEntity {
        let marker = ModelEntity(mesh: .generateSphere(radius: num("avatar.markerRadius", 0.45)),
                                 materials: [UnlitMaterial(color: color)])
        let markerScale = VelvetPackStore.flag("avatar.showPlayerMarker", true)
            ? num("avatar.markerScale", 1) : 0
        marker.scale = SIMD3<Float>(markerScale, num("avatar.markerFlattenY", 0.06) * markerScale, markerScale)
        marker.position = SIMD3<Float>(0, num("avatar.markerY", 0.03), 0)
        return marker
    }
}
