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
        case dressStyleID
    }

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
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

    @MainActor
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

    // Remote-catalogue lookups, used by the tint pass
    // and creator so pack colours and labels apply live.
    @MainActor var remoteSkinTone: ColourOption {
        AppearanceCatalog.remoteSkinTones.first { $0.id == skinToneID }
            ?? skinTone
    }
    @MainActor var remoteHairColour: ColourOption {
        AppearanceCatalog.remoteHairColours.first { $0.id == hairColourID }
            ?? hairColour
    }
    @MainActor var remoteShoeColour: ColourOption {
        AppearanceCatalog.remoteShoeColours.first { $0.id == shoeColourID }
            ?? shoeColour
    }
    @MainActor var remoteHairstyle: HairstyleOption {
        AppearanceCatalog.remoteHairstyles.first { $0.id == hairstyleID }
            ?? hairstyle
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

    /// Bundled outfit colourways. Midnight is the free
    /// starter. The rest are shop items, see ShopCatalog.
    static let bundledOutfitColourways: [ColourOption] = [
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

    /// Bundled colourways plus pack config colourways.
    /// A pack entry with a bundled id recolours that
    /// entry in place; new ids append in pack order.
    /// outfitDefs (by colourway id or outfit-<id>) and
    /// uiColors/text overrides apply on top, and the
    /// creator.outfitColourways list can reorder or
    /// hide options. Read live, so a pack applied
    /// mid-session shows in the creator and shop
    /// without relaunching.
    @MainActor
    static var outfitColourways: [ColourOption] {
        var merged = bundledOutfitColourways
        for entry in VelvetPackStore.config.outfitColourways {
            guard !entry.id.isEmpty else { continue }
            let option = ColourOption(
                id: entry.id, label: entry.label,
                red: min(max(Double(entry.red), 0), 1),
                green: min(max(Double(entry.green), 0), 1),
                blue: min(max(Double(entry.blue), 0), 1))
            if let index = merged.firstIndex(
                where: { $0.id == entry.id }) {
                merged[index] = option
            } else {
                merged.append(option)
            }
        }
        // outfitDefs: relabel/recolour bundled ids and
        // add new colourways that carry an rgb.
        for (key, def) in VelvetPackStore.config.outfitDefs
            .sorted(by: { $0.key < $1.key }) {
            let id = key.hasPrefix("outfit-")
                ? String(key.dropFirst("outfit-".count)) : key
            guard !id.isEmpty else { continue }
            if let index = merged.firstIndex(where: { $0.id == id }) {
                let base = merged[index]
                let rgb = def.rgb ?? []
                merged[index] = ColourOption(
                    id: id,
                    label: def.label ?? base.label,
                    red: rgb.count > 0 ? min(max(Double(rgb[0]), 0), 1) : base.red,
                    green: rgb.count > 1 ? min(max(Double(rgb[1]), 0), 1) : base.green,
                    blue: rgb.count > 2 ? min(max(Double(rgb[2]), 0), 1) : base.blue)
            } else if let rgb = def.rgb, rgb.count >= 3 {
                merged.append(ColourOption(
                    id: id, label: def.label ?? id,
                    red: min(max(Double(rgb[0]), 0), 1),
                    green: min(max(Double(rgb[1]), 0), 1),
                    blue: min(max(Double(rgb[2]), 0), 1)))
            }
        }
        let relabelled = merged.map {
            remoteColour($0, group: "outfit")
        }
        return ordered(relabelled,
                       listKey: "creator.outfitColourways")
    }

    /// One bundled colour with uiColors and text label
    /// overrides for its group, e.g. creator.skin.fair
    /// in uiColors and text.creator.skin.fair in texts.
    @MainActor
    static func remoteColour(_ option: ColourOption,
                             group: String) -> ColourOption {
        let rgb = VelvetPackStore.config.uiColors[
            "creator.\(group).\(option.id)"] ?? []
        return ColourOption(
            id: option.id,
            label: VelvetPackStore.text(
                "text.creator.\(group).\(option.id)", option.label),
            red: rgb.count > 0 ? min(max(Double(rgb[0]), 0), 1) : option.red,
            green: rgb.count > 1 ? min(max(Double(rgb[1]), 0), 1) : option.green,
            blue: rgb.count > 2 ? min(max(Double(rgb[2]), 0), 1) : option.blue)
    }

    /// Order and filter a catalogue by a remote id list.
    /// The default list is every bundled id in order, so
    /// no pack means no change. Unknown ids are ignored;
    /// an empty result falls back to the full catalogue
    /// so the creator never shows an empty picker.
    @MainActor
    static func ordered<T: Identifiable>(
        _ options: [T], listKey: String
    ) -> [T] where T.ID == String {
        let ids = VelvetPackStore.list(listKey, options.map(\.id))
        let picked = ids.compactMap { id in
            options.first { $0.id == id }
        }
        return picked.isEmpty ? options : picked
    }

    @MainActor
    static var remoteSkinTones: [ColourOption] {
        ordered(skinTones.map { remoteColour($0, group: "skin") },
                listKey: "creator.skinTones")
    }

    @MainActor
    static var remoteHairColours: [ColourOption] {
        ordered(hairColours.map { remoteColour($0, group: "hair") },
                listKey: "creator.hairColours")
    }

    @MainActor
    static var remoteShoeColours: [ColourOption] {
        ordered(shoeColours.map { remoteColour($0, group: "shoes") },
                listKey: "creator.shoeColours")
    }

    @MainActor
    static var remoteDressStyles: [(id: String, label: String)] {
        let labelled = dressStyles.map {
            (id: $0.id,
             label: VelvetPackStore.text(
                 "text.creator.dress.\($0.id)", $0.label))
        }
        let ids = VelvetPackStore.list(
            "creator.dressStyles", labelled.map { $0.id })
        let picked = ids.compactMap { id in
            labelled.first { $0.id == id }
        }
        return picked.isEmpty ? labelled : picked
    }

    @MainActor
    static var remoteHairstyles: [HairstyleOption] {
        let scaled = hairstyles.map { style in
            HairstyleOption(
                id: style.id,
                label: VelvetPackStore.text(
                    "text.creator.hairstyle.\(style.id)", style.label),
                scale: SIMD3<Float>(
                    Float(VelvetPackStore.number(
                        "creator.hairstyle.\(style.id).scaleX",
                        Double(style.scale.x))),
                    Float(VelvetPackStore.number(
                        "creator.hairstyle.\(style.id).scaleY",
                        Double(style.scale.y))),
                    Float(VelvetPackStore.number(
                        "creator.hairstyle.\(style.id).scaleZ",
                        Double(style.scale.z)))))
        }
        return ordered(scaled, listKey: "creator.hairstyles")
    }

    /// Remote price for an outfit colourway. Checks the
    /// outfit.<id>.price price key first, then the
    /// shop item and outfitDefs entry for the id.
    @MainActor
    static func outfitPrice(id: String, bundled: Int) -> Int {
        let byID = VelvetPackStore.price("outfit-\(id)", bundled)
        let byDef = VelvetPackStore.price(id, byID)
        return VelvetPackStore.price("outfit.\(id).price", byDef)
    }

    @MainActor
    static func shoePrice(id: String, bundled: Int) -> Int {
        let byID = VelvetPackStore.price("shoes-\(id)", bundled)
        return VelvetPackStore.price("shoes.\(id).price", byID)
    }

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
        let shoeWords = VelvetPackStore.list(
            "creator.keywords.shoes",
            ["shoe", "heel", "boot", "sneaker", "footwear"])
        let hairWords = VelvetPackStore.list(
            "creator.keywords.hair",
            ["hair", "wig", "ponytail", "braid"])
        let outfitWords = VelvetPackStore.list(
            "creator.keywords.outfit",
            ["dress", "top", "shirt", "jacket", "pants",
             "trouser", "bottom", "skirt", "suit",
             "outfit", "cloth", "garment", "legs",
             "sleeve", "blazer", "gown"])
        let skinWords = VelvetPackStore.list(
            "creator.keywords.skin",
            ["skin", "body", "face", "head", "arm",
             "hand", "neck"])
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
                               with colour: UIColor) -> RealityKit.Material {
        if var pbr = material as? PhysicallyBasedMaterial {
            if pbr.baseColor.texture != nil {
                pbr.baseColor.tint = blend(colour, towardWhite: CGFloat(VelvetPackStore.number("creator.tintBlendToWhite", 0.45)))
            } else {
                pbr.baseColor.tint = colour
            }
            return pbr
        }
        if var simple = material as? SimpleMaterial {
            simple.color.tint = colour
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
    /// the hair node when it is safe to. Originals are
    /// cached on first sight per entity, so repeat applies
    /// start from the shipped materials. Returns how many
    /// model entities were tinted, for status reporting.
    @discardableResult
    static func apply(_ appearance: PlayerAppearance, to root: Entity,
                      originalMaterials: inout [ObjectIdentifier: [RealityKit.Material]],
                      originalHairScales: inout [ObjectIdentifier: SIMD3<Float>])
        -> Int {
        var tintedCount = 0
        func colour(for category: Category) -> UIColor {
            switch category {
            case .skin: return appearance.remoteSkinTone.uiColor
            case .hair: return appearance.remoteHairColour.uiColor
            case .outfit: return appearance.outfitColourway.uiColor
            case .shoes: return appearance.remoteShoeColour.uiColor
            }
        }
        // Category inherits down the tree, so a named group
        // such as Dress recolours its unnamed mesh children.
        func walk(_ entity: Entity, inherited: Category?) {
            if VelvetPackStore.list("creator.tintSkipNames", ["clubSign"])
                .contains(entity.name) { return }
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
                    return tinted(material, with: colour(for: match))
                }
                if changed {
                    model.model = component
                    tintedCount += 1
                }
            }
            if category(forName: entity.name) == .hair,
               entity.position.y > Float(VelvetPackStore.number("creator.hairScaleMinY", 1.0)) {
                let key = ObjectIdentifier(entity)
                if originalHairScales[key] == nil {
                    originalHairScales[key] = entity.scale
                }
                let base = originalHairScales[key] ?? entity.scale
                entity.scale = base * appearance.remoteHairstyle.scale
            }
            for child in entity.children {
                walk(child, inherited: entityCategory)
            }
        }
        walk(root, inherited: nil)
        return tintedCount
    }
}
