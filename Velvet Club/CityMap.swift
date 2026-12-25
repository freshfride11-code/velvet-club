//
//  CityMap.swift
//  Velvet City
//
//  Spacious 535 x 440 m coastal district grid. Walk and
//  drive on overlapping road, sidewalk, plaza, park and
//  beach rectangles. Collision footprints stay resident;
//  chunk meshes stream separately. Ocean sits on the
//  south edge so the boulevard keeps an open horizon.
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
    case beachfront
    case downtown

    var displayName: String {
        switch self {
        case .boulevard: return "Velvet Strip"
        case .diningRow: return "Dining Plaza"
        case .stadium: return "Velvet Arena"
        case .plaza: return "Palms Central Park"
        case .motorRow: return "Motor Row"
        case .styleDistrict: return "Style District"
        case .northRing: return "North Ring"
        case .southRing: return "Ocean Drive"
        case .beachfront: return "Beachfront"
        case .downtown: return "Downtown"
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
    case beach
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

struct CityRect: Sendable {
    let minX: Float
    let maxX: Float
    let minZ: Float
    let maxZ: Float

    var width: Float { maxX - minX }
    var depth: Float { maxZ - minZ }
    var centreX: Float { (minX + maxX) * 0.5 }
    var centreZ: Float { (minZ + maxZ) * 0.5 }

    func contains(x: Float, z: Float) -> Bool {
        x >= minX && x <= maxX && z >= minZ && z <= maxZ
    }
}

struct CityLot: Sendable {
    let minX: Float
    let maxX: Float
    let minZ: Float
    let maxZ: Float
    let height: Float
    let style: CityLotStyle
}

enum CityLotStyle: Sendable {
    case deco
    case downtown
    case brick
    case club
    case venue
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

    /// Velvet Strip / Ocean Drive boulevard, 4-lane.
    static let boulevard = CityRect(
        minX: -252, maxX: 252, minZ: 4.2, maxZ: 16.8)
    static let boulevardNorthWalk = CityRect(
        minX: -256, maxX: 256, minZ: -1.6, maxZ: 4.2)
    static let boulevardSouthWalk = CityRect(
        minX: -256, maxX: 256, minZ: 16.8, maxZ: 23.4)

    static let beach = CityRect(
        minX: -260, maxX: 260, minZ: 168, maxZ: 186)
    static let ocean = CityRect(
        minX: -267.5, maxX: 267.5, minZ: 186, maxZ: 220)
    static let promenade = CityRect(
        minX: -256, maxX: 256, minZ: 156, maxZ: 168)
    static let park = CityRect(
        minX: -52, maxX: 56, minZ: 36, maxZ: 112)
    static let diningCourt = CityRect(
        minX: -78, maxX: 82, minZ: -156, maxZ: -108)
    static let downtownPlaza = CityRect(
        minX: -36, maxX: 40, minZ: -78, maxZ: -36)

    /// Dining Row pickup used by Quick Delivery.
    static let deliveryPickup = SIMD3<Float>(4, 0, -112)

    static let deliveryDropoffs: [(id: String, name: String,
                                   position: SIMD3<Float>,
                                   reward: Int)] = [
        ("club", "Velvet Club", SIMD3<Float>(0, 0, 1.6), 30),
        ("stadium", "Velvet Arena", SIMD3<Float>(176, 0, -82), 40),
        ("plaza", "Palms Central Park", SIMD3<Float>(4, 0, 72), 25)
    ]

    static let plazaDanceCentre = SIMD3<Float>(4, 0, 74)
    static let plazaDanceRadius: Float = 16
    static let arenaCheerSpot = SIMD3<Float>(176, 0, -78)
    static let arenaCheerRadius: Float = 8

    static let venues: [CityVenueSpot] = [
        CityVenueSpot(
            id: "cafe", name: "Velvet Cafe", prompt: "Order",
            buildingCentre: SIMD3<Float>(-52, 0, -138),
            counter: SIMD3<Float>(-52, 0, -124.5),
            yaw: 0, district: .diningRow),
        CityVenueSpot(
            id: "bistro", name: "Velvet Bistro", prompt: "Order",
            buildingCentre: SIMD3<Float>(4, 0, -146),
            counter: SIMD3<Float>(4, 0, -132.2),
            yaw: 0, district: .diningRow),
        CityVenueSpot(
            id: "burger", name: "Velvet Burger", prompt: "Order",
            buildingCentre: SIMD3<Float>(58, 0, -138),
            counter: SIMD3<Float>(58, 0, -124.5),
            yaw: 0, district: .diningRow),
        CityVenueSpot(
            id: "arena", name: "Velvet Arena", prompt: "Buy Ticket",
            buildingCentre: SIMD3<Float>(206, 0, -128),
            counter: SIMD3<Float>(176, 0, -86),
            yaw: Float.pi, district: .stadium)
    ]

    static let pins: [CityPin] = [
        CityPin(id: "club", name: "Velvet Club",
                position: SIMD3<Float>(0, 0, -8), kind: .club),
        CityPin(id: "stadium", name: "Stadium",
                position: SIMD3<Float>(206, 0, -128), kind: .stadium),
        CityPin(id: "cafe", name: "Cafe",
                position: SIMD3<Float>(-52, 0, -138), kind: .cafe),
        CityPin(id: "restaurant", name: "Restaurant",
                position: SIMD3<Float>(4, 0, -146), kind: .restaurant),
        CityPin(id: "fastFood", name: "Fast Food",
                position: SIMD3<Float>(58, 0, -138), kind: .fastFood),
        CityPin(id: "plaza", name: "Park",
                position: SIMD3<Float>(4, 0, 74), kind: .plaza),
        CityPin(id: "beach", name: "Beach",
                position: SIMD3<Float>(0, 0, 176), kind: .beach)
    ]

    static let signposts: [CitySignpost] = [
        CitySignpost(position: SIMD3<Float>(-42, 0, -8),
                     yaw: 0, title: "DINING PLAZA"),
        CitySignpost(position: SIMD3<Float>(42, 0, -8),
                     yaw: 0, title: "STADIUM"),
        CitySignpost(position: SIMD3<Float>(-8, 0, 28),
                     yaw: Float.pi, title: "PALMS PARK"),
        CitySignpost(position: SIMD3<Float>(-128, 0, 28),
                     yaw: Float.pi, title: "DOWNTOWN"),
        CitySignpost(position: SIMD3<Float>(128, 0, 28),
                     yaw: Float.pi, title: "STYLE ROW"),
        CitySignpost(position: SIMD3<Float>(160, 0, -90),
                     yaw: -Float.pi / 2, title: "VELVET ARENA"),
        CitySignpost(position: SIMD3<Float>(8, 0, 150),
                     yaw: Float.pi, title: "BEACHFRONT")
    ]

    /// East-west avenues. Boulevard is the 4-lane strip.
    static let eastWestRoads: [CityRect] = [
        boulevard,
        CityRect(minX: -248, maxX: 248, minZ: -172, maxZ: -156),
        CityRect(minX: -244, maxX: 244, minZ: -100, maxZ: -86),
        CityRect(minX: -244, maxX: 244, minZ: 88, maxZ: 102),
        CityRect(minX: -248, maxX: 248, minZ: 140, maxZ: 154)
    ]

    /// North-south avenues, 2-lane with sidewalks.
    static let northSouthCentres: [Float] = [
        -220, -140, -60, 22, 102, 182, 236
    ]
    static let northSouthHalfWidth: Float = 7.2

    static let lots: [CityLot] = [
        // Velvet Club set back behind a red-carpet forecourt (clear of x = 22 road)
        CityLot(minX: -16, maxX: 10, minZ: -28, maxZ: -10,
                height: 14, style: .club),
        // Strip north-side blocks — 100% clear of N-S roads (-220,-140,-60,22,102,182,236 ± 11m)
        CityLot(minX: -208, maxX: -152, minZ: -30, maxZ: -10,
                height: 14, style: .deco),
        CityLot(minX: -128, maxX: -72, minZ: -30, maxZ: -10,
                height: 16, style: .deco),
        CityLot(minX: -48, maxX: -20, minZ: -30, maxZ: -10,
                height: 18, style: .deco),
        CityLot(minX: 34, maxX: 90, minZ: -30, maxZ: -10,
                height: 16, style: .deco),
        CityLot(minX: 114, maxX: 170, minZ: -30, maxZ: -10,
                height: 14, style: .deco),
        CityLot(minX: 194, maxX: 224, minZ: -30, maxZ: -10,
                height: 13, style: .deco),
        // Strip south-side blocks (set back at z >= 32, clear of Palms Park x = -52..56)
        CityLot(minX: -208, maxX: -152, minZ: 32, maxZ: 56,
                height: 12, style: .brick),
        CityLot(minX: -128, maxX: -72, minZ: 32, maxZ: 56,
                height: 14, style: .deco),
        CityLot(minX: 60, maxX: 90, minZ: 32, maxZ: 56,
                height: 13, style: .deco),
        CityLot(minX: 114, maxX: 170, minZ: 32, maxZ: 56,
                height: 15, style: .deco),
        CityLot(minX: 194, maxX: 224, minZ: 32, maxZ: 56,
                height: 12, style: .brick),
        // Downtown towers (clear of N-S roads and z = -100..-86 road)
        CityLot(minX: -208, maxX: -152, minZ: -76, maxZ: -46,
                height: 28, style: .downtown),
        CityLot(minX: -128, maxX: -72, minZ: -76, maxZ: -46,
                height: 36, style: .downtown),
        CityLot(minX: -48, maxX: 10, minZ: -76, maxZ: -48,
                height: 44, style: .downtown),
        CityLot(minX: 34, maxX: 90, minZ: -76, maxZ: -46,
                height: 34, style: .downtown),
        CityLot(minX: 114, maxX: 170, minZ: -76, maxZ: -46,
                height: 30, style: .downtown),
        CityLot(minX: -128, maxX: -72, minZ: -148, maxZ: -112,
                height: 26, style: .downtown),
        CityLot(minX: 114, maxX: 168, minZ: -148, maxZ: -112,
                height: 24, style: .downtown),
        // Dining plaza buildings sit behind the courtyard
        CityLot(minX: -48, maxX: -20, minZ: -152, maxZ: -132,
                height: 9, style: .venue),
        CityLot(minX: -12, maxX: 10, minZ: -152, maxZ: -134,
                height: 11, style: .venue),
        CityLot(minX: 38, maxX: 84, minZ: -152, maxZ: -132,
                height: 9, style: .venue),
        // Arena bowl (east of x = 182 road)
        CityLot(minX: 194, maxX: 224, minZ: -150, maxZ: -108,
                height: 18, style: .venue),
        // Outer neighbourhood & coastal villa blocks
        CityLot(minX: -208, maxX: -152, minZ: -148, maxZ: -112,
                height: 12, style: .brick),
        CityLot(minX: -208, maxX: -152, minZ: 112, maxZ: 132,
                height: 11, style: .brick),
        CityLot(minX: -128, maxX: -72, minZ: 112, maxZ: 132,
                height: 10, style: .deco),
        CityLot(minX: 34, maxX: 90, minZ: 112, maxZ: 132,
                height: 11, style: .deco),
        CityLot(minX: 114, maxX: 170, minZ: 112, maxZ: 132,
                height: 12, style: .deco),
        CityLot(minX: 194, maxX: 224, minZ: 112, maxZ: 132,
                height: 10, style: .brick)
    ]

    /// Land the player can walk: roads, sidewalks, park,
    /// dining court, beach and promenade. Ocean stays out.
    static let walkAreas: [WalkArea] = {
        var areas: [WalkArea] = [
            WalkArea(minX: -258, maxX: 258, minZ: -9.8, maxZ: 36.2),
            WalkArea(minX: -252, maxX: 252, minZ: -176, maxZ: -152),
            WalkArea(minX: -248, maxX: 248, minZ: -104, maxZ: -82),
            WalkArea(minX: -248, maxX: 248, minZ: 84, maxZ: 106),
            WalkArea(minX: -252, maxX: 252, minZ: 136, maxZ: 186),
            WalkArea(minX: park.minX, maxX: park.maxX,
                     minZ: park.minZ, maxZ: park.maxZ),
            WalkArea(minX: diningCourt.minX, maxX: diningCourt.maxX,
                     minZ: diningCourt.minZ, maxZ: diningCourt.maxZ),
            WalkArea(minX: downtownPlaza.minX, maxX: downtownPlaza.maxX,
                     minZ: downtownPlaza.minZ, maxZ: downtownPlaza.maxZ),
            WalkArea(minX: 148, maxX: 250, minZ: -168, maxZ: -64),
            WalkArea(minX: -210, maxX: -70, minZ: 108, maxZ: 136),
            WalkArea(minX: 70, maxX: 210, minZ: 108, maxZ: 136)
        ]
        for centre in northSouthCentres {
            areas.append(WalkArea(
                minX: centre - northSouthHalfWidth - 3.4,
                maxX: centre + northSouthHalfWidth + 3.4,
                minZ: -176, maxZ: 168))
        }
        return areas
    }()

    static let worldColliders: [Collider] = {
        var boxes: [Collider] = []
        func box(_ minX: Float, _ maxX: Float,
                 _ minZ: Float, _ maxZ: Float) {
            boxes.append(.box(minX: minX, maxX: maxX,
                              minZ: minZ, maxZ: maxZ))
        }
        func disc(_ x: Float, _ z: Float, _ radius: Float) {
            boxes.append(.circle(x: x, z: z, radius: radius))
        }

        for lot in lots {
            box(lot.minX, lot.maxX, lot.minZ, lot.maxZ)
        }
        for venue in venues where venue.id != "arena" {
            box(venue.counter.x - 2.6, venue.counter.x + 2.6,
                venue.counter.z - 0.7, venue.counter.z + 0.7)
        }
        box(172.4, 179.6, -87.4, -84.6)
        disc(plazaDanceCentre.x, plazaDanceCentre.z, 3.2)
        disc(168, -150, 1.1)
        disc(238, -150, 1.1)
        disc(168, -108, 1.1)
        disc(238, -108, 1.1)
        for post in signposts {
            disc(post.position.x, post.position.z, 0.22)
        }

        let railMinX = minX + railingInset
        let railMaxX = maxX - railingInset
        let railMinZ = minZ + railingInset
        let railMaxZ = ocean.minZ - 0.4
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

    static let expansionColliders: [Collider] = worldColliders

    /// Camera boom treats every building lot as solid so
    /// the lens never enters a facade or alley wall.
    static let cameraBlockers: [Collider] = {
        lots.map {
            .box(minX: $0.minX, maxX: $0.maxX,
                 minZ: $0.minZ, maxZ: $0.maxZ)
        }
    }()

    static let lightAnchors: [SIMD3<Float>] = {
        var anchors: [SIMD3<Float>] = []
        var x: Float = -248
        while x <= 248 {
            anchors.append(SIMD3<Float>(x, 5.4, 1.2))
            anchors.append(SIMD3<Float>(x + 8, 5.4, 20.4))
            anchors.append(SIMD3<Float>(x, 5.4, -93))
            anchors.append(SIMD3<Float>(x, 5.4, 95))
            anchors.append(SIMD3<Float>(x, 5.4, -164))
            anchors.append(SIMD3<Float>(x, 5.4, 147))
            x += 18
        }
        for venue in venues {
            anchors.append(SIMD3<Float>(
                venue.counter.x, 3.4, venue.counter.z))
        }
        anchors.append(SIMD3<Float>(4, 4.2, 74))
        anchors.append(SIMD3<Float>(168, 16, -150))
        anchors.append(SIMD3<Float>(238, 16, -108))
        return anchors
    }()

    static func isRoad(x: Float, z: Float) -> Bool {
        for road in eastWestRoads where road.contains(x: x, z: z) {
            return true
        }
        if z > -176 && z < 168 {
            for centre in northSouthCentres
            where abs(x - centre) <= northSouthHalfWidth {
                return true
            }
        }
        return false
    }

    static func isSidewalk(x: Float, z: Float) -> Bool {
        if isRoad(x: x, z: z) || isOcean(x: x, z: z) { return false }
        if boulevardNorthWalk.contains(x: x, z: z)
            || boulevardSouthWalk.contains(x: x, z: z)
            || promenade.contains(x: x, z: z) {
            return true
        }
        for road in eastWestRoads {
            if x >= road.minX && x <= road.maxX
                && z >= road.minZ - 3.6 && z <= road.maxZ + 3.6 {
                return true
            }
        }
        if z > -176 && z < 168 {
            for centre in northSouthCentres
            where abs(x - centre) <= northSouthHalfWidth + 3.4 {
                return true
            }
        }
        return park.contains(x: x, z: z)
            || diningCourt.contains(x: x, z: z)
            || downtownPlaza.contains(x: x, z: z)
    }

    static func isOcean(x: Float, z: Float) -> Bool {
        ocean.contains(x: x, z: z)
    }

    static func isBeach(x: Float, z: Float) -> Bool {
        beach.contains(x: x, z: z)
    }

    static func isPark(x: Float, z: Float) -> Bool {
        park.contains(x: x, z: z)
    }

    static func district(at position: SIMD3<Float>) -> CityDistrict {
        if position.z >= 156 { return .beachfront }
        if position.z > 136 { return .southRing }
        if position.z < -150 { return .northRing }
        if position.x > 148 && position.z < -60 { return .stadium }
        if diningCourt.contains(x: position.x, z: position.z)
            || position.z < -108 {
            return .diningRow
        }
        if downtownPlaza.contains(x: position.x, z: position.z)
            || (position.z < -36 && position.z > -86
                && abs(position.x) < 90) {
            return .downtown
        }
        if park.contains(x: position.x, z: position.z) {
            return .plaza
        }
        if position.z > 108 && position.x < 0 { return .motorRow }
        if position.z > 108 { return .styleDistrict }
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
