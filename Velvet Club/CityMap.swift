//
//  CityMap.swift
//  Velvet City
//
//  Extended 3,600 x 2,600 m (~9.36 km^2) real-scale Miami
//  world driven by miami-world.json (generated from
//  OpenStreetMap / 1:1 Miami geography via
//  tools/build_miami_map.py).
//
//  Districts: Wynwood, Midtown, Downtown & Velvet Strip,
//  Bayfront Park, Brickell (south of the Miami River),
//  Biscayne Bay with MacArthur I-395 & Venetian Causeways,
//  Watson / Star / Venetian Islands, and South Beach
//  (Alton Rd, Washington Ave, Collins Ave, Ocean Drive,
//  Lummus Park, and the Atlantic Ocean).
//
//  App coordinates: x east, z south, y up. North is -z.
//  Origin (0, 0) stays anchored at Velvet Club on Biscayne Blvd.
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
    case brickell
    case wynwood
    case causeway
    case islands
    case southBeach
    case edgewater
    case designDistrict
    case littleHaiti
    case midBeach
    case littleHavana
    case marlinsPark
    case coralGables
    case theRoads
    case mia
    case overtown
    case civicCenter
    case allapattah
    case flagami
    case coconutGrove
    case vizcaya
    case virginiaKey
    case keyBiscayne
    case fisherIsland
    case southMiami
    case pinecrest
    case kendall

    var displayName: String {
        switch self {
        case .boulevard: return "Biscayne Blvd · Velvet Strip"
        case .diningRow: return "Downtown Dining Plaza"
        case .stadium: return "Velvet Arena · Bayside"
        case .plaza: return "Bayfront Park"
        case .motorRow: return "Brickell Bayfront"
        case .styleDistrict: return "Midtown Miami"
        case .northRing: return "Wynwood Arts"
        case .southRing: return "Ocean Drive"
        case .beachfront: return "South Beach"
        case .downtown: return "Downtown Miami"
        case .brickell: return "Brickell Financial"
        case .wynwood: return "Wynwood"
        case .causeway: return "MacArthur Causeway I-395"
        case .islands: return "Star & Watson Islands"
        case .southBeach: return "South Beach · Collins Ave"
        case .edgewater: return "Edgewater"
        case .designDistrict: return "Miami Design District"
        case .littleHaiti: return "Little Haiti"
        case .midBeach: return "Mid-Beach"
        case .littleHavana: return "Little Havana · Calle Ocho"
        case .marlinsPark: return "loanDepot Park · Marlins"
        case .coralGables: return "Coral Gables"
        case .theRoads: return "The Roads"
        case .mia: return "Miami International Airport"
        case .overtown: return "Overtown"
        case .civicCenter: return "Civic Center · Health District"
        case .allapattah: return "Allapattah"
        case .flagami: return "Flagami"
        case .coconutGrove: return "Coconut Grove"
        case .vizcaya: return "Vizcaya Museum & Gardens"
        case .virginiaKey: return "Virginia Key"
        case .keyBiscayne: return "Key Biscayne"
        case .fisherIsland: return "Fisher Island"
        case .southMiami: return "South Miami"
        case .pinecrest: return "Pinecrest"
        case .kendall: return "Kendall"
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

/// Walk-in dining venue geometry (v77). The Mint
/// cafe/restaurant USDZ in the server pack are native
/// ~1.9 m models; uniformScale brings each to full lot
/// size with authored proportions intact. Width, depth
/// and height are the resulting metres. The door is the
/// centre of the south (plaza) front; the order counter
/// stands inside near the back wall.
struct DiningVenueGeometry: Sendable {
    let asset: String
    let uniformScale: Float
    let width: Float
    let depth: Float
    let height: Float

    func doorPoint(centre: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3<Float>(centre.x, 0, centre.z + depth * 0.5)
    }

    func counterPoint(centre: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3<Float>(centre.x, 0,
                     centre.z - depth * 0.5 + 5)
    }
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

struct CityNSRoad: Sendable {
    let x: Float
    let minZ: Float
    let maxZ: Float
    let halfWidth: Float
    let name: String

    var rect: CityRect {
        CityRect(minX: x - halfWidth, maxX: x + halfWidth,
                 minZ: minZ, maxZ: maxZ)
    }
}

struct CityRoadPolyline: Sendable {
    let name: String
    let kind: String
    let halfWidth: Float
    let points: [SIMD2<Float>]
    let bounds: CityRect

    init(name: String, kind: String, halfWidth: Float, points: [SIMD2<Float>]) {
        self.name = name
        self.kind = kind
        self.halfWidth = halfWidth
        self.points = points
        var minX: Float = .greatestFiniteMagnitude
        var maxX: Float = -.greatestFiniteMagnitude
        var minZ: Float = .greatestFiniteMagnitude
        var maxZ: Float = -.greatestFiniteMagnitude
        for p in points {
            minX = min(minX, p.x)
            maxX = max(maxX, p.x)
            minZ = min(minZ, p.y)
            maxZ = max(maxZ, p.y)
        }
        let pad = halfWidth + 4.5
        if points.isEmpty {
            self.bounds = CityRect(minX: 0, maxX: 0, minZ: 0, maxZ: 0)
        } else {
            self.bounds = CityRect(
                minX: minX - pad, maxX: maxX + pad,
                minZ: minZ - pad, maxZ: maxZ + pad)
        }
    }

    /// Shortest horizontal distance from `(x, z)` to this polyline's centerline.
    func distanceToCenterline(x: Float, z: Float) -> Float {
        guard points.count >= 2 else { return .greatestFiniteMagnitude }
        let q = SIMD2<Float>(x, z)
        var bestSq: Float = .greatestFiniteMagnitude
        for i in 0..<(points.count - 1) {
            let a = points[i]
            let b = points[i + 1]
            let ab = b - a
            let lenSq = simd_length_squared(ab)
            let t: Float = lenSq > 1e-5
                ? max(0, min(1, simd_dot(q - a, ab) / lenSq))
                : 0
            let proj = a + ab * t
            let dSq = simd_distance_squared(q, proj)
            if dSq < bestSq { bestSq = dSq }
        }
        return sqrt(bestSq)
    }

    var totalLength: Float {
        guard points.count >= 2 else { return 0 }
        var sum: Float = 0
        for i in 0..<(points.count - 1) {
            sum += simd_distance(points[i], points[i + 1])
        }
        return sum
    }

    /// Arc-length sample: position and unit tangent at
    /// distance `s` from the first point (clamped).
    func sample(at s: Float)
        -> (position: SIMD2<Float>, tangent: SIMD2<Float>) {
        guard points.count >= 2 else {
            return (points.first ?? SIMD2<Float>(0, 0),
                    SIMD2<Float>(1, 0))
        }
        var remaining = max(0, s)
        for i in 0..<(points.count - 1) {
            let a = points[i]
            let b = points[i + 1]
            let segLen = simd_distance(a, b)
            if remaining <= segLen || i == points.count - 2 {
                let t = segLen > 0.0001
                    ? min(1, remaining / segLen) : 0
                let tangent = segLen > 0.0001
                    ? (b - a) / segLen : SIMD2<Float>(1, 0)
                return (a + (b - a) * t, tangent)
            }
            remaining -= segLen
        }
        return (points[points.count - 1], SIMD2<Float>(1, 0))
    }

    /// Arc length of the nearest centreline point.
    func nearestArcLength(x: Float, z: Float) -> Float {
        guard points.count >= 2 else { return 0 }
        let q = SIMD2<Float>(x, z)
        var bestSq: Float = .greatestFiniteMagnitude
        var bestS: Float = 0
        var walked: Float = 0
        for i in 0..<(points.count - 1) {
            let a = points[i]
            let b = points[i + 1]
            let ab = b - a
            let lenSq = simd_length_squared(ab)
            let t: Float = lenSq > 1e-5
                ? max(0, min(1, simd_dot(q - a, ab) / lenSq))
                : 0
            let dSq = simd_distance_squared(q, a + ab * t)
            if dSq < bestSq {
                bestSq = dSq
                bestS = walked + sqrt(lenSq) * t
            }
            walked += sqrt(lenSq)
        }
        return bestS
    }
}

/// Polygon land/water (shorelines, river bends, canals).
struct CityPolygon: Sendable {
    let name: String
    let kind: String
    let points: [SIMD2<Float>]
    let bounds: CityRect

    init(name: String, kind: String, points: [SIMD2<Float>]) {
        self.name = name
        self.kind = kind
        self.points = points
        var minX: Float = .greatestFiniteMagnitude
        var maxX: Float = -.greatestFiniteMagnitude
        var minZ: Float = .greatestFiniteMagnitude
        var maxZ: Float = -.greatestFiniteMagnitude
        for p in points {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minZ = min(minZ, p.y); maxZ = max(maxZ, p.y)
        }
        self.bounds = points.isEmpty
            ? CityRect(minX: 0, maxX: 0, minZ: 0, maxZ: 0)
            : CityRect(minX: minX, maxX: maxX,
                       minZ: minZ, maxZ: maxZ)
    }

    func contains(x: Float, z: Float) -> Bool {
        guard points.count >= 3,
              bounds.contains(x: x, z: z) else { return false }
        var inside = false
        var j = points.count - 1
        for i in points.indices {
            let a = points[i]
            let b = points[j]
            if (a.y > z) != (b.y > z) {
                let crossX = a.x + (z - a.y)
                    / (b.y - a.y) * (b.x - a.x)
                if x < crossX { inside.toggle() }
            }
            j = i
        }
        return inside
    }

    /// Nearest boundary point, for water push-out.
    func nearestBoundary(x: Float, z: Float) -> SIMD2<Float> {
        let q = SIMD2<Float>(x, z)
        var best = points.first ?? q
        var bestSq: Float = .greatestFiniteMagnitude
        guard points.count >= 2 else { return best }
        for i in points.indices {
            let a = points[i]
            let b = points[(i + 1) % points.count]
            let ab = b - a
            let lenSq = simd_length_squared(ab)
            let t: Float = lenSq > 1e-5
                ? max(0, min(1, simd_dot(q - a, ab) / lenSq))
                : 0
            let proj = a + ab * t
            let dSq = simd_distance_squared(q, proj)
            if dSq < bestSq { bestSq = dSq; best = proj }
        }
        return best
    }
}

/// Capsule land (causeway/bridge deck along a segment).
struct CityCapsule: Sendable {
    let name: String
    let kind: String
    let a: SIMD2<Float>
    let b: SIMD2<Float>
    let halfWidth: Float

    func distance(x: Float, z: Float) -> Float {
        let q = SIMD2<Float>(x, z)
        let ab = b - a
        let lenSq = simd_length_squared(ab)
        let t: Float = lenSq > 1e-5
            ? max(0, min(1, simd_dot(q - a, ab) / lenSq)) : 0
        return simd_distance(q, a + ab * t)
    }

    func contains(x: Float, z: Float) -> Bool {
        distance(x: x, z: z) <= halfWidth
    }
}

struct CityLot: Sendable {
    let minX: Float
    let maxX: Float
    let minZ: Float
    let maxZ: Float
    let height: Float
    let style: CityLotStyle
    var district: String = ""
    var yaw: Float? = nil
}

enum CityLotStyle: Sendable {
    case deco
    case downtown
    case brick
    case club
    case venue
}

enum CityMap {

    static let manifest: MiamiWorldManifest = MiamiWorldLoader.shared

    /// Bump when the world coordinate frame changes so legacy
    /// diorama sceneOps from older packs do not litter new roads.
    static let worldRevision: Int = 2

    static let minX: Float = manifest.bounds.minX
    static let maxX: Float = manifest.bounds.maxX
    static let minZ: Float = manifest.bounds.minZ
    static let maxZ: Float = manifest.bounds.maxZ
    static let width: Float = maxX - minX
    static let depth: Float = maxZ - minZ
    static let chunkSize: Float = manifest.bounds.chunkSize

    static let cameraMinX: Float = minX - 16
    static let cameraMaxX: Float = maxX + 16
    static let cameraMinZ: Float = minZ - 16
    static let cameraMaxZ: Float = maxZ + 16

    static let fillMinX: Float = minX
    static let fillMaxX: Float = maxX
    static let fillMinZ: Float = minZ
    static let fillMaxZ: Float = maxZ

    static let railingInset: Float = 2.0

    /// Flagship 4-lane Biscayne Blvd / Velvet Strip continuing east across
    /// MacArthur Causeway I-395 straight into 5th St South Beach.
    static let boulevard: CityRect = {
        if let first = manifest.eastWestRoads.first {
            return CityRect(minX: first.minX, maxX: first.maxX,
                            minZ: first.minZ, maxZ: first.maxZ)
        }
        return CityRect(minX: -1140, maxX: 2100, minZ: 4.2, maxZ: 16.8)
    }()

    static let boulevardNorthWalk = CityRect(
        minX: boulevard.minX, maxX: boulevard.maxX,
        minZ: -1.6, maxZ: boulevard.minZ)
    static let boulevardSouthWalk = CityRect(
        minX: boulevard.minX, maxX: boulevard.maxX,
        minZ: boulevard.maxZ, maxZ: 23.4)

    static let waterRects: [CityRect] = manifest.waterRects.map {
        CityRect(minX: $0.minX, maxX: $0.maxX, minZ: $0.minZ, maxZ: $0.maxZ)
    }

    static let parks: [CityRect] = manifest.parks.map {
        CityRect(minX: $0.minX, maxX: $0.maxX, minZ: $0.minZ, maxZ: $0.maxZ)
    }

    static let beaches: [CityRect] = manifest.beaches.map {
        CityRect(minX: $0.minX, maxX: $0.maxX, minZ: $0.minZ, maxZ: $0.maxZ)
    }

    static let promenades: [CityRect] = manifest.promenades.map {
        CityRect(minX: $0.minX, maxX: $0.maxX, minZ: $0.minZ, maxZ: $0.maxZ)
    }

    /// Primary named zones kept for backwards compatibility with
    /// existing audio, minimap, HUD, and mission code.
    static let beach: CityRect = beaches.first
        ?? CityRect(minX: 2166, maxX: 2255, minZ: -1260, maxZ: 920)
    static let ocean: CityRect = {
        if let hit = manifest.waterRects.first(where: { $0.kind == "ocean" }) {
            return CityRect(minX: hit.minX, maxX: hit.maxX,
                            minZ: hit.minZ, maxZ: hit.maxZ)
        }
        return CityRect(minX: 2255, maxX: 2400, minZ: -1300, maxZ: 1300)
    }()
    /// Biscayne Bay (between Mainland Miami X=250 and South Beach X=1460).
    static let bay: CityRect = {
        if let hit = manifest.waterRects.first(where: { $0.kind == "bay" }) {
            return CityRect(minX: hit.minX, maxX: hit.maxX,
                            minZ: hit.minZ, maxZ: hit.maxZ)
        }
        return CityRect(minX: 250, maxX: 1460, minZ: -1300, maxZ: 1300)
    }()
    /// Miami River channel separating Downtown from Brickell.
    static let canal: CityRect = {
        if let hit = manifest.waterRects.first(where: { $0.kind == "river" }) {
            return CityRect(minX: hit.minX, maxX: hit.maxX,
                            minZ: hit.minZ, maxZ: hit.maxZ)
        }
        return CityRect(minX: -1200, maxX: 260, minZ: 264, maxZ: 336)
    }()
    static let promenade: CityRect = promenades.first
        ?? CityRect(minX: 2096, maxX: 2106, minZ: -1140, maxZ: 880)
    static let park: CityRect = parks.first
        ?? CityRect(minX: 80, maxX: 236, minZ: 36, maxZ: 214)
    static let diningCourt = CityRect(
        minX: -288, maxX: -150, minZ: -430, maxZ: -240)
    static let downtownPlaza = CityRect(
        minX: -130, maxX: 52, minZ: -200, maxZ: -50)

    /// Dining Row pickup used by Quick Delivery.
    static let deliveryPickup = SIMD3<Float>(-215, 0, -370)

    static let deliveryDropoffs: [(id: String, name: String,
                                   position: SIMD3<Float>,
                                   reward: Int)] = [
        ("club", "Velvet Club", SIMD3<Float>(0, 0, 1.6), 45),
        ("plaza", "Bayfront Park", SIMD3<Float>(158, 0, 125), 55),
        ("stadium", "Velvet Arena", SIMD3<Float>(144, 0, -250), 70),
        ("brickell", "Brickell Financial", SIMD3<Float>(-40, 0, 620), 95),
        ("beach", "South Beach Ocean Dr", SIMD3<Float>(2088, 0, -120), 180)
    ]

    static let plazaDanceCentre = SIMD3<Float>(158, 0, 125)
    static let plazaDanceRadius: Float = 22
    static let arenaCheerSpot = SIMD3<Float>(144, 0, -248)
    static let arenaCheerRadius: Float = 14

    static let venues: [CityVenueSpot] = manifest.venues.map { v in
        CityVenueSpot(
            id: v.id, name: v.name, prompt: v.prompt,
            buildingCentre: SIMD3<Float>(v.bx, 0, v.bz),
            counter: SIMD3<Float>(v.cx, 0, v.cz),
            yaw: v.yaw,
            district: CityDistrict(rawValue: v.district) ?? .downtown)
    }

    static let pins: [CityPin] = manifest.pins.map { p in
        CityPin(
            id: p.id, name: p.name,
            position: SIMD3<Float>(p.x, 0, p.z),
            kind: CityPinKind(rawValue: p.kind) ?? .plaza)
    }

    static let signposts: [CitySignpost] = manifest.signposts.map { s in
        CitySignpost(
            position: SIMD3<Float>(s.x, 0, s.z),
            yaw: s.yaw,
            title: s.title)
    }

    static let eastWestRoads: [CityRect] = manifest.eastWestRoads.map {
        CityRect(minX: $0.minX, maxX: $0.maxX, minZ: $0.minZ, maxZ: $0.maxZ)
    }

    static let northSouthRoads: [CityNSRoad] = manifest.northSouthRoads.map {
        CityNSRoad(x: $0.x, minZ: $0.minZ, maxZ: $0.maxZ,
                   halfWidth: $0.halfWidth, name: $0.name ?? "Avenue")
    }

    static let northSouthCentres: [Float] = northSouthRoads.map(\.x)
    static let northSouthHalfWidth: Float = 7.2

    static let roadPolylines: [CityRoadPolyline] = (manifest.roadPolylines ?? []).compactMap { spec in
        let pts = spec.points.compactMap { pair -> SIMD2<Float>? in
            guard pair.count >= 2 else { return nil }
            return SIMD2<Float>(pair[0], pair[1])
        }
        guard pts.count >= 2 else { return nil }
        return CityRoadPolyline(
            name: spec.name ?? "Miami Road",
            kind: spec.kind ?? "arterial",
            halfWidth: max(3.5, spec.halfWidth),
            points: pts)
    }

    static let skylineTowers: [MiamiWorldManifest.SkylineTowerSpec] =
        manifest.skylineTowers

    static let lots: [CityLot] = manifest.lots.map { l in
        let style: CityLotStyle
        switch l.style {
        case "club": style = .club
        case "downtown": style = .downtown
        case "brick": style = .brick
        case "venue": style = .venue
        default: style = .deco
        }
        return CityLot(
            minX: l.minX, maxX: l.maxX,
            minZ: l.minZ, maxZ: l.maxZ,
            height: l.height, style: style,
            district: l.district ?? "", yaw: l.yaw)
    }

    /// Walkable and drivable land (Mainland Downtown/Wynwood, Brickell,
    /// South Beach, Watson/Star/Venetian Islands, and every causeway
    /// and river bridge deck). Water edges outside these rectangles
    /// naturally bound movement without invisible walls on dry land.
    static let waterPolygons: [CityPolygon] =
        (manifest.waterPolygons ?? []).compactMap { spec in
            let pts = spec.points.compactMap {
                pair -> SIMD2<Float>? in
                guard pair.count >= 2 else { return nil }
                return SIMD2<Float>(pair[0], pair[1])
            }
            guard pts.count >= 3 else { return nil }
            return CityPolygon(
                name: spec.name ?? "Water",
                kind: spec.kind ?? "water", points: pts)
        }

    static let landPolygons: [CityPolygon] =
        (manifest.landPolygons ?? []).compactMap { spec in
            let pts = spec.points.compactMap {
                pair -> SIMD2<Float>? in
                guard pair.count >= 2 else { return nil }
                return SIMD2<Float>(pair[0], pair[1])
            }
            guard pts.count >= 3 else { return nil }
            return CityPolygon(
                name: spec.name ?? "Land",
                kind: spec.kind ?? "mainland", points: pts)
        }

    static let capsuleAreas: [CityCapsule] =
        (manifest.capsuleAreas ?? []).map { spec in
            CityCapsule(
                name: spec.name ?? "Deck",
                kind: spec.kind ?? "bridge",
                a: SIMD2<Float>(spec.ax, spec.az),
                b: SIMD2<Float>(spec.bx, spec.bz),
                halfWidth: max(2, spec.halfWidth))
        }

    /// Lots bucketed by chunk coord (ix, iz packed),
    /// so chunk builds never scan the whole city.
    static let lotsByChunk: [Int: [CityLot]] = {
        var buckets: [Int: [CityLot]] = [:]
        for lot in lots {
            let cx = (lot.minX + lot.maxX) * 0.5
            let cz = (lot.minZ + lot.maxZ) * 0.5
            let ix = Int(floor((cx - minX) / chunkSize))
            let iz = Int(floor((cz - minZ) / chunkSize))
            buckets[ix * 4096 + iz, default: []].append(lot)
        }
        return buckets
    }()

    static func lots(inChunkAt origin: SIMD3<Float>)
        -> [CityLot] {
        let ix = Int(floor((origin.x - minX) / chunkSize))
        let iz = Int(floor((origin.z - minZ) / chunkSize))
        return lotsByChunk[ix * 4096 + iz] ?? []
    }

    /// Lots in the 3x3 chunks around a point, for
    /// prop clearance without a whole-city scan.
    static func lots(near x: Float, z: Float)
        -> [CityLot] {
        let ix = Int(floor((x - minX) / chunkSize))
        let iz = Int(floor((z - minZ) / chunkSize))
        var out: [CityLot] = []
        for dx in -1...1 {
            for dz in -1...1 {
                out += lotsByChunk[
                    (ix + dx) * 4096 + (iz + dz)] ?? []
            }
        }
        return out
    }

    static let districtZones:
        [MiamiWorldManifest.DistrictZoneSpec] =
        (manifest.districtZones ?? []).sorted {
            ($0.priority ?? 0) > ($1.priority ?? 0)
        }

    static let landAreas: [WalkArea] = {
        var areas = manifest.landAreas.map {
            WalkArea(minX: $0.minX, maxX: $0.maxX,
                     minZ: $0.minZ, maxZ: $0.maxZ)
        }
        for poly in landPolygons {
            areas.append(WalkArea(
                minX: poly.bounds.minX, maxX: poly.bounds.maxX,
                minZ: poly.bounds.minZ, maxZ: poly.bounds.maxZ,
                polygon: poly.points))
        }
        for cap in capsuleAreas {
            areas.append(WalkArea(
                minX: min(cap.a.x, cap.b.x) - cap.halfWidth,
                maxX: max(cap.a.x, cap.b.x) + cap.halfWidth,
                minZ: min(cap.a.y, cap.b.y) - cap.halfWidth,
                maxZ: max(cap.a.y, cap.b.y) + cap.halfWidth,
                capsuleA: cap.a, capsuleB: cap.b,
                capsuleHalfWidth: cap.halfWidth))
        }
        return areas
    }()

    static let walkAreas: [WalkArea] = landAreas

    /// Footprints of the outer world boundary railings.
    static let perimeterRailColliders: [Collider] = {
        let railMinX = minX + railingInset
        let railMaxX = maxX - railingInset
        let railMinZ = minZ + railingInset
        let railMaxZ = maxZ - railingInset
        return [
            .box(minX: railMinX, maxX: railMaxX,
                 minZ: railMinZ - 0.2, maxZ: railMinZ + 0.2),
            .box(minX: railMinX, maxX: railMaxX,
                 minZ: railMaxZ - 0.2, maxZ: railMaxZ + 0.2),
            .box(minX: railMinX - 0.2, maxX: railMinX + 0.2,
                 minZ: railMinZ, maxZ: railMaxZ),
            .box(minX: railMaxX - 0.2, maxX: railMaxX + 0.2,
                 minZ: railMinZ, maxZ: railMaxZ)
        ]
    }()

    static let worldColliders: [Collider] = {
        var boxes: [Collider] = perimeterRailColliders
        for venue in venues where venue.id != "arena" {
            boxes.append(.box(
                minX: venue.counter.x - 2.3,
                maxX: venue.counter.x + 2.3,
                minZ: venue.counter.z - 0.55,
                maxZ: venue.counter.z + 0.55))
        }
        for post in signposts {
            boxes.append(.circle(
                x: post.position.x, z: post.position.z,
                radius: 0.22))
        }
        return boxes
    }()

    static let expansionColliders: [Collider] = worldColliders
    static let cameraBlockers: [Collider] = []

    /// Distributed street light anchors along major Miami corridors.
    static let lightAnchors: [SIMD3<Float>] = {
        var anchors: [SIMD3<Float>] = []
        var x: Float = -1080
        while x <= 2080 {
            anchors.append(SIMD3<Float>(x, 6.0, 1.2))
            anchors.append(SIMD3<Float>(x + 24, 6.0, 20.4))
            anchors.append(SIMD3<Float>(x, 6.0, -454))
            x += 56
        }
        var z: Float = -1080
        while z <= 840 {
            anchors.append(SIMD3<Float>(2078, 6.0, z))
            anchors.append(SIMD3<Float>(1912, 6.0, z))
            anchors.append(SIMD3<Float>(-132, 6.0, z))
            z += 72
        }
        var westX: Float = -3360
        while westX <= -1180 {
            // Calle Ocho, Flagler, Coral Way / Miracle Mile
            anchors.append(SIMD3<Float>(westX, 6.0, 474))
            anchors.append(SIMD3<Float>(westX + 24, 6.0, 502))
            anchors.append(SIMD3<Float>(westX, 6.0, -226))
            anchors.append(SIMD3<Float>(westX, 6.0, 884))
            westX += 64
        }
        // South diagonals: US-1, Bayshore/Old Cutler,
        // Rickenbacker/Crandon, Grove village.
        let southAnchors: [(Float, Float)] = [
            (-420, 1480), (-680, 1600), (-950, 1740),
            (-1250, 1880), (-1600, 2020), (-1950, 2180),
            (-2350, 2380), (-2750, 2620), (-3150, 2900),
            (-360, 1480), (-520, 1620), (-620, 1880),
            (-850, 2020), (-1020, 2280), (-1180, 2580),
            (-1320, 2920), (60, 1470), (360, 1580),
            (650, 1720), (900, 1900), (1120, 2080),
            (1280, 2280), (1380, 2480), (1450, 2700),
            (1480, 2920), (1520, 3120), (-640, 1560),
            (-700, 1600), (-260, 1380), (1600, 3260)
        ]
        for (ax, az) in southAnchors {
            anchors.append(SIMD3<Float>(ax + 10, 6.0, az + 10))
            anchors.append(SIMD3<Float>(ax - 10, 6.0, az - 10))
        }
        // Every district: anchors sampled off the
        // manifest roads themselves (sidewalk offset,
        // 128 m step) so the real-light pool has a
        // nearest lamp in the north, west and south
        // extensions, not only the core corridors
        // authored above. Sorting ~700 anchors per
        // atmosphere update is trivial.
        for road in eastWestRoads where road.width >= 240 {
            var ax = road.minX + 64
            while ax < road.maxX {
                anchors.append(SIMD3<Float>(
                    ax, 6.0, road.maxZ + 1.9))
                ax += 128
            }
        }
        for road in northSouthRoads
        where road.maxZ - road.minZ >= 240 {
            var az = road.minZ + 64
            while az < road.maxZ {
                anchors.append(SIMD3<Float>(
                    road.x + road.halfWidth + 1.9, 6.0, az))
                az += 128
            }
        }
        for poly in roadPolylines where poly.kind != "runway" {
            for point in poly.points {
                anchors.append(SIMD3<Float>(
                    point.x + poly.halfWidth + 1.9,
                    6.0, point.y))
            }
        }
        for venue in venues {
            anchors.append(SIMD3<Float>(
                venue.counter.x, 3.8, venue.counter.z))
        }
        anchors.append(SIMD3<Float>(plazaDanceCentre.x, 4.5, plazaDanceCentre.z))
        return anchors
    }()

    static func isRoad(x: Float, z: Float) -> Bool {
        for road in eastWestRoads where road.contains(x: x, z: z) {
            return true
        }
        for road in northSouthRoads
        where z >= road.minZ && z <= road.maxZ
            && abs(x - road.x) <= road.halfWidth {
            return true
        }
        for poly in roadPolylines where poly.bounds.contains(x: x, z: z) {
            if poly.distanceToCenterline(x: x, z: z) <= poly.halfWidth {
                return true
            }
        }
        return false
    }

    static func isSidewalk(x: Float, z: Float) -> Bool {
        if isRoad(x: x, z: z) || isWater(x: x, z: z) { return false }
        for prom in promenades where prom.contains(x: x, z: z) {
            return true
        }
        if boulevardNorthWalk.contains(x: x, z: z)
            || boulevardSouthWalk.contains(x: x, z: z) {
            return true
        }
        for road in eastWestRoads {
            if x >= road.minX && x <= road.maxX
                && z >= road.minZ - 3.8 && z <= road.maxZ + 3.8 {
                return true
            }
        }
        for road in northSouthRoads {
            if z >= road.minZ && z <= road.maxZ
                && abs(x - road.x) <= road.halfWidth + 3.6 {
                return true
            }
        }
        for poly in roadPolylines where poly.bounds.contains(x: x, z: z) {
            if poly.distanceToCenterline(x: x, z: z) <= poly.halfWidth + 3.6 {
                return true
            }
        }
        return isPark(x: x, z: z)
            || diningCourt.contains(x: x, z: z)
            || downtownPlaza.contains(x: x, z: z)
    }

    /// True if (x, z) lies on one of the named islands inside Biscayne Bay.
    static func isIsland(x: Float, z: Float) -> Bool {
        for area in manifest.landAreas where area.kind == "island" {
            if x >= area.minX && x <= area.maxX
                && z >= area.minZ && z <= area.maxZ {
                return true
            }
        }
        for poly in landPolygons where poly.kind == "island" {
            if poly.contains(x: x, z: z) { return true }
        }
        return false
    }

    /// True if (x, z) lies on an over-water causeway or river bridge deck.
    static func isBridge(x: Float, z: Float) -> Bool {
        for area in manifest.landAreas
        where area.kind == "causeway" || area.kind == "bridge" {
            if x >= area.minX && x <= area.maxX
                && z >= area.minZ && z <= area.maxZ {
                return true
            }
        }
        for cap in capsuleAreas
        where cap.kind == "causeway" || cap.kind == "bridge" {
            if cap.contains(x: x, z: z) { return true }
        }
        return false
    }

    /// Dry land: rect/polygon/capsule land, minus water
    /// polygons, plus bridge decks over the cut. This is
    /// the subtraction rule movement and routing share.
    static func isLand(x: Float, z: Float) -> Bool {
        if isBridge(x: x, z: z) { return true }
        for poly in waterPolygons
        where poly.contains(x: x, z: z) {
            return false
        }
        for area in manifest.landAreas {
            if x >= area.minX && x <= area.maxX
                && z >= area.minZ && z <= area.maxZ {
                return true
            }
        }
        for poly in landPolygons
        where poly.contains(x: x, z: z) {
            return true
        }
        for cap in capsuleAreas
        where cap.contains(x: x, z: z) {
            return true
        }
        return false
    }

    struct BridgeSpan: Sendable {
        let minX: Float
        let maxX: Float
        let minZ: Float
        let maxZ: Float
        let alongX: Bool
        let apexHeight: Float
    }

    /// Elevated C1 cosine-arch bridge spans across Biscayne Bay & the Miami River.
    /// Uses h(u) = H * sin^2(pi * u) so both height and slope are 0 at each abutment
    /// (zero bump onto ramps) and peak cleanly over shipping channels.
    static let bridgeSpans: [BridgeSpan] = {
        var spans: [BridgeSpan] = [
            // MacArthur Causeway I-395 (z = -3.5..24.5):
            // 13.5 m main cruise-channel arch + 6.5 m mid-bay + 8.5 m east-bay arches
            BridgeSpan(minX: 252, maxX: 468, minZ: -3.5, maxZ: 24.5, alongX: true, apexHeight: 13.5),
            BridgeSpan(minX: 732, maxX: 908, minZ: -3.5, maxZ: 24.5, alongX: true, apexHeight: 6.5),
            BridgeSpan(minX: 1212, maxX: 1458, minZ: -3.5, maxZ: 24.5, alongX: true, apexHeight: 8.5),
            // Venetian Causeway scenic bay arches (z = -470..-438)
            BridgeSpan(minX: 252, maxX: 498, minZ: -470, maxZ: -438, alongX: true, apexHeight: 5.5),
            BridgeSpan(minX: 752, maxX: 948, minZ: -470, maxZ: -438, alongX: true, apexHeight: 5.5),
            BridgeSpan(minX: 1212, maxX: 1458, minZ: -470, maxZ: -438, alongX: true, apexHeight: 5.5),
            // Julia Tuttle Causeway I-195 (z ~ -1760)
            BridgeSpan(minX: 300, maxX: 1400, minZ: -1780, maxZ: -1738, alongX: true, apexHeight: 9.0),
            // Little River bridges on the north avenues
            BridgeSpan(minX: -1072, maxX: -1048, minZ: -1995, maxZ: -1905, alongX: false, apexHeight: 3.0),
            BridgeSpan(minX: -832, maxX: -808, minZ: -1995, maxZ: -1905, alongX: false, apexHeight: 3.0),
            BridgeSpan(minX: -572, maxX: -548, minZ: -1995, maxZ: -1905, alongX: false, apexHeight: 3.0),
            BridgeSpan(minX: -312, maxX: -288, minZ: -1995, maxZ: -1905, alongX: false, apexHeight: 3.0),
            BridgeSpan(minX: 140, maxX: 205, minZ: -1995, maxZ: -1905, alongX: false, apexHeight: 3.0),
            // Biscayne-Brickell dogleg over the Miami River
            BridgeSpan(minX: -130, maxX: 55, minZ: 255, maxZ: 345, alongX: false, apexHeight: 4.2),
            // West NS avenues over Little River
            BridgeSpan(minX: -1462, maxX: -1438, minZ: -2005, maxZ: -1895, alongX: false, apexHeight: 3.0),
            BridgeSpan(minX: -1912, maxX: -1888, minZ: -2005, maxZ: -1895, alongX: false, apexHeight: 3.0),
            BridgeSpan(minX: -2312, maxX: -2288, minZ: -2005, maxZ: -1895, alongX: false, apexHeight: 3.0),
            BridgeSpan(minX: -2592, maxX: -2568, minZ: -2005, maxZ: -1895, alongX: false, apexHeight: 3.0),
            // West NS avenues over the Miami River bend
            BridgeSpan(minX: -1462, maxX: -1438, minZ: 167, maxZ: 283, alongX: false, apexHeight: 3.2),
            BridgeSpan(minX: -1912, maxX: -1888, minZ: 30, maxZ: 146, alongX: false, apexHeight: 3.2),
            BridgeSpan(minX: -2312, maxX: -2288, minZ: -71, maxZ: 45, alongX: false, apexHeight: 3.2),
            BridgeSpan(minX: -2592, maxX: -2568, minZ: -126, maxZ: -10, alongX: false, apexHeight: 3.2),
            // NS avenues over the Tamiami Canal
            BridgeSpan(minX: -3062, maxX: -3038, minZ: 498, maxZ: 566, alongX: false, apexHeight: 2.6),
            BridgeSpan(minX: -2592, maxX: -2568, minZ: 498, maxZ: 566, alongX: false, apexHeight: 2.6),
            BridgeSpan(minX: -2312, maxX: -2288, minZ: 498, maxZ: 566, alongX: false, apexHeight: 2.6),
            BridgeSpan(minX: -1912, maxX: -1888, minZ: 498, maxZ: 566, alongX: false, apexHeight: 2.6),
            BridgeSpan(minX: -1462, maxX: -1438, minZ: 498, maxZ: 566, alongX: false, apexHeight: 2.6),
            // NS avenues over the Coral Gables Waterway
            BridgeSpan(minX: -2592, maxX: -2568, minZ: 1108, maxZ: 1212, alongX: false, apexHeight: 2.6),
            BridgeSpan(minX: -2462, maxX: -2438, minZ: 1126, maxZ: 1230, alongX: false, apexHeight: 2.6),
            BridgeSpan(minX: -2312, maxX: -2288, minZ: 1143, maxZ: 1247, alongX: false, apexHeight: 2.6),
            // EW roads over the MIA perimeter canal
            BridgeSpan(minX: -2595, maxX: -2505, minZ: -984, maxZ: -960, alongX: true, apexHeight: 2.6),
            BridgeSpan(minX: -2595, maxX: -2505, minZ: -724, maxZ: -700, alongX: true, apexHeight: 2.6),
            BridgeSpan(minX: -2595, maxX: -2505, minZ: -224, maxZ: -200, alongX: true, apexHeight: 2.6),
            // Rickenbacker: William Powell Bridge arch
            // over the bay channel + Bear Cut Bridge.
            BridgeSpan(minX: -60, maxX: 420, minZ: 1410, maxZ: 1640, alongX: true, apexHeight: 12.0),
            BridgeSpan(minX: 1040, maxX: 1360, minZ: 2020, maxZ: 2340, alongX: true, apexHeight: 8.0),
            // South canal bridges: NS avenues over the
            // Coral Gables Canal (z ~1750) and Snapper
            // Creek, EW roads over the waterway/creek.
            BridgeSpan(minX: -1912, maxX: -1888, minZ: 1715, maxZ: 1785, alongX: false, apexHeight: 2.6),
            BridgeSpan(minX: -2312, maxX: -2288, minZ: 1715, maxZ: 1785, alongX: false, apexHeight: 2.6),
            BridgeSpan(minX: -2462, maxX: -2438, minZ: 1715, maxZ: 1785, alongX: false, apexHeight: 2.6),
            BridgeSpan(minX: -2592, maxX: -2568, minZ: 1715, maxZ: 1785, alongX: false, apexHeight: 2.6),
            BridgeSpan(minX: -1462, maxX: -1438, minZ: 2490, maxZ: 2600, alongX: false, apexHeight: 2.6),
            BridgeSpan(minX: -1912, maxX: -1888, minZ: 2420, maxZ: 2530, alongX: false, apexHeight: 2.6),
            BridgeSpan(minX: -2312, maxX: -2288, minZ: 2370, maxZ: 2480, alongX: false, apexHeight: 2.6),
            BridgeSpan(minX: -2592, maxX: -2568, minZ: 2340, maxZ: 2450, alongX: false, apexHeight: 2.6),
            BridgeSpan(minX: -3062, maxX: -3038, minZ: 2300, maxZ: 2410, alongX: false, apexHeight: 2.6),
            BridgeSpan(minX: -3312, maxX: -3288, minZ: 2280, maxZ: 2390, alongX: false, apexHeight: 2.6),
            // Island connector bridges (Watson -> Venetian West, Star -> Venetian East)
            BridgeSpan(minX: 588, maxX: 612, minZ: -322, maxZ: -148, alongX: false, apexHeight: 4.0),
            BridgeSpan(minX: 1048, maxX: 1072, minZ: -322, maxZ: -178, alongX: false, apexHeight: 4.0)
        ]
        // Miami River bridges along every core Mainland
        // N-S avenue (z = 262..338). West avenues cross
        // the river bend at their own spans above.
        for road in northSouthRoads
        where road.x <= 230 && road.x >= -1200 {
            let hw = road.halfWidth + 4.0
            spans.append(BridgeSpan(
                minX: road.x - hw, maxX: road.x + hw,
                minZ: 262, maxZ: 338,
                alongX: false, apexHeight: 4.2))
        }
        return spans
    }()

    /// Elevation in metres above sea level (y = 0) at world (x, z).
    static func bridgeHeight(x: Float, z: Float) -> Float {
        var best: Float = 0
        for span in bridgeSpans {
            guard x >= span.minX && x <= span.maxX
                    && z >= span.minZ && z <= span.maxZ else { continue }
            let u: Float
            if span.alongX {
                let len = max(1, span.maxX - span.minX)
                u = min(max((x - span.minX) / len, 0), 1)
            } else {
                let len = max(1, span.maxZ - span.minZ)
                u = min(max((z - span.minZ) / len, 0), 1)
            }
            let s = sin(Float.pi * u)
            let h = span.apexHeight * s * s
            if h > best { best = h }
        }
        return best
    }

    /// Pitch angle (radians, positive = nose up) for a vehicle at (x, z)
    /// facing unit horizontal forward vector (forwardX, forwardZ).
    static func bridgePitch(
        x: Float,
        z: Float,
        forwardX: Float,
        forwardZ: Float
    ) -> Float {
        for span in bridgeSpans {
            guard x >= span.minX && x <= span.maxX
                    && z >= span.minZ && z <= span.maxZ else { continue }
            if span.alongX {
                let len = max(1, span.maxX - span.minX)
                let u = min(max((x - span.minX) / len, 0), 1)
                let dhdx = (Float.pi * span.apexHeight / len) * sin(2 * Float.pi * u)
                return atan(dhdx * forwardX)
            } else {
                let len = max(1, span.maxZ - span.minZ)
                let u = min(max((z - span.minZ) / len, 0), 1)
                let dhdz = (Float.pi * span.apexHeight / len) * sin(2 * Float.pi * u)
                return atan(dhdz * forwardZ)
            }
        }
        return 0
    }

    /// True if (x, z) is open water (not dry land, island, or bridge).
    static func isWater(x: Float, z: Float) -> Bool {
        if isIsland(x: x, z: z) || isBridge(x: x, z: z) {
            return false
        }
        for poly in waterPolygons
        where poly.contains(x: x, z: z) {
            return true
        }
        for water in waterRects where water.contains(x: x, z: z) {
            // Land polygons carve dry shore out of the
            // coarse water rects.
            for land in landPolygons
            where land.contains(x: x, z: z) {
                return false
            }
            return true
        }
        return false
    }

    static func isOcean(x: Float, z: Float) -> Bool {
        if isIsland(x: x, z: z) { return false }
        for w in manifest.waterRects where w.kind == "ocean" {
            if x >= w.minX && x <= w.maxX && z >= w.minZ && z <= w.maxZ {
                return true
            }
        }
        return false
    }

    static func isCanal(x: Float, z: Float) -> Bool {
        if isIsland(x: x, z: z) { return false }
        for w in manifest.waterRects
        where w.kind == "bay" || w.kind == "river" {
            if x >= w.minX && x <= w.maxX && z >= w.minZ && z <= w.maxZ {
                return true
            }
        }
        return false
    }

    static func isBeach(x: Float, z: Float) -> Bool {
        for b in beaches where b.contains(x: x, z: z) {
            return true
        }
        return false
    }

    static func isPark(x: Float, z: Float) -> Bool {
        for p in parks where p.contains(x: x, z: z) {
            return true
        }
        return false
    }

    static func district(at position: SIMD3<Float>) -> CityDistrict {
        let x = position.x
        let z = position.z
        // Data-driven zones (extension districts) win over
        // the legacy core thresholds below.
        for zone in districtZones
        where x >= zone.minX && x <= zone.maxX
            && z >= zone.minZ && z <= zone.maxZ {
            if let hit = CityDistrict(rawValue: zone.id) {
                return hit
            }
        }
        // East of Biscayne Bay: South Beach / Ocean Drive / Atlantic Beach
        if x >= 2100 { return .beachfront }
        if x >= 1980 { return .southRing }
        if x >= 1460 { return .southBeach }
        // Biscayne Bay causeways & islands
        if x > 250 && x < 1460 {
            if isIsland(x: x, z: z) { return .islands }
            return .causeway
        }
        // Mainland Miami
        if z >= 336 { return .brickell }
        if park.contains(x: x, z: z) { return .plaza }
        if x > 70 && z < -220 && z > -450 { return .stadium }
        if diningCourt.contains(x: x, z: z) { return .diningRow }
        if z < -700 { return .wynwood }
        if z < -462 { return .styleDistrict }
        if abs(z - boulevard.centreZ) <= 32 && abs(x) <= 220 {
            return .boulevard
        }
        return .downtown
    }

    /// Walk-in dining geometry by venue id, nil for
    /// venues without a walk-in building (arena).
    static func diningGeometry(
        for venueID: String) -> DiningVenueGeometry? {
        switch venueID {
        case "cafe":
            return DiningVenueGeometry(
                asset: "dining-cafe-building",
                uniformScale: 13.5,
                width: 25.61, depth: 23.07, height: 24.58)
        case "bistro", "burger":
            return DiningVenueGeometry(
                asset: "dining-restaurant-building",
                uniformScale: 15,
                width: 28.74, depth: 20.66, height: 15.57)
        // Stage 4 walk-in restaurants in the new
        // districts. Same downloaded building at
        // uniform scale to each authored footprint
        // (native 1.916 x 1.038 x 1.377 m); the pack
        // no longer spawns these three heroes, so the
        // door gap, interior and counter here are the
        // only copy and never double-clip.
        case "versailles":
            return DiningVenueGeometry(
                asset: "dining-restaurant-building",
                uniformScale: 18.789,
                width: 36, depth: 25.87, height: 19.5)
        case "flagamiCafe", "noNameHarbor":
            return DiningVenueGeometry(
                asset: "dining-restaurant-building",
                uniformScale: 16.701,
                width: 32, depth: 23, height: 17.34)
        default:
            return nil
        }
    }

    /// Order prompt anchors: the manifest counter on
    /// the plaza, the building door, and the interior
    /// counter, so Order appears where a player
    /// naturally stands. Radius is pack-tunable.
    static func nearestVenue(to position: SIMD3<Float>,
                             radius: Float? = nil) -> CityVenueSpot? {
        let limit = radius ?? Float(VelvetPackStore.number(
            "venue.promptRadius", 5))
        var best: CityVenueSpot?
        var bestDistance = limit
        let here = SIMD2<Float>(position.x, position.z)
        for venue in venues {
            var anchors = [venue.counter]
            if let geo = diningGeometry(for: venue.id) {
                anchors.append(
                    geo.doorPoint(centre: venue.buildingCentre))
                anchors.append(
                    geo.counterPoint(centre: venue.buildingCentre))
            }
            for anchor in anchors {
                let d = simd_distance(
                    here, SIMD2<Float>(anchor.x, anchor.z))
                if d < bestDistance {
                    bestDistance = d
                    best = venue
                }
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

    // MARK: - Remote map labels and visibility

    static func districtLabel(_ district: CityDistrict) -> String {
        VelvetPackStore.text(
            "text.map.district.\(district.rawValue)",
            district.displayName)
    }

    static func pinLabel(_ pin: CityPin) -> String {
        VelvetPackStore.text("text.map.pin.\(pin.id)", pin.name)
    }

    static var visiblePins: [CityPin] {
        let ordered = VelvetPackStore.list(
            "map.visiblePins", pins.map(\.id))
        return ordered.compactMap { id in
            pins.first { $0.id == id }
        }.filter {
            VelvetPackStore.flag("map.pin.\($0.id).visible", true)
        }
    }

    static func venueLabel(_ venue: CityVenueSpot) -> String {
        VelvetPackStore.text("text.map.venue.\(venue.id)", venue.name)
    }

    static func venuePrompt(_ venue: CityVenueSpot) -> String {
        VelvetPackStore.text(
            "text.map.venuePrompt.\(venue.id)", venue.prompt)
    }

    static var visibleVenues: [CityVenueSpot] {
        venues.filter {
            VelvetPackStore.flag("map.venue.\($0.id).visible", true)
        }
    }

    static func signpostTitle(_ post: CitySignpost) -> String {
        VelvetPackStore.text(
            "text.map.signpost.\(post.title)", post.title)
    }

    static func deliveryDropoffLabel(id: String,
                                     bundled: String) -> String {
        VelvetPackStore.text("text.map.delivery.\(id)", bundled)
    }

    static func deliveryDropoffReward(id: String,
                                      bundled: Int) -> Int {
        VelvetPackStore.price("delivery.\(id).reward", bundled)
    }

    /// Map a world xz into 0...1 for the full-city map.
    static func normalised(_ position: SIMD3<Float>) -> SIMD2<Float> {
        SIMD2<Float>(
            (position.x - minX) / width,
            (position.z - minZ) / depth)
    }
}
