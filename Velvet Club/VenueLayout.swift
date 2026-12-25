//
//  VenueLayout.swift
//  Velvet City
//
//  Venue contract in code. Each venue is its own USDZ in
//  local coordinates: floor top y = 0, centre origin,
//  north -z, south +z, west -x, east +x. Colliders,
//  seats, doors, spawns and NPC placements here come
//  from the Blender layout docs in velvet-club-assets
//  (CLUB-LAYOUT.md, PHASE2-STREET-ROOFTOP.md,
//  PHASE2-BOUTIQUE-APARTMENT.md, PHASE2-CHAPEL.md) and
//  the seat audit raycasts against the venue blends.
//  The first code pass invented these numbers, which is
//  why Allen sat in thin air on the rooftop and walked
//  through tables. Do not invent coordinates here.
//
//  Yaw convention: forward is (sin yaw, 0, cos yaw).
//  Yaw 0 faces south, yaw pi faces north, yaw pi / 2
//  faces east, yaw -pi / 2 faces west. Layout docs for
//  street, rooftop, boutique and apartment use degrees
//  with 0 north; converted with app yaw = pi - radians.
//

import Foundation
import simd

enum Venue: String, CaseIterable, Identifiable, Sendable {
    case club
    case street
    case rooftop
    case boutique
    case apartment
    case chapel

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .club: return "Velvet Club"
        case .street: return "Velvet Street"
        case .rooftop: return "Skyline Rooftop"
        case .boutique: return "Drip District"
        case .apartment: return "The Residence"
        case .chapel: return "Velvet Chapel"
        }
    }

    var shortName: String {
        switch self {
        case .club: return "Club"
        case .street: return "Street"
        case .rooftop: return "Rooftop"
        case .boutique: return "Boutique"
        case .apartment: return "Apartment"
        case .chapel: return "Chapel"
        }
    }

    var assetName: String {
        switch self {
        case .club: return AssetLoader.clubName
        case .street: return "venue-street"
        case .rooftop: return "venue-rooftop"
        case .boutique: return "venue-boutique"
        case .apartment: return "venue-apartment"
        case .chapel: return "venue-chapel"
        }
    }
}

enum VenueLayout {

    /// One sittable seat. Position is where the player
    /// root sits, on the cushion. Yaw faces outward.
    /// SeatHeight is the cushion top above app floor
    /// y = 0, audited by raycast. Sit clip hips sit at
    /// about 0.58 m with feet on the floor at root y 0,
    /// so the root rises by seatHeight minus 0.48 and
    /// the butt meets the cushion. FloorHeight is the
    /// floor under the seat, for tiered VIP and the
    /// chapel platform, so feet land on that floor.
    struct Seat {
        let position: SIMD3<Float>
        let yaw: Float
        let seatHeight: Float
        let floorHeight: Float
        let label: String

        init(_ x: Float, _ z: Float, yaw: Float,
             seatHeight: Float, floorHeight: Float = 0,
             label: String) {
            position = SIMD3<Float>(x, 0, z)
            self.yaw = yaw
            self.seatHeight = seatHeight
            self.floorHeight = floorHeight
            self.label = label
        }
    }

    struct Door {
        let id: String
        let position: SIMD3<Float>
        let destination: Venue
        let spawn: SIMD3<Float>
        let spawnYaw: Float

        var promptLabel: String {
            destination == .street
                ? "Exit to Street"
                : "Enter \(destination.shortName)"
        }
    }

    enum NPCBehaviour {
        case idle
        case wander
    }

    struct NPCPlacement {
        let npc: NPC
        let behaviour: NPCBehaviour
        let waypoints: [SIMD3<Float>]
        let scale: Float
    }

    struct Layout {
        let venue: Venue
        let width: Float
        let depth: Float
        let wallHeight: Float
        let spawn: SIMD3<Float>
        let spawnYaw: Float
        let cameraMinX: Float
        let cameraMaxX: Float
        let cameraMinZ: Float
        let cameraMaxZ: Float
        let cameraMinY: Float
        let cameraMaxY: Float
        let cameraDistance: Float
        let areas: [WalkArea]
        let colliders: [Collider]
        let groundZones: [GroundZone]
        let seats: [Seat]
        let doors: [Door]
        let npcPlacements: [NPCPlacement]

        var showsClubCrowdAndEffects: Bool { venue == .club }

        /// Push a position out of walls, furniture and
        /// people. Sitting and spawning use this; walking
        /// uses move for substepped sliding.
        func resolve(_ position: SIMD3<Float>,
                     people: [SIMD2<Float>] = [],
                     extraColliders: [Collider] = [])
            -> SIMD3<Float> {
            Collision.resolve(position, areas: areas,
                              colliders: colliders + extraColliders,
                              people: people)
        }

        func move(from position: SIMD3<Float>,
                  delta: SIMD3<Float>,
                  people: [SIMD2<Float>] = [],
                  extraColliders: [Collider] = [])
            -> SIMD3<Float> {
            Collision.move(from: position, delta: delta,
                           areas: areas,
                           colliders: colliders + extraColliders,
                           people: people)
        }

        func steer(from position: SIMD3<Float>,
                   toward target: SIMD3<Float>,
                   people: [SIMD2<Float>] = [])
            -> SIMD3<Float> {
            Collision.steer(from: position, toward: target,
                            areas: areas, colliders: colliders,
                            people: people)
        }

        /// Planned route around static furniture.
        func path(from start: SIMD3<Float>,
                  to target: SIMD3<Float>) -> [SIMD3<Float>] {
            Pathfinding.path(from: start, to: target,
                             areas: areas, colliders: colliders)
        }

        /// Floor height under a position: dance floor,
        /// VIP tiers, altar platform. Zero elsewhere.
        func groundHeight(at position: SIMD3<Float>) -> Float {
            let point = SIMD2<Float>(position.x, position.z)
            var height: Float = 0
            for zone in groundZones where zone.contains(point) {
                height = max(height, zone.height)
            }
            return height
        }

        /// Nearest seat in reach with a clear line to it.
        /// The line check stops a Sit prompt triggering
        /// through a partition wall or a sofa back.
        func nearestSeat(to position: SIMD3<Float>,
                         radius: Float = 2.2) -> Seat? {
            let here = SIMD2<Float>(position.x, position.z)
            var best: Seat?
            var bestDistance = radius
            for seat in seats {
                let target = SIMD2<Float>(seat.position.x,
                                          seat.position.z)
                let d = simd_distance(here, target)
                if d >= bestDistance { continue }
                let blocked = colliders.contains {
                    $0.blocksSegment(from: here, to: target)
                }
                if blocked { continue }
                bestDistance = d
                best = seat
            }
            return best
        }

        func nearestDoor(to position: SIMD3<Float>,
                         radius: Float = 2.6) -> Door? {
            var best: Door?
            var bestDistance = radius
            for door in doors {
                let d = simd_distance(
                    SIMD2<Float>(door.position.x, door.position.z),
                    SIMD2<Float>(position.x, position.z))
                if d < bestDistance {
                    bestDistance = d
                    best = door
                }
            }
            return best
        }
    }

    static func layout(for venue: Venue) -> Layout {
        switch venue {
        case .club: return club
        case .street: return street
        case .rooftop: return rooftop
        case .boutique: return boutique
        case .apartment: return apartment
        case .chapel: return chapel
        }
    }

    private static func box(_ minX: Float, _ maxX: Float,
                            _ minZ: Float, _ maxZ: Float)
        -> Collider {
        .box(minX: minX, maxX: maxX, minZ: minZ, maxZ: maxZ)
    }

    private static func disc(_ x: Float, _ z: Float,
                             _ radius: Float) -> Collider {
        .circle(x: x, z: z, radius: radius)
    }


    // MARK: - Club, 40 by 30, CLUB-LAYOUT.md

    private static let club = Layout(
        venue: .club, width: 40, depth: 30,
        wallHeight: 8,
        spawn: SIMD3<Float>(15.4, 0, 10.6), spawnYaw: -2.256,
        cameraMinX: -19.2, cameraMaxX: 19.2,
        cameraMinZ: -14.2, cameraMaxZ: 14.2,
        cameraMinY: 0.9, cameraMaxY: 6.4,
        cameraDistance: 7.6,
        areas: [
            WalkArea(minX: -19.3, maxX: 19.3, minZ: -14.3, maxZ: 14.3),
        ],
        colliders: [
            box(-8, 8, -15, -11), disc(-10.5, -13.2, 1.3), disc(10.5, -13.2, 1.3),
            box(-17.65, -16.35, -8, 8), box(-20, -19.05, -8, 8), disc(-15.6, 7.5, 0.32),
            disc(-15.6, 6, 0.32), disc(-15.6, 4.5, 0.32), disc(-15.6, 3, 0.32),
            disc(-15.6, 1.5, 0.32), disc(-15.6, 0, 0.32), disc(-15.6, -1.5, 0.32),
            disc(-15.6, -3, 0.32), disc(-15.6, -4.5, 0.32), disc(-15.6, -6, 0.32),
            disc(-15.6, -7.5, 0.32), disc(-5.6, -9.2, 1.2), disc(5.6, -9.2, 1.2),
            disc(-9.3, -2, 1.2), disc(9.3, -2, 1.2), disc(-3.6, -10.7, 0.55),
            disc(3.6, -10.7, 0.55), disc(11.9, 8.5, 0.55), disc(11.9, -8.5, 0.55),
            disc(-9.8, 9.9, 0.55), box(11.45, 11.75, -9.8, 10), disc(16.9, 8.5, 0.8),
            box(17.8, 19.7, 6.9, 10.1), disc(12.9, 6.4, 0.8), box(13, 14.5, 4.8, 8),
            disc(16.9, 4.3, 0.8), box(17.8, 19.7, 2.7, 5.9), disc(12.9, 2.2, 0.8),
            box(13, 14.5, 0.6, 3.8), disc(16.9, 0, 0.8), box(17.8, 19.7, -1.6, 1.6),
            disc(12.9, -2.1, 0.8), box(13, 14.5, -3.7, -0.5), disc(16.9, -4.3, 0.8),
            box(17.8, 19.7, -5.9, -2.7), disc(12.9, -6.4, 0.8), box(13, 14.5, -8, -4.8),
            disc(16.9, -8.5, 0.8), box(17.8, 19.7, -10.1, -6.9), disc(12.9, -10.6, 0.8),
            box(13, 14.5, -12.2, -9), box(-13, 9.8, 9.65, 9.95), disc(-11, 12.1, 0.8),
            box(-12.6, -9.4, 12.9, 14.6), disc(-6.5, 12.1, 0.8), box(-8.1, -4.9, 12.9, 14.6),
            disc(-2, 12.1, 0.8), box(-3.6, -0.4, 12.9, 14.6), disc(2.5, 12.1, 0.8),
            box(0.9, 4.1, 12.9, 14.6), disc(7, 12.1, 0.8), box(5.4, 8.6, 12.9, 14.6),
            box(16, 19.6, -12.9, -11.7), disc(13.6, 13.8, 0.8), disc(10.8, 9.2, 0.25),
            disc(10.8, -10.6, 0.25), disc(-13.5, 9.2, 0.25), disc(-11, 6, 0.75),
            disc(-11, 2.5, 0.75), disc(-11, -9.5, 0.75), disc(9.5, 7, 0.75),
            disc(9.5, -9.5, 0.75), disc(-6, 7.5, 0.75), disc(5, 7.5, 0.75),
        ],
        groundZones: [
            GroundZone(minX: -7, maxX: 7, minZ: -7, maxZ: 3, height: 0.12),
            GroundZone(minX: 12, maxX: 20, minZ: -11, maxZ: 11, height: 0.3),
            GroundZone(minX: 16.4, maxX: 20, minZ: -11, maxZ: 11, height: 0.6),
            GroundZone(minX: -14, maxX: 8, minZ: 10.2, maxZ: 15, height: 0.3),
            GroundZone(minX: -14, maxX: 8, minZ: 13, maxZ: 15, height: 0.6),
        ],
        seats: [
            Seat(-15.6, 7.5, yaw: -Float.pi / 2, seatHeight: 0.89, label: "bar stool"),
            Seat(-15.6, 6, yaw: -Float.pi / 2, seatHeight: 0.89, label: "bar stool"),
            Seat(-15.6, 4.5, yaw: -Float.pi / 2, seatHeight: 0.89, label: "bar stool"),
            Seat(-15.6, 3, yaw: -Float.pi / 2, seatHeight: 0.89, label: "bar stool"),
            Seat(-15.6, 1.5, yaw: -Float.pi / 2, seatHeight: 0.89, label: "bar stool"),
            Seat(-15.6, 0, yaw: -Float.pi / 2, seatHeight: 0.89, label: "bar stool"),
            Seat(-15.6, -1.5, yaw: -Float.pi / 2, seatHeight: 0.89, label: "bar stool"),
            Seat(-15.6, -3, yaw: -Float.pi / 2, seatHeight: 0.89, label: "bar stool"),
            Seat(-15.6, -4.5, yaw: -Float.pi / 2, seatHeight: 0.89, label: "bar stool"),
            Seat(-15.6, -6, yaw: -Float.pi / 2, seatHeight: 0.89, label: "bar stool"),
            Seat(-15.6, -7.5, yaw: -Float.pi / 2, seatHeight: 0.89, label: "bar stool"),
            Seat(18.4, 8.5, yaw: -Float.pi / 2, seatHeight: 1.11, floorHeight: 0.6, label: "sofa"),
            Seat(18.4, 4.3, yaw: -Float.pi / 2, seatHeight: 1.11, floorHeight: 0.6, label: "sofa"),
            Seat(18.4, 0, yaw: -Float.pi / 2, seatHeight: 1.11, floorHeight: 0.6, label: "sofa"),
            Seat(18.4, -4.3, yaw: -Float.pi / 2, seatHeight: 1.11, floorHeight: 0.6, label: "sofa"),
            Seat(18.4, -8.5, yaw: -Float.pi / 2, seatHeight: 1.11, floorHeight: 0.6, label: "sofa"),
            Seat(13.6, 6.4, yaw: -Float.pi / 2, seatHeight: 0.81, floorHeight: 0.3, label: "sofa"),
            Seat(13.6, 2.2, yaw: -Float.pi / 2, seatHeight: 0.81, floorHeight: 0.3, label: "sofa"),
            Seat(13.6, -2.1, yaw: -Float.pi / 2, seatHeight: 0.81, floorHeight: 0.3, label: "sofa"),
            Seat(13.6, -6.4, yaw: -Float.pi / 2, seatHeight: 0.81, floorHeight: 0.3, label: "sofa"),
            Seat(13.6, -10.6, yaw: -Float.pi / 2, seatHeight: 0.81, floorHeight: 0.3, label: "sofa"),
            Seat(-11, 13.6, yaw: Float.pi, seatHeight: 1.11, floorHeight: 0.6, label: "sofa"),
            Seat(-6.5, 13.6, yaw: Float.pi, seatHeight: 1.11, floorHeight: 0.6, label: "sofa"),
            Seat(-2, 13.6, yaw: Float.pi, seatHeight: 1.11, floorHeight: 0.6, label: "sofa"),
            Seat(2.5, 13.6, yaw: Float.pi, seatHeight: 1.11, floorHeight: 0.6, label: "sofa"),
            Seat(7, 13.6, yaw: Float.pi, seatHeight: 1.11, floorHeight: 0.6, label: "sofa"),
            Seat(-11.49, 5.17, yaw: 0.533, seatHeight: 0.865, label: "table stool"),
            Seat(-10.05, 6, yaw: -Float.pi / 2, seatHeight: 0.865, label: "table stool"),
            Seat(-11.46, 6.83, yaw: 2.636, seatHeight: 0.865, label: "table stool"),
            Seat(-11.95, 2.48, yaw: 1.550, seatHeight: 0.865, label: "table stool"),
            Seat(-10.48, 1.7, yaw: -0.576, seatHeight: 0.865, label: "table stool"),
            Seat(-10.57, 3.33, yaw: -2.664, seatHeight: 0.865, label: "table stool"),
            Seat(-11.4, -10.35, yaw: 0.440, seatHeight: 0.865, label: "table stool"),
            Seat(-10.05, -9.42, yaw: -1.655, seatHeight: 0.865, label: "table stool"),
            Seat(-11.55, -8.72, yaw: 2.527, seatHeight: 0.865, label: "table stool"),
            Seat(8.55, 6.88, yaw: 1.445, seatHeight: 0.865, label: "table stool"),
            Seat(10.09, 6.25, yaw: -0.667, seatHeight: 0.865, label: "table stool"),
            Seat(9.85, 7.89, yaw: -2.767, seatHeight: 0.865, label: "table stool"),
            Seat(9.17, -10.4, yaw: 0.351, seatHeight: 0.865, label: "table stool"),
            Seat(10.44, -9.33, yaw: -1.750, seatHeight: 0.865, label: "table stool"),
            Seat(8.88, -8.77, yaw: 2.437, seatHeight: 0.865, label: "table stool"),
            Seat(-6.94, 7.28, yaw: 1.341, seatHeight: 0.865, label: "table stool"),
            Seat(-5.35, 6.8, yaw: -0.748, seatHeight: 0.865, label: "table stool"),
            Seat(-5.74, 8.4, yaw: -2.860, seatHeight: 0.865, label: "table stool"),
            Seat(4.76, 6.58, yaw: 0.255, seatHeight: 0.865, label: "table stool"),
            Seat(5.9, 7.76, yaw: -1.852, seatHeight: 0.865, label: "table stool"),
            Seat(4.33, 8.16, yaw: 2.349, seatHeight: 0.865, label: "table stool"),
        ],
        doors: [
            Door(id: "club-to-street", position: SIMD3<Float>(16, 0, 13.9), destination: .street, spawn: SIMD3<Float>(0, 0, 2.4), spawnYaw: 0),
        ],
        npcPlacements: [])

    // MARK: - Street, expanded block, PHASE2-STREET-ROOFTOP.md

    private static let street = Layout(
        venue: .street, width: CityMap.width, depth: CityMap.depth,
        wallHeight: 24,
        spawn: SIMD3<Float>(0, 0, 2.4), spawnYaw: Float.pi,
        cameraMinX: CityMap.cameraMinX, cameraMaxX: CityMap.cameraMaxX,
        cameraMinZ: CityMap.cameraMinZ, cameraMaxZ: CityMap.cameraMaxZ,
        cameraMinY: 0.9, cameraMaxY: 18,
        cameraDistance: 9.4,
        areas: CityMap.walkAreas,
        colliders: [
            box(-39.45, -34.55, 3.05, 5.05), box(-26.95, -22.05, 3.05, 5.05),
            box(-17.25, -12.35, 3.05, 5.05), box(11.35, 16.25, 3.05, 5.05),
            box(21.75, 26.65, 3.05, 5.05), box(46.05, 50.95, 3.05, 5.05),
            box(-40.45, -35.55, 8.95, 10.95), box(-29.25, -24.35, 8.95, 10.95),
            box(-10.95, -6.05, 8.95, 10.95), box(5.05, 9.95, 8.95, 10.95),
            box(22.05, 26.95, 8.95, 10.95), box(47.05, 51.95, 8.95, 10.95),
            disc(-41, -2.7, 0.45), disc(-27.5, -2.7, 0.45), disc(-15.5, -2.7, 0.45),
            disc(-5.5, -2.7, 0.45), disc(5.5, -2.7, 0.45), disc(15.5, -2.7, 0.45),
            disc(27.5, -2.7, 0.45), disc(45.5, -2.7, 0.45), disc(52.5, -2.7, 0.45),
            disc(-40, 11.85, 0.45), disc(-20, 11.85, 0.45), disc(-2, 11.85, 0.45),
            disc(16, 11.85, 0.45), disc(28, 11.85, 0.45), disc(50, 11.85, 0.45),
            disc(33.2, 12.3, 0.45), disc(42.8, -2.45, 0.45), box(-37.1, -34.9, -2.45, -1.75),
            box(-25.1, -22.9, -2.45, -1.75), box(-14.6, -12.4, -2.45, -1.75),
            box(12.4, 14.6, -2.45, -1.75), box(22.9, 25.1, -2.45, -1.75),
            box(29.9, 32.1, -2.45, -1.75), box(-37.1, -34.9, 11.55, 12.25),
            box(-19.1, -16.9, 11.55, 12.25), box(0.9, 3.1, 11.55, 12.25),
            box(18.9, 21.1, 11.55, 12.25), box(46.9, 49.1, 11.55, 12.25), disc(-33, -0.6, 0.75),
            disc(31, -0.6, 0.75), disc(44.5, 12.1, 0.75), disc(33.3, 2.5, 0.3),
            disc(42.7, 11.5, 0.3), disc(42.7, 2.5, 0.3), disc(33.3, 11.5, 0.3),
            box(-2.05, -1.75, -3, -0.1), box(1.75, 2.05, -3, -0.1), disc(-30, 2.8, 0.3),
            disc(-30, 11.2, 0.3), disc(-10, 2.8, 0.3), disc(-10, 11.2, 0.3), disc(10, 2.8, 0.3),
            disc(10, 11.2, 0.3), disc(30, 2.8, 0.3), disc(30, 11.2, 0.3), disc(50, 2.8, 0.3),
            disc(50, 11.2, 0.3),
            // City v2 building footprints beside cross streets
            box(-86, -62, -14, -4),
            box(-54, -44, -14, -4),
            box(-86, -62, 13, 22),
            box(-54, -44, 13, 21),
            box(30, 34, -14, -4),
            box(42, 54, -14, -4),
            box(10, 32, 13, 21),
            box(44, 56, 13, 22),
            box(54, 72, -14, -4),
            box(80, 100, -14, -4),
            box(56, 72, 13, 22),
            box(80, 100, 13, 22),
            box(-65, -51, -31, -23),
            box(31, 45, -31, -23),
            box(69, 83, -31, -23),
            box(-65, -51, 35, 43),
            box(31, 45, 35, 43),
            box(69, 83, 35, 43),
            // Parked curb cars are streamed by TrafficSystem
            // from the sculpted USDZ files. Static boxes here
            // would leave invisible blockers after the baked
            // procedural StreetCars mesh was removed.
            // City v2 trees, lamps, benches, cafe, planters
            disc(-82, -2.7, 0.45),
            disc(-70, -2.7, 0.45),
            disc(-66, -2.7, 0.45),
            disc(-49, -2.7, 0.45),
            disc(58, -2.7, 0.45),
            disc(66, -2.7, 0.45),
            disc(84, -2.7, 0.45),
            disc(92, -2.7, 0.45),
            disc(98, -2.7, 0.45),
            disc(-80, 11.85, 0.45),
            disc(-70, 11.85, 0.45),
            disc(-49, 11.85, 0.45),
            disc(60, 11.85, 0.45),
            disc(71, 11.85, 0.45),
            disc(86, 11.85, 0.45),
            disc(94, 11.85, 0.45),
            disc(-78, 2.55, 0.3),
            disc(-68, 2.55, 0.3),
            disc(-48, 2.55, 0.3),
            disc(58, 2.55, 0.3),
            disc(68, 2.55, 0.3),
            disc(84, 2.55, 0.3),
            disc(94, 2.55, 0.3),
            disc(-74, 11.45, 0.3),
            disc(-50, 11.45, 0.3),
            disc(62, 11.45, 0.3),
            disc(88, 11.45, 0.3),
            box(-77.1, -74.9, -2.45, -1.75),
            box(-69.1, -66.9, -2.45, -1.75),
            box(-50.1, -47.9, -2.45, -1.75),
            box(58.9, 61.1, -2.45, -1.75),
            box(66.9, 69.1, -2.45, -1.75),
            box(84.9, 87.1, -2.45, -1.75),
            box(92.9, 95.1, -2.45, -1.75),
            box(-73.1, -70.9, 11.55, 12.25),
            box(-50.1, -47.9, 11.55, 12.25),
            box(62.9, 65.1, 11.55, 12.25),
            box(88.9, 91.1, 11.55, 12.25),
            disc(-70, -0.6, 0.75),
            disc(62, -0.6, 0.75),
            disc(88, -0.6, 0.75),
            disc(-58, 18, 0.75),
            disc(76, 18, 0.75),
            box(-85.15, -82.85, -2.32, -1.48),
            box(-65.15, -62.85, -2.32, -1.48),
            box(54.85, 57.15, -2.32, -1.48),
            box(68.85, 71.15, -2.32, -1.48),
            box(80.85, 83.15, -2.32, -1.48),
            box(96.85, 99.15, -2.32, -1.48),
            box(-85.15, -82.85, 11.48, 12.32),
            box(96.85, 99.15, 11.48, 12.32),
            // Entrance canopy columns, Residence pair included
            disc(-10.82, -2.08, 0.18),
            disc(-7.18, -2.08, 0.18),
            disc(-75.82, -2.08, 0.18),
            disc(-72.18, -2.08, 0.18),
            disc(-48.32, -2.08, 0.18),
            disc(-44.68, -2.08, 0.18),
            disc(65.68, -2.08, 0.18),
            disc(69.32, -2.08, 0.18),
            disc(93.18, -2.08, 0.18),
            disc(96.82, -2.08, 0.18),
            disc(-75.82, 11.08, 0.18),
            disc(-72.18, 11.08, 0.18),
            disc(-48.32, 11.08, 0.18),
            disc(-44.68, 11.08, 0.18),
            disc(66.18, 11.08, 0.18),
            disc(69.82, 11.08, 0.18),
            disc(93.18, 11.08, 0.18),
            disc(96.82, 11.08, 0.18),
            // Park fountain and benches
            disc(-58, 28, 2.9),
            box(-64.1, -61.9, 25.15, 25.85),
            box(-54.1, -51.9, 25.15, 25.85),
            box(-64.1, -61.9, 30.15, 30.85),
            box(-54.1, -51.9, 30.15, 30.85),
            // Outer districts tiled 80 m and 160 m past each
            // original end so the boulevard stays solid.
            box(-166.00, -142.00, -14.00, -4.00),
            box(-134.00, -124.00, -14.00, -4.00),
            box(-166.00, -142.00, 13.00, 22.00),
            box(-134.00, -124.00, 13.00, 21.00),
            box(-145.00, -131.00, -31.00, -23.00),
            box(-145.00, -131.00, 35.00, 43.00),
            box(-157.10, -154.90, -2.45, -1.75),
            box(-149.10, -146.90, -2.45, -1.75),
            box(-130.10, -127.90, -2.45, -1.75),
            box(-153.10, -150.90, 11.55, 12.25),
            box(-130.10, -127.90, 11.55, 12.25),
            box(-165.15, -162.85, -2.32, -1.48),
            box(-145.15, -142.85, -2.32, -1.48),
            box(-165.15, -162.85, 11.48, 12.32),
            box(-144.10, -141.90, 25.15, 25.85),
            box(-134.10, -131.90, 25.15, 25.85),
            box(-144.10, -141.90, 30.15, 30.85),
            box(-134.10, -131.90, 30.15, 30.85),
            disc(-162.00, -2.70, 0.45),
            disc(-150.00, -2.70, 0.45),
            disc(-146.00, -2.70, 0.45),
            disc(-129.00, -2.70, 0.45),
            disc(-160.00, 11.85, 0.45),
            disc(-150.00, 11.85, 0.45),
            disc(-129.00, 11.85, 0.45),
            disc(-158.00, 2.55, 0.30),
            disc(-148.00, 2.55, 0.30),
            disc(-128.00, 2.55, 0.30),
            disc(-154.00, 11.45, 0.30),
            disc(-130.00, 11.45, 0.30),
            disc(-150.00, -0.60, 0.75),
            disc(-138.00, 18.00, 0.75),
            disc(-155.82, -2.08, 0.18),
            disc(-152.18, -2.08, 0.18),
            disc(-128.32, -2.08, 0.18),
            disc(-124.68, -2.08, 0.18),
            disc(-155.82, 11.08, 0.18),
            disc(-152.18, 11.08, 0.18),
            disc(-128.32, 11.08, 0.18),
            disc(-124.68, 11.08, 0.18),
            disc(-138.00, 28.00, 2.90),
            box(-246.00, -222.00, -14.00, -4.00),
            box(-214.00, -204.00, -14.00, -4.00),
            box(-246.00, -222.00, 13.00, 22.00),
            box(-214.00, -204.00, 13.00, 21.00),
            box(-225.00, -211.00, -31.00, -23.00),
            box(-225.00, -211.00, 35.00, 43.00),
            box(-237.10, -234.90, -2.45, -1.75),
            box(-229.10, -226.90, -2.45, -1.75),
            box(-210.10, -207.90, -2.45, -1.75),
            box(-233.10, -230.90, 11.55, 12.25),
            box(-210.10, -207.90, 11.55, 12.25),
            box(-245.15, -242.85, -2.32, -1.48),
            box(-225.15, -222.85, -2.32, -1.48),
            box(-245.15, -242.85, 11.48, 12.32),
            box(-224.10, -221.90, 25.15, 25.85),
            box(-214.10, -211.90, 25.15, 25.85),
            box(-224.10, -221.90, 30.15, 30.85),
            box(-214.10, -211.90, 30.15, 30.85),
            disc(-242.00, -2.70, 0.45),
            disc(-230.00, -2.70, 0.45),
            disc(-226.00, -2.70, 0.45),
            disc(-209.00, -2.70, 0.45),
            disc(-240.00, 11.85, 0.45),
            disc(-230.00, 11.85, 0.45),
            disc(-209.00, 11.85, 0.45),
            disc(-238.00, 2.55, 0.30),
            disc(-228.00, 2.55, 0.30),
            disc(-208.00, 2.55, 0.30),
            disc(-234.00, 11.45, 0.30),
            disc(-210.00, 11.45, 0.30),
            disc(-230.00, -0.60, 0.75),
            disc(-218.00, 18.00, 0.75),
            disc(-235.82, -2.08, 0.18),
            disc(-232.18, -2.08, 0.18),
            disc(-208.32, -2.08, 0.18),
            disc(-204.68, -2.08, 0.18),
            disc(-235.82, 11.08, 0.18),
            disc(-232.18, 11.08, 0.18),
            disc(-208.32, 11.08, 0.18),
            disc(-204.68, 11.08, 0.18),
            disc(-218.00, 28.00, 2.90),
            box(134.00, 152.00, -14.00, -4.00),
            box(160.00, 180.00, -14.00, -4.00),
            box(136.00, 152.00, 13.00, 22.00),
            box(160.00, 180.00, 13.00, 22.00),
            box(149.00, 163.00, -31.00, -23.00),
            box(149.00, 163.00, 35.00, 43.00),
            box(138.90, 141.10, -2.45, -1.75),
            box(146.90, 149.10, -2.45, -1.75),
            box(164.90, 167.10, -2.45, -1.75),
            box(172.90, 175.10, -2.45, -1.75),
            box(142.90, 145.10, 11.55, 12.25),
            box(168.90, 171.10, 11.55, 12.25),
            box(134.85, 137.15, -2.32, -1.48),
            box(148.85, 151.15, -2.32, -1.48),
            box(160.85, 163.15, -2.32, -1.48),
            box(176.85, 179.15, -2.32, -1.48),
            box(176.85, 179.15, 11.48, 12.32),
            disc(138.00, -2.70, 0.45),
            disc(146.00, -2.70, 0.45),
            disc(164.00, -2.70, 0.45),
            disc(172.00, -2.70, 0.45),
            disc(178.00, -2.70, 0.45),
            disc(140.00, 11.85, 0.45),
            disc(151.00, 11.85, 0.45),
            disc(166.00, 11.85, 0.45),
            disc(174.00, 11.85, 0.45),
            disc(138.00, 2.55, 0.30),
            disc(148.00, 2.55, 0.30),
            disc(164.00, 2.55, 0.30),
            disc(174.00, 2.55, 0.30),
            disc(142.00, 11.45, 0.30),
            disc(168.00, 11.45, 0.30),
            disc(142.00, -0.60, 0.75),
            disc(168.00, -0.60, 0.75),
            disc(156.00, 18.00, 0.75),
            disc(145.68, -2.08, 0.18),
            disc(149.32, -2.08, 0.18),
            disc(173.18, -2.08, 0.18),
            disc(176.82, -2.08, 0.18),
            disc(146.18, 11.08, 0.18),
            disc(149.82, 11.08, 0.18),
            disc(173.18, 11.08, 0.18),
            disc(176.82, 11.08, 0.18),
            box(214.00, 232.00, -14.00, -4.00),
            box(240.00, 260.00, -14.00, -4.00),
            box(216.00, 232.00, 13.00, 22.00),
            box(240.00, 260.00, 13.00, 22.00),
            box(229.00, 243.00, -31.00, -23.00),
            box(229.00, 243.00, 35.00, 43.00),
            box(218.90, 221.10, -2.45, -1.75),
            box(226.90, 229.10, -2.45, -1.75),
            box(244.90, 247.10, -2.45, -1.75),
            box(252.90, 255.10, -2.45, -1.75),
            box(222.90, 225.10, 11.55, 12.25),
            box(248.90, 251.10, 11.55, 12.25),
            box(214.85, 217.15, -2.32, -1.48),
            box(228.85, 231.15, -2.32, -1.48),
            box(240.85, 243.15, -2.32, -1.48),
            box(256.85, 259.15, -2.32, -1.48),
            box(256.85, 259.15, 11.48, 12.32),
            disc(218.00, -2.70, 0.45),
            disc(226.00, -2.70, 0.45),
            disc(244.00, -2.70, 0.45),
            disc(252.00, -2.70, 0.45),
            disc(258.00, -2.70, 0.45),
            disc(220.00, 11.85, 0.45),
            disc(231.00, 11.85, 0.45),
            disc(246.00, 11.85, 0.45),
            disc(254.00, 11.85, 0.45),
            disc(218.00, 2.55, 0.30),
            disc(228.00, 2.55, 0.30),
            disc(244.00, 2.55, 0.30),
            disc(254.00, 2.55, 0.30),
            disc(222.00, 11.45, 0.30),
            disc(248.00, 11.45, 0.30),
            disc(222.00, -0.60, 0.75),
            disc(248.00, -0.60, 0.75),
            disc(236.00, 18.00, 0.75),
            disc(225.68, -2.08, 0.18),
            disc(229.32, -2.08, 0.18),
            disc(253.18, -2.08, 0.18),
            disc(256.82, -2.08, 0.18),
            disc(226.18, 11.08, 0.18),
            disc(229.82, 11.08, 0.18),
            disc(253.18, 11.08, 0.18),
            disc(256.82, 11.08, 0.18),
        ] + CityMap.expansionColliders,
        groundZones: [],
        seats: [
            Seat(-36.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-35.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-24.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-23.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-14.05, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-12.95, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(12.95, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(14.05, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(23.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(24.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(30.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(31.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-36.55, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.11, label: "bench"),
            Seat(-35.45, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.11, label: "bench"),
            Seat(-18.55, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-17.45, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(1.45, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(2.55, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(19.45, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            // South bench x 20 east seat dropped: planter box sits on that half of the bench.
            Seat(47.45, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.11, label: "bench"),
            Seat(48.55, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.11, label: "bench"),
            Seat(-33.85, -0.6, yaw: Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(-32.15, -0.6, yaw: -Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(30.15, -0.6, yaw: Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(31.85, -0.6, yaw: -Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(43.65, 12.1, yaw: Float.pi / 2, seatHeight: 0.48, floorHeight: 0.11, label: "cafe chair"),
            Seat(45.35, 12.1, yaw: -Float.pi / 2, seatHeight: 0.48, floorHeight: 0.11, label: "cafe chair"),
            // City v2 benches, cafe chairs and park benches
            Seat(-76.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-75.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-68.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-67.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-49.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-48.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(59.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(60.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(67.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(68.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(85.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(86.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(93.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(94.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-72.55, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-71.45, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-49.55, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-48.45, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(63.45, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(64.55, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(89.45, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(90.55, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-70.85, -0.6, yaw: Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(-69.15, -0.6, yaw: -Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(61.15, -0.6, yaw: Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(62.85, -0.6, yaw: -Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(87.15, -0.6, yaw: Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(88.85, -0.6, yaw: -Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(-58.85, 18, yaw: Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(-57.15, 18, yaw: -Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(75.15, 18, yaw: Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(76.85, 18, yaw: -Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(-63.55, 25.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-62.45, 25.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-53.55, 25.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-52.45, 25.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-63.55, 30.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-62.45, 30.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-53.55, 30.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-52.45, 30.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-156.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-155.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-148.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-147.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-129.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-128.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-152.55, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-151.45, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-129.55, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-128.45, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-150.85, -0.6, yaw: Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(-149.15, -0.6, yaw: -Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(-138.85, 18, yaw: Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(-137.15, 18, yaw: -Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(-143.55, 25.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-142.45, 25.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-133.55, 25.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-132.45, 25.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-143.55, 30.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-142.45, 30.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-133.55, 30.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-132.45, 30.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-236.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-235.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-228.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-227.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-209.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-208.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-232.55, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-231.45, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-209.55, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-208.45, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(-230.85, -0.6, yaw: Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(-229.15, -0.6, yaw: -Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(-218.85, 18, yaw: Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(-217.15, 18, yaw: -Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(-223.55, 25.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-222.45, 25.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-213.55, 25.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-212.45, 25.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-223.55, 30.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-222.45, 30.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-213.55, 30.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(-212.45, 30.5, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "park bench"),
            Seat(139.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(140.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(147.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(148.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(165.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(166.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(173.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(174.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(143.45, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(144.55, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(169.45, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(170.55, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(141.15, -0.6, yaw: Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(142.85, -0.6, yaw: -Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(167.15, -0.6, yaw: Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(168.85, -0.6, yaw: -Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(155.15, 18, yaw: Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(156.85, 18, yaw: -Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(219.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(220.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(227.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(228.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(245.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(246.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(253.45, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(254.55, -2.1, yaw: 0, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(223.45, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(224.55, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(249.45, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(250.55, 11.9, yaw: Float.pi, seatHeight: 0.585, floorHeight: 0.12, label: "bench"),
            Seat(221.15, -0.6, yaw: Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(222.85, -0.6, yaw: -Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(247.15, -0.6, yaw: Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(248.85, -0.6, yaw: -Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(235.15, 18, yaw: Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(236.85, 18, yaw: -Float.pi / 2, seatHeight: 0.48, floorHeight: 0.12, label: "cafe chair"),
            Seat(-7.0, 46.6, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "plaza bench"),
            Seat(15.0, 46.6, yaw: 0, seatHeight: 0.51, floorHeight: 0.05, label: "plaza bench"),
            Seat(-7.0, 69.2, yaw: Float.pi, seatHeight: 0.51, floorHeight: 0.05, label: "plaza bench"),
            Seat(15.0, 69.2, yaw: Float.pi, seatHeight: 0.51, floorHeight: 0.05, label: "plaza bench"),
        ],
        doors: [
            Door(id: "street-to-boutique", position: SIMD3<Float>(-19, 0, -3.0), destination: .boutique, spawn: SIMD3<Float>(0, 0, 4.2), spawnYaw: Float.pi),
            Door(id: "street-to-apartment", position: SIMD3<Float>(-9, 0, -2.6), destination: .apartment, spawn: SIMD3<Float>(0, 0, -4.2), spawnYaw: 0),
            Door(id: "street-to-club", position: SIMD3<Float>(0, 0, -3.0), destination: .club, spawn: SIMD3<Float>(15.4, 0, 10.6), spawnYaw: -2.256),
            Door(id: "street-to-rooftop", position: SIMD3<Float>(9, 0, -3.0), destination: .rooftop, spawn: SIMD3<Float>(-7.8, 0, -4.8), spawnYaw: 0),
            Door(id: "street-to-chapel", position: SIMD3<Float>(19, 0, -3.0), destination: .chapel, spawn: SIMD3<Float>(0, 0, 11.0), spawnYaw: Float.pi),
        ],
        npcPlacements: [
            NPCPlacement(npc: NPCData.streetWalkerA, behaviour: .wander, waypoints: [SIMD3<Float>(-236, 0, -1.2), SIMD3<Float>(248, 0, -1.2)], scale: 1),
            NPCPlacement(npc: NPCData.streetWalkerB, behaviour: .wander, waypoints: [SIMD3<Float>(244, 0, 0.8), SIMD3<Float>(-232, 0, 0.8)], scale: 1.03),
        ])

    // MARK: - Rooftop, 36 by 24

    private static let rooftop = Layout(
        venue: .rooftop, width: 36, depth: 24,
        wallHeight: 3,
        spawn: SIMD3<Float>(-7.8, 0, -4.8), spawnYaw: 0,
        cameraMinX: -24, cameraMaxX: 24,
        cameraMinZ: -22, cameraMaxZ: 22,
        cameraMinY: 0.9, cameraMaxY: 12,
        cameraDistance: 9.2,
        areas: [
            WalkArea(minX: -17.3, maxX: 17.3, minZ: -11.3, maxZ: 11.3),
        ],
        colliders: [
            box(-16.9, -8.1, -6.9, 6.9), box(-2.3, 9.3, -10.2, -9.2),
            box(-2.3, 9.3, -11.8, -11.1), box(-17.1, -11.9, -11.8, -8.8), box(6.2, 9, 9, 10.2),
            disc(0.5, -1.5, 1), disc(5.5, 2.5, 1), box(16.2, 17, 4.9, 10.1),
            box(12.2, 17, 4.9, 5.2), box(12.2, 17, 9.8, 10.1), box(13.4, 15.8, 6.6, 8.4),
            box(16.2, 17, -2.6, 2.6), box(12.2, 17, -2.6, -2.3), box(12.2, 17, 2.3, 2.6),
            box(13.4, 15.8, -0.9, 0.9), box(16.2, 17, -10.1, -4.9), box(12.2, 17, -10.1, -9.8),
            box(12.2, 17, -5.2, -4.9), box(13.4, 15.8, -8.4, -6.6), disc(-16.6, -7.6, 0.8),
            disc(10.9, -6.9, 0.8), disc(10.9, 10.6, 0.8), disc(-5.2, 10.6, 0.8),
            disc(-7, -7.2, 0.35), disc(11, -7.2, 0.35), disc(-7, 7.2, 0.35), disc(11, 7.2, 0.35),
            disc(-2, -5.6, 0.35), disc(8.2, -5.6, 0.35), disc(-2, 6.2, 0.35),
            disc(8.2, 6.2, 0.35), disc(-1, -8.65, 0.32), disc(0.5, -8.65, 0.32),
            disc(2, -8.65, 0.32), disc(3.5, -8.65, 0.32), disc(5, -8.65, 0.32),
            disc(6.5, -8.65, 0.32), disc(8, -8.65, 0.32), box(-8.1, -6.5, 4.05, 4.95),
            box(-8.1, -6.5, 1.05, 1.95), box(-8.1, -6.5, -1.95, -1.05),
            box(-8.1, -6.5, -4.95, -4.05), box(-14.2, -11.8, 8.9, 10.5),
            box(-10.5, -8.1, 8.9, 10.5), box(-0.6, 0.6, 7.8, 9), box(2, 3.2, 7.8, 9),
            box(-1.1, 2.1, -4.1, -3), box(-0.1, 1.1, 0, 1.1), box(2.9, 4, 1.4, 3.6),
            box(3.9, 7.1, 4, 5.1),
        ],
        groundZones: [],
        seats: [
            Seat(-1, -8.65, yaw: Float.pi, seatHeight: 0.845, floorHeight: 0.02, label: "bar stool"),
            Seat(0.5, -8.65, yaw: Float.pi, seatHeight: 0.845, label: "bar stool"),
            Seat(2, -8.65, yaw: Float.pi, seatHeight: 0.845, label: "bar stool"),
            Seat(3.5, -8.65, yaw: Float.pi, seatHeight: 0.845, label: "bar stool"),
            Seat(5, -8.65, yaw: Float.pi, seatHeight: 0.845, floorHeight: 0.02, label: "bar stool"),
            Seat(6.5, -8.65, yaw: Float.pi, seatHeight: 0.845, label: "bar stool"),
            Seat(8, -8.65, yaw: Float.pi, seatHeight: 0.845, label: "bar stool"),
            Seat(-7.3, 4.5, yaw: -Float.pi / 2, seatHeight: 0.475, label: "pool lounger"),
            Seat(-7.3, 1.5, yaw: -Float.pi / 2, seatHeight: 0.475, label: "pool lounger"),
            Seat(-7.3, -1.5, yaw: -Float.pi / 2, seatHeight: 0.475, label: "pool lounger"),
            Seat(-7.3, -4.5, yaw: -Float.pi / 2, seatHeight: 0.475, label: "pool lounger"),
            Seat(14.6, 7.5, yaw: -Float.pi / 2, seatHeight: 0.58, floorHeight: 0.06, label: "cabana daybed"),
            Seat(14.6, 0, yaw: -Float.pi / 2, seatHeight: 0.58, floorHeight: 0.06, label: "cabana daybed"),
            Seat(14.6, -7.5, yaw: -Float.pi / 2, seatHeight: 0.58, floorHeight: 0.06, label: "cabana daybed"),
            Seat(-13, 9.7, yaw: Float.pi, seatHeight: 0.58, floorHeight: 0.02, label: "daybed"),
            Seat(-9.3, 9.7, yaw: Float.pi, seatHeight: 0.58, label: "daybed"),
            Seat(0, 8.4, yaw: Float.pi, seatHeight: 0.57, label: "lounge chair"),
            Seat(2.6, 8.4, yaw: Float.pi, seatHeight: 0.57, label: "lounge chair"),
            Seat(0.5, -3.55, yaw: 0, seatHeight: 0.55, floorHeight: 0.05, label: "fire sofa"),
            Seat(-0.55, -3.55, yaw: 0, seatHeight: 0.55, floorHeight: 0.05, label: "fire sofa"),
            Seat(1.55, -3.55, yaw: 0, seatHeight: 0.55, floorHeight: 0.05, label: "fire sofa"),
            Seat(0.5, 0.55, yaw: Float.pi, seatHeight: 0.55, floorHeight: 0.05, label: "fire sofa"),
            Seat(3.45, 2.5, yaw: Float.pi / 2, seatHeight: 0.55, floorHeight: 0.05, label: "fire sofa"),
            Seat(5.5, 4.55, yaw: Float.pi, seatHeight: 0.55, floorHeight: 0.05, label: "fire sofa"),
            Seat(4.45, 4.55, yaw: Float.pi, seatHeight: 0.55, floorHeight: 0.05, label: "fire sofa"),
            Seat(6.55, 4.55, yaw: Float.pi, seatHeight: 0.55, floorHeight: 0.05, label: "fire sofa"),
        ],
        doors: [
            Door(id: "rooftop-to-street", position: SIMD3<Float>(-14.5, 0, -7.9), destination: .street, spawn: SIMD3<Float>(9, 0, 2.2), spawnYaw: 0),
        ],
        npcPlacements: [
            NPCPlacement(npc: NPCData.rooftopLoungerA, behaviour: .wander, waypoints: [SIMD3<Float>(-1, 0, -10.65), SIMD3<Float>(8, 0, -10.65)], scale: 0.97),
            NPCPlacement(npc: NPCData.rooftopLoungerB, behaviour: .wander, waypoints: [SIMD3<Float>(11.6, 0, 7.5), SIMD3<Float>(11.6, 0, 0), SIMD3<Float>(11.6, 0, -7.5), SIMD3<Float>(11.6, 0, 0)], scale: 1.02),
        ])

    // MARK: - Boutique, 24 by 16

    private static let boutique = Layout(
        venue: .boutique, width: 24, depth: 16,
        wallHeight: 4.5,
        spawn: SIMD3<Float>(0, 0, 4.2), spawnYaw: Float.pi,
        cameraMinX: -11.7, cameraMaxX: 11.7,
        cameraMinZ: -7.7, cameraMaxZ: 7.7,
        cameraMinY: 0.8, cameraMaxY: 4.2,
        cameraDistance: 6,
        areas: [
            WalkArea(minX: -11.4, maxX: 11.4, minZ: -7.4, maxZ: 7.4),
        ],
        colliders: [
            box(-12, -10.8, -6.6, 6.6), box(10.8, 12, -7.1, -1.2), box(-9.5, -4.9, -7.45, -6.25),
            box(4.4, 10.8, -8, -7.3), box(10.2, 12, 0, 7.2), disc(9.1, 3.6, 0.6),
            disc(-6.6, 4.9, 0.95), disc(6.6, 4.9, 0.95), box(-1.6, 1.6, -0.6, 0.5),
            box(-8.6, -6.4, 6.7, 7.6), disc(-10.9, 6.9, 0.5), disc(10.9, 7, 0.5),
            disc(-10.8, -7, 0.5), disc(3.9, -7, 0.45), disc(-3.1, 1.9, 0.65),
            disc(3.1, 1.9, 0.65), disc(-3.1, -2, 0.65), disc(3.1, -2, 0.65), disc(0, 1.9, 1.35),
            disc(0, -2, 1.35),
        ],
        groundZones: [],
        seats: [
            Seat(-0.75, -0.27, yaw: Float.pi, seatHeight: 0.615, floorHeight: 0.07, label: "bench"),
            Seat(0.75, -0.27, yaw: Float.pi, seatHeight: 0.615, floorHeight: 0.07, label: "bench"),
            Seat(-0.75, 0.17, yaw: 0, seatHeight: 0.615, floorHeight: 0.07, label: "bench"),
            Seat(0.75, 0.17, yaw: 0, seatHeight: 0.615, floorHeight: 0.07, label: "bench"),
            Seat(8.7, 6.1, yaw: -Float.pi / 2, seatHeight: 0.505, label: "fitting chair"),
            Seat(8.7, 0.9, yaw: -Float.pi / 2, seatHeight: 0.505, label: "fitting chair"),
            Seat(-8.15, 7.15, yaw: Float.pi, seatHeight: 0.51, label: "bench"),
            Seat(-6.85, 7.15, yaw: Float.pi, seatHeight: 0.51, label: "bench"),
        ],
        doors: [
            Door(id: "boutique-to-street", position: SIMD3<Float>(0, 0, 7), destination: .street, spawn: SIMD3<Float>(-19, 0, 2.2), spawnYaw: 0),
        ],
        npcPlacements: [
            NPCPlacement(npc: NPCData.boutiqueShopper, behaviour: .wander, waypoints: [SIMD3<Float>(-9.9, 0, 0), SIMD3<Float>(-7, 0, -3.5), SIMD3<Float>(6.5, 0, -6.4), SIMD3<Float>(7, 0, 3.5), SIMD3<Float>(-7, 0, 3.5)], scale: 0.99),
            NPCPlacement(npc: NPCData.boutiqueStaff, behaviour: .idle, waypoints: [], scale: 1.01),
        ])

    // MARK: - Apartment, 22 by 16

    private static let apartment = Layout(
        venue: .apartment, width: 22, depth: 16,
        wallHeight: 3.6,
        spawn: SIMD3<Float>(0, 0, -4.2), spawnYaw: 0,
        cameraMinX: -10.7, cameraMaxX: 10.7,
        cameraMinZ: -7.7, cameraMaxZ: 7.7,
        cameraMinY: 0.8, cameraMaxY: 3.4,
        cameraDistance: 5.5,
        areas: [
            WalkArea(minX: -10.4, maxX: 10.4, minZ: -7.4, maxZ: 7.4),
        ],
        colliders: [
            box(-6.75, -5.45, 0.35, 3.65), disc(-8.15, 2, 0.95), disc(-6.4, -0.85, 0.65),
            disc(-6.4, 4.85, 0.65), box(-11, -10.25, -2.6, 3.6), box(2.1, 10.7, -8, -7.05),
            box(10.05, 11, -7.15, -4.05), box(4.4, 8.2, -5.4, -4.1), disc(6.2, -1.55, 1.25),
            box(8.2, 11, 3, 5), disc(10.45, 5.55, 0.55), disc(10.45, 2.45, 0.55),
            box(7.2, 10.6, 0.1, 0.9), disc(4.6, 6.9, 0.95), box(3.95, 4.6, 2.55, 4.25),
            box(-10.85, -9.65, -6.9, -4.3), box(-9.5, -7.7, -8, -7.1), disc(-7.7, -7.35, 0.5),
            box(-7.15, -6.85, -8, -5.6), box(-7.15, -6.85, -4.7, -4), box(-11, -7, -4.15, -3.85),
            box(3.35, 3.65, 0, 0.4), box(3.35, 3.65, 1.3, 8), box(3.5, 11, -0.15, 0.15),
            disc(-2.7, 2.6, 0.65), disc(-0.3, 2.6, 0.65), disc(-0.8, 5.5, 0.85),
            box(2.7, 3.5, 1.85, 4.55), disc(0.7, 7.58, 1.05), disc(-4.9, -0.55, 0.35),
            disc(-2.6, -7.55, 0.7), disc(-10.3, 6.9, 0.45), disc(-4.6, 6.6, 0.45),
            disc(-4.3, -7.2, 0.45), disc(2.55, 7, 0.45), disc(4.25, 1.9, 0.45),
            disc(-7.55, -4.55, 0.45), disc(5.1, -3.75, 0.32), disc(6.3, -3.75, 0.32),
            disc(7.5, -3.75, 0.32),
        ],
        groundZones: [],
        seats: [
            Seat(-6.1, 1.05, yaw: -Float.pi / 2, seatHeight: 0.66, floorHeight: 0.06, label: "sofa"),
            Seat(-6.1, 2, yaw: -Float.pi / 2, seatHeight: 0.66, floorHeight: 0.06, label: "sofa"),
            Seat(-6.1, 2.95, yaw: -Float.pi / 2, seatHeight: 0.66, floorHeight: 0.06, label: "sofa"),
            Seat(-6.4, -0.85, yaw: 0, seatHeight: 0.54, label: "armchair"),
            Seat(-6.4, 4.85, yaw: Float.pi, seatHeight: 0.54, label: "armchair"),
            Seat(5.1, -3.75, yaw: Float.pi, seatHeight: 0.745, label: "kitchen stool"),
            Seat(6.3, -3.75, yaw: Float.pi, seatHeight: 0.745, label: "kitchen stool"),
            Seat(7.5, -3.75, yaw: Float.pi, seatHeight: 0.745, label: "kitchen stool"),
            Seat(5.55, -2.5, yaw: 0, seatHeight: 0.505, floorHeight: 0.05, label: "dining chair"),
            Seat(6.85, -2.5, yaw: 0, seatHeight: 0.505, floorHeight: 0.05, label: "dining chair"),
            Seat(5.55, -0.62, yaw: Float.pi, seatHeight: 0.505, floorHeight: 0.05, label: "dining chair"),
            Seat(6.85, -0.62, yaw: Float.pi, seatHeight: 0.505, floorHeight: 0.05, label: "dining chair"),
            Seat(4.6, 6.05, yaw: 0, seatHeight: 0.505, label: "desk chair"),
            Seat(-2.7, 2.6, yaw: 0, seatHeight: 0.54, floorHeight: 0.06, label: "armchair"),
            Seat(-0.3, 2.6, yaw: 0, seatHeight: 0.54, floorHeight: 0.06, label: "armchair"),
            Seat(-1.9, 5.5, yaw: Float.pi / 2, seatHeight: 0.24, label: "floor cushion"),
            Seat(0.3, 5.5, yaw: -Float.pi / 2, seatHeight: 0.24, label: "floor cushion"),
            Seat(-0.8, 6.45, yaw: Float.pi, seatHeight: 0.24, label: "floor cushion"),
            Seat(8.35, 4, yaw: -Float.pi / 2, seatHeight: 0.75, floorHeight: 0.05, label: "bed edge"),
        ],
        doors: [
            Door(id: "apartment-to-street", position: SIMD3<Float>(0, 0, -7), destination: .street, spawn: SIMD3<Float>(-9, 0, 2.2), spawnYaw: 0),
        ],
        npcPlacements: [
            NPCPlacement(npc: NPCData.apartmentResident, behaviour: .wander, waypoints: [SIMD3<Float>(-4, 0, 0), SIMD3<Float>(1.6, 0, -5.6), SIMD3<Float>(2, 0, -3), SIMD3<Float>(0, 0, 4.5)], scale: 0.98),
        ])

    // MARK: - Chapel, 20 by 30

    private static let chapel = Layout(
        venue: .chapel, width: 20, depth: 30,
        wallHeight: 7,
        spawn: SIMD3<Float>(0, 0, 11.0), spawnYaw: Float.pi,
        cameraMinX: -9.7, cameraMaxX: 9.7,
        cameraMinZ: -14.7, cameraMaxZ: 14.7,
        cameraMinY: 0.9, cameraMaxY: 6.4,
        cameraDistance: 7.6,
        areas: [
            WalkArea(minX: -9.3, maxX: 9.3, minZ: -14.3, maxZ: 14.3),
        ],
        colliders: [
            box(-6.5, 6.5, -15, -10.7), box(1.65, 8.45, -7.3, -6.3),
            box(-8.45, -1.65, -7.3, -6.3), box(1.65, 8.45, -5.6, -4.6),
            box(-8.45, -1.65, -5.6, -4.6), box(1.65, 8.45, -3.9, -2.9),
            box(-8.45, -1.65, -3.9, -2.9), box(1.65, 8.45, -2.2, -1.2),
            box(-8.45, -1.65, -2.2, -1.2), box(1.65, 8.45, -0.5, 0.5),
            box(-8.45, -1.65, -0.5, 0.5), box(1.65, 8.45, 1.2, 2.2), box(-8.45, -1.65, 1.2, 2.2),
            box(1.65, 8.45, 2.9, 3.9), box(-8.45, -1.65, 2.9, 3.9), box(1.65, 8.45, 4.6, 5.6),
            box(-8.45, -1.65, 4.6, 5.6), box(1.65, 8.45, 6.3, 7.3), box(-8.45, -1.65, 6.3, 7.3),
            box(1.65, 8.45, 8, 9), box(-8.45, -1.65, 8, 9), box(-7.9, -5.7, 12.8, 13.6),
            disc(1.52, 4.25, 0.35), disc(-1.52, 4.25, 0.35), disc(1.52, -0.85, 0.35),
            disc(-1.52, -0.85, 0.35), disc(1.52, -5.95, 0.35), disc(-1.52, -5.95, 0.35),
            disc(2.6, -9.35, 0.45), disc(-2.6, -9.35, 0.45), disc(3.1, -12.1, 0.35),
            disc(-3.1, -12.1, 0.35), disc(-4.3, -11.6, 0.45), disc(7.35, -11.35, 1.9),
            disc(2.7, 14.1, 0.4), disc(-2.7, 14.1, 0.4), disc(3.9, 14, 0.35),
            disc(-3.9, 14, 0.35),
        ],
        groundZones: [
            GroundZone(minX: -6.5, maxX: 6.5, minZ: -15, maxZ: -10.7, height: 0.45),
        ],
        seats: [
            Seat(2.55, -6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-2.55, -6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(3.65, -6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-3.65, -6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(4.75, -6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-4.75, -6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(5.85, -6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-5.85, -6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(6.95, -6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-6.95, -6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(8.05, -6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-8.05, -6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(2.55, -5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-2.55, -5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(3.65, -5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-3.65, -5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(4.75, -5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-4.75, -5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(5.85, -5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-5.85, -5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(6.95, -5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-6.95, -5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(8.05, -5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-8.05, -5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(2.55, -3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-2.55, -3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(3.65, -3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-3.65, -3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(4.75, -3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-4.75, -3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(5.85, -3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-5.85, -3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(6.95, -3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-6.95, -3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(8.05, -3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-8.05, -3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(2.55, -1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-2.55, -1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(3.65, -1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-3.65, -1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(4.75, -1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-4.75, -1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(5.85, -1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-5.85, -1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(6.95, -1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-6.95, -1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(8.05, -1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-8.05, -1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(2.55, 0, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-2.55, 0, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(3.65, 0, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-3.65, 0, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(4.75, 0, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-4.75, 0, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(5.85, 0, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-5.85, 0, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(6.95, 0, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-6.95, 0, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(8.05, 0, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-8.05, 0, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(2.55, 1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-2.55, 1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(3.65, 1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-3.65, 1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(4.75, 1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-4.75, 1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(5.85, 1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-5.85, 1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(6.95, 1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-6.95, 1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(8.05, 1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-8.05, 1.7, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(2.55, 3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-2.55, 3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(3.65, 3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-3.65, 3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(4.75, 3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-4.75, 3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(5.85, 3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-5.85, 3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(6.95, 3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-6.95, 3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(8.05, 3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-8.05, 3.4, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(2.55, 5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-2.55, 5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(3.65, 5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-3.65, 5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(4.75, 5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-4.75, 5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(5.85, 5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-5.85, 5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(6.95, 5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-6.95, 5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(8.05, 5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-8.05, 5.1, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(2.55, 6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-2.55, 6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(3.65, 6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-3.65, 6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(4.75, 6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-4.75, 6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(5.85, 6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-5.85, 6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(6.95, 6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-6.95, 6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(8.05, 6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-8.05, 6.8, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(2.55, 8.5, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-2.55, 8.5, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(3.65, 8.5, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-3.65, 8.5, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(4.75, 8.5, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-4.75, 8.5, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(5.85, 8.5, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-5.85, 8.5, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(6.95, 8.5, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-6.95, 8.5, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(8.05, 8.5, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(-8.05, 8.5, yaw: Float.pi, seatHeight: 0.503, label: "pew"),
            Seat(8.08, -9.98, yaw: -2.65, seatHeight: 0.555, label: "piano bench"),
        ],
        doors: [
            Door(id: "chapel-to-street", position: SIMD3<Float>(0, 0, 13.9), destination: .street, spawn: SIMD3<Float>(19, 0, 2.2), spawnYaw: 0),
        ],
        npcPlacements: [
            NPCPlacement(npc: NPCData.chapelPartnerA, behaviour: .idle, waypoints: [], scale: 0.99),
            NPCPlacement(npc: NPCData.chapelPartnerB, behaviour: .idle, waypoints: [], scale: 1.04),
            NPCPlacement(npc: NPCData.chapelOfficiant, behaviour: .idle, waypoints: [], scale: 1),
        ])

    /// Camera-only boulevard facades. Walking still uses
    /// the open alcoves; the third-person boom must not
    /// start inside a building wall after a door exit.
    static let streetCameraBlockers: [Collider] = {
        var boxes: [Collider] = []
        func addStrip(minX: Float, maxX: Float,
                      minZ: Float, maxZ: Float,
                      gaps: [Float], gapHalf: Float) {
            var cursor = minX
            for gap in gaps.sorted() {
                let left = gap - gapHalf
                let right = gap + gapHalf
                if left > cursor {
                    boxes.append(.box(minX: cursor, maxX: left,
                                      minZ: minZ, maxZ: maxZ))
                }
                cursor = max(cursor, right)
            }
            if cursor < maxX {
                boxes.append(.box(minX: cursor, maxX: maxX,
                                  minZ: minZ, maxZ: maxZ))
            }
        }
        addStrip(minX: -260, maxX: 260, minZ: -16, maxZ: -3.18,
                 gaps: [-19, -9, 0, 9, 19], gapHalf: 1.7)
        addStrip(minX: -260, maxX: 260, minZ: 12.42, maxZ: 24,
                 gaps: [], gapHalf: 0)
        return boxes
    }()
}
