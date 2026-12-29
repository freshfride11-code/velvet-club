//
//  RealisticMiamiArchitect.swift
//  Velvet Club
//
//  Builds realistic 1024px PBR architectural Miami buildings:
//    - Brickell & Downtown reflective glass curtain-wall skyscrapers
//    - Miami waterfront white-concrete wrap-around balcony condo towers
//    - Ocean Drive & Midtown Art Deco stucco mid-rises with glass retail podiums
//
//  Uses shared meshes from CityMeshBank and cached 1024x1024 PBR texture sets
//  (Color, Normal, Roughness, Emissive) in AssetsLook so dense Miami street
//  canyons and the Biscayne Bay skyline render sharply at 60 FPS on mobile.
//

import Foundation
import RealityKit
import UIKit
import simd

@MainActor
enum RealisticMiamiArchitect {

    enum ArchStyle {
        case glassBlue
        case condoWhite
        case glassGold
        case artDeco
    }

    private struct MaterialPalette {
        let glassBlue: PhysicallyBasedMaterial
        let condoWhite: PhysicallyBasedMaterial
        let glassGold: PhysicallyBasedMaterial
        let artDecoCream: PhysicallyBasedMaterial
        let artDecoBlush: PhysicallyBasedMaterial
        let artDecoMint: PhysicallyBasedMaterial
        let artDecoSand: PhysicallyBasedMaterial
        let travertinePodium: PhysicallyBasedMaterial
        let darkBronzeTrim: PhysicallyBasedMaterial
        let whiteConcreteSlab: PhysicallyBasedMaterial
        let rooftopDark: PhysicallyBasedMaterial
        let crownWarm: PhysicallyBasedMaterial
        let crownIce: PhysicallyBasedMaterial
    }

    private static var cachedPalette: MaterialPalette?

    private static func palette() -> MaterialPalette {
        if let existing = cachedPalette {
            return existing
        }
        let built = MaterialPalette(
            glassBlue: facadeMaterial(
                prefix: "tex-arch-glass-blue",
                tint: .white,
                metallic: 0.62,
                clearcoat: 0.90,
                emissiveIntensity: 0.55,
                fallback: UIColor(red: 0.24, green: 0.42, blue: 0.56, alpha: 1)),
            condoWhite: facadeMaterial(
                prefix: "tex-arch-condo-white",
                tint: .white,
                metallic: 0.28,
                clearcoat: 0.55,
                emissiveIntensity: 0.52,
                fallback: UIColor(red: 0.88, green: 0.89, blue: 0.87, alpha: 1)),
            glassGold: facadeMaterial(
                prefix: "tex-arch-glass-gold",
                tint: .white,
                metallic: 0.68,
                clearcoat: 0.92,
                emissiveIntensity: 0.55,
                fallback: UIColor(red: 0.22, green: 0.20, blue: 0.22, alpha: 1)),
            artDecoCream: facadeMaterial(
                prefix: "tex-arch-artdeco",
                tint: UIColor(red: 1.0, green: 0.98, blue: 0.94, alpha: 1),
                metallic: 0.08,
                clearcoat: 0.18,
                emissiveIntensity: 0.48,
                fallback: UIColor(red: 0.94, green: 0.90, blue: 0.83, alpha: 1)),
            artDecoBlush: facadeMaterial(
                prefix: "tex-arch-artdeco",
                tint: UIColor(red: 1.0, green: 0.90, blue: 0.86, alpha: 1),
                metallic: 0.08,
                clearcoat: 0.18,
                emissiveIntensity: 0.48,
                fallback: UIColor(red: 0.95, green: 0.84, blue: 0.80, alpha: 1)),
            artDecoMint: facadeMaterial(
                prefix: "tex-arch-artdeco",
                tint: UIColor(red: 0.88, green: 0.97, blue: 0.94, alpha: 1),
                metallic: 0.08,
                clearcoat: 0.18,
                emissiveIntensity: 0.48,
                fallback: UIColor(red: 0.84, green: 0.93, blue: 0.90, alpha: 1)),
            artDecoSand: facadeMaterial(
                prefix: "tex-arch-artdeco",
                tint: UIColor(red: 0.96, green: 0.92, blue: 0.84, alpha: 1),
                metallic: 0.08,
                clearcoat: 0.18,
                emissiveIntensity: 0.48,
                fallback: UIColor(red: 0.90, green: 0.85, blue: 0.76, alpha: 1)),
            travertinePodium: solidPBR(
                UIColor(red: 0.86, green: 0.83, blue: 0.77, alpha: 1),
                roughness: 0.62,
                metallic: 0.02),
            darkBronzeTrim: solidPBR(
                UIColor(red: 0.16, green: 0.17, blue: 0.19, alpha: 1),
                roughness: 0.32,
                metallic: 0.65),
            whiteConcreteSlab: solidPBR(
                UIColor(red: 0.93, green: 0.92, blue: 0.89, alpha: 1),
                roughness: 0.56,
                metallic: 0.02),
            rooftopDark: solidPBR(
                UIColor(red: 0.24, green: 0.25, blue: 0.27, alpha: 1),
                roughness: 0.82,
                metallic: 0.08),
            crownWarm: emissiveTrim(
                UIColor(red: 1.0, green: 0.84, blue: 0.56, alpha: 1),
                intensity: 1.35),
            crownIce: emissiveTrim(
                UIColor(red: 0.76, green: 0.92, blue: 1.0, alpha: 1),
                intensity: 1.25)
        )
        cachedPalette = built
        return built
    }

    private static func loadTex(_ name: String, semantic: TextureResource.Semantic) -> TextureResource? {
        let url = VelvetPackStore.textureURL(named: name)
            ?? Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "AssetsLook")
            ?? Bundle.main.url(forResource: name, withExtension: "jpg")
            ?? Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "AssetsLook")
        guard let url else { return nil }
        return try? TextureResource.load(
            contentsOf: url,
            withName: name,
            options: .init(semantic: semantic))
    }

    private static func facadeMaterial(
        prefix: String,
        tint: UIColor,
        metallic: Float,
        clearcoat: Float,
        emissiveIntensity: Float,
        fallback: UIColor,
        uvScale: SIMD2<Float> = SIMD2<Float>(2.0, 3.0)
    ) -> PhysicallyBasedMaterial {
        var mat = PhysicallyBasedMaterial()
        if let col = loadTex("\(prefix)-color", semantic: .color) {
            mat.baseColor = .init(tint: tint, texture: .init(col))
        } else {
            mat.baseColor = .init(tint: fallback)
        }
        if let rough = loadTex("\(prefix)-rough", semantic: .raw) {
            mat.roughness = .init(scale: 1.0, texture: .init(rough))
        } else {
            mat.roughness = .init(floatLiteral: 0.22)
        }
        if let norm = loadTex("\(prefix)-normal", semantic: .normal) {
            mat.normal = .init(texture: .init(norm))
        }
        if let emis = loadTex("\(prefix)-emissive", semantic: .color) {
            mat.emissiveColor = .init(color: .white, texture: .init(emis))
            mat.emissiveIntensity = emissiveIntensity
        }
        mat.metallic = .init(floatLiteral: metallic)
        if clearcoat > 0 {
            mat.clearcoat = .init(floatLiteral: clearcoat)
            mat.clearcoatRoughness = .init(floatLiteral: 0.06)
        }
        mat.textureCoordinateTransform = .init(scale: uvScale)
        return mat
    }

    private static func solidPBR(_ color: UIColor, roughness: Float, metallic: Float) -> PhysicallyBasedMaterial {
        var mat = PhysicallyBasedMaterial()
        mat.baseColor = .init(tint: color)
        mat.roughness = .init(floatLiteral: roughness)
        mat.metallic = .init(floatLiteral: metallic)
        return mat
    }

    private static func emissiveTrim(_ color: UIColor, intensity: Float) -> PhysicallyBasedMaterial {
        var mat = PhysicallyBasedMaterial()
        mat.baseColor = .init(tint: color)
        mat.roughness = .init(floatLiteral: 0.20)
        mat.metallic = .init(floatLiteral: 0.15)
        mat.emissiveColor = .init(color: color)
        mat.emissiveIntensity = intensity
        return mat
    }

    // MARK: - Architectural Generators

    /// Adds a realistic PBR Miami building (glass skyscraper, balcony condo, or
    /// Art Deco mid-rise) centered at `(cx, 0, cz)` with exact footprint `(width, depth)`.
    static func addBuilding(
        to holder: Entity,
        at position: SIMD3<Float>,
        width: Float,
        depth: Float,
        height: Float,
        isTower: Bool,
        seed: Int,
        bank: CityMeshBank
    ) {
        let pal = palette()
        let w = max(8.0, width)
        let d = max(8.0, depth)
        let h = max(10.0, height)
        let bucket = abs(seed) % 10

        if isTower || h >= 26.0 {
            if bucket < 4 {
                addGlassSkyscraper(
                    to: holder,
                    at: position,
                    width: w,
                    depth: d,
                    height: h,
                    facade: pal.glassBlue,
                    crown: pal.crownIce,
                    pal: pal,
                    seed: seed,
                    bank: bank)
            } else if bucket < 7 {
                addBalconyCondoTower(
                    to: holder,
                    at: position,
                    width: w,
                    depth: d,
                    height: h,
                    pal: pal,
                    seed: seed,
                    bank: bank)
            } else {
                addGlassSkyscraper(
                    to: holder,
                    at: position,
                    width: w,
                    depth: d,
                    height: h,
                    facade: pal.glassGold,
                    crown: pal.crownWarm,
                    pal: pal,
                    seed: seed,
                    bank: bank)
            }
        } else {
            let decoMat: PhysicallyBasedMaterial
            switch abs(seed) % 4 {
            case 0: decoMat = pal.artDecoCream
            case 1: decoMat = pal.artDecoBlush
            case 2: decoMat = pal.artDecoMint
            default: decoMat = pal.artDecoSand
            }
            addArtDecoMidRise(
                to: holder,
                at: position,
                width: w,
                depth: d,
                height: h,
                facade: decoMat,
                pal: pal,
                seed: seed,
                bank: bank)
        }
    }

    /// Distant Biscayne Bay / Brickell / Midtown skyline tower (fast synchronous mesh).
    static func addSkylineTower(
        to holder: Entity,
        at position: SIMD3<Float>,
        width: Float,
        depth: Float,
        height: Float,
        seed: Int,
        bank: CityMeshBank
    ) {
        let pal = palette()
        let w = max(14.0, width)
        let d = max(14.0, depth)
        let h = max(48.0, height)
        let style = abs(seed) % 3
        let mat = style == 0 ? pal.glassBlue : (style == 1 ? pal.condoWhite : pal.glassGold)
        let crown = style == 2 ? pal.crownWarm : pal.crownIce

        // Lower main shaft (74% of height)
        let lowerH = h * 0.74
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w, lowerH, d)),
            material: mat,
            at: SIMD3<Float>(position.x, lowerH * 0.5, position.z),
            name: "skylineShaft_\(seed)"))

        // Upper stepped setback tier
        let upperH = h * 0.26
        let upperW = w * 0.76
        let upperD = d * 0.76
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(upperW, upperH, upperD)),
            material: mat,
            at: SIMD3<Float>(position.x, lowerH + upperH * 0.5, position.z),
            name: "skylineTier_\(seed)"))

        // Subtle glowing architectural crown band
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(upperW + 0.3, 0.75, upperD + 0.3)),
            material: crown,
            at: SIMD3<Float>(position.x, h - 0.5, position.z),
            name: "skylineCrown_\(seed)"))
    }

    private static func addGlassSkyscraper(
        to holder: Entity,
        at pos: SIMD3<Float>,
        width w: Float,
        depth d: Float,
        height h: Float,
        facade: PhysicallyBasedMaterial,
        crown: PhysicallyBasedMaterial,
        pal: MaterialPalette,
        seed: Int,
        bank: CityMeshBank
    ) {
        let podiumH: Float = 4.8

        // 1. Ground-floor travertine frame & recessed glowing retail/lobby glass
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w - 0.6, podiumH, d - 0.6)),
            material: bank.storefront,
            at: SIMD3<Float>(pos.x, podiumH * 0.5, pos.z),
            name: "archLobbyGlass"))
        // Travertine podium cornice slab + entrance canopy
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.45, 0.55, d + 0.45)),
            material: pal.travertinePodium,
            at: SIMD3<Float>(pos.x, podiumH + 0.25, pos.z),
            name: "archPodiumCornice"))

        // Corner structural travertine piers at ground level
        let pierSize: Float = min(1.3, w * 0.08)
        let hx = w * 0.5 - pierSize * 0.5
        let hz = d * 0.5 - pierSize * 0.5
        for sx: Float in [-1, 1] {
            for sz: Float in [-1, 1] {
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(pierSize, podiumH, pierSize)),
                    material: pal.travertinePodium,
                    at: SIMD3<Float>(pos.x + sx * hx, podiumH * 0.5, pos.z + sz * hz),
                    name: "archLobbyPier"))
            }
        }

        // 2. Main curtain-wall shaft (stepped if tall)
        let remainingH = max(8.0, h - podiumH)
        let hasSetback = h >= 34.0
        let mainH = hasSetback ? remainingH * 0.72 : remainingH
        let shaftW = w * 0.94
        let shaftD = d * 0.94
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(shaftW, mainH, shaftD)),
            material: facade,
            at: SIMD3<Float>(pos.x, podiumH + mainH * 0.5, pos.z),
            name: "archTowerShaft"))

        // Crisp dark-bronze vertical corner fins for realistic 3D silhouette
        let finW: Float = 0.48
        let fx = shaftW * 0.5 + 0.04
        let fz = shaftD * 0.5 + 0.04
        for sx: Float in [-1, 1] {
            for sz: Float in [-1, 1] {
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(finW, mainH, finW)),
                    material: pal.darkBronzeTrim,
                    at: SIMD3<Float>(pos.x + sx * fx, podiumH + mainH * 0.5, pos.z + sz * fz),
                    name: "archCornerFin"))
            }
        }

        // 3. Upper stepped tier + rooftop penthouse + subtle crown accent
        var roofY = podiumH + mainH
        var topW = shaftW
        var topD = shaftD
        if hasSetback {
            let upperH = remainingH - mainH
            topW = shaftW * 0.78
            topD = shaftD * 0.78
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(topW, upperH, topD)),
                material: facade,
                at: SIMD3<Float>(pos.x, roofY + upperH * 0.5, pos.z),
                name: "archTowerSetback"))
            roofY += upperH
        }

        // Rooftop dark parapet + mechanical penthouse
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(topW + 0.25, 0.75, topD + 0.25)),
            material: pal.darkBronzeTrim,
            at: SIMD3<Float>(pos.x, roofY + 0.35, pos.z),
            name: "archParapet"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(topW + 0.32, 0.32, topD + 0.32)),
            material: crown,
            at: SIMD3<Float>(pos.x, roofY + 0.85, pos.z),
            name: "archCrownRim"))
        if abs(seed) % 2 == 0 {
            let pentH = min(4.2, h * 0.08)
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(topW * 0.48, pentH, topD * 0.48)),
                material: pal.rooftopDark,
                at: SIMD3<Float>(pos.x, roofY + pentH * 0.5, pos.z),
                name: "archPenthouse"))
        }
    }

    private static func addBalconyCondoTower(
        to holder: Entity,
        at pos: SIMD3<Float>,
        width w: Float,
        depth d: Float,
        height h: Float,
        pal: MaterialPalette,
        seed: Int,
        bank: CityMeshBank
    ) {
        let podiumH: Float = 4.6
        // Travertine + glowing glass lobby base
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w - 0.5, podiumH, d - 0.5)),
            material: bank.storefront,
            at: SIMD3<Float>(pos.x, podiumH * 0.5, pos.z),
            name: "condoLobbyGlass"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.5, 0.6, d + 0.5)),
            material: pal.whiteConcreteSlab,
            at: SIMD3<Float>(pos.x, podiumH + 0.3, pos.z),
            name: "condoPodiumSlab"))

        // Main condo glass & concrete core
        let shaftH = max(8.0, h - podiumH)
        let coreW = w * 0.90
        let coreD = d * 0.90
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(coreW, shaftH, coreD)),
            material: pal.condoWhite,
            at: SIMD3<Float>(pos.x, podiumH + shaftH * 0.5, pos.z),
            name: "condoShaft"))

        // Iconic Miami wrap-around white concrete balcony slabs (capped for mobile draw-call budget)
        let slabStep: Float = max(4.2, shaftH / 7.0)
        var y = podiumH + slabStep
        let maxY = podiumH + shaftH - 1.2
        while y <= maxY {
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(coreW + 1.35, 0.34, coreD + 1.35)),
                material: pal.whiteConcreteSlab,
                at: SIMD3<Float>(pos.x, y, pos.z),
                name: "condoBalconySlab"))
            y += slabStep
        }

        // Clean overhanging rooftop cornice + crown accent
        let roofY = podiumH + shaftH
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(coreW + 1.45, 0.85, coreD + 1.45)),
            material: pal.whiteConcreteSlab,
            at: SIMD3<Float>(pos.x, roofY + 0.4, pos.z),
            name: "condoRoofCrown"))
        if abs(seed) % 2 == 0 {
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(coreW + 1.50, 0.26, coreD + 1.50)),
                material: pal.crownWarm,
                at: SIMD3<Float>(pos.x, roofY + 0.92, pos.z),
                name: "condoCrownGlow"))
        }
    }

    private static func addArtDecoMidRise(
        to holder: Entity,
        at pos: SIMD3<Float>,
        width w: Float,
        depth d: Float,
        height h: Float,
        facade: PhysicallyBasedMaterial,
        pal: MaterialPalette,
        seed: Int,
        bank: CityMeshBank
    ) {
        let retailH: Float = 4.2
        let upperH = max(5.5, h - retailH)

        // 1. Ground-floor glowing boutique glass storefront + dark bronze mullions
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w - 0.5, retailH, d - 0.5)),
            material: bank.storefront,
            at: SIMD3<Float>(pos.x, retailH * 0.5, pos.z),
            name: "decoStorefront"))

        // Signature Miami Art Deco eyebrow awning / canopy above ground floor
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.75, 0.40, d + 0.75)),
            material: pal.whiteConcreteSlab,
            at: SIMD3<Float>(pos.x, retailH + 0.18, pos.z),
            name: "decoEyebrowCanopy"))

        // 2. Upper Art Deco stucco & recessed-window floors
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w - 0.1, upperH, d - 0.1)),
            material: facade,
            at: SIMD3<Float>(pos.x, retailH + upperH * 0.5, pos.z),
            name: "decoUpperFloors"))

        // 3. Stepped Ocean Drive parapet + subtle Art Deco crown trim
        let roofY = retailH + upperH
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.35, 0.55, d + 0.35)),
            material: pal.whiteConcreteSlab,
            at: SIMD3<Float>(pos.x, roofY + 0.25, pos.z),
            name: "decoParapet"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w * 0.52, 1.35, d * 0.88)),
            material: facade,
            at: SIMD3<Float>(pos.x, roofY + 0.95, pos.z),
            name: "decoSteppedCrown"))
        if abs(seed) % 3 == 0 {
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(w * 0.54, 0.22, d * 0.90)),
                material: pal.crownWarm,
                at: SIMD3<Float>(pos.x, roofY + 1.68, pos.z),
                name: "decoCrownAccent"))
        }
    }
}
