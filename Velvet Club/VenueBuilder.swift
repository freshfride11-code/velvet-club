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
        addGround(to: holder, origin: origin, bank: bank, detailed: full)
        addLots(to: holder, origin: origin, bank: bank, full: full)
        addCanalMarina(to: holder, origin: origin, bank: bank, full: full)
        if full {
            addFurniture(to: holder, origin: origin, bank: bank)
            addVenues(to: holder, origin: origin, bank: bank)
            addPark(to: holder, origin: origin, bank: bank)
            addDiningCourt(to: holder, origin: origin, bank: bank)
            addArena(to: holder, origin: origin, bank: bank)
            addEntertainmentVenues(to: holder, origin: origin, bank: bank)
            addAirport(to: holder, origin: origin, bank: bank)
            addClubForecourt(to: holder, origin: origin, bank: bank)
            addBeachfront(to: holder, origin: origin, bank: bank)
            addSignposts(to: holder, origin: origin, bank: bank)
        } else {
            addAirport(to: holder, origin: origin, bank: bank)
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

        // 1. Base terrain tiles (turquoise ocean/canal, warm Miami sand, vibrant emerald park turf, bright limestone urban base)
        let tile: Float = 8
        var z: Float = 0
        while z < CityMap.chunkSize {
            var x: Float = 0
            while x < CityMap.chunkSize {
                let wx = origin.x + x + tile * 0.5
                let wz = origin.z + z + tile * 0.5
                let local = SIMD3<Float>(x + tile * 0.5, 0, z + tile * 0.5)
                if CityMap.isOcean(x: wx, z: wz) || CityMap.isCanal(x: wx, z: wz) {
                    holder.addChild(bank.entity(
                        mesh: bank.plane(width: tile, depth: tile),
                        material: bank.water,
                        at: SIMD3<Float>(local.x, 0.008, local.z),
                        name: "waterTile"))
                } else if CityMap.isBeach(x: wx, z: wz) {
                    holder.addChild(bank.entity(
                        mesh: bank.plane(width: tile, depth: tile),
                        material: bank.sand,
                        at: SIMD3<Float>(local.x, 0.010, local.z),
                        name: "sandTile"))
                } else if CityMap.isPark(x: wx, z: wz) {
                    holder.addChild(bank.entity(
                        mesh: bank.plane(width: tile, depth: tile),
                        material: bank.grass,
                        at: SIMD3<Float>(local.x, 0.012, local.z),
                        name: "parkTile"))
                } else {
                    holder.addChild(bank.entity(
                        mesh: bank.plane(width: tile, depth: tile),
                        material: bank.sidewalk,
                        at: SIMD3<Float>(local.x, 0.006, local.z),
                        name: "urbanBaseTile"))
                }
                x += tile
            }
            z += tile
        }

        // 1b. Exact shimmering turquoise Biscayne Canal water strip (z = 86..120, crisp seawall edges)
        let canal = CityMap.canal
        let cx1 = max(chunkMinX, canal.minX)
        let cx2 = min(chunkMaxX, canal.maxX)
        let cz1 = max(chunkMinZ, canal.minZ)
        let cz2 = min(chunkMaxZ, canal.maxZ)
        if cx2 - cx1 > 0.2 && cz2 - cz1 > 0.2 {
            var wx = cx1
            while wx < cx2 {
                let nwx = min(cx2, wx + 16.0)
                var wz = cz1
                while wz < cz2 {
                    let nwz = min(cz2, wz + 16.0)
                    holder.addChild(bank.entity(
                        mesh: bank.plane(width: nwx - wx, depth: nwz - wz),
                        material: bank.water,
                        at: SIMD3<Float>((wx + nwx) * 0.5 - origin.x, 0.014, (wz + nwz) * 0.5 - origin.z),
                        name: "biscayneCanalWater"))
                    wz = nwz
                }
                wx = nwx
            }
        }

        // 2. Exact North-South cross-street asphalt avenues + causeway bridges over Biscayne Canal
        let nsMinZ: Float = -172
        let nsMaxZ: Float = 164
        let nsHalf = CityMap.northSouthHalfWidth
        for centre in CityMap.northSouthCentres {
            let rx1 = max(chunkMinX, centre - nsHalf)
            let rx2 = min(chunkMaxX, centre + nsHalf)
            let rz1 = max(chunkMinZ, nsMinZ)
            let rz2 = min(chunkMaxZ, nsMaxZ)
            guard rx2 - rx1 > 0.2, rz2 - rz1 > 0.2 else { continue }
            var segZ = rz1
            while segZ < rz2 {
                let nextZ = min(rz2, segZ + 8.0)
                let segDepth = nextZ - segZ
                let segWidth = rx2 - rx1
                let lx = (rx1 + rx2) * 0.5 - origin.x
                let lz = (segZ + nextZ) * 0.5 - origin.z
                let midZ = (segZ + nextZ) * 0.5
                let onBridge = midZ >= canal.minZ - 0.5 && midZ <= canal.maxZ + 0.5
                let deckY: Float = onBridge ? 0.032 : 0.016
                holder.addChild(bank.entity(
                    mesh: bank.plane(width: segWidth, depth: segDepth),
                    material: bank.asphalt,
                    at: SIMD3<Float>(lx, deckY, lz),
                    name: onBridge ? "canalBridgeDeck" : "nsAsphalt"))
                // Elevated white limestone sidewalks + parapets on canal bridges
                if onBridge && segDepth > 0.25 {
                    for side: Float in [-1, 1] {
                        let walkX = centre + side * (nsHalf + 1.7)
                        if walkX >= chunkMinX && walkX < chunkMaxX {
                            holder.addChild(bank.entity(
                                mesh: bank.box(SIMD3<Float>(3.4, 0.10, segDepth)),
                                material: bank.sidewalk,
                                at: SIMD3<Float>(walkX - origin.x, 0.05, lz),
                                name: "bridgeWalkway"))
                        }
                        let railX = centre + side * (nsHalf + 3.25)
                        if railX >= chunkMinX && railX < chunkMaxX {
                            holder.addChild(bank.entity(
                                mesh: bank.box(SIMD3<Float>(0.32, 0.88, segDepth)),
                                material: bank.curb,
                                at: SIMD3<Float>(railX - origin.x, 0.44, lz),
                                name: "bridgeParapet"))
                        }
                    }
                }
                if detailed && segDepth > 0.25 {
                    let inEW = CityMap.eastWestRoads.contains {
                        midZ >= $0.minZ - 0.5 && midZ <= $0.maxZ + 0.5
                    }
                    if !inEW && centre >= rx1 + 0.5 && centre <= rx2 - 0.5 {
                        for dx: Float in [-0.14, 0.14] {
                            holder.addChild(bank.entity(
                                mesh: bank.box(SIMD3<Float>(0.10, 0.014, segDepth - 0.1)),
                                material: bank.yellowPaint,
                                at: SIMD3<Float>(centre + dx - origin.x, deckY + 0.008, lz),
                                name: "nsCenterLine"))
                        }
                    }
                }
                segZ = nextZ
            }
        }

        // 3. Exact East-West asphalt avenues (y = 0.018 — flush with curbs!)
        for road in CityMap.eastWestRoads {
            let rx1 = max(chunkMinX, road.minX)
            let rx2 = min(chunkMaxX, road.maxX)
            let rz1 = max(chunkMinZ, road.minZ)
            let rz2 = min(chunkMaxZ, road.maxZ)
            guard rx2 - rx1 > 0.2, rz2 - rz1 > 0.2 else { continue }
            let segDepth = rz2 - rz1
            let lz = (rz1 + rz2) * 0.5 - origin.z
            var segX = rx1
            while segX < rx2 {
                let nextX = min(rx2, segX + 8.0)
                let segWidth = nextX - segX
                let lx = (segX + nextX) * 0.5 - origin.x
                holder.addChild(bank.entity(
                    mesh: bank.plane(width: segWidth, depth: segDepth),
                    material: bank.asphalt,
                    at: SIMD3<Float>(lx, 0.018, lz),
                    name: "ewAsphalt"))
                segX = nextX
            }
        }

        // 4. Crisp 4m-slab bright Miami limestone sidewalks along Velvet Strip & Canal Waterfront Promenade
        let sidewalkBands: [(minZ: Float, maxZ: Float)] = [
            (-10.0, CityMap.boulevard.minZ),
            (CityMap.boulevard.maxZ, 34.0),
            (78.0, canal.minZ),
            (canal.maxZ, 126.0)
        ]
        for band in sidewalkBands {
            let bz1 = max(chunkMinZ, band.minZ)
            let bz2 = min(chunkMaxZ, band.maxZ)
            guard bz2 - bz1 > 0.2 else { continue }
            let spans = clearSpans(from: max(chunkMinX, -256), to: min(chunkMaxX, 256), margin: nsHalf)
            for (sx1, sx2) in spans {
                var cx = sx1
                while cx < sx2 {
                    let nx = min(sx2, cx + 4.0)
                    var cz = bz1
                    while cz < bz2 {
                        let nz = min(bz2, cz + 4.0)
                        holder.addChild(bank.entity(
                            mesh: bank.plane(width: nx - cx, depth: nz - cz),
                            material: bank.sidewalk,
                            at: SIMD3<Float>((cx + nx) * 0.5 - origin.x, 0.036, (cz + nz) * 0.5 - origin.z),
                            name: "boulevardSidewalk"))
                        cz = nz
                    }
                    cx = nx
                }
            }
        }

        if detailed {
            addBoulevardMarkings(to: holder, origin: origin, bank: bank)
            addCurbs(to: holder, origin: origin, bank: bank)
            addCrosswalks(to: holder, origin: origin, bank: bank)
            addWetPuddles(to: holder, origin: origin, bank: bank)
        }
    }

    /// Neutral reflective wet-asphalt puddle mirrors along Velvet Strip & intersections.
    private static func addWetPuddles(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let b = CityMap.boulevard
        guard origin.z < b.maxZ + 6 && origin.z + CityMap.chunkSize > b.minZ - 6 else { return }
        var px = floor(origin.x / 18.0) * 18.0 + 9.0
        while px < origin.x + CityMap.chunkSize {
            if px > b.minX + 6 && px < b.maxX - 6 {
                let hash = abs(sin(px * 0.37))
                let pz = b.minZ + 2.4 + hash * (b.depth - 4.8)
                if pz >= origin.z && pz < origin.z + CityMap.chunkSize {
                    let rx: Float = 2.6 + hash * 2.2
                    let rz: Float = 1.4 + (1.0 - hash) * 1.1
                    let puddle = bank.entity(
                        mesh: bank.cylinder(height: 0.008, radius: 1.0),
                        material: bank.wetPuddle,
                        at: SIMD3<Float>(px - origin.x, 0.022, pz - origin.z),
                        name: "wetRoadPuddle")
                    puddle.scale = SIMD3<Float>(rx, 1.0, rz)
                    holder.addChild(puddle)
                }
            }
            px += 18.0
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

            // Double yellow solid center median lines at z = 10.34 & 10.66
            for mz: Float in [b.centreZ - 0.16, b.centreZ + 0.16] {
                if mz >= origin.z && mz < origin.z + CityMap.chunkSize {
                    holder.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(len, 0.014, 0.12)),
                        material: bank.yellowPaint,
                        at: SIMD3<Float>(midLocalX, 0.025, mz - origin.z),
                        name: "doubleYellowMedian"))
                }
            }

            // Solid crisp white curb-edge shoulder lines
            for edgeZ: Float in [b.minZ + 0.35, b.maxZ - 0.35] {
                if edgeZ >= origin.z && edgeZ < origin.z + CityMap.chunkSize {
                    holder.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(len, 0.014, 0.12)),
                        material: bank.lanePaint,
                        at: SIMD3<Float>(midLocalX, 0.025, edgeZ - origin.z),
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
                                at: SIMD3<Float>(dx - origin.x, 0.025, laneZ - origin.z),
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
                    mesh: bank.box(SIMD3<Float>(len, 0.11, 0.24)),
                    material: bank.curb,
                    at: SIMD3<Float>((sx1 + sx2) * 0.5 - origin.x, 0.055, localZ),
                    name: "raisedCurb"))
            }
        }
    }

    private static func addCrosswalks(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let b = CityMap.boulevard
        for centre in CityMap.northSouthCentres {
            for side: Float in [-1, 1] {
                let cx = centre + side * (CityMap.northSouthHalfWidth + 1.8)
                guard cx >= origin.x && cx < origin.x + CityMap.chunkSize else { continue }
                var sz = b.minZ + 0.9
                while sz < b.maxZ - 0.7 {
                    if sz >= origin.z && sz < origin.z + CityMap.chunkSize {
                        holder.addChild(bank.entity(
                            mesh: bank.box(SIMD3<Float>(2.4, 0.014, 0.48)),
                            material: bank.lanePaint,
                            at: SIMD3<Float>(cx - origin.x, 0.025, sz - origin.z),
                            name: "crosswalkStripe"))
                    }
                    sz += 1.05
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
        for lot in CityMap.lots {
            let centerX = (lot.minX + lot.maxX) * 0.5
            let centerZ = (lot.minZ + lot.maxZ) * 0.5
            guard contains(origin: origin, x: centerX, z: centerZ)
            else { continue }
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

        let catalog = CityAssetCatalog.shared
        if !catalog.buildings.isEmpty || !catalog.shops.isEmpty {
            let yaw: Float = (lot.minZ + lot.maxZ) * 0.5 < 0 ? 0 : Float.pi
            let safeFootprint = SIMD2<Float>(max(8, width - 1.2), max(8, depth - 1.2))
            if lot.style == .club {
                if catalog.exists("landmark-velvet-club") {
                    upgradeWithUSDZ(
                        named: "landmark-velvet-club",
                        into: holder,
                        at: SIMD3<Float>(cx, 0, cz),
                        yaw: yaw,
                        fitFootprint: safeFootprint,
                        replacing: [])
                } else {
                    let picks = Array(catalog.miamiArtDeco.prefix(3))
                    let spacing = width / Float(max(1, picks.count))
                    let startX = (lot.minX - origin.x) + spacing * 0.5
                    for (i, pick) in picks.enumerated() {
                        let pos = SIMD3<Float>(startX + Float(i) * spacing, 0, cz)
                        upgradeWithUSDZ(
                            named: pick,
                            into: holder,
                            at: pos,
                            yaw: yaw,
                            fitFootprint: SIMD2<Float>(max(6, spacing - 0.8), safeFootprint.y),
                            replacing: [])
                    }
                }
                return
            }

            // Hero enterable & signature landmarks centered on road-clear CityMap blocks
            let worldCX = (lot.minX + lot.maxX) * 0.5
            let worldCZ = (lot.minZ + lot.maxZ) * 0.5
            let heroLandmark: String?
            if abs(worldCX - 62) < 10 && abs(worldCZ + 20) < 10 {
                heroLandmark = "landmark-mall"
            } else if abs(worldCX + 34) < 10 && abs(worldCZ + 20) < 10 {
                heroLandmark = "landmark-hotel"
            } else if abs(worldCX - 142) < 10 && abs(worldCZ + 20) < 10 {
                heroLandmark = "landmark-cinema"
            } else if abs(worldCX + 100) < 10 && abs(worldCZ + 20) < 10 {
                heroLandmark = "landmark-dealership"
            } else if abs(worldCX - 142) < 10 && abs(worldCZ - 43) < 10 {
                heroLandmark = "landmark-casino-resort"
            } else if abs(worldCX + 100) < 10 && abs(worldCZ - 43) < 10 {
                heroLandmark = "landmark-museum"
            } else if abs(worldCX + 180) < 10 && abs(worldCZ + 20) < 10 {
                heroLandmark = "landmark-luxury-gym"
            } else if abs(worldCX - 209) < 10 && abs(worldCZ + 20) < 10 {
                heroLandmark = "landmark-spa-bathhouse"
            } else {
                heroLandmark = nil
            }
            if let heroLandmark, catalog.exists(heroLandmark) {
                let heroWidth = width > 44 ? min(26.0, safeFootprint.x) : safeFootprint.x
                upgradeWithUSDZ(
                    named: heroLandmark,
                    into: holder,
                    at: SIMD3<Float>(cx, 0, cz),
                    yaw: yaw,
                    fitFootprint: SIMD2<Float>(heroWidth, safeFootprint.y),
                    heightBoost: 1.15,
                    replacing: [])
                // Flank wide 56 m blocks with gleaming white Art Deco / Brickell wings so the street canyon feels lush & dense
                if width > 44 && !catalog.miamiArtDeco.isEmpty {
                    let wingPool = catalog.miamiArtDeco
                    let wingSeed = Int(worldCX * 17) ^ Int(worldCZ * 53)
                    for (idx, side): (Int, Float) in [(0, -1), (1, 1)] {
                        if let wing = catalog.pick(from: wingPool, seed: wingSeed &+ idx * 313) {
                            upgradeWithUSDZ(
                                named: wing,
                                into: holder,
                                at: SIMD3<Float>(cx + side * 19.0, 0, cz),
                                yaw: yaw,
                                fitFootprint: SIMD2<Float>(15.0, safeFootprint.y),
                                heightBoost: 1.18,
                                replacing: [])
                        }
                    }
                }
                return
            }

            // Curated Miami architectural pools: bright white/aqua Brickell towers,
            // pastel Ocean Drive Art Deco, and gleaming Venetian Island waterfront villas.
            let pool: [String]
            let heightBoost: Float
            switch lot.style {
            case .downtown:
                pool = catalog.miamiSkyscrapers.isEmpty ? catalog.buildings : catalog.miamiSkyscrapers
                heightBoost = 1.32
            case .brick, .venue:
                pool = catalog.miamiArtDeco.isEmpty ? catalog.buildings : catalog.miamiArtDeco
                heightBoost = 1.10
            default:
                if worldCZ > 118 && !catalog.miamiVillas.isEmpty {
                    pool = catalog.miamiVillas
                    heightBoost = 1.05
                } else {
                    pool = catalog.miamiArtDeco.isEmpty ? catalog.buildings : catalog.miamiArtDeco
                    heightBoost = 1.12
                }
            }

            let isDeepWaterfront = lot.style == .downtown && depth >= 36
            let maxCount = full ? (lot.style == .downtown ? 3 : 3) : 2
            let count = max(1, min(maxCount, Int((width / 15.0).rounded(.down))))
            let spacing = width / Float(count)
            let startX = (lot.minX - origin.x) + spacing * 0.5
            let lotSeed = Int(worldCX * 31) ^ Int(worldCZ * 131)
            let slotDepth = isDeepWaterfront ? min(20.0, depth * 0.46) : safeFootprint.y
            let slotBox = SIMD2<Float>(max(10, spacing - 1.0), slotDepth)

            if isDeepWaterfront {
                // Two rows of gleaming white Brickell waterfront towers overlooking both the Strip and Biscayne Canal
                let zRows: [(z: Float, yaw: Float)] = [
                    ((lot.minZ + depth * 0.26) - origin.z, Float.pi),
                    ((lot.maxZ - depth * 0.26) - origin.z, 0)
                ]
                for (rIdx, row) in zRows.enumerated() {
                    for i in 0..<count {
                        guard let pick = catalog.pick(from: pool, seed: lotSeed &+ rIdx * 409 &+ i * 977) else { continue }
                        let pos = SIMD3<Float>(startX + Float(i) * spacing, 0, row.z)
                        upgradeWithUSDZ(
                            named: pick,
                            into: holder,
                            at: pos,
                            yaw: row.yaw,
                            fitFootprint: slotBox,
                            heightBoost: heightBoost + Float((i + rIdx) % 2) * 0.16,
                            replacing: [])
                    }
                }
            } else {
                for i in 0..<count {
                    guard let pick = catalog.pick(from: pool, seed: lotSeed &+ i * 977) else { continue }
                    let pos = SIMD3<Float>(startX + Float(i) * spacing, 0, cz)
                    upgradeWithUSDZ(
                        named: pick,
                        into: holder,
                        at: pos,
                        yaw: yaw,
                        fitFootprint: slotBox,
                        heightBoost: heightBoost + (lot.style == .downtown ? Float(i % 2) * 0.18 : 0),
                        replacing: [])
                }
            }

            // Iconic Brickell / Wynwood colorful street-art murals on street-facing downtown podiums (photo-5.jpg)
            if full && lot.style == .downtown && width >= 28 && worldCZ > -90 && worldCZ < 80 {
                let muralZ = worldCZ < 0 ? (lot.maxZ - origin.z + 0.18) : (lot.minZ - origin.z - 0.18)
                let muralPanel = bank.entity(
                    mesh: bank.box(SIMD3<Float>(min(16.0, width * 0.36), 9.5, 0.24)),
                    material: bank.mural,
                    at: SIMD3<Float>(cx, 6.2, muralZ),
                    name: "brickellMuralPanel")
                holder.addChild(muralPanel)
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
        let rows = max(1, Int(height / 3.4))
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
        let hasHedge = catalog.exists("city-hedge-wall")
        let hasBillboard = catalog.exists("city-billboard")
        let hasStreetTree = catalog.exists("city-tree-street")
        let hasTrafficLight = catalog.exists("prop-traffic-light")
        let hasBusStop = catalog.exists("prop-bus-stop")
        let hasHydrant = catalog.exists("prop-hydrant")
        let hasUmbrella = catalog.exists("prop-umbrella-table")
        let hasHibiscus = catalog.exists("park-bush-hibiscus-hedge")

        // Dense lush Miami tropical palms, street trees, lamps, and Ocean Drive café patios every 11 m
        var x = origin.x + 6
        while x < origin.x + CityMap.chunkSize {
            if !isNearCrossStreet(x, margin: 10.5) {
                if abs(Int(x)) % 22 < 11 {
                    for zOff: Float in [3.4, 17.6, -101.2, 82.8, 151.0] {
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
                    // North Ocean Drive lush palm & tropical tree canopy
                    if hasStreetTree && (abs(Int(x)) % 33 < 11) {
                        let tw = SIMD3<Float>(x + 3, 0, 2.8)
                        if contains(origin: origin, x: tw.x, z: tw.z) {
                            upgradeWithUSDZ(
                                named: "city-tree-street",
                                into: holder,
                                at: SIMD3<Float>(tw.x - origin.x, 0, tw.z - origin.z),
                                yaw: Float(abs(Int(x)) % 6),
                                replacing: [])
                        }
                    } else {
                        addPalm(
                            to: holder, origin: origin,
                            world: SIMD3<Float>(x + 3, 0, 2.8), bank: bank)
                    }
                    // South Brickell promenade lush palms & trees
                    if hasStreetTree && (abs(Int(x)) % 22 < 11) {
                        let treeWorld = SIMD3<Float>(x + 4, 0, 18.8)
                        if contains(origin: origin, x: treeWorld.x, z: treeWorld.z) {
                            upgradeWithUSDZ(
                                named: "city-tree-street",
                                into: holder,
                                at: SIMD3<Float>(treeWorld.x - origin.x, 0, treeWorld.z - origin.z),
                                yaw: Float(abs(Int(x)) % 6),
                                replacing: [])
                        }
                    } else {
                        addPalm(
                            to: holder, origin: origin,
                            world: SIMD3<Float>(x + 4, 0, 18.8), bank: bank)
                    }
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
            x += 11
        }

        // Ocean Drive sidewalk café patio umbrella tables + lush hibiscus planters along storefronts (clear of doorways)
        let northDoorXs: [Float] = [-180, -100, -34, -3, 62, 142, 209]
        let southDoorXs: [Float] = [-100, 142]
        var hx = origin.x + 4
        while hx < origin.x + CityMap.chunkSize {
            if abs(hx) > 16 && !isNearCrossStreet(hx, margin: 12.0) {
                let nearNorthDoor = northDoorXs.contains { abs(hx - $0) < 8.5 }
                if !nearNorthDoor {
                    if hasUmbrella && abs(Int(hx)) % 16 == 4 && contains(origin: origin, x: hx, z: -5.6) {
                        upgradeWithUSDZ(
                            named: "prop-umbrella-table",
                            into: holder,
                            at: SIMD3<Float>(hx - origin.x, 0, -5.6 - origin.z),
                            yaw: Float(abs(Int(hx)) % 5) * 0.4,
                            replacing: [])
                    }
                    let planterAsset = (hasHibiscus && abs(Int(hx)) % 16 == 12) ? "park-bush-hibiscus-hedge" : (hasHedge ? "city-hedge-wall" : nil)
                    if let planterAsset, contains(origin: origin, x: hx, z: -9.2) {
                        upgradeWithUSDZ(
                            named: planterAsset,
                            into: holder,
                            at: SIMD3<Float>(hx - origin.x, 0, -9.2 - origin.z),
                            yaw: 0,
                            replacing: [])
                    }
                }
                let inParkOpening = hx > -50 && hx < 12
                let nearSouthDoor = southDoorXs.contains { abs(hx - $0) < 8.5 }
                if !inParkOpening && !nearSouthDoor {
                    if hasUmbrella && abs(Int(hx)) % 16 == 8 && contains(origin: origin, x: hx, z: 26.8) {
                        upgradeWithUSDZ(
                            named: "prop-umbrella-table",
                            into: holder,
                            at: SIMD3<Float>(hx - origin.x, 0, 26.8 - origin.z),
                            yaw: Float.pi,
                            replacing: [])
                    }
                    let southAsset = (hasHibiscus && abs(Int(hx)) % 16 == 0) ? "park-bush-hibiscus-hedge" : (hasHedge ? "city-hedge-wall" : nil)
                    if let southAsset, contains(origin: origin, x: hx, z: 31.1) {
                        upgradeWithUSDZ(
                            named: southAsset,
                            into: holder,
                            at: SIMD3<Float>(hx - origin.x, 0, 31.1 - origin.z),
                            yaw: Float.pi,
                            replacing: [])
                    }
                }
            }
            hx += 8
        }

        // Traffic light gantries at major boulevard intersections (when bundled).
        if hasTrafficLight {
            for roadX in CityMap.northSouthCentres {
                for (tx, tz, yaw): (Float, Float, Float) in [
                    (roadX - 8.2, 3.6, 0),
                    (roadX + 8.2, 17.4, Float.pi),
                ] {
                    if contains(origin: origin, x: tx, z: tz) {
                        upgradeWithUSDZ(
                            named: "prop-traffic-light",
                            into: holder,
                            at: SIMD3<Float>(tx - origin.x, 0, tz - origin.z),
                            yaw: yaw,
                            replacing: [])
                    }
                }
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

        if hasBillboard {
            for (bx, bz, yaw): (Float, Float, Float) in [
                (76, 30.8, -Float.pi * 0.72),
                (-78, 30.8, Float.pi * 0.72),
                (120, -9.5, -Float.pi * 0.28),
                (-120, -9.5, Float.pi * 0.28),
            ] {
                if contains(origin: origin, x: bx, z: bz) {
                    upgradeWithUSDZ(
                        named: "city-billboard",
                        into: holder,
                        at: SIMD3<Float>(bx - origin.x, 0, bz - origin.z),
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
            } else {
                holder.addChild(bank.entity(
                    mesh: bank.cylinder(height: 0.5, radius: 3.1),
                    material: bank.plazaStone,
                    at: SIMD3<Float>(local.x, 0.25, local.z),
                    name: "fountainBasin"))
                holder.addChild(bank.entity(
                    mesh: bank.cylinder(height: 0.16, radius: 2.4),
                    material: bank.water,
                    at: SIMD3<Float>(local.x, 0.52, local.z),
                    name: "fountainWater"))
            }
        }

        // Packed lush tropical park landmarks strictly inside x = -45..7, z = 37..75 (clear of x = -60 and x = 22 roads)
        let parkFeatures: [(String, Float, Float, Float)] = [
            ("landmark-gazebo", -36, 67, 0.4),
            ("landmark-statue", -19, 41, 0),
            ("park-pergola", -2, 44, Float.pi * 0.5),
            ("park-koi-pond", -36, 45, 0),
            ("park-pond-bridge", -36, 45, Float.pi * 0.5),
            ("park-bandstand", -2, 67, -0.5),
            ("park-flowerbed-plaza", -29, 41, 0),
            ("park-flowerbed-plaza", -9, 41, 0),
            ("park-flowerbed-plaza", -29, 71, 0),
            ("park-flowerbed-plaza", -9, 71, 0),
            ("park-palm-cluster", -43, 39, 0.5),
            ("park-palm-cluster", 5, 39, 1.4),
            ("park-palm-cluster", -43, 73, 2.2),
            ("park-palm-cluster", 5, 73, 3.0),
            ("park-tree-banyan", -42, 56, 0.7),
            ("park-tree-jacaranda", 4, 56, 1.2),
            ("park-bush-birdofparadise", -30, 51, 0),
            ("park-bush-birdofparadise", -8, 51, 0),
            ("park-bush-hibiscus-hedge", -30, 61, 0),
            ("park-bush-hibiscus-hedge", -8, 61, 0),
            ("prop-umbrella-table", -28, 47, 0.3),
            ("prop-umbrella-table", -10, 47, -0.3),
            ("prop-umbrella-table", -28, 65, 0.6),
            ("prop-umbrella-table", -10, 65, -0.6),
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

        // Lush ring of 14 tall tropical palms framing Palms Bayfront Plaza toward the Biscayne Yacht Canal
        let palmCoords: [SIMD2<Float>] = [
            SIMD2<Float>(-45, 37), SIMD2<Float>(-30, 37), SIMD2<Float>(-19, 37),
            SIMD2<Float>(-8, 37), SIMD2<Float>(7, 37),
            SIMD2<Float>(-45, 56), SIMD2<Float>(-32, 56), SIMD2<Float>(-6, 56), SIMD2<Float>(7, 56),
            SIMD2<Float>(-45, 75), SIMD2<Float>(-30, 75), SIMD2<Float>(-19, 75),
            SIMD2<Float>(-8, 75), SIMD2<Float>(7, 75),
        ]
        for p in palmCoords {
            addPalm(to: holder, origin: origin, world: SIMD3<Float>(p.x, 0, p.y), bank: bank)
        }
        for bench: SIMD2<Float> in [
            SIMD2<Float>(-26, 47), SIMD2<Float>(-12, 47),
            SIMD2<Float>(-26, 65), SIMD2<Float>(-12, 65)
        ] {
            addBench(
                to: holder, origin: origin,
                world: SIMD3<Float>(bench.x, 0, bench.y),
                bank: bank)
        }

        // Stone cross-walkways + realistically scaled 0.32m paper lantern strings
        if contains(origin: origin, x: -19, z: 56) {
            let local = SIMD3<Float>(-19 - origin.x, 0.024, 56 - origin.z)
            holder.addChild(bank.entity(
                mesh: bank.plane(width: 48, depth: 3.4),
                material: bank.plazaStone,
                at: local,
                name: "parkWalkwayEW"))
            holder.addChild(bank.entity(
                mesh: bank.plane(width: 3.4, depth: 38),
                material: bank.plazaStone,
                at: local,
                name: "parkWalkwayNS"))
            for i in -3...3 {
                let lx = local.x + Float(i) * 4.5
                let lz = local.z - 8.5
                let sag = cos(Float(i) * 0.32) * 0.25
                let orb = ModelEntity(
                    mesh: .generateSphere(radius: 0.16),
                    materials: [bank.lanternPaper])
                orb.name = "parkPaperLantern_\(i)"
                orb.position = SIMD3<Float>(lx, 3.05 - sag, lz)
                orb.scale = SIMD3<Float>(1.0, 1.12, 1.0)
                holder.addChild(orb)
            }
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

        let tableAsset = catalog.exists("prop-umbrella-table") ? "prop-umbrella-table"
            : (catalog.exists("city-cafe-table") ? "city-cafe-table" : nil)
        let tables: [SIMD2<Float>] = [
            SIMD2<Float>(-18, -118), SIMD2<Float>(-8, -118),
            SIMD2<Float>(6, -118), SIMD2<Float>(40, -118),
            SIMD2<Float>(4, -122)
        ]
        for table in tables {
            guard contains(origin: origin, x: table.x, z: table.y)
            else { continue }
            let local = SIMD3<Float>(table.x - origin.x, 0, table.y - origin.z)
            if let tableAsset {
                upgradeWithUSDZ(
                    named: tableAsset,
                    into: holder,
                    at: local,
                    replacing: [])
            } else {
                holder.addChild(bank.entity(
                    mesh: bank.cylinder(height: 0.72, radius: 0.55),
                    material: bank.bark,
                    at: SIMD3<Float>(local.x, 0.36, local.z),
                    name: "patioTable"))
            }
        }
        if catalog.exists("prop-food-truck") {
            let fx: Float = -32
            let fz: Float = -114
            if contains(origin: origin, x: fx, z: fz) {
                upgradeWithUSDZ(
                    named: "prop-food-truck",
                    into: holder,
                    at: SIMD3<Float>(fx - origin.x, 0, fz - origin.z),
                    yaw: 0.35,
                    replacing: [])
            }
        }
        if catalog.exists("park-pergola") && contains(origin: origin, x: -2, z: -132) {
            upgradeWithUSDZ(
                named: "park-pergola",
                into: holder,
                at: SIMD3<Float>(-2 - origin.x, 0, -132 - origin.z),
                replacing: [])
        }
    }

    private static func addVenues(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let catalog = CityAssetCatalog.shared
        for venue in CityMap.venues where venue.id != "arena" {
            guard contains(origin: origin,
                           x: venue.counter.x,
                           z: venue.counter.z) else { continue }
            let shopAsset = "shop-\(venue.id)"
            if catalog.exists(shopAsset) {
                upgradeWithUSDZ(
                    named: shopAsset,
                    into: holder,
                    at: SIMD3<Float>(
                        venue.buildingCentre.x - origin.x, 0,
                        venue.buildingCentre.z - origin.z),
                    yaw: venue.yaw,
                    replacing: [])
            }
            let glow = venue.id == "bistro" ? bank.neonPink : bank.neonGold
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(4.6, 1.05, 1.1)),
                material: bank.metal,
                at: SIMD3<Float>(
                    venue.counter.x - origin.x, 0.52,
                    venue.counter.z - origin.z),
                name: "venueCounter_\(venue.id)"))
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(4.6, 0.08, 1.1)),
                material: glow,
                at: SIMD3<Float>(
                    venue.counter.x - origin.x, 1.08,
                    venue.counter.z - origin.z),
                name: "venueCounterGlow_\(venue.id)"))
        }
    }

    private static func addArena(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let centre = SIMD3<Float>(206, 0, -128)
        guard contains(origin: origin, x: centre.x, z: centre.z)
        else { return }
        let local = SIMD3<Float>(
            centre.x - origin.x, 0, centre.z - origin.z)
        if CityAssetCatalog.shared.exists("landmark-stadium") {
            upgradeWithUSDZ(
                named: "landmark-stadium",
                into: holder,
                at: local,
                yaw: Float.pi,
                replacing: [])
        } else {
            // 2-tier procedural stadium bowl around a 54 x 34 m pitch
            holder.addChild(bank.entity(
                mesh: bank.plane(width: 54, depth: 34),
                material: bank.grass,
                at: SIMD3<Float>(local.x, 0.04, local.z),
                name: "stadiumPitch"))
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(0.35, 0.02, 33)),
                material: bank.lanePaint,
                at: SIMD3<Float>(local.x, 0.055, local.z),
                name: "stadiumHalfLine"))
            for side: Float in [-1, 1] {
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(58, 7.5, 8)),
                    material: bank.facadeCool,
                    at: SIMD3<Float>(local.x, 3.75, local.z + side * 22),
                    name: "stadiumStandNS_T1"))
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(60, 6.5, 9)),
                    material: bank.facadeGlass,
                    at: SIMD3<Float>(local.x, 10.75, local.z + side * 23),
                    name: "stadiumStandNS_T2"))
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(8, 7.5, 36)),
                    material: bank.facadeCool,
                    at: SIMD3<Float>(local.x + side * 32, 3.75, local.z),
                    name: "stadiumStandEW_T1"))
            }
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(54, 1.2, 8)),
                material: bank.neonPink,
                at: SIMD3<Float>(local.x, 18.2, local.z + 22),
                name: "arenaMarquee"))
        }
        // 4 corner 26m stadium floodlight towers
        for sx: Float in [-34, 34] {
            for sz: Float in [-24, 24] {
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(1.1, 26, 1.1)),
                    material: bank.metal,
                    at: SIMD3<Float>(local.x + sx, 13, local.z + sz),
                    name: "stadiumFloodMast"))
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(4.4, 2.2, 0.9)),
                    material: bank.lampGlow,
                    at: SIMD3<Float>(local.x + sx, 25.6, local.z + sz),
                    name: "stadiumFloodHead"))
            }
        }
        holder.addChild(bank.entity(
            mesh: bank.plane(width: 72, depth: 38),
            material: bank.plazaStone,
            at: SIMD3<Float>(176 - origin.x, 0.024, -82 - origin.z),
            name: "concoursePlaza"))
    }

    /// Velvet Symphony & Concert Hall + Lumiere Grand Playhouse flanking the Stadium/Downtown corridor.
    private static func addEntertainmentVenues(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        // 1. Velvet Symphony & Concert Hall at (142, 0, -138)
        let symPos = SIMD3<Float>(142, 0, -138)
        if contains(origin: origin, x: symPos.x, z: symPos.z) {
            let l = SIMD3<Float>(symPos.x - origin.x, 0, symPos.z - origin.z)
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(30, 14, 24)),
                material: bank.facadeGlass,
                at: SIMD3<Float>(l.x, 7, l.z),
                name: "venueSymphonyHall"))
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(31.6, 1.1, 25.6)),
                material: bank.neonGold,
                at: SIMD3<Float>(l.x, 14.5, l.z),
                name: "venueSymphonyCrown"))
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(14, 1.8, 2.6)),
                material: bank.neonPink,
                at: SIMD3<Float>(l.x, 4.4, l.z + 13.0),
                name: "venueSymphonyMarquee"))
        }

        // 2. Lumiere Grand Playhouse at (142, 0, -68)
        let playPos = SIMD3<Float>(142, 0, -68)
        if contains(origin: origin, x: playPos.x, z: playPos.z) {
            let l = SIMD3<Float>(playPos.x - origin.x, 0, playPos.z - origin.z)
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(28, 12.5, 22)),
                material: bank.facadeWarm,
                at: SIMD3<Float>(l.x, 6.25, l.z),
                name: "venueLumierePlayhouse"))
            for col in -2...2 {
                holder.addChild(bank.entity(
                    mesh: bank.cylinder(height: 11.0, radius: 0.45),
                    material: bank.pergola,
                    at: SIMD3<Float>(l.x + Float(col) * 5.0, 5.5, l.z + 11.4),
                    name: "playhouseColumn_\(col)"))
            }
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(13, 1.8, 2.8)),
                material: bank.neonGold,
                at: SIMD3<Float>(l.x, 4.2, l.z + 12.2),
                name: "playhouseMarquee"))
        }
    }

    /// Velvet International Airport (VLVT) along the northern airport strip (z in -214...-174, x in -246...144):
    /// Runway 09/27, Parallel Taxiway Alpha, 2 connectors, Passenger Apron, 3 parked airliners,
    /// Passenger Terminal, 24m ATC Control Tower, and Maintenance Hangar.
    private static func addAirport(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let minX = origin.x
        let maxX = origin.x + CityMap.chunkSize
        let minZ = origin.z
        let maxZ = origin.z + CityMap.chunkSize
        guard maxZ > -218 && minZ < -170 && minX < 148 && maxX > -250 else { return }

        // Runway 09/27: x in -240...20, z in -214...-196 (260 x 18 m)
        let rX1 = max(minX, -240), rX2 = min(maxX, 20)
        let rZ1 = max(minZ, -214), rZ2 = min(maxZ, -196)
        if rX2 - rX1 > 0.3 && rZ2 - rZ1 > 0.3 {
            let cx = (rX1 + rX2) * 0.5 - origin.x
            let cz = (rZ1 + rZ2) * 0.5 - origin.z
            holder.addChild(bank.entity(
                mesh: bank.plane(width: rX2 - rX1, depth: rZ2 - rZ1),
                material: bank.asphalt,
                at: SIMD3<Float>(cx, 0.022, cz),
                name: "airportRunway09_27"))
            // Runway centerline dashes & clamped edge lights
            if -205 >= minZ && -205 < maxZ {
                var dx = ceil(rX1 / 16.0) * 16.0
                while dx < rX2 - 4 {
                    holder.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(8.0, 0.02, 0.55)),
                        material: bank.lanePaint,
                        at: SIMD3<Float>(dx - origin.x, 0.032, -205 - origin.z),
                        name: "rwyCenterDash"))
                    holder.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(0.35, 0.35, 0.35)),
                        material: bank.lampGlow,
                        at: SIMD3<Float>(dx - origin.x, 0.20, -195.6 - origin.z),
                        name: "rwyEdgeLightS"))
                    dx += 16.0
                }
            }
        }

        // Parallel Taxiway Alpha: x in -220...0, z in -191...-182
        let tX1 = max(minX, -220), tX2 = min(maxX, 0)
        let tZ1 = max(minZ, -191), tZ2 = min(maxZ, -182)
        if tX2 - tX1 > 0.3 && tZ2 - tZ1 > 0.3 {
            holder.addChild(bank.entity(
                mesh: bank.plane(width: tX2 - tX1, depth: tZ2 - tZ1),
                material: bank.lotPad,
                at: SIMD3<Float>((tX1 + tX2) * 0.5 - origin.x, 0.020, (tZ1 + tZ2) * 0.5 - origin.z),
                name: "airportTaxiwayAlpha"))
        }

        // Passenger Terminal at (66, 0, -184), 56 x 10 x 10 m
        if contains(origin: origin, x: 66, z: -184) {
            let l = SIMD3<Float>(66 - origin.x, 0, -184 - origin.z)
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(56, 10, 10)),
                material: bank.facadeGlass,
                at: SIMD3<Float>(l.x, 5, l.z),
                name: "airportTerminal"))
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(40, 0.45, 4.5)),
                material: bank.facadeCool,
                at: SIMD3<Float>(l.x, 4.4, l.z + 6.8),
                name: "airportDepartureCanopy"))
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(24, 1.2, 0.4)),
                material: bank.neonGold,
                at: SIMD3<Float>(l.x, 9.6, l.z + 5.2),
                name: "airportTerminalSign"))
        }

        // 24m ATC Control Tower at (116, 0, -194)
        if contains(origin: origin, x: 116, z: -194) {
            let l = SIMD3<Float>(116 - origin.x, 0, -194 - origin.z)
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(6, 18, 6)),
                material: bank.facadeCool,
                at: SIMD3<Float>(l.x, 9, l.z),
                name: "airportATCTowerShaft"))
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(10, 4.2, 10)),
                material: bank.facadeGlass,
                at: SIMD3<Float>(l.x, 20.1, l.z),
                name: "airportATCTowerCab"))
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(0.8, 0.8, 0.8)),
                material: bank.neonPink,
                at: SIMD3<Float>(l.x, 23.2, l.z),
                name: "airportATCBeacon"))
        }

        // Maintenance Hangar at (-210, 0, -178)
        if contains(origin: origin, x: -210, z: -178) {
            let l = SIMD3<Float>(-210 - origin.x, 0, -178 - origin.z)
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(28, 9.5, 16)),
                material: bank.facadeCool,
                at: SIMD3<Float>(l.x, 4.75, l.z),
                name: "airportHangar"))
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(20, 7.2, 0.4)),
                material: bank.metal,
                at: SIMD3<Float>(l.x, 3.6, l.z - 8.1),
                name: "airportHangarDoor"))
        }

        // 3 Parked procedural airliners on the apron (x = 42, 66, 90, z = -202)
        for ax: Float in [42, 66, 90] {
            if contains(origin: origin, x: ax, z: -202) {
                let l = SIMD3<Float>(ax - origin.x, 0, -202 - origin.z)
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(2.4, 2.2, 18)),
                    material: bank.facadeCool,
                    at: SIMD3<Float>(l.x, 2.2, l.z),
                    name: "airportAirlinerBody"))
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(18, 0.4, 3.2)),
                    material: bank.metal,
                    at: SIMD3<Float>(l.x, 1.9, l.z),
                    name: "airportAirlinerWing"))
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(0.35, 3.8, 2.6)),
                    material: bank.neonPink,
                    at: SIMD3<Float>(l.x, 4.4, l.z - 7.8),
                    name: "airportAirlinerTail"))
            }
        }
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
            at: SIMD3<Float>(-origin.x, 0.034, -4 - origin.z),
            name: "clubRedCarpet"))
        if catalog.exists("prop-valet") {
            upgradeWithUSDZ(
                named: "prop-valet",
                into: holder,
                at: SIMD3<Float>(6.4 - origin.x, 0, -2.6 - origin.z),
                yaw: 0,
                replacing: [])
        }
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
        guard origin.z + CityMap.chunkSize > 78 && origin.z < 154 else { return }
        let catalog = CityAssetCatalog.shared

        // Crisp white Miami limestone seawall coping framing the north Brickell promenade & Venetian Island
        let wallSpans = clearSpans(
            from: max(origin.x, canal.minX),
            to: min(origin.x + CityMap.chunkSize, canal.maxX),
            margin: CityMap.northSouthHalfWidth + 3.55)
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

        // Lush waterfront palm promenades along Brickell Marina (z = 83.2), Venetian Island (z = 122.6), and Ocean Drive (z = 149.8)
        var px = origin.x + 8
        while px < origin.x + CityMap.chunkSize {
            if !isNearCrossStreet(px, margin: 12.0) {
                for palmZ: Float in [83.2, 122.6, 149.8] {
                    addPalm(
                        to: holder, origin: origin,
                        world: SIMD3<Float>(px, 0, palmZ), bank: bank)
                }
            }
            px += 12
        }

        if full {
            let hasRail = catalog.exists("transit-seawall-rail")
            let hasPilings = catalog.exists("harbor-pilings")
            if hasRail {
                var rx = origin.x + 8
                while rx < origin.x + CityMap.chunkSize {
                    if !isNearCrossStreet(rx, margin: 12.0) {
                        for (railZ, yaw): (Float, Float) in [(85.2, 0), (120.8, Float.pi)] {
                            if contains(origin: origin, x: rx, z: railZ) {
                                upgradeWithUSDZ(
                                    named: "transit-seawall-rail",
                                    into: holder,
                                    at: SIMD3<Float>(rx - origin.x, 0, railZ - origin.z),
                                    yaw: yaw,
                                    replacing: [])
                            }
                        }
                    }
                    rx += 16
                }
            }
            if hasPilings {
                var dx = origin.x + 14
                while dx < origin.x + CityMap.chunkSize {
                    if !isNearCrossStreet(dx, margin: 14.0) {
                        for pileZ: Float in [87.2, 118.8] {
                            if contains(origin: origin, x: dx, z: pileZ) {
                                upgradeWithUSDZ(
                                    named: "harbor-pilings",
                                    into: holder,
                                    at: SIMD3<Float>(dx - origin.x, 0, pileZ - origin.z),
                                    yaw: 0,
                                    replacing: [])
                            }
                        }
                    }
                    dx += 28
                }
            }
        }

        // Docked white superyachts along Brickell Marina & Venetian Island + cruising canal watercraft (all >= 18 m clear of bridges)
        let marinaVessels: [(String, Float, Float, Float)] = [
            ("sea-superyacht", -180, 92.5, 0),
            ("landmark-yacht", -100, 92.5, Float.pi),
            ("sea-superyacht", -22, 92.5, 0),
            ("landmark-yacht", 62, 92.5, Float.pi),
            ("sea-superyacht", 142, 92.5, 0),
            ("landmark-yacht", 208, 92.5, Float.pi),
            ("landmark-yacht", -96, 114.0, 0),
            ("sea-superyacht", -16, 114.0, Float.pi),
            ("landmark-yacht", 64, 114.0, 0),
            ("sea-catamaran", 144, 114.0, Float.pi),
            ("sea-sailboat", -178, 103.0, 0.3),
            ("sea-catamaran", -104, 103.0, -0.2),
            ("sea-fishing-boat", -28, 103.0, 0.15),
            ("sea-jetski", -6, 102.5, -0.4),
            ("sea-sailboat", 58, 103.0, 0.25),
            ("sea-jetski", 138, 102.5, 0.5),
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
        let promenade = CityMap.promenade
        guard origin.z + CityMap.chunkSize > promenade.minZ
                && origin.z < CityMap.ocean.maxZ else { return }
        let catalog = CityAssetCatalog.shared
        var x = origin.x + 12
        while x < origin.x + CityMap.chunkSize {
            if !isNearCrossStreet(x, margin: 11.0) {
                addPalm(
                    to: holder, origin: origin,
                    world: SIMD3<Float>(x, 0, 166.0), bank: bank)
            }
            // Beach cabanas & umbrella sets along the sand
            if catalog.exists("beach-umbrella-set") && contains(origin: origin, x: x, z: 175) {
                upgradeWithUSDZ(
                    named: "beach-umbrella-set",
                    into: holder,
                    at: SIMD3<Float>(x - origin.x, 0, 175 - origin.z),
                    yaw: Float(abs(Int(x)) % 4) * 0.4,
                    replacing: [])
            }
            x += 18
        }

        // Signature beachfront, boardwalk, harbor & coastal ocean landmarks (cruise ship sails far offshore in makeSkyline)
        let coastalItems: [(String, Float, Float, Float)] = [
            ("landmark-pier", 0, 182, 0),
            ("landmark-ferris-wheel", 38, 166, 0),
            ("beach-lifeguard-tower", -36, 174, 0),
            ("beach-lifeguard-tower", 78, 174, 0),
            ("beach-tiki-bar", -18, 166, 0),
            ("beach-cabana", -58, 174, 0),
            ("beach-volleyball", 58, 176, 0),
            ("harbor-lighthouse", -148, 184, 0),
            ("harbor-clubhouse", -118, 166, 0),
            ("landmark-yacht", -48, 202, Float.pi * 0.5),
            ("sea-superyacht", 64, 208, -Float.pi * 0.5),
            ("sea-sailboat", 18, 198, 0.8),
            ("sea-ferry-boat", -104, 204, Float.pi * 0.4),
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

    private static func addSignposts(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let signs: [(title: String, pos: SIMD3<Float>, yaw: Float, pink: Bool)] = [
            ("VELVET CLUB", SIMD3<Float>(-3, 4.9, -9.6), 0, true),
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
            ("SUNSET CAFE", SIMD3<Float>(-52, 4.4, -124.0), 0, false),
            ("VELVET BISTRO", SIMD3<Float>(4, 4.4, -131.5), 0, true),
            ("VELVET BURGER", SIMD3<Float>(58, 4.4, -124.0), 0, false),
            ("VELVET ARENA", SIMD3<Float>(176, 6.2, -88.0), Float.pi, true),
        ]
        for sign in signs {
            guard contains(origin: origin, x: sign.pos.x, z: sign.pos.z) else { continue }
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
        }
    }

    static func addLamp(
        to holder: Entity,
        origin: SIMD3<Float>,
        world: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let local = SIMD3<Float>(
            world.x - origin.x, 0, world.z - origin.z)
        let catalog = CityAssetCatalog.shared
        let lampAsset = catalog.exists("city-lamp-banner") ? "city-lamp-banner" : "city-lamp"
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
            at: SIMD3<Float>(local.x, 2.6, local.z),
            name: "lampPole")
        let head = bank.entity(
            mesh: bank.box(SIMD3<Float>(0.36, 0.16, 0.36)),
            material: bank.lampGlow,
            at: SIMD3<Float>(local.x, 5.28, local.z),
            name: "StreetLampHeads")
        holder.addChild(pole)
        holder.addChild(head)
    }

    static func addPalm(
        to holder: Entity,
        origin: SIMD3<Float>,
        world: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        guard contains(origin: origin, x: world.x, z: world.z) else { return }
        let localX = world.x - origin.x
        let localZ = world.z - origin.z
        let catalog = CityAssetCatalog.shared
        let seed = Int(world.x * 19) ^ Int(world.z * 37)
        let palmAsset = catalog.pick(from: catalog.parkPalms, seed: seed)
            ?? (catalog.exists("city-palm-tall") ? "city-palm-tall" : "city-palm")
        if catalog.exists(palmAsset) {
            upgradeWithUSDZ(
                named: palmAsset,
                into: holder,
                at: SIMD3<Float>(localX, 0, localZ),
                yaw: Float(abs(Int(world.x * 7 + world.z * 3)) % 6),
                replacing: [])
            return
        }
        let trunk = bank.entity(
            mesh: bank.cylinder(height: 4.4, radius: 0.16),
            material: bank.bark,
            at: SIMD3<Float>(localX, 2.2, localZ),
            name: "palmTrunk")
        let crown = bank.entity(
            mesh: bank.cylinder(height: 0.35, radius: 1.35),
            material: bank.foliage,
            at: SIMD3<Float>(localX, 4.45, localZ),
            name: "palmCrown")
        holder.addChild(trunk)
        holder.addChild(crown)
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
        let benchAsset = catalog.exists("prop-bench-modern") ? "prop-bench-modern" : "city-bench"
        if catalog.exists(benchAsset) {
            upgradeWithUSDZ(
                named: benchAsset,
                into: holder,
                at: local,
                replacing: [])
            return
        }
        let fallback = bank.entity(
            mesh: bank.box(SIMD3<Float>(1.8, 0.38, 0.48)),
            material: bank.bark,
            at: SIMD3<Float>(local.x, 0.22, local.z),
            name: "plazaBench")
        holder.addChild(fallback)
    }

    private static func upgradeWithUSDZ(
        named assetName: String,
        into holder: Entity,
        at local: SIMD3<Float>,
        yaw: Float = 0,
        fitFootprint: SIMD2<Float>? = nil,
        heightBoost: Float = 1.0,
        replacing fallbacks: [Entity]
    ) {
        guard CityAssetCatalog.shared.exists(assetName) else {
            return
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
                        ? max(0.35, min(1.0, min(limit.x / ex, limit.y / ez)))
                        : 1.0
                    let sY: Float = max(sXZ, 1.0) * heightBoost
                    clone.scale = clone.scale * SIMD3<Float>(sXZ, sY, sXZ)
                    if b.min.y.isFinite && abs(b.min.y) > 0.02 {
                        placed.y -= b.min.y * sY
                    }
                }
            } else if heightBoost != 1.0 {
                let b = clone.visualBounds(relativeTo: nil)
                clone.scale = clone.scale * SIMD3<Float>(1, heightBoost, 1)
                if b.min.y.isFinite && abs(b.min.y) > 0.02 {
                    placed.y -= b.min.y * heightBoost
                }
            }
            clone.position = placed
            clone.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
            holder.addChild(clone)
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
