//
//  ClubScene.swift
//  Velvet Club
//
//  Procedural club at the shared ClubLayout size: 40 by 30
//  metres, floor y = 0, DJ stage north, bar west, VIP table
//  sections east and south, dance floor centre. This is the
//  fallback room when the Blender USDZ is missing, and it is
//  built to the same contract so characters, bounds and camera
//  work identically either way.
//
//  Animated effects live outside the procedural group: dance
//  floor tiles, rotating light beams and colour-cycling point
//  lights stay on even when the Blender club replaces the room,
//  so the floor always moves with colour and beams sweep the
//  room. GameViewModel animates them by name: tile_*, beam_*,
//  clubLight_*.
//

import RealityKit
import simd
import UIKit

enum ClubScene {

    static let neonPink = UIColor(red: 0.95, green: 0.05, blue: 0.42, alpha: 1)
    static let neonCyan = UIColor(red: 0.0, green: 0.72, blue: 0.95, alpha: 1)
    static let neonPurple = UIColor(red: 0.42, green: 0.08, blue: 0.95, alpha: 1)
    static let neonGold = UIColor(red: 1.0, green: 0.72, blue: 0.20, alpha: 1)
    static let neonGreen = UIColor(red: 0.02, green: 0.95, blue: 0.28, alpha: 1)
    private static let wallColor = UIColor(red: 0.09, green: 0.07, blue: 0.13, alpha: 1)
    private static let floorColor = UIColor(red: 0.06, green: 0.05, blue: 0.09, alpha: 1)
    private static let furnitureColor = UIColor(red: 0.15, green: 0.11, blue: 0.21, alpha: 1)
    private static let seatColor = UIColor(red: 0.34, green: 0.09, blue: 0.29, alpha: 1)

    /// Tile and beam colours cycled by GameViewModel.
    static let fxPalette: [UIColor] = [
        neonPink, neonCyan, neonPurple, neonGold, neonGreen,
        UIColor(red: 1.0, green: 0.30, blue: 0.20, alpha: 1)
    ]

    /// Procedural room, animated effects and lights. The room
    /// sits in a named group so GameViewModel can hide it when
    /// the Blender club USDZ loads. Effects and lights stay.
    static func build() -> Entity {
        let root = Entity()
        let procedural = Entity()
        procedural.name = "proceduralClub"
        addShell(to: procedural)
        addDJStage(to: procedural)
        addBar(to: procedural)
        addVIPSections(to: procedural)
        addNeonStrips(to: procedural)
        addTrusses(to: procedural)
        root.addChild(procedural)
        addDanceFloorTiles(to: root)
        addBeams(to: root)
        addLights(to: root)
        return root
    }

    // MARK: - Helpers

    private static func box(size: SIMD3<Float>, at position: SIMD3<Float>,
                            color: UIColor, unlit: Bool = false,
                            name: String? = nil) -> ModelEntity {
        let material: RealityKit.Material = unlit
            ? UnlitMaterial(color: color)
            : SimpleMaterial(color: color, roughness: 0.85, isMetallic: false)
        let entity = ModelEntity(mesh: .generateBox(size: size), materials: [material])
        entity.position = position
        if let name { entity.name = name }
        return entity
    }

    // MARK: - Room shell, 40 by 30, walls 7 high

    private static func addShell(to root: Entity) {
        let w = ClubLayout.roomWidth
        let d = ClubLayout.roomDepth
        let h = ClubLayout.wallHeight
        root.addChild(box(size: SIMD3<Float>(w, 0.1, d),
                          at: SIMD3<Float>(0, -0.05, 0), color: floorColor))
        root.addChild(box(size: SIMD3<Float>(w, h, 0.3),
                          at: SIMD3<Float>(0, h / 2, -d / 2), color: wallColor))
        root.addChild(box(size: SIMD3<Float>(w, h, 0.3),
                          at: SIMD3<Float>(0, h / 2, d / 2), color: wallColor))
        root.addChild(box(size: SIMD3<Float>(0.3, h, d),
                          at: SIMD3<Float>(-w / 2, h / 2, 0), color: wallColor))
        root.addChild(box(size: SIMD3<Float>(0.3, h, d),
                          at: SIMD3<Float>(w / 2, h / 2, 0), color: wallColor))
        // Dark ceiling so beams and neon read against it
        root.addChild(box(size: SIMD3<Float>(w, 0.2, d),
                          at: SIMD3<Float>(0, h, 0),
                          color: UIColor(red: 0.04, green: 0.03, blue: 0.06, alpha: 1)))
    }

    // MARK: - Animated dance floor tiles, 7 by 5 over 14 by 10

    private static func addDanceFloorTiles(to root: Entity) {
        let centre = ClubLayout.danceFloorCentre
        let columns = 7
        let rows = 5
        let tileW = ClubLayout.danceFloorWidth / Float(columns)
        let tileD = ClubLayout.danceFloorDepth / Float(rows)
        for column in 0..<columns {
            for row in 0..<rows {
                let x = centre.x - ClubLayout.danceFloorWidth / 2
                    + tileW * (Float(column) + 0.5)
                let z = centre.z - ClubLayout.danceFloorDepth / 2
                    + tileD * (Float(row) + 0.5)
                let color = fxPalette[(column + row) % fxPalette.count]
                root.addChild(box(
                    size: SIMD3<Float>(tileW - 0.12, 0.07, tileD - 0.12),
                    at: SIMD3<Float>(x, 0.035, z), color: color,
                    unlit: true, name: "tile_\(column)_\(row)"))
            }
        }
        // Glowing edge frame around the dance floor
        let frameY: Float = 0.09
        root.addChild(box(size: SIMD3<Float>(ClubLayout.danceFloorWidth + 0.4, 0.08, 0.18),
                          at: SIMD3<Float>(centre.x, frameY,
                                           centre.z - ClubLayout.danceFloorDepth / 2 - 0.1),
                          color: neonGold, unlit: true))
        root.addChild(box(size: SIMD3<Float>(ClubLayout.danceFloorWidth + 0.4, 0.08, 0.18),
                          at: SIMD3<Float>(centre.x, frameY,
                                           centre.z + ClubLayout.danceFloorDepth / 2 + 0.1),
                          color: neonGold, unlit: true))
    }

    // MARK: - Rotating light beams from ceiling trusses

    private static func addBeams(to root: Entity) {
        // Six beam pivots over the dance floor and stage. Each
        // pivot holds one long thin glowing box angled down.
        // GameViewModel rotates the pivots, so beams sweep.
        let pivots: [(Float, Float)] = [
            (-6, -5), (0, -5), (6, -5), (-6, 1), (0, 1), (6, 1)
        ]
        for (index, pivot) in pivots.enumerated() {
            let holder = Entity()
            holder.name = "beam_\(index)"
            holder.position = SIMD3<Float>(pivot.0, 6.6, pivot.1)
            let color = fxPalette[index % fxPalette.count]
            // Thin transparent shaft, alpha in the colour.
            // Blender beam cones rendered solid grey in
            // RealityKit because USD alpha did not transfer,
            // so beams are Swift geometry with known material.
            let beamColor = color.withAlphaComponent(0.35)
            let beam = box(size: SIMD3<Float>(0.14, 7.2, 0.14),
                           at: SIMD3<Float>(0, -3.4, 0), color: beamColor,
                           unlit: true)
            holder.addChild(beam)
            // Fixture head at the pivot
            holder.addChild(box(size: SIMD3<Float>(0.5, 0.4, 0.5),
                                at: .zero, color: furnitureColor))
            root.addChild(holder)
        }
    }

    // MARK: - DJ stage, north wall

    private static func addDJStage(to root: Entity) {
        // Raised stage platform, front edge near z -11
        root.addChild(box(size: SIMD3<Float>(16, 0.6, 3.6),
                          at: SIMD3<Float>(0, 0.3, -13), color: furnitureColor))
        root.addChild(box(size: SIMD3<Float>(16, 0.1, 0.18),
                          at: SIMD3<Float>(0, 0.62, -11.2), color: neonPink, unlit: true))
        // DJ booth on the stage
        root.addChild(box(size: SIMD3<Float>(5.2, 1.25, 1.2),
                          at: SIMD3<Float>(0, 1.22, -13.4), color: furnitureColor))
        root.addChild(box(size: SIMD3<Float>(5.5, 0.09, 1.35),
                          at: SIMD3<Float>(0, 1.89, -13.4), color: neonPurple, unlit: true))
        for side in [-1.0, 1.0] as [Float] {
            root.addChild(box(size: SIMD3<Float>(1.1, 0.14, 0.8),
                              at: SIMD3<Float>(1.25 * side, 2.0, -13.4),
                              color: UIColor(red: 0.05, green: 0.05, blue: 0.08, alpha: 1)))
        }
        // Big screen on the north wall behind the DJ
        root.addChild(box(size: SIMD3<Float>(11, 3.4, 0.15),
                          at: SIMD3<Float>(0, 4.6, -14.8), color: neonPurple, unlit: true))
        root.addChild(box(size: SIMD3<Float>(11.4, 0.22, 0.18),
                          at: SIMD3<Float>(0, 6.4, -14.8), color: neonPink, unlit: true))
        // Speaker stacks flanking the stage
        for side in [-1.0, 1.0] as [Float] {
            root.addChild(box(size: SIMD3<Float>(1.5, 3.6, 1.5),
                              at: SIMD3<Float>(6.4 * side, 1.8, -13.2), color: furnitureColor))
            root.addChild(box(size: SIMD3<Float>(1.15, 1.15, 0.08),
                              at: SIMD3<Float>(6.4 * side, 2.7, -12.42), color: neonPink, unlit: true))
            root.addChild(box(size: SIMD3<Float>(0.85, 0.85, 0.08),
                              at: SIMD3<Float>(6.4 * side, 1.25, -12.42), color: neonCyan, unlit: true))
        }
    }

    // MARK: - Bar, west wall

    private static func addBar(to root: Entity) {
        // Long counter with glowing top, front near x -17.4
        root.addChild(box(size: SIMD3<Float>(1.4, 1.15, 17),
                          at: SIMD3<Float>(-18.2, 0.58, 0), color: furnitureColor))
        root.addChild(box(size: SIMD3<Float>(1.6, 0.08, 17.4),
                          at: SIMD3<Float>(-18.2, 1.19, 0), color: neonCyan, unlit: true))
        // Back shelves with rows of glowing bottles
        for shelfY in [2.0, 2.9] as [Float] {
            root.addChild(box(size: SIMD3<Float>(0.4, 0.07, 16),
                              at: SIMD3<Float>(-19.5, shelfY, 0), color: furnitureColor))
            for index in 0..<26 {
                let z = -7.5 + Float(index) * 0.6
                let color = fxPalette[index % fxPalette.count]
                root.addChild(box(size: SIMD3<Float>(0.17, 0.5, 0.17),
                                  at: SIMD3<Float>(-19.5, shelfY + 0.29, z),
                                  color: color, unlit: true))
            }
        }
        // Drinks on the counter and stools in front
        for index in 0..<12 {
            let z = -7.7 + Float(index) * 1.4
            root.addChild(box(size: SIMD3<Float>(0.16, 0.3, 0.16),
                              at: SIMD3<Float>(-18.0, 1.38, z),
                              color: fxPalette[index % fxPalette.count], unlit: true))
            root.addChild(box(size: SIMD3<Float>(0.55, 0.09, 0.55),
                              at: SIMD3<Float>(-16.6, 0.8, z), color: seatColor))
            root.addChild(box(size: SIMD3<Float>(0.12, 0.76, 0.12),
                              at: SIMD3<Float>(-16.6, 0.38, z), color: furnitureColor))
        }
    }

    // MARK: - VIP table sections, east and south

    private static func addVIPSections(to root: Entity) {
        // East wall booths
        for index in 0..<4 {
            let z = -9 + Float(index) * 6
            addTableSection(to: root, at: SIMD3<Float>(16.5, 0, z),
                            benchOffset: SIMD3<Float>(2.3, 0, 0), index: index)
        }
        // South wall booths either side of the entrance
        addTableSection(to: root, at: SIMD3<Float>(-12, 0, 12.5),
                        benchOffset: SIMD3<Float>(0, 0, 2.1), index: 4)
        addTableSection(to: root, at: SIMD3<Float>(12, 0, 12.5),
                        benchOffset: SIMD3<Float>(0, 0, 2.1), index: 5)
        // Standing tables near the dance floor corners
        for (index, spot) in ([(-13.0, -10.0), (13.0, -10.0),
                              (-11.0, 8.5), (11.0, 8.5)] as [(Float, Float)]).enumerated() {
            addStandingTable(to: root, at: SIMD3<Float>(spot.0, 0, spot.1),
                             index: index)
        }
    }

    private static func addTableSection(to root: Entity, at centre: SIMD3<Float>,
                                        benchOffset: SIMD3<Float>, index: Int) {
        // Raised platform, table, bench seats, drinks, ice bucket glow
        root.addChild(box(size: SIMD3<Float>(5.4, 0.22, 5.4),
                          at: SIMD3<Float>(centre.x, 0.11, centre.z), color: furnitureColor))
        root.addChild(box(size: SIMD3<Float>(5.4, 0.07, 0.16),
                          at: SIMD3<Float>(centre.x, 0.24, centre.z - 2.7),
                          color: neonGold, unlit: true))
        root.addChild(box(size: SIMD3<Float>(1.7, 0.09, 1.7),
                          at: SIMD3<Float>(centre.x, 0.78, centre.z), color: furnitureColor))
        root.addChild(box(size: SIMD3<Float>(0.2, 0.72, 0.2),
                          at: SIMD3<Float>(centre.x, 0.4, centre.z), color: furnitureColor))
        let bench = centre + benchOffset
        root.addChild(box(size: SIMD3<Float>(0.9, 0.62, 3.4),
                          at: SIMD3<Float>(bench.x, 0.42, bench.z), color: seatColor))
        root.addChild(box(size: SIMD3<Float>(0.35, 1.15, 3.4),
                          at: SIMD3<Float>(bench.x + benchOffset.x * 0.22, 0.8, bench.z),
                          color: seatColor))
        // Bottles and glasses on the table
        for bottle in 0..<4 {
            let angle = Float(bottle) * 1.57
            root.addChild(box(size: SIMD3<Float>(0.15, 0.42, 0.15),
                              at: SIMD3<Float>(centre.x + cos(angle) * 0.5, 1.04,
                                               centre.z + sin(angle) * 0.5),
                              color: fxPalette[(index + bottle) % fxPalette.count],
                              unlit: true))
        }
        root.addChild(box(size: SIMD3<Float>(0.4, 0.3, 0.4),
                          at: SIMD3<Float>(centre.x, 0.98, centre.z),
                          color: neonCyan, unlit: true))
    }

    private static func addStandingTable(to root: Entity, at centre: SIMD3<Float>,
                                         index: Int) {
        root.addChild(box(size: SIMD3<Float>(1.1, 0.08, 1.1),
                          at: SIMD3<Float>(centre.x, 1.08, centre.z), color: furnitureColor))
        root.addChild(box(size: SIMD3<Float>(0.14, 1.04, 0.14),
                          at: SIMD3<Float>(centre.x, 0.52, centre.z), color: furnitureColor))
        for drink in 0..<3 {
            root.addChild(box(size: SIMD3<Float>(0.14, 0.3, 0.14),
                              at: SIMD3<Float>(centre.x - 0.3 + Float(drink) * 0.3,
                                               1.27, centre.z),
                              color: fxPalette[(index + drink) % fxPalette.count],
                              unlit: true))
        }
    }

    // MARK: - Neon strips and trusses

    private static func addNeonStrips(to root: Entity) {
        let w = ClubLayout.roomWidth
        let d = ClubLayout.roomDepth
        for (y, color) in [(4.6, neonCyan), (0.35, neonPink)] as [(Float, UIColor)] {
            root.addChild(box(size: SIMD3<Float>(w - 0.6, 0.1, 0.08),
                              at: SIMD3<Float>(0, y, -d / 2 + 0.2), color: color, unlit: true))
            root.addChild(box(size: SIMD3<Float>(w - 0.6, 0.1, 0.08),
                              at: SIMD3<Float>(0, y, d / 2 - 0.2), color: color, unlit: true))
            root.addChild(box(size: SIMD3<Float>(0.08, 0.1, d - 0.6),
                              at: SIMD3<Float>(-w / 2 + 0.2, y, 0), color: color, unlit: true))
            root.addChild(box(size: SIMD3<Float>(0.08, 0.1, d - 0.6),
                              at: SIMD3<Float>(w / 2 - 0.2, y, 0), color: color, unlit: true))
        }
    }

    private static func addTrusses(to root: Entity) {
        for z in [-9.0, -3.0, 3.0, 9.0] as [Float] {
            root.addChild(box(size: SIMD3<Float>(34, 0.28, 0.28),
                              at: SIMD3<Float>(0, 6.7, z), color: furnitureColor))
        }
        // Mirror ball over the dance floor
        let ball = ModelEntity(
            mesh: .generateSphere(radius: 0.85),
            materials: [SimpleMaterial(color: UIColor(white: 0.85, alpha: 1),
                                       roughness: 0.15, isMetallic: true)])
        ball.position = SIMD3<Float>(0, 5.9, -2)
        ball.name = "mirrorBall"
        root.addChild(ball)
    }

    // MARK: - Lights, REALISM.md starting values
    //
    // Four point lights maximum, no white directional wash.
    // Green key over the dance floor, magenta and cyan fills,
    // warm DJ light. GameViewModel pulses intensity on the
    // beat and keeps these colours. No image based lighting:
    // its initializer differs across OS versions and failed
    // the run 3 compile, point lights carry the room.
    // Previous rig was six 26000 intensity lights cycling
    // every colour plus a white directional, which washed the
    // room pastel and flattened the cast.

    static let lightRig: [(name: String, position: SIMD3<Float>,
                            color: UIColor, intensity: Float,
                            radius: Float)] = [
        ("clubLight_0", SIMD3<Float>(0, 6.2, -2),
         UIColor(red: 0.05, green: 1.0, blue: 0.30, alpha: 1), 4000, 18),
        ("clubLight_1", SIMD3<Float>(-10, 5.8, -6),
         UIColor(red: 1.0, green: 0.10, blue: 0.55, alpha: 1), 2200, 15),
        ("clubLight_2", SIMD3<Float>(10, 5.8, -6),
         UIColor(red: 0.05, green: 0.75, blue: 1.0, alpha: 1), 2200, 15),
        ("clubLight_3", SIMD3<Float>(0, 5.6, -11),
         UIColor(red: 1.0, green: 0.62, blue: 0.25, alpha: 1), 3000, 14)
    ]

    private static func addLights(to root: Entity) {
        for spec in lightRig {
            let light = Entity()
            light.name = spec.name
            light.components.set(PointLightComponent(
                color: spec.color, intensity: spec.intensity,
                attenuationRadius: spec.radius))
            light.position = spec.position
            root.addChild(light)
        }
    }
}
