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
//  Lighting is layered for depth, like a real club photo,
//  back to front: LED wall halo wash, stage uplights and DJ
//  key, dancer platform edge glow, rim lights behind the
//  crowd so foreground heads silhouette with coloured edges,
//  truss moving spots, thin laser beams crossing the whole
//  room, dark dance tile glow and reflection streaks, neon
//  practicals, brief strobe and audience blinder accents.
//  Dark corners stay dark: short light radii, dimmed neon,
//  SwiftUI vignette in the club. Lasers are thin emissive
//  lines only, a few centimetres across, never solid cones,
//  shafts or floor discs, and they add no dynamic lights.
//  Effects live outside the procedural group and stay on
//  when the Blender club replaces the room. GameViewModel
//  animates by name: tile_*, movingHead_*, laser_*,
//  laserHolder_*, clubLight_*, ledHalo_*, stageUp_*,
//  platformGlow_*, reflection_*, strobe_*, blinder_*.
//

import RealityKit
import simd
import UIKit

@MainActor
enum ClubScene {

    static let neonPink = UIColor(red: 0.95, green: 0.05, blue: 0.42, alpha: 1)
    static let neonCyan = UIColor(red: 0.0, green: 0.72, blue: 0.95, alpha: 1)
    static let neonPurple = UIColor(red: 0.42, green: 0.08, blue: 0.95, alpha: 1)
    static let neonGold = UIColor(red: 1.0, green: 0.72, blue: 0.20, alpha: 1)
    static let neonGreen = UIColor(red: 0.02, green: 0.95, blue: 0.28, alpha: 1)
    private static let wallColor = UIColor(red: 0.09, green: 0.07, blue: 0.13, alpha: 1)
    private static let floorColor = UIColor(red: 0.04, green: 0.035, blue: 0.05, alpha: 1)
    private static let furnitureColor = UIColor(red: 0.15, green: 0.11, blue: 0.21, alpha: 1)
    private static let seatColor = UIColor(red: 0.34, green: 0.09, blue: 0.29, alpha: 1)

    /// Tile colours cycled by GameViewModel.
    static let fxPalette: [UIColor] = [
        neonPink, neonCyan, neonPurple, neonGold, neonGreen,
        UIColor(red: 1.0, green: 0.30, blue: 0.20, alpha: 1)
    ]

    /// Dance tile cycle, dark and saturated so the floor
    /// glows under the lasers instead of shouting over
    /// them: deep green, magenta, cyan, purple at roughly
    /// a third of full neon brightness. No gold or red,
    /// those read as fairground. GameViewModel applies
    /// the same dark colours to the club USDZ tile groups.
    static let tilePalette: [UIColor] = [
        UIColor(red: 0.0, green: 0.34, blue: 0.13, alpha: 1),
        UIColor(red: 0.40, green: 0.02, blue: 0.19, alpha: 1),
        UIColor(red: 0.0, green: 0.28, blue: 0.40, alpha: 1),
        UIColor(red: 0.17, green: 0.03, blue: 0.40, alpha: 1)
    ]

    /// Moving head rig: real SpotLightComponent fixtures over
    /// the dance floor. GameViewModel aims each head at a
    /// moving target point so light lands on the floor and
    /// crowd. Intensity in lumens near the Apple default
    /// 6740, radius covers the 6.6m drop to the floor with
    /// headroom. No floor discs under the targets: the
    /// lasers carry the moving geometry, the spots carry
    /// the actual light.
    static var movingHeadRig: [(position: SIMD3<Float>,
                                 color: UIColor,
                                 intensity: Float)] {
        authoredMovingHeadRig.map {
            (position: $0.position, color: $0.color,
             intensity: $0.intensity
                * Float(VelvetPackStore.number(
                    "club.movingHeadIntensityScale", 1)))
        }
    }
    private static let authoredMovingHeadRig: [(position: SIMD3<Float>,
                                 color: UIColor,
                                 intensity: Float)] = [
        (SIMD3<Float>(-6, 6.6, -5), neonGreen, 9500),
        (SIMD3<Float>(0, 6.6, -5), neonPink, 8500),
        (SIMD3<Float>(6, 6.6, -5), neonCyan, 8500),
        (SIMD3<Float>(-6, 6.6, 1), neonPurple, 8000),
        (SIMD3<Float>(0, 6.6, 1), neonGreen, 9500),
        (SIMD3<Float>(6, 6.6, 1), neonPink, 8000)
    ]

    /// Laser colours: bright cores, green dominant with
    /// magenta and cyan accents, matching the spot rig.
    static let laserGreen = UIColor(
        red: 0.22, green: 1.0, blue: 0.42, alpha: 1)
    static let laserMagenta = UIColor(
        red: 1.0, green: 0.16, blue: 0.62, alpha: 1)
    static let laserCyan = UIColor(
        red: 0.16, green: 0.85, blue: 1.0, alpha: 1)

    /// Laser rig for the whole club, three depth layers:
    /// stage fans over the crowd, high truss beams
    /// crossing overhead, wall and back beams raking in
    /// from the sides. Beams sharing an emitter sweep in
    /// unison, so fans move as patterns, not spaghetti. Each beam is one thin emissive
    /// box a few centimetres across, no cone, no shaft, no
    /// endpoint disc, and no dynamic light, so the light
    /// cap and memory budget are unchanged. GameViewModel
    /// sweeps each target point by the sweep amplitude at
    /// the given speed and phase, re-aims the pivot and
    /// stretches the beam to reach, so beams sweep and
    /// cross like a real laser show. Floor targets sweep
    /// across the floor, wall targets sweep along the wall.
    static var laserRig: [(origin: SIMD3<Float>,
                            target: SIMD3<Float>,
                            color: UIColor,
                            sweep: SIMD3<Float>,
                            speed: Float, phase: Float,
                            thickness: Float)] {
        let speedScale = Float(VelvetPackStore.number(
            "club.laserSpeedScale", 1))
        let thicknessScale = Float(VelvetPackStore.number(
            "club.laserThicknessScale", 1))
        return authoredLaserRig.map {
            (origin: $0.origin, target: $0.target,
             color: $0.color, sweep: $0.sweep,
             speed: $0.speed * speedScale, phase: $0.phase,
             thickness: $0.thickness * thicknessScale)
        }
    }
    private static let authoredLaserRig: [(origin: SIMD3<Float>,
                            target: SIMD3<Float>,
                            color: UIColor,
                            sweep: SIMD3<Float>,
                            speed: Float, phase: Float,
                            thickness: Float)] = [
        // Stage fans from both speaker stacks, sweeping
        // in unison so each fan moves as one pattern
        (SIMD3<Float>(-6.4, 4.6, -12.6), SIMD3<Float>(-12, 0.14, 8), laserGreen, SIMD3<Float>(2.0, 0, 1.4), 0.55, 0.0, 0.034),
        (SIMD3<Float>(-6.4, 4.6, -12.6), SIMD3<Float>(-4, 0.14, 10), laserGreen, SIMD3<Float>(2.0, 0, 1.4), 0.55, 0.0, 0.034),
        (SIMD3<Float>(-6.4, 4.6, -12.6), SIMD3<Float>(4, 0.14, 10), laserGreen, SIMD3<Float>(2.0, 0, 1.4), 0.55, 0.0, 0.034),
        (SIMD3<Float>(-6.4, 4.6, -12.6), SIMD3<Float>(12, 2.2, 14.7), laserMagenta, SIMD3<Float>(2.0, 0.6, 0), 0.55, 0.0, 0.030),
        (SIMD3<Float>(6.4, 4.6, -12.6), SIMD3<Float>(12, 0.14, 8), laserGreen, SIMD3<Float>(-2.0, 0, 1.4), 0.55, 2.1, 0.034),
        (SIMD3<Float>(6.4, 4.6, -12.6), SIMD3<Float>(4, 0.14, 10), laserGreen, SIMD3<Float>(-2.0, 0, 1.4), 0.55, 2.1, 0.034),
        (SIMD3<Float>(6.4, 4.6, -12.6), SIMD3<Float>(-4, 0.14, 10), laserGreen, SIMD3<Float>(-2.0, 0, 1.4), 0.55, 2.1, 0.034),
        (SIMD3<Float>(6.4, 4.6, -12.6), SIMD3<Float>(-12, 2.2, 14.7), laserCyan, SIMD3<Float>(-2.0, 0.6, 0), 0.55, 2.1, 0.030),
        // Centre fan over the dance floor from the LED wall
        (SIMD3<Float>(0, 6.2, -14.4), SIMD3<Float>(-10, 0.14, 2), laserGreen, SIMD3<Float>(1.6, 0, 1.2), 0.48, 4.0, 0.032),
        (SIMD3<Float>(0, 6.2, -14.4), SIMD3<Float>(0, 0.14, 6), laserCyan, SIMD3<Float>(1.6, 0, 1.2), 0.48, 4.0, 0.032),
        (SIMD3<Float>(0, 6.2, -14.4), SIMD3<Float>(10, 0.14, 2), laserMagenta, SIMD3<Float>(1.6, 0, 1.2), 0.48, 4.0, 0.032),
        // High truss layer crossing overhead
        (SIMD3<Float>(-8, 6.6, -9), SIMD3<Float>(6, 0.14, 4), laserGreen, SIMD3<Float>(2.2, 0, 1.6), 0.45, 1.2, 0.028),
        (SIMD3<Float>(8, 6.6, -9), SIMD3<Float>(-6, 0.14, 4), laserGreen, SIMD3<Float>(-2.2, 0, 1.6), 0.45, 1.2, 0.028),
        (SIMD3<Float>(0, 6.6, -9), SIMD3<Float>(0, 2.5, 14.7), laserMagenta, SIMD3<Float>(3.2, 0.7, 0), 0.40, 3.3, 0.026),
        (SIMD3<Float>(-10, 6.6, -3), SIMD3<Float>(14, 3.0, 8), laserGreen, SIMD3<Float>(1.4, 0.8, 2.0), 0.58, 0.6, 0.028),
        (SIMD3<Float>(10, 6.6, -3), SIMD3<Float>(-14, 3.0, 8), laserGreen, SIMD3<Float>(-1.4, 0.8, 2.0), 0.58, 0.6, 0.028),
        (SIMD3<Float>(-10, 6.6, 3), SIMD3<Float>(10, 1.2, -12), laserGreen, SIMD3<Float>(2.0, 0.6, 1.0), 0.52, 2.8, 0.028),
        (SIMD3<Float>(10, 6.6, 3), SIMD3<Float>(-10, 1.2, -12), laserCyan, SIMD3<Float>(-2.0, 0.6, 1.0), 0.52, 2.8, 0.028),
        // Wall layer raking in from bar and VIP walls
        (SIMD3<Float>(-19.4, 5.2, -2), SIMD3<Float>(8, 0.14, -8), laserCyan, SIMD3<Float>(1.6, 0, 2.2), 0.50, 5.1, 0.030),
        (SIMD3<Float>(-19.4, 5.2, -2), SIMD3<Float>(8, 2.5, 6), laserGreen, SIMD3<Float>(1.6, 0.7, 1.8), 0.50, 5.1, 0.030),
        (SIMD3<Float>(19.4, 5.2, -2), SIMD3<Float>(-8, 0.14, -8), laserMagenta, SIMD3<Float>(-1.6, 0, 2.2), 0.50, 1.9, 0.030),
        (SIMD3<Float>(19.4, 5.2, -2), SIMD3<Float>(-8, 2.5, 6), laserGreen, SIMD3<Float>(-1.6, 0.7, 1.8), 0.50, 1.9, 0.030),
        // Back wall beams over the crowd toward the stage
        (SIMD3<Float>(-10, 5.6, 14.6), SIMD3<Float>(-6, 0.14, -9), laserGreen, SIMD3<Float>(2.0, 0, 1.4), 0.62, 4.6, 0.032),
        (SIMD3<Float>(0, 5.6, 14.6), SIMD3<Float>(0, 2.2, -13.5), laserCyan, SIMD3<Float>(2.6, 0.6, 0), 0.62, 4.6, 0.030),
        (SIMD3<Float>(10, 5.6, 14.6), SIMD3<Float>(6, 0.14, -9), laserGreen, SIMD3<Float>(-2.0, 0, 1.4), 0.62, 4.6, 0.032)
    ]

    /// Active lasers capped at 16, spread across stage,
    /// centre, truss, wall and back layers so the whole
    /// club still reads, with fewer entities and shared
    /// materials at install time. GameViewModel sweeps
    /// against this list, never the full rig table.
    static var laserActiveRigAll: [(origin: SIMD3<Float>,
                            target: SIMD3<Float>,
                            color: UIColor,
                            sweep: SIMD3<Float>,
                            speed: Float, phase: Float,
                            thickness: Float)] {
            let authored = [0, 1, 2, 3, 4, 5, 6, 7, 8, 10,
                            13, 15, 17, 20, 22, 24]
            let listed = VelvetPackStore.list(
                "club.laserIndices", []).compactMap { Int($0) }
            let indices = listed.isEmpty ? authored : listed
            return indices.filter {
                $0 >= 0 && $0 < laserRig.count
            }.map { laserRig[$0] }
    }

    /// Tier laser cap. Safe devices install none;
    /// Medium keeps 8 of the 16 authored beams.
    /// Thermal scaling hides extras at runtime.
    static var laserActiveRig: [(origin: SIMD3<Float>,
                            target: SIMD3<Float>,
                            color: UIColor,
                            sweep: SIMD3<Float>,
                            speed: Float, phase: Float,
                            thickness: Float)] {
        Array(laserActiveRigAll.prefix(
            VelvetPackStore.flag("club.lasersEnabled", true)
                ? min(DeviceProfile.budget.lasers,
                      max(0, Int(VelvetPackStore.number("club.maxLasers", 16))))
                : 0))
    }

    /// Procedural room, animated effects and lights. The room
    /// sits in a named group so GameViewModel can hide it when
    /// the Blender club USDZ loads. Effects and lights stay.
    /// Launch-safe build: room geometry and two point
    /// lights only. No tiles, moving heads, lasers or
    /// layered effects, so no effect shader compiles
    /// beside the first character skeleton. Effects
    /// install later, staggered, behind gameplay via
    /// the add*Effects calls below.
    @MainActor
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
        addLights(to: root, limit: Int(VelvetPackStore.number("club.initialLights", 2)))
        return root
    }

    /// Effect installs, one group at a time so the
    /// caller can breadcrumb and yield between groups.
    @MainActor
    static func addTileAndHeadEffects(to root: Entity) {
        if root.findEntity(named: "tile_0_0") == nil {
            addDanceFloorTiles(to: root)
        }
        if root.findEntity(named: "movingHead_0") == nil {
            addMovingHeads(to: root)
        }
    }

    @MainActor
    static func addLaserEffects(to root: Entity) {
        guard DeviceProfile.budget.lasers > 0 else { return }
        if root.findEntity(named: "laser_00") == nil {
            addLasers(to: root)
        }
    }

    @MainActor
    static func addLayeredEffects(to root: Entity) {
        if root.findEntity(named: "clubLight_2") == nil {
            addLayeredStageLights(to: root)
            addLights(to: root, limit: Int(VelvetPackStore.number("club.layeredLights", 4)), skip: Int(VelvetPackStore.number("club.initialLights", 2)))
        }
    }

    // MARK: - Helpers
    //
    // Shared MeshResource and Material instances. The
    // previous path allocated a unique box mesh and a
    // unique material for every tile, bottle, stool and
    // fixture, which spiked residency at effects install.

    @MainActor private static var boxMeshes: [String: MeshResource] = [:]
    @MainActor private static var unlitMaterials: [String: UnlitMaterial] = [:]
    @MainActor private static var simpleMaterials: [String: SimpleMaterial] = [:]

    private static func colorKey(_ color: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "%.3f_%.3f_%.3f_%.3f", r, g, b, a)
    }

    @MainActor
    private static func sharedBoxMesh(_ size: SIMD3<Float>) -> MeshResource {
        let key = String(format: "%.3f_%.3f_%.3f", size.x, size.y, size.z)
        if let cached = boxMeshes[key] { return cached }
        let mesh = MeshResource.generateBox(size: size)
        boxMeshes[key] = mesh
        return mesh
    }

    @MainActor
    private static func sharedUnlit(_ color: UIColor) -> UnlitMaterial {
        let key = colorKey(color)
        if let cached = unlitMaterials[key] { return cached }
        let material = UnlitMaterial(color: color)
        unlitMaterials[key] = material
        return material
    }

    @MainActor
    private static func sharedSimple(_ color: UIColor) -> SimpleMaterial {
        let key = colorKey(color)
        if let cached = simpleMaterials[key] { return cached }
        let material = SimpleMaterial(
            color: color, roughness: 0.85, isMetallic: false)
        simpleMaterials[key] = material
        return material
    }

    @MainActor
    private static func box(size: SIMD3<Float>, at position: SIMD3<Float>,
                            color: UIColor, unlit: Bool = false,
                            name: String? = nil) -> ModelEntity {
        let material: RealityKit.Material = unlit
            ? sharedUnlit(color)
            : sharedSimple(color)
        let entity = ModelEntity(
            mesh: sharedBoxMesh(size), materials: [material])
        entity.position = position
        if let name { entity.name = name }
        return entity
    }

    // MARK: - Room shell, 40 by 30, walls 7 high

    @MainActor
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
        // Dark ceiling so lasers and neon read against it
        root.addChild(box(size: SIMD3<Float>(w, 0.2, d),
                          at: SIMD3<Float>(0, h, 0),
                          color: UIColor(red: 0.04, green: 0.03, blue: 0.06, alpha: 1)))
    }

    // MARK: - Animated dance floor tiles, 7 by 5 over 14 by 10

    @MainActor
    private static func addDanceFloorTiles(to root: Entity) {
        let centre = ClubLayout.danceFloorCentre
        let columns = max(1, Int(VelvetPackStore.number("club.tileColumns", 7)))
        let rows = max(1, Int(VelvetPackStore.number("club.tileRows", 5)))
        let tileW = ClubLayout.danceFloorWidth / Float(columns)
        let tileD = ClubLayout.danceFloorDepth / Float(rows)
        for column in 0..<columns {
            for row in 0..<rows {
                let x = centre.x - ClubLayout.danceFloorWidth / 2
                    + tileW * (Float(column) + 0.5)
                let z = centre.z - ClubLayout.danceFloorDepth / 2
                    + tileD * (Float(row) + 0.5)
                let color = tilePalette[(column + row) % tilePalette.count]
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
                          color: dimmed(neonGold, by: 0.32), unlit: true))
        root.addChild(box(size: SIMD3<Float>(ClubLayout.danceFloorWidth + 0.4, 0.08, 0.18),
                          at: SIMD3<Float>(centre.x, frameY,
                                           centre.z + ClubLayout.danceFloorDepth / 2 + 0.1),
                          color: dimmed(neonGold, by: 0.32), unlit: true))
    }

    // MARK: - Moving heads, real spotlights, no floor discs
    //
    // These are actual spotlights: SpotLightComponent shines
    // along local -Z (Apple docs), GameViewModel aims each
    // holder at a moving floor target so the light itself
    // sweeps the tiles and crowd. Nothing is drawn on the
    // floor under the target. Fixture head is small and
    // dark with a small emissive lens block.

    /// Colour scaled toward black, stands in for glow
    /// alpha since unlit alpha rendered solid on device.
    @MainActor
    private static func dimmed(_ color: UIColor,
                               by factor: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return UIColor(red: r * factor, green: g * factor,
                       blue: b * factor, alpha: 1)
    }

    @MainActor
    private static func addMovingHeads(to root: Entity) {
        for (index, spec) in movingHeadRig.enumerated() {
            let holder = Entity()
            holder.name = "movingHead_\(index)"
            holder.position = spec.position
            // Mobile LOD light budget: four real moving
            // spots, the other two fixtures stay emissive
            // only. Lasers are emissive geometry and do not
            // touch this budget.
            if index < PerformanceGovernor.shared.effectiveMovingHeadsLit {
                holder.components.set(SpotLightComponent(
                    color: spec.color, intensity: spec.intensity,
                    innerAngleInDegrees: Float(VelvetPackStore.number("club.movingHeadInnerAngle", 17)),
                    outerAngleInDegrees: Float(VelvetPackStore.number("club.movingHeadOuterAngle", 31)),
                    attenuationRadius: Float(VelvetPackStore.number("club.movingHeadRadius", 17))))
            }
            // Fixture body and glowing lens block
            holder.addChild(box(size: SIMD3<Float>(0.42, 0.34, 0.42),
                                at: .zero, color: furnitureColor))
            holder.addChild(box(
                size: SIMD3<Float>(0.20, 0.20, 0.20),
                at: SIMD3<Float>(0, -0.20, 0),
                color: spec.color, unlit: true))
            root.addChild(holder)
        }
    }

    // MARK: - Laser beams, thin emissive lines, whole club
    //
    // One unit box mesh shared by every beam: the holder
    // scale sets thickness across and length along local
    // -Z, the beam child sits half a unit down -Z so it
    // stretches from the emitter to the target. Sweeping
    // is transform only in GameViewModel, no material
    // writes per frame and no dynamic lights, so the light
    // cap and memory budget stay where they were. The
    // removed floor discs were the only cylinder geometry
    // in the lighting rig, these boxes are lighter.

    @MainActor
    private static func addLasers(to root: Entity) {
        let beamMesh = MeshResource.generateBox(
            size: SIMD3<Float>(1, 1, 1))
        let fixtureMesh = MeshResource.generateBox(
            size: SIMD3<Float>(0.20, 0.16, 0.26))
        let lensMesh = MeshResource.generateBox(
            size: SIMD3<Float>(0.13, 0.13, 0.13))
        let fixtureMaterial = sharedSimple(furnitureColor)
        // Three shared beam materials for all 16 lasers.
        // One material per beam forced 25 separate
        // pipeline states at scene build.
        let beamMaterials: [UIColor: UnlitMaterial] = [
            laserGreen: sharedUnlit(laserGreen),
            laserMagenta: sharedUnlit(laserMagenta),
            laserCyan: sharedUnlit(laserCyan)
        ]
        for (index, spec) in laserActiveRig.enumerated() {
            let pivot = Entity()
            pivot.name = String(format: "laser_%02d", index)
            pivot.position = spec.origin
            aim(pivot, from: spec.origin, at: spec.target)
            let material = beamMaterials[spec.color]
                ?? sharedUnlit(spec.color)
            let holder = Entity()
            holder.name = String(
                format: "laserHolder_%02d", index)
            holder.scale = SIMD3<Float>(
                spec.thickness, spec.thickness,
                simd_length(spec.target - spec.origin))
            let beam = ModelEntity(
                mesh: beamMesh, materials: [material])
            beam.name = "laserBeam"
            beam.position = SIMD3<Float>(0, 0, -0.5)
            holder.addChild(beam)
            pivot.addChild(holder)
            // Emitter head: dark fixture behind a glowing
            // lens block, both turn with the sweep.
            let fixture = ModelEntity(
                mesh: fixtureMesh,
                materials: [fixtureMaterial])
            fixture.position = SIMD3<Float>(0, 0, 0.14)
            pivot.addChild(fixture)
            let lens = ModelEntity(
                mesh: lensMesh, materials: [material])
            lens.position = SIMD3<Float>(0, 0, -0.04)
            pivot.addChild(lens)
            root.addChild(pivot)
        }
    }


    // MARK: - Layered stage lighting, depth back to front
    //
    // Layer 1 LED wall halo frame behind the DJ, layer 3
    // stage uplights and dancer platform glow, reflection
    // streaks on the floor in front of the stage, layer 6
    // strobe panels and audience blinders. Real dynamic
    // lights stay capped: 4 moving spots, 2 stage uplight
    // spots, 4 point lights. Lasers, platform edge glow,
    // halos, streaks and panels are unlit emissive
    // geometry, no extra lights. Intensity hierarchy:
    // truss spots brightest,
    // uplights next, rim and floor points lower, emissive
    // practicals dimmest. Colours coordinated green,
    // magenta, cyan across every layer.

    /// Stage uplight rig, aimed up at the DJ and LED wall.
    static var stageUpRig: [(position: SIMD3<Float>,
                              target: SIMD3<Float>,
                              color: UIColor,
                              intensity: Float)] {
        authoredStageUpRig.map {
            (position: $0.position, target: $0.target,
             color: $0.color, intensity: $0.intensity
                * Float(VelvetPackStore.number(
                    "club.stageUpIntensityScale", 1)))
        }
    }
    private static let authoredStageUpRig: [(position: SIMD3<Float>,
                              target: SIMD3<Float>,
                              color: UIColor,
                              intensity: Float)] = [
        (SIMD3<Float>(-4.2, 1.05, -11.3),
         SIMD3<Float>(-1.5, 4.8, -14.8), neonMagenta, 5200),
        (SIMD3<Float>(4.2, 1.05, -11.3),
         SIMD3<Float>(1.5, 4.8, -14.8), neonCyan, 5200)
    ]

    static let neonMagenta = neonPink

    /// Dancer platforms, app coords from CLUB-LAYOUT.md:
    /// Blender (x, y) becomes app (x, -y), top height 0.69.
    static let platformSpots: [(position: SIMD3<Float>,
                                 color: UIColor)] = [
        (SIMD3<Float>(-5.6, 0.69, -9.2), neonGreen),
        (SIMD3<Float>(5.6, 0.69, -9.2), neonPink),
        (SIMD3<Float>(-9.3, 0.69, -2), neonCyan),
        (SIMD3<Float>(9.3, 0.69, -2), neonGreen)
    ]

    @MainActor
    private static func aim(_ entity: Entity,
                            from position: SIMD3<Float>,
                            at target: SIMD3<Float>) {
        let direction = simd_normalize(target - position)
        let forward = SIMD3<Float>(0, 0, -1)
        let axis = simd_cross(forward, direction)
        let length = simd_length(axis)
        guard length > 0.0001 else { return }
        let angle = acos(max(-1, min(1,
            simd_dot(forward, direction))))
        entity.orientation = simd_quatf(
            angle: angle, axis: axis / length)
    }

    @MainActor
    private static func addLayeredStageLights(to root: Entity) {
        // Layer 1: LED wall halo frame. Border bars around
        // the 13 by 4.6 wall at z -14.85, centre height 4.6,
        // set just in front so the wall texture stays clear.
        // GameViewModel slow cycles the colour.
        let haloZ: Float = -14.68
        let haloBars: [(size: SIMD3<Float>,
                        at: SIMD3<Float>)] = [
            (SIMD3<Float>(13.8, 0.28, 0.10),
             SIMD3<Float>(0, 7.05, haloZ)),
            (SIMD3<Float>(13.8, 0.28, 0.10),
             SIMD3<Float>(0, 2.15, haloZ)),
            (SIMD3<Float>(0.28, 5.2, 0.10),
             SIMD3<Float>(-6.9, 4.6, haloZ)),
            (SIMD3<Float>(0.28, 5.2, 0.10),
             SIMD3<Float>(6.9, 4.6, haloZ))
        ]
        for (index, bar) in haloBars.enumerated() {
            root.addChild(box(
                size: bar.size, at: bar.at,
                color: dimmed(neonPink, by: 0.55), unlit: true,
                name: "ledHalo_\(index)"))
        }
        // Wide dim wash panel above the stage, fake spill
        // from the LED wall onto the ceiling edge.
        root.addChild(box(
            size: SIMD3<Float>(15, 0.08, 2.2),
            at: SIMD3<Float>(0, 7.35, -13.6),
            color: dimmed(neonPurple, by: 0.30), unlit: true,
            name: "ledHalo_4"))

        // Layer 3a: stage uplights, real spots washing up
        // the DJ booth and LED wall, fixture can plus lens
        // halo at the stage front edge.
        for (index, spec) in stageUpRig.enumerated() {
            let holder = Entity()
            holder.name = "stageUp_\(index)"
            holder.position = spec.position
            holder.components.set(SpotLightComponent(
                color: spec.color, intensity: spec.intensity,
                innerAngleInDegrees: Float(VelvetPackStore.number("club.stageUpInnerAngle", 24)),
                outerAngleInDegrees: Float(VelvetPackStore.number("club.stageUpOuterAngle", 42)),
                attenuationRadius: Float(VelvetPackStore.number("club.stageUpRadius", 13))))
            aim(holder, from: spec.position, at: spec.target)
            holder.addChild(box(
                size: SIMD3<Float>(0.30, 0.30, 0.34), at: .zero,
                color: furnitureColor))
            holder.addChild(box(
                size: SIMD3<Float>(0.17, 0.17, 0.17),
                at: SIMD3<Float>(0, 0.12, -0.16),
                color: spec.color, unlit: true))
            root.addChild(holder)
        }

        // Layer 3b: dancer platform glow. Thin emissive
        // edge bars around each platform top, so dancers
        // stand in a square of coloured light. No discs.
        for (index, spot) in platformSpots.enumerated() {
            let glow = Entity()
            glow.name = "platformGlow_\(index)"
            glow.position = spot.position
            let edge = dimmed(spot.color, by: 0.55)
            let bars: [(size: SIMD3<Float>,
                        at: SIMD3<Float>)] = [
                (SIMD3<Float>(2.0, 0.05, 0.09),
                 SIMD3<Float>(0, 0.03, -1.0)),
                (SIMD3<Float>(2.0, 0.05, 0.09),
                 SIMD3<Float>(0, 0.03, 1.0)),
                (SIMD3<Float>(0.09, 0.05, 2.0),
                 SIMD3<Float>(-1.0, 0.03, 0)),
                (SIMD3<Float>(0.09, 0.05, 2.0),
                 SIMD3<Float>(1.0, 0.03, 0))
            ]
            for bar in bars {
                glow.addChild(box(
                    size: bar.size, at: bar.at,
                    color: edge, unlit: true))
            }
            root.addChild(glow)
        }

        // Floor reflection streaks in front of the stage:
        // thin elongated bars, LED colours smeared toward
        // the dance floor like a polished club floor.
        let streaks: [(x: Float, color: UIColor)] = [
            (-4.5, neonPink), (-1.5, neonGreen),
            (1.5, neonCyan), (4.5, neonPink)
        ]
        for (index, streak) in streaks.enumerated() {
            let entity = box(
                size: SIMD3<Float>(0.55, 0.015, 3.6),
                at: SIMD3<Float>(streak.x, 0.145, -8.6),
                color: dimmed(streak.color, by: 0.28),
                unlit: true, name: "reflection_\(index)")
            root.addChild(entity)
        }

        // Layer 6: strobe panels at the stage front and
        // audience blinders on the truss ends. Dim grey at
        // rest, GameViewModel flashes them brief and rare:
        // strobe accent on the beat every few seconds,
        // blinders a short warm wash, never rapid flashing.
        for (index, x) in ([-6.0, 6.0] as [Float]).enumerated() {
            let panel = box(
                size: SIMD3<Float>(0.9, 0.28, 0.10),
                at: SIMD3<Float>(x, 2.7, -11.15),
                color: UIColor(white: 0.18, alpha: 1),
                unlit: true, name: "strobe_\(index)")
            root.addChild(panel)
        }
        for (index, x) in ([-8.0, 8.0] as [Float]).enumerated() {
            let panel = box(
                size: SIMD3<Float>(1.3, 0.42, 0.12),
                at: SIMD3<Float>(x, 6.25, -6),
                color: UIColor(white: 0.15, alpha: 1),
                unlit: true, name: "blinder_\(index)")
            root.addChild(panel)
        }
    }

    // MARK: - DJ stage, north wall

    @MainActor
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

    @MainActor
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

    @MainActor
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

    @MainActor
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

    @MainActor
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

    @MainActor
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

    @MainActor
    private static func addTrusses(to root: Entity) {
        for z in [-9.0, -3.0, 3.0, 9.0] as [Float] {
            root.addChild(box(size: SIMD3<Float>(34, 0.28, 0.28),
                              at: SIMD3<Float>(0, 6.7, z), color: furnitureColor))
        }
        // Mirror ball over the dance floor
        let ball = ModelEntity(
            mesh: .generateSphere(radius: 0.85),
            materials: [sharedSimple(UIColor(white: 0.85, alpha: 1))])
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

    // Point layer, below truss spots in the hierarchy:
    // green floor fill, magenta and cyan rim lights behind
    // the crowd at the stage sides so foreground heads and
    // shoulders catch coloured edges against the dark room,
    // warm DJ key. Short radii keep corners dark.
    static var lightRig: [(name: String, position: SIMD3<Float>,
                            color: UIColor, intensity: Float,
                            radius: Float)] {
        authoredLightRig.map {
            (name: $0.name, position: $0.position,
             color: $0.color, intensity: $0.intensity
                * Float(VelvetPackStore.number(
                    "club.lightIntensityScale", 1)),
             radius: $0.radius * Float(VelvetPackStore.number(
                    "club.lightRadiusScale", 1)))
        }
    }
    private static let authoredLightRig: [(name: String, position: SIMD3<Float>,
                            color: UIColor, intensity: Float,
                            radius: Float)] = [
        ("clubLight_0", SIMD3<Float>(0, 6.2, -2),
         UIColor(red: 0.05, green: 1.0, blue: 0.30, alpha: 1), 2600, 15),
        ("clubLight_1", SIMD3<Float>(-7, 3.1, -9.5),
         UIColor(red: 1.0, green: 0.10, blue: 0.55, alpha: 1), 2400, 11),
        ("clubLight_2", SIMD3<Float>(7, 3.1, -9.5),
         UIColor(red: 0.05, green: 0.75, blue: 1.0, alpha: 1), 2400, 11),
        ("clubLight_3", SIMD3<Float>(0, 5.6, -11.5),
         UIColor(red: 1.0, green: 0.62, blue: 0.25, alpha: 1), 2200, 12)
    ]

    @MainActor
    private static func addLights(to root: Entity,
                                  limit: Int = 4,
                                  skip: Int = 0) {
        for spec in lightRig.dropFirst(skip).prefix(limit - skip) {
            if root.findEntity(named: spec.name) != nil { continue }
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
