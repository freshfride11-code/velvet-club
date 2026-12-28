//
//  MiamiLandmarks.swift
//  Velvet City
//
//  District-specific real-Miami architectural dressing streamed
//  per 160 m chunk with crisp readable PNG textures (Velvet Club/MiamiSigns/):
//    - MacArthur Causeway I-395 & Venetian Causeway overhead highway gantries
//      with real Florida Interstate I-395 shields and directional signs
//    - South Beach Art Deco Welcome Arch ("WELCOME TO SOUTH BEACH · MIAMI")
//    - Ocean Drive vertical neon hotel blade signs (VELVET, SOLANA, FLAMINGO, OCEAN)
//    - Bayfront Park Waterfront Amphitheater Stage with illuminated concert marquee
//    - Brickell Financial District gateway monument & avenue boulevard lighting
//    - Wynwood Walls vibrant multi-layer street-art murals
//    - Star & Watson Island private bayfront yacht piers
//
//  Every texture and plane mesh is cached once on @MainActor with zero force
//  unwraps so streaming stays smooth at 60 FPS on iPhone.
//

import Foundation
import RealityKit
import UIKit
import simd

@MainActor
enum MiamiLandmarks {

    private static var materialCache: [String: PhysicallyBasedMaterial] = [:]
    private static var planeCache: [String: MeshResource] = [:]

    static func buildChunk(
        holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        full: Bool
    ) {
        addCausewayGantriesAndLamps(to: holder, origin: origin, bank: bank, full: full)
        addSouthBeachWelcomeArch(to: holder, origin: origin, bank: bank)
        addBayfrontAmphitheater(to: holder, origin: origin, bank: bank)
        addBrickellGateway(to: holder, origin: origin, bank: bank)
        if full {
            addOceanDriveDecoStrip(to: holder, origin: origin, bank: bank)
            addBrickellBoulevardDressing(to: holder, origin: origin, bank: bank)
            addWynwoodMurals(to: holder, origin: origin, bank: bank)
            addIslandPiers(to: holder, origin: origin, bank: bank)
        }
    }

    // MARK: - Cached Textured Sign Planes

    private static func signPlane(width: Float, height: Float) -> MeshResource {
        let key = String(format: "%.2f_%.2f", width, height)
        if let cached = planeCache[key] { return cached }
        let mesh = MeshResource.generatePlane(width: width, height: height, cornerRadius: 0)
        planeCache[key] = mesh
        return mesh
    }

    private static func signMaterial(
        named name: String,
        emissive: Float = 0.72,
        fallbackColor: UIColor = UIColor(red: 0.04, green: 0.42, blue: 0.22, alpha: 1)
    ) -> PhysicallyBasedMaterial {
        let cacheKey = "\(name)_\(Int(emissive * 100))"
        if let cached = materialCache[cacheKey] { return cached }

        var mat = PhysicallyBasedMaterial()
        mat.roughness = .init(floatLiteral: 0.28)
        mat.metallic = .init(floatLiteral: 0.04)

        let url = VelvetPackStore.textureURL(named: name)
            ?? Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "MiamiSigns")
            ?? Bundle.main.url(forResource: name, withExtension: "png")

        if let url,
           let tex = try? TextureResource.load(
               contentsOf: url,
               withName: name,
               options: .init(semantic: .color)) {
            let mt = PhysicallyBasedMaterial.Texture(tex)
            mat.baseColor = .init(tint: .white, texture: mt)
            mat.emissiveColor = .init(color: .white, texture: mt)
            mat.emissiveIntensity = emissive
        } else {
            mat.baseColor = .init(tint: fallbackColor)
            mat.emissiveColor = .init(color: fallbackColor)
            mat.emissiveIntensity = emissive * 0.6
        }
        materialCache[cacheKey] = mat
        return mat
    }

    /// Mounts a vertical readable sign face plane facing the given yaw
    /// (yaw 0 faces +Z south, .pi faces -Z north, -.pi/2 faces -X west for eastbound drivers,
    ///  +.pi/2 faces +X east for westbound drivers).
    private static func makeSignFace(
        textureName: String,
        width: Float,
        height: Float,
        at position: SIMD3<Float>,
        yaw: Float,
        emissive: Float = 0.78,
        name: String = "miamiSignFace"
    ) -> ModelEntity {
        let entity = ModelEntity(
            mesh: signPlane(width: width, height: height),
            materials: [signMaterial(named: textureName, emissive: emissive)])
        entity.name = name
        entity.position = position
        entity.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        return entity
    }

    // MARK: - MacArthur I-395 & Venetian Causeway Gantries + Lamps

    private static func addCausewayGantriesAndLamps(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        full: Bool
    ) {
        let minX: Float = origin.x
        let maxX: Float = origin.x + CityMap.chunkSize
        let minZ: Float = origin.z
        let maxZ: Float = origin.z + CityMap.chunkSize

        var steel = PhysicallyBasedMaterial()
        steel.baseColor = .init(tint: UIColor(white: 0.74, alpha: 1))
        steel.roughness = .init(floatLiteral: 0.36)
        steel.metallic = .init(floatLiteral: 0.86)

        var backing = PhysicallyBasedMaterial()
        backing.baseColor = .init(tint: UIColor(white: 0.22, alpha: 1))
        backing.roughness = .init(floatLiteral: 0.55)
        backing.metallic = .init(floatLiteral: 0.72)

        // Overhead Florida I-395 green truss gantries spanning MacArthur Causeway (z = 10.5)
        // Each gantry carries readable Eastbound (-X face) and Westbound (+X face) signs.
        let i395Gantries: [(x: Float, eastTex: String, westTex: String)] = [
            (252,  "miami-sign-i395-east",    "miami-sign-i395-west"),
            (760,  "miami-sign-i395-islands", "miami-sign-i395-west"),
            (1240, "miami-sign-i395-sobe",    "miami-sign-i395-islands"),
            (1446, "miami-sign-i395-sobe",    "miami-sign-i395-west")
        ]
        let roadZ: Float = CityMap.boulevard.centreZ
        if roadZ >= minZ - 14 && roadZ <= maxZ + 14 {
            for g in i395Gantries {
                guard contains(origin: origin, x: g.x, z: roadZ) else { continue }
                buildOverheadGantry(
                    to: holder, origin: origin, bank: bank,
                    worldX: g.x, roadZ: roadZ,
                    eastTexture: g.eastTex, westTexture: g.westTex,
                    steel: steel, backing: backing)
            }
        }

        // Venetian Causeway overhead coastal gantries (z = -454)
        let venetianZ: Float = -454.0
        if venetianZ >= minZ - 14 && venetianZ <= maxZ + 14 {
            for vx: Float in [264, 1436] {
                guard contains(origin: origin, x: vx, z: venetianZ) else { continue }
                buildOverheadGantry(
                    to: holder, origin: origin, bank: bank,
                    worldX: vx, roadZ: venetianZ,
                    eastTexture: "miami-sign-venetian",
                    westTexture: "miami-sign-i395-west",
                    steel: steel, backing: backing)
            }
        }

        // Causeway coastal streetlamps along both MacArthur I-395 & Venetian Causeway
        guard full else { return }
        let causewayZs: [Float] = [CityMap.boulevard.centreZ, venetianZ]
        var poleMat = PhysicallyBasedMaterial()
        poleMat.baseColor = .init(tint: UIColor(white: 0.84, alpha: 1))
        poleMat.roughness = .init(floatLiteral: 0.34)
        poleMat.metallic = .init(floatLiteral: 0.72)

        for cz in causewayZs {
            guard cz >= minZ - 14 && cz <= maxZ + 14 else { continue }
            let startX: Float = max(260, floor(minX / 40) * 40)
            let endX: Float = min(1450, maxX)
            var x: Float = startX
            while x <= endX {
                if contains(origin: origin, x: x, z: cz) {
                    let lx: Float = x - origin.x
                    let lz: Float = cz - origin.z
                    let baseY: Float = CityMap.bridgeHeight(x: x, z: cz)
                    for side: Float in [-1, 1] {
                        let poleZ: Float = lz + side * 9.8
                        holder.addChild(bank.entity(
                            mesh: bank.box(SIMD3<Float>(0.22, 6.8, 0.22)),
                            material: poleMat,
                            at: SIMD3<Float>(lx, baseY + 3.4, poleZ),
                            name: "causewayLampPole"))
                        holder.addChild(bank.entity(
                            mesh: bank.box(SIMD3<Float>(0.24, 0.18, 1.8)),
                            material: poleMat,
                            at: SIMD3<Float>(lx, baseY + 6.75, poleZ - side * 0.8),
                            name: "causewayLampArm"))
                        holder.addChild(bank.entity(
                            mesh: bank.box(SIMD3<Float>(0.42, 0.16, 0.65)),
                            material: bank.lampGlow,
                            at: SIMD3<Float>(lx, baseY + 6.62, poleZ - side * 1.55),
                            name: "StreetLampHeads"))
                    }
                }
                x += 40
            }
        }
    }

    private static func buildOverheadGantry(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        worldX: Float,
        roadZ: Float,
        eastTexture: String,
        westTexture: String,
        steel: PhysicallyBasedMaterial,
        backing: PhysicallyBasedMaterial
    ) {
        let lx: Float = worldX - origin.x
        let lz: Float = roadZ - origin.z
        let baseY: Float = CityMap.bridgeHeight(x: worldX, z: roadZ)
        // Twin steel portal columns outside both curbs (span 17.6 m clear of all 4 lanes)
        for side: Float in [-1, 1] {
            let colZ: Float = lz + side * 8.8
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(0.55, 8.4, 0.55)),
                material: steel,
                at: SIMD3<Float>(lx, baseY + 4.2, colZ),
                name: "i395GantryPost"))
            registerBox(
                holder: holder,
                worldCentre: SIMD2<Float>(worldX, roadZ + side * 8.8),
                width: 0.7, depth: 0.7)
        }
        // Overhead steel truss beam
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(0.48, 0.62, 18.2)),
            material: steel,
            at: SIMD3<Float>(lx, baseY + 8.0, lz),
            name: "i395GantryTruss"))

        // Eastbound overhead sign board (over eastbound lane z = roadZ + 2.6, facing -X)
        let eastZ: Float = lz + 2.6
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(0.22, 2.55, 6.8)),
            material: backing,
            at: SIMD3<Float>(lx, baseY + 7.6, eastZ),
            name: "i395SignBackingEast"))
        holder.addChild(makeSignFace(
            textureName: eastTexture,
            width: 6.72, height: 2.52,
            at: SIMD3<Float>(lx - 0.14, baseY + 7.6, eastZ),
            yaw: -Float.pi / 2,
            emissive: 0.75,
            name: "i395SignFaceEast"))

        // Westbound overhead sign board (over westbound lane z = roadZ - 2.6, facing +X)
        let westZ: Float = lz - 2.6
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(0.22, 2.55, 6.8)),
            material: backing,
            at: SIMD3<Float>(lx, baseY + 7.6, westZ),
            name: "i395SignBackingWest"))
        holder.addChild(makeSignFace(
            textureName: westTexture,
            width: 6.72, height: 2.52,
            at: SIMD3<Float>(lx + 0.14, baseY + 7.6, westZ),
            yaw: Float.pi / 2,
            emissive: 0.75,
            name: "i395SignFaceWest"))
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
        let lx: Float = ax - origin.x
        let lz: Float = az - origin.z

        var decoCoral = bank.facadePastel
        decoCoral.baseColor = .init(tint: UIColor(red: 0.99, green: 0.56, blue: 0.64, alpha: 1))
        var decoMint = bank.facadePastel
        decoMint.baseColor = .init(tint: UIColor(red: 0.52, green: 0.92, blue: 0.84, alpha: 1))

        for side: Float in [-1, 1] {
            let pz: Float = lz + side * 9.6
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(1.6, 10.4, 1.8)),
                material: decoCoral,
                at: SIMD3<Float>(lx, 5.2, pz),
                name: "sobeArchPylon"))
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(1.1, 12.6, 1.1)),
                material: decoMint,
                at: SIMD3<Float>(lx, 6.3, pz),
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
        // Overhead Art Deco span with crisp double-sided WELCOME TO SOUTH BEACH banner
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(1.4, 3.2, 20.8)),
            material: decoCoral,
            at: SIMD3<Float>(lx, 9.6, lz),
            name: "sobeArchBeam"))
        holder.addChild(makeSignFace(
            textureName: "miami-sign-sobe-arch",
            width: 12.4, height: 3.1,
            at: SIMD3<Float>(lx - 0.74, 9.6, lz),
            yaw: -Float.pi / 2,
            emissive: 1.05,
            name: "sobeArchBannerWest"))
        holder.addChild(makeSignFace(
            textureName: "miami-sign-sobe-arch",
            width: 12.4, height: 3.1,
            at: SIMD3<Float>(lx + 0.74, 9.6, lz),
            yaw: Float.pi / 2,
            emissive: 1.05,
            name: "sobeArchBannerEast"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(1.58, 0.32, 19.8)),
            material: bank.neonPink,
            at: SIMD3<Float>(lx, 11.35, lz),
            name: "districtSign"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(1.58, 0.28, 19.8)),
            material: bank.neonCyan,
            at: SIMD3<Float>(lx, 7.9, lz),
            name: "districtSign"))
    }

    // MARK: - Brickell Financial District Gateway Monument

    private static func addBrickellGateway(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        // Right south of the Brickell Ave Miami River bridge (x = -140, z = 348)
        let bx: Float = -140
        let bz: Float = 348
        guard contains(origin: origin, x: bx, z: bz) else { return }
        let lx: Float = bx - origin.x
        let lz: Float = bz - origin.z

        var steel = PhysicallyBasedMaterial()
        steel.baseColor = .init(tint: UIColor(white: 0.78, alpha: 1))
        steel.roughness = .init(floatLiteral: 0.30)
        steel.metallic = .init(floatLiteral: 0.88)

        for side: Float in [-1, 1] {
            let px: Float = lx + side * 8.6
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(0.65, 8.6, 0.65)),
                material: steel,
                at: SIMD3<Float>(px, 4.3, lz),
                name: "brickellArchPost"))
            let postCentreX: Float = bx + side * 8.6
            registerBox(holder: holder, worldCentre: SIMD2<Float>(postCentreX, bz), width: 0.8, depth: 0.8)
        }
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(18.0, 2.7, 0.32)),
            material: steel,
            at: SIMD3<Float>(lx, 7.8, lz),
            name: "brickellArchBeam"))
        // Readable facing North (-Z, oncoming from Downtown) and South (+Z)
        holder.addChild(makeSignFace(
            textureName: "miami-sign-brickell",
            width: 7.4, height: 2.75,
            at: SIMD3<Float>(lx, 7.8, lz - 0.20),
            yaw: Float.pi,
            emissive: 0.85,
            name: "brickellGatewayNorth"))
        holder.addChild(makeSignFace(
            textureName: "miami-sign-brickell",
            width: 7.4, height: 2.75,
            at: SIMD3<Float>(lx, 7.8, lz + 0.20),
            yaw: 0,
            emissive: 0.85,
            name: "brickellGatewaySouth"))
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
        let lx: Float = sx - origin.x
        let lz: Float = sz - origin.z

        var stageFloor = PhysicallyBasedMaterial()
        stageFloor.baseColor = .init(tint: UIColor(white: 0.14, alpha: 1))
        stageFloor.roughness = .init(floatLiteral: 0.45)

        var sailWhite = PhysicallyBasedMaterial()
        sailWhite.baseColor = .init(tint: UIColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1))
        sailWhite.roughness = .init(floatLiteral: 0.42)

        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(14, 1.4, 24)),
            material: stageFloor,
            at: SIMD3<Float>(lx, 0.7, lz),
            name: "bayfrontStageDeck"))
        registerBox(holder: holder, worldCentre: SIMD2<Float>(sx, sz), width: Float(14), depth: Float(24))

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
        // Illuminated BAYFRONT PARK AMPHITHEATER LED concert backdrop facing west toward lawn
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(0.36, 6.4, 18.2)),
            material: stageFloor,
            at: SIMD3<Float>(lx + 5.6, 4.7, lz),
            name: "bayfrontStageBack"))
        holder.addChild(makeSignFace(
            textureName: "miami-sign-bayfront-stage",
            width: 17.6, height: 6.2,
            at: SIMD3<Float>(lx + 5.36, 4.7, lz),
            yaw: -Float.pi / 2,
            emissive: 1.15,
            name: "bayfrontStageLED"))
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
        let bladeX: Float = 2074
        let bladeMaxX: Float = origin.x + CityMap.chunkSize
        guard bladeX >= origin.x && bladeX < bladeMaxX else { return }
        let lx: Float = bladeX - origin.x
        let bladeTextures: [String] = [
            "miami-deco-velvet-palms",
            "miami-deco-solana",
            "miami-deco-flamingo",
            "miami-deco-ocean"
        ]
        let pastelTints: [UIColor] = [
            UIColor(red: 0.99, green: 0.60, blue: 0.68, alpha: 1),
            UIColor(red: 0.54, green: 0.92, blue: 0.82, alpha: 1),
            UIColor(red: 0.99, green: 0.88, blue: 0.52, alpha: 1),
            UIColor(red: 0.56, green: 0.84, blue: 0.98, alpha: 1)
        ]

        var z: Float = max(-1080, floor(origin.z / 36) * 36)
        let maxZ: Float = min(840, origin.z + CityMap.chunkSize)
        while z < maxZ {
            let inCross: Bool = CityMap.eastWestRoads.contains { (road) -> Bool in
                let inRoadX: Bool = bladeX >= road.minX - 10 && bladeX <= road.maxX + 10
                let inRoadZ: Bool = z >= road.minZ - 10 && z <= road.maxZ + 10
                return inRoadX && inRoadZ
            }
            if !inCross && z >= origin.z {
                let idx: Int = abs(Int(z / 36))
                let lz: Float = z - origin.z
                let texName: String = bladeTextures[idx % bladeTextures.count]
                var decoMat = bank.facadePastel
                decoMat.baseColor = .init(tint: pastelTints[idx % pastelTints.count])
                // Vertical Art Deco hotel blade cabinet projecting out toward Ocean Drive
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(2.4, 8.8, 0.42)),
                    material: decoMat,
                    at: SIMD3<Float>(lx + 0.8, 6.6, lz),
                    name: "oceanDriveDecoBlade"))
                // Readable neon hotel faces visible both northbound (+Z) and southbound (-Z) down Ocean Drive
                holder.addChild(makeSignFace(
                    textureName: texName,
                    width: 2.34, height: 8.5,
                    at: SIMD3<Float>(lx + 0.8, 6.6, lz + 0.24),
                    yaw: 0,
                    emissive: 1.15,
                    name: "oceanDriveBladeFaceS"))
                holder.addChild(makeSignFace(
                    textureName: texName,
                    width: 2.34, height: 8.5,
                    at: SIMD3<Float>(lx + 0.8, 6.6, lz - 0.24),
                    yaw: Float.pi,
                    emissive: 1.15,
                    name: "oceanDriveBladeFaceN"))
                // Sidewalk pastel Art Deco canopy awning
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
        let brickellX: Float = -140
        let brickellMaxX: Float = origin.x + CityMap.chunkSize + 14
        let brickellMaxZ: Float = origin.z + CityMap.chunkSize
        guard brickellX >= origin.x - 14 && brickellX < brickellMaxX,
              brickellMaxZ > 350 else { return }
        var z: Float = max(360, floor(origin.z / 44) * 44)
        let maxZ: Float = min(1140, origin.z + CityMap.chunkSize)
        while z < maxZ {
            let inEW: Bool = CityMap.eastWestRoads.contains { (road) -> Bool in
                return z >= road.minZ - 12 && z <= road.maxZ + 12
            }
            if !inEW && z >= origin.z {
                for side: Float in [-1, 1] {
                    let tx: Float = brickellX + side * 11.2
                    if contains(origin: origin, x: tx, z: z) {
                        let lx: Float = tx - origin.x
                        let lz: Float = z - origin.z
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
        let wynwoodMaxX: Float = origin.x + CityMap.chunkSize
        let wynwoodMaxZ: Float = origin.z + CityMap.chunkSize
        guard wynwoodMaxX > -800 && origin.x < -580
                && wynwoodMaxZ > -680 && origin.z < -485 else { return }
        let muralTexs: [String] = [
            "miami-mural-wynwood-1",
            "miami-mural-wynwood-2",
            "miami-mural-wynwood-3"
        ]
        var wallBase = PhysicallyBasedMaterial()
        wallBase.baseColor = .init(tint: UIColor(white: 0.14, alpha: 1))
        wallBase.roughness = .init(floatLiteral: 0.82)

        let panels: [(x: Float, z: Float, w: Float, d: Float, idx: Int)] = [
            (-760, -640, 24, 0.7, 0),
            (-710, -640, 24, 0.7, 1),
            (-660, -640, 24, 0.7, 2),
            (-620, -580, 0.7, 24, 0),
            (-760, -540, 24, 0.7, 1),
            (-680, -540, 24, 0.7, 2)
        ]
        for panel in panels {
            guard contains(origin: origin, x: panel.x, z: panel.z) else { continue }
            let lx: Float = panel.x - origin.x
            let lz: Float = panel.z - origin.z
            let tex: String = muralTexs[panel.idx % muralTexs.count]
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(panel.w, 6.2, panel.d)),
                material: wallBase,
                at: SIMD3<Float>(lx, 3.1, lz),
                name: "wynwoodMuralWall"))
            if panel.w > panel.d {
                // East-west wall: mount crisp street-art mural on both north & south faces
                holder.addChild(makeSignFace(
                    textureName: tex, width: panel.w - 0.4, height: 6.0,
                    at: SIMD3<Float>(lx, 3.1, lz + panel.d * 0.5 + 0.04),
                    yaw: 0, emissive: 0.38, name: "wynwoodMuralFaceS"))
                holder.addChild(makeSignFace(
                    textureName: tex, width: panel.w - 0.4, height: 6.0,
                    at: SIMD3<Float>(lx, 3.1, lz - panel.d * 0.5 - 0.04),
                    yaw: Float.pi, emissive: 0.38, name: "wynwoodMuralFaceN"))
            } else {
                // North-south wall: mount crisp street-art mural on east & west faces
                holder.addChild(makeSignFace(
                    textureName: tex, width: panel.d - 0.4, height: 6.0,
                    at: SIMD3<Float>(lx - panel.w * 0.5 - 0.04, 3.1, lz),
                    yaw: -Float.pi / 2, emissive: 0.38, name: "wynwoodMuralFaceW"))
                holder.addChild(makeSignFace(
                    textureName: tex, width: panel.d - 0.4, height: 6.0,
                    at: SIMD3<Float>(lx + panel.w * 0.5 + 0.04, 3.1, lz),
                    yaw: Float.pi / 2, emissive: 0.38, name: "wynwoodMuralFaceE"))
            }
            registerBox(
                holder: holder,
                worldCentre: SIMD2<Float>(panel.x, panel.z),
                width: max(Float(1.0), panel.w), depth: max(Float(1.0), panel.d))
        }
    }

    // MARK: - Star Island & Watson Island Private Yacht Piers

    private static func addIslandPiers(
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank
    ) {
        let piers: [(x: Float, z: Float, w: Float, d: Float)] = [
            (460, 75, 22, 4.2),
            (460, -55, 22, 4.2),
            (740, 85, 22, 4.2),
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
                at: SIMD3<Float>(pier.x - origin.x, Float(0.16), pier.z - origin.z),
                name: "islandYachtPier"))
        }
    }

    // MARK: - Helpers

    private static func contains(origin: SIMD3<Float>, x: Float, z: Float) -> Bool {
        let chunk: Float = CityMap.chunkSize
        let maxX: Float = origin.x + chunk
        let maxZ: Float = origin.z + chunk
        let inX: Bool = x >= origin.x && x < maxX
        let inZ: Bool = z >= origin.z && z < maxZ
        return inX && inZ
    }

    private static func registerBox(
        holder: Entity,
        worldCentre: SIMD2<Float>,
        width: Float,
        depth: Float
    ) {
        let halfWidth: Float = width * 0.5
        let halfDepth: Float = depth * 0.5
        let minX: Float = worldCentre.x - halfWidth
        let maxX: Float = worldCentre.x + halfWidth
        let minZ: Float = worldCentre.y - halfDepth
        let maxZ: Float = worldCentre.y + halfDepth
        let collider: Collider = .box(minX: minX, maxX: maxX, minZ: minZ, maxZ: maxZ)
        CityColliderRegistry.add(owner: holder.name, collider: collider)
    }
}
