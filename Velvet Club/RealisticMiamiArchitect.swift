//
//  RealisticMiamiArchitect.swift
//  Velvet Club
//
//  Builds colorful, realistic 1024px PBR Miami skyscrapers and Art Deco /
//  Mediterranean mid-rises:
//    - Ocean Turquoise-Aqua Glass & Crisp White Fin Condo Towers
//    - Brickell Sapphire-Blue Curtain Glass & Champagne Limestone Skyscrapers
//    - Warm Miami Terracotta-Coral Sandstone & Emerald-Teal Towers
//    - Pastel Art Deco & Limestone Mid-Rises (Coral, Seafoam, Apricot, Cream, Aqua)
//    - True 3D multi-bay storefronts & lobbies (photographed room-interior glass,
//      3D stone pilasters every ~4.6 m, and colorful Miami boutique awnings,
//      replacing the old flat yellow podium boxes).
//

import Foundation
import RealityKit
import UIKit
import simd

@MainActor
enum RealisticMiamiArchitect {

    private struct MaterialPalette {
        let oceanAquaTower: PhysicallyBasedMaterial
        let sapphireChampagneTower: PhysicallyBasedMaterial
        let terracottaEmeraldTower: PhysicallyBasedMaterial
        let artDecoStuccoBase: PhysicallyBasedMaterial
        let lobbyInteriorBase: PhysicallyBasedMaterial

        let stoneWhite: PhysicallyBasedMaterial
        let stoneChampagne: PhysicallyBasedMaterial
        let stoneTerracotta: PhysicallyBasedMaterial
        let stoneSeafoam: PhysicallyBasedMaterial
        let darkBronzeTrim: PhysicallyBasedMaterial
        let rooftopDark: PhysicallyBasedMaterial

        let awnings: [PhysicallyBasedMaterial]
        let decoTints: [(facadeTint: UIColor, stone: PhysicallyBasedMaterial)]
        let crownWarm: PhysicallyBasedMaterial
        let crownAqua: PhysicallyBasedMaterial
    }

    private static var cachedPalette: MaterialPalette?

    private static func palette() -> MaterialPalette {
        if let existing = cachedPalette {
            return existing
        }

        let stoneWhite = solidPBR(
            UIColor(red: 0.94, green: 0.93, blue: 0.90, alpha: 1),
            roughness: 0.64, metallic: 0.0)
        let stoneChampagne = solidPBR(
            UIColor(red: 0.90, green: 0.84, blue: 0.75, alpha: 1),
            roughness: 0.62, metallic: 0.0)
        let stoneTerracotta = solidPBR(
            UIColor(red: 0.84, green: 0.54, blue: 0.42, alpha: 1),
            roughness: 0.66, metallic: 0.0)
        let stoneCoral = solidPBR(
            UIColor(red: 0.94, green: 0.74, blue: 0.68, alpha: 1),
            roughness: 0.64, metallic: 0.0)
        let stoneSeafoam = solidPBR(
            UIColor(red: 0.76, green: 0.89, blue: 0.85, alpha: 1),
            roughness: 0.64, metallic: 0.0)
        let stoneApricot = solidPBR(
            UIColor(red: 0.95, green: 0.82, blue: 0.68, alpha: 1),
            roughness: 0.64, metallic: 0.0)

        let awnings: [PhysicallyBasedMaterial] = [
            solidPBR(UIColor(red: 0.10, green: 0.24, blue: 0.46, alpha: 1), roughness: 0.74, metallic: 0.0), // Royal Navy
            solidPBR(UIColor(red: 0.09, green: 0.40, blue: 0.32, alpha: 1), roughness: 0.74, metallic: 0.0), // Tropical Emerald
            solidPBR(UIColor(red: 0.74, green: 0.30, blue: 0.22, alpha: 1), roughness: 0.74, metallic: 0.0), // Terracotta Coral
            solidPBR(UIColor(red: 0.48, green: 0.14, blue: 0.24, alpha: 1), roughness: 0.74, metallic: 0.0), // Velvet Burgundy
            solidPBR(UIColor(red: 0.14, green: 0.46, blue: 0.56, alpha: 1), roughness: 0.74, metallic: 0.0)  // Biscayne Teal
        ]

        let decoTints: [(facadeTint: UIColor, stone: PhysicallyBasedMaterial)] = [
            (UIColor(red: 1.00, green: 0.82, blue: 0.76, alpha: 1), stoneCoral),     // Miami Coral Blush
            (UIColor(red: 0.80, green: 0.95, blue: 0.90, alpha: 1), stoneSeafoam),   // Ocean Drive Seafoam Mint
            (UIColor(red: 1.00, green: 0.88, blue: 0.74, alpha: 1), stoneApricot),   // Sunlit Peach Apricot
            (UIColor(red: 0.82, green: 0.92, blue: 0.98, alpha: 1), stoneWhite),     // Biscayne Sky Aqua
            (UIColor(red: 0.93, green: 0.72, blue: 0.60, alpha: 1), stoneTerracotta),// Warm Mediterranean Terracotta
            (UIColor(red: 0.99, green: 0.96, blue: 0.90, alpha: 1), stoneChampagne)  // Tropical Limestone Cream
        ]

        let built = MaterialPalette(
            oceanAquaTower: baseFacadeMaterial(
                prefix: "tex-arch-glass-blue",
                tint: .white,
                emissiveIntensity: 0.16,
                fallback: UIColor(red: 0.14, green: 0.52, blue: 0.64, alpha: 1)),
            sapphireChampagneTower: baseFacadeMaterial(
                prefix: "tex-arch-condo-white",
                tint: .white,
                emissiveIntensity: 0.16,
                fallback: UIColor(red: 0.18, green: 0.38, blue: 0.66, alpha: 1)),
            terracottaEmeraldTower: baseFacadeMaterial(
                prefix: "tex-arch-glass-gold",
                tint: .white,
                emissiveIntensity: 0.16,
                fallback: UIColor(red: 0.78, green: 0.48, blue: 0.36, alpha: 1)),
            artDecoStuccoBase: baseFacadeMaterial(
                prefix: "tex-arch-artdeco",
                tint: .white,
                emissiveIntensity: 0.14,
                fallback: UIColor(red: 0.94, green: 0.88, blue: 0.82, alpha: 1)),
            lobbyInteriorBase: makeLobbyGlassBase(),
            stoneWhite: stoneWhite,
            stoneChampagne: stoneChampagne,
            stoneTerracotta: stoneTerracotta,
            stoneSeafoam: stoneSeafoam,
            darkBronzeTrim: solidPBR(
                UIColor(red: 0.12, green: 0.14, blue: 0.17, alpha: 1),
                roughness: 0.30, metallic: 0.68),
            rooftopDark: solidPBR(
                UIColor(red: 0.20, green: 0.22, blue: 0.25, alpha: 1),
                roughness: 0.80, metallic: 0.08),
            awnings: awnings,
            decoTints: decoTints,
            crownWarm: emissiveTrim(
                UIColor(red: 1.0, green: 0.82, blue: 0.50, alpha: 1),
                intensity: 1.20),
            crownAqua: emissiveTrim(
                UIColor(red: 0.35, green: 0.90, blue: 0.98, alpha: 1),
                intensity: 1.20)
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

    /// Uses per-pixel `tex-arch-*-metal.jpg` and zero full-surface clearcoat so
    /// ONLY the colorful glass panes reflect the sky while the terracotta, white,
    /// champagne, coral, and seafoam stone/stucco stays vivid and colorful.
    private static func baseFacadeMaterial(
        prefix: String,
        tint: UIColor,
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
            mat.roughness = .init(scale: 0.92, texture: .init(rough))
        } else {
            mat.roughness = .init(floatLiteral: 0.25)
        }
        if let metal = loadTex("\(prefix)-metal", semantic: .raw) {
            mat.metallic = .init(scale: 1.0, texture: .init(metal))
        } else {
            mat.metallic = .init(floatLiteral: 0.15)
        }
        if let norm = loadTex("\(prefix)-normal", semantic: .normal) {
            mat.normal = .init(texture: .init(norm))
        }
        if let emis = loadTex("\(prefix)-emissive", semantic: .color) {
            mat.emissiveColor = .init(color: .white, texture: .init(emis))
            mat.emissiveIntensity = emissiveIntensity
        }
        return mat
    }

    /// Rich dark-framed retail & lobby window glass backed by photographed interior rooms
    /// (never a flat yellow box).
    private static func makeLobbyGlassBase() -> PhysicallyBasedMaterial {
        var mat = PhysicallyBasedMaterial()
        let glassTint = UIColor(red: 0.52, green: 0.72, blue: 0.84, alpha: 1)
        if let tex = loadTex("tex-miami-window-interior", semantic: .color) {
            mat.baseColor = .init(tint: glassTint, texture: .init(tex))
            mat.emissiveColor = .init(
                color: UIColor(red: 1.0, green: 0.86, blue: 0.66, alpha: 1),
                texture: .init(tex))
            mat.emissiveIntensity = 0.24
        } else {
            mat.baseColor = .init(tint: UIColor(red: 0.12, green: 0.24, blue: 0.34, alpha: 1))
        }
        mat.roughness = .init(floatLiteral: 0.08)
        mat.metallic = .init(floatLiteral: 0.58)
        mat.clearcoat = .init(floatLiteral: 0.65)
        mat.clearcoatRoughness = .init(floatLiteral: 0.06)
        return mat
    }

    private static func scaledLobbyGlass(_ base: PhysicallyBasedMaterial, width: Float) -> PhysicallyBasedMaterial {
        var mat = base
        let bays = max(2.0, (width / 6.0).rounded())
        mat.textureCoordinateTransform = .init(scale: SIMD2<Float>(bays, 0.45))
        return mat
    }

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
        mat.roughness = .init(floatLiteral: 0.20)
        mat.metallic = .init(floatLiteral: 0.22)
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
        let h = max(12.5, height)
        let bucket = abs(seed) % 12

        if isFlagshipClub {
            addSkyscraper(
                to: holder,
                at: position,
                width: w,
                depth: d,
                height: max(38.0, h),
                baseFacade: pal.sapphireChampagneTower,
                podiumStone: pal.stoneChampagne,
                awningMat: pal.awnings[3],
                crown: pal.crownWarm,
                pal: pal,
                seed: seed,
                bank: bank)
            return
        }

        if isTower || h >= 25.0 {
            let base: PhysicallyBasedMaterial
            let podiumStone: PhysicallyBasedMaterial
            let crown: PhysicallyBasedMaterial
            var facadeTint: UIColor? = nil
            if bucket < 4 {
                base = pal.oceanAquaTower
                podiumStone = pal.stoneWhite
                crown = pal.crownAqua
            } else if bucket < 8 {
                base = pal.sapphireChampagneTower
                podiumStone = pal.stoneChampagne
                crown = pal.crownWarm
            } else if bucket < 10 {
                base = pal.terracottaEmeraldTower
                podiumStone = pal.stoneTerracotta
                crown = pal.crownWarm
            } else {
                // Pastel Coral / Seafoam Miami luxury hotel tower
                let pick = pal.decoTints[abs(seed) % 2]
                base = pal.artDecoStuccoBase
                facadeTint = pick.facadeTint
                podiumStone = pick.stone
                crown = pal.crownWarm
            }
            let awning = pal.awnings[abs(seed) % pal.awnings.count]
            addSkyscraper(
                to: holder,
                at: position,
                width: w,
                depth: d,
                height: h,
                baseFacade: base,
                facadeTint: facadeTint,
                podiumStone: podiumStone,
                awningMat: awning,
                crown: crown,
                pal: pal,
                seed: seed,
                bank: bank)
        } else {
            let pick = pal.decoTints[abs(seed) % pal.decoTints.count]
            let awning = pal.awnings[(abs(seed) / 3) % pal.awnings.count]
            addMidRise(
                to: holder,
                at: position,
                width: w,
                depth: d,
                height: h,
                baseFacade: pal.artDecoStuccoBase,
                tintOverride: pick.facadeTint,
                podiumStone: pick.stone,
                awningMat: awning,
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
        let base = style == 0 ? pal.oceanAquaTower : (style == 1 ? pal.sapphireChampagneTower : pal.terracottaEmeraldTower)
        let crown = style == 0 ? pal.crownAqua : pal.crownWarm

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

    /// True 3D architectural ground-floor retail/lobby arcade:
    /// recessed photographed interior window bays, colorful stone columns every ~4.8 m,
    /// dark-bronze window transom, and colorful boutique awnings (zero flat yellow walls).
    private static func addColorfulGroundArcade(
        to holder: Entity,
        at pos: SIMD3<Float>,
        width w: Float,
        depth d: Float,
        height podiumH: Float,
        stoneMat: PhysicallyBasedMaterial,
        awningMat: PhysicallyBasedMaterial,
        pal: MaterialPalette,
        bank: CityMeshBank
    ) {
        // 1. Recessed photographed shop/lobby glass core (set back 0.42 m inside stone piers)
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w - 0.84, podiumH - 0.35, d - 0.84)),
            material: scaledLobbyGlass(pal.lobbyInteriorBase, width: max(w, d)),
            at: SIMD3<Float>(pos.x, (podiumH - 0.35) * 0.5 + 0.35, pos.z),
            name: "arcadeGlassCore"))

        // 2. Low stone plinth base along the sidewalk (0..0.42 m) so glass sits above a real stone sill
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w, 0.42, d)),
            material: stoneMat,
            at: SIMD3<Float>(pos.x, 0.21, pos.z),
            name: "arcadeStonePlinth"))

        // 3. 3D architectural stone pilasters spaced every ~4.8 m along both X and Z street faces
        let pierW: Float = 0.82
        let xBays = max(2, Int((w / 4.8).rounded()))
        for i in 0...xBays {
            let t = Float(i) / Float(xBays)
            let px = pos.x - (w * 0.5 - pierW * 0.5) + t * (w - pierW)
            for sz: Float in [-1, 1] {
                let pz = pos.z + sz * (d * 0.5 - pierW * 0.45)
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(pierW, podiumH, pierW)),
                    material: stoneMat,
                    at: SIMD3<Float>(px, podiumH * 0.5, pz),
                    name: "arcadePierX"))
            }
        }
        let zBays = max(2, Int((d / 5.2).rounded()))
        if zBays >= 2 {
            for j in 1..<zBays {
                let t = Float(j) / Float(zBays)
                let pz = pos.z - (d * 0.5 - pierW * 0.5) + t * (d - pierW)
                for sx: Float in [-1, 1] {
                    let px = pos.x + sx * (w * 0.5 - pierW * 0.45)
                    holder.addChild(bank.entity(
                        mesh: bank.box(SIMD3<Float>(pierW, podiumH, pierW)),
                        material: stoneMat,
                        at: SIMD3<Float>(px, podiumH * 0.5, pz),
                        name: "arcadePierZ"))
                }
            }
        }

        // 4. Colorful projecting Miami boutique/hotel awning + crisp upper stone cornice beam
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.95, 0.34, d + 0.95)),
            material: awningMat,
            at: SIMD3<Float>(pos.x, podiumH - 0.72, pos.z),
            name: "arcadeColorfulAwning"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.35, 0.58, d + 0.35)),
            material: stoneMat,
            at: SIMD3<Float>(pos.x, podiumH + 0.26, pos.z),
            name: "arcadeCorniceBeam"))
    }

    private static func addSkyscraper(
        to holder: Entity,
        at pos: SIMD3<Float>,
        width w: Float,
        depth d: Float,
        height h: Float,
        baseFacade: PhysicallyBasedMaterial,
        facadeTint: UIColor? = nil,
        podiumStone: PhysicallyBasedMaterial,
        awningMat: PhysicallyBasedMaterial,
        crown: PhysicallyBasedMaterial,
        pal: MaterialPalette,
        seed: Int,
        bank: CityMeshBank
    ) {
        let podiumH: Float = 5.0
        addColorfulGroundArcade(
            to: holder,
            at: pos,
            width: w,
            depth: d,
            height: podiumH,
            stoneMat: podiumStone,
            awningMat: awningMat,
            pal: pal,
            bank: bank)

        let startY = podiumH + 0.55
        let remainingH = max(10.0, h - startY)
        let hasSetback = h >= 34.0
        let mainH = hasSetback ? remainingH * 0.72 : remainingH
        let shaftW = w * 0.95
        let shaftD = d * 0.95
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(shaftW, mainH, shaftD)),
            material: scaledFacade(baseFacade, width: max(shaftW, shaftD), height: mainH, tintOverride: facadeTint),
            at: SIMD3<Float>(pos.x, startY + mainH * 0.5, pos.z),
            name: "archTowerShaft"))

        // Matching stone corner pilasters framing the colorful glass curtain wall
        let finW: Float = 0.58
        let fx = shaftW * 0.5 + 0.02
        let fz = shaftD * 0.5 + 0.02
        for sx: Float in [-1, 1] {
            for sz: Float in [-1, 1] {
                holder.addChild(bank.entity(
                    mesh: bank.box(SIMD3<Float>(finW, mainH, finW)),
                    material: podiumStone,
                    at: SIMD3<Float>(pos.x + sx * fx, startY + mainH * 0.5, pos.z + sz * fz),
                    name: "archCornerColumn"))
            }
        }

        var roofY = startY + mainH
        var topW = shaftW
        var topD = shaftD
        if hasSetback {
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(shaftW + 0.36, 0.48, shaftD + 0.36)),
                material: podiumStone,
                at: SIMD3<Float>(pos.x, roofY + 0.22, pos.z),
                name: "archSetbackBelt"))
            let upperH = remainingH - mainH
            topW = shaftW * 0.80
            topD = shaftD * 0.80
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(topW, upperH, topD)),
                material: scaledFacade(baseFacade, width: max(topW, topD), height: upperH, tintOverride: facadeTint),
                at: SIMD3<Float>(pos.x, roofY + upperH * 0.5, pos.z),
                name: "archTowerSetback"))
            roofY += upperH
        }

        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(topW + 0.40, 0.78, topD + 0.40)),
            material: podiumStone,
            at: SIMD3<Float>(pos.x, roofY + 0.38, pos.z),
            name: "archParapet"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(topW + 0.44, 0.26, topD + 0.44)),
            material: crown,
            at: SIMD3<Float>(pos.x, roofY + 0.88, pos.z),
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
        podiumStone: PhysicallyBasedMaterial,
        awningMat: PhysicallyBasedMaterial,
        pal: MaterialPalette,
        seed: Int,
        bank: CityMeshBank
    ) {
        let retailH: Float = 4.6
        let upperH = max(8.0, h - retailH)

        addColorfulGroundArcade(
            to: holder,
            at: pos,
            width: w,
            depth: d,
            height: retailH,
            stoneMat: podiumStone,
            awningMat: awningMat,
            pal: pal,
            bank: bank)

        let startY = retailH + 0.55
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w - 0.1, upperH, d - 0.1)),
            material: scaledFacade(baseFacade, width: max(w, d), height: upperH, tintOverride: tintOverride),
            at: SIMD3<Float>(pos.x, startY + upperH * 0.5, pos.z),
            name: "midUpperFloors"))

        let roofY = startY + upperH
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w + 0.42, 0.56, d + 0.42)),
            material: podiumStone,
            at: SIMD3<Float>(pos.x, roofY + 0.28, pos.z),
            name: "midCornice"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(w * 0.46, 1.35, d * 0.88)),
            material: podiumStone,
            at: SIMD3<Float>(pos.x, roofY + 1.05, pos.z),
            name: "midArtDecoCrown"))
        if abs(seed) % 2 == 0 {
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(w * 0.48, 0.22, d * 0.90)),
                material: pal.crownWarm,
                at: SIMD3<Float>(pos.x, roofY + 1.78, pos.z),
                name: "midCrownGlow"))
        }
    }
}
