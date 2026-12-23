//
//  AvatarFactory.swift
//  Velvet Club
//
//  Stylized capsule figures built from RealityKit primitive meshes.
//  No external assets. Conservative APIs only: Entity, ModelEntity,
//  MeshResource.generateBox / generateSphere / generateCapsule,
//  SimpleMaterial and UnlitMaterial (all available since iOS 15).
//

import RealityKit
import simd
import UIKit

enum AvatarFactory {

    /// Builds one avatar with its feet at the entity origin.
    /// Total height is about 1.8 metres.
    static func makeAvatar(bodyColor: UIColor, skinColor: UIColor, hairColor: UIColor) -> Entity {
        let root = Entity()

        let bodyMaterial = SimpleMaterial(color: bodyColor, roughness: 0.6, isMetallic: false)
        let skinMaterial = SimpleMaterial(color: skinColor, roughness: 0.7, isMetallic: false)
        let hairMaterial = SimpleMaterial(color: hairColor, roughness: 0.8, isMetallic: false)
        let legMaterial = SimpleMaterial(color: UIColor(red: 0.12, green: 0.12, blue: 0.16, alpha: 1),
                                         roughness: 0.8, isMetallic: false)

        // Legs
        for side in [-1.0, 1.0] as [Float] {
            let leg = ModelEntity(mesh: .generateCapsule(height: 0.85, radius: 0.11),
                                  materials: [legMaterial])
            leg.position = SIMD3<Float>(0.14 * side, 0.43, 0)
            root.addChild(leg)
        }

        // Torso
        let torso = ModelEntity(mesh: .generateCapsule(height: 0.85, radius: 0.27),
                                materials: [bodyMaterial])
        torso.position = SIMD3<Float>(0, 1.12, 0)
        root.addChild(torso)

        // Arms, angled slightly away from the body
        for side in [-1.0, 1.0] as [Float] {
            let arm = ModelEntity(mesh: .generateCapsule(height: 0.70, radius: 0.09),
                                  materials: [bodyMaterial])
            arm.position = SIMD3<Float>(0.38 * side, 1.12, 0)
            arm.orientation = simd_quatf(angle: 0.35 * side, axis: SIMD3<Float>(0, 0, 1))
            root.addChild(arm)
        }

        // Head
        let head = ModelEntity(mesh: .generateSphere(radius: 0.23), materials: [skinMaterial])
        head.position = SIMD3<Float>(0, 1.78, 0)
        root.addChild(head)

        // Hair cap: a flattened sphere sitting high and slightly back
        let hair = ModelEntity(mesh: .generateSphere(radius: 0.245), materials: [hairMaterial])
        hair.position = SIMD3<Float>(0, 1.86, -0.04)
        hair.scale = SIMD3<Float>(1, 0.72, 1)
        root.addChild(hair)

        return root
    }

    /// Flat glowing ring disc under the player so they are easy to spot.
    /// A squashed sphere stands in for a cylinder, whose generator
    /// availability is less certain across OS versions.
    static func makePlayerMarker(color: UIColor) -> ModelEntity {
        let marker = ModelEntity(mesh: .generateSphere(radius: 0.45),
                                 materials: [UnlitMaterial(color: color)])
        marker.scale = SIMD3<Float>(1, 0.06, 1)
        marker.position = SIMD3<Float>(0, 0.03, 0)
        return marker
    }
}
