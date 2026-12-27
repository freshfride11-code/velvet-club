//
//  Collision.swift
//  Velvet City
//
//  Capsule collision for every character. Allen rule:
//  nobody walks through walls, buildings, tables, cars,
//  furniture or people, ever. Characters are circles on
//  the floor plan with a body radius. Static geometry is
//  axis aligned boxes and circles registered per venue in
//  VenueLayout from the Blender layout docs. Movement is
//  substepped so a fast frame cannot tunnel through a
//  thin partition, and push-out resolution gives wall
//  sliding for free: the part of the step along the wall
//  survives, the part into the wall is removed.
//

import Foundation
import simd

/// One static obstacle on the floor plan. Boxes are
/// walls, counters, sofas, cars, pews, racks, buildings.
/// Circles are tables, stools, poles, plants, urns.
enum Collider {
    case box(minX: Float, maxX: Float, minZ: Float, maxZ: Float)
    case circle(x: Float, z: Float, radius: Float)

    /// True when a body circle at point overlaps this
    /// obstacle. Used for steering probes and seat
    /// line of sight checks.
    func blocks(_ point: SIMD2<Float>, radius: Float) -> Bool {
        switch self {
        case let .box(minX, maxX, minZ, maxZ):
            let cx = min(max(point.x, minX), maxX)
            let cz = min(max(point.y, minZ), maxZ)
            let dx = point.x - cx
            let dz = point.y - cz
            return dx * dx + dz * dz < radius * radius
        case let .circle(x, z, r):
            let dx = point.x - x
            let dz = point.y - z
            let sum = r + radius
            return dx * dx + dz * dz < sum * sum
        }
    }

    /// Pushes a body circle out of this obstacle along
    /// the shortest exit. Centre inside a box exits by
    /// the nearest face, so a character can never stay
    /// embedded in furniture.
    func pushOut(_ point: SIMD2<Float>,
                 radius: Float) -> SIMD2<Float> {
        switch self {
        case let .box(minX, maxX, minZ, maxZ):
            let cx = min(max(point.x, minX), maxX)
            let cz = min(max(point.y, minZ), maxZ)
            let dx = point.x - cx
            let dz = point.y - cz
            let distSq = dx * dx + dz * dz
            if distSq > 0.000001 {
                let dist = sqrt(distSq)
                if dist >= radius { return point }
                return SIMD2<Float>(cx + dx / dist * radius,
                                    cz + dz / dist * radius)
            }
            // Centre inside the box: exit nearest face.
            let exits: [(Float, SIMD2<Float>)] = [
                (point.x - minX, SIMD2<Float>(minX - radius, point.y)),
                (maxX - point.x, SIMD2<Float>(maxX + radius, point.y)),
                (point.y - minZ, SIMD2<Float>(point.x, minZ - radius)),
                (maxZ - point.y, SIMD2<Float>(point.x, maxZ + radius))
            ]
            return exits.min { $0.0 < $1.0 }?.1 ?? point
        case let .circle(x, z, r):
            let dx = point.x - x
            let dz = point.y - z
            let sum = r + radius
            let distSq = dx * dx + dz * dz
            if distSq >= sum * sum { return point }
            if distSq < 0.000001 {
                return SIMD2<Float>(x + sum, z)
            }
            let dist = sqrt(distSq)
            return SIMD2<Float>(x + dx / dist * sum,
                                z + dz / dist * sum)
        }
    }

    /// Segment against obstacle, for seat line of sight:
    /// a Sit prompt must not trigger through a wall.
    func blocksSegment(from a: SIMD2<Float>,
                       to b: SIMD2<Float>,
                       endClearance: Float = Float(VelvetPackStore.number("collision.segmentEndClearance", 0.55))) -> Bool {
        // Sampled test, step 0.15 m. Seats are within
        // 2.2 m, so at most 15 samples per obstacle.
        // Samples within endClearance of the target do
        // not count: a seat sits inside its own sofa
        // collider, and that must not block itself.
        let length = simd_distance(a, b)
        let steps = max(1, Int(length / max(Float(VelvetPackStore.number("collision.segmentStep", 0.15)), 0.001)))
        for i in 1..<steps {
            let t = Float(i) / Float(steps)
            let sample = a + (b - a) * t
            if simd_distance(sample, b) < endClearance {
                continue
            }
            if blocks(sample, radius: Float(VelvetPackStore.number("collision.segmentProbeRadius", 0.05))) {
                return true
            }
        }
        return false
    }
}

/// A walkable rectangle. Most venues have one, the
/// street has a main block plus the intersection arm.
struct WalkArea {
    let minX: Float
    let maxX: Float
    let minZ: Float
    let maxZ: Float

    func clamped(_ point: SIMD2<Float>,
                 radius: Float) -> SIMD2<Float> {
        SIMD2<Float>(
            min(max(point.x, minX + radius), maxX - radius),
            min(max(point.y, minZ + radius), maxZ - radius))
    }

    func contains(_ point: SIMD2<Float>,
                  radius: Float) -> Bool {
        point.x >= minX + radius && point.x <= maxX - radius
            && point.y >= minZ + radius
            && point.y <= maxZ - radius
    }
}

/// A raised floor zone: club VIP tiers and dance floor,
/// chapel altar platform. Characters stand on the
/// highest zone under them instead of sinking into it.
struct GroundZone {
    let minX: Float
    let maxX: Float
    let minZ: Float
    let maxZ: Float
    let height: Float

    func contains(_ point: SIMD2<Float>) -> Bool {
        point.x >= minX && point.x <= maxX
            && point.y >= minZ && point.y <= maxZ
    }
}

enum Collision {
    /// Body radius for player and NPCs. Shoulders are
    /// about 0.45 m wide, so 0.34 keeps a small personal
    /// space bubble and stops clipping through table
    /// edges and door frames.
    static var bodyRadius: Float { Float(VelvetPackStore.number("collision.playerRadius", 0.34)) }
    /// Crowd members stand and dance in place, slightly
    /// wider so the player cannot squeeze through them.
    static var crowdRadius: Float { Float(VelvetPackStore.number("collision.crowdRadius", 0.38)) }

    /// True when a camera sample sits inside any obstacle.
    static func cameraBlocked(at point: SIMD2<Float>,
                              colliders: [Collider],
                              radius: Float = Float(VelvetPackStore.number("collision.cameraRadius", 0.42))) -> Bool {
        for collider in colliders where collider.blocks(
            point, radius: radius) {
            return true
        }
        return false
    }

    /// Resolves a floor position against walk areas,
    /// static colliders and other people. Iterates so
    /// corners between two obstacles settle instead of
    /// jittering. People are dynamic circles with the
    /// same body radius.
    static func resolve(_ position: SIMD3<Float>,
                        radius: Float = bodyRadius,
                        areas: [WalkArea],
                        colliders: [Collider],
                        people: [SIMD2<Float>] = [])
        -> SIMD3<Float> {
        var point = SIMD2<Float>(position.x, position.z)
        let peopleRadius = bodyRadius
        for _ in 0..<max(1, Int(VelvetPackStore.number("collision.resolveIterations", 3))) {
            point = clampToAreas(point, radius: radius,
                                 areas: areas)
            for collider in colliders {
                point = collider.pushOut(point, radius: radius)
            }
            for person in people {
                point = Collider.circle(
                    x: person.x, z: person.y,
                    radius: peopleRadius)
                    .pushOut(point, radius: radius)
            }
        }
        point = clampToAreas(point, radius: radius, areas: areas)
        return SIMD3<Float>(point.x, 0, point.y)
    }

    /// Moves a character by delta with collision.
    /// Substeps of at most 0.05 m stop tunnelling
    /// through thin partitions at any frame rate, and
    /// push-out after each substep slides the character
    /// along walls and around furniture.
    static func move(from position: SIMD3<Float>,
                     delta: SIMD3<Float>,
                     radius: Float = bodyRadius,
                     areas: [WalkArea],
                     colliders: [Collider],
                     people: [SIMD2<Float>] = [])
        -> SIMD3<Float> {
        let length = simd_length(
            SIMD2<Float>(delta.x, delta.z))
        if length < 0.0001 {
            return resolve(position, radius: radius,
                           areas: areas, colliders: colliders,
                           people: people)
        }
        let steps = max(1, Int(ceil(length / max(Float(VelvetPackStore.number("collision.moveSubstep", 0.05)), 0.001))))
        let step = delta / Float(steps)
        var current = position
        for _ in 0..<steps {
            current = resolve(current + step, radius: radius,
                              areas: areas, colliders: colliders,
                              people: people)
        }
        return current
    }

    /// True when a body circle at point overlaps any
    /// static collider or person, or leaves the walk
    /// areas. Steering probes use this.
    static func isBlocked(_ point: SIMD2<Float>,
                          radius: Float = bodyRadius,
                          areas: [WalkArea],
                          colliders: [Collider],
                          people: [SIMD2<Float>] = []) -> Bool {
        if !areas.contains(where: { $0.contains(point, radius: radius) }) {
            return true
        }
        for collider in colliders
        where collider.blocks(point, radius: radius) {
            return true
        }
        for person in people {
            if simd_distance(point, person)
                < radius + bodyRadius {
                return true
            }
        }
        return false
    }

    /// Steering for NPCs: pick the direction closest to
    /// the target direction whose probe point ahead is
    /// clear. Tries straight, then widening turns both
    /// ways, so NPCs walk around tables, cars and people
    /// instead of grinding against them. Returns the
    /// desired direction when everything is blocked;
    /// collision resolution still stops penetration and
    /// the stuck check in GameViewModel repicks.
    static func steer(from position: SIMD3<Float>,
                      toward target: SIMD3<Float>,
                      areas: [WalkArea],
                      colliders: [Collider],
                      people: [SIMD2<Float>] = [])
        -> SIMD3<Float> {
        let toTarget = SIMD2<Float>(target.x - position.x,
                                    target.z - position.z)
        let distance = simd_length(toTarget)
        if distance < 0.001 { return SIMD3<Float>(0, 0, 1) }
        let desired = toTarget / distance
        let here = SIMD2<Float>(position.x, position.z)
        // Probe further when the target is far, shorter
        // when arriving so NPCs can settle into spots
        // near furniture.
        let probe = min(Float(VelvetPackStore.number("collision.steerProbeMax", 1.0)), max(Float(VelvetPackStore.number("collision.steerProbeMin", 0.45)), distance))
        let authoredTurns: [Float] = [0, 0.35, -0.35, 0.7, -0.7,
                              1.1, -1.1, 1.6, -1.6]
        let packTurns = VelvetPackStore.list(
            "collision.steerTurns", []).compactMap { Float($0) }
        let turns = packTurns.isEmpty ? authoredTurns : packTurns
        // Long probe first for open floor, short probe
        // for door gaps and tight furniture lanes where
        // a full metre lookahead always hits something.
        for probeLength in [probe, Float(VelvetPackStore.number("collision.steerProbeMid", 0.6)), Float(VelvetPackStore.number("collision.steerProbeShort", 0.4))] {
            for turn in turns {
                let c = cos(turn)
                let s = sin(turn)
                let dir = SIMD2<Float>(
                    desired.x * c - desired.y * s,
                    desired.x * s + desired.y * c)
                if !isBlocked(here + dir * probeLength,
                              areas: areas,
                              colliders: colliders,
                              people: people) {
                    return SIMD3<Float>(dir.x, 0, dir.y)
                }
            }
        }
        return SIMD3<Float>(desired.x, 0, desired.y)
    }

    private static func clampToAreas(_ point: SIMD2<Float>,
                                     radius: Float,
                                     areas: [WalkArea])
        -> SIMD2<Float> {
        if areas.contains(where: {
            $0.contains(point, radius: radius)
        }) {
            return point
        }
        // Outside every area: clamp into the nearest one.
        var best = point
        var bestDistance = Float.greatestFiniteMagnitude
        for area in areas {
            let clamped = area.clamped(point, radius: radius)
            let d = simd_distance(point, clamped)
            if d < bestDistance {
                bestDistance = d
                best = clamped
            }
        }
        return best
    }
}


/// Registry of colliders for everything the streamed
/// city actually places: trees, palms, lamps, benches,
/// planters, buildings, signs, props. The hand-authored
/// VenueLayout street list never matched the procedural
/// placements (palms at z 2.8 / 18.8 vs discs at z -2.7 /
/// 11.85), so the player walked through trunks. Every
/// placement now registers its own footprint here, keyed
/// by the chunk holder that owns it, and the street
/// layout merges the nearby entries into every move,
/// resolve and steer. Lock-guarded like VelvetPackStore
/// so nonisolated collision code can read it.
enum CityColliderRegistry {
    private static let lock = NSLock()
    private nonisolated(unsafe) static var byOwner:
        [String: [Collider]] = [:]

    static func register(owner: String, _ collider: Collider) {
        lock.lock()
        defer { lock.unlock() }
        byOwner[owner, default: []].append(collider)
    }

    static func register(owner: String,
                         _ colliders: [Collider]) {
        guard !colliders.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        byOwner[owner, default: []].append(
            contentsOf: colliders)
    }

    /// Drops one owner's colliders (chunk rebuilt or
    /// unloaded) so stale footprints never block empty
    /// pavement.
    static func clear(owner: String) {
        lock.lock()
        defer { lock.unlock() }
        byOwner[owner] = nil
    }

    static func clear(prefix: String) {
        lock.lock()
        defer { lock.unlock() }
        for key in Array(byOwner.keys)
        where key.hasPrefix(prefix) {
            byOwner[key] = nil
        }
    }

    static func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        byOwner.removeAll()
    }

    /// Server scene DSL: drop colliders centred within
    /// radius of a point, so removing a visible prop can
    /// also remove its footprint instead of leaving an
    /// invisible wall. Returns how many were dropped.
    @discardableResult
    static func removeNear(_ point: SIMD3<Float>,
                           radius: Float) -> Int {
        lock.lock()
        defer { lock.unlock() }
        var removed = 0
        for owner in Array(byOwner.keys) {
            let kept = (byOwner[owner] ?? []).filter { collider in
                let centre: SIMD2<Float>
                switch collider {
                case let .box(minX, maxX, minZ, maxZ):
                    centre = SIMD2<Float>((minX + maxX) * 0.5,
                                          (minZ + maxZ) * 0.5)
                case let .circle(x, z, _):
                    centre = SIMD2<Float>(x, z)
                }
                let drop = simd_distance(
                    centre, SIMD2<Float>(point.x, point.z)) <= radius
                if drop { removed += 1 }
                return !drop
            }
            byOwner[owner] = kept.isEmpty ? nil : kept
        }
        return removed
    }

    static var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return byOwner.values.reduce(0) { $0 + $1.count }
    }

    /// Colliders whose centre is within radius of a
    /// point. Movement only ever needs the local set,
    /// so resolve stays cheap with thousands resident.
    static func near(_ point: SIMD3<Float>,
                     radius: Float = Float(
                        VelvetPackStore.number(
                            "collision.registryRadius", 34)))
        -> [Collider] {
        lock.lock()
        let snapshot = byOwner
        lock.unlock()
        var result: [Collider] = []
        for colliders in snapshot.values {
            for collider in colliders {
                let centre: SIMD2<Float>
                switch collider {
                case let .box(minX, maxX, minZ, maxZ):
                    centre = SIMD2<Float>(
                        (minX + maxX) * 0.5,
                        (minZ + maxZ) * 0.5)
                    // Big building boxes count when the
                    // point is near any edge, not just
                    // near the centre.
                    let reach = radius
                        + max(maxX - minX, maxZ - minZ) * 0.5
                    if simd_distance(
                        centre,
                        SIMD2<Float>(point.x, point.z))
                        <= reach {
                        result.append(collider)
                    }
                    continue
                case let .circle(x, z, _):
                    centre = SIMD2<Float>(x, z)
                }
                if simd_distance(
                    centre, SIMD2<Float>(point.x, point.z))
                    <= radius {
                    result.append(collider)
                }
            }
        }
        return result
    }
}

/// Grid A-star over the static colliders. Steering
/// alone cannot thread a 0.9 m door gap or find the
/// gap in a VIP rope, so NPCs plan a path on a 0.5 m
/// grid when they pick a target, then follow it with
/// steering for people avoidance. Grid cells are
/// blocked when a body circle at the cell centre
/// overlaps a collider or leaves the walk areas.
enum Pathfinding {
    static var cellSize: Float { Float(VelvetPackStore.number("collision.pathCellSize", 0.5)) }

    static func path(from start: SIMD3<Float>,
                     to target: SIMD3<Float>,
                     areas: [WalkArea],
                     colliders: [Collider]) -> [SIMD3<Float>] {
        guard let bounds = areas.first else { return [target] }
        var minX = bounds.minX, maxX = bounds.maxX
        var minZ = bounds.minZ, maxZ = bounds.maxZ
        for area in areas {
            minX = min(minX, area.minX)
            maxX = max(maxX, area.maxX)
            minZ = min(minZ, area.minZ)
            maxZ = max(maxZ, area.maxZ)
        }
        // Bound the grid to the route segment plus a
        // detour margin. Street areas now span the
        // whole city; a full-city grid per NPC target
        // is a visible hitch for no better route.
        let pad = Float(VelvetPackStore.number(
            "collision.pathGridPad", 28))
        minX = max(minX, min(start.x, target.x) - pad)
        maxX = min(maxX, max(start.x, target.x) + pad)
        minZ = max(minZ, min(start.z, target.z) - pad)
        maxZ = min(maxZ, max(start.z, target.z) + pad)
        // Stretched city routes span 180 m. A 0.5 m grid
        // over the whole street is 42k cells checked
        // against every collider, a visible hitch when an
        // NPC picks a far target. Long routes use 1 m
        // cells, street gaps are wide; indoor venues keep
        // 0.5 m for door gaps and rope openings.
        let cellSize: Float = (maxX - minX) > Float(VelvetPackStore.number("collision.pathLongThreshold", 90)) ? Float(VelvetPackStore.number("collision.pathLongCellSize", 1.0)) : Self.cellSize
        let cols = max(1, Int((maxX - minX) / cellSize) + 1)
        let rows = max(1, Int((maxZ - minZ) / cellSize) + 1)
        func centre(_ col: Int, _ row: Int) -> SIMD2<Float> {
            SIMD2<Float>(minX + (Float(col) + 0.5) * cellSize,
                         minZ + (Float(row) + 0.5) * cellSize)
        }
        func cell(of point: SIMD3<Float>) -> (Int, Int) {
            let col = Int((point.x - minX) / cellSize)
            let row = Int((point.z - minZ) / cellSize)
            return (min(max(col, 0), cols - 1),
                    min(max(row, 0), rows - 1))
        }
        var blocked = [Bool](repeating: false,
                             count: cols * rows)
        for row in 0..<rows {
            for col in 0..<cols {
                blocked[row * cols + col] = Collision.isBlocked(
                    centre(col, row), radius: Float(VelvetPackStore.number("collision.pathBodyRadius", 0.30)),
                    areas: areas, colliders: colliders)
            }
        }
        let startCell = cell(of: start)
        let targetCell = cell(of: target)
        let startIndex = startCell.1 * cols + startCell.0
        let targetIndex = targetCell.1 * cols + targetCell.0
        blocked[startIndex] = false
        blocked[targetIndex] = false

        var cameFrom = [Int](repeating: -1, count: cols * rows)
        var cost = [Float](repeating: .infinity,
                           count: cols * rows)
        var closed = [Bool](repeating: false,
                            count: cols * rows)
        cost[startIndex] = 0
        var open: [(index: Int, score: Float)] = [
            (startIndex, 0)
        ]
        func heuristic(_ index: Int) -> Float {
            let col = index % cols
            let row = index / cols
            let dx = Float(col - targetCell.0)
            let dz = Float(row - targetCell.1)
            return sqrt(dx * dx + dz * dz) * cellSize
        }
        let steps: [(Int, Int, Float)] = [
            (1, 0, 1), (-1, 0, 1), (0, 1, 1), (0, -1, 1),
            (1, 1, 1.414), (1, -1, 1.414),
            (-1, 1, 1.414), (-1, -1, 1.414)
        ]
        while !open.isEmpty {
            var bestAt = 0
            for i in open.indices
            where open[i].score < open[bestAt].score {
                bestAt = i
            }
            let current = open.remove(at: bestAt).index
            if current == targetIndex { break }
            if closed[current] { continue }
            closed[current] = true
            let col = current % cols
            let row = current / cols
            for (dc, dr, stepCost) in steps {
                let nc = col + dc
                let nr = row + dr
                if nc < 0 || nc >= cols || nr < 0 || nr >= rows {
                    continue
                }
                let next = nr * cols + nc
                if blocked[next] || closed[next] { continue }
                // No corner cutting through furniture.
                if dc != 0 && dr != 0
                    && (blocked[row * cols + nc]
                        || blocked[nr * cols + col]) {
                    continue
                }
                let newCost = cost[current]
                    + stepCost * cellSize
                if newCost < cost[next] {
                    cost[next] = newCost
                    cameFrom[next] = current
                    open.append(
                        (next, newCost + heuristic(next)))
                }
            }
        }
        if cameFrom[targetIndex] == -1
            && targetIndex != startIndex {
            // No route: steering fallback, stuck check
            // will repick. Never walk through to get there.
            return [target]
        }
        var indices: [Int] = []
        var cursor = targetIndex
        while cursor != -1 {
            indices.append(cursor)
            if cursor == startIndex { break }
            cursor = cameFrom[cursor]
        }
        indices.reverse()
        // Simplify: keep points where direction changes,
        // plus every fourth point on long straights.
        var points: [SIMD3<Float>] = []
        for (i, index) in indices.enumerated() {
            let keep = i == 0 || i == indices.count - 1
                || i % max(1, Int(VelvetPackStore.number("collision.pathSimplifyEvery", 4))) == 0
                || (indices[i] - indices[i - 1])
                    != (indices[i + 1] - indices[i])
            if keep {
                let c = centre(index % cols, index / cols)
                points.append(SIMD3<Float>(c.x, 0, c.y))
            }
        }
        points.append(target)
        return points
    }
}
