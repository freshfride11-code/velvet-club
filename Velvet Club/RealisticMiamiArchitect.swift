//
//  RealisticMiamiArchitect.swift
//  Velvet Club
//
//  Builds realistic 1024px PBR architectural Miami buildings using real
//  AmbientCG skyscraper & stone facade maps (Facade023A, Facade021A,
//  Facade022A, Facade018A) with dynamic real-world floor UV scaling so
//  every tower and mid-rise renders crisp dark reflective glass, stone
//  piers, and architectural setbacks without washed-out cartoon grids.
//

import Foundation
import RealityKit
import UIKit
import simd

@MainActor
enum RealisticMiamiArchitect {

    private struct MaterialPalette {
        let glassCurtainBase: PhysicallyBasedMaterial
        let travertineFinBase: PhysicallyBasedMaterial
        let bronzeTowerBase: PhysicallyBasedMaterial
        let limestoneMidriseBase: PhysicallyBasedMaterial
        let travertinePodium: PhysicallyBasedMaterial
        let darkBronzeTrim: PhysicallyBasedMaterial
        let whiteStoneSlab: PhysicallyBasedMaterial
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
            // Facade023A: sleek dark reflective glass curtain-wall skyscraper
            glassCurtainBase: baseFacadeMaterial(
                prefix: "tex-arch-glass-blue",
                tint: UIColor(red: 0.78, green: 0.88, blue: 0.98, alpha: 1),
                metallic: 0.72,
                clearcoat: 0.95,
                emissiveIntensity: 0.14,
                fallback: UIColor(red: 0.12, green: 0.18, blue: 0.24, alpha: 1)),
            // Facade021A: Miami white-travertine vertical-fin luxury tower
            travertineFinBase: baseFacadeMaterial(
                prefix: "tex-arch-condo-white",
                tint: UIColor(red: 0.96, green: 0.95, blue: 0.93, alpha: 1),
                metallic: 0.35,
                clearcoat: 0.78,
                emissiveIntensity: 0.14,
                fallback: UIColor(red: 0.28, green: 0.30, blue: 0.32, alpha: 1)),
            // Facade022A: warm sandstone & dark bronze-glass skyscraper
            bronzeTowerBase: baseFacadeMaterial(
                prefix: "tex-arch-glass-gold",
                tint: UIColor(red: 0.96, green: 0.92, blue: 0.88, alpha: 1),
                metallic: 0.48,
                clearcoat: 0.88,
                emissiveIntensity: 0.15,
                fallback: UIColor(red: 0.18, green: 0.17, blue: 0.16, alpha: 1)),
            // Facade018A: architectural limestone & recessed-window mid-rise
            limestoneMidriseBase: baseFacadeMaterial(
                prefix: "tex-arch-artdeco",
                tint: UIColor(red: 0.98, green: 0.95, blue: 0.90, alpha: 1),
                metallic: 0.18,
                clearcoat: 0.42,
                emissiveIntensity: 0.12,
                fallback: UIColor(red: 0.46, green: 0.43, blue: 0.39, alpha: 1)),
            travertinePodium: solidPBR(
                UIColor(red: 0.76, green: 0.73, blue: 0.68, alpha: 1),
                roughness: 0.58,
                metallic: 0.02),
            darkBronzeTrim: solidPBR(
                UIColor(red: 0.11, green: 0.12, blue: 0.14, alpha: 1),
                roughness: 0.28,
                metallic: 0.72),
            whiteStoneSlab: solidPBR(
                UIColor(red: 0.84, green: 0.82, blue: 0.78, alpha: 1),
                roughness: 0.54,
                metallic: 0.04),
            rooftopDark: solidPBR(
                UIColor(red: 0.18, green: 0.19, blue: 0.21, alpha: 1),
                roughness: 0.80,
                metallic: 0.10),
            crownWarm: emissiveTrim(
                UIColor(red: 1.0, green: 0.82, blue: 0.52, alpha: 1),
                intensity: 1.15),
            crownIce: emissiveTrim(
                UIColor(red: 0.74, green: 0.90, blue: 1.0, alpha: 1),
                intensity: 1.10)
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

    private static func baseFacadeMaterial(
        prefix: String,
        tint: UIColor,
        metallic: Float,
        clearcoat: Float,
        emissiveIntensity: Float,
        fallback: UIColor
    ) -> PhysicallyBasedMaterial {
        var mat = PhysicallyBasedMaterial()
        if let col = loadTex("\(prefix)-color", semantic: .color) {
            mat.baseColor = .init(tint: tint, texture: .init(col))
        } else {
            mat.baseColor = .init(tint: fallback)
        }
        if let rough = loadTex("\(prefix)-rough", semantic: .raw) {
            mat.roughness = .init(scale: 0.88, texture: .init(rough))
        } else {
            mat.roughness = .init(floatLiteral: 0.10)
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
            mat.clearcoatRoughness = .init(floatLiteral: 0.04)
        }
        return mat
    }

    /// Scales a shared facade material so each 1024px tile covers ~13 m horizontally
    /// and ~14 m vertically (~4 real stories per tile), keeping window proportions
    /// crisp and architectural across both 15 m mid-rises and 90 m skyscrapers.
    private static func scaledFacade(
        _ base: PhysicallyBasedMaterial,
        width: Float,
        height: Float,
        tintOverride: UIColor? = nil
    ) -> PhysicallyBasedMaterial {
        var mat = base
        if let tintOverride {
            if let tex = base.baseColor.texture {
                mat.baseColor = .init(tint: tintOverride, texture: tex)
            } else {
                mat.baseColor = .init(tint: tintOverride)
            }
        }
        let u = max(1.0, (width / 13.0).rounded())
        let v = max(1.0, (height / 14.0).rounded())
        mat.textureCoordinateTransform = .init(scale: SIMD2<Float>(u, v))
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
        mat.roughness = .init(floatLiteral: 0.18)
        mat.metallic = .init(floatLiteral: 0.25)
        mat.emissiveColor = .init(color: color)
        mat.emissiveIntensity = intensity
        return mat
    }

    // MARK: - Architectural Generators

    static func addBuilding(
        to holder: Entity,
        at position: SIMD3<Float>,
        width: Float,
        depth: Float,
        height: Float,
        isTower: Bool,
        seed: Int,
        bank: CityMeshBank,
        isFlagshipClub: Bool = false
    ) {
        let pal = palette()
        let w = max(9.0, width)
        let d = max(9.0, depth)
        let h = max(12.0, height)
        let bucket = abs(seed) % 10

        if isFlagshipClub {
            addSkyscraper(
                to: holder,
                at: position,
                width: w,
                depth: d,
                height: max(36.0, h),
                baseFacade: pal.glassCurtainBase,
                crown: pal.crownWarm,
                pal: pal,
                seed: seed,
                bank: bank)
            return
        }

        if isTower || h >= 25.0 {
            let base: PhysicallyBasedMaterial
            let crown: PhysicallyBasedMaterial
            if bucket < 4 {
                base = pal.glassCurtainBase
                crown = pal.crownIce
            } else if bucket < 7 {
                base = pal.travertineFinBase
                crown = pal.crownWarm
            } else {
                base = pal.bronzeTowerBase
                crown = pal.crownWarm
            }
            addSkyscraper(
                to: holder,
                at: position,
                width: w,
                depth: d,
                height: h,
                baseFacade: base,
                crown: crown,
                pal: pal,
                seed: seed,
                bank: bank)
        } else {
            let midBase: PhysicallyBasedMaterial
            let tint: UIColor?
            switch abs(seed) % 4 {
            case 0:
                midBase = pal.limestoneMidriseBase
                tint = UIColor(red: 0.98, green: 0.95, blue: 0.90, alpha: 1)
            case 1:
                midBase = pal.travertineFinBase
                tint = UIColor(red: 0.96, green: 0.94, blue: 0.91, alpha: 1)
            case 2:
                midBase = pal.limestoneMidriseBase
                tint = UIColor(red: 0.90, green: 0.93, blue: 0.94, alpha: 1)
            default:
                midBase = pal.bronzeTowerBase
                tint = UIColor(red: 0.95, green: 0.91, blue: 0.86, alpha: 1)
            }
            addMidRise(
                to: holder,
                at: position,
                width: w,
                depth: d,
                height: h,
                baseFacade: midBase,
                tintOverride: tint,
                pal: pal,
                seed: seed,
                bank: bank)
        }
    }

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
        let w = max(16.0, width)
        let d = max(16.0, depth)
        let h = max(52.0, height)
        let style = abs(seed) % 3
        let base = style == 0 ? pal.glassCurtainBase : (style == 1 ? pal.travertineFinBase : pal.bronzeTowerBase)
        let crown = style == 0 ? pal.crownIce : pal.crownWarm

        let lowerH = h * 0.74
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w, lowerH, d)),
            material: scaledFacade(base, width: max(w, d), height: lowerH),
            at: SIMD3<Float>(position.x, lowerH * 0.5, position.z),
            name: "skylineShaft_\(seed)"))

        let upperH = h * 0.26
        let upperW = w * 0.78
        let upperD = d * 0.78
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(upperW, upperH, upperD)),
            material: scaledFacade(base, width: max(upperW, upperD), height: upperH),
            at: SIMD3<Float>(position.x, lowerH + upperH * 0.5, position.z),
            name: "skylineTier_\(seed)"))

        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(upperW + 0.3, 0.7, upperD + 0.3)),
            material: crown,
            at: SIMD3<Float>(position.x, h - 0.4, position.z),
            name: "skylineCrown_\(seed)"))
    }

    private static func addSkyscraper(
        to holder: Entity,
        at pos: SIMD3<Float>,
        width w: Float,
        depth d: Float,
        height h: Float,
        baseFacade: PhysicallyBasedMaterial,
        crown: PhysicallyBasedMaterial,
        pal: MaterialPalette,
        seed: Int,
        bank: CityMeshBank
    ) {
        let podiumH: Float = 5.0

        // 1. Recessed dark-glass & travertine ground-floor architectural lobby
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w - 0.7, podiumH, d - 0.7)),
            material: bank.storefront,
            at: SIMD3<Float>(pos.x, podiumH * 0.5, pos.z),
            name: "archLobbyGlass"))
        // Dark-bronze architectural lobby canopy + travertine fascia beam
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.55, 0.38, d + 0.55)),
            material: pal.darkBronzeTrim,
            at: SIMD3<Float>(pos.x, podiumH + 0.16, pos.z),
            name: "archLobbyCanopy"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.25, 0.48, d + 0.25)),
            material: pal.travertinePodium,
            at: SIMD3<Float>(pos.x, podiumH + 0.58, pos.z),
            name: "archPodiumBeam"))

        let pierSize: Float = min(1.35, w * 0.085)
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

        // 2. Main curtain-wall shaft with exact floor-scaled PBR facade
        let startY = podiumH + 0.80
        let remainingH = max(10.0, h - startY)
        let hasSetback = h >= 34.0
        let mainH = hasSetback ? remainingH * 0.72 : remainingH
        let shaftW = w * 0.95
        let shaftD = d * 0.95
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(shaftW, mainH, shaftD)),
            material: scaledFacade(baseFacade, width: max(shaftW, shaftD), height: mainH),
            at: SIMD3<Float>(pos.x, startY + mainH * 0.5, pos.z),
            name: "archTowerShaft"))

        // Dark anodized-bronze structural corner columns
        let finW: Float = 0.52
        let fx = shaftW * 0.5 + 0.03
        let fz = shaftD * 0.5 + 0.03
        for sx: Float in [-1, 1] {
            for sz: Float in [-1, 1] {
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(finW, mainH, finW)),
                    material: pal.darkBronzeTrim,
                    at: SIMD3<Float>(pos.x + sx * fx, startY + mainH * 0.5, pos.z + sz * fz),
                    name: "archCornerColumn"))
            }
        }

        // 3. Stepped upper tower setback + dark bronze parapet + mechanical penthouse
        var roofY = startY + mainH
        var topW = shaftW
        var topD = shaftD
        if hasSetback {
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(shaftW + 0.30, 0.42, shaftD + 0.30)),
                material: pal.darkBronzeTrim,
                at: SIMD3<Float>(pos.x, roofY + 0.2, pos.z),
                name: "archSetbackBelt"))
            let upperH = remainingH - mainH
            topW = shaftW * 0.80
            topD = shaftD * 0.80
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(topW, upperH, topD)),
                material: scaledFacade(baseFacade, width: max(topW, topD), height: upperH),
                at: SIMD3<Float>(pos.x, roofY + upperH * 0.5, pos.z),
                name: "archTowerSetback"))
            roofY += upperH
        }

        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(topW + 0.35, 0.78, topD + 0.35)),
            material: pal.darkBronzeTrim,
            at: SIMD3<Float>(pos.x, roofY + 0.38, pos.z),
            name: "archParapet"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(topW + 0.40, 0.24, topD + 0.40)),
            material: crown,
            at: SIMD3<Float>(pos.x, roofY + 0.86, pos.z),
            name: "archCrownRim"))
        if abs(seed) % 2 == 0 {
            let pentH = min(4.0, h * 0.075)
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(topW * 0.46, pentH, topD * 0.46)),
                material: pal.rooftopDark,
                at: SIMD3<Float>(pos.x, roofY + pentH * 0.5, pos.z),
                name: "archPenthouse"))
        }
    }

    private static func addMidRise(
        to holder: Entity,
        at pos: SIMD3<Float>,
        width w: Float,
        depth d: Float,
        height h: Float,
        baseFacade: PhysicallyBasedMaterial,
        tintOverride: UIColor?,
        pal: MaterialPalette,
        seed: Int,
        bank: CityMeshBank
    ) {
        let retailH: Float = 4.4
        let upperH = max(8.0, h - retailH)

        // 1. Recessed dark-bronze & glowing glass ground-floor retail gallery
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w - 0.6, retailH, d - 0.6)),
            material: bank.storefront,
            at: SIMD3<Float>(pos.x, retailH * 0.5, pos.z),
            name: "midStorefront"))

        let pierW: Float = 0.95
        for sx: Float in [-1, 1] {
            for sz: Float in [-1, 1] {
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(pierW, retailH, pierW)),
                    material: pal.travertinePodium,
                    at: SIMD3<Float>(pos.x + sx * (w * 0.5 - pierW * 0.5), retailH * 0.5, pos.z + sz * (d * 0.5 - pierW * 0.5)),
                    name: "midCornerPier"))
            }
        }

        // Sleek dark-bronze architectural awning + limestone cornice belt
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.65, 0.28, d + 0.65)),
            material: pal.darkBronzeTrim,
            at: SIMD3<Float>(pos.x, retailH + 0.14, pos.z),
            name: "midBronzeCanopy"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.20, 0.36, d + 0.20)),
            material: pal.whiteStoneSlab,
            at: SIMD3<Float>(pos.x, retailH + 0.44, pos.z),
            name: "midStoneBelt"))

        // 2. Upper architectural limestone/glass floors
        let startY = retailH + 0.60
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w - 0.1, upperH, d - 0.1)),
            material: scaledFacade(baseFacade, width: max(w, d), height: upperH, tintOverride: tintOverride),
            at: SIMD3<Float>(pos.x, startY + upperH * 0.5, pos.z),
            name: "midUpperFloors"))

        // 3. Architectural stone cornice & dark-bronze roof coping
        let roofY = startY + upperH
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.40, 0.55, d + 0.40)),
            material: pal.whiteStoneSlab,
            at: SIMD3<Float>(pos.x, roofY + 0.26, pos.z),
            name: "midCornice"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.46, 0.22, d + 0.46)),
            material: pal.darkBronzeTrim,
            at: SIMD3<Float>(pos.x, roofY + 0.64, pos.z),
            name: "midCoping"))
        if abs(seed) % 2 == 0 {
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(w * 0.48, 2.2, d * 0.52)),
                material: pal.rooftopDark,
                at: SIMD3<Float>(pos.x, roofY + 1.1, pos.z),
                name: "midRoofMechanical"))
        }
    }
}
