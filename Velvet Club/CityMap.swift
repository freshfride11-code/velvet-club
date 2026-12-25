//
//  CityMap.swift
//  Velvet City
//
//  Unified ~535 x 440 m district grid. Walk and drive
//  on overlapping road, plaza and venue rectangles.
//  Collision footprints stay resident; chunk meshes
//  stream separately. Outer railings sit on the true
//  city edge so a cross-street never ends in an
//  invisible wall.
//
//  App coordinates: x east, z south, y up. North is -z.
//

import Foundation
import simd

enum CityDistrict: String, Sendable, CaseIterable {
    case boulevard
    case diningRow
    case stadium
    case plaza
    case motorRow
    case styleDistrict
    case northRing
    case southRing

    var displayName: String {
        switch self {
        case .boulevard: return "Velvet Street"
        case .diningRow: return "Dining Row"
        case .stadium: return "Velvet Arena"
        case .plaza: return "Central Plaza"
        case .motorRow: return "Motor Row"
        case .styleDistrict: return "Style District"
        case .northRing: return "North Ring"
        case .southRing: return "South Ring"
        }
    }
}

struct CityPin: Sendable, Identifiable {
    let id: String
    let name: String
    let position: SIMD3<Float>
    let kind: CityPinKind
}

enum CityPinKind: String, Sendable {
    case club
    case stadium
    case cafe
    case restaurant
    case fastFood
    case plaza
}

struct CityVenueSpot: Sendable, Identifiable {
    let id: String
    let name: String
    let prompt: String
    let buildingCentre: SIMD3<Float>
    let counter: SIMD3<Float>
    let yaw: Float
    let district: CityDistrict
}

struct CitySignpost: Sendable {
    let position: SIMD3<Float>
    let yaw: Float
    let title: String
}

enum CityMap {

    static let width: Float = 535
    static let depth: Float = 440
    static let minX: Float = -267.5
    static let maxX: Float = 267.5
    static let minZ: Float = -220
    static let maxZ: Float = 220
    static let chunkSize: Float = 80

    static let cameraMinX: Float = -274
    static let cameraMaxX: Float = 274
    static let cameraMinZ: Float = -228
    static let cameraMaxZ: Float = 228

    static let fillMinX: Float = minX
    static let fillMaxX: Float = maxX
    static let fillMinZ: Float = minZ
    static let fillMaxZ: Float = maxZ

    static let railingInset: Float = 2.0

    /// Dining Row pickup used by Quick Delivery.
    static let deliveryPickup = SIMD3<Float>(4, 0, -96)

    static let deliveryDropoffs: [(id: String, name: String,
                                   position: SIMD3<Float>,
                                   reward: Int)] = [
        ("club", "Velvet Club", SIMD3<Float>(0, 0, 2.2), 30),
        ("stadium", "Velvet Arena", SIMD3<Float>(176, 0, -82), 40),
        ("plaza", "Central Plaza", SIMD3<Float>(4, 0, 50), 25)
    ]

    static let plazaDanceCentre = SIMD3<Float>(4, 0, 58)
    static let plazaDanceRadius: Float = 16
    static let arenaCheerSpot = SIMD3<Float>(176, 0, -78)
    static let arenaCheerRadius: Float = 8

    static let venues: [CityVenueSpot] = [
        CityVenueSpot(
            id: "cafe", name: "Velvet Cafe", prompt: "Order",
            buildingCentre: SIMD3<Float>(-48, 0, -118),
            counter: SIMD3<Float>(-48, 0, -108.4),
            yaw: 0, district: .diningRow),
        CityVenueSpot(
            id: "bistro", name: "Velvet Bistro", prompt: "Order",
            buildingCentre: SIMD3<Float>(8, 0, -148),
            counter: SIMD3<Float>(8, 0, -136.6),
            yaw: 0, district: .diningRow),
        CityVenueSpot(
            id: "burger", name: "Velvet Burger", prompt: "Order",
            buildingCentre: SIMD3<Float>(58, 0, -118),
            counter: SIMD3<Float>(58, 0, -108.4),
            yaw: 0, district: .diningRow),
        CityVenueSpot(
            id: "arena", name: "Velvet Arena", prompt: "Buy Ticket",
            buildingCentre: SIMD3<Float>(206, 0, -128),
            counter: SIMD3<Float>(176, 0, -86),
            yaw: Float.pi, district: .stadium)
    ]

    static let pins: [CityPin] = [
        CityPin(id: "club", name: "Velvet Club",
                position: SIMD3<Float>(0, 0, -3), kind: .club),
        CityPin(id: "stadium", name: "Stadium",
                position: SIMD3<Float>(206, 0, -128), kind: .stadium),
        CityPin(id: "cafe", name: "Cafe",
                position: SIMD3<Float>(-48, 0, -118), kind: .cafe),
        CityPin(id: "restaurant", name: "Restaurant",
                position: SIMD3<Float>(8, 0, -148), kind: .restaurant),
        CityPin(id: "fastFood", name: "Fast Food",
                position: SIMD3<Float>(58, 0, -118), kind: .fastFood),
        CityPin(id: "plaza", name: "Plaza",
                position: SIMD3<Float>(4, 0, 58), kind: .plaza)
    ]

    static let signposts: [CitySignpost] = [
        CitySignpost(position: SIMD3<Float>(-40, 0, -10),
                     yaw: 0, title: "DINING ROW"),
        CitySignpost(position: SIMD3<Float>(40, 0, -10),
                     yaw: 0, title: "STADIUM"),
        CitySignpost(position: SIMD3<Float>(-8, 0, 20),
                     yaw: Float.pi, title: "CENTRAL PLAZA"),
        CitySignpost(position: SIMD3<Float>(-120, 0, 20),
                     yaw: Float.pi, title: "MOTOR ROW"),
        CitySignpost(position: SIMD3<Float>(120, 0, 20),
                     yaw: Float.pi, title: "STYLE DISTRICT"),
        CitySignpost(position: SIMD3<Float>(160, 0, -90),
                     yaw: -Float.pi / 2, title: "VELVET ARENA")
    ]

    /// Overlapping rectangles covering every avenue,
    /// plaza, patio and district lot the player can
    /// walk or drive. Original boulevard areas stay.
    static let walkAreas: [WalkArea] = {
        var areas: [WalkArea] = [
            WalkArea(minX: -260, maxX: 260, minZ: -8.0, maxZ: 16.0),
            WalkArea(minX: -245.4, maxX: 259.4, minZ: -3.4, maxZ: 12.4),
            WalkArea(minX: -236, maxX: 236, minZ: -108, maxZ: -84),
            WalkArea(minX: -252, maxX: 252, minZ: -180, maxZ: -156),
            WalkArea(minX: -236, maxX: 236, minZ: 80, maxZ: 104),
            WalkArea(minX: -252, maxX: 252, minZ: 152, maxZ: 176),
            WalkArea(minX: -36, maxX: 44, minZ: 20, maxZ: 96),
            WalkArea(minX: -72, maxX: -24, minZ: -130, maxZ: -84),
            WalkArea(minX: -18, maxX: 34, minZ: -160, maxZ: -108),
            WalkArea(minX: 34, maxX: 82, minZ: -130, maxZ: -84),
            WalkArea(minX: 148, maxX: 250, minZ: -168, maxZ: -64),
            WalkArea(minX: -210, maxX: -36, minZ: 108, maxZ: 204),
            WalkArea(minX: 44, maxX: 210, minZ: 108, maxZ: 204)
        ]
        let northSouth: [(Float, Float)] = [
            (-224, -212), (-212, -188), (-144, -132),
            (-132, -108), (-68, -48), (-64, -52),
            (-48, -28), (28, 48), (32, 44), (70, 82),
            (108, 132), (112, 124), (150, 162),
            (188, 212), (192, 204), (230, 242)
        ]
        for span in northSouth {
            areas.append(WalkArea(
                minX: span.0, maxX: span.1,
                minZ: -180, maxZ: 176))
        }
        areas.append(contentsOf: [
            WalkArea(minX: -69.4, maxX: -46.6, minZ: 22.4, maxZ: 33.4),
            WalkArea(minX: -149.4, maxX: -126.6, minZ: 22.4, maxZ: 33.4),
            WalkArea(minX: -229.4, maxX: -206.6, minZ: 22.4, maxZ: 33.4)
        ])
        return areas
    }()

    /// Building, fountain, stadium, counter and railing
    /// footprints for the expanded districts. Boulevard
    /// USDZ furniture stays in VenueLayout.
    static let expansionColliders: [Collider] = {
        var boxes: [Collider] = []
        func box(_ minX: Float, _ maxX: Float,
                 _ minZ: Float, _ maxZ: Float) {
            boxes.append(.box(minX: minX, maxX: maxX,
                              minZ: minZ, maxZ: maxZ))
        }
        func disc(_ x: Float, _ z: Float, _ radius: Float) {
            boxes.append(.circle(x: x, z: z, radius: radius))
        }

        // Dining Row venues
        box(-64, -32, -132, -112)
        box(-50.6, -45.4, -109.2, -107.6)
        box(-6, 22, -162, -140)
        box(5.4, 10.6, -137.4, -135.8)
        box(42, 74, -132, -112)
        box(55.4, 60.6, -109.2, -107.6)

        // Stadium bowl and booth
        box(186, 236, -156, -104)
        box(172.4, 179.6, -87.4, -84.6)
        disc(168, -150, 1.1)
        disc(238, -150, 1.1)
        disc(168, -108, 1.1)
        disc(238, -108, 1.1)

        // Central plaza fountain and trees
        disc(4, 58, 3.1)
        disc(-18, 40, 0.7)
        disc(26, 40, 0.7)
        disc(-18, 78, 0.7)
        disc(26, 78, 0.7)
        box(-8.2, -5.8, 46.2, 47.0)
        box(13.8, 16.2, 46.2, 47.0)
        box(-8.2, -5.8, 68.8, 69.6)
        box(13.8, 16.2, 68.8, 69.6)

        // Motor Row and Style District shells
        box(-196, -156, 124, 148)
        box(-148, -108, 124, 148)
        box(-196, -156, 180, 200)
        box(-100, -60, 180, 200)
        box(64, 104, 124, 148)
        box(116, 156, 124, 148)
        box(64, 104, 180, 200)
        box(164, 200, 180, 200)

        // Extra dining and ring blocks so streets read solid
        box(-196, -156, -148, -124)
        box(-100, -72, -148, -124)
        box(88, 128, -148, -124)
        box(-196, -156, -204, -184)
        box(88, 128, -204, -184)
        box(-196, -148, 40, 68)
        box(88, 136, 40, 68)

        // Signpost poles
        for post in signposts {
            disc(post.position.x, post.position.z, 0.22)
        }

        // True outer railings, inset from the map edge
        let railMinX = minX + railingInset
        let railMaxX = maxX - railingInset
        let railMinZ = minZ + railingInset
        let railMaxZ = maxZ - railingInset
        box(railMinX - 0.35, railMaxX + 0.35,
            railMinZ - 0.35, railMinZ + 0.35)
        box(railMinX - 0.35, railMaxX + 0.35,
            railMaxZ - 0.35, railMaxZ + 0.35)
        box(railMinX - 0.35, railMinX + 0.35,
            railMinZ, railMaxZ)
        box(railMaxX - 0.35, railMaxX + 0.35,
            railMinZ, railMaxZ)
        return boxes
    }()

    /// Lamp and venue accent anchors for the relocating
    /// light pool. Heads stay emissive; these are only
    /// candidate world positions.
    static let lightAnchors: [SIMD3<Float>] = {
        var anchors: [SIMD3<Float>] = []
        var x: Float = -248
        while x <= 248 {
            anchors.append(SIMD3<Float>(x, 5.4, 4.25))
            anchors.append(SIMD3<Float>(x + 6, 5.4, 9.75))
            anchors.append(SIMD3<Float>(x, 5.4, -96))
            anchors.append(SIMD3<Float>(x, 5.4, 92))
            anchors.append(SIMD3<Float>(x, 5.4, -168))
            anchors.append(SIMD3<Float>(x, 5.4, 164))
            x += 16
        }
        for venue in venues {
            anchors.append(SIMD3<Float>(
                venue.counter.x, 3.4, venue.counter.z))
        }
        anchors.append(SIMD3<Float>(4, 4.2, 58))
        anchors.append(SIMD3<Float>(168, 16, -150))
        anchors.append(SIMD3<Float>(238, 16, -108))
        return anchors
    }()

    static func district(at position: SIMD3<Float>) -> CityDistrict {
        if position.z < -150 { return .northRing }
        if position.z > 150 { return .southRing }
        if position.x > 148 && position.z < -60 { return .stadium }
        if position.z < -70 { return .diningRow }
        if position.z > 108 && position.x < 0 { return .motorRow }
        if position.z > 108 { return .styleDistrict }
        if position.z > 20 && position.z < 100
            && position.x > -40 && position.x < 50 {
            return .plaza
        }
        return .boulevard
    }

    static func nearestVenue(to position: SIMD3<Float>,
                             radius: Float = 3.4) -> CityVenueSpot? {
        var best: CityVenueSpot?
        var bestDistance = radius
        let here = SIMD2<Float>(position.x, position.z)
        for venue in venues {
            let d = simd_distance(
                here, SIMD2<Float>(venue.counter.x, venue.counter.z))
            if d < bestDistance {
                bestDistance = d
                best = venue
            }
        }
        return best
    }

    static func chunkCoord(for position: SIMD3<Float>) -> (ix: Int, iz: Int) {
        let ix = Int(floor((position.x - minX) / chunkSize))
        let iz = Int(floor((position.z - minZ) / chunkSize))
        return (ix, iz)
    }

    static var chunkCountX: Int {
        Int(ceil(width / chunkSize))
    }

    static var chunkCountZ: Int {
        Int(ceil(depth / chunkSize))
    }

    static func chunkOrigin(ix: Int, iz: Int) -> SIMD3<Float> {
        SIMD3<Float>(
            minX + Float(ix) * chunkSize,
            0,
            minZ + Float(iz) * chunkSize)
    }

    static func chunkCentre(ix: Int, iz: Int) -> SIMD3<Float> {
        let origin = chunkOrigin(ix: ix, iz: iz)
        return SIMD3<Float>(
            origin.x + chunkSize * 0.5, 0,
            origin.z + chunkSize * 0.5)
    }

    static func containsChunk(ix: Int, iz: Int) -> Bool {
        ix >= 0 && iz >= 0 && ix < chunkCountX && iz < chunkCountZ
    }

    /// Map a world xz into 0...1 for the minimap.
    static func normalised(_ position: SIMD3<Float>) -> SIMD2<Float> {
        SIMD2<Float>(
            (position.x - minX) / width,
            (position.z - minZ) / depth)
    }
}
