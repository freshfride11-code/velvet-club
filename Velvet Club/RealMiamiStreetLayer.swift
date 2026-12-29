//
//  RealMiamiStreetLayer.swift
//  Velvet Club
//
//  Architecture 1 clean real-GPS Miami street layer.
//
//  Streams crisp wet-asphalt PBR roads, raised stone curbs, limestone
//  sidewalks, lane markings, zebra crosswalks, 3D USDZ Miami palms,
//  realistic streetlamps, and Velvet Club's hero entrance directly inside
//  the surgically clipped Google Photorealistic 3D Tiles road corridors.
//
//  Uses ONLY CityMap.roadPolylines (real WGS84 GPS centerlines) with zero
//  conflicting straight grid, zero grid buildings, zero giant billboards,
//  and zero floating diorama signs.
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
    private var clubHeroLoaded = false
    private var clubHeroEntity: Entity?
    private var lastUpdatePos = SIMD3<Float>(repeating: 99_999)
    private var streamGeneration = 0

    private static let streamRadius: Float = 340.0
    private static let unloadRadius: Float = 420.0

    init() {
        root.name = "realMiamiStreetLayer"
        root.isEnabled = false
    }

    func attach(to parent: Entity) {
        if root.parent == nil {
            parent.addChild(root)
        }
        attached = true
        root.position.y = Google3DTilesConfig.heightOffsetMeters
    }

    func applyHeightOffset(_ meters: Float) {
        root.position.y = meters
    }

    func unload() {
        streamGeneration += 1
        for (_, ent) in activeSegments {
            ent.removeFromParent()
        }
        activeSegments.removeAll()
        clubHeroEntity?.removeFromParent()
        clubHeroEntity = nil
        clubHeroLoaded = false
        for child in Array(root.children) {
            child.removeFromParent()
        }
        root.isEnabled = false
        lastUpdatePos = SIMD3<Float>(repeating: 99_999)
    }

    func update(playerPosition: SIMD3<Float>, venue: Venue) {
        let shouldRun = venue == .street && attached && Google3DTilesConfig.isHybridActive
        root.isEnabled = shouldRun
        guard shouldRun else { return }

        root.position.y = Google3DTilesConfig.heightOffsetMeters

        let moved = hypot(
            playerPosition.x - lastUpdatePos.x,
            playerPosition.z - lastUpdatePos.z)
        guard moved >= 12.0 || activeSegments.isEmpty else { return }
        lastUpdatePos = playerPosition

        ensureVelvetClubHero()
        streamRoadSegments(around: playerPosition)
    }

    // MARK: - Velvet Club Hero Facade on Real Biscayne Blvd

    private func ensureVelvetClubHero() {
        guard !clubHeroLoaded else { return }
        clubHeroLoaded = true
        let gen = streamGeneration
        let catalog = CityAssetCatalog.shared
        guard catalog.exists("landmark-velvet-club") else { return }

        Task { @MainActor [weak self] in
            guard let self, gen == self.streamGeneration else { return }
            guard let clone = await AssetLoader.loadRigidClone(named: "landmark-velvet-club"),
                  gen == self.streamGeneration,
                  self.root.parent != nil else { return }
            let b = clone.visualBounds(relativeTo: nil)
            let ex = b.extents.x
            let ez = b.extents.z
            if ex.isFinite && ez.isFinite && ex > 0.1 && ez > 0.1 {
                let sXZ = min(1.0, min(26.0 / ex, 18.0 / ez))
                clone.scale = clone.scale * SIMD3<Float>(sXZ, max(sXZ, 1.0), sXZ)
            }
            clone.position = SIMD3<Float>(-2.0, 0.04, -19.0)
            clone.orientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
            clone.name = "realMiamiVelvetClubHero"
            self.root.addChild(clone)
            self.clubHeroEntity = clone
        }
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

        // Unload far segments cleanly to keep RAM minimal
        let staleKeys = activeSegments.keys.filter { !keepKeys.contains($0) }
        for k in staleKeys {
            activeSegments[k]?.removeFromParent()
            activeSegments.removeValue(forKey: k)
        }
    }

    /// True if `(x, z)` lies on the driving asphalt of ANY real Miami road polyline.
    private func isOnAnyRoadAsphalt(
        x: Float, z: Float, polys: [CityRoadPolyline]
    ) -> Bool {
        for poly in polys where poly.bounds.contains(x: x, z: z) {
            if poly.distanceToCenterline(x: x, z: z) <= poly.halfWidth + 0.4 {
                return true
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
        let overlapLen = stepLen + 0.9

        for s in 0..<steps {
            let tMid = (Float(s) + 0.5) / Float(steps)
            let midX = a.x + dx * tMid
            let midZ = a.y + dz * tMid
            let deckY: Float = 0.04

            // 1. Crisp wet-asphalt PBR road deck
            let deck = bank.entity(
                mesh: bank.box(SIMD3<Float>(fullW, 0.024, overlapLen)),
                material: bank.asphalt,
                at: SIMD3<Float>(midX, deckY - 0.012, midZ),
                name: "realMiamiAsphalt")
            deck.orientation = qYaw
            holder.addChild(deck)

            // 2. Double-yellow center median
            for offset: Float in [-0.15, 0.15] {
                let mx = midX + rightX * offset
                let mz = midZ + rightZ * offset
                let line = bank.entity(
                    mesh: bank.box(SIMD3<Float>(0.11, 0.012, stepLen + 0.2)),
                    material: bank.yellowPaint,
                    at: SIMD3<Float>(mx, deckY + 0.012, mz),
                    name: "realMiamiMedian")
                line.orientation = qYaw
                holder.addChild(line)
            }

            // 3. White shoulder lines
            for side: Float in [-1, 1] {
                let shOff = side * max(1.0, halfW - 0.36)
                let sx = midX + rightX * shOff
                let sz = midZ + rightZ * shOff
                let shoulder = bank.entity(
                    mesh: bank.box(SIMD3<Float>(0.11, 0.012, stepLen + 0.2)),
                    material: bank.lanePaint,
                    at: SIMD3<Float>(sx, deckY + 0.012, sz),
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
                        mesh: bank.box(SIMD3<Float>(0.13, 0.012, min(4.2, stepLen * 0.55))),
                        material: bank.lanePaint,
                        at: SIMD3<Float>(lx, deckY + 0.012, lz),
                        name: "realMiamiDash")
                    dash.orientation = qYaw
                    holder.addChild(dash)
                }
            }

            // 5. Flanking limestone sidewalks, raised stone curbs, 3D palms & streetlamps
            if !isCauseway {
                for side: Float in [-1, 1] {
                    let curbOff = side * (halfW + 0.14)
                    let cx = midX + rightX * curbOff
                    let cz = midZ + rightZ * curbOff
                    if !isOnAnyRoadAsphalt(x: cx, z: cz, polys: allPolys) {
                        let curb = bank.entity(
                            mesh: bank.box(SIMD3<Float>(0.26, 0.13, overlapLen)),
                            material: bank.curb,
                            at: SIMD3<Float>(cx, 0.072, cz),
                            name: "realMiamiCurb")
                        curb.orientation = qYaw
                        holder.addChild(curb)
                    }

                    let walkOff = side * (halfW + 1.85)
                    let wx = midX + rightX * walkOff
                    let wz = midZ + rightZ * walkOff
                    if !isOnAnyRoadAsphalt(x: wx, z: wz, polys: allPolys) {
                        let walk = bank.entity(
                            mesh: bank.box(SIMD3<Float>(3.2, 0.05, overlapLen)),
                            material: bank.sidewalk,
                            at: SIMD3<Float>(wx, 0.046, wz),
                            name: "realMiamiSidewalk")
                        walk.orientation = qYaw
                        holder.addChild(walk)

                        // Alternate crisp 3D USDZ Miami palms & realistic streetlamps
                        let propOff = side * (halfW + 2.15)
                        let px = midX + rightX * propOff
                        let pz = midZ + rightZ * propOff
                        if !isOnAnyRoadAsphalt(x: px, z: pz, polys: allPolys) {
                            let phase = (segIdx + s + (side > 0 ? 1 : 0)) % 3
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
                                    at: SIMD3<Float>(px, 0.05, pz),
                                    yaw: Float(abs(Int(px + pz)) % 6))
                            } else if phase == 1 {
                                let lampYaw = yaw + (side > 0 ? -Float.pi * 0.5 : Float.pi * 0.5)
                                spawnSidewalkUSDZ(
                                    into: holder,
                                    candidates: [
                                        "prop-street-lamp-double",
                                        "city-lamp-banner",
                                        "city-lamp"
                                    ],
                                    seed: 0,
                                    at: SIMD3<Float>(px, 0.05, pz),
                                    yaw: lampYaw)
                            }
                        }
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
                            mesh: bank.box(SIMD3<Float>(0.46, 0.014, 2.5)),
                            material: bank.lanePaint,
                            at: SIMD3<Float>(px, deckY + 0.014, pz),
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
            clone.position = pos
            clone.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
            holder.addChild(clone)
        }
    }
}
