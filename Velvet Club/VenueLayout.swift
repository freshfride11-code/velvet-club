//
//  VenueLayout.swift
//  Velvet Club
//
//  Phase 2 venue contract in code. Each venue is its own
//  USDZ in local coordinates: floor top y = 0, centre
//  origin, north -z, south +z, west -x, east +x. Bounds,
//  obstacles, seats, doors, spawn, camera limits and NPC
//  placements here must match the furniture in each USDZ.
//  The club keeps ClubLayout as its source of truth and
//  this file wraps it, so club behaviour does not change.
//
//  Yaw convention, same as the rest of the app: forward is
//  (sin yaw, 0, cos yaw). Yaw 0 faces south, yaw pi faces
//  north, yaw pi / 2 faces east, yaw -pi / 2 faces west.
//

import Foundation
import simd

enum Venue: String, CaseIterable, Identifiable {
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

    /// Short name used on door prompts, for example
    /// "Enter Rooftop" and "Exit to Street".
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

    /// Bundle file stem. The club file predates Phase 2
    /// naming and keeps its proven name.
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

    struct Obstacle {
        let x: Float
        let z: Float
        let radius: Float
    }

    /// Same seat contract as ClubLayout.Seat: position is
    /// where the player root sits, yaw faces outward,
    /// seatHeight is the top of the cushion.
    struct Seat {
        let position: SIMD3<Float>
        let yaw: Float
        let seatHeight: Float
        let label: String
    }

    /// A door trigger in this venue. Walking within reach
    /// shows the Enter prompt. Spawn and spawnYaw are
    /// where the player arrives in the destination venue,
    /// just inside its door, facing into that room.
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

    /// One venue NPC. The NPC value carries name, model,
    /// home position, facing and chat replies. Waypoints
    /// are this venue only and must clear its obstacles.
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
        let walkMinX: Float
        let walkMaxX: Float
        let walkMinZ: Float
        let walkMaxZ: Float
        let cameraMinX: Float
        let cameraMaxX: Float
        let cameraMinZ: Float
        let cameraMaxZ: Float
        let cameraMinY: Float
        let cameraMaxY: Float
        let cameraDistance: Float
        let obstacles: [Obstacle]
        let seats: [Seat]
        let doors: [Door]
        let npcPlacements: [NPCPlacement]

        /// Club crowd, tiles, beams, signs and club lights
        /// only ever show in the club.
        var showsClubCrowdAndEffects: Bool { venue == .club }

        /// Clamps a floor position into this venue and
        /// pushes it out of furniture circles. Same rule
        /// as ClubLayout.resolve, per venue numbers.
        func resolve(_ position: SIMD3<Float>) -> SIMD3<Float> {
            var result = position
            result.y = 0
            result.x = min(max(result.x, walkMinX), walkMaxX)
            result.z = min(max(result.z, walkMinZ), walkMaxZ)
            for obstacle in obstacles {
                let dx = result.x - obstacle.x
                let dz = result.z - obstacle.z
                let distance = sqrt(dx * dx + dz * dz)
                if distance < obstacle.radius && distance > 0.001 {
                    let push = obstacle.radius / distance
                    result.x = obstacle.x + dx * push
                    result.z = obstacle.z + dz * push
                }
            }
            result.x = min(max(result.x, walkMinX), walkMaxX)
            result.z = min(max(result.z, walkMinZ), walkMaxZ)
            return result
        }

        func nearestSeat(to position: SIMD3<Float>,
                         radius: Float = 2.2) -> Seat? {
            var best: Seat?
            var bestDistance = radius
            for seat in seats {
                let d = simd_distance(
                    SIMD2<Float>(seat.position.x, seat.position.z),
                    SIMD2<Float>(position.x, position.z))
                if d < bestDistance {
                    bestDistance = d
                    best = seat
                }
            }
            return best
        }

        func nearestDoor(to position: SIMD3<Float>,
                         radius: Float = 2.4) -> Door? {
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

    // MARK: - Club, wrapped from ClubLayout unchanged

    private static let club = Layout(
        venue: .club,
        width: ClubLayout.roomWidth,
        depth: ClubLayout.roomDepth,
        wallHeight: ClubLayout.wallHeight,
        // Door spawn for venue switches. First launch still
        // starts on the dance floor at ClubLayout.playerSpawn.
        spawn: SIMD3<Float>(0, 0, 12.6),
        spawnYaw: .pi,
        walkMinX: ClubLayout.walkMinX,
        walkMaxX: ClubLayout.walkMaxX,
        walkMinZ: ClubLayout.walkMinZ,
        walkMaxZ: ClubLayout.walkMaxZ,
        cameraMinX: ClubLayout.cameraMinX,
        cameraMaxX: ClubLayout.cameraMaxX,
        cameraMinZ: ClubLayout.cameraMinZ,
        cameraMaxZ: ClubLayout.cameraMaxZ,
        cameraMinY: ClubLayout.cameraMinY,
        cameraMaxY: ClubLayout.cameraMaxY,
        cameraDistance: 7.6,
        obstacles: ClubLayout.obstacles.map {
            Obstacle(x: $0.x, z: $0.z, radius: $0.radius)
        },
        seats: ClubLayout.seats.map {
            Seat(position: $0.position, yaw: $0.yaw,
                 seatHeight: $0.seatHeight, label: $0.label)
        },
        doors: [
            // South entrance door, back to the street in
            // front of the VELVET facade at x 0.
            Door(id: "club-to-street",
                 position: SIMD3<Float>(0, 0, 13.6),
                 destination: .street,
                 spawn: SIMD3<Float>(0, 0, -1.8),
                 spawnYaw: 0)
        ],
        // Club cast stays in the club and keeps its own
        // brains in GameViewModel. No venue placements.
        npcPlacements: []
    )

    // MARK: - Street, 60 by 24
    //
    // Facades north z -12 to -4, sidewalk z -3 to 3, road
    // z 3 to 11. Doors in the facade line at z -4, trigger
    // just south of it. Boutique x -19, apartment lobby
    // x -9, club x 0, rooftop lift lobby x 9, chapel x 19.

    private static let street = Layout(
        venue: .street,
        width: 60,
        depth: 24,
        wallHeight: 9,
        spawn: SIMD3<Float>(0, 0, -1.8),
        spawnYaw: 0,
        walkMinX: -29,
        walkMaxX: 29,
        walkMinZ: -3.7,
        walkMaxZ: 11.4,
        cameraMinX: -30.5,
        cameraMaxX: 30.5,
        cameraMinZ: -6,
        cameraMaxZ: 13,
        cameraMinY: 0.9,
        cameraMaxY: 16,
        cameraDistance: 11,
        obstacles: [
            // Parked cars on the road
            Obstacle(x: -22, z: 7, radius: 2.8),
            Obstacle(x: -11, z: 7.4, radius: 2.8),
            Obstacle(x: 13, z: 7, radius: 2.8),
            Obstacle(x: 24, z: 7.4, radius: 2.8),
            // Planters by the benches, clear of the
            // sidewalk walking line at z 1.2 and z -1.2
            Obstacle(x: -14, z: 2.6, radius: 0.9),
            Obstacle(x: 14, z: 2.6, radius: 0.9),
            Obstacle(x: -4.5, z: 2.6, radius: 0.9),
            Obstacle(x: 4.5, z: 2.6, radius: 0.9),
            // Street light poles
            Obstacle(x: -24, z: 2.8, radius: 0.4),
            Obstacle(x: -12, z: 2.8, radius: 0.4),
            Obstacle(x: 12, z: 2.8, radius: 0.4),
            Obstacle(x: 24, z: 2.8, radius: 0.4)
        ],
        seats: [
            Seat(position: SIMD3<Float>(-14, 0, 1.6), yaw: 0,
                 seatHeight: 0.45, label: "bench"),
            Seat(position: SIMD3<Float>(14, 0, 1.6), yaw: 0,
                 seatHeight: 0.45, label: "bench"),
            Seat(position: SIMD3<Float>(-4.5, 0, 1.6), yaw: 0,
                 seatHeight: 0.45, label: "bench"),
            Seat(position: SIMD3<Float>(4.5, 0, 1.6), yaw: 0,
                 seatHeight: 0.45, label: "bench")
        ],
        doors: [
            Door(id: "street-to-boutique",
                 position: SIMD3<Float>(-19, 0, -3.7),
                 destination: .boutique,
                 spawn: SIMD3<Float>(0, 0, 6.4),
                 spawnYaw: .pi),
            Door(id: "street-to-apartment",
                 position: SIMD3<Float>(-9, 0, -3.7),
                 destination: .apartment,
                 spawn: SIMD3<Float>(-8, 0, -6.2),
                 spawnYaw: 0),
            Door(id: "street-to-club",
                 position: SIMD3<Float>(0, 0, -3.7),
                 destination: .club,
                 spawn: SIMD3<Float>(0, 0, 12.6),
                 spawnYaw: .pi),
            Door(id: "street-to-rooftop",
                 position: SIMD3<Float>(9, 0, -3.7),
                 destination: .rooftop,
                 spawn: SIMD3<Float>(0, 0, 10.2),
                 spawnYaw: .pi),
            Door(id: "street-to-chapel",
                 position: SIMD3<Float>(19, 0, -3.7),
                 destination: .chapel,
                 spawn: SIMD3<Float>(0, 0, 13.4),
                 spawnYaw: .pi)
        ],
        npcPlacements: [
            NPCPlacement(
                npc: NPCData.streetWalkerA, behaviour: .wander,
                waypoints: [SIMD3<Float>(-24, 0, -1.2),
                            SIMD3<Float>(24, 0, -1.2)],
                scale: 1.0),
            NPCPlacement(
                npc: NPCData.streetWalkerB, behaviour: .wander,
                waypoints: [SIMD3<Float>(20, 0, 1.2),
                            SIMD3<Float>(-20, 0, 1.2)],
                scale: 1.03)
        ]
    )

    // MARK: - Rooftop, 36 by 24
    //
    // Pool west, fire pits centre, cabanas east, bar
    // north, lift door south centre.

    private static let rooftop = Layout(
        venue: .rooftop,
        width: 36,
        depth: 24,
        wallHeight: 3,
        spawn: SIMD3<Float>(0, 0, 10.2),
        spawnYaw: .pi,
        walkMinX: -17,
        walkMaxX: 17,
        walkMinZ: -11,
        walkMaxZ: 11,
        cameraMinX: -20,
        cameraMaxX: 20,
        cameraMinZ: -14,
        cameraMaxZ: 14,
        cameraMinY: 0.9,
        cameraMaxY: 16,
        cameraDistance: 10.5,
        obstacles: [
            // Pool, west
            Obstacle(x: -12.5, z: -4, radius: 3.8),
            Obstacle(x: -12.5, z: 3.5, radius: 3.8),
            // Fire pits, centre
            Obstacle(x: 0, z: -3, radius: 1.6),
            Obstacle(x: 0, z: 4, radius: 1.6),
            // Cabanas, east
            Obstacle(x: 15, z: -6, radius: 2.4),
            Obstacle(x: 15, z: 6, radius: 2.4),
            // Bar, north
            Obstacle(x: 0, z: -10.2, radius: 3)
        ],
        seats: [
            // Daybeds by the pool, facing west to the water
            Seat(position: SIMD3<Float>(-7.5, 0, -6), yaw: -Float.pi / 2,
                 seatHeight: 0.42, label: "daybed"),
            Seat(position: SIMD3<Float>(-7.5, 0, 5), yaw: -Float.pi / 2,
                 seatHeight: 0.42, label: "daybed"),
            // Lounge seats around both fire pits
            Seat(position: SIMD3<Float>(-2.4, 0, -3), yaw: Float.pi / 2,
                 seatHeight: 0.45, label: "lounge seat"),
            Seat(position: SIMD3<Float>(2.4, 0, -3), yaw: -Float.pi / 2,
                 seatHeight: 0.45, label: "lounge seat"),
            Seat(position: SIMD3<Float>(-2.4, 0, 4), yaw: Float.pi / 2,
                 seatHeight: 0.45, label: "lounge seat"),
            Seat(position: SIMD3<Float>(2.4, 0, 4), yaw: -Float.pi / 2,
                 seatHeight: 0.45, label: "lounge seat"),
            // Cabana daybeds, facing west into the roof
            Seat(position: SIMD3<Float>(14.2, 0, -6), yaw: -Float.pi / 2,
                 seatHeight: 0.42, label: "cabana daybed"),
            Seat(position: SIMD3<Float>(14.2, 0, 6), yaw: -Float.pi / 2,
                 seatHeight: 0.42, label: "cabana daybed"),
            // Bar stools, facing north to the bar
            Seat(position: SIMD3<Float>(-3, 0, -8.4), yaw: Float.pi,
                 seatHeight: 0.78, label: "bar stool"),
            Seat(position: SIMD3<Float>(0, 0, -8.4), yaw: Float.pi,
                 seatHeight: 0.78, label: "bar stool"),
            Seat(position: SIMD3<Float>(3, 0, -8.4), yaw: Float.pi,
                 seatHeight: 0.78, label: "bar stool")
        ],
        doors: [
            Door(id: "rooftop-to-street",
                 position: SIMD3<Float>(0, 0, 11.2),
                 destination: .street,
                 spawn: SIMD3<Float>(9, 0, -1.8),
                 spawnYaw: 0)
        ],
        npcPlacements: [
            // Nova the rooftop DJ works the bar end and
            // drifts to the fire pit between sets
            NPCPlacement(
                npc: NPCData.rooftopLoungerA, behaviour: .wander,
                waypoints: [SIMD3<Float>(-5, 0, -8.2),
                            SIMD3<Float>(5, 0, -8.2),
                            SIMD3<Float>(4.5, 0, -6.5),
                            SIMD3<Float>(-4.5, 0, -6.5)],
                scale: 0.97),
            NPCPlacement(
                npc: NPCData.rooftopLoungerB, behaviour: .wander,
                waypoints: [SIMD3<Float>(10, 0, -4),
                            SIMD3<Float>(10, 0, 4),
                            SIMD3<Float>(13.5, 0, 0)],
                scale: 1.02)
        ]
    )

    // MARK: - Boutique, 24 by 16
    //
    // Racks west and east walls, mannequins centre,
    // checkout north, fitting rooms east, door south.

    private static let boutique = Layout(
        venue: .boutique,
        width: 24,
        depth: 16,
        wallHeight: 4.5,
        spawn: SIMD3<Float>(0, 0, 6.4),
        spawnYaw: .pi,
        walkMinX: -11.2,
        walkMaxX: 11.2,
        walkMinZ: -7.2,
        walkMaxZ: 7.2,
        cameraMinX: -11.7,
        cameraMaxX: 11.7,
        cameraMinZ: -7.7,
        cameraMaxZ: 7.7,
        cameraMinY: 0.8,
        cameraMaxY: 4.2,
        cameraDistance: 6,
        obstacles: [
            // Clothing racks, west and east walls
            Obstacle(x: -10.6, z: -4, radius: 2),
            Obstacle(x: -10.6, z: 2, radius: 2),
            Obstacle(x: 10.6, z: -4, radius: 2),
            Obstacle(x: 10.6, z: 0, radius: 2),
            // Mannequins, centre
            Obstacle(x: -4, z: 0, radius: 1.2),
            Obstacle(x: 4, z: 0, radius: 1.2),
            Obstacle(x: 0, z: -2.5, radius: 1.2),
            // Checkout counter, north
            Obstacle(x: 0, z: -6.6, radius: 2.2),
            // Fitting rooms, east south corner
            Obstacle(x: 10.2, z: 5.8, radius: 1.9)
        ],
        seats: [
            Seat(position: SIMD3<Float>(0, 0, 3.5), yaw: 0,
                 seatHeight: 0.45, label: "ottoman"),
            Seat(position: SIMD3<Float>(8.2, 0, 5.6), yaw: -Float.pi / 2,
                 seatHeight: 0.48, label: "fitting bench"),
            Seat(position: SIMD3<Float>(-3.2, 0, -5.4), yaw: Float.pi,
                 seatHeight: 0.6, label: "checkout stool")
        ],
        doors: [
            Door(id: "boutique-to-street",
                 position: SIMD3<Float>(0, 0, 7.2),
                 destination: .street,
                 spawn: SIMD3<Float>(-19, 0, -1.8),
                 spawnYaw: 0)
        ],
        npcPlacements: [
            NPCPlacement(
                npc: NPCData.boutiqueShopper, behaviour: .wander,
                waypoints: [SIMD3<Float>(-7, 0, -3.5),
                            SIMD3<Float>(7, 0, -3.5),
                            SIMD3<Float>(7, 0, 3.5),
                            SIMD3<Float>(-7, 0, 3.5)],
                scale: 0.99),
            NPCPlacement(
                npc: NPCData.boutiqueStaff, behaviour: .idle,
                waypoints: [],
                scale: 1.01)
        ]
    )

    // MARK: - Apartment, 22 by 16
    //
    // Living room west, kitchen north-east, bedroom east,
    // bathroom south-west corner, windows south, entrance
    // door north-west so it clears the window wall.

    private static let apartment = Layout(
        venue: .apartment,
        width: 22,
        depth: 16,
        wallHeight: 3.6,
        spawn: SIMD3<Float>(-8, 0, -6.2),
        spawnYaw: 0,
        walkMinX: -10.2,
        walkMaxX: 10.2,
        walkMinZ: -7.2,
        walkMaxZ: 7.2,
        cameraMinX: -10.7,
        cameraMaxX: 10.7,
        cameraMinZ: -7.7,
        cameraMaxZ: 7.7,
        cameraMinY: 0.8,
        cameraMaxY: 3.4,
        cameraDistance: 5.5,
        obstacles: [
            // Coffee table between sofa and TV, west
            Obstacle(x: -8.4, z: 0, radius: 1.1),
            // Kitchen counters, north-east
            Obstacle(x: 7, z: -6.8, radius: 2.4),
            // Bed, east
            Obstacle(x: 8.2, z: 3.5, radius: 2.2),
            // Wardrobe, east wall north of the bed
            Obstacle(x: 10, z: -1.5, radius: 1.4),
            // Tub, south-west bathroom corner
            Obstacle(x: -9.2, z: 6.2, radius: 1.6)
        ],
        seats: [
            // Sofa facing west to the TV
            Seat(position: SIMD3<Float>(-6.4, 0, -1.2), yaw: -Float.pi / 2,
                 seatHeight: 0.48, label: "sofa"),
            Seat(position: SIMD3<Float>(-6.4, 0, 1.2), yaw: -Float.pi / 2,
                 seatHeight: 0.48, label: "sofa"),
            Seat(position: SIMD3<Float>(-4, 0, 4.2), yaw: Float.pi,
                 seatHeight: 0.48, label: "armchair"),
            // Kitchen stools facing north to the counter
            Seat(position: SIMD3<Float>(5, 0, -5.2), yaw: Float.pi,
                 seatHeight: 0.72, label: "kitchen stool"),
            Seat(position: SIMD3<Float>(7, 0, -5.2), yaw: Float.pi,
                 seatHeight: 0.72, label: "kitchen stool"),
            // Bed edge facing west into the room
            Seat(position: SIMD3<Float>(6.6, 0, 3.5), yaw: -Float.pi / 2,
                 seatHeight: 0.55, label: "bed")
        ],
        doors: [
            Door(id: "apartment-to-street",
                 position: SIMD3<Float>(-8, 0, -7.2),
                 destination: .street,
                 spawn: SIMD3<Float>(-9, 0, -1.8),
                 spawnYaw: 0)
        ],
        npcPlacements: [
            NPCPlacement(
                npc: NPCData.apartmentResident, behaviour: .wander,
                waypoints: [SIMD3<Float>(-4, 0, 0),
                            SIMD3<Float>(2, 0, -3),
                            SIMD3<Float>(3.5, 0, 2.5),
                            SIMD3<Float>(-2, 0, 5)],
                scale: 0.98)
        ]
    )

    // MARK: - Chapel, 20 by 30
    //
    // Aisle centre north-south, pews both sides, altar
    // north, piano east, entrance door south centre.
    // Pew seats are the aisle-end seats so the player can
    // reach them from the aisle.

    private static let chapel = Layout(
        venue: .chapel,
        width: 20,
        depth: 30,
        wallHeight: 7,
        spawn: SIMD3<Float>(0, 0, 13.4),
        spawnYaw: .pi,
        walkMinX: -9.2,
        walkMaxX: 9.2,
        walkMinZ: -14.2,
        walkMaxZ: 14.2,
        cameraMinX: -9.7,
        cameraMaxX: 9.7,
        cameraMinZ: -14.7,
        cameraMaxZ: 14.7,
        cameraMinY: 0.9,
        cameraMaxY: 6.4,
        cameraDistance: 7.6,
        obstacles: [
            // Pew blocks, west and east of the aisle
            Obstacle(x: -5.5, z: -6, radius: 3),
            Obstacle(x: -5.5, z: 1, radius: 3),
            Obstacle(x: -5.5, z: 8, radius: 3),
            Obstacle(x: 5.5, z: -6, radius: 3),
            Obstacle(x: 5.5, z: 1, radius: 3),
            Obstacle(x: 5.5, z: 8, radius: 3),
            // Altar, north
            Obstacle(x: 0, z: -13, radius: 2),
            // Piano, east side near the altar
            Obstacle(x: 8, z: -10.5, radius: 1.6)
        ],
        seats: [
            Seat(position: SIMD3<Float>(-3.4, 0, -8), yaw: Float.pi,
                 seatHeight: 0.48, label: "pew"),
            Seat(position: SIMD3<Float>(3.4, 0, -8), yaw: Float.pi,
                 seatHeight: 0.48, label: "pew"),
            Seat(position: SIMD3<Float>(-3.4, 0, -4.5), yaw: Float.pi,
                 seatHeight: 0.48, label: "pew"),
            Seat(position: SIMD3<Float>(3.4, 0, -4.5), yaw: Float.pi,
                 seatHeight: 0.48, label: "pew"),
            Seat(position: SIMD3<Float>(-3.4, 0, 2.5), yaw: Float.pi,
                 seatHeight: 0.48, label: "pew"),
            Seat(position: SIMD3<Float>(3.4, 0, 2.5), yaw: Float.pi,
                 seatHeight: 0.48, label: "pew")
        ],
        doors: [
            Door(id: "chapel-to-street",
                 position: SIMD3<Float>(0, 0, 14.2),
                 destination: .street,
                 spawn: SIMD3<Float>(19, 0, -1.8),
                 spawnYaw: 0)
        ],
        npcPlacements: [
            // Couple facing each other in front of the
            // altar, officiant behind them facing south
            // down the aisle.
            NPCPlacement(
                npc: NPCData.chapelPartnerA, behaviour: .idle,
                waypoints: [],
                scale: 0.99),
            NPCPlacement(
                npc: NPCData.chapelPartnerB, behaviour: .idle,
                waypoints: [],
                scale: 1.04),
            NPCPlacement(
                npc: NPCData.chapelOfficiant, behaviour: .idle,
                waypoints: [],
                scale: 1.0)
        ]
    )
}
