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

// MARK: - Road graph routing

struct CityRoadGraph: Sendable {
    struct RoadNodeRef: Sendable {
        let along: Float
        let index: Int
    }
    struct Segment: Sendable {
        let a: Int
        let b: Int
    }

    var nodes: [SIMD2<Float>] = []
    var adjacency: [[Int]] = []
    /// Node refs along each east-west road, sorted by x.
    var eastWestNodes: [[RoadNodeRef]] = []
    /// Node refs along each north-south road, sorted by z.
    var northSouthNodes: [[RoadNodeRef]] = []
    /// Polyline segments kept for routing (land only).
    var polylineSegments: [Segment] = []
}

enum CityRouter {

    static let graph: CityRoadGraph = buildGraph()

    private static func buildGraph() -> CityRoadGraph {
        var graph = CityRoadGraph()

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

        let eastWest = CityMap.eastWestRoads
        let northSouth = CityMap.northSouthRoads

        // East-west centrelines: endpoints plus a node at
        // every north-south road that crosses the span.
        for road in eastWest {
            let centreZ = road.centreZ
            var xs: [Float] = [road.minX, road.maxX]
            for ns in northSouth
            where ns.x >= road.minX && ns.x <= road.maxX
                && centreZ >= ns.minZ && centreZ <= ns.maxZ {
                xs.append(ns.x)
            }
            xs.sort()
            var refs: [CityRoadGraph.RoadNodeRef] = []
            for x in xs {
                if let last = refs.last, abs(last.along - x) < 0.01 {
                    continue
                }
                let index = addNode(SIMD2<Float>(x, centreZ))
                refs.append(CityRoadGraph.RoadNodeRef(
                    along: x, index: index))
            }
            graph.eastWestNodes.append(refs)
            for i in 0..<(refs.count - 1) {
                addEdge(refs[i].index, refs[i + 1].index)
            }
        }

        // North-south centrelines, same construction.
        for road in northSouth {
            var zs: [Float] = [road.minZ, road.maxZ]
            for ew in eastWest
            where road.x >= ew.minX && road.x <= ew.maxX
                && ew.centreZ >= road.minZ
                && ew.centreZ <= road.maxZ {
                zs.append(ew.centreZ)
            }
            zs.sort()
            var refs: [CityRoadGraph.RoadNodeRef] = []
            for z in zs {
                if let last = refs.last, abs(last.along - z) < 0.01 {
                    continue
                }
                let index = addNode(SIMD2<Float>(road.x, z))
                refs.append(CityRoadGraph.RoadNodeRef(
                    along: z, index: index))
            }
            graph.northSouthNodes.append(refs)
            for i in 0..<(refs.count - 1) {
                addEdge(refs[i].index, refs[i + 1].index)
            }
        }

        // Intersection nodes were created once per road, so
        // link coincident nodes with zero-length edges.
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

        // Road polylines. Points outside the city bounds
        // are dropped (the east polylines are stored in a
        // wider OSM frame), and a segment only joins the
        // graph if it stays on land or a bridge deck, so a
        // route never crosses the river or bay off a deck.
        let gridNodeCount = graph.nodes.count
        for poly in CityMap.roadPolylines {
            var indices: [Int] = []
            for point in poly.points
            where point.x >= CityMap.minX && point.x <= CityMap.maxX
                && point.y >= CityMap.minZ && point.y <= CityMap.maxZ {
                indices.append(addNode(point))
            }
            guard indices.count >= 2 else { continue }
            for i in 0..<(indices.count - 1) {
                let a = indices[i]
                let b = indices[i + 1]
                if segmentStaysOnLand(graph.nodes[a], graph.nodes[b]) {
                    addEdge(a, b)
                    graph.polylineSegments.append(
                        CityRoadGraph.Segment(a: a, b: b))
                }
            }
            // Tie each polyline point into the grid so the
            // curved roads connect to the avenues.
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
        return graph
    }

    private static func segmentStaysOnLand(
        _ a: SIMD2<Float>, _ b: SIMD2<Float>
    ) -> Bool {
        let length = simd_distance(a, b)
        let steps = max(2, Int(length / 16))
        for step in 0...steps {
            let t = Float(step) / Float(steps)
            let point = a + (b - a) * t
            let onLand = CityMap.manifest.landAreas.contains {
                point.x >= $0.minX && point.x <= $0.maxX
                    && point.y >= $0.minZ && point.y <= $0.maxZ
            }
            if !onLand { return false }
        }
        return true
    }

    /// Nearest point on any road centreline, with the
    /// graph nodes that bracket it on that road.
    private static func snap(
        _ point: SIMD2<Float>
    ) -> (point: SIMD2<Float>, connectors: [Int]) {
        var bestPoint = point
        var bestDistance = Float.greatestFiniteMagnitude
        var bestConnectors: [Int] = []

        for (roadIndex, road) in CityMap.eastWestRoads.enumerated() {
            let clampedX = min(max(point.x, road.minX), road.maxX)
            let candidate = SIMD2<Float>(clampedX, road.centreZ)
            let d = simd_distance(point, candidate)
            if d < bestDistance {
                bestDistance = d
                bestPoint = candidate
                bestConnectors = bracketing(
                    graph.eastWestNodes[roadIndex], along: clampedX)
            }
        }
        for (roadIndex, road) in CityMap.northSouthRoads.enumerated() {
            let clampedZ = min(max(point.y, road.minZ), road.maxZ)
            let candidate = SIMD2<Float>(road.x, clampedZ)
            let d = simd_distance(point, candidate)
            if d < bestDistance {
                bestDistance = d
                bestPoint = candidate
                bestConnectors = bracketing(
                    graph.northSouthNodes[roadIndex], along: clampedZ)
            }
        }
        for segment in graph.polylineSegments {
            let a = graph.nodes[segment.a]
            let b = graph.nodes[segment.b]
            let ab = b - a
            let lengthSq = simd_length_squared(ab)
            var t: Float = 0
            if lengthSq > 0.0001 {
                t = min(1, max(0, simd_dot(point - a, ab) / lengthSq))
            }
            let candidate = a + ab * t
            let d = simd_distance(point, candidate)
            if d < bestDistance {
                bestDistance = d
                bestPoint = candidate
                bestConnectors = [segment.a, segment.b]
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
        let startSnap = snap(start)
        let targetSnap = snap(target)

        var nodes = graph.nodes
        var adjacency = graph.adjacency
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
        let speed: Float = driving ? 11 : 2.2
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
        (CityMap.minX + CityMap.maxX) / 2,
        (CityMap.minZ + CityMap.maxZ) / 2)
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
        let worldWidth = CGFloat(CityMap.width)
        let worldDepth = CGFloat(CityMap.depth)
        let scaleX = size.width / worldWidth
        let scaleY = size.height / worldDepth
        return min(scaleX, scaleY)
    }

    // MARK: Chrome

    @MainActor private var topBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text("Velvet City")
                    .font(.system(size: 20, weight: .heavy,
                                  design: .rounded))
                    .foregroundStyle(.white)
                Text("Miami · tap the map to set a waypoint")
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
        let clampedX = min(max(world.x, CityMap.minX), CityMap.maxX)
        let clampedZ = min(max(world.y, CityMap.minZ), CityMap.maxZ)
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
            with: .color(Color(red: 0.10, green: 0.42, blue: 0.60)))
        let landColor = Color(red: 0.16, green: 0.20, blue: 0.17)
        for area in CityMap.landAreas {
            let rect = CityRect(
                minX: area.minX, maxX: area.maxX,
                minZ: area.minZ, maxZ: area.maxZ)
            context.fill(rectPath(rect), with: .color(landColor))
        }
        for water in CityMap.waterRects {
            context.fill(
                rectPath(water),
                with: .color(Color(
                    red: 0.12, green: 0.50, blue: 0.70)))
        }
        // Islands and causeway decks back above the water.
        for area in CityMap.manifest.landAreas
        where area.kind == "island" || area.kind == "causeway"
            || area.kind == "bridge" {
            let rect = CityRect(
                minX: area.minX, maxX: area.maxX,
                minZ: area.minZ, maxZ: area.maxZ)
            let color = area.kind == "island"
                ? Color(red: 0.19, green: 0.24, blue: 0.20)
                : Color(red: 0.42, green: 0.42, blue: 0.45)
            context.fill(rectPath(rect), with: .color(color))
        }
        for beach in CityMap.beaches {
            context.fill(
                rectPath(beach),
                with: .color(Color(
                    red: 0.85, green: 0.76, blue: 0.50)))
        }
        for park in CityMap.parks {
            context.fill(
                rectPath(park),
                with: .color(Color(
                    red: 0.20, green: 0.50, blue: 0.26)))
        }
        for promenade in CityMap.promenades {
            context.fill(
                rectPath(promenade),
                with: .color(Color(
                    red: 0.55, green: 0.52, blue: 0.45)))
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

        // Roads: dark casing first, then the surface, so
        // the network reads at full-city zoom.
        let casing = Color(red: 0.08, green: 0.09, blue: 0.10)
        let surface = Color(red: 0.78, green: 0.78, blue: 0.80)
        for road in CityMap.eastWestRoads {
            let a = pt(SIMD2<Float>(road.minX, road.centreZ))
            let b = pt(SIMD2<Float>(road.maxX, road.centreZ))
            var line = Path()
            line.move(to: a)
            line.addLine(to: b)
            let width = max(1.6, CGFloat(road.depth) * scale)
            context.stroke(
                line, with: .color(casing),
                style: StrokeStyle(lineWidth: width + 1.4,
                                   lineCap: .round))
            context.stroke(
                line, with: .color(surface),
                style: StrokeStyle(lineWidth: width,
                                   lineCap: .round))
        }
        for road in CityMap.northSouthRoads {
            let a = pt(SIMD2<Float>(road.x, road.minZ))
            let b = pt(SIMD2<Float>(road.x, road.maxZ))
            var line = Path()
            line.move(to: a)
            line.addLine(to: b)
            let width = max(1.6, CGFloat(road.halfWidth * 2) * scale)
            context.stroke(
                line, with: .color(casing),
                style: StrokeStyle(lineWidth: width + 1.4,
                                   lineCap: .round))
            context.stroke(
                line, with: .color(surface),
                style: StrokeStyle(lineWidth: width,
                                   lineCap: .round))
        }
        // Curved roads from the manifest, clipped to the
        // city bounds by the canvas edge.
        for poly in CityMap.roadPolylines {
            var line = Path()
            var started = false
            for point in poly.points
            where point.x >= CityMap.minX - 200
                && point.x <= CityMap.maxX + 200
                && point.y >= CityMap.minZ - 200
                && point.y <= CityMap.maxZ + 200 {
                let screen = pt(point)
                if started {
                    line.addLine(to: screen)
                } else {
                    line.move(to: screen)
                    started = true
                }
            }
            if started {
                let width = max(
                    1.2, CGFloat(poly.halfWidth * 2) * scale * 0.8)
                context.stroke(
                    line, with: .color(surface.opacity(0.85)),
                    style: StrokeStyle(lineWidth: width,
                                       lineCap: .round,
                                       lineJoin: .round))
            }
        }

        // Water and district names.
        label("Biscayne Bay", at: SIMD2<Float>(855, -700),
              fontSize: 13, color: .white.opacity(0.85))
        label("Atlantic Ocean", at: SIMD2<Float>(2330, -300),
              fontSize: 11, color: .white.opacity(0.85))
        label("Miami River", at: SIMD2<Float>(-500, 300),
              fontSize: 10, color: .white.opacity(0.8))
        for entry in Self.districtLabels {
            if entry.major || zoom >= 2.2 {
                label(entry.name, at: entry.at,
                      fontSize: entry.major ? 13 : 11,
                      color: .white.opacity(0.92))
            }
        }
        if zoom >= 2.5 {
            for spec in CityMap.manifest.eastWestRoads {
                guard let name = spec.name else { continue }
                let midX = (spec.minX + spec.maxX) / 2
                let midZ = (spec.minZ + spec.maxZ) / 2
                label(name, at: SIMD2<Float>(midX, midZ - 26),
                      fontSize: 9, color: .white.opacity(0.75),
                      bold: false)
            }
            for road in CityMap.northSouthRoads {
                let midZ = (road.minZ + road.maxZ) / 2
                label(road.name,
                      at: SIMD2<Float>(road.x, midZ),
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
                with: .color(Color(
                    red: 0.62, green: 0.25, blue: 0.95)),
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
                with: .color(Color(
                    red: 0.62, green: 0.25, blue: 0.95)),
                lineWidth: 3)
            var diamond = Path()
            diamond.move(to: CGPoint(x: point.x, y: point.y - 9))
            diamond.addLine(to: CGPoint(x: point.x + 7, y: point.y))
            diamond.addLine(to: CGPoint(x: point.x, y: point.y + 9))
            diamond.addLine(to: CGPoint(x: point.x - 7, y: point.y))
            diamond.closeSubpath()
            context.fill(
                diamond,
                with: .color(Color(
                    red: 0.62, green: 0.25, blue: 0.95)))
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

    private struct DistrictLabel {
        let name: String
        let at: SIMD2<Float>
        let major: Bool
    }

    /// Label anchors inside each district's real bounds
    /// (see CityMap.district(at:)).
    private static let districtLabels: [DistrictLabel] = [
        DistrictLabel(name: "Wynwood",
                      at: SIMD2<Float>(-700, -900), major: true),
        DistrictLabel(name: "Midtown Miami",
                      at: SIMD2<Float>(-500, -560), major: false),
        DistrictLabel(name: "Downtown Miami",
                      at: SIMD2<Float>(-350, -80), major: true),
        DistrictLabel(name: "Velvet Strip",
                      at: SIMD2<Float>(0, -60), major: false),
        DistrictLabel(name: "Bayfront Park",
                      at: SIMD2<Float>(158, 160), major: false),
        DistrictLabel(name: "Brickell",
                      at: SIMD2<Float>(-250, 700), major: true),
        DistrictLabel(name: "MacArthur Causeway",
                      at: SIMD2<Float>(855, 60), major: false),
        DistrictLabel(name: "Star & Watson Islands",
                      at: SIMD2<Float>(830, -220), major: false),
        DistrictLabel(name: "South Beach",
                      at: SIMD2<Float>(1850, -500), major: true),
        DistrictLabel(name: "Ocean Drive",
                      at: SIMD2<Float>(2088, 350), major: false)
    ]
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
