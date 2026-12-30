//
//  RenderPolish.swift
//  Velvet Club
//
//  Runtime lighting and material polish for the AA dusk
//  look: image based lighting from the shipped dusk HDRI,
//  directional sun shadows, dielectric cast materials and
//  translucent club or car glass. Every step is optional.
//  A missing HDRI or an unexpected material type leaves
//  the existing lights and USDZ materials in place.
//

import Foundation
import ImageIO
import RealityKit
import UIKit

@MainActor
enum RenderPolish {

    private static var cachedDuskEnvironment: EnvironmentResource?
    private static var cachedGeneration = -1
    // Pack surface textures by candidate name, nil
    // cached too so a missing map is looked up once.
    private static var packTextureCache:
        [String: TextureResource?] = [:]

    static func clearCachedIBL() {
        cachedDuskEnvironment = nil
        cachedGeneration = -1
        packTextureCache.removeAll()
    }

    /// First pack texture that loads from the
    /// candidate names, through the existing
    /// VelvetPackStore texture lookup. Cached per
    /// name until the pack generation clears it.
    private static func packTexture(
        named candidates: [String],
        semantic: TextureResource.Semantic
    ) -> TextureResource? {
        for name in candidates {
            if let cached = packTextureCache[name] {
                if let texture = cached { return texture }
                continue
            }
            var loaded: TextureResource?
            if let url = VelvetPackStore.textureURL(named: name) {
                loaded = try? TextureResource.load(
                    contentsOf: url,
                    withName: name,
                    options: .init(semantic: semantic))
            }
            packTextureCache[name] = .some(loaded)
            if let loaded { return loaded }
        }
        return nil
    }

    /// Loads the dusk equirectangular HDRI once and caches the
    /// compiled EnvironmentResource for instant reuse across
    /// venue switches.
    @MainActor
    static func applyImageBasedLighting(to root: Entity) async {
        let environment: EnvironmentResource
        if let cached = cachedDuskEnvironment,
           cachedGeneration == VelvetPackStore.generation {
            environment = cached
        } else {
            guard let image = loadEquirectangular() else { return }
            do {
                let compiled = try await EnvironmentResource(
                    equirectangular: image, withName: "VelvetDusk")
                cachedDuskEnvironment = compiled
                cachedGeneration = VelvetPackStore.generation
                environment = compiled
            } catch {
                // Point, spot and directional lights still carry
                // the scene if the HDRI cannot be compiled.
                return
            }
        }
        var ibl = ImageBasedLightComponent(source: .single(environment))
        ibl.intensityExponent = Float(VelvetPackStore.number(
            "render.iblExponent", 1.18))
        root.components.set(ibl)
        root.components.set(
            ImageBasedLightReceiverComponent(imageBasedLight: root))
    }

    /// Turns a directional light into a shadow caster.
    static func enableSunShadows(on light: Entity,
                                 maximumDistance: Float = 48) {
        var shadow = DirectionalLightComponent.Shadow(
            maximumDistance: maximumDistance, depthBias: 1.5)
        shadow.shadowProjection = .automatic(maximumDistance: maximumDistance)
        light.components.set(shadow)
    }

    /// Walks a loaded USDZ tree and repairs materials that
    /// shipped chrome-like: cast skin and cloth lose metal,
    /// glass becomes translucent, wet floors keep a tight
    /// roughness so neon and lamps read in the reflection.
    static func polishLoadedAsset(_ root: Entity, venue: Venue?,
                                  vehicle: Bool = false,
                                  carKind: String = "",
                                  seed: Int = 0) {
        walk(root) { model in
            guard var component = model.model else { return }
            component.materials = component.materials.map { material in
                polish(material, entityName: model.name, venue: venue,
                       vehicle: vehicle, carKind: carKind,
                       seed: seed)
            }
            model.model = component
        }
    }

    /// Cars keep their authored paint colour. The old
    /// pass replaced every paint/body material with one
    /// silver-grey pack tint, which is why the whole
    /// fleet went grey. Now the authored tint and
    /// texture stay, saturation is boosted, and only a
    /// genuinely pale/grey authored paint falls back to
    /// a vivid per-kind colour from the pack.
    static func preserveCarPaint(_ root: Entity,
                                 kind: String = "",
                                 seed: Int = 0) {
        polishLoadedAsset(root, venue: .street, vehicle: true,
                          carKind: kind, seed: seed)
    }

    private static func polish(_ material: RealityKit.Material,
                               entityName: String,
                               venue: Venue?,
                               vehicle: Bool,
                               carKind: String = "",
                               seed: Int = 0) -> RealityKit.Material {
        let label = (entityName + " " + materialName(material)).lowercased()
        if var pbr = material as? PhysicallyBasedMaterial {
            if vehicle || isVehicleSurface(label) {
                return polishVehicle(
                    pbr,
                    entityName: entityName.lowercased(),
                    materialName: materialName(material).lowercased(),
                    carKind: carKind, seed: seed)
            }
            if isNeon(label) {
                // Bloom approximation for USDZ signs:
                // no bloom pass, so emissive runs hot
                // enough to clip and reflect in the wet
                // road. A sign that shipped unlit gets
                // its own base colour as the glow.
                let bloom = Float(VelvetPackStore.number(
                    "render.neonBloomScale", 1.6))
                    * max(0, VelvetPackStore.config.sky.neonScale)
                    / 1.3
                if pbr.emissiveIntensity > 0.01 {
                    pbr.emissiveIntensity *= bloom
                } else {
                    pbr.emissiveColor = .init(
                        color: pbr.baseColor.tint)
                    pbr.emissiveIntensity = Float(
                        VelvetPackStore.number(
                            "render.neonBloomIntensity", 3.4))
                }
                pbr.roughness = .init(floatLiteral: Float(
                    VelvetPackStore.number(
                        "stream.neonRoughness", 0.22)))
                pbr.metallic = .init(floatLiteral: 0.0)
                return pbr
            }
            if isFoliage(label) {
                // Leaf translucency approximation: low
                // green emissive for sun through fronds.
                pbr.metallic = .init(floatLiteral: 0.0)
                pbr.roughness = .init(floatLiteral: Float(
                    VelvetPackStore.number(
                        "foliage.roughness", 0.72)))
                if pbr.emissiveIntensity < 0.01 {
                    pbr.emissiveColor = .init(color: UIColor(
                        red: 0.10, green: 0.38,
                        blue: 0.13, alpha: 1))
                    pbr.emissiveIntensity = Float(
                        VelvetPackStore.number(
                            "foliage.translucency", 0.18))
                }
                return pbr
            }
            if isWindow(label) {
                // Interior mapping approximation on
                // USDZ windows: pack interior texture as
                // emissive map where the window is lit,
                // clearcoat glass sheen over it.
                pbr.roughness = .init(floatLiteral: Float(
                    VelvetPackStore.number(
                        "weather.windowRoughness", 0.18)))
                pbr.metallic = .init(floatLiteral: 0.04)
                pbr.clearcoat = .init(floatLiteral: Float(
                    VelvetPackStore.number(
                        "window.clearcoat", 0.6)))
                pbr.clearcoatRoughness = .init(
                    floatLiteral: 0.12)
                if pbr.emissiveIntensity > 0.01 {
                    if let interior = packTexture(
                        named: ["tex-miami-window-interior",
                                "tex-window-interior",
                                "tex-miami-interior-window",
                                "tex-interior-window"],
                        semantic: .color) {
                        pbr.emissiveColor = .init(
                            color: pbr.emissiveColor.color,
                            texture: .init(interior))
                    }
                    pbr.emissiveIntensity *= Float(
                        VelvetPackStore.number(
                            "render.windowBloomScale", 1.35))
                }
                return pbr
            }
            if isGlass(label) {
                pbr.blending = .transparent(
                    opacity: .init(scale: glassOpacity(for: venue)))
                pbr.roughness = .init(floatLiteral: 0.06)
                pbr.metallic = .init(floatLiteral: 0.0)
                pbr.clearcoat = .init(floatLiteral: 0.8)
                pbr.clearcoatRoughness = .init(
                    floatLiteral: 0.06)
                return pbr
            }
            if isCastSurface(label) {
                pbr.metallic = .init(floatLiteral: 0.0)
                pbr.roughness = .init(floatLiteral: 0.55)
                return pbr
            }
            if isAsphalt(label) {
                // Wet Miami asphalt: tight roughness and
                // a clearcoat film so neon and the low
                // sun smear across it. A shipped
                // roughness map keeps its detail under a
                // wet scale instead of being flattened.
                if pbr.roughness.texture != nil {
                    pbr.roughness.scale = Float(
                        VelvetPackStore.number(
                            "road.wetRoughnessScale", 0.62))
                } else {
                    pbr.roughness = .init(floatLiteral: Float(VelvetPackStore.number("road.roughness", 0.44)))
                }
                if pbr.normal.texture == nil,
                   let normal = packTexture(
                    named: ["tex-miami-asphalt-normal",
                            "tex-asphalt-normal"],
                    semantic: .normal) {
                    pbr.normal = .init(texture: .init(normal))
                }
                pbr.metallic = .init(floatLiteral: Float(VelvetPackStore.number("road.metallic", 0.02)))
                pbr.clearcoat = .init(floatLiteral: Float(
                    VelvetPackStore.number(
                        "road.wetClearcoat", 0.35)))
                pbr.clearcoatRoughness = .init(
                    floatLiteral: Float(VelvetPackStore.number(
                        "road.wetClearcoatRoughness", 0.28)))
                return pbr
            }
            if let surface = packSurface(for: label) {
                // Miami PBR relief on USDZ ground and
                // facade surfaces that shipped flat:
                // normal and roughness maps join where
                // the asset has none, colour only where
                // it has no colour map of its own, so
                // authored paint is never overwritten.
                if pbr.baseColor.texture == nil,
                   let colour = packTexture(
                    named: surface.colour, semantic: .color) {
                    pbr.baseColor = .init(
                        tint: pbr.baseColor.tint,
                        texture: .init(colour))
                }
                if pbr.normal.texture == nil,
                   let normal = packTexture(
                    named: surface.normal, semantic: .normal) {
                    pbr.normal = .init(texture: .init(normal))
                }
                if pbr.roughness.texture == nil,
                   let rough = packTexture(
                    named: surface.rough, semantic: .raw) {
                    pbr.roughness = .init(
                        scale: surface.roughnessScale,
                        texture: .init(rough))
                }
                pbr.metallic = .init(floatLiteral: 0.0)
                return pbr
            }
            if isWetFloor(label) {
                pbr.roughness = .init(floatLiteral: Float(
                    VelvetPackStore.number(
                        "render.wetFloorRoughness", 0.12)))
                pbr.clearcoat = .init(floatLiteral: 0.5)
                pbr.clearcoatRoughness = .init(
                    floatLiteral: 0.10)
                return pbr
            }
            return pbr
        }
        return material
    }

    /// Reel car recipe in RealityKit terms, with the
    /// authored colour kept: clearcoat over the car's
    /// own paint, dark translucent glass, rough tyres,
    /// metallic rims, lenses and livery untouched.
    private static func polishVehicle(
        _ material: PhysicallyBasedMaterial,
        entityName: String,
        materialName: String,
        carKind: String,
        seed: Int
    ) -> PhysicallyBasedMaterial {
        var pbr = material
        let car = VelvetPackStore.config.car
        func colour(_ values: [Float]) -> UIColor {
            UIColor(red: CGFloat(values.count > 0 ? values[0] : 1),
                    green: CGFloat(values.count > 1 ? values[1] : 1),
                    blue: CGFloat(values.count > 2 ? values[2] : 1),
                    alpha: 1)
        }
        let name = materialName.isEmpty ? entityName : materialName
        // Cybertruck: grey steel body panels only.
        // Glass, tyres, rims and trim keep their own
        // slots and are never painted.
        if carKind.lowercased().contains("cyber") {
            if name.contains("glass") || name.contains("window") {
                pbr.baseColor = .init(tint: UIColor(red: 0.03, green: 0.05, blue: 0.07, alpha: 1))
                pbr.roughness = .init(floatLiteral: 0.08)
                pbr.metallic = .init(floatLiteral: 0.1)
                pbr.clearcoat = .init(floatLiteral: 1)
                pbr.blending = .transparent(opacity: .init(scale: 0.85))
                return pbr
            }
            if name.contains("tire") || name.contains("tyre") || entityName.contains("wheel") && !name.contains("rim") {
                pbr.baseColor = .init(tint: UIColor(red: 0.015, green: 0.015, blue: 0.015, alpha: 1))
                pbr.roughness = .init(floatLiteral: 0.94)
                pbr.metallic = .init(floatLiteral: 0)
                pbr.clearcoat = .init(floatLiteral: 0)
                return pbr
            }
            if name.contains("rim") || name.contains("trim") {
                return pbr
            }
            if name.contains("steel") || name.contains("body") || entityName.contains("body") {
                pbr.baseColor = .init(tint: UIColor(red: 0.42, green: 0.44, blue: 0.46, alpha: 1))
                pbr.roughness = .init(floatLiteral: 0.34)
                pbr.metallic = .init(floatLiteral: 0.85)
                pbr.clearcoat = .init(floatLiteral: 0.25)
                return pbr
            }
            return pbr
        }
        if name.contains("glass") || name.contains("window")
            || name.contains("windshield") {
            pbr.baseColor = .init(tint: colour(car.glassTint))
            pbr.roughness = .init(floatLiteral: car.glassRoughness)
            pbr.metallic = .init(floatLiteral: 0)
            pbr.clearcoat = .init(floatLiteral: 1)
            pbr.clearcoatRoughness = .init(floatLiteral: 0.04)
            pbr.blending = .transparent(
                opacity: .init(scale: car.glassOpacity))
            return pbr
        }
        if name.contains("tire") || name.contains("tyre")
            || name.contains("rubber") {
            pbr.baseColor = .init(tint: colour(car.tireTint))
            pbr.roughness = .init(floatLiteral: car.tireRoughness)
            pbr.metallic = .init(floatLiteral: 0)
            pbr.clearcoat = .init(floatLiteral: 0)
            return pbr
        }
        if name.contains("rim") || name.contains("alloy")
            || name.contains("hub") || name.contains("chrome") {
            pbr.roughness = .init(floatLiteral: car.rimRoughness)
            pbr.metallic = .init(floatLiteral: car.rimMetallic)
            pbr.clearcoat = .init(floatLiteral: 0.6)
            pbr.clearcoatRoughness = .init(floatLiteral: 0.12)
            return pbr
        }
        // Lenses, livery, decals, seats and trim keep
        // exactly what the asset shipped with.
        let keepAuthored = [
            "lens", "tail", "headlamp", "headlight",
            "amber", "side", "livery", "decal", "logo",
            "seat", "interior", "dashboard", "trim",
            "dark", "black", "grille", "exhaust",
            "plate", "mirror"
        ]
        if keepAuthored.contains(where: { name.contains($0) }) {
            return pbr
        }
        let paintNames = [
            "paint", "carpaint", "pearl", "midnight",
            "obsidian", "crimson", "champagne", "sage",
            "turquoise", "coral", "seafoam", "gold",
            "silver", "cream", "color_", "colour_",
            "red", "blue", "green", "yellow", "orange",
            "purple", "pink", "teal", "bronze", "copper"
        ]
        let isPaint = paintNames.contains {
            name.contains($0)
        } || entityName.contains("body")
            || entityName.contains("paint")
        guard isPaint else { return pbr }

        // Preserve the authored colour. Boost its
        // saturation so reds, blues and yellows read
        // vivid at golden hour instead of washed out.
        let authored = pbr.baseColor.tint
        let boosted = saturationBoosted(
            authored, factor: CGFloat(car.paintSaturation))
        if saturation(of: authored)
            >= CGFloat(VelvetPackStore.number(
                "car.paintPaleSaturation", 0.16)) {
            pbr.baseColor.tint = boosted
        } else if pbr.baseColor.texture == nil {
            // Pale or grey authored paint with no
            // texture carrying the colour: use the
            // vivid per-kind pack colour. Police and
            // taxi keep their authored livery colours.
            if carKind != "police" && carKind != "taxi",
               let vivid = vividPaint(
                kind: carKind, seed: seed) {
                pbr.baseColor.tint = vivid
            } else {
                pbr.baseColor.tint = boosted
            }
        }
        // A textured paint keeps its texture: the
        // colour lives there and stripping it is what
        // turned cars white and grey.
        pbr.roughness = .init(floatLiteral: car.paintRoughness)
        pbr.metallic = .init(floatLiteral: car.paintMetallic)
        pbr.clearcoat = .init(floatLiteral: car.clearcoat)
        pbr.clearcoatRoughness = .init(
            floatLiteral: car.clearcoatRoughness)
        return pbr
    }

    private static func saturation(of colour: UIColor)
        -> CGFloat {
        var hue: CGFloat = 0
        var sat: CGFloat = 0
        var bright: CGFloat = 0
        var alpha: CGFloat = 0
        guard colour.getHue(&hue, saturation: &sat,
                            brightness: &bright,
                            alpha: &alpha) else { return 0 }
        return sat
    }

    private static func saturationBoosted(
        _ colour: UIColor, factor: CGFloat) -> UIColor {
        var hue: CGFloat = 0
        var sat: CGFloat = 0
        var bright: CGFloat = 0
        var alpha: CGFloat = 0
        guard colour.getHue(&hue, saturation: &sat,
                            brightness: &bright,
                            alpha: &alpha) else { return colour }
        return UIColor(
            hue: hue,
            saturation: min(1, sat * factor),
            brightness: min(1, bright * CGFloat(
                VelvetPackStore.number(
                    "car.paintBrightnessScale", 1.04))),
            alpha: alpha)
    }

    /// Vivid fallback paint per car kind: pack carDefs
    /// paint first, then the authored palette, varied
    /// by seed so a row of the same kind is not one
    /// flat colour. Never silver, never grey.
    private static func vividPaint(kind: String, seed: Int)
        -> UIColor? {
        if let rgb = VelvetPackStore.config
            .carDefs[kind]?.paint, rgb.count >= 3 {
            return UIColor(red: CGFloat(rgb[0]),
                           green: CGFloat(rgb[1]),
                           blue: CGFloat(rgb[2]), alpha: 1)
        }
        let palette: [(CGFloat, CGFloat, CGFloat)] = [
            (0.85, 0.06, 0.10),  // red
            (0.05, 0.35, 0.95),  // blue
            (0.98, 0.55, 0.04),  // orange
            (0.05, 0.70, 0.45),  // teal green
            (0.55, 0.10, 0.85),  // purple
            (0.98, 0.80, 0.05),  // yellow
            (0.95, 0.20, 0.55),  // pink
            (0.10, 0.75, 0.90),  // cyan
            (0.20, 0.85, 0.15),  // green
            (0.65, 0.05, 0.25)   // burgundy
        ]
        var hash = seed
        for scalar in kind.unicodeScalars {
            hash = hash &* 31 &+ Int(scalar.value)
        }
        let pick = palette[(hash & 0x7fffffff) % palette.count]
        return UIColor(red: pick.0, green: pick.1,
                       blue: pick.2, alpha: 1)
    }

    private static func isGlass(_ label: String) -> Bool {
        label.contains("glass") && !label.contains("window")
    }

    private static func isNeon(_ label: String) -> Bool {
        let keys = ["neon", "marquee", "signage",
                    "glowsign", "sign_glow", "signglow"]
        return keys.contains(where: { label.contains($0) })
    }

    private static func isFoliage(_ label: String) -> Bool {
        if label.contains("trunk") || label.contains("bark") {
            return false
        }
        let keys = ["frond", "foliage", "leaf", "leaves",
                    "palmcrown", "palm_crown", "canopy"]
        return keys.contains(where: { label.contains($0) })
    }

    private static func isWindow(_ label: String) -> Bool {
        label.contains("window") || label.contains("litwin")
    }

    /// Miami pack PBR set for a USDZ surface label,
    /// or nil when the label is not a ground or
    /// facade surface the pack textures belong on.
    private static func packSurface(
        for label: String
    ) -> (colour: [String], normal: [String],
          rough: [String], roughnessScale: Float)? {
        func set(_ base: String, _ legacy: String,
                 _ scale: Float)
            -> (colour: [String], normal: [String],
                rough: [String], roughnessScale: Float) {
            (colour: ["\(base)-color", "\(legacy)-color"],
             normal: ["\(base)-normal", "\(legacy)-normal"],
             rough: ["\(base)-rough", "\(base)-roughness",
                     "\(legacy)-rough"],
             roughnessScale: scale)
        }
        if label.contains("sidewalk")
            || label.contains("pavement")
            || label.contains("promenade")
            || label.contains("plazastone")
            || label.contains("curb") {
            return set("tex-miami-sidewalk", "tex-sidewalk",
                       Float(VelvetPackStore.number(
                        "sidewalk.roughnessScale", 0.9)))
        }
        if label.contains("sand") || label.contains("beach") {
            return set("tex-miami-sand", "tex-sand", 1.0)
        }
        if label.contains("boardwalk")
            || label.contains("plank") {
            return set("tex-miami-boardwalk", "tex-boardwalk",
                       1.0)
        }
        if label.contains("stucco")
            || label.contains("facade")
            || label.contains("plaster") {
            return set("tex-miami-stucco", "tex-stucco",
                       Float(VelvetPackStore.number(
                        "stucco.roughnessScale", 0.92)))
        }
        return nil
    }

    private static func isVehicleSurface(_ label: String) -> Bool {
        let keys = ["carpaint", "tirerubber", "alloyrim", "trafficwheel"]
        if keys.contains(where: { label.contains($0) }) { return true }
        // Traffic USDZ body prim is named Body. Do not treat it as cast skin.
        return label.split(separator: " ").contains("body")
    }

    private static func isCastSurface(_ label: String) -> Bool {
        let keys = ["skin", "body", "head", "hair", "cloth", "dress",
                    "shirt", "jacket", "suit", "opacity", "ch07",
                    "ch31", "f022", "f010", "m007", "m001", "leg"]
        return keys.contains(where: { label.contains($0) })
    }

    private static func isAsphalt(_ label: String) -> Bool {
        label.contains("asphalt") || label.contains("road")
            || label.contains("streetground")
    }

    private static func isWetFloor(_ label: String) -> Bool {
        label.contains("floordark")
            || label.contains("marble") || label.contains("poolwater")
            || label.contains("deck")
    }

    private static func glassOpacity(for venue: Venue?) -> Float {
        venue == .club ? 0.28 : 0.34
    }

    private static func materialName(_ material: RealityKit.Material) -> String {
        for child in Mirror(reflecting: material).children {
            if child.label == "name", let name = child.value as? String {
                return name
            }
        }
        return ""
    }

    private static func walk(_ entity: Entity, visit: (ModelEntity) -> Void) {
        if let model = entity as? ModelEntity {
            visit(model)
        }
        for child in entity.children {
            walk(child, visit: visit)
        }
    }

    /// Pack HDRI first (textures/, sky/, then the pack root
    /// paths), bundled copy second. A pack file that fails
    /// to decode falls through to the bundle instead of
    /// leaving the scene without image based light.
    private static func loadEquirectangular() -> CGImage? {
        let candidates = [
            ("tex-miami-sky-2k", "jpg"),
            ("tex-miami-sunset-ibl", "jpg"),
            ("dusk-hdri", "jpg"),
            ("dusk", "png")
        ]
        for (name, ext) in candidates {
            let packURLs = [
                VelvetPackStore.textureURL(named: name),
                VelvetPackStore.skyTextureURL(named: name),
                VelvetPackStore.fileURL(
                    relativePath: "sky/\(name).\(ext)"),
                VelvetPackStore.fileURL(
                    relativePath: "textures/\(name).\(ext)")
            ].compactMap { $0 }
            let bundleURLs = [
                Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "AssetsLook"),
                Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "VelvetDusk.skybox"),
                Bundle.main.url(forResource: name, withExtension: ext)
            ].compactMap { $0 }
            for url in packURLs + bundleURLs {
                if let source = CGImageSourceCreateWithURL(
                    url as CFURL, nil),
                   let image = CGImageSourceCreateImageAtIndex(
                    source, 0, nil) {
                    return image
                }
            }
        }
        return nil
    }
}
