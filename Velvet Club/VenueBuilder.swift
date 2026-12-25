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
        if full {
            addFurniture(to: holder, origin: origin, bank: bank)
            addVenues(to: holder, origin: origin, bank: bank)
            addPark(to: holder, origin: origin, bank: bank)
            addDiningCourt(to: holder, origin: origin, bank: bank)
            addArena(to: holder, origin: origin, bank: bank)
            addClubForecourt(to: holder, origin: origin, bank: bank)
            addBeachfront(to: holder, origin: origin, bank: bank)
            addSignposts(to: holder, origin: origin, bank: bank)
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
        let tile: Float = 8
        var z: Float = 0
        while z < CityMap.chunkSize {
            var x: Float = 0
            while x < CityMap.chunkSize {
                let wx = origin.x + x + tile * 0.5
                let wz = origin.z + z + tile * 0.5
                let local = SIMD3<Float>(
                    x + tile * 0.5, 0, z + tile * 0.5)
                if CityMap.isOcean(x: wx, z: wz) {
                    holder.addChild(bank.entity(
                        mesh: bank.plane(width: tile, depth: tile),
                        material: bank.water,
                        at: SIMD3<Float>(local.x, 0.01, local.z),
                        name: "oceanTile"))
                } else if CityMap.isBeach(x: wx, z: wz) {
                    holder.addChild(bank.entity(
                        mesh: bank.plane(width: tile, depth: tile),
                        material: bank.sand,
                        at: SIMD3<Float>(local.x, 0.012, local.z),
                        name: "sandTile"))
                } else if CityMap.isRoad(x: wx, z: wz) {
                    holder.addChild(bank.entity(
                        mesh: bank.plane(width: tile, depth: tile),
                        material: bank.asphalt,
                        at: SIMD3<Float>(local.x, 0.018, local.z),
                        name: "asphaltTile"))
                    if detailed {
                        addLanePaint(
                            to: holder, bank: bank,
                            local: local, worldX: wx, worldZ: wz)
                    }
                } else if CityMap.isPark(x: wx, z: wz) {
                    holder.addChild(bank.entity(
                        mesh: bank.plane(width: tile, depth: tile),
                        material: bank.grass,
                        at: SIMD3<Float>(local.x, 0.014, local.z),
                        name: "parkTile"))
                } else if CityMap.isSidewalk(x: wx, z: wz) {
                    holder.addChild(bank.entity(
                        mesh: bank.plane(width: tile, depth: tile),
                        material: bank.sidewalk,
                        at: SIMD3<Float>(local.x, 0.028, local.z),
                        name: "sidewalkTile"))
                } else {
                    holder.addChild(bank.entity(
                        mesh: bank.plane(width: tile, depth: tile),
                        material: bank.lotPad,
                        at: SIMD3<Float>(local.x, 0.01, local.z),
                        name: "lotTile"))
                }
                x += tile
            }
            z += tile
        }
        if detailed {
            addCurbs(to: holder, origin: origin, bank: bank)
            addCrosswalks(to: holder, origin: origin, bank: bank)
        }
    }

    private static func addLanePaint(
        to holder: Entity,
        bank: CityMeshBank,
        local: SIMD3<Float>,
        worldX: Float,
        worldZ: Float
    ) {
        if CityMap.boulevard.contains(x: worldX, z: worldZ) {
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(3.2, 0.02, 0.16)),
                material: bank.lanePaint,
                at: SIMD3<Float>(local.x, 0.03, local.z),
                name: "laneDash"))
            if abs(worldZ - 10.5) < 0.6 {
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(7.6, 0.018, 0.12)),
                    material: bank.lanePaint,
                    at: SIMD3<Float>(local.x, 0.03, local.z),
                    name: "medianLine"))
            }
        }
    }

    private static func addCurbs(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let curbZ: [Float] = [
            CityMap.boulevard.minZ, CityMap.boulevard.maxZ
        ]
        for z in curbZ {
            guard z >= origin.z && z < origin.z + CityMap.chunkSize
            else { continue }
            let localZ = z - origin.z
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(
                    CityMap.chunkSize, 0.14, 0.28)),
                material: bank.curb,
                at: SIMD3<Float>(
                    CityMap.chunkSize * 0.5, 0.07, localZ),
                name: "raisedCurb"))
        }
    }

    private static func addCrosswalks(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        for centre in CityMap.northSouthCentres {
            let z = CityMap.boulevard.centreZ
            guard centre >= origin.x
                    && centre < origin.x + CityMap.chunkSize,
                  z >= origin.z
                    && z < origin.z + CityMap.chunkSize
            else { continue }
            for stripe in -3...3 {
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(0.42, 0.016, 3.4)),
                    material: bank.lanePaint,
                    at: SIMD3<Float>(
                        centre - origin.x + Float(stripe) * 0.72,
                        0.032,
                        z - origin.z),
                    name: "crosswalkStripe"))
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

        let has3DBuildings =
            Bundle.main.url(forResource: "city-building-a", withExtension: "usdz") != nil
            && Bundle.main.url(forResource: "city-building-b", withExtension: "usdz") != nil
            && Bundle.main.url(forResource: "city-building-c", withExtension: "usdz") != nil

        if has3DBuildings {
            let yaw: Float = (lot.minZ + lot.maxZ) * 0.5 < 0 ? 0 : Float.pi
            let photorealBuildings: [String] = [
                "city-building-d", "city-building-e",
                "city-building-f", "city-building-g", "city-building-h",
                "city-building-i", "city-building-j", "city-building-k",
                "city-building-l", "city-building-m", "city-building-n", "city-building-o",
                "shop-boutique", "shop-jewelry", "shop-lounge", "shop-bakery",
                "shop-gym", "shop-music", "shop-mart", "shop-salon", "shop-bank"
            ].filter {
                Bundle.main.url(forResource: $0, withExtension: "usdz") != nil
            }
            let skyscrapers: [String] = [
                "city-skyscraper-a", "city-skyscraper-b", "city-skyscraper-c",
                "city-skyscraper-d", "city-skyscraper-e", "city-skyscraper-f",
                "city-skyscraper-g", "city-skyscraper-h", "city-skyscraper-i"
            ].filter {
                Bundle.main.url(forResource: $0, withExtension: "usdz") != nil
            }
            if lot.style == .club {
                if Bundle.main.url(forResource: "landmark-velvet-club", withExtension: "usdz") != nil {
                    upgradeWithUSDZ(
                        named: "landmark-velvet-club",
                        into: holder,
                        at: SIMD3<Float>(cx, 0, cz),
                        yaw: yaw,
                        replacing: [])
                } else {
                    let leftPick = photorealBuildings.first ?? "city-building-a"
                    let rightPick = photorealBuildings.last ?? "city-building-b"
                    let picks = [leftPick, "city-building-c", rightPick]
                    let spacing = width / Float(picks.count)
                    let startX = (lot.minX - origin.x) + spacing * 0.5
                    for (i, pick) in picks.enumerated() {
                        let pos = SIMD3<Float>(startX + Float(i) * spacing, 0, cz)
                        upgradeWithUSDZ(
                            named: pick,
                            into: holder,
                            at: pos,
                            yaw: yaw,
                            replacing: [])
                    }
                }
                return
            }

            // Hero landmark overrides by district lot position (auto-activate when pushed).
            let worldCX = (lot.minX + lot.maxX) * 0.5
            let worldCZ = (lot.minZ + lot.maxZ) * 0.5
            let heroLandmark: String?
            if abs(worldCX - 48) < 12 && abs(worldCZ + 20) < 12 {
                heroLandmark = "landmark-mall"
            } else if abs(worldCX + 49) < 12 && abs(worldCZ + 20) < 12 {
                heroLandmark = "landmark-hotel"
            } else if abs(worldCX - 97) < 12 && abs(worldCZ + 20) < 12 {
                heroLandmark = "landmark-cinema"
            } else if abs(worldCX + 98) < 12 && abs(worldCZ + 20) < 12 {
                heroLandmark = "landmark-dealership"
            } else if abs(worldCX - 97) < 12 && abs(worldCZ - 43) < 12 {
                heroLandmark = "landmark-gas-station"
            } else {
                heroLandmark = nil
            }
            if let heroLandmark,
               Bundle.main.url(forResource: heroLandmark, withExtension: "usdz") != nil {
                upgradeWithUSDZ(
                    named: heroLandmark,
                    into: holder,
                    at: SIMD3<Float>(cx, 0, cz),
                    yaw: yaw,
                    replacing: [])
                return
            }

            let variants: [String]
            switch lot.style {
            case .downtown:
                variants = skyscrapers.isEmpty
                    ? ["city-building-c", "city-building-b"]
                    : skyscrapers
            case .brick, .venue:
                variants = photorealBuildings.isEmpty
                    ? ["city-building-b", "city-building-a"]
                    : photorealBuildings
            default:
                if !photorealBuildings.isEmpty {
                    let condo: [String] = Bundle.main.url(forResource: "city-skyscraper-c", withExtension: "usdz") != nil
                        ? ["city-skyscraper-c"] : []
                    variants = photorealBuildings + condo
                } else {
                    variants = ["city-building-a", "city-building-b", "city-building-c"]
                }
            }
            let maxCount = full ? 3 : 2
            let count = max(1, min(maxCount, Int((width / 13.0).rounded(.down))))
            let spacing = width / Float(count)
            let startX = (lot.minX - origin.x) + spacing * 0.5
            let baseIndex = abs(Int(lot.minX) + Int(lot.minZ))
            for i in 0..<count {
                let pick = variants[(baseIndex + i) % variants.count]
                let pos = SIMD3<Float>(startX + Float(i) * spacing, 0, cz)
                upgradeWithUSDZ(
                    named: pick,
                    into: holder,
                    at: pos,
                    yaw: yaw,
                    replacing: [])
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
        let hasHedge = Bundle.main.url(forResource: "city-hedge-wall", withExtension: "usdz") != nil
        let hasBillboard = Bundle.main.url(forResource: "city-billboard", withExtension: "usdz") != nil
        let hasStreetTree = Bundle.main.url(forResource: "city-tree-street", withExtension: "usdz") != nil
        let hasTrafficLight = Bundle.main.url(forResource: "prop-traffic-light", withExtension: "usdz") != nil
        let hasBusStop = Bundle.main.url(forResource: "prop-bus-stop", withExtension: "usdz") != nil
        let hasHydrant = Bundle.main.url(forResource: "prop-hydrant", withExtension: "usdz") != nil

        var x = origin.x + 10
        while x < origin.x + CityMap.chunkSize {
            if !isNearCrossStreet(x, margin: 10.5) {
                for zOff: Float in [3.4, 17.6, -93, 95, 147] {
                    let world = SIMD3<Float>(x, 0, zOff)
                    guard contains(origin: origin, x: world.x, z: world.z)
                    else { continue }
                    addLamp(to: holder, origin: origin, world: world, bank: bank)
                }
            }
            if CityMap.boulevard.contains(
                x: x, z: CityMap.boulevard.centreZ) && !isNearCrossStreet(x, margin: 11.5) {
                // Tall palms framing both boulevard sidewalks (leaving club red carpet clear).
                if abs(x) > 14 {
                    addPalm(
                        to: holder, origin: origin,
                        world: SIMD3<Float>(x + 5, 0, 2.8), bank: bank)
                    if hasStreetTree && (abs(Int(x)) % 36 < 18) {
                        let treeWorld = SIMD3<Float>(x + 5, 0, 18.8)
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
                            world: SIMD3<Float>(x + 5, 0, 18.8), bank: bank)
                    }
                    if hasHydrant && abs(Int(x)) % 36 == 10 {
                        let hw = SIMD3<Float>(x + 2, 0, 3.6)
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
            x += 18
        }

        // Place hedge planter walls flush against building frontage (never floating in sidewalk).
        if hasHedge {
            var hx = origin.x + 4
            while hx < origin.x + CityMap.chunkSize {
                if abs(hx) > 18 && !isNearCrossStreet(hx, margin: 12.0) {
                    for (hz, yaw): (Float, Float) in [(-9.1, 0), (24.4, Float.pi)] {
                        if contains(origin: origin, x: hx, z: hz) {
                            upgradeWithUSDZ(
                                named: "city-hedge-wall",
                                into: holder,
                                at: SIMD3<Float>(hx - origin.x, 0, hz - origin.z),
                                yaw: yaw,
                                replacing: [])
                        }
                    }
                }
                hx += 8
            }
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

        // Bus shelters along Velvet Strip (when bundled).
        if hasBusStop {
            for (bsx, bsz, yaw): (Float, Float, Float) in [
                (38, 19.2, Float.pi), (-38, 19.2, Float.pi),
                (86, 2.2, 0), (-86, 2.2, 0),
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
                (44, 24.5, -Float.pi * 0.72),
                (-44, 24.5, Float.pi * 0.72),
                (118, -3.5, -Float.pi * 0.28),
                (-118, -3.5, Float.pi * 0.28),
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

        if origin.z > 20 && origin.z < 120 {
            addBench(
                to: holder, origin: origin,
                world: SIMD3<Float>(origin.x + 16, 0, 21.4),
                bank: bank)
        }
    }

    private static func addPark(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let centre = CityMap.plazaDanceCentre
        guard contains(origin: origin, x: centre.x, z: centre.z)
        else { return }
        let local = SIMD3<Float>(
            centre.x - origin.x, 0, centre.z - origin.z)
        holder.addChild(bank.entity(
            mesh: bank.plane(width: 18, depth: 4.2),
            material: bank.sidewalk,
            at: SIMD3<Float>(local.x, 0.03, local.z - 18),
            name: "parkPath"))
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
        holder.addChild(bank.entity(
            mesh: bank.cylinder(height: 1.5, radius: 0.2),
            material: bank.metal,
            at: SIMD3<Float>(local.x, 1.15, local.z),
            name: "fountainSpout"))
        for offset: SIMD2<Float> in [
            SIMD2<Float>(-16, -16), SIMD2<Float>(16, -16),
            SIMD2<Float>(-16, 16), SIMD2<Float>(16, 16),
            SIMD2<Float>(-22, 0), SIMD2<Float>(22, 0)
        ] {
            addPalm(
                to: holder, origin: origin,
                world: SIMD3<Float>(
                    centre.x + offset.x, 0, centre.z + offset.y),
                bank: bank)
        }
        for bench: SIMD2<Float> in [
            SIMD2<Float>(-8, -12), SIMD2<Float>(8, -12),
            SIMD2<Float>(-8, 12), SIMD2<Float>(8, 12)
        ] {
            addBench(
                to: holder, origin: origin,
                world: SIMD3<Float>(
                    centre.x + bench.x, 0, centre.z + bench.y),
                bank: bank)
        }
    }

    private static func addDiningCourt(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let court = CityMap.diningCourt
        guard contains(origin: origin, x: court.centreX, z: court.centreZ)
        else { return }
        holder.addChild(bank.entity(
            mesh: bank.plane(width: court.width - 4, depth: court.depth - 4),
            material: bank.plazaStone,
            at: SIMD3<Float>(
                court.centreX - origin.x, 0.03,
                court.centreZ - origin.z),
            name: "diningCourtPad"))
        let tables: [SIMD2<Float>] = [
            SIMD2<Float>(-18, -118), SIMD2<Float>(-8, -118),
            SIMD2<Float>(18, -118), SIMD2<Float>(28, -118),
            SIMD2<Float>(4, -122)
        ]
        let hasCafeTable =
            Bundle.main.url(forResource: "city-cafe-table", withExtension: "usdz") != nil
        for table in tables {
            guard contains(origin: origin, x: table.x, z: table.y)
            else { continue }
            let local = SIMD3<Float>(table.x - origin.x, 0, table.y - origin.z)
            if hasCafeTable {
                upgradeWithUSDZ(
                    named: "city-cafe-table",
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
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(22, 0.12, 8)),
            material: bank.pergola,
            at: SIMD3<Float>(
                court.centreX - origin.x, 3.1,
                court.centreZ - origin.z),
            name: "shadePergola"))
    }

    private static func addVenues(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        for venue in CityMap.venues where venue.id != "arena" {
            guard contains(origin: origin,
                           x: venue.counter.x,
                           z: venue.counter.z) else { continue }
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
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(54, 1.2, 8)),
            material: bank.neonPink,
            at: SIMD3<Float>(local.x, 18.2, local.z + 22),
            name: "arenaMarquee"))
        for tower: SIMD2<Float> in [
            SIMD2<Float>(-38, -22), SIMD2<Float>(32, -22),
            SIMD2<Float>(-38, 20), SIMD2<Float>(32, 20)
        ] {
            holder.addChild(bank.entity(
                mesh: bank.cylinder(height: 18, radius: 0.32),
                material: bank.metal,
                at: SIMD3<Float>(local.x + tower.x, 9, local.z + tower.y),
                name: "floodTower"))
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(2.2, 0.45, 1.0)),
                material: bank.lampGlow,
                at: SIMD3<Float>(
                    local.x + tower.x, 18.1, local.z + tower.y),
                name: "floodHead"))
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
        holder.addChild(bank.entity(
            mesh: bank.plane(width: 10, depth: 8),
            material: bank.redCarpet,
            at: SIMD3<Float>(-origin.x, 0.034, -4 - origin.z),
            name: "clubRedCarpet"))
    }

    private static func addBeachfront(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let promenade = CityMap.promenade
        guard origin.z + CityMap.chunkSize > promenade.minZ
                && origin.z < CityMap.ocean.maxZ else { return }
        var x = origin.x + 12
        while x < origin.x + CityMap.chunkSize {
            addPalm(
                to: holder, origin: origin,
                world: SIMD3<Float>(x, 0, 160), bank: bank)
            x += 16
        }
    }

    private static func addSignposts(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let signs: [(title: String, pos: SIMD3<Float>, yaw: Float, pink: Bool)] = [
            ("VELVET CLUB", SIMD3<Float>(0, 4.9, -8.2), 0, true),
            ("VELVET MALL", SIMD3<Float>(48, 5.2, -9.6), 0, false),
            ("ROYAL HOTEL", SIMD3<Float>(-49, 5.2, -9.6), 0, false),
            ("VELVET CINEMA", SIMD3<Float>(97, 5.2, -9.6), 0, true),
            ("AUTO LUXE", SIMD3<Float>(-98, 5.2, -9.6), 0, false),
            ("PALMS PLAZA", SIMD3<Float>(4, 4.4, 36.2), Float.pi, false),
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

            // Sleek dark obsidian backing board with gold/pink glowing 3D text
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
        let lampAsset = Bundle.main.url(forResource: "city-lamp-banner", withExtension: "usdz") != nil
            ? "city-lamp-banner"
            : "city-lamp"
        if Bundle.main.url(forResource: lampAsset, withExtension: "usdz") != nil {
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
        let palmAsset = Bundle.main.url(forResource: "city-palm-tall", withExtension: "usdz") != nil
            ? "city-palm-tall"
            : "city-palm"
        if Bundle.main.url(forResource: palmAsset, withExtension: "usdz") != nil {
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
        let fallback = bank.entity(
            mesh: bank.box(SIMD3<Float>(1.8, 0.38, 0.48)),
            material: bank.bark,
            at: SIMD3<Float>(local.x, 0.22, local.z),
            name: "plazaBench")
        holder.addChild(fallback)
        upgradeWithUSDZ(
            named: "city-bench",
            into: holder,
            at: local,
            replacing: [fallback])
    }

    private static func upgradeWithUSDZ(
        named assetName: String,
        into holder: Entity,
        at local: SIMD3<Float>,
        yaw: Float = 0,
        replacing fallbacks: [Entity]
    ) {
        guard Bundle.main.url(forResource: assetName, withExtension: "usdz") != nil else {
            return
        }
        Task { @MainActor in
            guard holder.parent != nil,
                  let clone = await AssetLoader.loadRigidClone(named: assetName),
                  holder.parent != nil else { return }
            clone.position = local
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
