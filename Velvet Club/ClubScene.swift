//
//  ClubScene.swift
//  Velvet Club
//
//  The Velvet Club room, built procedurally from boxes and unlit neon
//  strips. Room is 16 metres wide (x -8 to 8) and 12 metres deep
//  (z -6 to 6). DJ booth on the north wall (z -6), bar on the west
//  wall, VIP tables on the east side, dance floor in the middle.
//  No ceiling, so the follow camera never clips through it.
//

import RealityKit
import simd
import UIKit

enum ClubScene {

    static let roomHalfWidth: Float = 8
    static let roomHalfDepth: Float = 6

    private static let neonPink = UIColor(red: 1.0, green: 0.20, blue: 0.55, alpha: 1)
    private static let neonCyan = UIColor(red: 0.15, green: 0.85, blue: 1.0, alpha: 1)
    private static let neonPurple = UIColor(red: 0.60, green: 0.25, blue: 1.0, alpha: 1)
    private static let wallColor = UIColor(red: 0.10, green: 0.08, blue: 0.14, alpha: 1)
    private static let floorColor = UIColor(red: 0.07, green: 0.06, blue: 0.10, alpha: 1)
    private static let furnitureColor = UIColor(red: 0.16, green: 0.12, blue: 0.22, alpha: 1)

    /// Procedural room plus lights. The room sits in a named group
    /// so GameViewModel can hide it when the Blender club USDZ
    /// loads. Lights stay either way, the USDZ carries none.
    static func build() -> Entity {
        let root = Entity()
        let procedural = Entity()
        procedural.name = "proceduralClub"
        addShell(to: procedural)
        addDanceFloor(to: procedural)
        addDJBooth(to: procedural)
        addBar(to: procedural)
        addVIPTables(to: procedural)
        addNeonStrips(to: procedural)
        root.addChild(procedural)
        addLights(to: root)
        return root
    }

    // MARK: - Helpers

    private static func box(size: SIMD3<Float>, at position: SIMD3<Float>,
                            color: UIColor, unlit: Bool = false) -> ModelEntity {
        let material: RealityKit.Material = unlit
            ? UnlitMaterial(color: color)
            : SimpleMaterial(color: color, roughness: 0.85, isMetallic: false)
        let entity = ModelEntity(mesh: .generateBox(size: size), materials: [material])
        entity.position = position
        return entity
    }

    // MARK: - Room shell

    private static func addShell(to root: Entity) {
        // Floor
        root.addChild(box(size: SIMD3<Float>(16, 0.1, 12),
                          at: SIMD3<Float>(0, -0.05, 0), color: floorColor))
        // North and south walls
        root.addChild(box(size: SIMD3<Float>(16, 3.4, 0.2),
                          at: SIMD3<Float>(0, 1.7, -6), color: wallColor))
        root.addChild(box(size: SIMD3<Float>(16, 3.4, 0.2),
                          at: SIMD3<Float>(0, 1.7, 6), color: wallColor))
        // West and east walls
        root.addChild(box(size: SIMD3<Float>(0.2, 3.4, 12),
                          at: SIMD3<Float>(-8, 1.7, 0), color: wallColor))
        root.addChild(box(size: SIMD3<Float>(0.2, 3.4, 12),
                          at: SIMD3<Float>(8, 1.7, 0), color: wallColor))
    }

    // MARK: - Dance floor

    private static func addDanceFloor(to root: Entity) {
        let tileColors = [
            UIColor(red: 0.45, green: 0.10, blue: 0.35, alpha: 1),
            UIColor(red: 0.08, green: 0.35, blue: 0.45, alpha: 1),
            UIColor(red: 0.30, green: 0.12, blue: 0.50, alpha: 1)
        ]
        // 6 by 4 grid of glowing tiles, 1 metre each, centred near origin
        for column in 0..<6 {
            for row in 0..<4 {
                let x = -2.5 + Float(column)
                let z = -0.5 + Float(row)
                let color = tileColors[(column + row) % tileColors.count]
                root.addChild(box(size: SIMD3<Float>(0.92, 0.06, 0.92),
                                  at: SIMD3<Float>(x, 0.03, z), color: color, unlit: true))
            }
        }
    }

    // MARK: - DJ booth

    private static func addDJBooth(to root: Entity) {
        // Booth body and top slab
        root.addChild(box(size: SIMD3<Float>(3.4, 1.15, 1.0),
                          at: SIMD3<Float>(0, 0.58, -5.3), color: furnitureColor))
        root.addChild(box(size: SIMD3<Float>(3.6, 0.08, 1.15),
                          at: SIMD3<Float>(0, 1.19, -5.3), color: neonPurple, unlit: true))
        // Two deck blocks on top
        for side in [-1.0, 1.0] as [Float] {
            root.addChild(box(size: SIMD3<Float>(0.8, 0.12, 0.6),
                              at: SIMD3<Float>(0.85 * side, 1.29, -5.3),
                              color: UIColor(red: 0.05, green: 0.05, blue: 0.08, alpha: 1)))
        }
        // Speaker stacks either side of the booth
        for side in [-1.0, 1.0] as [Float] {
            root.addChild(box(size: SIMD3<Float>(0.9, 2.4, 0.9),
                              at: SIMD3<Float>(2.9 * side, 1.2, -5.4), color: furnitureColor))
            root.addChild(box(size: SIMD3<Float>(0.7, 0.7, 0.06),
                              at: SIMD3<Float>(2.9 * side, 1.7, -4.92), color: neonPink, unlit: true))
            root.addChild(box(size: SIMD3<Float>(0.5, 0.5, 0.06),
                              at: SIMD3<Float>(2.9 * side, 0.8, -4.92), color: neonCyan, unlit: true))
        }
        // Sign strip above the booth
        root.addChild(box(size: SIMD3<Float>(4.4, 0.28, 0.08),
                          at: SIMD3<Float>(0, 2.9, -5.85), color: neonPink, unlit: true))
    }

    // MARK: - Bar

    private static func addBar(to root: Entity) {
        // Counter along the west wall
        root.addChild(box(size: SIMD3<Float>(0.9, 1.1, 5.6),
                          at: SIMD3<Float>(-7.1, 0.55, -0.4), color: furnitureColor))
        root.addChild(box(size: SIMD3<Float>(1.05, 0.07, 5.8),
                          at: SIMD3<Float>(-7.1, 1.14, -0.4), color: neonCyan, unlit: true))
        // Back shelf with glowing bottles
        root.addChild(box(size: SIMD3<Float>(0.35, 0.06, 5.2),
                          at: SIMD3<Float>(-7.75, 1.9, -0.4), color: furnitureColor))
        let bottleColors = [neonPink, neonCyan, neonPurple,
                            UIColor(red: 0.3, green: 1.0, blue: 0.5, alpha: 1),
                            UIColor(red: 1.0, green: 0.7, blue: 0.2, alpha: 1)]
        for index in 0..<10 {
            let z = -2.7 + Float(index) * 0.52
            root.addChild(box(size: SIMD3<Float>(0.14, 0.42, 0.14),
                              at: SIMD3<Float>(-7.75, 2.14, z),
                              color: bottleColors[index % bottleColors.count], unlit: true))
        }
        // Stools in front of the counter
        for index in 0..<5 {
            let z = -2.4 + Float(index) * 1.05
            root.addChild(box(size: SIMD3<Float>(0.42, 0.08, 0.42),
                              at: SIMD3<Float>(-6.35, 0.78, z), color: furnitureColor))
            root.addChild(box(size: SIMD3<Float>(0.10, 0.74, 0.10),
                              at: SIMD3<Float>(-6.35, 0.37, z), color: furnitureColor))
        }
    }

    // MARK: - VIP tables

    private static func addVIPTables(to root: Entity) {
        for index in 0..<3 {
            let z = -3.2 + Float(index) * 2.6
            // Table
            root.addChild(box(size: SIMD3<Float>(1.1, 0.08, 1.1),
                              at: SIMD3<Float>(6.4, 0.72, z), color: furnitureColor))
            root.addChild(box(size: SIMD3<Float>(0.14, 0.68, 0.14),
                              at: SIMD3<Float>(6.4, 0.34, z), color: furnitureColor))
            // Glowing centre piece
            root.addChild(box(size: SIMD3<Float>(0.22, 0.30, 0.22),
                              at: SIMD3<Float>(6.4, 0.91, z), color: neonPurple, unlit: true))
            // Bench seat against the east wall
            root.addChild(box(size: SIMD3<Float>(0.7, 0.55, 1.8),
                              at: SIMD3<Float>(7.45, 0.28, z),
                              color: UIColor(red: 0.35, green: 0.10, blue: 0.30, alpha: 1)))
        }
    }

    // MARK: - Neon strips

    private static func addNeonStrips(to root: Entity) {
        // Horizontal strips on north and south walls
        root.addChild(box(size: SIMD3<Float>(15.6, 0.09, 0.06),
                          at: SIMD3<Float>(0, 2.45, -5.88), color: neonCyan, unlit: true))
        root.addChild(box(size: SIMD3<Float>(15.6, 0.09, 0.06),
                          at: SIMD3<Float>(0, 2.45, 5.88), color: neonPurple, unlit: true))
        // Horizontal strips on west and east walls
        root.addChild(box(size: SIMD3<Float>(0.06, 0.09, 11.6),
                          at: SIMD3<Float>(-7.88, 2.45, 0), color: neonPink, unlit: true))
        root.addChild(box(size: SIMD3<Float>(0.06, 0.09, 11.6),
                          at: SIMD3<Float>(7.88, 2.45, 0), color: neonCyan, unlit: true))
        // Low strips at skirting level
        root.addChild(box(size: SIMD3<Float>(15.6, 0.07, 0.06),
                          at: SIMD3<Float>(0, 0.18, -5.88), color: neonPink, unlit: true))
        root.addChild(box(size: SIMD3<Float>(0.06, 0.07, 11.6),
                          at: SIMD3<Float>(7.88, 0.18, 0), color: neonPink, unlit: true))
    }

    // MARK: - Lights

    private static func addLights(to root: Entity) {
        // Soft top light so lit materials read clearly
        let sun = Entity()
        sun.components.set(DirectionalLightComponent(color: .white, intensity: 2500))
        sun.orientation = simd_quatf(angle: -1.1, axis: SIMD3<Float>(1, 0, 0))
        root.addChild(sun)

        // Coloured point lights over the main areas
        let spots: [(SIMD3<Float>, UIColor)] = [
            (SIMD3<Float>(0, 3.1, 1.0), neonPink),
            (SIMD3<Float>(-6.6, 2.8, -0.4), neonCyan),
            (SIMD3<Float>(0, 2.9, -4.6), neonPurple),
            (SIMD3<Float>(6.2, 2.8, 0), neonPurple)
        ]
        for (position, color) in spots {
            let light = Entity()
            light.components.set(PointLightComponent(color: color, intensity: 7000,
                                                     attenuationRadius: 11))
            light.position = position
            root.addChild(light)
        }
    }
}
