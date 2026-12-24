//
//  ClubLayout.swift
//  Velvet Club
//
//  Shared layout contract for the club. The Blender club USDZ,
//  the procedural fallback room, character placement, movement
//  bounds and the camera all use these numbers, so the room the
//  player sees is the room the characters stand in.
//
//  Coordinates: metres, floor at y = 0, room centre at origin.
//  North is -z (DJ stage), south is +z (entrance and VIP),
//  west is -x (bar), east is +x (VIP tables).
//
//  Club USDZ export contract for the asset worker:
//  - Room shell 40 wide (x -20 to 20) by 30 deep (z -15 to 15),
//    walls about 7 high, floor top surface at y = 0.
//  - DJ stage against the north wall, stage front near z = -11,
//    stage top about y = 0.6, VELVET screen on the north wall.
//  - Bar counter along the west wall, counter front near
//    x = -17.4, stools near x = -16.6, back shelves at x = -19.4.
//  - VIP table sections along the east wall (x 14 to 19) and
//    the south wall (z 11 to 14), tables with drinks on top.
//  - Dance floor centre (0, 0, -2), 14 wide by 10 deep, from
//    venue Blender y -3 to 7 converted to app z -7 to 3. Swift
//    draws animated tiles over this rectangle at y = 0.04, so
//    keep the USDZ floor flat and clear there.
//  - Keep walkways clear between dance floor, bar and tables.
//    Obstacle circles below mark furniture the code steers
//    characters around; keep furniture inside those circles.
//

import Foundation
import simd

enum ClubLayout {
    // Room shell
    static let roomWidth: Float = 40
    static let roomDepth: Float = 30
    static let roomHalfWidth: Float = 20
    static let roomHalfDepth: Float = 15
    static let wallHeight: Float = 7

    // Dance floor, centre of the room, animated tiles in Swift
    static let danceFloorCentre = SIMD3<Float>(0, 0, -2)
    static let danceFloorWidth: Float = 14
    static let danceFloorDepth: Float = 10

    // Zones
    static let djStageCentre = SIMD3<Float>(0, 0, -13)
    static let barCentre = SIMD3<Float>(-18.2, 0, 0)
    static let vipEastCentre = SIMD3<Float>(16.5, 0, 0)
    static let vipSouthCentre = SIMD3<Float>(0, 0, 12.5)
    static let entrance = SIMD3<Float>(0, 0, 13.5)

    // Player starts on the south edge of the dance floor,
    // facing the DJ stage
    static let playerSpawn = SIMD3<Float>(0, 0, 4.8)

    // Walkable bounds for player and NPCs, inside the walls
    static let walkMinX: Float = -18.9
    static let walkMaxX: Float = 18.9
    static let walkMinZ: Float = -10.6
    static let walkMaxZ: Float = 13.9

    // Camera stays inside the shell and above the floor
    static let cameraMinX: Float = -19.2
    static let cameraMaxX: Float = 19.2
    static let cameraMinZ: Float = -14.2
    static let cameraMaxZ: Float = 14.2
    static let cameraMinY: Float = 0.9
    static let cameraMaxY: Float = 6.4

    /// Furniture the code steers around. Centre x, centre z,
    /// radius. Bar counter, DJ stage front, VIP tables.
    static let obstacles: [(x: Float, z: Float, radius: Float)] = [
        (-18.2, -6, 2.6), (-18.2, 0, 2.6), (-18.2, 6, 2.6),
        (0, -12.6, 4.6),
        (16.5, -9, 2.2), (16.5, -3, 2.2), (16.5, 3, 2.2),
        (16.5, 9, 2.2),
        (-12, 12.5, 2.4), (12, 12.5, 2.4),
        (-13, -10, 1.8), (13, -10, 1.8)
    ]

    /// Clamps a floor position into the walkable room and
    /// pushes it out of furniture circles.
    static func resolve(_ position: SIMD3<Float>) -> SIMD3<Float> {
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

    /// Wander targets inside the room: dance floor edges, bar
    /// front, VIP fronts, DJ front, entrance. All clear of the
    /// obstacle circles above.
    static let waypoints: [SIMD3<Float>] = [
        SIMD3<Float>(-5, 0, -5), SIMD3<Float>(5, 0, -5),
        SIMD3<Float>(-5, 0, 1), SIMD3<Float>(5, 0, 1),
        SIMD3<Float>(0, 0, -2), SIMD3<Float>(-9, 0, -2),
        SIMD3<Float>(9, 0, -2), SIMD3<Float>(-15.8, 0, -5),
        SIMD3<Float>(-15.8, 0, 5), SIMD3<Float>(13.8, 0, -6),
        SIMD3<Float>(13.8, 0, 6), SIMD3<Float>(-6, 0, -9.4),
        SIMD3<Float>(6, 0, -9.4), SIMD3<Float>(-8, 0, 10.5),
        SIMD3<Float>(8, 0, 10.5), SIMD3<Float>(0, 0, 10.8)
    ]

    /// One sittable seat. Position is where the player root
    /// sits, yaw faces outward into the room, seatHeight is
    /// the top of the cushion or stool. Sit clip hips sit at
    /// about 0.58m with feet on the floor, so the root rises
    /// by seatHeight minus 0.48 and butt meets cushion.
    struct Seat {
        let position: SIMD3<Float>
        let yaw: Float
        let seatHeight: Float
        let label: String
    }

    /// VIP sofas east and south, bar stools west, standing
    /// table stools. Positions match the club USDZ furniture
    /// and the procedural fallback sections.
    static let seats: [Seat] = [
        // East VIP sofas facing west into the room
        Seat(position: SIMD3<Float>(16.2, 0, -9), yaw: -Float.pi / 2, seatHeight: 0.48, label: "VIP sofa"),
        Seat(position: SIMD3<Float>(16.2, 0, -3), yaw: -Float.pi / 2, seatHeight: 0.48, label: "VIP sofa"),
        Seat(position: SIMD3<Float>(16.2, 0, 3), yaw: -Float.pi / 2, seatHeight: 0.48, label: "VIP sofa"),
        Seat(position: SIMD3<Float>(16.2, 0, 9), yaw: -Float.pi / 2, seatHeight: 0.48, label: "VIP sofa"),
        // South VIP sofas facing north
        Seat(position: SIMD3<Float>(-12, 0, 12.2), yaw: Float.pi, seatHeight: 0.48, label: "VIP sofa"),
        Seat(position: SIMD3<Float>(12, 0, 12.2), yaw: Float.pi, seatHeight: 0.48, label: "VIP sofa"),
        // Bar stools facing west to the counter
        Seat(position: SIMD3<Float>(-16.4, 0, -6), yaw: -Float.pi / 2, seatHeight: 0.78, label: "bar stool"),
        Seat(position: SIMD3<Float>(-16.4, 0, -3), yaw: -Float.pi / 2, seatHeight: 0.78, label: "bar stool"),
        Seat(position: SIMD3<Float>(-16.4, 0, 0), yaw: -Float.pi / 2, seatHeight: 0.78, label: "bar stool"),
        Seat(position: SIMD3<Float>(-16.4, 0, 3), yaw: -Float.pi / 2, seatHeight: 0.78, label: "bar stool"),
        Seat(position: SIMD3<Float>(-16.4, 0, 6), yaw: -Float.pi / 2, seatHeight: 0.78, label: "bar stool"),
        // Standing table stools
        Seat(position: SIMD3<Float>(-12.2, 0, -10), yaw: Float.pi / 2, seatHeight: 0.72, label: "table stool"),
        Seat(position: SIMD3<Float>(12.2, 0, -10), yaw: -Float.pi / 2, seatHeight: 0.72, label: "table stool"),
        Seat(position: SIMD3<Float>(-10.2, 0, 8.5), yaw: Float.pi / 2, seatHeight: 0.72, label: "table stool"),
        Seat(position: SIMD3<Float>(10.2, 0, 8.5), yaw: -Float.pi / 2, seatHeight: 0.72, label: "table stool")
    ]

    /// One job start zone. Anchor is where the player stands
    /// to get the Job button, radius is how close counts.
    /// Anchors sit in open walkway in front of the furniture,
    /// clear of the obstacle circles: DJ front north, bar
    /// front west, VIP front east.
    struct JobZone {
        let anchor: SIMD3<Float>
        let radius: Float
    }

    static let djJobZone = JobZone(
        anchor: SIMD3<Float>(0, 0, -8.6), radius: 3.0)
    static let barJobZone = JobZone(
        anchor: SIMD3<Float>(-15.6, 0, 0), radius: 3.6)
    static let bottleJobZone = JobZone(
        anchor: SIMD3<Float>(13.8, 0, 0), radius: 3.6)

    /// Bottle service route, in order, starting from the VIP
    /// east front: dance floor, bar front, south walkway
    /// west to east, back to the VIP tables. All points are
    /// in open walkway, clear of obstacle circles.
    static let bottleRoute: [(position: SIMD3<Float>, label: String)] = [
        (SIMD3<Float>(0, 0, 2.5), "Dance floor"),
        (SIMD3<Float>(-15.8, 0, 4), "Bar front"),
        (SIMD3<Float>(-8, 0, 10.5), "South walkway"),
        (SIMD3<Float>(8, 0, 10.5), "South VIP"),
        (SIMD3<Float>(13.8, 0, -4), "VIP tables")
    ]

    /// Nearest seat within reach of a floor position.
    static func nearestSeat(to position: SIMD3<Float>,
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
}
