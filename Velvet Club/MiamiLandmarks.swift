//
//  MiamiLandmarks.swift
//  Velvet City
//
//  District-specific real-Miami architectural dressing streamed
//  per 160 m chunk:
//    - MacArthur Causeway I-395 overhead green highway gantries
//      and coastal causeway streetlamps across Biscayne Bay
//    - South Beach Art Deco Welcome Arch & Ocean Drive neon hotel
//      blade signs facing Lummus Park and the Atlantic Ocean
//    - Bayfront Park Waterfront Amphitheater Stage
//    - Brickell Avenue palm medians & illuminated tower podiums
//    - Wynwood Walls vibrant street-art mural gallery panels
//    - Star & Watson Island private bayfront yacht piers
//
//  Every mesh uses shared CityMeshBank resources and zero force
//  unwraps so streaming stays smooth at 60 FPS on iPhone.
//

import Foundation
import RealityKit
import UIKit
import simd

@MainActor
enum MiamiLandmarks {

    static func buildChunk(
        holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        full: Bool
    ) {
        addCausewayGantriesAndLamps(to: holder, origin: origin, bank: bank, full: full)
        addSouthBeachWelcomeArch(to: holder, origin: origin, bank: bank)
        addBayfrontAmphitheater(to: holder, origin: origin, bank: bank)
        if full {
            addOceanDriveDecoStrip(to: holder, origin: origin, bank: bank)
            addBrickellBoulevardDressing(to: holder, origin: origin, bank: bank)
            addWynwoodMurals(to: holder, origin: origin, bank: bank)
            addIslandPiers(to: holder, origin: origin, bank: bank)
        }
    }

    // MARK: - MacArthur I-395 & Venetian Causeway Gantries + Lamps

    private static func addCausewayGantriesAndLamps(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        full: Bool
    ) {
        let minX = origin.x
        let maxX = origin.x + CityMap.chunkSize
        let minZ = origin.z
        let maxZ = origin.z + CityMap.chunkSize

        // Overhead Florida I-395 green truss gantries spanning MacArthur Causeway (z = 10.5)
        let gantryXs: [Float] = [252, 760, 1240, 1446]
        let roadZ: Float = CityMap.boulevard.centreZ
        if roadZ >= minZ - 12 && roadZ <= maxZ + 12 {
            var greenSign = PhysicallyBasedMaterial()
            greenSign.baseColor = .init(tint: UIColor(red: 0.04, green: 0.42, blue: 0.22, alpha: 1))
            greenSign.roughness = .init(floatLiteral: 0.35)
            greenSign.metallic = .init(floatLiteral: 0.05)
            greenSign.emissiveColor = .init(color: UIColor(red: 0.06, green: 0.55, blue: 0.30, alpha: 1))
            greenSign.emissiveIntensity = 0.65

            var steel = PhysicallyBasedMaterial()
            steel.baseColor = .init(tint: UIColor(white: 0.72, alpha: 1))
            steel.roughness = .init(floatLiteral: 0.38)
            steel.metallic = .init(floatLiteral: 0.85)

            for gx in gantryXs {
                guard contains(origin: origin, x: gx, z: roadZ) else { continue }
                let lx = gx - origin.x
                let lz = roadZ - origin.z
                // Twin steel portal columns outside both curbs (span 17.6 m clear of all 4 lanes)
                for side: Float in [-1, 1] {
                    let colZ = lz + side * 8.8
                    holder.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(0.55, 8.2, 0.55)),
                        material: steel,
                        at: SIMD3<Float>(lx, 4.1, colZ),
                        name: "i395GantryPost"))
                    registerBox(
                        holder: holder,
                        worldCentre: SIMD2<Float>(gx, roadZ + side * 8.8),
                        width: 0.7, depth: 0.7)
                }
                // Overhead horizontal truss beam
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(0.48, 0.62, 18.2)),
                    material: steel,
                    at: SIMD3<Float>(lx, 7.8, lz),
                    name: "i395GantryTruss"))
                // Two highway green directional boards (Eastbound & Westbound faces)
                for offsetZ: Float in [-3.4, 3.4] {
                    holder.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(0.24, 2.2, 5.8)),
                        material: greenSign,
                        at: SIMD3<Float>(lx, 7.6, lz + offsetZ),
                        name: "i395SignBoard"))
                    // Crisp reflective white border bar
                    holder.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(0.28, 0.12, 5.6)),
                        material: bank.lanePaint,
                        at: SIMD3<Float>(lx, 8.6, lz + offsetZ),
                        name: "i395SignTrim"))
                    holder.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(0.28, 0.12, 5.6)),
                        material: bank.lanePaint,
                        at: SIMD3<Float>(lx, 6.6, lz + offsetZ),
                        name: "i395SignTrim"))
                }
            }
        }

        // Causeway coastal streetlamps along both MacArthur I-395 (z=10.5) & Venetian (z=-454)
        guard full else { return }
        let causewayZs: [Float] = [CityMap.boulevard.centreZ, -454.0]
        var poleMat = PhysicallyBasedMaterial()
        poleMat.baseColor = .init(tint: UIColor(white: 0.84, alpha: 1))
        poleMat.roughness = .init(floatLiteral: 0.34)
        poleMat.metallic = .init(floatLiteral: 0.72)

        for cz in causewayZs {
            guard cz >= minZ - 14 && cz <= maxZ + 14 else { continue }
            let startX = max(260, floor(minX / 40) * 40)
            let endX = min(1450, maxX)
            var x = startX
            while x <= endX {
                if contains(origin: origin, x: x, z: cz) {
                    let lx = x - origin.x
                    let lz = cz - origin.z
                    for side: Float in [-1, 1] {
                        let poleZ = lz + side * 9.8
                        holder.addChild(bank.entity(
                            mesh: bank.box(SIMD3<Float>(0.22, 6.8, 0.22)),
                            material: poleMat,
                            at: SIMD3<Float>(lx, 3.4, poleZ),
                            name: "causewayLampPole"))
                        holder.addChild(bank.entity(
                            mesh: bank.box(SIMD3<Float>(0.24, 0.18, 1.8)),
                            material: poleMat,
                            at: SIMD3<Float>(lx, 6.75, poleZ - side * 0.8),
                            name: "causewayLampArm"))
                        holder.addChild(bank.entity(
                            mesh: bank.box(SIMD3<Float>(0.42, 0.16, 0.65)),
                            material: bank.lampGlow,
                            at: SIMD3<Float>(lx, 6.62, poleZ - side * 1.55),
                            name: "StreetLampHeads"))
                    }
                }
                x += 40
            }
        }
    }

    // MARK: - South Beach Art Deco Welcome Arch (5th St Gateway)

    private static func addSouthBeachWelcomeArch(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let ax: Float = 1472
        let az: Float = CityMap.boulevard.centreZ
        guard contains(origin: origin, x: ax, z: az) else { return }
        let lx = ax - origin.x
        let lz = az - origin.z

        var decoCoral = bank.facadePastel
        decoCoral.baseColor = .init(tint: UIColor(red: 0.99, green: 0.56, blue: 0.64, alpha: 1))
        var decoMint = bank.facadePastel
        decoMint.baseColor = .init(tint: UIColor(red: 0.52, green: 0.92, blue: 0.84, alpha: 1))

        // Stepped Art Deco twin pylons flanking 5th St gateway into South Beach
        for side: Float in [-1, 1] {
            let pz = lz + side * 9.6
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(1.6, 10.2, 1.8)),
                material: decoCoral,
                at: SIMD3<Float>(lx, 5.1, pz),
                name: "sobeArchPylon"))
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(1.1, 12.2, 1.1)),
                material: decoMint,
                at: SIMD3<Float>(lx, 6.1, pz),
                name: "sobeArchSpire"))
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(1.72, 8.8, 0.24)),
                material: bank.neonCyan,
                at: SIMD3<Float>(lx, 5.0, pz - side * 0.92),
                name: "districtSign"))
            registerBox(
                holder: holder,
                worldCentre: SIMD2<Float>(ax, az + side * 9.6),
                width: 1.8, depth: 2.0)
        }
        // Overhead Art Deco span with pink & cyan neon bars
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(1.4, 1.8, 20.8)),
            material: decoCoral,
            at: SIMD3<Float>(lx, 9.6, lz),
            name: "sobeArchBeam"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(1.55, 0.34, 19.6)),
            material: bank.neonPink,
            at: SIMD3<Float>(lx, 10.65, lz),
            name: "districtSign"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(1.55, 0.28, 19.6)),
            material: bank.neonCyan,
            at: SIMD3<Float>(lx, 8.65, lz),
            name: "districtSign"))
    }

    // MARK: - Bayfront Park Waterfront Amphitheater Stage

    private static func addBayfrontAmphitheater(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let sx: Float = 192
        let sz: Float = 125
        guard contains(origin: origin, x: sx, z: sz) else { return }
        let lx = sx - origin.x
        let lz = sz - origin.z

        var stageFloor = PhysicallyBasedMaterial()
        stageFloor.baseColor = .init(tint: UIColor(white: 0.14, alpha: 1))
        stageFloor.roughness = .init(floatLiteral: 0.45)

        var sailWhite = PhysicallyBasedMaterial()
        sailWhite.baseColor = .init(tint: UIColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1))
        sailWhite.roughness = .init(floatLiteral: 0.42)

        // Elevated amphitheater stage deck facing west toward Bayfront Park lawn
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(14, 1.4, 24)),
            material: stageFloor,
            at: SIMD3<Float>(lx, 0.7, lz),
            name: "bayfrontStageDeck"))
        registerBox(holder: holder, worldCentre: SIMD2<Float>(sx, sz), width: 14, depth: 24)

        // Iconic white architectural tension-canopy roof & twin columns
        for dz: Float in [-11.2, 11.2] {
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(1.1, 10.5, 1.1)),
                material: sailWhite,
                at: SIMD3<Float>(lx - 5.5, 5.25, lz + dz),
                name: "bayfrontStagePillar"))
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(1.1, 8.8, 1.1)),
                material: sailWhite,
                at: SIMD3<Float>(lx + 5.5, 4.4, lz + dz),
                name: "bayfrontStagePillarRear"))
        }
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(15.5, 0.65, 26.5)),
            material: sailWhite,
            at: SIMD3<Float>(lx, 10.4, lz),
            name: "bayfrontStageCanopy"))
        // Vibrant concert LED backdrop wall & light truss
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(0.4, 6.2, 18.0)),
            material: bank.neonPurple,
            at: SIMD3<Float>(lx + 5.8, 4.6, lz),
            name: "districtSign"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(0.5, 0.35, 22.0)),
            material: bank.neonCyan,
            at: SIMD3<Float>(lx - 6.6, 9.9, lz),
            name: "districtSign"))
    }

    // MARK: - Ocean Drive Pastel Art Deco Neon Strip

    private static func addOceanDriveDecoStrip(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        // West frontage of Ocean Drive (x = 2076) overlooking Lummus Park & Atlantic Ocean
        let bladeX: Float = 2074
        guard bladeX >= origin.x && bladeX < origin.x + CityMap.chunkSize else { return }
        let lx = bladeX - origin.x
        let neonMats = [bank.neonPink, bank.neonCyan, bank.neonGold, bank.neonPurple]
        let pastelTints: [UIColor] = [
            UIColor(red: 0.99, green: 0.60, blue: 0.68, alpha: 1),
            UIColor(red: 0.54, green: 0.92, blue: 0.82, alpha: 1),
            UIColor(red: 0.99, green: 0.88, blue: 0.52, alpha: 1),
            UIColor(red: 0.56, green: 0.84, blue: 0.98, alpha: 1),
            UIColor(red: 0.80, green: 0.68, blue: 0.98, alpha: 1)
        ]

        var z = max(-1080, floor(origin.z / 36) * 36)
        let maxZ = min(840, origin.z + CityMap.chunkSize)
        while z < maxZ {
            // Skip east-west road intersections
            let inCross = CityMap.eastWestRoads.contains {
                bladeX >= $0.minX - 10 && bladeX <= $0.maxX + 10
                    && z >= $0.minZ - 10 && z <= $0.maxZ + 10
            }
            if !inCross && z >= origin.z {
                let idx = abs(Int(z / 36))
                let lz = z - origin.z
                var decoMat = bank.facadePastel
                decoMat.baseColor = .init(tint: pastelTints[idx % pastelTints.count])
                // Vertical Art Deco hotel blade tower & neon strip
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(1.4, 9.5, 0.45)),
                    material: decoMat,
                    at: SIMD3<Float>(lx, 6.4, lz),
                    name: "oceanDriveDecoBlade"))
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(1.52, 7.6, 0.22)),
                    material: neonMats[idx % neonMats.count],
                    at: SIMD3<Float>(lx + 0.2, 6.4, lz),
                    name: "districtSign"))
                // Sidewalk canopy awning
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(3.2, 0.22, 10.5)),
                    material: decoMat,
                    at: SIMD3<Float>(lx + 1.8, 3.6, lz),
                    name: "oceanDriveAwning"))
            }
            z += 36
        }
    }

    // MARK: - Brickell Avenue Financial Boulevard Medians & Glow

    private static func addBrickellBoulevardDressing(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        // Brickell Ave (x = -140) south of the Miami River (z = 350..1140)
        let brickellX: Float = -140
        guard brickellX >= origin.x - 14 && brickellX < origin.x + CityMap.chunkSize + 14,
              origin.z + CityMap.chunkSize > 350 else { return }
        var z = max(360, floor(origin.z / 44) * 44)
        let maxZ = min(1140, origin.z + CityMap.chunkSize)
        while z < maxZ {
            let inEW = CityMap.eastWestRoads.contains {
                z >= $0.minZ - 12 && z <= $0.maxZ + 12
            }
            if !inEW && z >= origin.z {
                for side: Float in [-1, 1] {
                    let tx = brickellX + side * 11.2
                    if contains(origin: origin, x: tx, z: z) {
                        let lx = tx - origin.x
                        let lz = z - origin.z
                        // Sleek modern glass/cyan Brickell avenue accent bollard + lamp
                        holder.addChild(bank.entity(
                            mesh: bank.box(SIMD3<Float>(0.32, 7.4, 0.32)),
                            material: bank.facadeCool,
                            at: SIMD3<Float>(lx, 3.7, lz),
                            name: "brickellLamp"))
                        holder.addChild(bank.entity(
                            mesh: bank.box(SIMD3<Float>(0.42, 0.9, 0.42)),
                            material: bank.neonCyan,
                            at: SIMD3<Float>(lx, 7.2, lz),
                            name: "districtSign"))
                    }
                }
            }
            z += 44
        }
    }

    // MARK: - Wynwood Walls Street-Art Murals

    private static func addWynwoodMurals(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        // Wynwood Walls plaza sits inside x = -800..-580, z = -680..-485
        guard origin.x + CityMap.chunkSize > -800 && origin.x < -580
                && origin.z + CityMap.chunkSize > -680 && origin.z < -485 else { return }
        let muralColors: [UIColor] = [
            UIColor(red: 0.96, green: 0.16, blue: 0.56, alpha: 1),
            UIColor(red: 0.12, green: 0.84, blue: 0.88, alpha: 1),
            UIColor(red: 0.98, green: 0.74, blue: 0.12, alpha: 1),
            UIColor(red: 0.56, green: 0.24, blue: 0.96, alpha: 1),
            UIColor(red: 0.20, green: 0.88, blue: 0.48, alpha: 1)
        ]
        let panels: [(x: Float, z: Float, w: Float, d: Float, idx: Int)] = [
            (-760, -640, 26, 0.7, 0),
            (-710, -640, 26, 0.7, 1),
            (-660, -640, 26, 0.7, 2),
            (-620, -580, 0.7, 28, 3),
            (-760, -540, 28, 0.7, 4),
            (-680, -540, 28, 0.7, 0)
        ]
        for panel in panels {
            guard contains(origin: origin, x: panel.x, z: panel.z) else { continue }
            var mat = PhysicallyBasedMaterial()
            mat.baseColor = .init(tint: muralColors[panel.idx % muralColors.count])
            mat.roughness = .init(floatLiteral: 0.55)
            mat.emissiveColor = .init(color: muralColors[panel.idx % muralColors.count])
            mat.emissiveIntensity = 0.25
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(panel.w, 5.2, panel.d)),
                material: mat,
                at: SIMD3<Float>(panel.x - origin.x, 2.6, panel.z - origin.z),
                name: "wynwoodMuralWall"))
            registerBox(
                holder: holder,
                worldCentre: SIMD2<Float>(panel.x, panel.z),
                width: max(1.0, panel.w), depth: max(1.0, panel.d))
        }
    }

    // MARK: - Star Island & Watson Island Private Yacht Piers

    private static func addIslandPiers(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let piers: [(x: Float, z: Float, w: Float, d: Float)] = [
            // Watson Island marina docks
            (460, 75, 22, 4.2),
            (460, -55, 22, 4.2),
            (740, 85, 22, 4.2),
            // Star Island private bayfront docks
            (900, 70, 20, 3.8),
            (900, -70, 20, 3.8),
            (1220, 70, 20, 3.8),
            (1220, -70, 20, 3.8)
        ]
        for pier in piers {
            guard contains(origin: origin, x: pier.x, z: pier.z) else { continue }
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(pier.w, 0.32, pier.d)),
                material: bank.plazaStone,
                at: SIMD3<Float>(pier.x - origin.x, 0.16, pier.z - origin.z),
                name: "islandYachtPier"))
        }
    }

    // MARK: - Helpers

    private static func contains(origin: SIMD3<Float>, x: Float, z: Float) -> Bool {
        x >= origin.x && x < origin.x + CityMap.chunkSize
            && z >= origin.z && z < origin.z + CityMap.chunkSize
    }

    private static func registerBox(
        holder: Entity,
        worldCentre: SIMD2<Float>,
        width: Float,
        depth: Float
    ) {
        CityColliderRegistry.add(
            owner: holder.name,
            collider: .box(
                minX: worldCentre.x - width * 0.5,
                maxX: worldCentre.x + width * 0.5,
                minZ: worldCentre.y - depth * 0.5,
                maxZ: worldCentre.y + depth * 0.5))
    }
}
