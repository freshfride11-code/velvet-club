//
//  ClubLayout.swift
//  Velvet City
//
//  Shared club constants: room shell, dance floor,
//  spawn, wander waypoints, sign loop, job zones.
//  Colliders, seats, doors and ground zones live in
//  VenueLayout.club, from CLUB-LAYOUT.md and the seat
//  audit. Coordinates: metres, floor y = 0, centre
//  origin, north -z (DJ stage), south +z (entrance),
//  west -x (bar), east +x (VIP).
//

import Foundation
import simd

enum ClubLayout {
    static let roomWidth: Float = 40
    static let roomDepth: Float = 30
    static let wallHeight: Float = 8

    // Dance floor, Blender y -3 to 7 is app z -7 to 3,
    // tiles top at y 0.12. Swift cycles tile colours.
    static let danceFloorCentre = SIMD3<Float>(0, 0, -2)
    static let danceFloorWidth: Float = 14
    static let danceFloorDepth: Float = 10

    // Player starts on the south edge of the dance
    // floor facing the DJ stage.
    static let playerSpawn = SIMD3<Float>(0, 0, 4.8)

    /// Wander targets in open walkway, clear of every
    /// collider in VenueLayout.club: dance floor, west
    /// walkway by the bar, east walkway west of the VIP
    /// rope, south walkway north of the south rope.
    /// First seven are dance floor spots for regulars.
    static let waypoints: [SIMD3<Float>] = [
        SIMD3<Float>(-4, 0, -4), SIMD3<Float>(4, 0, -4),
        SIMD3<Float>(-4, 0, 0), SIMD3<Float>(4, 0, 0),
        SIMD3<Float>(0, 0, -2), SIMD3<Float>(-2, 0, 1.5),
        SIMD3<Float>(2, 0, 1.5),
        SIMD3<Float>(-14.6, 0, -5), SIMD3<Float>(-14.6, 0, 5),
        SIMD3<Float>(-12.5, 0, 0), SIMD3<Float>(10.4, 0, -6),
        SIMD3<Float>(10.4, 0, 6), SIMD3<Float>(-3.5, 0, -7.8),
        SIMD3<Float>(3.5, 0, -7.8), SIMD3<Float>(-8, 0, 8.6),
        SIMD3<Float>(8, 0, 8.6), SIMD3<Float>(0, 0, 8.6)
    ]

    /// Sign girls loop the dance floor border in order,
    /// board overhead with two hands the whole way.
    /// East lane x 10.8 is west of the VIP rope and
    /// clear of dancer platforms and urns. West lane
    /// x -12.8 clears the high tables at x -11. North lane
    /// z -7.6 is south of the platforms and stage.
    static let signLoop: [SIMD3<Float>] = [
        SIMD3<Float>(0, 0, 4.8),
        SIMD3<Float>(10.8, 0, 3),
        SIMD3<Float>(10.8, 0, -7.6),
        SIMD3<Float>(0, 0, -7.6),
        SIMD3<Float>(-12.8, 0, -7.6),
        SIMD3<Float>(-12.8, 0, 3)
    ]

    struct JobZone {
        let anchor: SIMD3<Float>
        let radius: Float
    }

    static let djJobZone = JobZone(
        anchor: SIMD3<Float>(0, 0, -8.4), radius: 3.0)
    static let barJobZone = JobZone(
        anchor: SIMD3<Float>(-14.6, 0, 0), radius: 3.6)
    static let bottleJobZone = JobZone(
        anchor: SIMD3<Float>(10.4, 0, 0), radius: 3.6)

    /// Bottle service route in open walkway: dance
    /// floor, bar front, south walkway, VIP rope front.
    static let bottleRoute: [(position: SIMD3<Float>, label: String)] = [
        (SIMD3<Float>(0, 0, 2.5), "Dance floor"),
        (SIMD3<Float>(-14.6, 0, 4), "Bar front"),
        (SIMD3<Float>(-8, 0, 8.6), "South walkway"),
        (SIMD3<Float>(8, 0, 8.6), "South VIP"),
        (SIMD3<Float>(10.4, 0, -4), "VIP tables")
    ]
}
