//
//  PlayerAppearance.swift
//  Velvet Club
//
//  Creator data model and runtime material tinting.
//
//  The player bases are Louise (female) and Leonard (male),
//  one USDZ per clip. There is no separate hair or outfit
//  mesh to swap, so customisation is a tint pass over the
//  loaded model: traverse the player entity, match entity
//  and material names against skin, hair, outfit and shoe
//  keywords, and recolour the matching materials. Anything
//  that does not match keeps its shipped material, so a
//  renamed export degrades to the default look instead of
//  breaking. Original materials are cached by the caller
//  and every apply starts from the originals, so tints
//  never compound.
//
//  Hairstyle is one base style per character. The options
//  below scale the hair node for length and volume, and
//  only when the hair node origin sits at head height.
//  A skinned hair mesh with its origin at the feet is left
//  alone, because scaling it would move the hair, not
//  restyle it. On those exports the option is stored but
//  may show no visible change.
//

import Foundation
import RealityKit
import simd
import SwiftUI
import UIKit

/// One pickable colour. Stored by id in the appearance,
/// so renaming a label never breaks a saved look.
struct ColourOption: Identifiable, Equatable {
    let id: String
    let label: String
    let red: Double
    let green: Double
    let blue: Double

    var uiColor: UIColor {
        UIColor(red: CGFloat(red), green: CGFloat(green),
                blue: CGFloat(blue), alpha: 1)
    }

    var swiftUIColor: Color {
        Color(red: red, green: green, blue: blue)
    }
}

/// One hairstyle option. Same base hair mesh, scaled.
struct HairstyleOption: Identifiable, Equatable {
    let id: String
    let label: String
    let scale: SIMD3<Float>
}

/// Adult body proportion preset (bounded, tasteful).
struct BodyPresetOption: Identifiable, Equatable {
    let id: String
    let label: String
    let hipWidth: Float
    let waistWidth: Float
    let heightScale: Float
}

/// Fabric finish for short black dresses in RealityKit PBR.
enum BlackDressFinish: String, Codable, Equatable {
    case matteCrepe, satin, velvet, sequin, laceTrim
}

/// One tasteful adult short black dress option.
struct ShortBlackDressOption: Identifiable, Equatable {
    let id: String
    let label: String
    let silhouette: String
    let finish: BlackDressFinish
    let defaultShadeID: String
    let roughness: Float
    let metallic: Float
    let clearcoat: Float
}

/// The saved look. Gender picks the Louise or Leonard base
/// model. The rest are option ids from the catalogs below.
/// Outfit and shoe ids double as shop items: a colourway
/// is wearable only when its shop item is owned.
struct PlayerAppearance: Codable, Equatable {
    var gender: PlayerGender = .female
    var skinToneID: String = "medium"
    var hairColourID: String = "black"
    var outfitColourwayID: String = "midnight"
    var shoeColourID: String = "black"
    var hairstyleID: String = "natural"
    var bodyPresetID: String = "hourglass"
    var hipWidth: Float = 1.18
    var waistWidth: Float = 0.84
    var heightScale: Float = 1.0
    var blackDressID: String = "none"
    var blackShadeID: String = "obsidian"
    // Body shape, 0.82 to 1.30, 1 is the base model.
    // Applied as a root scale, so hourglass reads wider
    // at hips and bust with a narrower waist blend.
    var hips: Double = 1.0
    var waist: Double = 1.0
    var bust: Double = 1.0
    var shoulders: Double = 1.0
    var muscle: Double = 1.0
    var height: Double = 1.0
    var dressStyleID: String = "column"

    var bodyScale: SIMD3<Float> {
        let width = Float((hips * 0.45 + waist * 0.20
            + bust * 0.20 + shoulders * 0.15) * muscle)
        return SIMD3<Float>(width, Float(height), width)
    }

    enum CodingKeys: String, CodingKey {
        case gender, skinToneID, hairColourID
        case outfitColourwayID, shoeColourID, hairstyleID
        case hips, waist, bust, shoulders, muscle, height
        case dressStyleID, bodyPresetID, hipWidth, waistWidth, heightScale, blackDressID, blackShadeID
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        gender = try c.decodeIfPresent(PlayerGender.self, forKey: .gender) ?? .female
        skinToneID = try c.decodeIfPresent(String.self, forKey: .skinToneID) ?? "medium"
        hairColourID = try c.decodeIfPresent(String.self, forKey: .hairColourID) ?? "black"
        outfitColourwayID = try c.decodeIfPresent(String.self, forKey: .outfitColourwayID) ?? "midnight"
        shoeColourID = try c.decodeIfPresent(String.self, forKey: .shoeColourID) ?? "black"
        hairstyleID = try c.decodeIfPresent(String.self, forKey: .hairstyleID) ?? "natural"
        bodyPresetID = try c.decodeIfPresent(String.self, forKey: .bodyPresetID) ?? "hourglass"
        hipWidth = try c.decodeIfPresent(Float.self, forKey: .hipWidth) ?? 1.18
        waistWidth = try c.decodeIfPresent(Float.self, forKey: .waistWidth) ?? 0.84
        heightScale = try c.decodeIfPresent(Float.self, forKey: .heightScale) ?? 1.0
        blackDressID = try c.decodeIfPresent(String.self, forKey: .blackDressID) ?? "none"
        blackShadeID = try c.decodeIfPresent(String.self, forKey: .blackShadeID) ?? "obsidian"
        gender = try c.decodeIfPresent(
            PlayerGender.self, forKey: .gender) ?? .female
        skinToneID = try c.decodeIfPresent(
            String.self, forKey: .skinToneID) ?? "medium"
        hairColourID = try c.decodeIfPresent(
            String.self, forKey: .hairColourID) ?? "black"
        outfitColourwayID = try c.decodeIfPresent(
            String.self, forKey: .outfitColourwayID) ?? "midnight"
        shoeColourID = try c.decodeIfPresent(
            String.self, forKey: .shoeColourID) ?? "black"
        hairstyleID = try c.decodeIfPresent(
            String.self, forKey: .hairstyleID) ?? "natural"
        hips = try c.decodeIfPresent(Double.self, forKey: .hips) ?? 1
        waist = try c.decodeIfPresent(Double.self, forKey: .waist) ?? 1
        bust = try c.decodeIfPresent(Double.self, forKey: .bust) ?? 1
        shoulders = try c.decodeIfPresent(
            Double.self, forKey: .shoulders) ?? 1
        muscle = try c.decodeIfPresent(Double.self, forKey: .muscle) ?? 1
        height = try c.decodeIfPresent(Double.self, forKey: .height) ?? 1
        dressStyleID = try c.decodeIfPresent(
            String.self, forKey: .dressStyleID) ?? "column"
    }

    var skinTone: ColourOption {
        AppearanceCatalog.skinTones.first { $0.id == skinToneID }
            ?? AppearanceCatalog.skinTones[2]
    }

    var hairColour: ColourOption {
        AppearanceCatalog.hairColours.first { $0.id == hairColourID }
            ?? AppearanceCatalog.hairColours[0]
    }

    var outfitColourway: ColourOption {
        AppearanceCatalog.outfitColourways
            .first { $0.id == outfitColourwayID }
            ?? AppearanceCatalog.outfitColourways[0]
    }

    var shoeColour: ColourOption {
        AppearanceCatalog.shoeColours.first { $0.id == shoeColourID }
            ?? AppearanceCatalog.shoeColours[0]
    }

    var hairstyle: HairstyleOption {
        AppearanceCatalog.hairstyles.first { $0.id == hairstyleID }
            ?? AppearanceCatalog.hairstyles[0]
    }

    var bodyPreset: BodyPresetOption {
        AppearanceCatalog.bodyPresets.first { $0.id == bodyPresetID }
            ?? AppearanceCatalog.bodyPresets[0]
    }

    var blackDress: ShortBlackDressOption? {
        guard blackDressID != "none" else { return nil }
        return AppearanceCatalog.shortBlackDresses.first { $0.id == blackDressID }
    }

    var blackShade: ColourOption {
        AppearanceCatalog.blackShades.first { $0.id == blackShadeID }
            ?? AppearanceCatalog.blackShades[0]
    }
}

enum AppearanceCatalog {
    static let skinTones: [ColourOption] = [
        ColourOption(id: "fair", label: "Fair",
                     red: 0.96, green: 0.76, blue: 0.60),
        ColourOption(id: "light", label: "Light",
                     red: 0.90, green: 0.65, blue: 0.47),
        ColourOption(id: "medium", label: "Medium",
                     red: 0.78, green: 0.53, blue: 0.36),
        ColourOption(id: "tan", label: "Tan",
                     red: 0.64, green: 0.42, blue: 0.27),
        ColourOption(id: "deep", label: "Deep",
                     red: 0.45, green: 0.29, blue: 0.18),
        ColourOption(id: "rich", label: "Rich",
                     red: 0.32, green: 0.20, blue: 0.13)
    ]

    static let hairColours: [ColourOption] = [
        ColourOption(id: "black", label: "Black",
                     red: 0.05, green: 0.04, blue: 0.04),
        ColourOption(id: "brown", label: "Brown",
                     red: 0.30, green: 0.18, blue: 0.10),
        ColourOption(id: "auburn", label: "Auburn",
                     red: 0.45, green: 0.20, blue: 0.10),
        ColourOption(id: "blonde", label: "Blonde",
                     red: 0.85, green: 0.70, blue: 0.42),
        ColourOption(id: "red", label: "Red",
                     red: 0.65, green: 0.16, blue: 0.10),
        ColourOption(id: "pink", label: "Pink",
                     red: 0.92, green: 0.45, blue: 0.62),
        ColourOption(id: "blue", label: "Blue",
                     red: 0.20, green: 0.35, blue: 0.85),
        ColourOption(id: "silver", label: "Silver",
                     red: 0.78, green: 0.80, blue: 0.84)
    ]

    /// Outfit colourways. Midnight is the free starter.
    /// The rest are shop items, see ShopCatalog.
    static let outfitColourways: [ColourOption] = [
        ColourOption(id: "midnight", label: "Midnight",
                     red: 0.10, green: 0.10, blue: 0.18),
        ColourOption(id: "scarlet", label: "Scarlet",
                     red: 0.72, green: 0.08, blue: 0.14),
        ColourOption(id: "gold", label: "Gold",
                     red: 0.85, green: 0.65, blue: 0.20),
        ColourOption(id: "emerald", label: "Emerald",
                     red: 0.05, green: 0.45, blue: 0.30),
        ColourOption(id: "violet", label: "Violet",
                     red: 0.42, green: 0.20, blue: 0.68),
        ColourOption(id: "ivory", label: "Ivory",
                     red: 0.93, green: 0.90, blue: 0.82),
        ColourOption(id: "rose", label: "Rose",
                     red: 0.88, green: 0.42, blue: 0.55)
    ]

    /// Shoe colours. Black is the free starter.
    static let shoeColours: [ColourOption] = [
        ColourOption(id: "black", label: "Black",
                     red: 0.06, green: 0.06, blue: 0.07),
        ColourOption(id: "white", label: "White",
                     red: 0.94, green: 0.94, blue: 0.94),
        ColourOption(id: "red", label: "Red",
                     red: 0.75, green: 0.10, blue: 0.12),
        ColourOption(id: "gold", label: "Gold",
                     red: 0.88, green: 0.68, blue: 0.22),
        ColourOption(id: "silver", label: "Silver",
                     red: 0.80, green: 0.82, blue: 0.86)
    ]

    static let dressStyles: [(id: String, label: String)] = [
        ("column", "Short Black Column"),
        ("aline", "Short Black A-Line"),
        ("skater", "Short Black Skater"),
        ("wrap", "Short Black Wrap"),
        ("slip", "Short Black Slip"),
        ("offshoulder", "Short Black Off-Shoulder"),
        ("halter", "Short Black Halter"),
        ("sequin", "Short Black Sequin")
    ]

    static let hairstyles: [HairstyleOption] = [
        HairstyleOption(id: "natural", label: "Natural",
                        scale: SIMD3<Float>(1, 1, 1)),
        HairstyleOption(id: "long", label: "Long",
                        scale: SIMD3<Float>(1, 1.18, 1)),
        HairstyleOption(id: "volume", label: "Volume",
                        scale: SIMD3<Float>(1.12, 1.08, 1.12)),
        HairstyleOption(id: "sleek", label: "Sleek",
                        scale: SIMD3<Float>(0.94, 0.96, 0.94))
    ]

    static let bodyPresets: [BodyPresetOption] = [
        BodyPresetOption(id: "hourglass", label: "Hourglass", hipWidth: 1.22, waistWidth: 0.78, heightScale: 1.00),
        BodyPresetOption(id: "hourglassPetite", label: "Hourglass Petite", hipWidth: 1.18, waistWidth: 0.76, heightScale: 0.94),
        BodyPresetOption(id: "hourglassTall", label: "Hourglass Tall", hipWidth: 1.24, waistWidth: 0.79, heightScale: 1.07),
        BodyPresetOption(id: "curvyPear", label: "Curvy Pear", hipWidth: 1.26, waistWidth: 0.84, heightScale: 0.98),
        BodyPresetOption(id: "athletic", label: "Athletic", hipWidth: 1.02, waistWidth: 0.90, heightScale: 1.02),
        BodyPresetOption(id: "slender", label: "Slender", hipWidth: 0.90, waistWidth: 0.82, heightScale: 1.05),
        BodyPresetOption(id: "classic", label: "Classic", hipWidth: 1.04, waistWidth: 0.94, heightScale: 1.00),
        BodyPresetOption(id: "tailored", label: "Tailored", hipWidth: 0.96, waistWidth: 0.88, heightScale: 1.01)
    ]

    static let blackShades: [ColourOption] = [
        ColourOption(id: "obsidian", label: "Obsidian", red: 0.05, green: 0.05, blue: 0.06),
        ColourOption(id: "midnightOnyx", label: "Midnight Onyx", red: 0.06, green: 0.07, blue: 0.10),
        ColourOption(id: "velvetNoir", label: "Velvet Noir", red: 0.08, green: 0.06, blue: 0.10),
        ColourOption(id: "plumNoir", label: "Plum Noir", red: 0.11, green: 0.07, blue: 0.12),
        ColourOption(id: "charcoalNoir", label: "Charcoal Noir", red: 0.12, green: 0.12, blue: 0.14)
    ]

    static let shortBlackDresses: [ShortBlackDressOption] = [
        ShortBlackDressOption(id: "tailored_column_mini", label: "Column Mini", silhouette: "Fitted", finish: .matteCrepe, defaultShadeID: "obsidian", roughness: 0.76, metallic: 0.0, clearcoat: 0.0),
        ShortBlackDressOption(id: "aline_cocktail_mini", label: "A-Line Cocktail", silhouette: "A-Line", finish: .satin, defaultShadeID: "midnightOnyx", roughness: 0.24, metallic: 0.08, clearcoat: 0.45),
        ShortBlackDressOption(id: "skater_pleated_mini", label: "Pleated Skater", silhouette: "Skater", finish: .matteCrepe, defaultShadeID: "charcoalNoir", roughness: 0.72, metallic: 0.0, clearcoat: 0.0),
        ShortBlackDressOption(id: "wrap_velvet_mini", label: "Velvet Wrap", silhouette: "Wrap", finish: .velvet, defaultShadeID: "velvetNoir", roughness: 0.62, metallic: 0.04, clearcoat: 0.18),
        ShortBlackDressOption(id: "satin_slip_cocktail", label: "Satin Slip Mini", silhouette: "Bias Slip", finish: .satin, defaultShadeID: "obsidian", roughness: 0.20, metallic: 0.10, clearcoat: 0.55),
        ShortBlackDressOption(id: "off_shoulder_ruched_mini", label: "Off-Shoulder", silhouette: "Ruched", finish: .velvet, defaultShadeID: "plumNoir", roughness: 0.60, metallic: 0.04, clearcoat: 0.20),
        ShortBlackDressOption(id: "halter_neck_mini", label: "Halter Flare", silhouette: "Fit & Flare", finish: .satin, defaultShadeID: "midnightOnyx", roughness: 0.26, metallic: 0.08, clearcoat: 0.40),
        ShortBlackDressOption(id: "long_sleeve_velvet_mini", label: "Long-Sleeve Velvet", silhouette: "Fitted", finish: .velvet, defaultShadeID: "velvetNoir", roughness: 0.58, metallic: 0.05, clearcoat: 0.22),
        ShortBlackDressOption(id: "lace_trim_fit_flare", label: "Lace-Trim Flare", silhouette: "Fit & Flare", finish: .laceTrim, defaultShadeID: "obsidian", roughness: 0.68, metallic: 0.02, clearcoat: 0.10),
        ShortBlackDressOption(id: "sequin_party_mini", label: "Sequin Shift", silhouette: "Shift", finish: .sequin, defaultShadeID: "charcoalNoir", roughness: 0.18, metallic: 0.72, clearcoat: 0.85)
    ]
}

/// Applies an appearance to the player entity tree.
@MainActor
enum AppearanceTint {

    private enum Category {
        case skin, hair, outfit, shoes
    }

    /// Keyword match, most specific first. Shoes and hair
    /// before outfit, outfit before skin, so a node named
    /// DressBody reads as outfit and HairCap reads as hair.
    private static func category(forName name: String) -> Category? {
        let lower = name.lowercased()
        let shoeWords = ["shoe", "heel", "boot", "sneaker", "footwear"]
        let hairWords = ["hair", "wig", "ponytail", "braid"]
        let outfitWords = ["dress", "top", "shirt", "jacket", "pants",
                           "trouser", "bottom", "skirt", "suit",
                           "outfit", "cloth", "garment", "legs",
                           "sleeve", "blazer", "gown"]
        let skinWords = ["skin", "body", "face", "head", "arm",
                         "hand", "neck"]
        if shoeWords.contains(where: { lower.contains($0) }) { return .shoes }
        if hairWords.contains(where: { lower.contains($0) }) { return .hair }
        if outfitWords.contains(where: { lower.contains($0) }) { return .outfit }
        if skinWords.contains(where: { lower.contains($0) }) { return .skin }
        return nil
    }

    /// Material name when the material carries one. Read
    /// through reflection so an unnamed material type is a
    /// soft miss, not a compile or runtime failure.
    private static func materialName(_ material: RealityKit.Material) -> String {
        for child in Mirror(reflecting: material).children {
            if child.label == "name", let name = child.value as? String {
                return name
            }
        }
        return ""
    }

    /// One material recoloured. Textured PBR materials get
    /// the tint blended toward white, because the base
    /// colour multiplies the texture and a full-strength
    /// tint over a skin or dress texture reads too dark.
    /// Unknown material types pass through unchanged.
    private static func tinted(_ material: RealityKit.Material,
                               with colour: UIColor,
                               category: Category,
                               dress: ShortBlackDressOption? = nil) -> RealityKit.Material {
        let hdOutfits = HDAssetPackManager.shared.isInstalled(.outfitsHD)
        if var pbr = material as? PhysicallyBasedMaterial {
            if let dress {
                pbr.baseColor.tint = colour
                pbr.roughness = .init(floatLiteral: dress.roughness)
                pbr.metallic = .init(floatLiteral: dress.metallic)
                pbr.clearcoat = .init(floatLiteral: dress.clearcoat)
                pbr.clearcoatRoughness = .init(floatLiteral: 0.14)
                if hdOutfits {
                    let normKind: HDTextureKind
                    switch dress.finish {
                    case .velvet: normKind = .velvetNormal
                    case .satin: normKind = .satinNormal
                    case .sequin: normKind = .sequinNormal
                    case .laceTrim: normKind = .laceNormal
                    case .matteCrepe: normKind = .crepeNormal
                    }
                    if let nTex = HDProceduralPBRBank.shared.texture(for: normKind) {
                        pbr.normal = .init(texture: .init(nTex))
                    }
                    if dress.finish == .sequin,
                       let rTex = HDProceduralPBRBank.shared.texture(for: .sequinRoughness) {
                        pbr.roughness = .init(scale: 1.0, texture: .init(rTex))
                    }
                }
            } else if pbr.baseColor.texture != nil {
                pbr.baseColor.tint = blend(colour, towardWhite: 0.45)
            } else {
                pbr.baseColor.tint = colour
            }
            if hdOutfits && category == .skin,
               let poreTex = HDProceduralPBRBank.shared.texture(for: .skinPoreNormal) {
                pbr.normal = .init(texture: .init(poreTex))
            }
            return pbr
        }
        if var simple = material as? SimpleMaterial {
            simple.color.tint = colour
            if let dress {
                simple.roughness = .init(floatLiteral: dress.roughness)
                simple.metallic = .init(floatLiteral: dress.metallic)
            }
            return simple
        }
        if var unlit = material as? UnlitMaterial {
            unlit.color.tint = colour
            return unlit
        }
        return material
    }

    private static func blend(_ colour: UIColor,
                              towardWhite amount: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        colour.getRed(&r, green: &g, blue: &b, alpha: &a)
        return UIColor(red: r + (1 - r) * amount,
                       green: g + (1 - g) * amount,
                       blue: b + (1 - b) * amount, alpha: 1)
    }

    /// Recolours every matching model under root and scales
    /// the hair node and bounded adult body proportions.
    @discardableResult
    static func apply(_ appearance: PlayerAppearance, to root: Entity,
                      originalMaterials: inout [ObjectIdentifier: [RealityKit.Material]],
                      originalHairScales: inout [ObjectIdentifier: SIMD3<Float>])
        -> Int {
        var tintedCount = 0
        let activeDress = appearance.blackDress
        func colour(for category: Category) -> UIColor {
            switch category {
            case .skin: return appearance.skinTone.uiColor
            case .hair: return appearance.hairColour.uiColor
            case .outfit: return activeDress != nil ? appearance.blackShade.uiColor : appearance.outfitColourway.uiColor
            case .shoes: return appearance.shoeColour.uiColor
            }
        }

        // Apply bounded adult silhouette proportioning (keeps feet grounded at y = 0)
        let clampedH = min(max(appearance.heightScale, 0.90), 1.12)
        let clampedHip = min(max(appearance.hipWidth, 0.85), 1.30)
        let clampedWaist = min(max(appearance.waistWidth, 0.72), 1.18)
        let widthFactor: Float = 0.86 + (clampedHip - 1.0) * 0.28 + (clampedWaist - 0.90) * 0.14
        let depthFactor: Float = 0.92 + (clampedHip - 1.0) * 0.22
        root.scale = SIMD3<Float>(
            min(max(widthFactor, 0.88), 1.14),
            clampedH,
            min(max(depthFactor, 0.90), 1.12))

        // Category inherits down the tree, so a named group
        // such as Dress recolours its unnamed mesh children.
        func walk(_ entity: Entity, inherited: Category?) {
            if entity.name == "clubSign" { return }
            let entityCategory = category(forName: entity.name)
                ?? inherited
            if let model = entity as? ModelEntity,
               var component = model.model {
                let key = ObjectIdentifier(entity)
                if originalMaterials[key] == nil {
                    originalMaterials[key] = component.materials
                }
                let originals = originalMaterials[key] ?? component.materials
                var changed = false
                component.materials = originals.map { material in
                    let match = category(forName: materialName(material))
                        ?? entityCategory
                    guard let match else { return material }
                    changed = true
                    return tinted(material, with: colour(for: match),
                                  category: match,
                                  dress: match == .outfit ? activeDress : nil)
                }
                if changed {
                    model.model = component
                    tintedCount += 1
                }
            }
            if category(forName: entity.name) == .hair,
               entity.position.y > 1.0 {
                let key = ObjectIdentifier(entity)
                if originalHairScales[key] == nil {
                    originalHairScales[key] = entity.scale
                }
                let base = originalHairScales[key] ?? entity.scale
                entity.scale = base * appearance.hairstyle.scale
            }
            for child in entity.children {
                walk(child, inherited: entityCategory)
            }
        }
        walk(root, inherited: nil)
        return tintedCount
    }
}
