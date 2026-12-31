//
//  VenueBuilder.swift
//  Velvet City
//
//  Procedural Vice City / Miami district dressing for
//  streamed chunks: asphalt, raised curbs, lane paint,
//  set-back Art Deco and downtown shells, palms, park,
//  dining courtyard, arena plaza and the beachfront.
//  Every mesh sits on y = 0. Shared CityMeshBank
//  materials keep the Medium RAM budget intact.
//

import Foundation
import RealityKit
import UIKit
import simd

@MainActor
enum VenueBuilder {

    static func buildChunk(
        holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        full: Bool
    ) {
        // districtDefs street density/light, read once
        // per chunk build by the helpers below.
        addGround(to: holder, origin: origin, bank: bank, detailed: full)
        // Diagonal/curved roads (Biscayne-Brickell S-curve,
        // Coral Way, causeways) render as ribbons above the
        // grid decks.
        addCurvedRoads(to: holder, origin: origin,
                       bank: bank, detailed: full)
        addLots(to: holder, origin: origin, bank: bank, full: full)
        addStripDressing(to: holder, origin: origin,
                         bank: bank, full: full)
        addMiamiDressing(to: holder, origin: origin,
                         bank: bank, full: full)
        addCanalMarina(to: holder, origin: origin, bank: bank, full: full)
        MiamiLandmarks.buildChunk(holder: holder, origin: origin, bank: bank, full: full)
        if full {
            if VelvetPackStore.flag(
                "venue.furnitureEnabled", true) {
                addFurniture(to: holder, origin: origin, bank: bank)
            }
            addVenues(to: holder, origin: origin, bank: bank, full: true)
            addPark(to: holder, origin: origin, bank: bank)
            addDiningCourt(to: holder, origin: origin, bank: bank)
            addArena(to: holder, origin: origin, bank: bank)
            addClubForecourt(to: holder, origin: origin, bank: bank)
            addStreetDetails(to: holder, origin: origin, bank: bank)
            addBeachfront(to: holder, origin: origin, bank: bank)
            if VelvetPackStore.flag(
                "venue.signpostsEnabled", true) {
                addSignposts(to: holder, origin: origin, bank: bank)
            }
        } else {
            // Dining buildings and their door-gap
            // colliders exist in shell chunks too, so a
            // restaurant never pops in or loses its
            // walls at the full-chunk boundary.
            addVenues(to: holder, origin: origin, bank: bank, full: false)
            addBeachfront(to: holder, origin: origin, bank: bank)
        }
    }

    // MARK: - Ground, roads, paint

    private static func addGround(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        detailed: Bool
    ) {
        let chunkMinX = origin.x
        let chunkMaxX = origin.x + CityMap.chunkSize
        let chunkMinZ = origin.z
        let chunkMaxZ = origin.z + CityMap.chunkSize

        // 1. Base terrain tiles (16 m grid keeps 160 m chunks light in RAM and draw calls).
        // Islands, sand, parks, and urban ground sit at y = 0.024..0.028 cleanly above
        // Gerstner water at y = 0.016 so Biscayne Bay islands stay dry and crisp.
        let tile: Float = Float(VelvetPackStore.number("venue.groundTileSize", 16))
        var z: Float = 0
        while z < CityMap.chunkSize {
            var x: Float = 0
            while x < CityMap.chunkSize {
                let wx = origin.x + x + tile * 0.5
                let wz = origin.z + z + tile * 0.5
                let local = SIMD3<Float>(x + tile * 0.5, 0, z + tile * 0.5)
                if CityMap.isWater(x: wx, z: wz) {
                    holder.addChild(bank.entity(
                        mesh: bank.plane(width: tile, depth: tile),
                        material: bank.water,
                        at: SIMD3<Float>(local.x, 0.008, local.z),
                        name: "waterTile"))
                } else if CityMap.isBeach(x: wx, z: wz) {
                    holder.addChild(bank.entity(
                        mesh: bank.plane(width: tile, depth: tile),
                        material: bank.sand,
                        at: SIMD3<Float>(local.x, 0.026, local.z),
                        name: "sandTile"))
                } else if CityMap.isPark(x: wx, z: wz) {
                    holder.addChild(bank.entity(
                        mesh: bank.plane(width: tile, depth: tile),
                        material: bank.grass,
                        at: SIMD3<Float>(local.x, 0.028, local.z),
                        name: "parkTile"))
                } else {
                    holder.addChild(bank.entity(
                        mesh: bank.plane(width: tile, depth: tile),
                        material: bank.sidewalk,
                        at: SIMD3<Float>(local.x, 0.024, local.z),
                        name: "urbanBaseTile"))
                }
                x += tile
            }
            z += tile
        }

        // 1b. Shimmering turquoise Gerstner water across Biscayne Bay, Miami River, and Atlantic Ocean
        for (wIdx, water) in CityMap.waterRects.enumerated() {
            let wx1 = max(chunkMinX, water.minX)
            let wx2 = min(chunkMaxX, water.maxX)
            let wz1 = max(chunkMinZ, water.minZ)
            let wz2 = min(chunkMaxZ, water.maxZ)
            if wx2 - wx1 > 0.5 && wz2 - wz1 > 0.5 {
                holder.addChild(GerstnerWater.makeSurface(
                    centre: SIMD3<Float>(
                        (wx1 + wx2) * 0.5 - origin.x, -1.15,
                        (wz1 + wz2) * 0.5 - origin.z),
                    width: wx2 - wx1, depth: wz2 - wz1,
                    name: "biscayneWater_\(wIdx)"))
            }
        }

        // 2. North-South avenues + sloped arched Miami River & island connector bridges
        let segStep = Float(VelvetPackStore.number("venue.roadSegmentLength", 16.0))
        for road in CityMap.northSouthRoads {
            let centre = road.x
            let nsHalf = road.halfWidth
            let rx1 = max(chunkMinX, centre - nsHalf)
            let rx2 = min(chunkMaxX, centre + nsHalf)
            let rz1 = max(chunkMinZ, road.minZ)
            let rz2 = min(chunkMaxZ, road.maxZ)
            guard rx2 - rx1 > 0.2, rz2 - rz1 > 0.2 else { continue }
            var segZ = rz1
            while segZ < rz2 {
                let probeY = CityMap.bridgeHeight(x: centre, z: segZ + 4)
                let onBridgeNow = (CityMap.isBridge(x: centre, z: segZ + 4)
                    && CityMap.isWater(x: centre, z: segZ + 4)) || probeY > 0.01
                let step = onBridgeNow ? min(8.0, segStep) : segStep
                let nextZ = min(rz2, segZ + step)
                let segDepth = nextZ - segZ
                let segWidth = rx2 - rx1
                let lx = (rx1 + rx2) * 0.5 - origin.x
                let lz = (segZ + nextZ) * 0.5 - origin.z
                let midZ = (segZ + nextZ) * 0.5
                let y0 = CityMap.bridgeHeight(x: centre, z: segZ)
                let y1 = CityMap.bridgeHeight(x: centre, z: nextZ)
                let midY = (y0 + y1) * 0.5
                let dy = y1 - y0
                let onBridge = onBridgeNow || midY > 0.01
                let deckY: Float = onBridge ? midY + 0.048 : 0.032
                let slopedDepth = onBridge ? hypot(segDepth, dy) + 0.14 : segDepth
                let tiltX: Float = onBridge ? -atan2(dy, max(0.01, segDepth)) : 0
                let qTilt = simd_quatf(angle: tiltX, axis: SIMD3<Float>(1, 0, 0))

                if onBridge {
                    // Solid structural girder deck with asphalt surface flush at deckY
                    let girder = bank.entity(
                        mesh: bank.box(SIMD3<Float>(segWidth, 0.44, slopedDepth)),
                        material: bank.roadSurface,
                        at: SIMD3<Float>(lx, deckY - 0.22, lz),
                        name: "canalBridgeDeck")
                    girder.orientation = qTilt
                    holder.addChild(girder)
                } else {
                    holder.addChild(bank.entity(
                        mesh: bank.plane(width: segWidth, depth: segDepth),
                        material: bank.roadSurface,
                        at: SIMD3<Float>(lx, deckY, lz),
                        name: "nsAsphalt"))
                }
                if onBridge && segDepth > 0.25 {
                    for side: Float in [-1, 1] {
                        let walkX = centre + side * (nsHalf + 1.7)
                        if walkX >= chunkMinX && walkX < chunkMaxX {
                            let walk = bank.entity(
                                mesh: bank.box(SIMD3<Float>(3.4, 0.36, slopedDepth)),
                                material: bank.sidewalk,
                                at: SIMD3<Float>(walkX - origin.x, deckY - 0.10, lz),
                                name: "bridgeWalkway")
                            walk.orientation = qTilt
                            holder.addChild(walk)
                        }
                        let railX = centre + side * (nsHalf + 3.25)
                        if railX >= chunkMinX && railX < chunkMaxX {
                            let rail = bank.entity(
                                mesh: bank.box(SIMD3<Float>(0.34, 0.96, slopedDepth)),
                                material: bank.curb,
                                at: SIMD3<Float>(railX - origin.x, deckY + 0.46, lz),
                                name: "bridgeParapet")
                            rail.orientation = qTilt
                            holder.addChild(rail)
                        }
                    }
                    // Concrete support piers dropping from bridge arch into the river/bay every ~24 m
                    if midY > 0.8 && abs(midZ.truncatingRemainder(dividingBy: 24)) < step * 0.65 {
                        let pierH = midY + 1.2
                        for side: Float in [-1, 1] {
                            let px = centre + side * (nsHalf + 1.2)
                            if px >= chunkMinX && px < chunkMaxX {
                                holder.addChild(bank.entity(
                                    mesh: bank.box(SIMD3<Float>(1.3, pierH, 1.5)),
                                    material: bank.curb,
                                    at: SIMD3<Float>(px - origin.x, pierH * 0.5 - 1.2, lz),
                                    name: "bridgePier"))
                            }
                        }
                    }
                }
                if detailed && segDepth > 0.25 {
                    let inEW = CityMap.eastWestRoads.contains {
                        centre >= $0.minX - 0.5 && centre <= $0.maxX + 0.5
                            && midZ >= $0.minZ - 0.5 && midZ <= $0.maxZ + 0.5
                    }
                    if !inEW && centre >= rx1 + 0.5 && centre <= rx2 - 0.5 {
                        for dx: Float in [-0.14, 0.14] {
                            let line = bank.entity(
                                mesh: bank.box(SIMD3<Float>(0.10, 0.016, slopedDepth - 0.1)),
                                material: bank.yellowPaint,
                                at: SIMD3<Float>(centre + dx - origin.x, deckY + 0.012, lz),
                                name: "nsCenterLine")
                            if onBridge { line.orientation = qTilt }
                            holder.addChild(line)
                        }
                    }
                }
                segZ = nextZ
            }
        }

        // 3. East-West avenues + elevated arched MacArthur I-395 & Venetian Causeways across Biscayne Bay
        for road in CityMap.eastWestRoads {
            let rx1 = max(chunkMinX, road.minX)
            let rx2 = min(chunkMaxX, road.maxX)
            let rz1 = max(chunkMinZ, road.minZ)
            let rz2 = min(chunkMaxZ, road.maxZ)
            guard rx2 - rx1 > 0.2, rz2 - rz1 > 0.2 else { continue }
            let segDepth = rz2 - rz1
            let lz = (rz1 + rz2) * 0.5 - origin.z
            let midZ = (rz1 + rz2) * 0.5
            var segX = rx1
            while segX < rx2 {
                let probeY = CityMap.bridgeHeight(x: segX + 4, z: midZ)
                let onCausewayNow = (CityMap.isBridge(x: segX + 4, z: midZ)
                    && CityMap.isWater(x: segX + 4, z: midZ)) || probeY > 0.01
                let step = onCausewayNow ? min(8.0, segStep) : segStep
                let nextX = min(rx2, segX + step)
                let segWidth = nextX - segX
                let lx = (segX + nextX) * 0.5 - origin.x
                let midX = (segX + nextX) * 0.5
                let y0 = CityMap.bridgeHeight(x: segX, z: midZ)
                let y1 = CityMap.bridgeHeight(x: nextX, z: midZ)
                let midY = (y0 + y1) * 0.5
                let dy = y1 - y0
                let onCauseway = onCausewayNow || midY > 0.01
                let deckY: Float = onCauseway ? midY + 0.052 : 0.036
                let slopedWidth = onCauseway ? hypot(segWidth, dy) + 0.16 : segWidth
                let tiltZ: Float = onCauseway ? atan2(dy, max(0.01, segWidth)) : 0
                let qTilt = simd_quatf(angle: tiltZ, axis: SIMD3<Float>(0, 0, 1))

                if onCauseway {
                    // Solid elevated highway box-girder deck flush at deckY
                    let girder = bank.entity(
                        mesh: bank.box(SIMD3<Float>(slopedWidth, 0.56, segDepth)),
                        material: bank.roadSurface,
                        at: SIMD3<Float>(lx, deckY - 0.28, lz),
                        name: "causewayDeck")
                    girder.orientation = qTilt
                    holder.addChild(girder)
                } else {
                    holder.addChild(bank.entity(
                        mesh: bank.plane(width: segWidth, depth: segDepth),
                        material: bank.roadSurface,
                        at: SIMD3<Float>(lx, deckY, lz),
                        name: "ewAsphalt"))
                }
                if onCauseway && segWidth > 0.25 {
                    let halfD = road.depth * 0.5
                    let roadCZ = road.centreZ
                    for side: Float in [-1, 1] {
                        let walkZ = roadCZ + side * (halfD + 2.2)
                        if walkZ >= chunkMinZ && walkZ < chunkMaxZ {
                            let walk = bank.entity(
                                mesh: bank.box(SIMD3<Float>(slopedWidth, 0.42, 4.4)),
                                material: bank.sidewalk,
                                at: SIMD3<Float>(lx, deckY - 0.12, walkZ - origin.z),
                                name: "causewayWalkway")
                            walk.orientation = qTilt
                            holder.addChild(walk)
                        }
                        let railZ = roadCZ + side * (halfD + 4.35)
                        if railZ >= chunkMinZ && railZ < chunkMaxZ {
                            let rail = bank.entity(
                                mesh: bank.box(SIMD3<Float>(slopedWidth, 1.02, 0.38)),
                                material: bank.curb,
                                at: SIMD3<Float>(lx, deckY + 0.50, railZ - origin.z),
                                name: "causewayParapet")
                            rail.orientation = qTilt
                            holder.addChild(rail)
                        }
                    }
                    // Double-yellow highway median climbing along the causeway arch
                    if detailed && roadCZ >= chunkMinZ && roadCZ < chunkMaxZ {
                        for dz: Float in [-0.16, 0.16] {
                            let line = bank.entity(
                                mesh: bank.box(SIMD3<Float>(slopedWidth - 0.1, 0.016, 0.12)),
                                material: bank.yellowPaint,
                                at: SIMD3<Float>(lx, deckY + 0.014, roadCZ + dz - origin.z),
                                name: "causewayCenterLine")
                            line.orientation = qTilt
                            holder.addChild(line)
                        }
                    }
                    // Twin concrete causeway piers dropping into Biscayne Bay every ~24 m
                    if midY > 0.8 && abs(midX.truncatingRemainder(dividingBy: 24)) < step * 0.65 {
                        let pierH = midY + 1.4
                        for side: Float in [-1, 1] {
                            let pz = roadCZ + side * (halfD + 1.8)
                            if pz >= chunkMinZ && pz < chunkMaxZ {
                                holder.addChild(bank.entity(
                                    mesh: bank.box(SIMD3<Float>(1.6, pierH, 1.6)),
                                    material: bank.curb,
                                    at: SIMD3<Float>(lx, pierH * 0.5 - 1.4, pz - origin.z),
                                    name: "causewayPier"))
                            }
                        }
                    }
                }
                segX = nextX
            }
        }

        // 4. Crisp limestone promenades (Ocean Drive boardwalk & Biscayne Baywalk seawall)
        for prom in CityMap.promenades {
            let px1 = max(chunkMinX, prom.minX)
            let px2 = min(chunkMaxX, prom.maxX)
            let pz1 = max(chunkMinZ, prom.minZ)
            let pz2 = min(chunkMaxZ, prom.maxZ)
            if px2 - px1 > 0.25 && pz2 - pz1 > 0.25 {
                holder.addChild(bank.entity(
                    mesh: bank.plane(width: px2 - px1, depth: pz2 - pz1),
                    material: bank.plazaStone,
                    at: SIMD3<Float>((px1 + px2) * 0.5 - origin.x, 0.042, (pz1 + pz2) * 0.5 - origin.z),
                    name: "miamiPromenade"))
            }
        }

        addCrosswalks(to: holder, origin: origin, bank: bank)
        if detailed {
            addBoulevardMarkings(to: holder, origin: origin, bank: bank)
            addCurbs(to: holder, origin: origin, bank: bank)
        }
    }

    /// Renders true curved & angled wet-asphalt PBR Miami roads (Biscayne Blvd,
    /// Brickell Ave, Brickell Bay Dr, MacArthur Causeway, Ocean Dr, plus live
    /// OpenStreetMap roads) with raised stone curbs, sidewalks, lane markings,
    /// and zebra crosswalks.
    private static func addCurvedRoads(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        detailed: Bool
    ) {
        guard !CityMap.roadPolylines.isEmpty else { return }
        let chunkMinX = origin.x
        let chunkMaxX = origin.x + CityMap.chunkSize
        let chunkMinZ = origin.z
        let chunkMaxZ = origin.z + CityMap.chunkSize
        let chunkRect = CityRect(
            minX: chunkMinX, maxX: chunkMaxX,
            minZ: chunkMinZ, maxZ: chunkMaxZ)

        for poly in CityMap.roadPolylines {
            guard poly.bounds.maxX >= chunkMinX && poly.bounds.minX <= chunkMaxX
                && poly.bounds.maxZ >= chunkMinZ && poly.bounds.minZ <= chunkMaxZ
            else { continue }

            let halfW = poly.halfWidth
            let fullW = halfW * 2.0
            let isCauseway = poly.kind == "causeway"
            let isRunway = poly.kind == "runway"
            let isExpressway = poly.kind == "expressway"
            let pts = poly.points
            guard pts.count >= 2 else { continue }

            for segIdx in 0..<(pts.count - 1) {
                let a = pts[segIdx]
                let b = pts[segIdx + 1]
                let sMinX = min(a.x, b.x) - halfW - 4.0
                let sMaxX = max(a.x, b.x) + halfW + 4.0
                let sMinZ = min(a.y, b.y) - halfW - 4.0
                let sMaxZ = max(a.y, b.y) + halfW + 4.0
                guard sMaxX >= chunkMinX && sMinX <= chunkMaxX
                    && sMaxZ >= chunkMinZ && sMinZ <= chunkMaxZ
                else { continue }

                let dx = b.x - a.x
                let dz = b.y - a.y
                let totalLen = hypot(dx, dz)
                guard totalLen > 0.5 else { continue }
                let dirX = dx / totalLen
                let dirZ = dz / totalLen
                // Perpendicular right vector in XZ
                let rightX = dirZ
                let rightZ = -dirX
                let yaw = atan2(dx, dz)
                let qYaw = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))

                let subStep: Float = 14.0
                let steps = max(1, Int(ceil(totalLen / subStep)))
                let stepLen = totalLen / Float(steps)

                for s in 0..<steps {
                    let tMid = (Float(s) + 0.5) / Float(steps)
                    let midX = a.x + dx * tMid
                    let midZ = a.y + dz * tMid
                    // Own each sub-segment strictly by the chunk containing its midpoint
                    guard chunkRect.contains(x: midX, z: midZ) else { continue }

                    let overWater = CityMap.isWater(x: midX, z: midZ)
                    let bridgeY = CityMap.bridgeHeight(x: midX, z: midZ)
                    if overWater && !isCauseway && bridgeY <= 0.01 {
                        continue
                    }

                    let deckY: Float = bridgeY > 0.01 ? bridgeY + 0.056 : 0.040
                    let lx = midX - origin.x
                    let lz = midZ - origin.z
                    let overlapLen = stepLen + 0.85

                    // Curved wet-asphalt road ribbon
                    let deck = bank.entity(
                        mesh: bank.box(SIMD3<Float>(fullW, 0.022, overlapLen)),
                        material: bank.asphalt,
                        at: SIMD3<Float>(lx, deckY - 0.011, lz),
                        name: "curvedMiamiAsphalt")
                    deck.orientation = qYaw
                    holder.addChild(deck)

                    guard detailed else { continue }

                    // Raised stone curbs & flanking sidewalks on dry ground.
                    // Runways and expressways get neither.
                    if !overWater && bridgeY <= 0.01
                        && !isRunway && !isExpressway {
                        for side: Float in [-1, 1] {
                            let curbOff = side * (halfW + 0.14)
                            let cx = midX + rightX * curbOff
                            let cz = midZ + rightZ * curbOff
                            if !CityMap.isWater(x: cx, z: cz) {
                                let curb = bank.entity(
                                    mesh: bank.box(SIMD3<Float>(0.26, 0.13, overlapLen)),
                                    material: bank.curb,
                                    at: SIMD3<Float>(cx - origin.x, 0.072, cz - origin.z),
                                    name: "curvedRoadCurb")
                                curb.orientation = qYaw
                                holder.addChild(curb)
                            }
                            let walkOff = side * (halfW + 1.85)
                            let wx = midX + rightX * walkOff
                            let wz = midZ + rightZ * walkOff
                            if !CityMap.isWater(x: wx, z: wz) && !CityMap.isPark(x: wx, z: wz) {
                                let walk = bank.entity(
                                    mesh: bank.box(SIMD3<Float>(3.2, 0.05, overlapLen)),
                                    material: bank.sidewalk,
                                    at: SIMD3<Float>(wx - origin.x, 0.048, wz - origin.z),
                                    name: "curvedRoadSidewalk")
                                walk.orientation = qYaw
                                holder.addChild(walk)
                            }
                        }
                    }

                    // Double-yellow center median clearly above wet asphalt
                    let medianOffsets: [Float] = isRunway
                        ? [] : [-0.15, 0.15]
                    for offset in medianOffsets {
                        let mx = midX + rightX * offset
                        let mz = midZ + rightZ * offset
                        let line = bank.entity(
                            mesh: bank.box(SIMD3<Float>(0.11, 0.012, stepLen + 0.15)),
                            material: bank.yellowPaint,
                            at: SIMD3<Float>(mx - origin.x, deckY + 0.012, mz - origin.z),
                            name: "curvedDoubleYellow")
                        line.orientation = qYaw
                        holder.addChild(line)
                    }

                    // White shoulder lines
                    for side: Float in [-1, 1] {
                        let shOff = side * max(1.0, halfW - 0.38)
                        let sx = midX + rightX * shOff
                        let sz = midZ + rightZ * shOff
                        let shoulder = bank.entity(
                            mesh: bank.box(SIMD3<Float>(0.11, 0.012, stepLen + 0.15)),
                            material: bank.lanePaint,
                            at: SIMD3<Float>(sx - origin.x, deckY + 0.012, sz - origin.z),
                            name: "curvedShoulderLine")
                        shoulder.orientation = qYaw
                        holder.addChild(shoulder)
                    }

                    // Runway centreline dashes.
                    if isRunway && (s % 2 == 0) {
                        let dash = bank.entity(
                            mesh: bank.box(SIMD3<Float>(0.5, 0.012, min(6.0, stepLen * 0.6))),
                            material: bank.lanePaint,
                            at: SIMD3<Float>(lx, deckY + 0.012, lz),
                            name: "runwayCenterline")
                        dash.orientation = qYaw
                        holder.addChild(dash)
                    }
                    // Dashed white lane dividers on 4-lane boulevards & arterials
                    if !isRunway && halfW >= 6.0 && (s % 2 == 0) {
                        for side: Float in [-1, 1] {
                            let laneOff = side * (halfW * 0.5)
                            let dxPos = midX + rightX * laneOff
                            let dzPos = midZ + rightZ * laneOff
                            let dash = bank.entity(
                                mesh: bank.box(SIMD3<Float>(0.13, 0.012, min(4.2, stepLen * 0.55))),
                                material: bank.lanePaint,
                                at: SIMD3<Float>(dxPos - origin.x, deckY + 0.012, dzPos - origin.z),
                                name: "curvedLaneDash")
                            dash.orientation = qYaw
                            holder.addChild(dash)
                        }
                    }

                    // Zebra crosswalk every 6th sub-segment (~84 m) on dry urban roads
                    if !overWater && bridgeY <= 0.01 && s > 0 && (s % 6 == 0)
                        && !isRunway && !isExpressway {
                        let crossSpan = halfW - 0.8
                        var lat: Float = -crossSpan
                        while lat <= crossSpan {
                            let px = midX + rightX * lat
                            let pz = midZ + rightZ * lat
                            let stripe = bank.entity(
                                mesh: bank.box(SIMD3<Float>(0.46, 0.014, 2.5)),
                                material: bank.lanePaint,
                                at: SIMD3<Float>(px - origin.x, deckY + 0.014, pz - origin.z),
                                name: "curvedCrosswalkStripe")
                            stripe.orientation = qYaw
                            holder.addChild(stripe)
                            lat += 1.05
                        }
                    }
                }
            }
        }
    }

    /// Splits `[minX, maxX]` around every North-South road opening (`centre ± margin`).
    private static func clearSpans(
        from minX: Float, to maxX: Float, margin: Float
    ) -> [(Float, Float)] {
        guard maxX > minX else { return [] }
        var spans: [(Float, Float)] = [(minX, maxX)]
        for centre in CityMap.northSouthCentres {
            let cutA = centre - margin
            let cutB = centre + margin
            var next: [(Float, Float)] = []
            for (a, b) in spans {
                if cutB <= a || cutA >= b {
                    next.append((a, b))
                } else {
                    if cutA > a + 0.15 { next.append((a, cutA)) }
                    if cutB < b - 0.15 { next.append((cutB, b)) }
                }
            }
            spans = next
        }
        return spans
    }

    private static func addBoulevardMarkings(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let b = CityMap.boulevard
        guard origin.z < b.maxZ && origin.z + CityMap.chunkSize > b.minZ else { return }
        let spans = clearSpans(
            from: max(origin.x, b.minX),
            to: min(origin.x + CityMap.chunkSize, b.maxX),
            margin: CityMap.northSouthHalfWidth + 1.2)

        for (sx1, sx2) in spans {
            let len = sx2 - sx1
            guard len > 0.5 else { continue }
            let midLocalX = (sx1 + sx2) * 0.5 - origin.x

            // Double yellow solid center median lines cleanly above wet asphalt (0.036)
            for mz: Float in [b.centreZ - 0.16, b.centreZ + 0.16] {
                if mz >= origin.z && mz < origin.z + CityMap.chunkSize {
                    holder.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(len, 0.014, 0.12)),
                        material: bank.yellowPaint,
                        at: SIMD3<Float>(midLocalX, 0.048, mz - origin.z),
                        name: "doubleYellowMedian"))
                }
            }

            // Solid crisp white curb-edge shoulder lines
            for edgeZ: Float in [b.minZ + 0.35, b.maxZ - 0.35] {
                if edgeZ >= origin.z && edgeZ < origin.z + CityMap.chunkSize {
                    holder.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(len, 0.014, 0.12)),
                        material: bank.lanePaint,
                        at: SIMD3<Float>(midLocalX, 0.048, edgeZ - origin.z),
                        name: "shoulderLine"))
                }
            }

            // Clean dashed white lane dividers separating curb parking (5.25/15.75) from driving lanes (8.3/12.7)
            let firstDash = ceil(sx1 / 8.0) * 8.0 + 2.0
            var dx = firstDash
            while dx + 1.6 < sx2 {
                if dx - 1.6 > sx1 {
                    for laneZ: Float in [b.minZ + 2.6, b.maxZ - 2.6] {
                        if laneZ >= origin.z && laneZ < origin.z + CityMap.chunkSize {
                            holder.addChild(bank.entity(
                                mesh: bank.box(SIMD3<Float>(3.2, 0.014, 0.14)),
                                material: bank.lanePaint,
                                at: SIMD3<Float>(dx - origin.x, 0.048, laneZ - origin.z),
                                name: "laneDash"))
                        }
                    }
                }
                dx += 8.0
            }
        }
    }

    private static func addCurbs(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let curbZ: [Float] = [CityMap.boulevard.minZ, CityMap.boulevard.maxZ]
        let spans = clearSpans(
            from: max(origin.x, CityMap.boulevard.minX),
            to: min(origin.x + CityMap.chunkSize, CityMap.boulevard.maxX),
            margin: CityMap.northSouthHalfWidth + 0.3)
        for z in curbZ {
            guard z >= origin.z && z < origin.z + CityMap.chunkSize else { continue }
            let localZ = z - origin.z
            for (sx1, sx2) in spans {
                let len = sx2 - sx1
                guard len > 0.3 else { continue }
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(len, 0.13, 0.26)),
                    material: bank.curb,
                    at: SIMD3<Float>((sx1 + sx2) * 0.5 - origin.x, 0.072, localZ),
                    name: "raisedCurb"))
            }
        }

        // Raised stone curbs & white shoulder lines along North-South avenues (Brickell Ave, Ocean Dr, etc.)
        let chunkMinZ = origin.z
        let chunkMaxZ = origin.z + CityMap.chunkSize
        for road in CityMap.northSouthRoads {
            let zStart = max(chunkMinZ, road.minZ)
            let zEnd = min(chunkMaxZ, road.maxZ)
            guard zEnd - zStart > 0.5 else { continue }
            var zSpans: [(Float, Float)] = [(zStart, zEnd)]
            for ew in CityMap.eastWestRoads where road.x >= ew.minX - 2 && road.x <= ew.maxX + 2 {
                let cutA = ew.minZ - 0.6
                let cutB = ew.maxZ + 0.6
                var next: [(Float, Float)] = []
                for (a, b) in zSpans {
                    if cutB <= a || cutA >= b {
                        next.append((a, b))
                    } else {
                        if cutA > a + 0.2 { next.append((a, cutA)) }
                        if cutB < b - 0.2 { next.append((cutB, b)) }
                    }
                }
                zSpans = next
            }
            for side: Float in [-1, 1] {
                let curbX = road.x + side * road.halfWidth
                guard curbX >= origin.x && curbX < origin.x + CityMap.chunkSize else { continue }
                let localX = curbX - origin.x
                let shoulderX = (road.x + side * (road.halfWidth - 0.35)) - origin.x
                for (sz1, sz2) in zSpans {
                    let midZ = (sz1 + sz2) * 0.5
                    guard !CityMap.isWater(x: road.x, z: midZ),
                          CityMap.bridgeHeight(x: road.x, z: midZ) <= 0.01 else { continue }
                    let len = sz2 - sz1
                    guard len > 0.5 else { continue }
                    let localMidZ = midZ - origin.z
                    holder.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(0.26, 0.13, len)),
                        material: bank.curb,
                        at: SIMD3<Float>(localX, 0.072, localMidZ),
                        name: "nsRaisedCurb"))
                    holder.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(0.12, 0.014, len)),
                        material: bank.lanePaint,
                        at: SIMD3<Float>(shoulderX, 0.048, localMidZ),
                        name: "nsShoulderLine"))
                }
            }
        }
    }

    private static func addCrosswalks(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let b = CityMap.boulevard
        // Mid-block crossings at the venue frontages
        // (club, hotel, mall, cinema) so the strip
        // reads crisp right from spawn, not only at far intersections.
        let midBlock = VelvetPackStore.list(
            "strip.crosswalkXs",
            ["0", "-34", "62", "142", "-100", "209"])
            .compactMap { Float($0) }
        for cx in midBlock {
            guard cx >= origin.x
                    && cx < origin.x + CityMap.chunkSize
            else { continue }
            var sz = b.minZ + 0.9
            while sz < b.maxZ - 0.7 {
                if sz >= origin.z
                    && sz < origin.z + CityMap.chunkSize {
                    holder.addChild(bank.entity(
                        mesh: bank.box(
                            SIMD3<Float>(2.6, 0.014, 0.48)),
                        material: bank.lanePaint,
                        at: SIMD3<Float>(
                            cx - origin.x, 0.050, sz - origin.z),
                        name: "crosswalkStripe"))
                }
                sz += 1.05
            }
        }
        // Zebra crosswalks at every EW x NS street intersection inside this chunk
        let chunkMinX = origin.x
        let chunkMaxX = origin.x + CityMap.chunkSize
        let chunkMinZ = origin.z
        let chunkMaxZ = origin.z + CityMap.chunkSize
        for ew in CityMap.eastWestRoads {
            guard ew.maxZ >= chunkMinZ - 12 && ew.minZ <= chunkMaxZ + 12 else { continue }
            for ns in CityMap.northSouthRoads {
                guard ns.x >= ew.minX && ns.x <= ew.maxX
                    && ew.centreZ >= ns.minZ && ew.centreZ <= ns.maxZ
                else { continue }
                guard ns.x >= chunkMinX - 18 && ns.x <= chunkMaxX + 18 else { continue }
                guard !CityMap.isWater(x: ns.x, z: ew.centreZ) else { continue }

                // Two crossings across the EW avenue (west & east of intersection)
                for side: Float in [-1, 1] {
                    let cx = ns.x + side * (ns.halfWidth + 1.9)
                    guard cx >= chunkMinX && cx < chunkMaxX else { continue }
                    var sz = ew.minZ + 0.9
                    while sz < ew.maxZ - 0.7 {
                        if sz >= chunkMinZ && sz < chunkMaxZ {
                            holder.addChild(bank.entity(
                                mesh: bank.box(SIMD3<Float>(2.4, 0.014, 0.48)),
                                material: bank.lanePaint,
                                at: SIMD3<Float>(cx - origin.x, 0.050, sz - origin.z),
                                name: "crosswalkStripe"))
                        }
                        sz += 1.05
                    }
                }
                // Two crossings across the NS avenue (north & south of intersection)
                for side: Float in [-1, 1] {
                    let cz = (side < 0 ? ew.minZ : ew.maxZ) + side * 1.9
                    guard cz >= chunkMinZ && cz < chunkMaxZ else { continue }
                    var sx = ns.x - ns.halfWidth + 0.9
                    while sx < ns.x + ns.halfWidth - 0.7 {
                        if sx >= chunkMinX && sx < chunkMaxX {
                            holder.addChild(bank.entity(
                                mesh: bank.box(SIMD3<Float>(0.48, 0.014, 2.4)),
                                material: bank.lanePaint,
                                at: SIMD3<Float>(sx - origin.x, 0.050, cz - origin.z),
                                name: "crosswalkStripe"))
                        }
                        sx += 1.05
                    }
                }
            }
        }
    }

    // MARK: - Buildings

    private static func addLots(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        full: Bool
    ) {
        for lot in CityMap.lots(inChunkAt: origin) {
            addLot(lot, to: holder, origin: origin, bank: bank, full: full)
        }
    }

    private static func addLot(
        _ lot: CityLot,
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        full: Bool
    ) {
        let width = lot.maxX - lot.minX
        let depth = lot.maxZ - lot.minZ
        let cx = (lot.minX + lot.maxX) * 0.5 - origin.x
        let cz = (lot.minZ + lot.maxZ) * 0.5 - origin.z

        // Dining venue lots carry exactly one building:
        // the walk-in cafe/restaurant addVenues spawns.
        // Generic deco here triple-overlapped the lot.
        if lot.style == .venue,
           CityMap.diningCourt.contains(
               x: (lot.minX + lot.maxX) * 0.5,
               z: (lot.minZ + lot.maxZ) * 0.5) {
            return
        }

        let catalog = CityAssetCatalog.shared
        if !catalog.buildings.isEmpty || !catalog.shops.isEmpty {
            let yaw: Float = lot.yaw
                ?? ((lot.minZ + lot.maxZ) * 0.5 < 0 ? 0 : Float.pi)
            let safeFootprint = SIMD2<Float>(max(8, width - 1.2), max(8, depth - 1.2))
            let worldCX = (lot.minX + lot.maxX) * 0.5
            let worldCZ = (lot.minZ + lot.maxZ) * 0.5
            if lot.style == .club {
                let clubAsset = catalog.exists("landmark-velvet-club")
                    ? "landmark-velvet-club"
                    : (catalog.miamiSkyscrapers.first ?? "city-miami-real-limestone-deco")
                upgradeWithUSDZ(
                    named: clubAsset,
                    into: holder,
                    at: SIMD3<Float>(cx, 0, cz),
                    yaw: yaw,
                    fitFootprint: safeFootprint,
                    replacing: [])
                return
            }

            // Realistic real-photo OpenUSD Miami skyscrapers, luxury balcony condos,
            // Art Deco hotels, and contemporary mid-rise commercial towers.
            let districtDef = VelvetPackStore.config
                .districtDefs[String(describing: lot.style)]
                ?? VelvetPackStore.config.districtDefs["street"]
            let districtLight: Float = {
                if let def = districtDef,
                   Float(def.lightScale ?? 0) > 0 {
                    return Float(def.lightScale ?? 1)
                }
                return Float(VelvetPackStore.number("district.street.lightScale", 1))
            }()
            let districtDensity: Float = {
                if let def = districtDef,
                   Float(def.propDensity ?? 0) > 0 {
                    return Float(def.propDensity ?? 1)
                }
                return Float(VelvetPackStore.number("district.street.propDensity", 1))
            }()
            let isBayIsland = CityMap.isIsland(x: worldCX, z: worldCZ) && worldCX < 1450
            let isBrickell = worldCX < 250 && worldCZ >= 336

            let towerPool = catalog.miamiSkyscrapers.isEmpty ? catalog.buildings : catalog.miamiSkyscrapers
            let urbanPool = catalog.miamiArtDeco.isEmpty ? catalog.buildings : catalog.miamiArtDeco
            let primaryPool: [String]
            let baseBoost: Float
            switch lot.style {
            case .downtown:
                primaryPool = towerPool
                let realScale = max(0.86, min(1.28, lot.height / 76.0))
                baseBoost = realScale * (isBrickell ? 1.06 : 1.0) * min(1.15, max(0.90, districtLight))
            case .brick, .venue:
                primaryPool = urbanPool
                baseBoost = 1.02 * min(1.12, max(0.92, districtLight))
            default:
                if isBayIsland && !catalog.miamiVillas.isEmpty {
                    primaryPool = catalog.miamiVillas
                    baseBoost = Float(VelvetPackStore.number("venue.heightBoostVilla", 1.05)) * districtLight
                } else {
                    primaryPool = urbanPool
                    baseBoost = 1.02 * min(1.12, max(0.92, districtLight))
                }
            }

            func distinctPick(from list: [String], seed: Int, avoiding previous: String?) -> String? {
                guard !list.isEmpty else { return nil }
                var picked = catalog.pick(from: list, seed: seed)
                if list.count > 1, picked == previous {
                    picked = catalog.pick(from: list, seed: seed &+ 733)
                }
                return picked
            }

            func slotHeightJitter(seed: Int) -> Float {
                return 0.92 + Float(abs(seed) % 7) * 0.025
            }

            let lotSeed = Int(worldCX * 31) ^ Int(worldCZ * 131)

            // Deep 2D urban blocks (such as Brickell's 80m x 112m blocks): line the
            // street-facing perimeter along BOTH X and Z with realistic Miami towers & mid-rises.
            if depth >= 42.0 && width >= 36.0 && !isBayIsland {
                let maxCols = full ? 4 : 3
                let maxRows = full ? 4 : 3
                let cols = max(2, min(maxCols, Int((width / 22.0).rounded())))
                let rows = max(2, min(maxRows, Int((depth / 26.0).rounded())))
                let cellW = width / Float(cols)
                let cellD = depth / Float(rows)
                let fitBox = SIMD2<Float>(min(24.0, max(14.0, cellW - 1.6)), min(24.0, max(14.0, cellD - 1.6)))
                var lastPick: String?
                for r in 0..<rows {
                    for c in 0..<cols {
                        guard r == 0 || r == rows - 1 || c == 0 || c == cols - 1 else { continue }
                        let seed = lotSeed &+ r * 503 &+ c * 977
                        let posX = (lot.minX - origin.x) + (Float(c) + 0.5) * cellW
                        let posZ = (lot.minZ - origin.z) + (Float(r) + 0.5) * cellD

                        let outwardYaw: Float
                        if c == 0 {
                            outwardYaw = -Float.pi * 0.5
                        } else if c == cols - 1 {
                            outwardYaw = Float.pi * 0.5
                        } else if r == 0 {
                            outwardYaw = 0
                        } else {
                            outwardYaw = Float.pi
                        }

                        // Mix tall Miami skyscrapers with realistic mid-rise commercial & Art Deco buildings
                        let mixMidrise = ((r + c) % 3 == 1) && !urbanPool.isEmpty
                        let activePool = mixMidrise ? urbanPool : primaryPool
                        guard let pick = distinctPick(from: activePool, seed: seed, avoiding: lastPick) else { continue }
                        lastPick = pick
                        let jitter = slotHeightJitter(seed: seed)
                        let boost = mixMidrise ? (1.04 * jitter) : (baseBoost * jitter)
                        upgradeWithUSDZ(
                            named: pick,
                            into: holder,
                            at: SIMD3<Float>(posX, 0, posZ),
                            yaw: outwardYaw,
                            fitFootprint: fitBox,
                            heightBoost: boost,
                            replacing: [])
                        if seed % 2 == 0 {
                            let out = SIMD3<Float>(sin(outwardYaw), 0, cos(outwardYaw))
                            let edge = (abs(out.x) > 0.5 ? cellW : cellD) * 0.5 - 0.4
                            addLedAdScreen(
                                to: holder, bank: bank,
                                at: SIMD3<Float>(posX, 0, posZ) + out * edge + SIMD3<Float>(0, 16, 0),
                                yaw: outwardYaw, seed: seed)
                        }
                    }
                }
            } else {
                let authoredMax = full
                    ? Int(VelvetPackStore.number("venue.maxBuildingsPerLot", 3))
                    : Int(VelvetPackStore.number("venue.maxShellBuildingsPerLot", 2))
                let maxCount = max(1, Int((Float(authoredMax) * districtDensity).rounded()))
                let count = max(1, min(maxCount, Int((width / Float(VelvetPackStore.number("venue.buildingSlotWidth", 16.0))).rounded(.down))))
                let spacing = width / Float(count)
                let startX = (lot.minX - origin.x) + spacing * 0.5
                let slotBox = SIMD2<Float>(max(12.0, min(24.0, spacing - 1.2)), min(24.0, safeFootprint.y))
                var lastPick: String?
                for i in 0..<count {
                    let seed = lotSeed &+ i * 977
                    let useUrban = !isBayIsland && lot.style == .downtown && !urbanPool.isEmpty && ((i % 3) == 1)
                    let activePool = useUrban ? urbanPool : primaryPool
                    guard let pick = distinctPick(from: activePool, seed: seed, avoiding: lastPick) else { continue }
                    lastPick = pick
                    let pos = SIMD3<Float>(startX + Float(i) * spacing, 0, cz)
                    let jitter = slotHeightJitter(seed: seed)
                    let isSquareSlot = abs(slotBox.x - slotBox.y) < 6.0
                    let slotYaw: Float = (isBayIsland && isSquareSlot)
                        ? Float(abs(seed) % 4) * (Float.pi * 0.5)
                        : yaw
                    let boost = useUrban ? (1.04 * jitter) : (baseBoost * jitter)
                    upgradeWithUSDZ(
                        named: pick,
                        into: holder,
                        at: pos,
                        yaw: slotYaw,
                        fitFootprint: slotBox,
                        heightBoost: boost,
                        replacing: [])
                }
            }

            return
        }

        // Procedural fallback only if USDZ buildings are absent from the bundle.
        let material: PhysicallyBasedMaterial
        switch lot.style {
        case .deco, .club: material = bank.facadePastel
        case .downtown: material = bank.facadeGlass
        case .brick, .venue: material = bank.facadeWarm
        }
        let body = bank.entity(
            mesh: bank.box(SIMD3<Float>(width, lot.height, depth)),
            material: material,
            at: SIMD3<Float>(cx, lot.height * 0.5, cz),
            name: lot.style == .club ? "velvetClubShell" : "districtShell")
        holder.addChild(body)
        registerBox(
            holder: holder,
            worldCentre: SIMD2<Float>(
                origin.x + cx, origin.z + cz),
            width: width, depth: depth)
        if full {
            addWindows(
                to: holder, bank: bank,
                local: SIMD3<Float>(cx, 0, cz),
                width: width, height: lot.height, depth: depth)
        }
    }

    @discardableResult
    private static func addWindows(
        to holder: Entity,
        bank: CityMeshBank,
        local: SIMD3<Float>,
        width: Float, height: Float, depth: Float
    ) -> [Entity] {
        var added: [Entity] = []
        let rows = max(1, Int(height / Float(VelvetPackStore.number("venue.windowRowHeight", 3.4))))
        for row in 0..<rows {
            let y = 2.0 + Float(row) * 3.1
            let win = bank.entity(
                mesh: bank.box(SIMD3<Float>(width * 0.62, 0.72, 0.08)),
                material: bank.windowGlow,
                at: SIMD3<Float>(local.x, y, local.z + depth * 0.5 + 0.06),
                name: "litWindow")
            holder.addChild(win)
            added.append(win)
        }
        return added
    }


    /// Framed LED ad screen on a street-facing facade.
    /// Bright original ads cycle via CityEnvironment
    /// (name ledAdScreen_<seed>); frame keeps it from
    /// reading as a blunt glowing slab.
    private static func addLedAdScreen(
        to holder: Entity, bank: CityMeshBank,
        at pos: SIMD3<Float>, yaw: Float, seed: Int
    ) {
        guard VelvetPackStore.flag("ads.ledScreensEnabled", true) else { return }
        let w: Float = 11, h: Float = 6.2
        let frame = bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.5, h + 0.5, 0.28)),
            material: bank.metal, at: pos, name: "ledAdFrame")
        frame.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        holder.addChild(frame)
        let out = SIMD3<Float>(sin(yaw), 0, cos(yaw)) * 0.18
        let screen = bank.entity(
            mesh: bank.box(SIMD3<Float>(w, h, 0.1)),
            material: bank.ledAds[abs(seed) % bank.ledAds.count],
            at: pos + out, name: "ledAdScreen_\(abs(seed) % 6)")
        screen.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        holder.addChild(screen)
    }

    // MARK: - Furniture and districts

    private static func isNearCrossStreet(_ x: Float, margin: Float = 11.0) -> Bool {
        for centre in CityMap.northSouthCentres {
            if abs(x - centre) < margin { return true }
        }
        return false
    }

    private static func addFurniture(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let catalog = CityAssetCatalog.shared
        let hasBusStop = catalog.exists("prop-bus-stop")
        let hasHydrant = catalog.exists("prop-hydrant")

        // Tall slender Miami royal palms and modern streetlamps along Biscayne Blvd
        var x = origin.x + 6
        while x < origin.x + CityMap.chunkSize {
            if !isNearCrossStreet(x, margin: 10.5) {
                if abs(Int(x)) % 22 < 11 {
                    for zOff: Float in [3.4, 17.6] {
                        let world = SIMD3<Float>(x, 0, zOff)
                        guard contains(origin: origin, x: world.x, z: world.z)
                        else { continue }
                        addLamp(to: holder, origin: origin, world: world, bank: bank)
                    }
                }
            }
            if CityMap.boulevard.contains(
                x: x, z: CityMap.boulevard.centreZ) && !isNearCrossStreet(x, margin: 11.2) {
                if abs(x) > 13 {
                    addPalm(
                        to: holder, origin: origin,
                        world: SIMD3<Float>(x + 3, 0, 2.8), bank: bank)
                    addPalm(
                        to: holder, origin: origin,
                        world: SIMD3<Float>(x + 4, 0, 18.8), bank: bank)
                    if hasHydrant && abs(Int(x)) % 44 == 6 {
                        let hw = SIMD3<Float>(x + 1, 0, 3.6)
                        if contains(origin: origin, x: hw.x, z: hw.z) {
                            upgradeWithUSDZ(
                                named: "prop-hydrant",
                                into: holder,
                                at: SIMD3<Float>(hw.x - origin.x, 0, hw.z - origin.z),
                                replacing: [])
                        }
                    }
                }
            }
            x += max(1, Float(VelvetPackStore.number("venue.furnitureSpacing", 14))
                / max(Float(VelvetPackStore.number(
                    "district.street.propDensity", 1)), 0.05))
        }

        // Tall Miami Royal Palms lining North-South avenues (Brickell Ave, Biscayne Waterfront, Ocean Dr)
        for road in CityMap.northSouthRoads {
            guard road.x + road.halfWidth + 4.0 >= origin.x,
                  road.x - road.halfWidth - 4.0 <= origin.x + CityMap.chunkSize else { continue }
            var pz = floor(origin.z / 13.0) * 13.0 + 6.0
            while pz < origin.z + CityMap.chunkSize {
                defer { pz += 13.0 }
                guard pz >= road.minZ + 8.0 && pz <= road.maxZ - 8.0 else { continue }
                let inEW = CityMap.eastWestRoads.contains {
                    road.x >= $0.minX - 6 && road.x <= $0.maxX + 6
                        && pz >= $0.minZ - 9.0 && pz <= $0.maxZ + 9.0
                }
                guard !inEW,
                      !CityMap.isWater(x: road.x, z: pz),
                      CityMap.bridgeHeight(x: road.x, z: pz) <= 0.01 else { continue }
                for side: Float in [-1, 1] {
                    let palmX = road.x + side * (road.halfWidth + 1.85)
                    // Keep doorway at (-127.5, 460.0) completely unobstructed
                    if abs(palmX + 127.5) < 4.5 && abs(pz - 460.0) < 6.0 { continue }
                    addPalm(
                        to: holder,
                        origin: origin,
                        world: SIMD3<Float>(palmX, 0, pz),
                        bank: bank)
                }
            }
        }

        // East-west avenues in every district: lamps
        // and palms on the sidewalk slabs (addStreet-
        // Details), alternating sides every 36 m,
        // chunk-owned, clear of lots/water/bridges.
        // Boulevard strip already dressed above.
        var ewProps = 0
        for road in CityMap.eastWestRoads
        where road.width >= 240
            && abs(road.centreZ - CityMap.boulevard.centreZ) > 20 {
            var px = max(origin.x + 9,
                         (floor(origin.x / 36) * 36) + 9)
            while px < origin.x + CityMap.chunkSize
                    && px < road.maxX - 8 {
                defer { px += 36 }
                guard px > road.minX + 8,
                      ewProps < 10 else { continue }
                let side: Float =
                    Int(px / 36) % 2 == 0 ? -1 : 1
                let wz = side < 0 ? road.minZ - 1.9
                                  : road.maxZ + 1.9
                guard wz >= origin.z,
                      wz < origin.z + CityMap.chunkSize,
                      isClearSidewalkPropSpot(
                          x: px, z: wz, pad: 1.1),
                      CityMap.bridgeHeight(x: px, z: wz)
                          <= 0.01
                else { continue }
                if Int(px / 36) % 3 == 0 {
                    addPalm(to: holder, origin: origin,
                            world: SIMD3<Float>(px, 0, wz),
                            bank: bank)
                } else {
                    addLamp(to: holder, origin: origin,
                            world: SIMD3<Float>(px, 0, wz),
                            bank: bank)
                }
                ewProps += 1
            }
        }

        // Bus shelters neatly along the curb strip (clear of showroom signs and pedestrian paths).
        if hasBusStop {
            for (bsx, bsz, yaw): (Float, Float, Float) in [
                (134, 18.4, Float.pi), (-162, 18.4, Float.pi),
                (86, 2.4, 0), (-86, 2.4, 0),
            ] {
                if contains(origin: origin, x: bsx, z: bsz) {
                    upgradeWithUSDZ(
                        named: "prop-bus-stop",
                        into: holder,
                        at: SIMD3<Float>(bsx - origin.x, 0, bsz - origin.z),
                        yaw: yaw,
                        replacing: [])
                }
            }
        }

    }

    private static func addPark(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let park = CityMap.park
        guard origin.x + CityMap.chunkSize > park.minX && origin.x < park.maxX
                && origin.z + CityMap.chunkSize > park.minZ && origin.z < park.maxZ
        else { return }
        let centre = CityMap.plazaDanceCentre
        let catalog = CityAssetCatalog.shared

        // Bright travertine cross-promenades strictly inside [-48, 10] linking Velvet Strip to Biscayne Marina
        if contains(origin: origin, x: centre.x, z: centre.z) {
            let local = SIMD3<Float>(centre.x - origin.x, 0, centre.z - origin.z)
            holder.addChild(bank.entity(
                mesh: bank.plane(width: 9.0, depth: park.depth + 4.0),
                material: bank.plazaStone,
                at: SIMD3<Float>(local.x, 0.032, local.z),
                name: "bayfrontNorthSouthWalk"))
            holder.addChild(bank.entity(
                mesh: bank.plane(width: park.width - 6.0, depth: 6.8),
                material: bank.plazaStone,
                at: SIMD3<Float>(local.x, 0.033, local.z),
                name: "bayfrontEastWestWalk"))
            holder.addChild(bank.entity(
                mesh: bank.cylinder(height: 0.04, radius: 9.5),
                material: bank.plazaStone,
                at: SIMD3<Float>(local.x, 0.035, local.z),
                name: "bayfrontPlazaCircle"))

            if catalog.exists("landmark-fountain") {
                upgradeWithUSDZ(
                    named: "landmark-fountain",
                    into: holder,
                    at: local,
                    replacing: [])
            }
            // No primitive fountain fallback: a stone
            // disc and water cylinder read as blobs.
            // Missing asset means open plaza circle.
        }

        // Tropical Bayfront Park landmarks anchored around CityMap.plazaDanceCentre
        let parkFeatures: [(String, Float, Float, Float)] = [
            ("landmark-gazebo", centre.x - 32, centre.z + 28, 0.4),
            ("landmark-statue", centre.x, centre.z - 24, 0),
            ("park-pergola", centre.x + 28, centre.z - 22, Float.pi * 0.5),
            ("park-koi-pond", centre.x - 32, centre.z - 20, 0),
            ("park-pond-bridge", centre.x - 32, centre.z - 20, Float.pi * 0.5),
            ("park-bandstand", centre.x + 28, centre.z + 28, -0.5),
            ("park-flowerbed-plaza", centre.x - 18, centre.z - 18, 0),
            ("park-flowerbed-plaza", centre.x + 18, centre.z - 18, 0),
            ("park-flowerbed-plaza", centre.x - 18, centre.z + 18, 0),
            ("park-flowerbed-plaza", centre.x + 18, centre.z + 18, 0),
            ("park-palm-cluster", centre.x - 52, centre.z - 46, 0.5),
            ("park-palm-cluster", centre.x + 52, centre.z - 46, 1.4),
            ("park-palm-cluster", centre.x - 52, centre.z + 46, 2.2),
            ("park-palm-cluster", centre.x + 52, centre.z + 46, 3.0),
            ("park-tree-banyan", centre.x - 46, centre.z, 0.7),
            ("park-tree-jacaranda", centre.x + 46, centre.z, 1.2),
            ("prop-umbrella-table", centre.x - 16, centre.z - 12, 0.3),
            ("prop-umbrella-table", centre.x + 16, centre.z - 12, -0.3),
            ("prop-umbrella-table", centre.x - 16, centre.z + 12, 0.6),
            ("prop-umbrella-table", centre.x + 16, centre.z + 12, -0.6),
        ]
        for (asset, wx, wz, yaw) in parkFeatures {
            guard catalog.exists(asset), contains(origin: origin, x: wx, z: wz) else { continue }
            upgradeWithUSDZ(
                named: asset,
                into: holder,
                at: SIMD3<Float>(wx - origin.x, 0, wz - origin.z),
                yaw: yaw,
                replacing: [])
        }

        // Lush ring of tall tropical palms framing Bayfront Park along Biscayne Bay
        let palmOffsets: [SIMD2<Float>] = [
            SIMD2<Float>(-58, -58), SIMD2<Float>(-28, -58), SIMD2<Float>(0, -58),
            SIMD2<Float>(28, -58), SIMD2<Float>(58, -58),
            SIMD2<Float>(-58, 0), SIMD2<Float>(-36, 0), SIMD2<Float>(36, 0), SIMD2<Float>(58, 0),
            SIMD2<Float>(-58, 58), SIMD2<Float>(-28, 58), SIMD2<Float>(0, 58),
            SIMD2<Float>(28, 58), SIMD2<Float>(58, 58),
        ]
        for off in palmOffsets {
            addPalm(to: holder, origin: origin,
                    world: SIMD3<Float>(centre.x + off.x, 0, centre.z + off.y),
                    bank: bank)
        }
        for off: SIMD2<Float> in [
            SIMD2<Float>(-14, -14), SIMD2<Float>(14, -14),
            SIMD2<Float>(-14, 14), SIMD2<Float>(14, 14)
        ] {
            addBench(
                to: holder, origin: origin,
                world: SIMD3<Float>(centre.x + off.x, 0, centre.z + off.y),
                bank: bank)
        }
    }

    private static func addDiningCourt(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let court = CityMap.diningCourt
        guard origin.x + CityMap.chunkSize > court.minX && origin.x < court.maxX
                && origin.z + CityMap.chunkSize > court.minZ && origin.z < court.maxZ
        else { return }
        let catalog = CityAssetCatalog.shared
        // Split plaza stone cleanly around x = -60 and x = 22 avenues so cross-streets stay crisp
        let bz1 = max(origin.z, court.minZ + 2)
        let bz2 = min(origin.z + CityMap.chunkSize, court.maxZ - 2)
        if bz2 - bz1 > 0.25 {
            let spans = clearSpans(
                from: max(origin.x, court.minX + 2),
                to: min(origin.x + CityMap.chunkSize, court.maxX - 2),
                margin: CityMap.northSouthHalfWidth + 0.2)
            for (sx1, sx2) in spans {
                guard sx2 - sx1 > 0.25 else { continue }
                holder.addChild(bank.entity(
                    mesh: bank.plane(width: sx2 - sx1, depth: bz2 - bz1),
                    material: bank.plazaStone,
                    at: SIMD3<Float>((sx1 + sx2) * 0.5 - origin.x, 0.03, (bz1 + bz2) * 0.5 - origin.z),
                    name: "diningCourtPad"))
            }
        }

        // Plaza dressing at the real court, around
        // (-215, -378): downloaded bench, planter,
        // table and chair props from the server pack,
        // uniform scale, no primitive furniture. The
        // delivery pickup at (-215, -370) stays clear.
        func prop(_ name: String, _ wx: Float, _ wz: Float,
                  yaw: Float, scale: Float) {
            guard catalog.exists(name),
                  contains(origin: origin, x: wx, z: wz),
                  !CityMap.isRoad(x: wx, z: wz) else { return }
            upgradeWithUSDZ(
                named: name, into: holder,
                at: SIMD3<Float>(wx - origin.x, 0, wz - origin.z),
                yaw: yaw, uniformScale: scale,
                replacing: [])
        }
        // Planters flanking each restaurant door.
        for (wx, wz) in [(-266, -384), (-250, -384),
                         (-223, -389), (-207, -389),
                         (-180, -384), (-164, -384)] as [(Float, Float)] {
            prop("prop-planter", wx, wz, yaw: 0, scale: 0.5)
        }
        // Benches facing the restaurant fronts.
        for (wx, wz) in [(-240, -372), (-190, -372),
                         (-240, -362), (-190, -362)] as [(Float, Float)] {
            prop("prop-park-bench", wx, wz,
                 yaw: wz < -367 ? Float.pi : 0, scale: 0.8481)
        }
        // Outdoor tables with patio chairs.
        for (wx, wz) in [(-232, -377), (-198, -377)] as [(Float, Float)] {
            prop("prop-outdoor-table", wx, wz, yaw: 0, scale: 0.8524)
            prop("prop-patio-chair", wx - 1.3, wz,
                 yaw: Float.pi * 0.5, scale: 0.8471)
            prop("prop-patio-chair", wx + 1.3, wz,
                 yaw: -Float.pi * 0.5, scale: 0.8471)
        }
        prop("prop-cafe-table", -215, -358, yaw: 0, scale: 0.5011)
        prop("prop-patio-chair", -215, -356.8,
             yaw: Float.pi, scale: 0.8471)
        prop("prop-patio-chair", -215, -359.2,
             yaw: 0, scale: 0.8471)
        if catalog.exists("prop-food-truck"),
           contains(origin: origin, x: -242, z: -354),
           !CityMap.isRoad(x: -242, z: -354) {
            upgradeWithUSDZ(
                named: "prop-food-truck",
                into: holder,
                at: SIMD3<Float>(-242 - origin.x, 0, -354 - origin.z),
                yaw: 0.35,
                replacing: [])
        }
        if catalog.exists("park-pergola"),
           contains(origin: origin, x: -188, z: -354),
           !CityMap.isRoad(x: -188, z: -354) {
            upgradeWithUSDZ(
                named: "park-pergola",
                into: holder,
                at: SIMD3<Float>(-188 - origin.x, 0, -354 - origin.z),
                replacing: [])
        }
    }

    /// Walk-in dining venues. One downloaded building
    /// per lot at uniform full size, open front with a
    /// door gap in the collider segments, interior
    /// floor, downloaded tables and chairs, an order
    /// counter inside with the cashier behind it, and
    /// the venue name on the front. The primitive
    /// venueCounter/venueCounterGlow boxes are gone
    /// for good, and no shop- model or generic deco
    /// shares the lot.
    private static func addVenues(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        full: Bool
    ) {
        let catalog = CityAssetCatalog.shared
        for venue in CityMap.venues where venue.id != "arena" {
            // Stage 4 ticket / check-in / enrol /
            // borrow / shop venues: the hero building
            // is a pack spawn with a solid collider, so
            // the interaction is a staffed counter on
            // the plaza in front of it (downloaded
            // tables, planters, prompt sign), matching
            // the world counter collider and the order
            // sheet prompt anchor. Staff NPC stands
            // behind it (VenueLayout street cast).
            if CityMap.diningGeometry(for: venue.id) == nil {
                let counter = venue.counter
                guard contains(origin: origin,
                               x: counter.x, z: counter.z),
                      !CityMap.isRoad(x: counter.x,
                                      z: counter.z),
                      !CityMap.isWater(x: counter.x,
                                       z: counter.z)
                else { continue }
                func counterProp(_ name: String,
                                 _ wx: Float, _ wz: Float,
                                 scale: Float) {
                    guard catalog.exists(name) else { return }
                    upgradeWithUSDZ(
                        named: name, into: holder,
                        at: SIMD3<Float>(wx - origin.x, 0,
                                         wz - origin.z),
                        yaw: 0, uniformScale: scale,
                        replacing: [])
                }
                for dx: Float in [-1.7, 0, 1.7] {
                    counterProp("prop-outdoor-table",
                                counter.x + dx, counter.z,
                                scale: 0.8524)
                }
                for dx: Float in [-3.4, 3.4] {
                    counterProp("prop-planter",
                                counter.x + dx, counter.z,
                                scale: 0.5)
                }
                addVenueNameSign(
                    to: holder, origin: origin, bank: bank,
                    title: venue.prompt.uppercased(),
                    world: SIMD3<Float>(counter.x, 2.7,
                                        counter.z + 0.4),
                    pink: false,
                    name: "venueCounterSign_\(venue.id)")
                continue
            }
            guard let geo = CityMap.diningGeometry(for: venue.id),
                  catalog.exists(geo.asset),
                  contains(origin: origin,
                           x: venue.buildingCentre.x,
                           z: venue.buildingCentre.z)
            else { continue }
            let cx = venue.buildingCentre.x
            let cz = venue.buildingCentre.z
            let local = SIMD3<Float>(cx - origin.x, 0, cz - origin.z)
            upgradeWithUSDZ(
                named: geo.asset,
                into: holder,
                at: local,
                yaw: venue.yaw,
                uniformScale: geo.uniformScale,
                skipCollider: true,
                replacing: [])

            // Collider segments: back and side walls
            // solid, front wall in two segments leaving
            // a 4 m door gap at the centre.
            let frontZ = cz + geo.depth * 0.5
            let backZ = cz - geo.depth * 0.5
            let doorHalf: Float = 2
            let segW = (geo.width - doorHalf * 2) * 0.5
            registerBox(
                holder: holder,
                worldCentre: SIMD2<Float>(cx, backZ),
                width: geo.width, depth: 0.6)
            registerBox(
                holder: holder,
                worldCentre: SIMD2<Float>(cx - geo.width * 0.5, cz),
                width: 0.6, depth: geo.depth)
            registerBox(
                holder: holder,
                worldCentre: SIMD2<Float>(cx + geo.width * 0.5, cz),
                width: 0.6, depth: geo.depth)
            for side: Float in [-1, 1] {
                registerBox(
                    holder: holder,
                    worldCentre: SIMD2<Float>(
                        cx + side * (doorHalf + segW * 0.5), frontZ),
                    width: segW, depth: 0.6)
            }

            addVenueNameSign(
                to: holder, origin: origin, bank: bank,
                title: venue.name.uppercased(),
                world: SIMD3<Float>(cx, 5.6, frontZ + 0.35),
                pink: venue.id == "bistro",
                name: "diningSign_\(venue.id)")

            guard full else { continue }

            // Interior floor over the plaza pad.
            holder.addChild(bank.entity(
                mesh: bank.plane(width: geo.width - 1.2,
                                 depth: geo.depth - 1.2),
                material: bank.plazaStone,
                at: SIMD3<Float>(local.x, 0.045, local.z),
                name: "diningFloor_\(venue.id)"))

            func prop(_ name: String, _ wx: Float, _ wz: Float,
                      yaw: Float, scale: Float) {
                guard catalog.exists(name) else { return }
                upgradeWithUSDZ(
                    named: name, into: holder,
                    at: SIMD3<Float>(wx - origin.x, 0, wz - origin.z),
                    yaw: yaw, uniformScale: scale,
                    replacing: [])
            }
            // Downloaded cafe tables and patio chairs,
            // clear of the door-to-counter walk line.
            for (dx, dz) in [(-7.5, 2.5), (7.5, 2.5),
                             (-7.5, -2.5)] as [(Float, Float)] {
                prop("prop-cafe-table", cx + dx, cz + dz,
                     yaw: 0, scale: 0.5011)
                prop("prop-patio-chair", cx + dx, cz + dz + 1.1,
                     yaw: Float.pi, scale: 0.8471)
                prop("prop-patio-chair", cx + dx, cz + dz - 1.1,
                     yaw: 0, scale: 0.8471)
            }
            // Order counter inside: a run of downloaded
            // outdoor tables, cashier NPC behind it
            // (VenueLayout street placements), ORDER
            // sign above. Prompt anchor is this point.
            let counter = geo.counterPoint(
                centre: venue.buildingCentre)
            for dx: Float in [-1.7, 0, 1.7] {
                prop("prop-outdoor-table", cx + dx, counter.z,
                     yaw: 0, scale: 0.8524)
            }
            registerBox(
                holder: holder,
                worldCentre: SIMD2<Float>(cx, counter.z),
                width: 5.2, depth: 1.6)
            addVenueNameSign(
                to: holder, origin: origin, bank: bank,
                title: "ORDER",
                world: SIMD3<Float>(cx, 2.7, counter.z + 0.4),
                pink: venue.id == "bistro",
                name: "diningOrderSign_\(venue.id)")
        }
    }

    /// Venue name board: dark backing plus neon text,
    /// the addSignposts technique at building scale.
    private static func addVenueNameSign(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        title: String,
        world: SIMD3<Float>,
        pink: Bool,
        name: String
    ) {
        let root = Entity()
        root.name = name
        root.position = SIMD3<Float>(
            world.x - origin.x, world.y, world.z - origin.z)
        let textMesh = MeshResource.generateText(
            title,
            extrusionDepth: 0.08,
            font: .systemFont(ofSize: 0.62, weight: .heavy),
            containerFrame: .zero,
            alignment: .center,
            lineBreakMode: .byClipping)
        let bounds = textMesh.bounds
        let board = bank.entity(
            mesh: bank.box(SIMD3<Float>(
                max(4.2, bounds.extents.x + 1.4), 1.18, 0.16)),
            material: bank.railing,
            at: SIMD3<Float>(0, 0, -0.06),
            name: "signBacking")
        root.addChild(board)
        let textEntity = ModelEntity(
            mesh: textMesh,
            materials: [pink ? bank.neonPink : bank.neonGold])
        textEntity.position = SIMD3<Float>(
            -bounds.center.x, -bounds.center.y, 0.04)
        root.addChild(textEntity)
        holder.addChild(root)
    }

    private static func addArena(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let centre = CityMap.venues.first(where: { $0.id == "arena" })?.buildingCentre
            ?? SIMD3<Float>(144, 0, -338)
        guard contains(origin: origin, x: centre.x, z: centre.z)
        else { return }
        let local = SIMD3<Float>(
            centre.x - origin.x, 0, centre.z - origin.z)
        if CityAssetCatalog.shared.exists(VelvetPackStore.text("venue.arena.asset", "landmark-stadium")) {
            upgradeWithUSDZ(
                named: VelvetPackStore.text("venue.arena.asset", "landmark-stadium"),
                into: holder,
                at: local,
                yaw: Float.pi,
                replacing: [])
        }
        // No neon slab marquee fallback; the arena
        // name sign in addSignposts carries the label.
        let cheer = CityMap.arenaCheerSpot
        holder.addChild(bank.entity(
            mesh: bank.plane(width: 72, depth: 38),
            material: bank.plazaStone,
            at: SIMD3<Float>(cheer.x - origin.x, 0.032, cheer.z - origin.z),
            name: "concoursePlaza"))
    }

    private static func addClubForecourt(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        guard contains(origin: origin, x: 0, z: -4) else { return }
        let catalog = CityAssetCatalog.shared
        holder.addChild(bank.entity(
            mesh: bank.plane(width: 10, depth: 8),
            material: bank.redCarpet,
            at: SIMD3<Float>(-origin.x, 0.038, -4 - origin.z),
            name: "clubRedCarpet"))
        if catalog.exists("prop-valet") {
            upgradeWithUSDZ(
                named: "prop-valet",
                into: holder,
                at: SIMD3<Float>(6.4 - origin.x, 0, -2.6 - origin.z),
                yaw: 0,
                replacing: [])
        }
        // Neon marquee, entrance canopy, queue posts
        // and rope tailoring the downloaded club front.
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(11, 0.28, 2.6)),
            material: bank.neonPink,
            at: SIMD3<Float>(-origin.x, 4.55, -8.2 - origin.z),
            name: "clubMarqueeCanopy"))
        for sx: Float in [-5.2, 5.2] {
            holder.addChild(bank.entity(
                mesh: bank.cylinder(height: 4.5, radius: 0.09),
                material: bank.metal,
                at: SIMD3<Float>(sx - origin.x, 2.25, -7.1 - origin.z),
                name: "clubCanopyPost"))
        }
        for qx: Float in [-3.6, -1.2, 1.2, 3.6] {
            holder.addChild(bank.entity(
                mesh: bank.cylinder(height: 0.95, radius: 0.055),
                material: bank.neonGold,
                at: SIMD3<Float>(qx - origin.x, 0.48, -3.4 - origin.z),
                name: "clubQueuePost"))
        }
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(7.4, 0.07, 0.07)),
            material: bank.neonPurple,
            at: SIMD3<Float>(-origin.x, 0.88, -3.4 - origin.z),
            name: "clubQueueRope"))
        if catalog.exists("prop-velvet-ropes") {
            for sx: Float in [-4.6, 4.6] {
                upgradeWithUSDZ(
                    named: "prop-velvet-ropes",
                    into: holder,
                    at: SIMD3<Float>(sx - origin.x, 0, -4.8 - origin.z),
                    yaw: Float.pi * 0.5,
                    replacing: [])
            }
        }
    }

    private static func addCanalMarina(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        full: Bool
    ) {
        let canal = CityMap.canal
        let catalog = CityAssetCatalog.shared

        // Miami River seawall coping + palm riverwalk (z = canal.minZ..canal.maxZ)
        if origin.z + CityMap.chunkSize > canal.minZ - 14
            && origin.z < canal.maxZ + 14
            && origin.x < canal.maxX {
            let wallSpans = clearSpans(
                from: max(origin.x, canal.minX),
                to: min(origin.x + CityMap.chunkSize, canal.maxX),
                margin: CityMap.northSouthHalfWidth + 3.8)
            for wallZ: Float in [canal.minZ - 0.25, canal.maxZ + 0.25] {
                guard wallZ >= origin.z && wallZ < origin.z + CityMap.chunkSize else { continue }
                for (sx1, sx2) in wallSpans {
                    let len = sx2 - sx1
                    guard len > 0.3 else { continue }
                    holder.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(len, 0.36, 0.58)),
                        material: bank.curb,
                        at: SIMD3<Float>((sx1 + sx2) * 0.5 - origin.x, 0.18, wallZ - origin.z),
                        name: "canalSeawallCoping"))
                }
            }
            var px = origin.x + 12
            while px < min(origin.x + CityMap.chunkSize, canal.maxX - 8) {
                if !isNearCrossStreet(px, margin: 14.0) {
                    for palmZ: Float in [canal.minZ - 4.0, canal.maxZ + 4.0] {
                        addPalm(
                            to: holder, origin: origin,
                            world: SIMD3<Float>(px, 0, palmZ), bank: bank)
                    }
                }
                px += 22
            }
        }

        // Biscayne Bay & Miami River superyachts, sailboats, and jet skis
        let marinaVessels: [(String, Float, Float, Float)] = [
            ("sea-superyacht", 285, 95, 0.2),
            ("landmark-yacht", 295, -60, -0.15),
            ("sea-superyacht", 440, 140, Float.pi * 0.5),
            ("landmark-yacht", 760, 110, 0.4),
            ("sea-catamaran", 860, -140, -0.3),
            ("sea-sailboat", 640, -240, 0.25),
            ("sea-superyacht", 1250, 120, Float.pi * 0.4),
            ("landmark-yacht", 1420, -180, -0.2),
            ("sea-jetski", 360, -90, 0.6),
            ("sea-jetski", 1360, 210, -0.5),
            ("sea-sailboat", -40, 300, 0.05),
            ("sea-catamaran", -220, 300, -0.05),
            ("landmark-yacht", 140, 300, 0.1)
        ]
        for (asset, wx, wz, yaw) in marinaVessels {
            guard catalog.exists(asset), contains(origin: origin, x: wx, z: wz) else { continue }
            upgradeWithUSDZ(
                named: asset,
                into: holder,
                at: SIMD3<Float>(wx - origin.x, 0, wz - origin.z),
                yaw: yaw,
                replacing: [])
        }
    }

    private static func addBeachfront(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        // Real Miami South Beach runs North-South along the eastern Atlantic shoreline
        // (Ocean Drive at x = 2088, Lummus Park x = 2104..2166, Sand x = 2166..2255).
        guard origin.x + CityMap.chunkSize > 2096
                && origin.x < CityMap.ocean.maxX else { return }
        let catalog = CityAssetCatalog.shared
        var wz = max(origin.z + 14, -1120)
        let maxZ = min(origin.z + CityMap.chunkSize, 880)
        while wz < maxZ {
            // Iconic Lummus Park double palm rows along Ocean Drive boardwalk
            addPalm(to: holder, origin: origin,
                    world: SIMD3<Float>(2110, 0, wz), bank: bank)
            addPalm(to: holder, origin: origin,
                    world: SIMD3<Float>(2156, 0, wz + 12), bank: bank)
            // Beach umbrellas along the golden Atlantic sand
            if catalog.exists("beach-umbrella-set")
                && contains(origin: origin, x: 2196, z: wz) {
                upgradeWithUSDZ(
                    named: "beach-umbrella-set",
                    into: holder,
                    at: SIMD3<Float>(2196 - origin.x, 0, wz - origin.z),
                    yaw: Float(abs(Int(wz)) % 4) * 0.4,
                    replacing: [])
            }
            wz += 28
        }

        // Signature South Beach lifeguard towers, tiki bars, cabanas, and Atlantic pier
        let coastalItems: [(String, Float, Float, Float)] = [
            ("landmark-pier", 2248, 860, Float.pi * 0.5),
            ("beach-lifeguard-tower", 2212, -320, -Float.pi * 0.5),
            ("beach-lifeguard-tower", 2212, 40, -Float.pi * 0.5),
            ("beach-lifeguard-tower", 2212, 420, -Float.pi * 0.5),
            ("beach-tiki-bar", 2140, -80, Float.pi * 0.5),
            ("beach-cabana", 2184, -180, -Float.pi * 0.5),
            ("beach-volleyball", 2188, 180, 0),
            ("harbor-lighthouse", 2232, 905, 0),
            ("landmark-yacht", 2295, -240, 0),
            ("sea-superyacht", 2310, 260, Float.pi),
            ("sea-sailboat", 2285, 60, 0.4)
        ]
        for (asset, wx, wz, yaw) in coastalItems {
            guard catalog.exists(asset), contains(origin: origin, x: wx, z: wz) else { continue }
            upgradeWithUSDZ(
                named: asset,
                into: holder,
                at: SIMD3<Float>(wx - origin.x, 0, wz - origin.z),
                yaw: yaw,
                replacing: [])
        }
    }


    // MARK: - Velvet Strip dressing (reference video)

    /// Traffic signals, cones, neon storefronts and
    /// the ferris wheel on the Velvet Strip. The pack
    /// assets (prop-traffic-signal, prop-traffic-cone,
    /// landmark-ferris-wheel) shipped in v5-v6 with
    /// no placement code, and the one traffic-light
    /// call site checked a different asset name, so
    /// none of it ever appeared. Signals and the
    /// ferris wheel build in shell chunks too so they
    /// read down the strip; cones and storefronts are
    /// full-chunk detail. Every item is visible and
    /// registers a matching footprint, nothing here
    /// blocks empty pavement.
    private static func addStripDressing(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        full: Bool
    ) {
        guard VelvetPackStore.flag(
            "strip.dressingEnabled", true) else { return }
        let catalog = CityAssetCatalog.shared
        let b = CityMap.boulevard

        // Realistic Miami dark-steel cantilever traffic signals with live cycling Red/Yellow/Green LEDs.
        if VelvetPackStore.flag("strip.signalsEnabled", true) {
            for roadX in CityMap.northSouthCentres {
                let corners: [(Float, Float, Float, Bool)] = [
                    (roadX - 8.6, b.minZ - 0.8, 0, true),
                    (roadX + 8.6, b.maxZ + 0.8, Float.pi, true)
                ]
                for (tx, tz, yaw, isNS) in corners {
                    guard contains(origin: origin, x: tx, z: tz),
                          !CityMap.isWater(x: tx, z: tz) else { continue }
                    addRealisticTrafficSignal(
                        to: holder,
                        origin: origin,
                        world: SIMD3<Float>(tx, 0, tz),
                        yaw: yaw,
                        isNorthSouth: isNS,
                        bank: bank)
                }
            }
        }

        // Ferris wheel closing the east vista of the
        // strip, clear of the last lots (x > 224).
        if VelvetPackStore.flag("ferris.enabled", true) {
            let fx = Float(VelvetPackStore.number(
                "ferris.x", 236))
            let fz = Float(VelvetPackStore.number(
                "ferris.z", 44))
            if contains(origin: origin, x: fx, z: fz) {
                addFerrisWheel(to: holder, origin: origin,
                               bank: bank, cx: fx, cz: fz)
            }
        }

        guard full else { return }

        // Cones: intersection approaches plus a median
        // row down the boulevard, clear of crossings.
        if VelvetPackStore.flag("strip.conesEnabled", true) {
            let coneAsset = catalog.exists(
                "prop-traffic-cone")
                ? "prop-traffic-cone" : nil
            var coneSpots: [SIMD2<Float>] = []
            for roadX in CityMap.northSouthCentres {
                for dx: Float in [-11, 11] {
                    coneSpots.append(SIMD2<Float>(
                        roadX + dx, b.minZ + 0.8))
                    coneSpots.append(SIMD2<Float>(
                        roadX + dx, b.maxZ - 0.8))
                }
            }
            // No median cones: nothing sits in the
            // middle of the road.
            for spot in coneSpots {
                guard contains(
                    origin: origin, x: spot.x, z: spot.y)
                else { continue }
                let local = SIMD3<Float>(
                    spot.x - origin.x, 0, spot.y - origin.z)
                // Downloaded cone only. The cylinder
                // fallback read as a blob; no asset,
                // no cone.
                if let coneAsset {
                    upgradeWithUSDZ(
                        named: coneAsset, into: holder,
                        at: local, replacing: [])
                }
            }
        }

        // Neon storefronts along both frontages:
        // glass band plus a coloured neon strip,
        // clear of cross streets, the club forecourt
        // and the park opening.
        if VelvetPackStore.flag(
            "strip.storefrontsEnabled", false) {
            let neonCycle = [bank.neonPink, bank.neonCyan,
                             bank.neonGold, bank.neonPurple]
            let segW = Float(VelvetPackStore.number(
                "strip.storefrontWidth", 11))
            var sx: Float = -246
            var index = 0
            while sx <= 246 {
                defer {
                    sx += segW + 1
                    index += 1
                }
                if isNearCrossStreet(sx, margin: 10.5) {
                    continue
                }
                let neon = neonCycle[
                    index % neonCycle.count]
                // North frontage, facing the strip.
                if !(sx > -20 && sx < 14),
                   contains(origin: origin, x: sx, z: -9.85) {
                    addStorefront(
                        to: holder, origin: origin,
                        centreX: sx, z: -9.85, facing: 1,
                        width: segW, neon: neon, bank: bank)
                }
                // South frontage, facing the strip.
                if !(sx > -54 && sx < 16),
                   contains(origin: origin, x: sx, z: 31.85) {
                    addStorefront(
                        to: holder, origin: origin,
                        centreX: sx, z: 31.85, facing: -1,
                        width: segW, neon: neon, bank: bank)
                }
            }
        }
    }

    private static func addStorefront(
        to holder: Entity,
        origin: SIMD3<Float>,
        centreX: Float,
        z: Float,
        facing: Float,
        width: Float,
        neon: PhysicallyBasedMaterial,
        bank: CityMeshBank
    ) {
        let localX = centreX - origin.x
        let localZ = z - origin.z
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(width, 3.4, 0.35)),
            material: bank.storefront,
            at: SIMD3<Float>(localX, 1.7, localZ),
            name: "neonStorefrontGlass"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(width, 0.30, 0.14)),
            material: neon,
            at: SIMD3<Float>(
                localX, 3.62, localZ + facing * 0.26),
            name: "neonStorefrontStrip"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(width, 0.10, 1.15)),
            material: neon,
            at: SIMD3<Float>(
                localX, 2.92, localZ + facing * 0.72),
            name: "neonStorefrontAwning"))
        registerBox(
            holder: holder,
            worldCentre: SIMD2<Float>(centreX, z),
            width: width, depth: 0.5)
    }

    /// Realistic Miami-Dade galvanized dark-steel cantilever traffic signal
    /// with overhead mast arm, black signal housings, 3D sun-visor hoods, and
    /// live cycling Red / Yellow / Green LED lenses animated by CityEnvironment.
    private static func addRealisticTrafficSignal(
        to holder: Entity,
        origin: SIMD3<Float>,
        world: SIMD3<Float>,
        yaw: Float,
        isNorthSouth: Bool,
        bank: CityMeshBank
    ) {
        let root = Entity()
        root.name = "realisticTrafficSignal"
        root.position = SIMD3<Float>(
            world.x - origin.x, 0, world.z - origin.z)
        root.orientation = simd_quatf(
            angle: yaw, axis: SIMD3<Float>(0, 1, 0))

        var poleMat = PhysicallyBasedMaterial()
        poleMat.baseColor = .init(tint: UIColor(red: 0.16, green: 0.18, blue: 0.21, alpha: 1))
        poleMat.metallic = .init(floatLiteral: 0.78)
        poleMat.roughness = .init(floatLiteral: 0.34)

        var housingMat = PhysicallyBasedMaterial()
        housingMat.baseColor = .init(tint: UIColor(red: 0.06, green: 0.07, blue: 0.08, alpha: 1))
        housingMat.metallic = .init(floatLiteral: 0.25)
        housingMat.roughness = .init(floatLiteral: 0.45)

        var concreteMat = PhysicallyBasedMaterial()
        concreteMat.baseColor = .init(tint: UIColor(red: 0.56, green: 0.56, blue: 0.55, alpha: 1))
        concreteMat.roughness = .init(floatLiteral: 0.88)

        var backplateTrim = PhysicallyBasedMaterial()
        backplateTrim.baseColor = .init(tint: UIColor(red: 0.92, green: 0.72, blue: 0.10, alpha: 1))
        backplateTrim.roughness = .init(floatLiteral: 0.42)

        // Concrete pedestal + steel base flange
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(0.54, 0.42, 0.54)),
            material: concreteMat,
            at: SIMD3<Float>(0, 0.21, 0),
            name: "signalBase"))
        root.addChild(bank.entity(
            mesh: bank.cylinder(height: 0.12, radius: 0.22),
            material: poleMat,
            at: SIMD3<Float>(0, 0.46, 0),
            name: "signalFlange"))

        // Tall dark-steel vertical mast + overhead cantilever arm reaching over the traffic lane
        root.addChild(bank.entity(
            mesh: bank.cylinder(height: 6.1, radius: 0.115),
            material: poleMat,
            at: SIMD3<Float>(0, 3.45, 0),
            name: "signalPole"))
        let arm = bank.entity(
            mesh: bank.cylinder(height: 5.0, radius: 0.085),
            material: poleMat,
            at: SIMD3<Float>(2.45, 5.95, 0),
            name: "signalMastArm")
        arm.orientation = simd_quatf(angle: Float.pi * 0.5, axis: SIMD3<Float>(0, 0, 1))
        root.addChild(arm)

        // Collar bracket joining vertical mast and horizontal cantilever arm
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(0.42, 0.36, 0.30)),
            material: poleMat,
            at: SIMD3<Float>(0.12, 5.95, 0),
            name: "signalCollar"))

        let prefix = isNorthSouth ? "TrafficLightNS" : "TrafficLight"
        let lensSpecs: [(suffix: String, dy: Float, initial: PhysicallyBasedMaterial)] = [
            ("Red", 0.36, bank.signalRed),
            ("Yellow", 0.0, bank.signalYellow),
            ("Green", -0.36, bank.signalGreen)
        ]

        func attachHead(at pos: SIMD3<Float>, scale: Float) {
            let head = Entity()
            head.position = pos
            head.scale = SIMD3<Float>(repeating: scale)

            // Florida-DOT reflective yellow-bordered black backplate
            head.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(0.54, 1.28, 0.04)),
                material: backplateTrim,
                at: SIMD3<Float>(0, 0, -0.14),
                name: "signalBackplateBorder"))
            head.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(0.48, 1.22, 0.05)),
                material: housingMat,
                at: SIMD3<Float>(0, 0, -0.13),
                name: "signalBackplate"))
            // Main black aluminum 3-section signal housing
            head.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(0.36, 1.12, 0.28)),
                material: housingMat,
                at: SIMD3<Float>(0, 0, 0),
                name: "signalHousing"))

            for spec in lensSpecs {
                // 3D sun-visor hood above each lens
                head.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(0.26, 0.04, 0.22)),
                    material: housingMat,
                    at: SIMD3<Float>(0, spec.dy + 0.13, 0.20),
                    name: "signalVisorTop"))
                head.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(0.035, 0.16, 0.18)),
                    material: housingMat,
                    at: SIMD3<Float>(-0.125, spec.dy + 0.05, 0.18),
                    name: "signalVisorLeft"))
                head.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(0.035, 0.16, 0.18)),
                    material: housingMat,
                    at: SIMD3<Float>(0.125, spec.dy + 0.05, 0.18),
                    name: "signalVisorRight"))

                // Animated LED lens matched by CityEnvironment.trafficKey(_:)
                let lens = bank.entity(
                    mesh: bank.cylinder(height: 0.05, radius: 0.115),
                    material: spec.initial,
                    at: SIMD3<Float>(0, spec.dy, 0.145),
                    name: "\(prefix)\(spec.suffix)")
                lens.orientation = simd_quatf(
                    angle: Float.pi * 0.5,
                    axis: SIMD3<Float>(1, 0, 0))
                head.addChild(lens)
            }
            root.addChild(head)
        }

        // Primary overhead signal heads suspended on the cantilever mast arm
        attachHead(at: SIMD3<Float>(2.55, 5.28, 0.16), scale: 1.05)
        attachHead(at: SIMD3<Float>(4.35, 5.28, 0.16), scale: 1.05)
        // Secondary eye-level signal head mounted on the vertical steel mast
        attachHead(at: SIMD3<Float>(0, 3.85, 0.24), scale: 0.85)

        holder.addChild(root)
        registerDisc(
            holder: holder,
            worldCentre: SIMD2<Float>(world.x, world.z),
            radius: Float(VelvetPackStore.number(
                "collision.signalRadius", 0.34)))
    }

    /// Detailed rotating Bayfront wheel. Rotor and
    /// cabin pivots are named for CityEnvironment,
    /// which turns the rotor and counter-turns cabins
    /// so they stay upright. Plane is YZ, axle X,
    /// facing the strip from the east.
    private static func addFerrisWheel(
        to holder: Entity, origin: SIMD3<Float>,
        bank: CityMeshBank, cx: Float, cz: Float
    ) {
        let hubY: Float = 17
        let radius: Float = 15
        let lx = cx - origin.x
        let lz = cz - origin.z
        // Plaza, entrance booth and queue rails.
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(12, 0.24, 36)),
            material: bank.plazaStone,
            at: SIMD3<Float>(lx, 0.12, lz), name: "ferrisPlaza"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(4.5, 3.0, 5)),
            material: bank.facadeCool,
            at: SIMD3<Float>(lx - 6.5, 1.5, lz), name: "ferrisBooth"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(4.9, 0.35, 5.4)),
            material: bank.neonCyan,
            at: SIMD3<Float>(lx - 6.5, 3.2, lz), name: "ferrisBoothRoof"))
        // A-frame supports, two pairs either side.
        for sx: Float in [-2.4, 2.4] {
            for tilt: Float in [-0.46, 0.46] {
                let leg = bank.entity(
                    mesh: bank.cylinder(height: 19.5, radius: 0.34),
                    material: bank.metal,
                    at: SIMD3<Float>(lx + sx, 8.4, lz + tilt * 9.2),
                    name: "ferrisSupport")
                leg.orientation = simd_quatf(
                    angle: tilt, axis: SIMD3<Float>(1, 0, 0))
                holder.addChild(leg)
            }
        }
        let axle = bank.entity(
            mesh: bank.cylinder(height: 6.4, radius: 0.55),
            material: bank.metal,
            at: SIMD3<Float>(lx, hubY, lz), name: "ferrisAxle")
        axle.orientation = simd_quatf(
            angle: Float.pi / 2, axis: SIMD3<Float>(0, 0, 1))
        holder.addChild(axle)
        registerBox(holder: holder,
                    worldCentre: SIMD2<Float>(cx, cz),
                    width: 7, depth: 10)
        // Rotor: twin rims, spokes, lights, cabins.
        let rotor = Entity()
        rotor.name = "ferrisWheelRotor"
        rotor.position = SIMD3<Float>(lx, hubY, lz)
        holder.addChild(rotor)
        let cabinMats = [bank.neonPink, bank.neonCyan,
                         bank.neonGold, bank.neonPurple]
        let segments = 36
        for i in 0..<segments {
            let a = Float(i) / Float(segments) * Float.pi * 2
            let py = cos(a) * radius
            let pz = sin(a) * radius
            for sx: Float in [-1.5, 1.5] {
                let rim = bank.entity(
                    mesh: bank.box(SIMD3<Float>(0.30, 0.30, 2.72)),
                    material: bank.metal,
                    at: SIMD3<Float>(sx, py, pz), name: "ferrisRim")
                rim.orientation = simd_quatf(
                    angle: a, axis: SIMD3<Float>(1, 0, 0))
                rotor.addChild(rim)
            }
            let bulb = bank.entity(
                mesh: bank.box(SIMD3<Float>(0.34, 0.34, 0.34)),
                material: cabinMats[i % cabinMats.count],
                at: SIMD3<Float>(-1.85, py, pz), name: "ferrisBulb")
            rotor.addChild(bulb)
            if i % 3 == 0 {
                for sx: Float in [-1.5, 1.5] {
                    let spoke = bank.entity(
                        mesh: bank.cylinder(height: radius, radius: 0.10),
                        material: bank.metal,
                        at: SIMD3<Float>(sx, py * 0.5, pz * 0.5),
                        name: "ferrisSpoke")
                    spoke.orientation = simd_quatf(
                        angle: a, axis: SIMD3<Float>(1, 0, 0))
                    rotor.addChild(spoke)
                }
                let pivot = Entity()
                pivot.name = "ferrisCabin"
                pivot.position = SIMD3<Float>(0, py, pz)
                rotor.addChild(pivot)
                pivot.addChild(bank.entity(
                    mesh: bank.cylinder(height: 1.1, radius: 0.09),
                    material: bank.metal,
                    at: SIMD3<Float>(0, -0.55, 0), name: "ferrisHanger"))
                pivot.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(2.5, 2.1, 2.5)),
                    material: cabinMats[(i / 3) % cabinMats.count],
                    at: SIMD3<Float>(0, -2.15, 0), name: "ferrisCabinBody"))
                pivot.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(2.56, 0.75, 2.56)),
                    material: bank.windowGlow,
                    at: SIMD3<Float>(0, -1.85, 0), name: "ferrisCabinGlass"))
                pivot.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(2.8, 0.24, 2.8)),
                    material: bank.metal,
                    at: SIMD3<Float>(0, -1.02, 0), name: "ferrisCabinRoof"))
            }
        }
    }

    /// Citywide street furniture audit fill: explicit
    /// sidewalk slabs both sides of EW/NS roads,
    /// traffic signals, street-name and speed signs
    /// at intersections. Everything sits on sidewalk,
    /// never road surface (isRoad guard on props).
    private static func addStreetDetails(
        to holder: Entity, origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let chunkMinX = origin.x
        let chunkMaxX = origin.x + CityMap.chunkSize
        let chunkMinZ = origin.z
        let chunkMaxZ = origin.z + CityMap.chunkSize
        // Sidewalk slabs, EW roads.
        for road in CityMap.eastWestRoads {
            let x1 = max(chunkMinX, road.minX)
            let x2 = min(chunkMaxX, road.maxX)
            guard x2 - x1 > 1 else { continue }
            for side: Float in [-1, 1] {
                let wz = side < 0 ? road.minZ - 1.9 : road.maxZ + 1.9
                guard wz >= chunkMinZ, wz < chunkMaxZ,
                      !CityMap.isWater(x: (x1 + x2) / 2, z: wz),
                      CityMap.bridgeHeight(x: (x1 + x2) / 2, z: wz) <= 0.01
                else { continue }
                for span in clearSpans(from: x1, to: x2,
                                       margin: CityMap.northSouthHalfWidth + 0.4) {
                    guard span.1 - span.0 > 1 else { continue }
                    holder.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(span.1 - span.0, 0.10, 3.6)),
                        material: bank.sidewalk,
                        at: SIMD3<Float>((span.0 + span.1) / 2 - origin.x,
                                         0.055, wz - origin.z),
                        name: "ewSidewalkSlab"))
                    holder.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(span.1 - span.0, 0.15, 0.26)),
                        material: bank.curb,
                        at: SIMD3<Float>((span.0 + span.1) / 2 - origin.x,
                                         0.08, wz - side * 1.82 - origin.z),
                        name: "ewCurb"))
                }
            }
        }
        // Sidewalk slabs, NS roads.
        for road in CityMap.northSouthRoads {
            let z1 = max(chunkMinZ, road.minZ)
            let z2 = min(chunkMaxZ, road.maxZ)
            guard z2 - z1 > 1 else { continue }
            for side: Float in [-1, 1] {
                let wx = road.x + side * (road.halfWidth + 1.9)
                guard wx >= chunkMinX, wx < chunkMaxX,
                      !CityMap.isWater(x: wx, z: (z1 + z2) / 2),
                      CityMap.bridgeHeight(x: wx, z: (z1 + z2) / 2) <= 0.01
                else { continue }
                var spans: [(Float, Float)] = [(z1, z2)]
                for ew in CityMap.eastWestRoads
                where road.x >= ew.minX - 2 && road.x <= ew.maxX + 2 {
                    var next: [(Float, Float)] = []
                    for span in spans {
                        if ew.maxZ + 0.4 <= span.0 || ew.minZ - 0.4 >= span.1 {
                            next.append(span)
                        } else {
                            if ew.minZ - 0.4 > span.0 + 0.5 {
                                next.append((span.0, ew.minZ - 0.4))
                            }
                            if ew.maxZ + 0.4 < span.1 - 0.5 {
                                next.append((ew.maxZ + 0.4, span.1))
                            }
                        }
                    }
                    spans = next
                }
                for span in spans where span.1 - span.0 > 1 {
                    holder.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(3.6, 0.10, span.1 - span.0)),
                        material: bank.sidewalk,
                        at: SIMD3<Float>(wx - origin.x, 0.055,
                                         (span.0 + span.1) / 2 - origin.z),
                        name: "nsSidewalkSlab"))
                }
            }
        }
        // Intersections: signals on corners, street
        // name blade, speed sign on sidewalk.
        for ew in CityMap.eastWestRoads {
            for ns in CityMap.northSouthRoads {
                guard ns.x >= ew.minX, ns.x <= ew.maxX,
                      ew.centreZ >= ns.minZ, ew.centreZ <= ns.maxZ,
                      contains(origin: origin, x: ns.x, z: ew.centreZ),
                      !CityMap.isWater(x: ns.x, z: ew.centreZ),
                      CityMap.bridgeHeight(x: ns.x, z: ew.centreZ) <= 0.01
                else { continue }
                // Skip boulevard strip: signals already there.
                guard abs(ew.centreZ - CityMap.boulevard.centreZ) > 20
                else { continue }
                let corners: [(Float, Float, Float)] = [
                    (ns.x - ns.halfWidth - 1.6, ew.minZ - 1.6, 0),
                    (ns.x + ns.halfWidth + 1.6, ew.maxZ + 1.6, Float.pi)
                ]
                for corner in corners
                where !CityMap.isRoad(x: corner.0, z: corner.1) {
                    addRealisticTrafficSignal(
                        to: holder, origin: origin,
                        world: SIMD3<Float>(corner.0, 0, corner.1),
                        yaw: corner.2, isNorthSouth: true, bank: bank)
                }
                addPoleSign(to: holder, origin: origin, bank: bank,
                            world: SIMD2<Float>(ns.x + ns.halfWidth + 2.0,
                                                ew.minZ - 2.0),
                            text: ns.name.uppercased(), speed: false)
                addPoleSign(to: holder, origin: origin, bank: bank,
                            world: SIMD2<Float>(ns.x - ns.halfWidth - 2.0,
                                                ew.maxZ + 2.0),
                            text: "30", speed: true)
            }
        }
    }

    private static func addPoleSign(
        to holder: Entity, origin: SIMD3<Float>,
        bank: CityMeshBank, world: SIMD2<Float>,
        text: String, speed: Bool
    ) {
        guard contains(origin: origin, x: world.x, z: world.y),
              !CityMap.isRoad(x: world.x, z: world.y),
              !CityMap.isWater(x: world.x, z: world.y) else { return }
        let local = SIMD3<Float>(world.x - origin.x, 0, world.y - origin.z)
        holder.addChild(bank.entity(
            mesh: bank.cylinder(height: 3.1, radius: 0.06),
            material: bank.metal,
            at: SIMD3<Float>(local.x, 1.55, local.z), name: "signPole"))
        let boardW: Float = speed ? 0.85 : 2.6
        let boardH: Float = speed ? 1.05 : 0.5
        var boardMat = PhysicallyBasedMaterial()
        boardMat.baseColor = .init(tint: speed
            ? UIColor.white
            : UIColor(red: 0.05, green: 0.35, blue: 0.22, alpha: 1))
        boardMat.roughness = .init(floatLiteral: 0.5)
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(boardW, boardH, 0.06)),
            material: boardMat,
            at: SIMD3<Float>(local.x, 2.95, local.z),
            name: speed ? "speedSign" : "streetNameSign"))
        let mesh = MeshResource.generateText(
            speed ? "30" : text,
            extrusionDepth: 0.02,
            font: .systemFont(ofSize: speed ? 0.42 : 0.30, weight: .bold),
            containerFrame: .zero, alignment: .center,
            lineBreakMode: .byClipping)
        var textMat = PhysicallyBasedMaterial()
        textMat.baseColor = .init(tint: speed ? UIColor.black : UIColor.white)
        let label = ModelEntity(mesh: mesh, materials: [textMat])
        label.name = speed ? "speedSignText" : "streetNameText"
        label.position = SIMD3<Float>(
            local.x - mesh.bounds.center.x,
            2.95 - mesh.bounds.center.y,
            local.z + 0.05)
        holder.addChild(label)
        registerDisc(holder: holder, worldCentre: world, radius: 0.25)
    }

    private static func addSignposts(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let signs: [(title: String, pos: SIMD3<Float>, yaw: Float, pink: Bool)] = [
            ("VELVET CLUB", SIMD3<Float>(0, 5.2, -9.6), 0, true),
            ("THE RESIDENCE", SIMD3<Float>(-126.4, 5.2, 460.0), -Float.pi * 0.5, false),
            ("VELVET MALL", SIMD3<Float>(62, 5.2, -9.6), 0, false),
            ("ROYAL HOTEL", SIMD3<Float>(-34, 5.2, -9.6), 0, false),
            ("VELVET CINEMA", SIMD3<Float>(142, 5.2, -9.6), 0, true),
            ("AUTO LUXE", SIMD3<Float>(-100, 5.2, -9.6), 0, false),
            ("VELVET CASINO", SIMD3<Float>(142, 5.2, 31.6), Float.pi, true),
            ("VELVET MUSEUM", SIMD3<Float>(-100, 5.2, 31.6), Float.pi, false),
            ("VELVET GYM", SIMD3<Float>(-180, 5.2, -9.6), 0, false),
            ("VELVET SPA", SIMD3<Float>(209, 5.2, -9.6), 0, true),
            ("PALMS PLAZA", SIMD3<Float>(-19, 4.4, 34.5), Float.pi, false),
            ("BISCAYNE MARINA", SIMD3<Float>(-19, 4.4, 83.2), Float.pi, false),
            // Dining venue signs live on their
            // buildings in addVenues, at the real
            // plaza fronts, not the pre-Miami row.
            ("VELVET ARENA", SIMD3<Float>(144, 6.2, -262.0), 0, true),
        ]
        for sign in signs {
            guard contains(origin: origin, x: sign.pos.x, z: sign.pos.z) else { continue }
            // Never spawn a floating facade sign unless an actual building lot
            // stands directly behind it.
            let hasBuilding = CityMap.lots.contains { lot in
                sign.pos.x >= lot.minX - 4.0 && sign.pos.x <= lot.maxX + 4.0
                    && sign.pos.z >= lot.minZ - 14.0 && sign.pos.z <= lot.maxZ + 14.0
            }
            guard hasBuilding else { continue }
            let signRoot = Entity()
            signRoot.name = "landmarkSign_\(sign.title)"
            signRoot.position = SIMD3<Float>(
                sign.pos.x - origin.x,
                sign.pos.y,
                sign.pos.z - origin.z)
            signRoot.orientation = simd_quatf(angle: sign.yaw, axis: SIMD3<Float>(0, 1, 0))

            let textMesh = MeshResource.generateText(
                sign.title,
                extrusionDepth: 0.08,
                font: .systemFont(ofSize: 0.62, weight: .heavy),
                containerFrame: .zero,
                alignment: .center,
                lineBreakMode: .byClipping)
            let bounds = textMesh.bounds
            let width = max(4.2, bounds.extents.x + 1.4)

            let board = bank.entity(
                mesh: bank.box(SIMD3<Float>(width, 1.18, 0.16)),
                material: bank.railing,
                at: SIMD3<Float>(0, 0, -0.06),
                name: "signBacking")
            signRoot.addChild(board)

            let textEntity = ModelEntity(
                mesh: textMesh,
                materials: [sign.pink ? bank.neonPink : bank.neonGold])
            textEntity.position = SIMD3<Float>(
                -bounds.center.x,
                -bounds.center.y,
                0.04)
            signRoot.addChild(textEntity)
            holder.addChild(signRoot)
            // No ground collider: the sign board hangs
            // at y 5 with no pole mesh, so a disc here
            // blocked empty pavement invisibly.
        }
        // Manifest district signposts. These used to
        // exist only as invisible world colliders,
        // some in road centres and water; QA moved
        // those onto sidewalks and they now render
        // as a pole, board and title matching the
        // collider disc in CityMap.worldColliders.
        for post in CityMap.signposts {
            guard contains(origin: origin,
                           x: post.position.x,
                           z: post.position.z),
                  !CityMap.isRoad(x: post.position.x,
                                  z: post.position.z),
                  !CityMap.isWater(x: post.position.x,
                                   z: post.position.z)
            else { continue }
            let local = SIMD3<Float>(
                post.position.x - origin.x, 0,
                post.position.z - origin.z)
            holder.addChild(bank.entity(
                mesh: bank.cylinder(height: 3.2,
                                    radius: 0.08),
                material: bank.metal,
                at: SIMD3<Float>(local.x, 1.6, local.z),
                name: "districtSignPole"))
            let root = Entity()
            root.name = "districtSign_\(post.title)"
            root.position = SIMD3<Float>(
                local.x, 3.1, local.z)
            root.orientation = simd_quatf(
                angle: post.yaw,
                axis: SIMD3<Float>(0, 1, 0))
            let textMesh = MeshResource.generateText(
                post.title,
                extrusionDepth: 0.04,
                font: .systemFont(ofSize: 0.34,
                                  weight: .bold),
                containerFrame: .zero,
                alignment: .center,
                lineBreakMode: .byClipping)
            let bounds = textMesh.bounds
            root.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(
                    max(2.6, bounds.extents.x + 0.8),
                    0.72, 0.12)),
                material: bank.railing,
                at: SIMD3<Float>(0, 0, -0.05),
                name: "districtSignBoard"))
            let label = ModelEntity(
                mesh: textMesh,
                materials: [bank.neonGold])
            label.position = SIMD3<Float>(
                -bounds.center.x, -bounds.center.y, 0.04)
            root.addChild(label)
            holder.addChild(root)
        }
    }

    static func addLamp(
        to holder: Entity,
        origin: SIMD3<Float>,
        world: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        // Causeway walkway lamps sit on the deck
        // (world.y carries bridge height); street
        // lamps pass y 0 and keep the road/water
        // guard. A deck lamp is off asphalt by its
        // walkway offset, checked by the caller.
        let onDeck = world.y > 0.01
        guard onDeck || (!CityMap.isRoad(x: world.x, z: world.z)
              && !CityMap.isWater(x: world.x, z: world.z))
        else { return }
        let local = SIMD3<Float>(
            world.x - origin.x, world.y, world.z - origin.z)
        let catalog = CityAssetCatalog.shared
        let lampAsset = catalog.exists("prop-street-lamp-vintage") ? "prop-street-lamp-vintage" : "city-lamp"
        if catalog.exists(lampAsset) {
            upgradeWithUSDZ(
                named: lampAsset,
                into: holder,
                at: local,
                yaw: world.z < 10.5 ? 0 : Float.pi,
                replacing: [])
            return
        }
        let pole = bank.entity(
            mesh: bank.cylinder(height: 5.2, radius: 0.08),
            material: bank.metal,
            at: SIMD3<Float>(local.x, local.y + 2.6, local.z),
            name: "lampPole")
        let head = bank.entity(
            mesh: bank.box(SIMD3<Float>(0.36, 0.16, 0.36)),
            material: bank.lampGlow,
            at: SIMD3<Float>(local.x, local.y + 5.28, local.z),
            name: "StreetLampHeads")
        holder.addChild(pole)
        holder.addChild(head)
        registerDisc(
            holder: holder,
            worldCentre: SIMD2<Float>(world.x, world.z),
            radius: Float(VelvetPackStore.number(
                "collision.poleRadius", 0.32)))
    }

    static func addPalm(
        to holder: Entity,
        origin: SIMD3<Float>,
        world: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        guard contains(origin: origin, x: world.x, z: world.z),
              !CityMap.isRoad(x: world.x, z: world.z) else { return }
        let localX = world.x - origin.x
        let localZ = world.z - origin.z
        let catalog = CityAssetCatalog.shared
        let seed = Int(world.x * 19) ^ Int(world.z * 37)
        let palmAsset = catalog.pick(from: catalog.parkPalms, seed: seed)
            ?? "plant-palm-tree"
        // Avenue palms stand tall: full-crown asset
        // scaled uniformly to 12.6-15.4m, never native
        // small size. Pack number tunes base height.
        let palmTarget = Float(VelvetPackStore.number(
            "venue.palmTargetHeight", 14))
            * (0.90 + Float(abs(seed) % 5) * 0.05)
        if catalog.exists(palmAsset) {
            upgradeWithUSDZ(
                named: palmAsset,
                into: holder,
                at: SIMD3<Float>(localX, 0, localZ),
                yaw: Float(abs(Int(world.x * 7 + world.z * 3)) % 6),
                targetHeight: palmTarget,
                replacing: [])
            return
        }
        // No primitive palm fallback: a bark cylinder
        // with a flat disc crown is a blob. Missing
        // palm asset means no palm at this spot.
    }

    private static func addBench(
        to holder: Entity,
        origin: SIMD3<Float>,
        world: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        guard contains(origin: origin, x: world.x, z: world.z) else { return }
        let local = SIMD3<Float>(world.x - origin.x, 0, world.z - origin.z)
        let catalog = CityAssetCatalog.shared
        // Downloaded park bench (server pack) at
        // uniform scale, then the older bench assets.
        // No bark box fallback.
        if catalog.exists("prop-park-bench") {
            upgradeWithUSDZ(
                named: "prop-park-bench",
                into: holder,
                at: local,
                uniformScale: 0.8481,
                replacing: [])
            return
        }
        let benchAsset = catalog.exists("prop-bench-modern") ? "prop-bench-modern" : "city-bench"
        if catalog.exists(benchAsset) {
            upgradeWithUSDZ(
                named: benchAsset,
                into: holder,
                at: local,
                replacing: [])
            return
        }
        // No bench asset, no bench and no invisible
        // collider where the bark box used to sit.
    }


    // MARK: - Miami dressing (reel techniques)

    /// Ocean Drive / Brickell dressing translated to
    /// cheap RealityKit geometry: pastel Art Deco trim
    /// and eyebrow ledges on both strip frontages,
    /// emissive neon sign boards, striped cafe
    /// awnings, catenary string-light dots across the
    /// beach promenade, wet-look puddle discs with
    /// neon reflection streaks, procedural lifeguard
    /// and beach props when the pack assets are
    /// missing, skyline silhouette towers closing the
    /// far east and west vistas, and palm uplight
    /// discs. Full chunks get everything; shell chunks
    /// keep the far-reading subset (trim bands at
    /// double spacing, neon boards, sparse puddles,
    /// lifeguard towers, skyline). Every solid prop
    /// registers a footprint matching its visible
    /// mesh; flat discs, overhead boards, awnings and
    /// string dots register nothing. All switches and
    /// spacings are pack flags under miami.* with
    /// defaults on, clamped so a pack edit cannot
    /// blow the per-chunk entity count.
    private static func addMiamiDressing(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        full: Bool
    ) {
        guard VelvetPackStore.flag(
            "miami.enabled", true) else { return }
        if VelvetPackStore.flag(
            "miami.decoTrimEnabled", false) {
            addMiamiDecoTrim(to: holder, origin: origin,
                             bank: bank, full: full)
        }
        if VelvetPackStore.flag(
            "miami.neonBoardsEnabled", false) {
            addMiamiNeonBoards(to: holder, origin: origin,
                               bank: bank)
        }
        if full && VelvetPackStore.flag(
            "miami.awningsEnabled", false) {
            addMiamiAwnings(to: holder, origin: origin,
                            bank: bank)
        }
        if full && VelvetPackStore.flag(
            "miami.stringLightsEnabled", false) {
            addMiamiStringLights(to: holder, origin: origin,
                                 bank: bank)
        }
        if VelvetPackStore.flag(
            "miami.puddlesEnabled", true) {
            addMiamiPuddles(to: holder, origin: origin,
                            bank: bank, full: full)
        }
        if VelvetPackStore.flag(
            "miami.beachPropsEnabled", true) {
            addMiamiBeachProps(to: holder, origin: origin,
                               bank: bank, full: full)
        }
        if !Google3DTilesConfig.isHybridActive
            && VelvetPackStore.flag("miami.skylineEnabled", true) {
            addMiamiSkyline(to: holder, origin: origin,
                            bank: bank)
        }
        if full && VelvetPackStore.flag(
            "miami.palmUplightsEnabled", true) {
            addMiamiPalmUplights(to: holder, origin: origin,
                                 bank: bank)
        }
        if full && VelvetPackStore.flag(
            "miami.propsEnabled", true) {
            addMiamiProps(to: holder, origin: origin)
        }
        if full {
            addCurvedStreetLife(to: holder, origin: origin, bank: bank)
        }
    }

    /// True if `(x, z)` is dry, off asphalt, and at least `pad` metres clear
    /// of every real OSM building footprint so street props never clip walls.
    private static func isClearSidewalkPropSpot(
        x: Float, z: Float, pad: Float = 1.2
    ) -> Bool {
        if CityMap.isRoad(x: x, z: z) || CityMap.isWater(x: x, z: z) {
            return false
        }
        for lot in CityMap.lots(near: x, z: z) {
            if x >= lot.minX - pad && x <= lot.maxX + pad
                && z >= lot.minZ - pad && z <= lot.maxZ + pad {
                return false
            }
        }
        return true
    }

    /// Step 4: Clean Miami street-life dressing along curved arteries &
    /// intersections: crisp 3D USDZ palms, glowing Art Deco streetlamps,
    /// benches, planters, and traffic lights with zero clipping.
    private static func addCurvedStreetLife(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let catalog = CityAssetCatalog.shared
        let chunkMinX = origin.x
        let chunkMaxX = origin.x + CityMap.chunkSize
        let chunkMinZ = origin.z
        let chunkMaxZ = origin.z + CityMap.chunkSize
        let chunkRect = CityRect(
            minX: chunkMinX, maxX: chunkMaxX,
            minZ: chunkMinZ, maxZ: chunkMaxZ)

        // 1. Palms, glowing Art Deco streetlamps & benches along curved Miami roads
        for poly in CityMap.roadPolylines {
            guard poly.kind != "causeway"
                && poly.kind != "runway"
                && poly.kind != "expressway" else { continue }
            guard poly.bounds.maxX >= chunkMinX && poly.bounds.minX <= chunkMaxX
                && poly.bounds.maxZ >= chunkMinZ && poly.bounds.minZ <= chunkMaxZ
            else { continue }

            let halfW = poly.halfWidth
            let pts = poly.points
            guard pts.count >= 2 else { continue }

            for segIdx in 0..<(pts.count - 1) {
                let a = pts[segIdx]
                let b = pts[segIdx + 1]
                let dx = b.x - a.x
                let dz = b.y - a.y
                let totalLen = hypot(dx, dz)
                guard totalLen >= 10.0 else { continue }
                let dirX = dx / totalLen
                let dirZ = dz / totalLen
                let rightX = dirZ
                let rightZ = -dirX
                let roadYaw = atan2(dx, dz)

                let spacing: Float = 18.0
                var dist: Float = 6.0
                var slot = 0
                while dist < totalLen - 6.0 {
                    let cx = a.x + dirX * dist
                    let cz = a.y + dirZ * dist
                    if chunkRect.contains(x: cx, z: cz),
                       CityMap.bridgeHeight(x: cx, z: cz) <= 0.01 {
                        for side: Float in [-1, 1] {
                            let sideOff = side * (halfW + 1.55)
                            let px = cx + rightX * sideOff
                            let pz = cz + rightZ * sideOff
                            guard chunkRect.contains(x: px, z: pz),
                                  isClearSidewalkPropSpot(x: px, z: pz, pad: 1.1)
                            else { continue }

                            let lx = px - origin.x
                            let lz = pz - origin.z
                            let phase = (slot + (side > 0 ? 1 : 0)) % 3
                            if phase == 0 {
                                // Crisp 3D USDZ Miami palm + warm uplight ring
                                addPalm(
                                    to: holder, origin: origin,
                                    world: SIMD3<Float>(px, 0, pz),
                                    bank: bank)
                            } else if phase == 1 {
                                // Glowing Art Deco / Boulevard streetlamp
                                let lampName = catalog.exists("prop-street-lamp-vintage")
                                    ? "prop-street-lamp-vintage"
                                    : "city-lamp"
                                let lampYaw = roadYaw + (side > 0 ? -Float.pi * 0.5 : Float.pi * 0.5)
                                if catalog.exists(lampName) {
                                    upgradeWithUSDZ(
                                        named: lampName,
                                        into: holder,
                                        at: SIMD3<Float>(lx, 0.04, lz),
                                        yaw: lampYaw,
                                        replacing: [])
                                } else {
                                    addLamp(
                                        to: holder, origin: origin,
                                        world: SIMD3<Float>(px, 0, pz),
                                        bank: bank)
                                }
                                // No duplicate primitive lamp
                                // head over the USDZ lamp.
                            } else if slot % 2 == 0 {
                                // Sidewalk bench aligned neatly to curb.
                                // No small planter palms on avenues.
                                let propYaw = roadYaw + (side > 0 ? -Float.pi * 0.5 : Float.pi * 0.5)
                                let propName = "prop-bench-modern"
                                if catalog.exists(propName) {
                                    upgradeWithUSDZ(
                                        named: propName,
                                        into: holder,
                                        at: SIMD3<Float>(lx, 0.04, lz),
                                        yaw: propYaw,
                                        replacing: [])
                                }
                            }
                        }
                    }
                    dist += spacing
                    slot += 1
                }
            }
        }

        // 1b. Causeway walkway lamps: Rickenbacker,
        // MacArthur, Venetian, Julia Tuttle. Offset
        // onto the walkway band (road halfWidth +
        // 2.2, inside the 13 m deck capsule), deck
        // height from bridgeHeight, every ~36 m
        // alternating sides. No palms in the bay.
        for poly in CityMap.roadPolylines
        where poly.kind == "causeway" {
            guard poly.bounds.maxX >= chunkMinX
                    && poly.bounds.minX <= chunkMaxX
                    && poly.bounds.maxZ >= chunkMinZ
                    && poly.bounds.minZ <= chunkMaxZ
            else { continue }
            let pts = poly.points
            guard pts.count >= 2 else { continue }
            for segIdx in 0..<(pts.count - 1) {
                let a = pts[segIdx]
                let b = pts[segIdx + 1]
                let dx = b.x - a.x
                let dz = b.y - a.y
                let totalLen = hypot(dx, dz)
                guard totalLen >= 18 else { continue }
                let dirX = dx / totalLen
                let dirZ = dz / totalLen
                var dist: Float = 12
                var slot = 0
                while dist < totalLen - 6 {
                    defer { dist += 36; slot += 1 }
                    let side: Float = slot % 2 == 0 ? 1 : -1
                    let off = side * (poly.halfWidth + 2.2)
                    let px = a.x + dirX * dist + dirZ * off
                    let pz = a.y + dirZ * dist - dirX * off
                    guard chunkRect.contains(x: px, z: pz)
                    else { continue }
                    let deckY = CityMap.bridgeHeight(
                        x: px, z: pz)
                    addLamp(
                        to: holder, origin: origin,
                        world: SIMD3<Float>(
                            px, max(deckY, 0.02), pz),
                        bank: bank)
                }
            }
        }

        // 2. Realistic cycling Miami traffic signals on dry non-boulevard EW x NS intersections
        let blvdZ = CityMap.boulevard.centreZ
        for ew in CityMap.eastWestRoads {
            // Skip flagship boulevard (already covered by addStripDressing)
            if abs(ew.centreZ - blvdZ) < 6.0 { continue }
            guard ew.maxZ >= chunkMinZ - 14 && ew.minZ <= chunkMaxZ + 14 else { continue }
            for ns in CityMap.northSouthRoads {
                guard ns.x >= ew.minX && ns.x <= ew.maxX
                    && ew.centreZ >= ns.minZ && ew.centreZ <= ns.maxZ
                else { continue }
                guard ns.x >= chunkMinX - 18 && ns.x <= chunkMaxX + 18 else { continue }
                guard !CityMap.isWater(x: ns.x, z: ew.centreZ),
                      CityMap.bridgeHeight(x: ns.x, z: ew.centreZ) <= 0.01
                else { continue }

                let corners: [(x: Float, z: Float, yaw: Float, isNS: Bool)] = [
                    (ns.x + ns.halfWidth + 1.35, ew.minZ - 1.35, Float.pi, true),
                    (ns.x - ns.halfWidth - 1.35, ew.maxZ + 1.35, 0, true),
                    (ns.x - ns.halfWidth - 1.35, ew.minZ - 1.35, Float.pi * 0.5, false),
                    (ns.x + ns.halfWidth + 1.35, ew.maxZ + 1.35, -Float.pi * 0.5, false)
                ]
                for c in corners {
                    guard chunkRect.contains(x: c.x, z: c.z),
                          isClearSidewalkPropSpot(x: c.x, z: c.z, pad: 0.8)
                    else { continue }
                    addRealisticTrafficSignal(
                        to: holder,
                        origin: origin,
                        world: SIMD3<Float>(c.x, 0, c.z),
                        yaw: c.yaw,
                        isNorthSouth: c.isNS,
                        bank: bank)
                }
            }
        }
    }

    /// Downloaded CC0 Miami props from the server
    /// pack (prop-miami-* USDZ). Placement only;
    /// missing pack assets simply do not appear.
    /// Colliders come from registerCollider by name,
    /// matched to the visible prop.
    private static func addMiamiProps(
        to holder: Entity,
        origin: SIMD3<Float>
    ) {
        func place(_ name: String, _ x: Float,
                   _ z: Float, _ yaw: Float = 0) {
            guard contains(origin: origin, x: x, z: z)
            else { return }
            upgradeWithUSDZ(
                named: name, into: holder,
                at: SIMD3<Float>(x - origin.x, 0,
                                 z - origin.z),
                yaw: yaw, replacing: [])
        }
        // Eastern South Beach: umbrellas, surfboards, lifeguard chairs along golden sand
        if origin.x + CityMap.chunkSize > 2100 && origin.x < 2255 {
            var z = max(origin.z + 10, -960)
            let maxZ = min(origin.z + CityMap.chunkSize, 840)
            while z < maxZ {
                place("prop-miami-beach-umbrella", 2188, z, z * 0.37)
                place("prop-miami-surfboard", 2174, z + 10, 0.4)
                if Int(abs(z)) % 96 < 40 {
                    place("prop-miami-lifeguard-chair", 2206, z, -Float.pi * 0.5)
                }
                place("prop-miami-palm-tree", 2116, z + 16, z)
                z += 44
            }
        }
        // Downtown Biscayne Blvd sidewalks: benches, cafe tables, and lamps clear of cross streets
        for x in miamiLattice(spacing: 44, offset: 4)
        where !isNearCrossStreet(x, margin: 12) {
            place("prop-miami-bench", x, -6.4, 0)
            place("prop-miami-cafe-table-chair",
                  x + 22, -7.2, Float.pi / 2)
            place("prop-miami-street-lamp", x + 33, 28.2,
                  Float.pi)
        }
    }

    /// Strip frontages shared by trim, boards and
    /// awnings: plane z, facing toward the boulevard,
    /// and the x span kept clear (club forecourt
    /// north, park opening south), matching the
    /// storefront pass in addStripDressing.
    private static var miamiFrontages:
        [(z: Float, facing: Float,
          skipMin: Float, skipMax: Float)] {
        [(z: -9.6, facing: 1, skipMin: -20, skipMax: 14),
         (z: 31.6, facing: -1, skipMin: -54, skipMax: 240)]
    }

    /// Mainland Downtown boulevard lattice; callers
    /// filter with contains() so chunks seam cleanly.
    private static func miamiLattice(
        spacing: Float, offset: Float
    ) -> [Float] {
        var xs: [Float] = []
        var x: Float = -240 + offset
        while x <= 50 {
            xs.append(x)
            x += spacing
        }
        return xs
    }

    /// Pastel tint derived from the bank pastel
    /// facade. The bank has one pastel field, so the
    /// Ocean Drive palette (coral, mint, lemon, aqua,
    /// lilac, peach) is a tinted copy, no new bank
    /// material and no texture load.
    private static func miamiPastel(
        _ bank: CityMeshBank, _ index: Int
    ) -> PhysicallyBasedMaterial {
        let palette: [UIColor] = [
            UIColor(red: 0.98, green: 0.62, blue: 0.66, alpha: 1),
            UIColor(red: 0.62, green: 0.90, blue: 0.78, alpha: 1),
            UIColor(red: 0.98, green: 0.88, blue: 0.55, alpha: 1),
            UIColor(red: 0.55, green: 0.85, blue: 0.92, alpha: 1),
            UIColor(red: 0.78, green: 0.70, blue: 0.95, alpha: 1),
            UIColor(red: 0.99, green: 0.76, blue: 0.58, alpha: 1)
        ]
        var material = bank.facadePastel
        material.baseColor = .init(
            tint: palette[abs(index) % palette.count])
        material.roughness = .init(floatLiteral: 0.55)
        return material
    }

    /// Bank emissive material at a softer intensity,
    /// for reflection streaks and uplight discs that
    /// should glow without reading as solid neon.
    private static func miamiGlow(
        _ base: PhysicallyBasedMaterial, _ intensity: Float
    ) -> PhysicallyBasedMaterial {
        var material = base
        material.emissiveIntensity = intensity
        return material
    }

    /// Stepped deco fins grounded on the storefront
    /// plane, joined by an eyebrow ledge over the
    /// shopfront and an upper trim band. The fin is
    /// the only solid part and registers its own
    /// footprint; bands hang on the fin line.
    private static func addMiamiDecoTrim(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        full: Bool
    ) {
        let base = min(24, max(10, Float(
            VelvetPackStore.number(
                "miami.trimSpacing", 16))))
        let spacing = full ? base : base * 2
        for frontage in miamiFrontages {
            for cx in miamiLattice(
                spacing: spacing, offset: spacing * 0.5) {
                guard contains(origin: origin,
                               x: cx, z: frontage.z),
                      !(cx > frontage.skipMin
                        && cx < frontage.skipMax),
                      !isNearCrossStreet(cx, margin: 9)
                else { continue }
                let index = Int((cx + 256) / spacing)
                let localX = cx - origin.x
                let localZ = frontage.z - origin.z
                // Eyebrow ledge: deep thin slab shading
                // the storefront glass below it.
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(
                        spacing - 0.4, 0.22, 0.85)),
                    material: miamiPastel(bank, index),
                    at: SIMD3<Float>(
                        localX, 4.15,
                        localZ + frontage.facing * 0.18),
                    name: "miamiEyebrowLedge"))
                // Upper trim band in the next pastel.
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(
                        spacing - 0.4, 0.34, 0.42)),
                    material: miamiPastel(bank, index + 2),
                    at: SIMD3<Float>(localX, 6.75, localZ),
                    name: "miamiTrimBand"))
                guard full else { continue }
                let finX = cx - spacing * 0.5
                guard contains(origin: origin,
                               x: finX, z: frontage.z),
                      !isNearCrossStreet(finX, margin: 8.5)
                else { continue }
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(
                        0.55, 7.0, 0.55)),
                    material: miamiPastel(bank, index + 1),
                    at: SIMD3<Float>(
                        finX - origin.x, 3.5, localZ),
                    name: "miamiDecoFin"))
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(
                        0.85, 0.28, 0.85)),
                    material: bank.lanePaint,
                    at: SIMD3<Float>(
                        finX - origin.x, 7.12, localZ),
                    name: "miamiDecoFinCap"))
                registerBox(
                    holder: holder,
                    worldCentre: SIMD2<Float>(
                        finX, frontage.z),
                    width: 0.6, depth: 0.6)
            }
        }
    }

    /// Emissive neon sign boards on the trim line:
    /// dark backing, inset neon face cycling the bank
    /// neon materials, and a perpendicular blade fin
    /// so the sign reads down the strip. Overhead,
    /// so no collider.
    private static func addMiamiNeonBoards(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let spacing = min(48, max(16, Float(
            VelvetPackStore.number(
                "miami.neonBoardSpacing", 32))))
        let neonCycle = [bank.neonPink, bank.neonCyan,
                         bank.neonGold, bank.neonPurple]
        for frontage in miamiFrontages {
            for cx in miamiLattice(
                spacing: spacing, offset: 0) {
                guard contains(origin: origin,
                               x: cx, z: frontage.z),
                      !(cx > frontage.skipMin
                        && cx < frontage.skipMax),
                      !isNearCrossStreet(cx, margin: 10)
                else { continue }
                let index = Int((cx + 256) / spacing)
                let neon = neonCycle[
                    abs(index) % neonCycle.count]
                let localX = cx - origin.x
                let localZ = frontage.z - origin.z
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(
                        4.6, 1.05, 0.16)),
                    material: bank.storefront,
                    at: SIMD3<Float>(
                        localX, 5.35,
                        localZ + frontage.facing * 0.30),
                    name: "miamiNeonBoardBacking"))
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(
                        4.25, 0.72, 0.10)),
                    material: neon,
                    at: SIMD3<Float>(
                        localX, 5.35,
                        localZ + frontage.facing * 0.42),
                    name: "miamiNeonBoard"))
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(
                        0.14, 1.5, 0.9)),
                    material: neon,
                    at: SIMD3<Float>(
                        localX - 2.45, 5.35,
                        localZ + frontage.facing * 0.55),
                    name: "miamiNeonBlade"))
            }
        }
    }

    /// Striped cafe awnings sloping down toward the
    /// street over every other trim cell. Four stripe
    /// slabs alternating pastel and white; the inner
    /// edge meets the storefront neon strip, the
    /// outer edge shades the pavement. Overhead, so
    /// no collider.
    private static func addMiamiAwnings(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let spacing = min(24, max(10, Float(
            VelvetPackStore.number(
                "miami.trimSpacing", 16))))
        let stripeCount = min(6, max(2, Int(
            VelvetPackStore.number(
                "miami.awningStripes", 4))))
        let width: Float = 7.0
        let stripeW = width / Float(stripeCount)
        for frontage in miamiFrontages {
            for cx in miamiLattice(
                spacing: spacing, offset: spacing * 0.5) {
                let index = Int((cx + 256) / spacing)
                guard index % 2 == 0,
                      contains(origin: origin,
                               x: cx, z: frontage.z),
                      !(cx > frontage.skipMin
                        && cx < frontage.skipMax),
                      !isNearCrossStreet(cx, margin: 9)
                else { continue }
                for stripe in 0..<stripeCount {
                    let sx = cx - width * 0.5
                        + stripeW * (Float(stripe) + 0.5)
                    let slab = bank.entity(
                        mesh: bank.box(SIMD3<Float>(
                            stripeW - 0.03, 0.08, 1.9)),
                        material: stripe % 2 == 0
                            ? miamiPastel(bank, index)
                            : bank.lanePaint,
                        at: SIMD3<Float>(
                            sx - origin.x, 3.18,
                            frontage.z - origin.z
                                + frontage.facing * 0.95),
                        name: "miamiAwningStripe")
                    slab.orientation = simd_quatf(
                        angle: frontage.facing * 0.42,
                        axis: SIMD3<Float>(1, 0, 0))
                    holder.addChild(slab)
                }
            }
        }
    }

    /// String-light catenaries across the beach
    /// promenade: two slim poles per span and warm
    /// dots sagging on a parabola between them, the
    /// dusk bokeh row from the reels. Poles register
    /// their footprint; dots hang overhead.
    private static func addMiamiStringLights(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let spacing = min(32, max(12, Float(
            VelvetPackStore.number(
                "miami.stringLightSpacing", 20))))
        let dotCount = min(9, max(3, Int(
            VelvetPackStore.number(
                "miami.stringLightDots", 5))))
        let sag = min(1.2, max(0.2, Float(
            VelvetPackStore.number(
                "miami.stringLightSag", 0.55))))
        let dotMaterial = miamiGlow(
            bank.lampGlow,
            Float(VelvetPackStore.number(
                "miami.stringLightGlow", 1.6)))
        let northZ: Float = 164.3
        let southZ: Float = 167.7
        let topY: Float = 3.35
        for cx in miamiLattice(
            spacing: spacing, offset: spacing * 0.5) {
            guard contains(origin: origin, x: cx, z: 166),
                  !isNearCrossStreet(cx, margin: 10)
            else { continue }
            for poleZ in [northZ, southZ] {
                holder.addChild(bank.entity(
                    mesh: bank.cylinder(
                        height: topY, radius: 0.06),
                    material: bank.metal,
                    at: SIMD3<Float>(
                        cx - origin.x, topY * 0.5,
                        poleZ - origin.z),
                    name: "miamiStringPole"))
                registerDisc(
                    holder: holder,
                    worldCentre: SIMD2<Float>(cx, poleZ),
                    radius: 0.18)
            }
            for dot in 0..<dotCount {
                let t = (Float(dot) + 0.5)
                    / Float(dotCount)
                let z = northZ + (southZ - northZ) * t
                let y = topY - sag * 4 * t * (1 - t)
                holder.addChild(bank.entity(
                    mesh: bank.cylinder(
                        height: 0.09, radius: 0.075),
                    material: dotMaterial,
                    at: SIMD3<Float>(
                        cx - origin.x, y, z - origin.z),
                    name: "miamiStringDot"))
            }
        }
    }

    /// Wet-street puddles in the curb lanes: flat
    /// low-roughness discs derived from the bank
    /// glass material (the bank has no puddle field),
    /// with a soft neon reflection streak running
    /// from each disc toward its frontage in full
    /// chunks. Flat, so no collider.
    private static func addMiamiPuddles(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        full: Bool
    ) {
        let base = min(40, max(12, Float(
            VelvetPackStore.number(
                "miami.puddleSpacing", 24))))
        let spacing = full ? base : base * 2
        let radius = min(2.4, max(0.6, Float(
            VelvetPackStore.number(
                "miami.puddleRadius", 1.35))))
        var puddle = bank.facadeGlass
        puddle.baseColor = .init(tint: UIColor(
            red: 0.10, green: 0.16, blue: 0.24, alpha: 1))
        puddle.roughness = .init(floatLiteral: Float(
            VelvetPackStore.number(
                "miami.puddleRoughness", 0.05)))
        puddle.metallic = .init(floatLiteral: 0.35)
        puddle.emissiveColor = .init(color: UIColor(
            red: 0.10, green: 0.55, blue: 0.85, alpha: 1))
        puddle.emissiveIntensity = Float(
            VelvetPackStore.number(
                "miami.puddleGlow", 0.18))
        let neonCycle = [bank.neonPink, bank.neonCyan,
                         bank.neonGold, bank.neonPurple]
        // Curb-lane rows with their streak centre z,
        // pulled toward the matching frontage.
        let rows: [(z: Float, streakZ: Float)] = [
            (z: 5.9, streakZ: 4.6),
            (z: 15.1, streakZ: 16.4)
        ]
        for row in rows {
            for cx in miamiLattice(
                spacing: spacing, offset: spacing * 0.25) {
                guard contains(origin: origin,
                               x: cx, z: row.z),
                      !isNearCrossStreet(cx, margin: 12)
                else { continue }
                let index = Int((cx + 256) / spacing)
                let r = radius
                    * (index % 2 == 0 ? 1.0 : 0.75)
                holder.addChild(bank.entity(
                    mesh: bank.cylinder(
                        height: 0.025, radius: r),
                    material: puddle,
                    at: SIMD3<Float>(
                        cx - origin.x, 0.045,
                        row.z - origin.z),
                    name: "miamiPuddle"))
                guard full else { continue }
                let streak = miamiGlow(
                    neonCycle[abs(index)
                        % neonCycle.count],
                    Float(VelvetPackStore.number(
                        "miami.puddleStreakGlow", 0.35)))
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(
                        0.55, 0.014, 2.4)),
                    material: streak,
                    at: SIMD3<Float>(
                        cx - origin.x, 0.05,
                        row.streakZ - origin.z),
                    name: "miamiPuddleStreak"))
            }
        }
    }

    /// Procedural beach props for when the pack
    /// assets are absent: pastel lifeguard towers at
    /// the authored spots (both LODs, they read as
    /// silhouettes), umbrella and towel sets, and a
    /// surfboard rack on the promenade (full only).
    /// When the USDZ exists, addBeachfront already
    /// places it and this pass adds nothing there.
    /// Beach dressing from downloaded assets only.
    /// The primitive lifeguard hut, umbrella canopy,
    /// towel and surfboard rack builds are deleted:
    /// missing asset means open sand, not blobs.
    private static func addMiamiBeachProps(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        full: Bool
    ) {
        let catalog = CityAssetCatalog.shared
        func place(_ name: String, _ wx: Float, _ wz: Float,
                   yaw: Float = 0) {
            guard catalog.exists(name),
                  contains(origin: origin, x: wx, z: wz)
            else { return }
            upgradeWithUSDZ(
                named: name, into: holder,
                at: SIMD3<Float>(wx - origin.x, 0, wz - origin.z),
                yaw: yaw, replacing: [])
        }
        for (wx, wz) in [(-36, 174), (78, 174)] as [(Float, Float)] {
            place("beach-lifeguard-tower", wx, wz)
            place("prop-miami-lifeguard-chair", wx + 4, wz,
                  yaw: -Float.pi * 0.5)
        }
        guard full else { return }
        let spacing = min(40, max(16, Float(
            VelvetPackStore.number(
                "miami.beachPropSpacing", 24))))
        for cx in miamiLattice(spacing: spacing, offset: 0) {
            guard contains(origin: origin, x: cx, z: 176.5),
                  !isNearCrossStreet(cx, margin: 11),
                  abs(cx + 36) > 8, abs(cx - 78) > 8,
                  abs(cx) > 10, abs(cx - 58) > 8
            else { continue }
            place("beach-umbrella-set", cx, 176.5)
            place("prop-miami-beach-umbrella", cx + 3, 176.5,
                  yaw: cx * 0.37)
        }
        for cx in miamiLattice(spacing: 40, offset: 20) {
            guard contains(origin: origin, x: cx, z: 167.2),
                  !isNearCrossStreet(cx, margin: 11)
            else { continue }
            place("prop-miami-surfboard", cx, 167.2, yaw: 0.4)
            place("prop-miami-surfboard", cx + 1.2, 167.2, yaw: -0.3)
        }
        _ = bank
    }

    /// Skyline silhouette towers just inside the far
    /// east and west edges, flanking the boulevard
    /// vista and clear of the ferris wheel, so the
    /// strip ends in a Brickell wall instead of open
    /// ground. Glass body, two lit window bands and
    /// a crown slab; footprint registered to match.
    private static func addMiamiSkyline(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        // Real-Miami Brickell, Downtown, and South Beach far-horizon towers
        // are built persistently by CityChunkStreamer.makeSkyline() from
        // CityMap.skylineTowers so they never block Bayfront Park or seawalls.
        _ = (holder, origin, bank)
    }

    /// Warm uplight discs at palm bases on the strip
    /// rows and the beach promenade, following the
    /// same lattices addFurniture and addBeachfront
    /// plant on. Flat discs, no collider; the palm
    /// itself already registered its trunk.
    private static func addMiamiPalmUplights(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let discMaterial = miamiGlow(
            bank.lampGlow,
            Float(VelvetPackStore.number(
                "miami.palmUplightGlow", 0.9)))
        let radius = min(1.6, max(0.4, Float(
            VelvetPackStore.number(
                "miami.palmUplightRadius", 0.85))))
        func disc(_ wx: Float, _ wz: Float) {
            guard contains(origin: origin, x: wx, z: wz)
            else { return }
            holder.addChild(bank.entity(
                mesh: bank.cylinder(
                    height: 0.03, radius: radius),
                material: discMaterial,
                at: SIMD3<Float>(
                    wx - origin.x, 0.055, wz - origin.z),
                name: "miamiPalmUplight"))
        }
        // Strip rows: mirror the furniture lattice and
        // its every-other-column lamp rhythm.
        let step = max(1, Float(VelvetPackStore.number(
            "venue.furnitureSpacing", 11))
            / max(Float(VelvetPackStore.number(
                "district.street.propDensity", 1)), 0.05))
        var x = origin.x + 6
        while x < origin.x + CityMap.chunkSize {
            if !isNearCrossStreet(x, margin: 11.2),
               abs(x) > 13,
               abs(Int(x)) % 22 < 11 {
                disc(x + 3, 2.8)
                disc(x + 4, 18.8)
            }
            x += step
        }
        // Beach promenade palms.
        var bx = origin.x + 12
        while bx < origin.x + CityMap.chunkSize {
            if !isNearCrossStreet(bx, margin: 11) {
                disc(bx, 166)
            }
            bx += 18
        }
    }

    // MARK: - Placed-asset collision

    /// Registers the footprint of one placed asset so
    /// nobody walks through it. World position is the
    /// chunk holder origin plus the local placement.
    /// Size comes from the fit footprint when the
    /// caller gave one (buildings), else from the
    /// asset category. Pack numbers tune each radius.
    static func registerCollider(
        assetName: String,
        holder: Entity,
        local: SIMD3<Float>,
        yaw: Float,
        fitFootprint: SIMD2<Float>?
    ) {
        let worldX = holder.position.x + local.x
        let worldZ = holder.position.z + local.z
        let name = assetName.lowercased()
        func num(_ key: String, _ def: Double) -> Float {
            Float(VelvetPackStore.number(key, def))
        }
        func disc(_ radius: Float) -> Collider {
            .circle(x: worldX, z: worldZ, radius: radius)
        }
        func box(_ width: Float, _ depth: Float) -> Collider {
            // Rotate the footprint by yaw in 90 degree
            // steps; diagonal yaws use the bounding
            // square so corners never leak.
            let quarter = abs(sin(yaw)) > 0.85
            let diagonal = !quarter && abs(sin(yaw)) > 0.35
            let w = diagonal ? max(width, depth)
                : (quarter ? depth : width)
            let d = diagonal ? max(width, depth)
                : (quarter ? width : depth)
            return .box(minX: worldX - w * 0.5,
                        maxX: worldX + w * 0.5,
                        minZ: worldZ - d * 0.5,
                        maxZ: worldZ + d * 0.5)
        }
        // Flat or overhead dressing never blocks.
        let flat = ["flowerbed", "carpet", "walkway",
                    "bridge", "mural", "banner-pole"]
        if flat.contains(where: { name.contains($0) }) {
            return
        }
        let collider: Collider
        if name.contains("ferris") {
            // Base legs only. The fit box is the wheel
            // diameter; using it blocks open ground
            // 16 m out from the visible structure.
            collider = box(num("collision.ferrisWidth", 12),
                           num("collision.ferrisDepth", 8))
        } else if let fit = fitFootprint {
            collider = box(fit.x, fit.y)
        } else if name.contains("tree")
                    || name.contains("palm")
                    || name.contains("banyan")
                    || name.contains("jacaranda") {
            collider = disc(num("collision.treeRadius", 0.55))
        } else if name.contains("traffic-cone") {
            collider = disc(num("collision.coneRadius", 0.22))
        } else if name.contains("lamp")
                    || name.contains("traffic-light")
                    || name.contains("traffic-signal")
                    || name.contains("signpost")
                    || name.contains("hydrant")
                    || name.contains("pilings") {
            collider = disc(num("collision.poleRadius", 0.32))
        } else if name.contains("fountain") {
            collider = disc(num("collision.fountainRadius", 3.2))
        } else if name.contains("gazebo")
                    || name.contains("pergola")
                    || name.contains("bandstand") {
            collider = disc(num("collision.gazeboRadius", 3.0))
        } else if name.contains("statue") {
            collider = disc(num("collision.statueRadius", 1.1))
        } else if name.contains("pond") {
            collider = disc(num("collision.pondRadius", 3.4))
        } else if name.contains("bench") {
            collider = box(num("collision.benchWidth", 1.9),
                           num("collision.benchDepth", 0.65))
        } else if name.contains("bus-stop")
                    || name.contains("shelter") {
            collider = box(num("collision.busStopWidth", 4.2),
                           num("collision.busStopDepth", 1.7))
        } else if name.contains("planter") {
            collider = box(num("collision.planterWidth", 1.0),
                           num("collision.planterDepth", 1.0))
        } else if name.contains("hedge")
                    || name.contains("bush") {
            collider = box(num("collision.hedgeWidth", 3.0),
                           num("collision.hedgeDepth", 0.8))
        } else if name.contains("umbrella")
                    || name.contains("cafe-table")
                    || name.contains("table") {
            collider = disc(num("collision.tableRadius", 0.85))
        } else if name.contains("food-truck")
                    || name.contains("valet") {
            collider = box(num("collision.truckWidth", 6.5),
                           num("collision.truckDepth", 2.6))
        } else if name.contains("billboard") {
            collider = disc(num("collision.billboardRadius", 0.5))
        } else if name.contains("building")
                    || name.contains("landmark-")
                    || name.contains("shop-")
                    || name.contains("stadium")
                    || name.contains("arena")
                    || name.contains("villa-")
                    || name.contains("skyscraper") {
            collider = box(num("collision.buildingWidth", 14),
                           num("collision.buildingDepth", 14))
        } else if name.contains("seawall")
                    || name.contains("rail")
                    || name.contains("ropes") {
            collider = box(num("collision.railWidth", 4.0),
                           num("collision.railDepth", 0.5))
        } else if name.hasPrefix("prop-")
                    || name.hasPrefix("city-")
                    || name.hasPrefix("park-")
                    || name.hasPrefix("beach-")
                    || name.hasPrefix("harbor-")
                    || name.hasPrefix("transit-") {
            collider = disc(num("collision.propRadius", 0.6))
        } else {
            return
        }
        CityColliderRegistry.register(
            owner: holder.name, collider)
    }

    /// Procedural fallback footprint (no USDZ): same
    /// registry, explicit size.
    static func registerBox(
        holder: Entity,
        worldCentre: SIMD2<Float>,
        width: Float,
        depth: Float
    ) {
        CityColliderRegistry.register(
            owner: holder.name,
            .box(minX: worldCentre.x - width * 0.5,
                 maxX: worldCentre.x + width * 0.5,
                 minZ: worldCentre.y - depth * 0.5,
                 maxZ: worldCentre.y + depth * 0.5))
    }

    static func registerDisc(
        holder: Entity,
        worldCentre: SIMD2<Float>,
        radius: Float
    ) {
        CityColliderRegistry.register(
            owner: holder.name,
            .circle(x: worldCentre.x, z: worldCentre.y,
                    radius: radius))
    }

    private static func upgradeWithUSDZ(
        named assetName: String,
        into holder: Entity,
        at local: SIMD3<Float>,
        yaw: Float = 0,
        fitFootprint: SIMD2<Float>? = nil,
        heightBoost: Float = 1.0,
        targetHeight: Float? = nil,
        uniformScale: Float = 1.0,
        skipCollider: Bool = false,
        replacing fallbacks: [Entity]
    ) {
        guard CityAssetCatalog.shared.exists(assetName) else {
            return
        }
        // Category footprints register now. Fit-box
        // assets (buildings, ferris) register from
        // their actual loaded bounds below: the slot
        // box is wider than most buildings, and the
        // margin blocked open pavement invisibly.
        if fitFootprint == nil && !skipCollider {
            registerCollider(assetName: assetName,
                             holder: holder, local: local,
                             yaw: yaw, fitFootprint: nil)
        }
        Task { @MainActor in
            guard holder.parent != nil,
                  let clone = await AssetLoader.loadRigidClone(named: assetName),
                  holder.parent != nil else { return }
            var placed = local
            if let limit = fitFootprint {
                let b = clone.visualBounds(relativeTo: nil)
                let ex = b.extents.x
                let ez = b.extents.z
                if ex.isFinite && ez.isFinite && ex > 0.05 && ez > 0.05 {
                    let sXZ: Float = (ex > limit.x || ez > limit.y)
                        ? max(Float(VelvetPackStore.number("venue.fitMinScale", 0.35)), min(1.0, min(limit.x / ex, limit.y / ez)))
                        : 1.0
                    // Uniform fit only. heightBoost
                    // used to stretch Y alone (molded
                    // buildings); height variety comes
                    // from the asset pool, never from a
                    // non-uniform scale.
                    _ = heightBoost
                    clone.scale = clone.scale
                        * SIMD3<Float>(repeating: sXZ)
                    if b.min.y.isFinite && abs(b.min.y) > 0.02 {
                        placed.y -= b.min.y * sXZ
                    }
                }
            } else if let targetHeight {
                let b = clone.visualBounds(relativeTo: nil)
                let nativeHeight = b.max.y - b.min.y
                if nativeHeight.isFinite && nativeHeight > 0.05 {
                    let uniform = targetHeight / nativeHeight
                    clone.scale = clone.scale
                        * SIMD3<Float>(uniform, uniform, uniform)
                    placed.y -= b.min.y * uniform
                }
            } else if uniformScale != 1.0 {
                // One factor on every axis: native
                // Mint models reach full size with
                // authored proportions intact.
                let b = clone.visualBounds(relativeTo: nil)
                clone.scale = clone.scale
                    * SIMD3<Float>(repeating: uniformScale)
                if b.min.y.isFinite && abs(b.min.y) > 0.02 {
                    placed.y -= b.min.y * uniformScale
                }
            } else if heightBoost != 1.0 {
                let b = clone.visualBounds(relativeTo: nil)
                clone.scale = clone.scale
                    * SIMD3<Float>(repeating: heightBoost)
                if b.min.y.isFinite && abs(b.min.y) > 0.02 {
                    placed.y -= b.min.y * heightBoost
                }
            }
            clone.name = assetName
            clone.position = placed
            clone.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
            holder.addChild(clone)
            ServerSceneDSL.applyOverrides(
                to: clone, venue: "street")
            if fitFootprint != nil {
                if assetName.lowercased().contains("ferris") {
                    registerCollider(
                        assetName: assetName, holder: holder,
                        local: local, yaw: yaw,
                        fitFootprint: fitFootprint)
                } else {
                    let b = clone.visualBounds(
                        relativeTo: holder)
                    if b.extents.x.isFinite
                        && b.extents.z.isFinite
                        && b.extents.x > 0.05
                        && b.extents.z > 0.05 {
                        registerBox(
                            holder: holder,
                            worldCentre: SIMD2<Float>(
                                holder.position.x + b.center.x,
                                holder.position.z + b.center.z),
                            width: b.extents.x,
                            depth: b.extents.z)
                    }
                }
            }
            for item in fallbacks {
                item.removeFromParent()
            }
        }
    }

    private static func contains(
        origin: SIMD3<Float>, x: Float, z: Float
    ) -> Bool {
        x >= origin.x && x < origin.x + CityMap.chunkSize
            && z >= origin.z && z < origin.z + CityMap.chunkSize
    }
}
