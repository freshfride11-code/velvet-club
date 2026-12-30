//
//  RealMiamiStreetLayer.swift
//  Velvet Club
//
//  Architecture 1 clean real-GPS Miami street layer.
//
//  Streams crisp wet-asphalt PBR roads, flush limestone sidewalks, raised
//  stone curbs, lane markings, zebra crosswalks, properly grounded 3D USDZ
//  Miami palms, and realistic streetlamps directly into the surgically
//  clipped Google Photorealistic 3D Tiles road corridors at Y = 0.
//

import Foundation
import RealityKit
import simd

@MainActor
final class RealMiamiStreetLayer {

    let root = Entity()

    private let bank = CityMeshBank()
    private var attached = false
    private var activeSegments: [String: Entity] = [:]
    private var lastUpdatePos = SIMD3<Float>(repeating: 99_999)
    private var streamGeneration = 0

    private static let streamRadius: Float = 320.0
    private static let unloadRadius: Float = 400.0

    init() {
        root.name = "realMiamiStreetLayer"
        root.isEnabled = false
    }

    func attach(to parent: Entity) {
        if root.parent == nil {
            parent.addChild(root)
        }
        attached = true
        root.position.y = 0
    }

    func unload() {
        streamGeneration += 1
        for (_, ent) in activeSegments {
            ent.removeFromParent()
        }
        activeSegments.removeAll()
        for child in Array(root.children) {
            child.removeFromParent()
        }
        root.isEnabled = false
        lastUpdatePos = SIMD3<Float>(repeating: 99_999)
    }

    func update(playerPosition: SIMD3<Float>, venue: Venue) {
        // Road polylines are game-frame since Stage 0, so
        // this real-GPS deck would double-draw them. Off
        // unless a pack re-enables it after a hybrid rework.
        let shouldRun = venue == .street && attached
            && Google3DTilesConfig.isHybridActive
            && VelvetPackStore.flag(
                "hybrid.polylineDeck", false)
        root.isEnabled = shouldRun
        guard shouldRun else { return }

        let moved = hypot(
            playerPosition.x - lastUpdatePos.x,
            playerPosition.z - lastUpdatePos.z)
        guard moved >= 12.0 || activeSegments.isEmpty else { return }
        lastUpdatePos = playerPosition

        streamRoadSegments(around: playerPosition)
    }

    // MARK: - Real-GPS Road Corridor Streaming

    private func streamRoadSegments(around playerPos: SIMD3<Float>) {
        var keepKeys: Set<String> = []
        let polys = CityMap.roadPolylines

        for (pIdx, poly) in polys.enumerated() {
            let pts = poly.points
            guard pts.count >= 2 else { continue }
            for segIdx in 0..<(pts.count - 1) {
                let a = pts[segIdx]
                let b = pts[segIdx + 1]
                let midX = (a.x + b.x) * 0.5
                let midZ = (a.y + b.y) * 0.5
                let segLen = hypot(b.x - a.x, b.y - a.y)
                guard segLen > 0.5 else { continue }
                let dist = hypot(midX - playerPos.x, midZ - playerPos.z) - segLen * 0.5
                let key = "rm_\(pIdx)_\(segIdx)"
                if dist <= Self.streamRadius {
                    keepKeys.insert(key)
                    if activeSegments[key] == nil {
                        let segEnt = buildSegment(
                            key: key, poly: poly, a: a, b: b,
                            segIdx: segIdx, allPolys: polys)
                        root.addChild(segEnt)
                        activeSegments[key] = segEnt
                    }
                } else if dist <= Self.unloadRadius, activeSegments[key] != nil {
                    keepKeys.insert(key)
                }
            }
        }

        let staleKeys = activeSegments.keys.filter { !keepKeys.contains($0) }
        for k in staleKeys {
            activeSegments[k]?.removeFromParent()
            activeSegments.removeValue(forKey: k)
        }
    }

    /// True if `(x, z)` lies within `extraPad` metres of ANY real Miami road asphalt.
    private func isOnAnyRoadAsphalt(
        x: Float, z: Float, polys: [CityRoadPolyline], extraPad: Float = 0.45
    ) -> Bool {
        for poly in polys {
            if x >= poly.bounds.minX - extraPad && x <= poly.bounds.maxX + extraPad
                && z >= poly.bounds.minZ - extraPad && z <= poly.bounds.maxZ + extraPad {
                if poly.distanceToCenterline(x: x, z: z) <= poly.halfWidth + extraPad {
                    return true
                }
            }
        }
        return false
    }

    private func buildSegment(
        key: String,
        poly: CityRoadPolyline,
        a: SIMD2<Float>,
        b: SIMD2<Float>,
        segIdx: Int,
        allPolys: [CityRoadPolyline]
    ) -> Entity {
        let holder = Entity()
        holder.name = key

        let dx = b.x - a.x
        let dz = b.y - a.y
        let totalLen = hypot(dx, dz)
        guard totalLen > 0.5 else { return holder }

        let dirX = dx / totalLen
        let dirZ = dz / totalLen
        let rightX = dirZ
        let rightZ = -dirX
        let yaw = atan2(dx, dz)
        let qYaw = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        let halfW = poly.halfWidth
        let fullW = halfW * 2.0
        let isCauseway = poly.kind == "causeway"

        let subStep: Float = 16.0
        let steps = max(1, Int(ceil(totalLen / subStep)))
        let stepLen = totalLen / Float(steps)
        let overlapLen = stepLen + 0.8

        for s in 0..<steps {
            let tMid = (Float(s) + 0.5) / Float(steps)
            let midX = a.x + dx * tMid
            let midZ = a.y + dz * tMid
            let deckY: Float = 0.02

            // 1. Crisp wet-asphalt PBR road deck flush at Y = 0.02
            let deck = bank.entity(
                mesh: bank.box(SIMD3<Float>(fullW, 0.02, overlapLen)),
                material: bank.asphalt,
                at: SIMD3<Float>(midX, deckY - 0.01, midZ),
                name: "realMiamiAsphalt")
            deck.orientation = qYaw
            holder.addChild(deck)

            // 2. Double-yellow center median cleanly above asphalt
            for offset: Float in [-0.15, 0.15] {
                let mx = midX + rightX * offset
                let mz = midZ + rightZ * offset
                let line = bank.entity(
                    mesh: bank.box(SIMD3<Float>(0.11, 0.01, stepLen + 0.15)),
                    material: bank.yellowPaint,
                    at: SIMD3<Float>(mx, deckY + 0.01, mz),
                    name: "realMiamiMedian")
                line.orientation = qYaw
                holder.addChild(line)
            }

            // 3. Crisp white shoulder lines
            for side: Float in [-1, 1] {
                let shOff = side * max(1.0, halfW - 0.36)
                let sx = midX + rightX * shOff
                let sz = midZ + rightZ * shOff
                let shoulder = bank.entity(
                    mesh: bank.box(SIMD3<Float>(0.11, 0.01, stepLen + 0.15)),
                    material: bank.lanePaint,
                    at: SIMD3<Float>(sx, deckY + 0.01, sz),
                    name: "realMiamiShoulder")
                shoulder.orientation = qYaw
                holder.addChild(shoulder)
            }

            // 4. Dashed white lane dividers on 4-lane roads
            if halfW >= 6.0 && (s % 2 == 0) {
                for side: Float in [-1, 1] {
                    let laneOff = side * (halfW * 0.5)
                    let lx = midX + rightX * laneOff
                    let lz = midZ + rightZ * laneOff
                    let dash = bank.entity(
                        mesh: bank.box(SIMD3<Float>(0.13, 0.01, min(4.2, stepLen * 0.55))),
                        material: bank.lanePaint,
                        at: SIMD3<Float>(lx, deckY + 0.01, lz),
                        name: "realMiamiDash")
                    dash.orientation = qYaw
                    holder.addChild(dash)
                }
            }

            // 5. Flanking curbs, sidewalks, grounded palms/lamps & Optical Illusion storefronts
            if !isCauseway {
                for side: Float in [-1, 1] {
                    let curbOff = side * (halfW + 0.12)
                    let cx = midX + rightX * curbOff
                    let cz = midZ + rightZ * curbOff
                    if !isOnAnyRoadAsphalt(x: cx, z: cz, polys: allPolys) {
                        let curb = bank.entity(
                            mesh: bank.box(SIMD3<Float>(0.22, 0.09, overlapLen)),
                            material: bank.curb,
                            at: SIMD3<Float>(cx, 0.045, cz),
                            name: "realMiamiCurb")
                        curb.orientation = qYaw
                        holder.addChild(curb)
                    }

                    let walkOff = side * (halfW + 1.55)
                    let wx = midX + rightX * walkOff
                    let wz = midZ + rightZ * walkOff
                    if !isOnAnyRoadAsphalt(x: wx, z: wz, polys: allPolys) {
                        let walk = bank.entity(
                            mesh: bank.box(SIMD3<Float>(2.6, 0.03, overlapLen)),
                            material: bank.sidewalk,
                            at: SIMD3<Float>(wx, 0.025, wz),
                            name: "realMiamiSidewalk")
                        walk.orientation = qYaw
                        holder.addChild(walk)

                        let propOff = side * (halfW + 2.05)
                        let px = midX + rightX * propOff
                        let pz = midZ + rightZ * propOff
                        if !isOnAnyRoadAsphalt(x: px, z: pz, polys: allPolys) {
                            let phase = (segIdx + s + (side > 0 ? 1 : 0)) % 4
                            if phase == 0 {
                                spawnSidewalkUSDZ(
                                    into: holder,
                                    candidates: [
                                        "park-palm-queen",
                                        "park-palm-date",
                                        "park-palm-coconut-lean",
                                        "city-palm-tall"
                                    ],
                                    seed: abs(Int(px * 17) ^ Int(pz * 31)),
                                    at: SIMD3<Float>(px, 0.04, pz),
                                    yaw: Float(abs(Int(px + pz)) % 6))
                            } else if phase == 2 {
                                let lampYaw = yaw + (side > 0 ? -Float.pi * 0.5 : Float.pi * 0.5)
                                spawnSidewalkUSDZ(
                                    into: holder,
                                    candidates: [
                                        "prop-street-lamp-double",
                                        "city-lamp-banner",
                                        "city-lamp"
                                    ],
                                    seed: 0,
                                    at: SIMD3<Float>(px, 0.04, pz),
                                    yaw: lampYaw)
                            }
                        }
                    }

                    // Optical Illusion Foreground Occlusion: crisp 2-3 story 3D USDZ
                    // Miami storefronts, cafes & Art Deco facades placed right behind
                    // the sidewalk (0..15 m high) to hide melted photogrammetry mold
                    // while real Google Miami skyscrapers tower cleanly above them.
                    let frontOff = side * (halfW + 8.6)
                    let fx = midX + rightX * frontOff
                    let fz = midZ + rightZ * frontOff
                    if !isOnAnyRoadAsphalt(x: fx, z: fz, polys: allPolys, extraPad: 6.2) {
                        let faceYaw = yaw + (side > 0 ? -Float.pi * 0.5 : Float.pi * 0.5)
                        let seed = abs(Int(fx * 29) ^ Int(fz * 67) ^ (segIdx * 13 + s))
                        spawnStorefrontUSDZ(
                            into: holder,
                            worldPos: SIMD3<Float>(fx, 0.03, fz),
                            yaw: faceYaw,
                            seed: seed)
                    }
                }

                // Zebra crosswalk every 6th sub-segment (~96 m)
                if s > 0 && (s % 6 == 0) {
                    let crossSpan = halfW - 0.8
                    var lat: Float = -crossSpan
                    while lat <= crossSpan {
                        let px = midX + rightX * lat
                        let pz = midZ + rightZ * lat
                        let stripe = bank.entity(
                            mesh: bank.box(SIMD3<Float>(0.46, 0.012, 2.5)),
                            material: bank.lanePaint,
                            at: SIMD3<Float>(px, deckY + 0.012, pz),
                            name: "realMiamiCrosswalk")
                        stripe.orientation = qYaw
                        holder.addChild(stripe)
                        lat += 1.05
                    }
                }
            }
        }

        return holder
    }

    /// Loads, scales to sleek eye-level storefront proportions (<= 16 m wide,
    /// <= 10.5 m deep, <= 15 m tall), and grounds a crisp 3D USDZ Miami shop,
    /// cafe, or Art Deco facade behind the sidewalk.
    private func spawnStorefrontUSDZ(
        into holder: Entity,
        worldPos: SIMD3<Float>,
        yaw: Float,
        seed: Int
    ) {
        let catalog = CityAssetCatalog.shared
        let pool: [String]
        if worldPos.x >= 1460 && !catalog.miamiSouthBeachShops.isEmpty {
            pool = catalog.miamiSouthBeachShops + catalog.miamiArtDeco
        } else if worldPos.x < -260 && worldPos.z < -260 && !catalog.miamiWynwoodShops.isEmpty {
            pool = catalog.miamiWynwoodShops + catalog.miamiArtDeco
        } else if !catalog.miamiBrickellRetail.isEmpty {
            pool = catalog.miamiBrickellRetail + catalog.miamiArtDeco
        } else {
            pool = catalog.miamiArtDeco.isEmpty ? catalog.buildings : catalog.miamiArtDeco
        }
        guard !pool.isEmpty else { return }
        let chosen = pool[seed % pool.count]
        guard catalog.exists(chosen) else { return }

        let gen = streamGeneration
        Task { @MainActor [weak self] in
            guard let self, gen == self.streamGeneration else { return }
            guard let clone = await AssetLoader.loadRigidClone(named: chosen),
                  gen == self.streamGeneration,
                  holder.parent != nil else { return }
            let b = clone.visualBounds(relativeTo: nil)
            let ex = b.extents.x
            let ey = b.extents.y
            let ez = b.extents.z
            var sXZ: Float = 1.0
            var sY: Float = 1.0
            if ex.isFinite && ey.isFinite && ez.isFinite
                && ex > 0.1 && ey > 0.1 && ez > 0.1 {
                let maxW: Float = 16.0
                let maxD: Float = 10.5
                let maxH: Float = 14.8
                sXZ = min(1.0, min(maxW / ex, maxD / ez))
                sY = min(sXZ, maxH / ey)
                if ey * sY < 6.5 {
                    sY = min(maxH / ey, 6.5 / ey)
                }
                clone.scale = clone.scale * SIMD3<Float>(sXZ, sY, sXZ)
            }
            var placed = worldPos
            if b.min.y.isFinite && abs(b.min.y) > 0.02 {
                placed.y -= b.min.y * sY
            }
            clone.position = placed
            clone.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
            clone.name = "illusionStorefront_\(chosen)"
            holder.addChild(clone)
        }
    }

    /// Loads and grounds a 3D USDZ palm or streetlamp cleanly at `pos.y`
    /// using its visualBounds.min.y so nothing ever sinks or floats.
    private func spawnSidewalkUSDZ(
        into holder: Entity,
        candidates: [String],
        seed: Int,
        at pos: SIMD3<Float>,
        yaw: Float
    ) {
        let catalog = CityAssetCatalog.shared
        let available = candidates.filter { catalog.exists($0) }
        guard !available.isEmpty else { return }
        let chosen = available[seed % available.count]
        let gen = streamGeneration
        Task { @MainActor [weak self] in
            guard let self, gen == self.streamGeneration else { return }
            guard let clone = await AssetLoader.loadRigidClone(named: chosen),
                  gen == self.streamGeneration,
                  holder.parent != nil else { return }
            var placed = pos
            let b = clone.visualBounds(relativeTo: nil)
            if b.min.y.isFinite && abs(b.min.y) > 0.02 {
                placed.y -= b.min.y
            }
            clone.position = placed
            clone.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
            holder.addChild(clone)
        }
    }
}
