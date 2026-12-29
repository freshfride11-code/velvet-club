//
//  MiamiOSMBuildingBuilder.swift
//  Velvet Club
//
//  Step 3 (Hybrid A): Crisp, real-footprint OpenStreetMap PBR Miami
//  architecture for the 0..180 m playable street zone.
//
//  Builds four authentic Miami archetypes from each real OSM CityLot
//  (exact location, footprint, and height) using shared CityMeshBank
//  materials so memory stays light and every building participates in
//  CityChunkStreamer's automatic sunset/night window & neon glow clock.
//

import Foundation
import RealityKit
import simd

@MainActor
enum MiamiOSMBuildingBuilder {

    private enum Archetype {
        case glassTower
        case artDecoHotel
        case wynwoodLoft
        case bayVilla
    }

    static func build(
        lot: CityLot,
        to holder: Entity,
        origin: SIMD3<Float>,
        bank: CityMeshBank,
        full: Bool
    ) {
        let rawW = lot.maxX - lot.minX
        let rawD = lot.maxZ - lot.minZ
        guard rawW >= 6.0 && rawD >= 6.0 else { return }

        // Keep a crisp 0.6 m sidewalk setback so buildings never clip curbs
        let w = max(6.0, rawW - 1.2)
        let d = max(6.0, rawD - 1.2)
        let worldCX = (lot.minX + lot.maxX) * 0.5
        let worldCZ = (lot.minZ + lot.maxZ) * 0.5
        let cx = worldCX - origin.x
        let cz = worldCZ - origin.z
        let h = max(10.0, min(145.0, lot.height))

        let seed = abs(Int(worldCX * 37) ^ Int(worldCZ * 97))
        let archetype = resolveArchetype(
            lot: lot, worldCX: worldCX, worldCZ: worldCZ, height: h)

        // Register solid footprint collider so Ava and cars never clip walls
        VenueBuilder.registerBox(
            holder: holder,
            worldCentre: SIMD2<Float>(worldCX, worldCZ),
            width: w,
            depth: d)

        let bRoot = Entity()
        bRoot.name = "osmMiamiBldg_\(seed % 10000)"
        bRoot.position = SIMD3<Float>(cx, 0.03, cz)
        holder.addChild(bRoot)

        // Choose a signature Miami neon accent per building
        let neonMaterials = [bank.neonCyan, bank.neonPink, bank.neonGold, bank.neonPurple]
        let neonMat = neonMaterials[seed % neonMaterials.count]

        switch archetype {
        case .glassTower:
            buildGlassTower(
                into: bRoot, w: w, d: d, h: h, seed: seed,
                bank: bank, neonMat: neonMat, full: full)
        case .artDecoHotel:
            buildArtDecoHotel(
                into: bRoot, w: w, d: d, h: h, seed: seed,
                bank: bank, neonMat: neonMat, full: full)
        case .wynwoodLoft:
            buildWynwoodLoft(
                into: bRoot, w: w, d: d, h: h, seed: seed,
                bank: bank, neonMat: neonMat, full: full)
        case .bayVilla:
            buildBayVilla(
                into: bRoot, w: w, d: d, h: h, seed: seed,
                bank: bank, full: full)
        }
    }

    private static func resolveArchetype(
        lot: CityLot,
        worldCX: Float,
        worldCZ: Float,
        height: Float
    ) -> Archetype {
        let isBayIsland = CityMap.isIsland(x: worldCX, z: worldCZ) && worldCX < 1450
        if isBayIsland && height < 24.0 {
            return .bayVilla
        }
        let isWynwood = worldCX < -260 && worldCZ < -260
        if isWynwood || lot.style == .brick {
            return height >= 36.0 ? .glassTower : .wynwoodLoft
        }
        if height >= 30.0 || lot.style == .downtown {
            return .glassTower
        }
        return .artDecoHotel
    }

    // MARK: - Brickell / Downtown Miami Glass High-Rise

    private static func buildGlassTower(
        into root: Entity,
        w: Float, d: Float, h: Float,
        seed: Int,
        bank: CityMeshBank,
        neonMat: PhysicallyBasedMaterial,
        full: Bool
    ) {
        let podiumH: Float = min(5.2, h * 0.22)
        let shaftH = max(6.0, h - podiumH)
        let crownH: Float = h >= 42.0 ? min(6.5, h * 0.10) : 0.0
        let mainShaftH = max(5.0, shaftH - crownH)

        // 1. Ground-floor limestone & glass lobby podium
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w, podiumH, d)),
            material: bank.plazaStone,
            at: SIMD3<Float>(0, podiumH * 0.5, 0),
            name: "towerPodium"))

        // Recessed dark-glass lobby storefronts on front & back
        let lobbyW = max(3.0, w - 1.6)
        let lobbyD = max(3.0, d - 1.6)
        let lobbyH = max(2.6, podiumH - 1.0)
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(lobbyW, lobbyH, d + 0.12)),
            material: bank.storefront,
            at: SIMD3<Float>(0, lobbyH * 0.5 + 0.15, 0),
            name: "towerLobbyGlassNS"))
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.12, lobbyH, lobbyD)),
            material: bank.storefront,
            at: SIMD3<Float>(0, lobbyH * 0.5 + 0.15, 0),
            name: "towerLobbyGlassEW"))

        // Cantilevered lobby entrance canopy + subtle neon trim
        let canopyY = podiumH - 0.18
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 1.1, 0.26, d + 1.1)),
            material: bank.curb,
            at: SIMD3<Float>(0, canopyY, 0),
            name: "towerCanopy"))
        if full {
            root.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(w + 1.18, 0.10, d + 1.18)),
                material: neonMat,
                at: SIMD3<Float>(0, canopyY - 0.08, 0),
                name: "venueSign_podiumTrim"))
        }

        // 2. Curtain-wall glass tower shaft
        let shaftW = max(5.0, w - 0.8)
        let shaftD = max(5.0, d - 0.8)
        let shaftMat = (seed % 3 == 0) ? bank.facadeCool : bank.facadeGlass
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(shaftW, mainShaftH, shaftD)),
            material: shaftMat,
            at: SIMD3<Float>(0, podiumH + mainShaftH * 0.5, 0),
            name: "towerShaft"))

        // Crisp white concrete corner columns framing the glass shaft
        let colSize: Float = min(1.1, min(shaftW, shaftD) * 0.08)
        for sx: Float in [-1, 1] {
            for sz: Float in [-1, 1] {
                root.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(colSize, mainShaftH, colSize)),
                    material: bank.curb,
                    at: SIMD3<Float>(
                        sx * (shaftW * 0.5 - colSize * 0.35),
                        podiumH + mainShaftH * 0.5,
                        sz * (shaftD * 0.5 - colSize * 0.35)),
                    name: "towerCornerPier"))
            }
        }

        // Signature Miami wrap-around white concrete balcony slabs + lit window bands
        let floorStep: Float = full ? 6.8 : 10.5
        var fy = podiumH + 3.6
        var bandIdx = 0
        while fy < podiumH + mainShaftH - 1.5 {
            // Crisp protruding white balcony slab
            root.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(shaftW + 0.95, 0.28, shaftD + 0.95)),
                material: bank.curb,
                at: SIMD3<Float>(0, fy, 0),
                name: "miamiBalconySlab"))

            // Occupied glowing night-window band (participates in sunset/night clock)
            if ((seed + bandIdx * 7) % 3) != 0 {
                let winY = fy + 1.55
                if winY < podiumH + mainShaftH - 1.0 {
                    root.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(shaftW + 0.08, 1.35, shaftD - colSize * 2.2)),
                        material: bank.windowGlow,
                        at: SIMD3<Float>(0, winY, 0),
                        name: "litWindow"))
                    root.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(shaftW - colSize * 2.2, 1.35, shaftD + 0.08)),
                        material: bank.windowGlow,
                        at: SIMD3<Float>(0, winY, 0),
                        name: "litWindow"))
                }
            }
            fy += floorStep
            bandIdx += 1
        }

        // 3. Stepped penthouse crown + glowing Miami skyline neon band
        if crownH > 0.5 {
            let crownW = shaftW * 0.78
            let crownD = shaftD * 0.78
            let crownBaseY = podiumH + mainShaftH
            root.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(crownW, crownH, crownD)),
                material: bank.facadeGlass,
                at: SIMD3<Float>(0, crownBaseY + crownH * 0.5, 0),
                name: "towerCrown"))
            root.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(crownW + 0.24, 0.24, crownD + 0.24)),
                material: neonMat,
                at: SIMD3<Float>(0, crownBaseY + crownH - 0.35, 0),
                name: "venueSign_towerCrown"))
        } else {
            // Clean parapet cap + neon trim on mid-rise towers
            let topY = podiumH + mainShaftH
            root.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(shaftW + 0.35, 0.55, shaftD + 0.35)),
                material: bank.curb,
                at: SIMD3<Float>(0, topY + 0.25, 0),
                name: "towerParapet"))
            if full {
                root.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(shaftW + 0.42, 0.14, shaftD + 0.42)),
                    material: neonMat,
                    at: SIMD3<Float>(0, topY + 0.48, 0),
                    name: "venueSign_roofline"))
            }
        }
    }

    // MARK: - South Beach / Biscayne Art Deco Boutique Hotel

    private static func buildArtDecoHotel(
        into root: Entity,
        w: Float, d: Float, h: Float,
        seed: Int,
        bank: CityMeshBank,
        neonMat: PhysicallyBasedMaterial,
        full: Bool
    ) {
        let stuccoChoices = [bank.facadePastel, bank.facadeWarm, bank.stucco, bank.facadeCool]
        let bodyMat = stuccoChoices[seed % stuccoChoices.count]
        let groundH: Float = min(4.4, h * 0.32)

        // 1. Main stucco body
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w, h, d)),
            material: bodyMat,
            at: SIMD3<Float>(0, h * 0.5, 0),
            name: "decoBody"))

        // 2. Ground-floor glass cafe/boutique storefront + Art Deco eyebrow awning
        let sfH = max(2.5, groundH - 0.7)
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(max(3.0, w - 1.4), sfH, d + 0.14)),
            material: bank.storefront,
            at: SIMD3<Float>(0, sfH * 0.5 + 0.15, 0),
            name: "decoStorefrontNS"))
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.14, sfH, max(3.0, d - 1.4))),
            material: bank.storefront,
            at: SIMD3<Float>(0, sfH * 0.5 + 0.15, 0),
            name: "decoStorefrontEW"))

        // Crisp projecting Art Deco eyebrow visor & glowing neon sign tube
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.9, 0.24, d + 0.9)),
            material: bank.curb,
            at: SIMD3<Float>(0, groundH, 0),
            name: "decoEyebrow"))
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.98, 0.12, d + 0.98)),
            material: neonMat,
            at: SIMD3<Float>(0, groundH + 0.08, 0),
            name: "venueSign_decoBand"))

        // 3. Upper-floor ribbon windows + Art Deco eyebrow sunshades
        let floorStep: Float = 3.8
        var fy = groundH + 1.9
        var floorIdx = 0
        while fy < h - 1.4 {
            let winMat = ((seed + floorIdx * 5) % 2 == 0) ? bank.windowGlow : bank.storefront
            let winName = ((seed + floorIdx * 5) % 2 == 0) ? "litWindow" : "decoGlassBand"
            root.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(max(3.0, w - 1.8), 1.45, d + 0.10)),
                material: winMat,
                at: SIMD3<Float>(0, fy, 0),
                name: winName))
            root.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(w + 0.10, 1.45, max(3.0, d - 1.8))),
                material: winMat,
                at: SIMD3<Float>(0, fy, 0),
                name: winName))
            if full {
                root.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(w + 0.55, 0.16, d + 0.55)),
                    material: bank.curb,
                    at: SIMD3<Float>(0, fy + 0.88, 0),
                    name: "decoVisor"))
            }
            fy += floorStep
            floorIdx += 1
        }

        // 4. Stepped Art Deco central vertical fin & rooftop parapet
        let finW = max(2.2, min(5.4, w * 0.24))
        let finH = h + 2.4
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(finW, finH, d + 0.42)),
            material: bank.curb,
            at: SIMD3<Float>(0, finH * 0.5, 0),
            name: "decoVerticalFin"))
        // Rooftop neon tube crowning the Art Deco hotel
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.28, 0.16, d + 0.28)),
            material: neonMat,
            at: SIMD3<Float>(0, h - 0.15, 0),
            name: "venueSign_decoRoof"))
    }

    // MARK: - Wynwood Arts District Brick & Mural Loft

    private static func buildWynwoodLoft(
        into root: Entity,
        w: Float, d: Float, h: Float,
        seed: Int,
        bank: CityMeshBank,
        neonMat: PhysicallyBasedMaterial,
        full: Bool
    ) {
        let loftH = min(28.0, h)
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w, loftH, d)),
            material: (seed % 2 == 0) ? bank.facadeBrick : bank.stucco,
            at: SIMD3<Float>(0, loftH * 0.5, 0),
            name: "wynwoodBody"))

        // Ground-floor gallery glass + vibrant Wynwood street mural accent panel
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(max(3.0, w * 0.55), 3.4, d + 0.12)),
            material: bank.storefront,
            at: SIMD3<Float>(-w * 0.16, 1.85, 0),
            name: "wynwoodGalleryGlass"))
        if full {
            root.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(max(2.6, w * 0.34), min(6.2, loftH - 1.2), d + 0.16)),
                material: bank.mural,
                at: SIMD3<Float>(w * 0.28, min(6.2, loftH - 1.2) * 0.5 + 0.4, 0),
                name: "wynwoodMuralPanel"))
        }

        // Upper industrial loft windows
        var fy: Float = 5.4
        while fy < loftH - 1.6 {
            root.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(max(3.0, w - 1.8), 1.6, d + 0.10)),
                material: bank.windowGlow,
                at: SIMD3<Float>(0, fy, 0),
                name: "litWindow"))
            fy += 4.2
        }

        // Steel coping & glowing gallery neon bar
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.28, 0.35, d + 0.28)),
            material: bank.metal,
            at: SIMD3<Float>(0, loftH + 0.16, 0),
            name: "wynwoodCoping"))
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(max(3.0, w * 0.5), 0.14, d + 0.24)),
            material: neonMat,
            at: SIMD3<Float>(-w * 0.16, 3.85, 0),
            name: "venueSign_galleryNeon"))
    }

    // MARK: - Star / Venetian Island Modern Waterfront Villa

    private static func buildBayVilla(
        into root: Entity,
        w: Float, d: Float, h: Float,
        seed: Int,
        bank: CityMeshBank,
        full: Bool
    ) {
        let villaH = min(14.0, max(8.5, h * 0.65))
        let lowerH = villaH * 0.52
        let upperH = villaH - lowerH

        // Ground pavilion with floor-to-ceiling resort glass
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w, lowerH, d)),
            material: bank.stucco,
            at: SIMD3<Float>(0, lowerH * 0.5, 0),
            name: "villaLower"))
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w - 1.4, lowerH - 0.8, d + 0.12)),
            material: bank.windowGlow,
            at: SIMD3<Float>(0, lowerH * 0.5, 0),
            name: "litWindow"))

        // Cantilevered upper terrace slab + recessed second story
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 1.2, 0.32, d + 1.2)),
            material: bank.curb,
            at: SIMD3<Float>(0, lowerH + 0.16, 0),
            name: "villaTerrace"))
        let upW = w * 0.82
        let upD = d * 0.82
        let shiftX: Float = (seed % 2 == 0) ? w * 0.06 : -w * 0.06
        root.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(upW, upperH, upD)),
            material: bank.stucco,
            at: SIMD3<Float>(shiftX, lowerH + upperH * 0.5, 0),
            name: "villaUpper"))
        if full {
            root.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(upW - 1.2, upperH - 1.0, upD + 0.12)),
                material: bank.facadeGlass,
                at: SIMD3<Float>(shiftX, lowerH + upperH * 0.5, 0),
                name: "villaUpperGlass"))
        }
    }
}
