//
//  CityFullMap.swift
//  Velvet City
//
//  Full-screen city map and waypoint routing. The map is
//  drawn from the same manifest data as the world itself
//  (CityMap bounds, land, water, roads, venues, pins), so
//  what the player sees is where things actually are.
//  Routes run A* over a graph built from the east-west
//  and north-south road centrelines and their
//  intersections, plus road polyline segments that stay
//  on land or bridge decks. World frame: x east, z south,
//  north is -z, so map y grows with z and north is up.
//

import Foundation
import SwiftUI
import simd

/// A player-set destination. Position is the reachable
/// target point (a street door, a venue counter, or the
/// tapped spot), in world coordinates.
struct MapWaypoint: Sendable, Equatable {
    let name: String
    let position: SIMD3<Float>
}

/// One tappable place on the map. Pin is where the marker
/// is drawn (venue building centre or street door, taken
/// straight from the data); target is where the route
/// ends and arrival is measured.
struct MapPlace: Identifiable {
    let id: String
    let name: String
    let pin: SIMD3<Float>
    let target: SIMD3<Float>
    let color: Color
}

enum CityMapPlaces {
    /// Street doors for the interior venues, manifest
    /// venues, and the remaining manifest pins. Pins that
    /// duplicate a door or venue (club, arena, cafe,
    /// bistro, burger) are represented by that door or
    /// venue so the marker sits on the real entrance.
    @MainActor
    static var all: [MapPlace] {
        let packPlaces = CityMapDataSource.packData.places
        if !packPlaces.isEmpty {
            return packPlaces.map { place in
                let pin = SIMD3<Float>(place.pin[0], 0, place.pin[1])
                let target = place.target.count >= 2
                    ? SIMD3<Float>(place.target[0], 0, place.target[1])
                    : pin
                let color = place.color.count >= 3
                    ? Color(red: Double(place.color[0]),
                            green: Double(place.color[1]),
                            blue: Double(place.color[2]))
                    : Color.cyan
                return MapPlace(
                    id: place.id, name: place.name,
                    pin: pin, target: target, color: color)
            }
        }
        var places: [MapPlace] = []
        let doors = VenueLayout.layout(for: .street).doors
        for door in doors where door.destination != .street {
            places.append(MapPlace(
                id: "door-\(door.destination.rawValue)",
                name: door.destination.displayName,
                pin: door.position,
                target: door.position,
                color: doorColor(door.destination)))
        }
        for venue in CityMap.visibleVenues {
            places.append(MapPlace(
                id: "venue-\(venue.id)",
                name: CityMap.venueLabel(venue),
                pin: venue.buildingCentre,
                target: venue.counter,
                color: .orange))
        }
        let covered: Set<String> = [
            "club", "stadium", "cafe", "restaurant", "fastFood"
        ]
        for pin in CityMap.visiblePins where !covered.contains(pin.id) {
            places.append(MapPlace(
                id: "pin-\(pin.id)",
                name: CityMap.pinLabel(pin),
                pin: pin.position,
                target: pin.position,
                color: .cyan))
        }
        return places
    }

    private static func doorColor(_ venue: Venue) -> Color {
        switch venue {
        case .club: return .pink
        case .apartment: return .green
        case .boutique: return .purple
        case .chapel: return .yellow
        case .rooftop: return .mint
        default: return .white
        }
    }
}

// MARK: - Map data source (server pack, bundled fallback)

/// Map places, labels, road segments and bounds come
/// from the server pack (config.mapData) when present,
/// so they can change without a build. Empty pack fields
/// fall back to the bundled city manifest. The map UI
/// and routing code itself ships in the build.
enum CityMapDataSource {

    struct SegmentSpec: Sendable {
        let name: String
        let kind: String
        let halfWidth: Float
        let points: [SIMD2<Float>]
    }

    struct LabelSpec: Sendable {
        let name: String
        let at: SIMD2<Float>
        let major: Bool
        let isWater: Bool
    }

    static var packData: VelvetPackStore.Config.MapData {
        VelvetPackStore.config.mapData
    }

    static var bounds: CityRect {
        let packBounds = packData.bounds
        if packBounds.count >= 4,
           packBounds[1] > packBounds[0],
           packBounds[3] > packBounds[2] {
            return CityRect(
                minX: packBounds[0], maxX: packBounds[1],
                minZ: packBounds[2], maxZ: packBounds[3])
        }
        return CityRect(
            minX: CityMap.minX, maxX: CityMap.maxX,
            minZ: CityMap.minZ, maxZ: CityMap.maxZ)
    }

    static var roadSegments: [SegmentSpec] {
        let packSegments = packData.roadSegments
        if !packSegments.isEmpty {
            return packSegments.map { segment in
                SegmentSpec(
                    name: segment.name,
                    kind: segment.kind,
                    halfWidth: max(2, segment.halfWidth),
                    points: segment.points.compactMap { pair in
                        guard pair.count >= 2 else { return nil }
                        return SIMD2<Float>(pair[0], pair[1])
                    })
            }.filter { $0.points.count >= 2 }
        }
        return bundledRoadSegments
    }

    private static var bundledRoadSegments: [SegmentSpec] {
        var segments: [SegmentSpec] = []
        for spec in CityMap.manifest.eastWestRoads {
            let centreZ = (spec.minZ + spec.maxZ) / 2
            segments.append(SegmentSpec(
                name: spec.name ?? "",
                kind: "eastWest",
                halfWidth: (spec.maxZ - spec.minZ) / 2,
                points: [
                    SIMD2<Float>(spec.minX, centreZ),
                    SIMD2<Float>(spec.maxX, centreZ)
                ]))
        }
        for road in CityMap.northSouthRoads {
            segments.append(SegmentSpec(
                name: road.name,
                kind: "northSouth",
                halfWidth: road.halfWidth,
                points: [
                    SIMD2<Float>(road.x, road.minZ),
                    SIMD2<Float>(road.x, road.maxZ)
                ]))
        }
        for poly in CityMap.roadPolylines {
            segments.append(SegmentSpec(
                name: poly.name,
                kind: poly.kind,
                halfWidth: poly.halfWidth,
                points: poly.points))
        }
        return segments
    }

    static var labels: [LabelSpec] {
        let packLabels = packData.districtLabels
        if !packLabels.isEmpty {
            return packLabels.map { label in
                LabelSpec(
                    name: label.name,
                    at: SIMD2<Float>(label.at[0], label.at[1]),
                    major: label.major,
                    isWater: label.style == "water")
            }
        }
        return bundledLabels
    }

    private static let bundledLabels: [LabelSpec] = [
        LabelSpec(name: "Biscayne Bay",
                  at: SIMD2<Float>(855, -700),
                  major: true, isWater: true),
        LabelSpec(name: "Atlantic Ocean",
                  at: SIMD2<Float>(2330, -300),
                  major: true, isWater: true),
        LabelSpec(name: "Miami River",
                  at: SIMD2<Float>(-500, 300),
                  major: false, isWater: true),
        LabelSpec(name: "Wynwood",
                  at: SIMD2<Float>(-700, -900),
                  major: true, isWater: false),
        LabelSpec(name: "Midtown Miami",
                  at: SIMD2<Float>(-500, -560),
                  major: false, isWater: false),
        LabelSpec(name: "Downtown Miami",
                  at: SIMD2<Float>(-350, -80),
                  major: true, isWater: false),
        LabelSpec(name: "Velvet Strip",
                  at: SIMD2<Float>(0, -60),
                  major: false, isWater: false),
        LabelSpec(name: "Bayfront Park",
                  at: SIMD2<Float>(158, 160),
                  major: false, isWater: false),
        LabelSpec(name: "Brickell",
                  at: SIMD2<Float>(-250, 700),
                  major: true, isWater: false),
        LabelSpec(name: "MacArthur Causeway",
                  at: SIMD2<Float>(855, 60),
                  major: false, isWater: false),
        LabelSpec(name: "Star & Watson Islands",
                  at: SIMD2<Float>(830, -220),
                  major: false, isWater: false),
        LabelSpec(name: "South Beach",
                  at: SIMD2<Float>(1850, -500),
                  major: true, isWater: false),
        LabelSpec(name: "Ocean Drive",
                  at: SIMD2<Float>(2088, 350),
                  major: false, isWater: false),
        LabelSpec(name: "Edgewater",
                  at: SIMD2<Float>(40, -1560),
                  major: true, isWater: false),
        LabelSpec(name: "Design District",
                  at: SIMD2<Float>(-430, -1560),
                  major: true, isWater: false),
        LabelSpec(name: "Little Haiti",
                  at: SIMD2<Float>(-750, -2120),
                  major: true, isWater: false),
        LabelSpec(name: "Mid-Beach",
                  at: SIMD2<Float>(1850, -1900),
                  major: true, isWater: false),
        LabelSpec(name: "Julia Tuttle Causeway",
                  at: SIMD2<Float>(855, -1700),
                  major: false, isWater: false),
        LabelSpec(name: "Little River",
                  at: SIMD2<Float>(-500, -1915),
                  major: false, isWater: true),
        LabelSpec(name: "Little Havana",
                  at: SIMD2<Float>(-1900, 420),
                  major: true, isWater: false),
        LabelSpec(name: "Marlins Park",
                  at: SIMD2<Float>(-1720, -160),
                  major: false, isWater: false),
        LabelSpec(name: "Coral Gables",
                  at: SIMD2<Float>(-2150, 980),
                  major: true, isWater: false),
        LabelSpec(name: "The Roads",
                  at: SIMD2<Float>(-700, 920),
                  major: false, isWater: false),
        LabelSpec(name: "Miami Intl Airport",
                  at: SIMD2<Float>(-3050, -760),
                  major: true, isWater: false),
        LabelSpec(name: "Overtown",
                  at: SIMD2<Float>(-880, -240),
                  major: false, isWater: false),
        LabelSpec(name: "Civic Center",
                  at: SIMD2<Float>(-1320, -300),
                  major: false, isWater: false),
        LabelSpec(name: "Allapattah",
                  at: SIMD2<Float>(-1900, -1250),
                  major: true, isWater: false),
        LabelSpec(name: "Flagami",
                  at: SIMD2<Float>(-3050, 700),
                  major: true, isWater: false),
        LabelSpec(name: "Miami River",
                  at: SIMD2<Float>(-2100, 90),
                  major: false, isWater: true),
        LabelSpec(name: "SR-836 Dolphin Expy",
                  at: SIMD2<Float>(-1700, -680),
                  major: false, isWater: false)
    ]
}

// MARK: - Road graph routing

struct CityRoadGraph: Sendable {
    struct RoadNodeRef: Sendable {
        /// Distance along the segment from its start.
        let along: Float
        let index: Int
    }
    struct RoutableSegment: Sendable {
        let a: SIMD2<Float>
        let b: SIMD2<Float>
        let refs: [RoadNodeRef]
    }

    var nodes: [SIMD2<Float>] = []
    var adjacency: [[Int]] = []
    var routable: [RoutableSegment] = []
}

enum CityRouter {

    private static let cacheLock = NSLock()
    private nonisolated(unsafe) static var cachedGraph: CityRoadGraph?
    private nonisolated(unsafe) static var cachedGeneration = -1

    /// Graph rebuilt whenever a new pack applies, so a
    /// server road change takes effect without a build.
    static var graph: CityRoadGraph {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        let generation = VelvetPackStore.generation
        if let cachedGraph, cachedGeneration == generation {
            return cachedGraph
        }
        let built = buildGraph()
        cachedGraph = built
        cachedGeneration = generation
        return built
    }

    private static func buildGraph() -> CityRoadGraph {
        var graph = CityRoadGraph()
        let bounds = CityMapDataSource.bounds
        let segments = CityMapDataSource.roadSegments

        func addNode(_ point: SIMD2<Float>) -> Int {
            graph.nodes.append(point)
            graph.adjacency.append([])
            return graph.nodes.count - 1
        }
        func addEdge(_ a: Int, _ b: Int) {
            guard a != b else { return }
            if !graph.adjacency[a].contains(b) {
                graph.adjacency[a].append(b)
            }
            if !graph.adjacency[b].contains(a) {
                graph.adjacency[b].append(a)
            }
        }

        // Axis-aligned two-point segments form the grid.
        // Everything else is a curved polyline road.
        var grid: [CityMapDataSource.SegmentSpec] = []
        var curved: [CityMapDataSource.SegmentSpec] = []
        for segment in segments where segment.kind != "runway" {
            if segment.points.count == 2 {
                let a = segment.points[0]
                let b = segment.points[1]
                if abs(a.x - b.x) < 0.01 || abs(a.y - b.y) < 0.01 {
                    grid.append(segment)
                    continue
                }
            }
            curved.append(segment)
        }

        // Straight sub-segments of every road, for true
        // segment-segment crossing nodes (polyline x grid
        // and polyline x polyline split both segments).
        var straights: [(a: SIMD2<Float>, b: SIMD2<Float>,
                         curved: Bool)] = []
        for segment in grid {
            straights.append((segment.points[0],
                              segment.points[1], false))
        }
        for segment in curved {
            for i in 0..<(segment.points.count - 1) {
                straights.append((segment.points[i],
                                  segment.points[i + 1], true))
            }
        }
        func crossings(
            of a: SIMD2<Float>, _ b: SIMD2<Float>,
            curvedOnly: Bool = false
        ) -> [(t: Float, point: SIMD2<Float>)] {
            var hits: [(t: Float, point: SIMD2<Float>)] = []
            let r = b - a
            for other in straights {
                if curvedOnly && !other.curved { continue }
                let s = other.b - other.a
                let denom = r.x * s.y - r.y * s.x
                guard abs(denom) > 0.0001 else { continue }
                let qp = other.a - a
                let t = (qp.x * s.y - qp.y * s.x) / denom
                let u = (qp.x * r.y - qp.y * r.x) / denom
                guard t > 0.001, t < 0.999,
                      u > 0.001, u < 0.999 else { continue }
                hits.append((t, a + r * t))
            }
            return hits.sorted { $0.t < $1.t }
        }

        // Grid nodes: segment endpoints plus a node at
        // every crossing with a perpendicular segment.
        for segment in grid {
            let a = segment.points[0]
            let b = segment.points[1]
            let horizontal = abs(a.y - b.y) < 0.01
            var alongs: [Float] = [0, simd_distance(a, b)]
            for other in grid {
                let c = other.points[0]
                let d = other.points[1]
                let otherHorizontal = abs(c.y - d.y) < 0.01
                guard horizontal != otherHorizontal else { continue }
                let crossX = horizontal ? c.x : a.x
                let crossZ = horizontal ? a.y : c.y
                let inThis = crossX >= min(a.x, b.x) - 0.01
                    && crossX <= max(a.x, b.x) + 0.01
                    && crossZ >= min(a.y, b.y) - 0.01
                    && crossZ <= max(a.y, b.y) + 0.01
                let inOther = crossX >= min(c.x, d.x) - 0.01
                    && crossX <= max(c.x, d.x) + 0.01
                    && crossZ >= min(c.y, d.y) - 0.01
                    && crossZ <= max(c.y, d.y) + 0.01
                if inThis && inOther {
                    let cross = SIMD2<Float>(crossX, crossZ)
                    alongs.append(simd_distance(a, cross))
                }
            }
            for hit in crossings(of: a, b, curvedOnly: true) {
                alongs.append(
                    hit.t * simd_distance(a, b))
            }
            alongs.sort()
            let direction = b - a
            let length = max(0.01, simd_length(direction))
            let unit = direction / length
            var refs: [CityRoadGraph.RoadNodeRef] = []
            for along in alongs {
                if let last = refs.last,
                   abs(last.along - along) < 0.01 {
                    continue
                }
                let index = addNode(a + unit * along)
                refs.append(CityRoadGraph.RoadNodeRef(
                    along: along, index: index))
            }
            for i in 0..<(refs.count - 1) {
                addEdge(refs[i].index, refs[i + 1].index)
            }
            graph.routable.append(CityRoadGraph.RoutableSegment(
                a: a, b: b, refs: refs))
        }

        // Intersection nodes were created once per segment,
        // so link coincident nodes with zero-length edges.
        var byKey: [String: [Int]] = [:]
        for (index, point) in graph.nodes.enumerated() {
            let key = "\(Int((point.x * 10).rounded())):"
                + "\(Int((point.y * 10).rounded()))"
            byKey[key, default: []].append(index)
        }
        for group in byKey.values where group.count > 1 {
            for a in group {
                for b in group where b > a {
                    addEdge(a, b)
                }
            }
        }

        // Curved roads. A sub-segment only joins the graph
        // if it stays on land or a bridge deck, so a route
        // never crosses the river or bay off a deck.
        // True segment intersections (polyline x grid and
        // polyline x polyline) become nodes and split both
        // segments, so diagonal endpoints mid-block connect
        // at the real crossing, not the nearest grid node.
        let gridNodeCount = graph.nodes.count
        for segment in curved {
            var indices: [Int] = []
            var keptPoints: [SIMD2<Float>] = []
            for point in segment.points
            where point.x >= bounds.minX && point.x <= bounds.maxX
                && point.y >= bounds.minZ && point.y <= bounds.maxZ {
                indices.append(addNode(point))
                keptPoints.append(point)
            }
            guard indices.count >= 2 else { continue }
            for i in 0..<(indices.count - 1) {
                let a = keptPoints[i]
                let b = keptPoints[i + 1]
                guard segmentStaysOnLand(a, b) else { continue }
                // Split at crossings; coincident crossing
                // nodes link by the key pass below.
                var chain: [(point: SIMD2<Float>,
                             index: Int)] = [(a, indices[i])]
                for hit in crossings(of: a, b) {
                    if let last = chain.last,
                       simd_distance(last.point, hit.point)
                           < 1.0 {
                        continue
                    }
                    chain.append((hit.point,
                                  addNode(hit.point)))
                }
                chain.append((b, indices[i + 1]))
                for j in 0..<(chain.count - 1) {
                    addEdge(chain[j].index,
                            chain[j + 1].index)
                    graph.routable.append(
                        CityRoadGraph.RoutableSegment(
                            a: chain[j].point,
                            b: chain[j + 1].point,
                            refs: [
                                CityRoadGraph.RoadNodeRef(
                                    along: 0,
                                    index: chain[j].index),
                                CityRoadGraph.RoadNodeRef(
                                    along: simd_distance(
                                        chain[j].point,
                                        chain[j + 1].point),
                                    index: chain[j + 1].index)
                            ]))
                }
            }
            // Fallback tie for endpoints that cross nothing
            // (causeway landings on a grid road end).
            for index in indices {
                var bestIndex = -1
                var bestDistance: Float = 90
                for candidate in 0..<gridNodeCount {
                    let d = simd_distance(
                        graph.nodes[index], graph.nodes[candidate])
                    if d < bestDistance {
                        bestDistance = d
                        bestIndex = candidate
                    }
                }
                if bestIndex >= 0 {
                    addEdge(index, bestIndex)
                }
            }
        }
        // Link coincident nodes (crossings created once per
        // segment, grid nodes at the same crossing).
        var coincidentByKey: [String: [Int]] = [:]
        for (index, point) in graph.nodes.enumerated() {
            let key = "\(Int((point.x * 10).rounded())):"
                + "\(Int((point.y * 10).rounded()))"
            coincidentByKey[key, default: []].append(index)
        }
        for group in coincidentByKey.values where group.count > 1 {
            for a in group {
                for b in group where b > a {
                    addEdge(a, b)
                }
            }
        }
        return graph
    }

    private static func segmentStaysOnLand(
        _ a: SIMD2<Float>, _ b: SIMD2<Float>
    ) -> Bool {
        let length = simd_distance(a, b)
        let steps = max(2, Int(length / 8))
        for step in 0...steps {
            let t = Float(step) / Float(steps)
            let point = a + (b - a) * t
            if !CityMap.isLand(x: point.x, z: point.y) {
                return false
            }
        }
        return true
    }

    /// Nearest point on any road centreline, with the
    /// graph nodes that bracket it on that segment.
    private static func snap(
        _ point: SIMD2<Float>, graph: CityRoadGraph
    ) -> (point: SIMD2<Float>, connectors: [Int]) {
        var bestPoint = point
        var bestDistance = Float.greatestFiniteMagnitude
        var bestConnectors: [Int] = []
        for segment in graph.routable {
            let ab = segment.b - segment.a
            let lengthSq = simd_length_squared(ab)
            var t: Float = 0
            if lengthSq > 0.0001 {
                t = min(1, max(
                    0, simd_dot(point - segment.a, ab) / lengthSq))
            }
            let candidate = segment.a + ab * t
            let d = simd_distance(point, candidate)
            if d < bestDistance {
                bestDistance = d
                bestPoint = candidate
                let along = t * sqrt(lengthSq)
                bestConnectors = bracketing(segment.refs, along: along)
            }
        }
        return (bestPoint, bestConnectors)
    }

    private static func bracketing(
        _ refs: [CityRoadGraph.RoadNodeRef], along value: Float
    ) -> [Int] {
        var below: Int?
        var above: Int?
        for ref in refs {
            if ref.along <= value + 0.01 { below = ref.index }
            if ref.along >= value - 0.01, above == nil {
                above = ref.index
            }
        }
        var result: [Int] = []
        if let below { result.append(below) }
        if let above, above != below { result.append(above) }
        return result
    }

    /// Route from one world point to another: straight leg
    /// to the nearest road, A* over the road graph, then
    /// a straight final leg to the target. Returns the
    /// polyline (including both ends) and its length.
    static func route(
        from start: SIMD2<Float>, to target: SIMD2<Float>
    ) -> (points: [SIMD2<Float>], distance: Float) {
        let roadGraph = graph
        let startSnap = snap(start, graph: roadGraph)
        let targetSnap = snap(target, graph: roadGraph)

        var nodes = roadGraph.nodes
        var adjacency = roadGraph.adjacency
        let startIndex = nodes.count
        nodes.append(startSnap.point)
        adjacency.append([])
        let targetIndex = nodes.count
        nodes.append(targetSnap.point)
        adjacency.append([])
        for connector in startSnap.connectors {
            adjacency[startIndex].append(connector)
            adjacency[connector].append(startIndex)
        }
        for connector in targetSnap.connectors {
            adjacency[targetIndex].append(connector)
            adjacency[connector].append(targetIndex)
        }

        // A* with a linear-scan open list; the graph is a
        // few hundred nodes, so this stays cheap.
        var gScore = [Float](
            repeating: .greatestFiniteMagnitude, count: nodes.count)
        var cameFrom = [Int](repeating: -1, count: nodes.count)
        var closed = [Bool](repeating: false, count: nodes.count)
        gScore[startIndex] = 0
        var open: [Int] = [startIndex]
        while !open.isEmpty {
            var bestSlot = 0
            var bestF = Float.greatestFiniteMagnitude
            for (slot, node) in open.enumerated() {
                let f = gScore[node]
                    + simd_distance(nodes[node], nodes[targetIndex])
                if f < bestF {
                    bestF = f
                    bestSlot = slot
                }
            }
            let current = open.remove(at: bestSlot)
            if current == targetIndex { break }
            if closed[current] { continue }
            closed[current] = true
            for next in adjacency[current] {
                let step = simd_distance(nodes[current], nodes[next])
                let tentative = gScore[current] + step
                if tentative < gScore[next] {
                    gScore[next] = tentative
                    cameFrom[next] = current
                    if !closed[next] { open.append(next) }
                }
            }
        }

        var path: [SIMD2<Float>] = []
        if cameFrom[targetIndex] != -1 || targetIndex == startIndex {
            var cursor = targetIndex
            while cursor != -1 {
                path.append(nodes[cursor])
                if cursor == startIndex { break }
                cursor = cameFrom[cursor]
            }
            path.reverse()
        }
        var full: [SIMD2<Float>] = [start]
        full.append(contentsOf: path)
        full.append(target)
        let simplified = simplify(full)
        var distance: Float = 0
        for i in 0..<(simplified.count - 1) {
            distance += simd_distance(simplified[i], simplified[i + 1])
        }
        return (simplified, distance)
    }

    /// Drop duplicate and near-collinear points so the
    /// drawn line and the guidance arrow stay clean.
    private static func simplify(
        _ points: [SIMD2<Float>]
    ) -> [SIMD2<Float>] {
        var deduped: [SIMD2<Float>] = []
        for point in points {
            if let last = deduped.last,
               simd_distance(last, point) < 1 {
                continue
            }
            deduped.append(point)
        }
        guard deduped.count > 2 else { return deduped }
        var result: [SIMD2<Float>] = [deduped[0]]
        for i in 1..<(deduped.count - 1) {
            let a = result[result.count - 1]
            let b = deduped[i]
            let c = deduped[i + 1]
            let ac = c - a
            let length = simd_length(ac)
            var deviation: Float = 0
            if length > 0.01 {
                let cross = abs(ac.x * (b.y - a.y)
                    - ac.y * (b.x - a.x))
                deviation = cross / length
            }
            if deviation > 6 {
                result.append(b)
            }
        }
        result.append(deduped[deduped.count - 1])
        return result
    }

    static func distanceText(_ metres: Float) -> String {
        if metres < 1000 {
            return "\(Int(metres.rounded())) m"
        }
        let km = Double(metres) / 1000
        return String(format: "%.1f km", km)
    }

    /// Rough ETA at city driving speed or on foot.
    static func etaText(_ metres: Float, driving: Bool) -> String {
        let driveSpeed = Float(VelvetPackStore.number(
            "map.driveSpeedMps", 11))
        let walkSpeed = Float(VelvetPackStore.number(
            "map.walkSpeedMps", 2.2))
        let speed: Float = driving ? driveSpeed : walkSpeed
        let seconds = metres / speed
        if seconds < 60 {
            return "under 1 min"
        }
        let minutes = Int((seconds / 60).rounded())
        return "\(minutes) min"
    }
}

// MARK: - Full-screen map

struct CityFullMapView: View {
    @ObservedObject var viewModel: GameViewModel
    var onClose: () -> Void

    @State private var centre = SIMD2<Float>(
        CityMapDataSource.bounds.centreX,
        CityMapDataSource.bounds.centreZ)
    @State private var zoom: CGFloat = 1
    @State private var dragStartCentre: SIMD2<Float>?
    @State private var dragMoved = false
    @State private var pinchStartZoom: CGFloat?
    @State private var places: [MapPlace] = []

    private static let fastTravelStops: [(label: String, pos: SIMD3<Float>, yaw: Float)] = [
        ("Velvet Club", SIMD3<Float>(0, 0, 1.5), Float.pi),
        ("Bayfront Park", SIMD3<Float>(158, 0, 125), 0),
        ("Brickell", SIMD3<Float>(-140, 0, 560), Float.pi * 0.5),
        ("MacArthur I-395", SIMD3<Float>(340, 0, 12.7), 0),
        ("Star Island", SIMD3<Float>(1060, 0, 12.7), 0),
        ("South Beach", SIMD3<Float>(2088, 0, -60), -Float.pi * 0.5),
        ("Wynwood", SIMD3<Float>(-700, 0, -560), 0),
        ("Velvet Arena", SIMD3<Float>(144, 0, -245), 0)
    ]

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let scale = fitScale(size) * zoom
            ZStack {
                Canvas { context, canvasSize in
                    drawMap(context: context, size: canvasSize)
                }
                .background(Color(red: 0.10, green: 0.42, blue: 0.60))
                .gesture(mapGesture(size: size, scale: scale))
                .simultaneousGesture(pinchGesture)

                VStack(spacing: 0) {
                    topBar
                    Spacer()
                    bottomCard
                }
                sideButtons
            }
        }
        .ignoresSafeArea()
        .onAppear {
            if places.isEmpty {
                places = CityMapPlaces.all
            }
        }
    }

    private func fitScale(_ size: CGSize) -> CGFloat {
        let bounds = CityMapDataSource.bounds
        let worldWidth = CGFloat(bounds.width)
        let worldDepth = CGFloat(bounds.depth)
        let scaleX = size.width / worldWidth
        let scaleY = size.height / worldDepth
        return min(scaleX, scaleY)
    }

    // MARK: Chrome

    @MainActor private var topBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(VelvetPackStore.text("text.map.fullTitle", "Velvet City"))
                    .font(.system(size: 20, weight: .heavy,
                                  design: .rounded))
                    .foregroundStyle(.white)
                Text(VelvetPackStore.text("text.map.fullSubtitle", "Miami · tap the map to set a waypoint"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
            }
            Spacer()
            Text("N")
                .font(.system(size: 12, weight: .heavy,
                              design: .rounded))
                .foregroundStyle(HUDTheme.gold)
                .frame(width: 30, height: 30)
                .background(HUDTheme.panelFill)
                .clipShape(Circle())
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(HUDTheme.panelFill)
                    .clipShape(Circle())
            }
            .accessibilityLabel("Close map")
        }
        .padding(.horizontal, 16)
        .padding(.top, 54)
        .padding(.bottom, 10)
        .background(
            LinearGradient(
                colors: [Color.black.opacity(0.55),
                         Color.black.opacity(0)],
                startPoint: .top, endPoint: .bottom))
    }

    @MainActor private var sideButtons: some View {
        VStack {
            Spacer()
            VStack(spacing: 10) {
                mapButton(icon: "plus", label: "Zoom in") {
                    zoom = min(40, zoom * 1.5)
                }
                mapButton(icon: "minus", label: "Zoom out") {
                    zoom = max(1, zoom / 1.5)
                }
                mapButton(icon: "location.fill", label: "Recenter") {
                    centre = SIMD2<Float>(
                        viewModel.playerMapPosition.x,
                        viewModel.playerMapPosition.z)
                    zoom = max(zoom, 6)
                }
            }
            .padding(.trailing, 14)
            .padding(.bottom, 190)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func mapButton(
        icon: String, label: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(HUDTheme.panelFill)
                .clipShape(Circle())
                .overlay(Circle().stroke(HUDTheme.border, lineWidth: 1))
        }
        .accessibilityLabel(label)
    }

    @MainActor private var bottomCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let waypoint = viewModel.mapWaypoint {
                HStack(spacing: 10) {
                    Image(systemName: "mappin.circle.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(Color.purple)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(waypoint.name)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(routeSummary)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                    Spacer()
                    Button("Clear") {
                        viewModel.clearMapWaypoint()
                    }
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.white.opacity(0.14))
                    .clipShape(Capsule())
                }
            } else {
                Text("No waypoint set")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                Text("Tap a place below, a pin, or anywhere on the map.")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(places) { place in
                        Button {
                            viewModel.setMapWaypoint(
                                name: place.name,
                                position: place.target)
                            centre = SIMD2<Float>(
                                place.pin.x, place.pin.z)
                            zoom = max(zoom, 4)
                        } label: {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(place.color)
                                    .frame(width: 8, height: 8)
                                Text(place.name)
                                    .font(.system(size: 12,
                                                  weight: .semibold))
                                    .foregroundStyle(.white)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.white.opacity(0.10))
                            .clipShape(Capsule())
                        }
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Text("Fast travel")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(HUDTheme.gold)
                    ForEach(Self.fastTravelStops, id: \.label) { stop in
                        Button {
                            viewModel.fastTravelOnStreet(
                                to: stop.pos,
                                yaw: stop.yaw,
                                label: stop.label)
                            onClose()
                        } label: {
                            Text(stop.label)
                                .font(.system(size: 12,
                                              weight: .semibold))
                                .foregroundStyle(.white.opacity(0.9))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .overlay(
                                    Capsule().stroke(
                                        HUDTheme.borderGold,
                                        lineWidth: 1))
                        }
                    }
                }
            }
        }
        .padding(16)
        .padding(.bottom, 14)
        .background(HUDTheme.panelFill)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(HUDTheme.border, lineWidth: 1))
        .padding(.horizontal, 12)
        .padding(.bottom, 18)
    }

    @MainActor private var routeSummary: String {
        let distance = viewModel.mapRouteDistance
        let mode = viewModel.isDriving ? "drive" : "walk"
        let eta = CityRouter.etaText(
            distance, driving: viewModel.isDriving)
        return "\(CityRouter.distanceText(distance)) by road · \(eta) \(mode)"
    }

    // MARK: Gestures

    private func mapGesture(
        size: CGSize, scale: CGFloat
    ) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if dragStartCentre == nil {
                    dragStartCentre = centre
                    dragMoved = false
                }
                let dx = value.translation.width
                let dy = value.translation.height
                if abs(dx) > 8 || abs(dy) > 8 {
                    dragMoved = true
                }
                if dragMoved, let start = dragStartCentre {
                    let worldDX = Float(dx / scale)
                    let worldDY = Float(dy / scale)
                    centre = SIMD2<Float>(
                        start.x - worldDX, start.y - worldDY)
                }
            }
            .onEnded { value in
                let wasDrag = dragMoved
                dragStartCentre = nil
                dragMoved = false
                if !wasDrag {
                    handleTap(
                        at: value.location, size: size, scale: scale)
                }
            }
    }

    private var pinchGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                if pinchStartZoom == nil {
                    pinchStartZoom = zoom
                }
                if let start = pinchStartZoom {
                    zoom = min(40, max(1, start * value))
                }
            }
            .onEnded { _ in
                pinchStartZoom = nil
            }
    }

    @MainActor
    private func handleTap(
        at location: CGPoint, size: CGSize, scale: CGFloat
    ) {
        let world = worldPoint(
            at: location, size: size, scale: scale)
        // A pin within finger reach wins over the raw spot.
        var bestPlace: MapPlace?
        var bestDistance: CGFloat = 30
        for place in places {
            let pinPoint = screenPoint(
                SIMD2<Float>(place.pin.x, place.pin.z),
                size: size, scale: scale)
            let dx = pinPoint.x - location.x
            let dy = pinPoint.y - location.y
            let d = sqrt(dx * dx + dy * dy)
            if d < bestDistance {
                bestDistance = d
                bestPlace = place
            }
        }
        if let place = bestPlace {
            viewModel.setMapWaypoint(
                name: place.name, position: place.target)
            return
        }
        let bounds = CityMapDataSource.bounds
        let clampedX = min(max(world.x, bounds.minX), bounds.maxX)
        let clampedZ = min(max(world.y, bounds.minZ), bounds.maxZ)
        let target = SIMD3<Float>(clampedX, 0, clampedZ)
        let district = CityMap.district(at: target)
        viewModel.setMapWaypoint(
            name: CityMap.districtLabel(district),
            position: target)
    }

    private func worldPoint(
        at location: CGPoint, size: CGSize, scale: CGFloat
    ) -> SIMD2<Float> {
        let dx = Float((location.x - size.width / 2) / scale)
        let dy = Float((location.y - size.height / 2) / scale)
        return SIMD2<Float>(centre.x + dx, centre.y + dy)
    }

    private func screenPoint(
        _ world: SIMD2<Float>, size: CGSize, scale: CGFloat
    ) -> CGPoint {
        let dx = CGFloat(world.x - centre.x) * scale
        let dy = CGFloat(world.y - centre.y) * scale
        return CGPoint(
            x: size.width / 2 + dx,
            y: size.height / 2 + dy)
    }

    // MARK: Drawing

    @MainActor
    private func drawMap(context: GraphicsContext, size: CGSize) {
        let scale = fitScale(size) * zoom

        func pt(_ world: SIMD2<Float>) -> CGPoint {
            screenPoint(world, size: size, scale: scale)
        }
        func rectPath(_ rect: CityRect) -> Path {
            let a = pt(SIMD2<Float>(rect.minX, rect.minZ))
            let b = pt(SIMD2<Float>(rect.maxX, rect.maxZ))
            let box = CGRect(
                x: min(a.x, b.x), y: min(a.y, b.y),
                width: max(0.5, abs(b.x - a.x)),
                height: max(0.5, abs(b.y - a.y)))
            return Path(box)
        }
        func label(
            _ text: String, at world: SIMD2<Float>,
            fontSize: CGFloat, color: Color, bold: Bool = true
        ) {
            let point = pt(world)
            guard point.x > -80, point.x < size.width + 80,
                  point.y > -30, point.y < size.height + 30 else {
                return
            }
            let weight: Font.Weight = bold ? .bold : .semibold
            let shadow = Text(text)
                .font(.system(size: fontSize, weight: weight,
                              design: .rounded))
                .foregroundColor(.black.opacity(0.65))
            context.draw(
                shadow,
                at: CGPoint(x: point.x + 1, y: point.y + 1))
            let main = Text(text)
                .font(.system(size: fontSize, weight: weight,
                              design: .rounded))
                .foregroundColor(color)
            context.draw(main, at: point)
        }

        // Water base, then land, then water cut back in so
        // the bay, river and ocean read correctly.
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .color(HUDTheme.uiColor(
                "map.ocean", [0.10, 0.42, 0.60])))
        let landColor = HUDTheme.uiColor(
            "map.land", [0.16, 0.20, 0.17])
        for area in CityMap.landAreas {
            let rect = CityRect(
                minX: area.minX, maxX: area.maxX,
                minZ: area.minZ, maxZ: area.maxZ)
            context.fill(rectPath(rect), with: .color(landColor))
        }
        for water in CityMap.waterRects {
            context.fill(
                rectPath(water),
                with: .color(HUDTheme.uiColor(
                    "map.water", [0.12, 0.50, 0.70])))
        }
        // Polygon land, then polygon water cuts back in.
        for poly in CityMap.landPolygons {
            var path = Path()
            for (i, point) in poly.points.enumerated() {
                if i == 0 { path.move(to: pt(point)) }
                else { path.addLine(to: pt(point)) }
            }
            path.closeSubpath()
            context.fill(path, with: .color(landColor))
        }
        for poly in CityMap.waterPolygons {
            var path = Path()
            for (i, point) in poly.points.enumerated() {
                if i == 0 { path.move(to: pt(point)) }
                else { path.addLine(to: pt(point)) }
            }
            path.closeSubpath()
            context.fill(
                path,
                with: .color(HUDTheme.uiColor(
                    "map.water", [0.12, 0.50, 0.70])))
        }
        // Islands and causeway decks back above the water.
        for area in CityMap.manifest.landAreas
        where area.kind == "island" || area.kind == "causeway"
            || area.kind == "bridge" {
            let rect = CityRect(
                minX: area.minX, maxX: area.maxX,
                minZ: area.minZ, maxZ: area.maxZ)
            let color = area.kind == "island"
                ? HUDTheme.uiColor("map.island", [0.19, 0.24, 0.20])
                : HUDTheme.uiColor("map.causeway", [0.42, 0.42, 0.45])
            context.fill(rectPath(rect), with: .color(color))
        }
        for beach in CityMap.beaches {
            context.fill(
                rectPath(beach),
                with: .color(HUDTheme.uiColor(
                    "map.beach", [0.85, 0.76, 0.50])))
        }
        for park in CityMap.parks {
            context.fill(
                rectPath(park),
                with: .color(HUDTheme.uiColor(
                    "map.park", [0.20, 0.50, 0.26])))
        }
        for promenade in CityMap.promenades {
            context.fill(
                rectPath(promenade),
                with: .color(HUDTheme.uiColor(
                    "map.promenade", [0.55, 0.52, 0.45])))
        }
        if zoom >= 1.8 {
            for lot in CityMap.lots {
                let rect = CityRect(
                    minX: lot.minX, maxX: lot.maxX,
                    minZ: lot.minZ, maxZ: lot.maxZ)
                context.fill(
                    rectPath(rect),
                    with: .color(Color.white.opacity(0.13)))
            }
        }

        // Roads from the pack segment list (bundled
        // manifest when the pack has none): dark casing
        // first, then the surface, so the network reads
        // at full-city zoom.
        let casing = HUDTheme.uiColor(
            "map.roadCasing", [0.08, 0.09, 0.10])
        let surface = HUDTheme.uiColor(
            "map.road", [0.78, 0.78, 0.80])
        let segments = CityMapDataSource.roadSegments
        for segment in segments {
            var line = Path()
            var started = false
            for point in segment.points {
                let screen = pt(point)
                if started {
                    line.addLine(to: screen)
                } else {
                    line.move(to: screen)
                    started = true
                }
            }
            guard started else { continue }
            let width = max(
                1.6, CGFloat(segment.halfWidth * 2) * scale)
            context.stroke(
                line, with: .color(casing),
                style: StrokeStyle(lineWidth: width + 1.4,
                                   lineCap: .round,
                                   lineJoin: .round))
            context.stroke(
                line, with: .color(surface),
                style: StrokeStyle(lineWidth: width,
                                   lineCap: .round,
                                   lineJoin: .round))
        }

        // Water, district and road names from the pack
        // label list (bundled anchors as fallback).
        for entry in CityMapDataSource.labels {
            if entry.isWater {
                if entry.major || zoom >= 1.5 {
                    label(entry.name, at: entry.at,
                          fontSize: 12,
                          color: .white.opacity(0.85))
                }
            } else if entry.major || zoom >= 2.2 {
                label(entry.name, at: entry.at,
                      fontSize: entry.major ? 13 : 11,
                      color: .white.opacity(0.92))
            }
        }
        if zoom >= 2.5 {
            for segment in segments where !segment.name.isEmpty {
                let midIndex = segment.points.count / 2
                let mid = segment.points[midIndex]
                label(segment.name,
                      at: SIMD2<Float>(mid.x, mid.y - 26),
                      fontSize: 9, color: .white.opacity(0.75),
                      bold: false)
            }
        }

        // Route under the pins, GTA purple with a casing.
        if viewModel.mapRoutePoints.count >= 2 {
            var line = Path()
            for (index, point) in viewModel.mapRoutePoints.enumerated() {
                let screen = pt(point)
                if index == 0 {
                    line.move(to: screen)
                } else {
                    line.addLine(to: screen)
                }
            }
            context.stroke(
                line, with: .color(.white.opacity(0.9)),
                style: StrokeStyle(lineWidth: 7, lineCap: .round,
                                   lineJoin: .round))
            context.stroke(
                line,
                with: .color(HUDTheme.uiColor(
                    "map.route", [0.62, 0.25, 0.95])),
                style: StrokeStyle(lineWidth: 4.5, lineCap: .round,
                                   lineJoin: .round))
        }

        // Place pins.
        for place in places {
            let point = pt(SIMD2<Float>(place.pin.x, place.pin.z))
            guard point.x > -30, point.x < size.width + 30,
                  point.y > -30, point.y < size.height + 30 else {
                continue
            }
            let radius: CGFloat = 7
            let box = CGRect(
                x: point.x - radius, y: point.y - radius,
                width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: box),
                         with: .color(place.color))
            context.stroke(
                Path(ellipseIn: box), with: .color(.white),
                lineWidth: 2)
            if zoom >= 3 {
                let text = Text(place.name)
                    .font(.system(size: 11, weight: .bold,
                                  design: .rounded))
                    .foregroundColor(.white)
                let shadow = Text(place.name)
                    .font(.system(size: 11, weight: .bold,
                                  design: .rounded))
                    .foregroundColor(.black.opacity(0.65))
                context.draw(
                    shadow,
                    at: CGPoint(x: point.x + 1, y: point.y - 15))
                context.draw(
                    text,
                    at: CGPoint(x: point.x, y: point.y - 16))
            }
        }

        // Waypoint marker.
        if let waypoint = viewModel.mapWaypoint {
            let point = pt(SIMD2<Float>(
                waypoint.position.x, waypoint.position.z))
            let ring = CGRect(
                x: point.x - 13, y: point.y - 13,
                width: 26, height: 26)
            context.stroke(
                Path(ellipseIn: ring),
                with: .color(HUDTheme.uiColor(
                    "map.route", [0.62, 0.25, 0.95])),
                lineWidth: 3)
            var diamond = Path()
            diamond.move(to: CGPoint(x: point.x, y: point.y - 9))
            diamond.addLine(to: CGPoint(x: point.x + 7, y: point.y))
            diamond.addLine(to: CGPoint(x: point.x, y: point.y + 9))
            diamond.addLine(to: CGPoint(x: point.x - 7, y: point.y))
            diamond.closeSubpath()
            context.fill(
                diamond,
                with: .color(HUDTheme.uiColor(
                    "map.route", [0.62, 0.25, 0.95])))
            context.stroke(diamond, with: .color(.white),
                           lineWidth: 1.5)
        }

        // Player arrow with camera heading cone.
        let playerWorld = SIMD2<Float>(
            viewModel.playerMapPosition.x,
            viewModel.playerMapPosition.z)
        let player = pt(playerWorld)
        let cameraYaw = viewModel.cameraMapYaw
        let coneLength: CGFloat = 34
        var cone = Path()
        cone.move(to: player)
        let leftAngle = cameraYaw - 0.45
        let rightAngle = cameraYaw + 0.45
        cone.addLine(to: CGPoint(
            x: player.x + CGFloat(sin(leftAngle)) * coneLength,
            y: player.y + CGFloat(cos(leftAngle)) * coneLength))
        cone.addLine(to: CGPoint(
            x: player.x + CGFloat(sin(rightAngle)) * coneLength,
            y: player.y + CGFloat(cos(rightAngle)) * coneLength))
        cone.closeSubpath()
        context.fill(cone, with: .color(.white.opacity(0.20)))

        let yaw = viewModel.playerMapYaw
        var arrow = Path()
        arrow.move(to: CGPoint(
            x: player.x + CGFloat(sin(yaw)) * 11,
            y: player.y + CGFloat(cos(yaw)) * 11))
        arrow.addLine(to: CGPoint(
            x: player.x + CGFloat(sin(yaw + 2.5)) * 7,
            y: player.y + CGFloat(cos(yaw + 2.5)) * 7))
        arrow.addLine(to: CGPoint(
            x: player.x + CGFloat(sin(yaw - 2.5)) * 7,
            y: player.y + CGFloat(cos(yaw - 2.5)) * 7))
        arrow.closeSubpath()
        context.fill(arrow, with: .color(.white))
        context.stroke(arrow, with: .color(.black.opacity(0.6)),
                       lineWidth: 1)
    }

}

// MARK: - HUD waypoint chip

/// Direction arrow and remaining distance, shown while a
/// waypoint is set. Tap opens the full map.
struct WaypointHUDChip: View {
    @ObservedObject var viewModel: GameViewModel
    var onTap: () -> Void

    var body: some View {
        if let waypoint = viewModel.mapWaypoint {
            Button(action: onTap) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 13, weight: .heavy))
                        .foregroundStyle(Color(
                            red: 0.78, green: 0.55, blue: 1.0))
                        .rotationEffect(.radians(relativeBearing))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(waypoint.name)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        Text(CityRouter.distanceText(
                            viewModel.mapRouteDistance))
                            .font(.system(size: 11,
                                          weight: .semibold))
                            .foregroundStyle(.white.opacity(0.8))
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(HUDTheme.panelFill)
                .clipShape(Capsule())
                .overlay(
                    Capsule().stroke(HUDTheme.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                "Waypoint \(waypoint.name), "
                + CityRouter.distanceText(viewModel.mapRouteDistance))
        }
    }

    /// Bearing to the next route point, relative to the
    /// direction the player faces. Map north is up, so a
    /// target dead ahead reads as straight up.
    @MainActor private var relativeBearing: Double {
        guard let waypoint = viewModel.mapWaypoint else { return 0 }
        let player = SIMD2<Float>(
            viewModel.playerMapPosition.x,
            viewModel.playerMapPosition.z)
        var target = SIMD2<Float>(
            waypoint.position.x, waypoint.position.z)
        for point in viewModel.mapRoutePoints
        where simd_distance(player, point) > 18 {
            target = point
            break
        }
        let dx = target.x - player.x
        let dz = target.y - player.y
        let targetAngle = atan2(dx, -dz)
        let yaw = viewModel.playerMapYaw
        let facingAngle = atan2(sin(yaw), -cos(yaw))
        return Double(targetAngle - facingAngle)
    }
}
