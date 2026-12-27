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
        addLots(to: holder, origin: origin, bank: bank, full: full)
        addStripDressing(to: holder, origin: origin,
                         bank: bank, full: full)
        addMiamiDressing(to: holder, origin: origin,
                         bank: bank, full: full)
        addCanalMarina(to: holder, origin: origin, bank: bank, full: full)
        if full {
            if VelvetPackStore.flag(
                "venue.furnitureEnabled", true) {
                addFurniture(to: holder, origin: origin, bank: bank)
            }
            addVenues(to: holder, origin: origin, bank: bank)
            addPark(to: holder, origin: origin, bank: bank)
            addDiningCourt(to: holder, origin: origin, bank: bank)
            addArena(to: holder, origin: origin, bank: bank)
            addClubForecourt(to: holder, origin: origin, bank: bank)
            addBeachfront(to: holder, origin: origin, bank: bank)
            if VelvetPackStore.flag(
                "venue.signpostsEnabled", true) {
                addSignposts(to: holder, origin: origin, bank: bank)
            }
        } else {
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
        let tile: Float = Float(VelvetPackStore.number("venue.groundTileSize", 8))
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
            // Gerstner waves + refractive clearcoat PBR +
            // caustics layer (reels 6, 7, 11). One animated
            // surface per chunk, updated from the game loop.
            holder.addChild(GerstnerWater.makeSurface(
                centre: SIMD3<Float>(
                    (cx1 + cx2) * 0.5 - origin.x, 0.02,
                    (cz1 + cz2) * 0.5 - origin.z),
                width: cx2 - cx1, depth: cz2 - cz1,
                name: "biscayneCanalWater"))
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
                let nextZ = min(rz2, segZ + Float(VelvetPackStore.number("venue.roadSegmentLength", 8.0)))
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
                let nextX = min(rx2, segX + Float(VelvetPackStore.number("venue.roadSegmentLength", 8.0)))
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
                    let nx = min(sx2, cx + Float(VelvetPackStore.number("venue.sidewalkTileSize", 4.0)))
                    var cz = bz1
                    while cz < bz2 {
                        let nz = min(bz2, cz + Float(VelvetPackStore.number("venue.sidewalkTileSize", 4.0)))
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

        addCrosswalks(to: holder, origin: origin, bank: bank)
        if detailed {
            addBoulevardMarkings(to: holder, origin: origin, bank: bank)
            addCurbs(to: holder, origin: origin, bank: bank)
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
        // Mid-block crossings at the venue frontages
        // (club, hotel, mall, cinema) so the strip
        // reads like the reference video from spawn,
        // not only at the far intersections.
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
                            cx - origin.x, 0.025, sz - origin.z),
                        name: "crosswalkStripe"))
                }
                sz += 1.05
            }
        }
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
                    heightBoost: Float(VelvetPackStore.number("venue.heroHeightBoost", 1.15)),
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
                                heightBoost: Float(VelvetPackStore.number("venue.wingHeightBoost", 1.18)),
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
            // districtDefs by lot style, then street:
            // lightScale multiplies height boost,
            // propDensity scales buildings per lot.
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
            switch lot.style {
            case .downtown:
                pool = catalog.miamiSkyscrapers.isEmpty ? catalog.buildings : catalog.miamiSkyscrapers
                heightBoost = Float(VelvetPackStore.number("venue.heightBoostDowntown", 1.32)) * districtLight
            case .brick, .venue:
                pool = catalog.miamiArtDeco.isEmpty ? catalog.buildings : catalog.miamiArtDeco
                heightBoost = Float(VelvetPackStore.number("venue.heightBoostBrick", 1.10)) * districtLight
            default:
                if worldCZ > 118 && !catalog.miamiVillas.isEmpty {
                    pool = catalog.miamiVillas
                    heightBoost = Float(VelvetPackStore.number("venue.heightBoostVilla", 1.05)) * districtLight
                } else {
                    pool = catalog.miamiArtDeco.isEmpty ? catalog.buildings : catalog.miamiArtDeco
                    heightBoost = Float(VelvetPackStore.number("venue.heightBoostDefault", 1.12)) * districtLight
                }
            }

            let isDeepWaterfront = lot.style == .downtown && depth >= 36
            let authoredMax = full
                ? Int(VelvetPackStore.number("venue.maxBuildingsPerLot", 3))
                : Int(VelvetPackStore.number("venue.maxShellBuildingsPerLot", 2))
            let maxCount = max(1, Int(
                (Float(authoredMax) * districtDensity).rounded()))
            let count = max(1, min(maxCount, Int((width / Float(VelvetPackStore.number("venue.buildingSlotWidth", 15.0))).rounded(.down))))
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
            if full && VelvetPackStore.flag("venue.muralsEnabled", true) && lot.style == .downtown && width >= 28 && worldCZ > -90 && worldCZ < 80 {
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
            x += max(1, Float(VelvetPackStore.number("venue.furnitureSpacing", 11))
                / max(Float(VelvetPackStore.number(
                    "district.street.propDensity", 1)), 0.05))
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
            hx += max(1, Float(VelvetPackStore.number("venue.hedgeSpacing", 8))
                / max(Float(VelvetPackStore.number(
                    "district.street.propDensity", 1)), 0.05))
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
                registerDisc(
                    holder: holder,
                    worldCentre: SIMD2<Float>(
                        origin.x + local.x,
                        origin.z + local.z),
                    radius: 3.2)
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
                registerDisc(
                    holder: holder,
                    worldCentre: SIMD2<Float>(table.x, table.y),
                    radius: 0.85)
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
            let shopAsset: String = {
                if let asset = VelvetPackStore.config
                    .venueDefs[venue.id]?.asset, !asset.isEmpty {
                    return asset
                }
                return VelvetPackStore.text(
                    "venue.\(venue.id).asset",
                    "shop-\(venue.id)")
            }()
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
            registerBox(
                holder: holder,
                worldCentre: SIMD2<Float>(
                    venue.counter.x, venue.counter.z),
                width: 4.6, depth: 1.1)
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
        if CityAssetCatalog.shared.exists(VelvetPackStore.text("venue.arena.asset", "landmark-stadium")) {
            upgradeWithUSDZ(
                named: VelvetPackStore.text("venue.arena.asset", "landmark-stadium"),
                into: holder,
                at: local,
                yaw: Float.pi,
                replacing: [])
        } else {
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(54, 1.2, 8)),
                material: bank.neonPink,
                at: SIMD3<Float>(local.x, 18.2, local.z + 22),
                name: "arenaMarquee"))
        }
        holder.addChild(bank.entity(
            mesh: bank.plane(width: 72, depth: 38),
            material: bank.plazaStone,
            at: SIMD3<Float>(176 - origin.x, 0.024, -82 - origin.z),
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

        // Signals on all four corners of every
        // boulevard intersection.
        if VelvetPackStore.flag("strip.signalsEnabled", true) {
            let signalAsset = catalog.exists(
                "prop-traffic-signal")
                ? "prop-traffic-signal"
                : (catalog.exists("prop-traffic-light")
                    ? "prop-traffic-light" : nil)
            for roadX in CityMap.northSouthCentres {
                let corners: [(Float, Float, Float)] = [
                    (roadX - 8.6, b.minZ - 0.8, 0),
                    (roadX + 8.6, b.minZ - 0.8, 0),
                    (roadX - 8.6, b.maxZ + 0.8, Float.pi),
                    (roadX + 8.6, b.maxZ + 0.8, Float.pi)
                ]
                for (tx, tz, yaw) in corners {
                    guard contains(origin: origin, x: tx, z: tz)
                    else { continue }
                    let local = SIMD3<Float>(
                        tx - origin.x, 0, tz - origin.z)
                    if let signalAsset {
                        upgradeWithUSDZ(
                            named: signalAsset,
                            into: holder, at: local,
                            yaw: yaw, replacing: [])
                    } else {
                        addProceduralSignal(
                            to: holder, origin: origin,
                            world: SIMD3<Float>(tx, 0, tz),
                            yaw: yaw, bank: bank)
                    }
                }
            }
        }

        // Ferris wheel closing the east vista of the
        // strip, clear of the last lots (x > 224).
        if VelvetPackStore.flag("ferris.enabled", true),
           catalog.exists("landmark-ferris-wheel") {
            let fx = Float(VelvetPackStore.number(
                "ferris.x", 242))
            let fz = Float(VelvetPackStore.number(
                "ferris.z", 44))
            if contains(origin: origin, x: fx, z: fz) {
                let fit = Float(VelvetPackStore.number(
                    "ferris.fitFootprint", 32))
                upgradeWithUSDZ(
                    named: "landmark-ferris-wheel",
                    into: holder,
                    at: SIMD3<Float>(
                        fx - origin.x, 0, fz - origin.z),
                    yaw: Float(VelvetPackStore.number(
                        "ferris.yaw", -Double.pi / 2)),
                    fitFootprint: SIMD2<Float>(fit, fit),
                    replacing: [])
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
            var mx: Float = -228
            while mx <= 228 {
                if !isNearCrossStreet(mx, margin: 13) {
                    coneSpots.append(SIMD2<Float>(
                        mx, b.centreZ))
                }
                mx += Float(VelvetPackStore.number(
                    "strip.coneMedianSpacing", 24))
            }
            for spot in coneSpots {
                guard contains(
                    origin: origin, x: spot.x, z: spot.y)
                else { continue }
                let local = SIMD3<Float>(
                    spot.x - origin.x, 0, spot.y - origin.z)
                if let coneAsset {
                    upgradeWithUSDZ(
                        named: coneAsset, into: holder,
                        at: local, replacing: [])
                } else {
                    addProceduralCone(
                        to: holder, origin: origin,
                        world: SIMD3<Float>(spot.x, 0, spot.y),
                        bank: bank)
                }
            }
        }

        // Neon storefronts along both frontages:
        // glass band plus a coloured neon strip,
        // clear of cross streets, the club forecourt
        // and the park opening.
        if VelvetPackStore.flag(
            "strip.storefrontsEnabled", true) {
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

    /// Pole plus lit red/yellow/green head, used only
    /// when no signal USDZ is bundled or downloaded,
    /// so intersections are never bare.
    private static func addProceduralSignal(
        to holder: Entity,
        origin: SIMD3<Float>,
        world: SIMD3<Float>,
        yaw: Float,
        bank: CityMeshBank
    ) {
        let root = Entity()
        root.name = "trafficSignal"
        root.position = SIMD3<Float>(
            world.x - origin.x, 0, world.z - origin.z)
        root.orientation = simd_quatf(
            angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        root.addChild(bank.entity(
            mesh: bank.cylinder(height: 4.6, radius: 0.09),
            material: bank.metal,
            at: SIMD3<Float>(0, 2.3, 0),
            name: "signalPole"))
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(0.44, 1.16, 0.30)),
            material: bank.railing,
            at: SIMD3<Float>(0, 4.15, 0),
            name: "signalHead"))
        let lamps = [bank.signalRed, bank.signalYellow,
                     bank.signalGreen]
        for (i, lamp) in lamps.enumerated() {
            let disc = bank.entity(
                mesh: bank.cylinder(
                    height: 0.06, radius: 0.13),
                material: lamp,
                at: SIMD3<Float>(
                    0, 4.52 - Float(i) * 0.37, 0.17),
                name: "signalLamp")
            disc.orientation = simd_quatf(
                angle: Float.pi / 2,
                axis: SIMD3<Float>(1, 0, 0))
            root.addChild(disc)
        }
        holder.addChild(root)
        registerDisc(
            holder: holder,
            worldCentre: SIMD2<Float>(world.x, world.z),
            radius: Float(VelvetPackStore.number(
                "collision.signalRadius", 0.32)))
    }

    private static func addProceduralCone(
        to holder: Entity,
        origin: SIMD3<Float>,
        world: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let local = SIMD3<Float>(
            world.x - origin.x, 0, world.z - origin.z)
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(0.38, 0.05, 0.38)),
            material: bank.coneOrange,
            at: SIMD3<Float>(local.x, 0.025, local.z),
            name: "trafficConeBase"))
        holder.addChild(bank.entity(
            mesh: bank.cylinder(height: 0.58, radius: 0.17),
            material: bank.coneOrange,
            at: SIMD3<Float>(local.x, 0.32, local.z),
            name: "trafficCone"))
        holder.addChild(bank.entity(
            mesh: bank.cylinder(height: 0.13, radius: 0.185),
            material: bank.lanePaint,
            at: SIMD3<Float>(local.x, 0.36, local.z),
            name: "trafficConeBand"))
        registerDisc(
            holder: holder,
            worldCentre: SIMD2<Float>(world.x, world.z),
            radius: Float(VelvetPackStore.number(
                "collision.coneRadius", 0.22)))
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
            // No ground collider: the sign board hangs
            // at y 5 with no pole mesh, so a disc here
            // blocked empty pavement invisibly.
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
        registerDisc(
            holder: holder,
            worldCentre: SIMD2<Float>(world.x, world.z),
            radius: Float(VelvetPackStore.number(
                "collision.treeRadius", 0.55)))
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
        registerBox(
            holder: holder,
            worldCentre: SIMD2<Float>(world.x, world.z),
            width: 1.8, depth: 0.55)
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
            "miami.decoTrimEnabled", true) {
            addMiamiDecoTrim(to: holder, origin: origin,
                             bank: bank, full: full)
        }
        if VelvetPackStore.flag(
            "miami.neonBoardsEnabled", true) {
            addMiamiNeonBoards(to: holder, origin: origin,
                               bank: bank)
        }
        if full && VelvetPackStore.flag(
            "miami.awningsEnabled", true) {
            addMiamiAwnings(to: holder, origin: origin,
                            bank: bank)
        }
        if full && VelvetPackStore.flag(
            "miami.stringLightsEnabled", true) {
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
        if VelvetPackStore.flag(
            "miami.skylineEnabled", true) {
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
        // Beach: umbrellas, lifeguard chairs, boards.
        for x in miamiLattice(spacing: 36, offset: 8) {
            place("prop-miami-beach-umbrella", x, 174,
                  x * 0.37)
            place("prop-miami-surfboard", x + 9, 168,
                  0.4)
        }
        for x in miamiLattice(spacing: 72, offset: 20) {
            place("prop-miami-lifeguard-chair", x, 170,
                  Float.pi)
        }
        // Promenade palms between string lights.
        for x in miamiLattice(spacing: 48, offset: 16) {
            place("prop-miami-palm-tree", x, 161, x)
        }
        // Strip sidewalks: benches, planters, cafe
        // sets and lamps clear of cross streets.
        for x in miamiLattice(spacing: 44, offset: 4)
        where !isNearCrossStreet(x, margin: 10) {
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
         (z: 31.6, facing: -1, skipMin: -54, skipMax: 16)]
    }

    /// World-x lattice across the whole map; callers
    /// filter with contains() so chunks seam cleanly.
    private static func miamiLattice(
        spacing: Float, offset: Float
    ) -> [Float] {
        var xs: [Float] = []
        var x: Float = -256 + offset
        while x <= 256 {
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
    private static func addMiamiBeachProps(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        full: Bool
    ) {
        let catalog = CityAssetCatalog.shared
        if !catalog.exists("beach-lifeguard-tower") {
            for (i, spot) in [(-36, 174), (78, 174)]
                .enumerated() {
                let wx = Float(spot.0)
                let wz = Float(spot.1)
                guard contains(origin: origin,
                               x: wx, z: wz)
                else { continue }
                let lx = wx - origin.x
                let lz = wz - origin.z
                for side: Float in [-1, 1] {
                    holder.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(
                            0.18, 2.6, 1.6)),
                        material: miamiPastel(bank, i),
                        at: SIMD3<Float>(
                            lx + side * 1.0, 1.3, lz),
                        name: "miamiLifeguardLeg"))
                }
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(
                        2.6, 0.18, 2.0)),
                    material: bank.lanePaint,
                    at: SIMD3<Float>(lx, 2.65, lz),
                    name: "miamiLifeguardDeck"))
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(
                        2.3, 1.7, 1.8)),
                    material: miamiPastel(bank, i + 1),
                    at: SIMD3<Float>(lx, 3.6, lz),
                    name: "miamiLifeguardHut"))
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(
                        2.34, 0.55, 0.08)),
                    material: bank.storefront,
                    at: SIMD3<Float>(lx, 3.85, lz - 0.92),
                    name: "miamiLifeguardWindow"))
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(
                        1.8, 0.4, 0.08)),
                    material: bank.neonPink,
                    at: SIMD3<Float>(lx, 3.05, lz - 0.96),
                    name: "miamiLifeguardSign"))
                let roof = bank.entity(
                    mesh: bank.box(SIMD3<Float>(
                        2.9, 0.16, 2.3)),
                    material: miamiPastel(bank, i + 3),
                    at: SIMD3<Float>(lx, 4.62, lz),
                    name: "miamiLifeguardRoof")
                roof.orientation = simd_quatf(
                    angle: 0.18, axis: SIMD3<Float>(1, 0, 0))
                holder.addChild(roof)
                let ramp = bank.entity(
                    mesh: bank.box(SIMD3<Float>(
                        0.9, 0.12, 3.2)),
                    material: bank.lanePaint,
                    at: SIMD3<Float>(lx, 1.3, lz + 2.2),
                    name: "miamiLifeguardRamp")
                ramp.orientation = simd_quatf(
                    angle: -0.62,
                    axis: SIMD3<Float>(1, 0, 0))
                holder.addChild(ramp)
                registerBox(
                    holder: holder,
                    worldCentre: SIMD2<Float>(wx, wz + 1.1),
                    width: 2.6, depth: 4.2)
            }
        }
        guard full else { return }
        if !catalog.exists("beach-umbrella-set") {
            let spacing = min(40, max(16, Float(
                VelvetPackStore.number(
                    "miami.beachPropSpacing", 24))))
            for cx in miamiLattice(
                spacing: spacing, offset: 0) {
                guard contains(origin: origin,
                               x: cx, z: 176.5),
                      !isNearCrossStreet(cx, margin: 11),
                      abs(cx + 36) > 8, abs(cx - 78) > 8,
                      abs(cx) > 10, abs(cx - 58) > 8
                else { continue }
                let index = Int((cx + 256) / spacing)
                let lx = cx - origin.x
                let lz: Float = 176.5 - origin.z
                holder.addChild(bank.entity(
                    mesh: bank.cylinder(
                        height: 2.2, radius: 0.05),
                    material: bank.metal,
                    at: SIMD3<Float>(lx, 1.1, lz),
                    name: "miamiUmbrellaPole"))
                holder.addChild(bank.entity(
                    mesh: bank.cylinder(
                        height: 0.22, radius: 1.7),
                    material: miamiPastel(bank, index),
                    at: SIMD3<Float>(lx, 2.25, lz),
                    name: "miamiUmbrellaCanopy"))
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(
                        1.0, 0.04, 2.0)),
                    material: miamiPastel(bank, index + 2),
                    at: SIMD3<Float>(lx + 1.4, 0.06, lz),
                    name: "miamiBeachTowel"))
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(
                        1.0, 0.045, 0.35)),
                    material: bank.lanePaint,
                    at: SIMD3<Float>(lx + 1.4, 0.065, lz),
                    name: "miamiBeachTowelStripe"))
                registerDisc(
                    holder: holder,
                    worldCentre: SIMD2<Float>(cx, 176.5),
                    radius: 0.22)
            }
        }
        // Surfboard rack leaning on the promenade edge.
        for cx in miamiLattice(spacing: 40, offset: 20) {
            guard contains(origin: origin, x: cx, z: 167.2),
                  !isNearCrossStreet(cx, margin: 11)
            else { continue }
            let index = Int((cx + 256) / 40)
            let lx = cx - origin.x
            let lz: Float = 167.2 - origin.z
            for (i, side) in [Float(-0.45), Float(0.45)]
                .enumerated() {
                let board = bank.entity(
                    mesh: bank.box(SIMD3<Float>(
                        0.58, 2.3, 0.09)),
                    material: miamiPastel(
                        bank, index + i * 2),
                    at: SIMD3<Float>(
                        lx + side, 1.05, lz),
                    name: "miamiSurfboard")
                board.orientation = simd_quatf(
                    angle: -0.28,
                    axis: SIMD3<Float>(1, 0, 0))
                holder.addChild(board)
                let stripe = bank.entity(
                    mesh: bank.box(SIMD3<Float>(
                        0.58, 0.3, 0.10)),
                    material: bank.lanePaint,
                    at: SIMD3<Float>(
                        lx + side, 1.55, lz - 0.14),
                    name: "miamiSurfboardStripe")
                stripe.orientation = simd_quatf(
                    angle: -0.28,
                    axis: SIMD3<Float>(1, 0, 0))
                holder.addChild(stripe)
            }
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(
                    1.6, 0.08, 0.08)),
                material: bank.metal,
                at: SIMD3<Float>(lx, 0.55, lz + 0.28),
                name: "miamiSurfboardRack"))
            registerBox(
                holder: holder,
                worldCentre: SIMD2<Float>(cx, 167.2),
                width: 1.6, depth: 0.7)
        }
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
        let heightScale = min(1.6, max(0.6, Float(
            VelvetPackStore.number(
                "miami.skylineHeightScale", 1))))
        let towers: [(x: Float, z: Float, h: Float)] = [
            (x: 246, z: -52, h: 44),
            (x: 246, z: 76, h: 34),
            (x: -246, z: -52, h: 38),
            (x: -246, z: 76, h: 46)
        ]
        for tower in towers {
            guard contains(origin: origin,
                           x: tower.x, z: tower.z)
            else { continue }
            let h = tower.h * heightScale
            let lx = tower.x - origin.x
            let lz = tower.z - origin.z
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(16, h, 16)),
                material: bank.facadeGlass,
                at: SIMD3<Float>(lx, h * 0.5, lz),
                name: "miamiSkylineTower"))
            for bandY in [h * 0.38, h * 0.72] {
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(
                        16.2, 1.1, 16.2)),
                    material: bank.windowGlow,
                    at: SIMD3<Float>(lx, bandY, lz),
                    name: "miamiSkylineWindowBand"))
            }
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(10, 2.2, 10)),
                material: bank.facadeCool,
                at: SIMD3<Float>(lx, h + 1.1, lz),
                name: "miamiSkylineCrown"))
            registerBox(
                holder: holder,
                worldCentre: SIMD2<Float>(
                    tower.x, tower.z),
                width: 16, depth: 16)
        }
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
        } else if name.contains("hedge")
                    || name.contains("planter")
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
        if fitFootprint == nil {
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
