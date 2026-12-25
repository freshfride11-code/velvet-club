//
//  VenueScene.swift
//  Velvet Club
//
//  Procedural fallback for Phase 2 venues and the shared
//  venue dressing Swift owns: door glow markers at every
//  VenueLayout door and a plain warm light rig for venues
//  outside the club. If a venue USDZ is missing or fails
//  to parse, the fallback room shows at the exact layout
//  size with seat pads and obstacle blocks where the real
//  furniture belongs, so doors, seats, bounds and NPC
//  placement can still be tested. Never a blank scene.
//
//  No translucent cones or haze geometry here. The Phase 2
//  contract bans them in USDZ because RealityKit rendered
//  Blender alpha as grey solids, and the same rule is
//  kept for Swift geometry outside the club beams.
//

import RealityKit
import simd
import UIKit

@MainActor
enum VenueScene {

    private static let floorColor =
        UIColor(red: 0.10, green: 0.09, blue: 0.14, alpha: 1)
    private static let wallColor =
        UIColor(red: 0.16, green: 0.13, blue: 0.22, alpha: 1)
    private static let blockColor =
        UIColor(red: 0.24, green: 0.18, blue: 0.32, alpha: 1)
    private static let seatColor =
        UIColor(red: 0.42, green: 0.14, blue: 0.36, alpha: 1)

    /// Accent colour per venue, used for the fallback
    /// sign strip, door glow and seat pads.
    static func accentColor(for venue: Venue) -> UIColor {
        switch venue {
        case .club: return ClubScene.neonPink
        case .street: return ClubScene.neonCyan
        case .rooftop: return ClubScene.neonGold
        case .boutique: return ClubScene.neonPink
        case .apartment: return ClubScene.neonGreen
        case .chapel: return ClubScene.neonPurple
        case .mall, .hotel, .cafe, .burger, .museum: return ClubScene.neonGold
        case .cinema, .bistro, .arena, .casino: return ClubScene.neonPink
        case .dealership, .gym, .spa: return ClubScene.neonCyan
        }
    }

    private static func box(size: SIMD3<Float>,
                            at position: SIMD3<Float>,
                            color: UIColor,
                            unlit: Bool = false,
                            name: String? = nil) -> ModelEntity {
        let material: RealityKit.Material = unlit
            ? UnlitMaterial(color: color)
            : SimpleMaterial(color: color, roughness: 0.85,
                             isMetallic: false)
        let entity = ModelEntity(
            mesh: .generateBox(size: size), materials: [material])
        entity.position = position
        if let name { entity.name = name }
        return entity
    }

    /// Fallback room at layout size. Indoor venues get
    /// walls and a ceiling. Street and rooftop get a low
    /// perimeter so the space reads as outdoors and the
    /// camera can look over it. The venue name itself is
    /// in the HUD, the accent strip over the door side is
    /// the in-scene label stand-in until the USDZ sign
    /// arrives with the real venue file.
    static func makeFallbackRoom(layout: VenueLayout.Layout) -> Entity {
        let root = Entity()
        root.name = "venueFallback_\(layout.venue.rawValue)"
        let w = layout.width
        let d = layout.depth
        let accent = accentColor(for: layout.venue)
        let outdoor = layout.venue == .street
            || layout.venue == .rooftop
        let wallH: Float = outdoor ? 1.2 : layout.wallHeight

        root.addChild(box(size: SIMD3<Float>(w, 0.1, d),
                          at: SIMD3<Float>(0, -0.05, 0),
                          color: floorColor))
        // Glowing floor edge so the room extent reads
        // against the black background
        root.addChild(box(size: SIMD3<Float>(w, 0.06, 0.18),
                          at: SIMD3<Float>(0, 0.03, -d / 2 + 0.1),
                          color: accent, unlit: true))
        root.addChild(box(size: SIMD3<Float>(w, 0.06, 0.18),
                          at: SIMD3<Float>(0, 0.03, d / 2 - 0.1),
                          color: accent, unlit: true))
        root.addChild(box(size: SIMD3<Float>(0.18, 0.06, d),
                          at: SIMD3<Float>(-w / 2 + 0.1, 0.03, 0),
                          color: accent, unlit: true))
        root.addChild(box(size: SIMD3<Float>(0.18, 0.06, d),
                          at: SIMD3<Float>(w / 2 - 0.1, 0.03, 0),
                          color: accent, unlit: true))

        root.addChild(box(size: SIMD3<Float>(w, wallH, 0.3),
                          at: SIMD3<Float>(0, wallH / 2, -d / 2),
                          color: wallColor))
        root.addChild(box(size: SIMD3<Float>(w, wallH, 0.3),
                          at: SIMD3<Float>(0, wallH / 2, d / 2),
                          color: wallColor))
        root.addChild(box(size: SIMD3<Float>(0.3, wallH, d),
                          at: SIMD3<Float>(-w / 2, wallH / 2, 0),
                          color: wallColor))
        root.addChild(box(size: SIMD3<Float>(0.3, wallH, d),
                          at: SIMD3<Float>(w / 2, wallH / 2, 0),
                          color: wallColor))
        if !outdoor {
            root.addChild(box(
                size: SIMD3<Float>(w, 0.2, d),
                at: SIMD3<Float>(0, layout.wallHeight, 0),
                color: UIColor(red: 0.06, green: 0.05,
                               blue: 0.10, alpha: 1)))
            // Accent strip high on the north wall
            root.addChild(box(
                size: SIMD3<Float>(min(w - 2, 10), 0.35, 0.1),
                at: SIMD3<Float>(0, layout.wallHeight - 0.7,
                                 -d / 2 + 0.25),
                color: accent, unlit: true))
        }

        // Collider blocks where furniture belongs, so a
        // missing USDZ still shows why movement stops
        for collider in layout.colliders {
            switch collider {
            case let .box(minX, maxX, minZ, maxZ):
                root.addChild(box(
                    size: SIMD3<Float>(maxX - minX, 0.9,
                                       maxZ - minZ),
                    at: SIMD3<Float>((minX + maxX) / 2, 0.45,
                                     (minZ + maxZ) / 2),
                    color: blockColor))
            case let .circle(x, z, radius):
                let block = ModelEntity(
                    mesh: .generateCylinder(
                        height: 0.9, radius: radius * 0.8),
                    materials: [SimpleMaterial(
                        color: blockColor, roughness: 0.85,
                        isMetallic: false)])
                block.position = SIMD3<Float>(x, 0.45, z)
                root.addChild(block)
            }
        }

        // Seat pads at exact seat positions and heights
        for seat in layout.seats {
            let pad = box(
                size: SIMD3<Float>(0.8, 0.12, 0.8),
                at: SIMD3<Float>(seat.position.x,
                                 seat.seatHeight - 0.06,
                                 seat.position.z),
                color: seatColor)
            pad.orientation = simd_quatf(
                angle: seat.yaw, axis: SIMD3<Float>(0, 1, 0))
            root.addChild(pad)
            root.addChild(box(
                size: SIMD3<Float>(0.16, seat.seatHeight, 0.16),
                at: SIMD3<Float>(seat.position.x,
                                 seat.seatHeight / 2,
                                 seat.position.z),
                color: blockColor))
        }
        return root
    }

    /// Glowing threshold strip and sign board over every
    /// door in the current venue. Shown over the real
    /// USDZ as well as the fallback, so the prompt target
    /// is always visible at the exact trigger position
    /// even if a venue export puts its door art slightly
    /// off. Rebuilt on each venue switch, one group.
    static func makeDoorMarkers(layout: VenueLayout.Layout) -> Entity {
        let root = Entity()
        root.name = "doorMarkers"
        let goldAccent = UIColor(red: 0.96, green: 0.78, blue: 0.44, alpha: 1)
        let matColor = UIColor(red: 0.08, green: 0.07, blue: 0.11, alpha: 1)
        for door in layout.doors {
            let marker = Entity()
            marker.name = "doorMarker_\(door.id)"
            marker.position = door.position
            let toCentre = SIMD3<Float>(-door.position.x, 0,
                                        -door.position.z)
            let yaw = atan2(toCentre.x, toCentre.z)
            marker.orientation = simd_quatf(
                angle: yaw, axis: SIMD3<Float>(0, 1, 0))
            marker.addChild(box(
                size: SIMD3<Float>(1.85, 0.024, 0.72),
                at: SIMD3<Float>(0, 0.025, 0),
                color: matColor, unlit: false))
            marker.addChild(box(
                size: SIMD3<Float>(1.65, 0.032, 0.08),
                at: SIMD3<Float>(0, 0.032, 0.28),
                color: goldAccent, unlit: true))
            marker.addChild(box(
                size: SIMD3<Float>(1.65, 0.032, 0.08),
                at: SIMD3<Float>(0, 0.032, -0.28),
                color: goldAccent, unlit: true))
            root.addChild(marker)
        }
        return root
    }

    /// Plain warm lights for venues outside the club.
    /// Club point lights are coloured for the dance floor
    /// and switch off outside it, so other venues get
    /// their own rig, repositioned per venue size by
    /// GameViewModel. Three lights, no white wash from a
    /// directional source.
    static func makeVenueLights() -> Entity {
        let root = Entity()
        root.name = "venueLights"
        let specs: [(String, UIColor, Float, Float)] = [
            ("venueLight_0",
             UIColor(red: 1.0, green: 0.88, blue: 0.72, alpha: 1),
             2600, 20),
            ("venueLight_1",
             UIColor(red: 0.75, green: 0.85, blue: 1.0, alpha: 1),
             1500, 18),
            ("venueLight_2",
             UIColor(red: 1.0, green: 0.70, blue: 0.85, alpha: 1),
             1200, 18)
        ]
        for spec in specs {
            let light = Entity()
            light.name = spec.0
            light.components.set(PointLightComponent(
                color: spec.1, intensity: spec.2,
                attenuationRadius: spec.3))
            root.addChild(light)
        }
        return root
    }

    /// Spreads the venue lights across the current venue:
    /// centre plus quarter points along the long axis,
    /// height clamped under indoor ceilings.
    static func placeVenueLights(_ root: Entity,
                                 layout: VenueLayout.Layout) {
        let height = min(layout.wallHeight - 0.5, 6)
        let spreadX = layout.width / 4
        let positions = [
            SIMD3<Float>(0, height, 0),
            SIMD3<Float>(-spreadX, height, 0),
            SIMD3<Float>(spreadX, height, 0)
        ]
        for (index, child) in root.children.enumerated()
        where index < positions.count {
            child.position = positions[index]
        }
    }
}
