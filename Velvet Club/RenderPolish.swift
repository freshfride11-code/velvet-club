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

    static func clearCachedIBL() {
        cachedDuskEnvironment = nil
        cachedGeneration = -1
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
        ibl.intensityExponent = 0.60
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
                                  vehicle: Bool = false) {
        walk(root) { model in
            guard var component = model.model else { return }
            component.materials = component.materials.map { material in
                polish(material, entityName: model.name, venue: venue,
                       vehicle: vehicle)
            }
            model.model = component
        }
    }

    /// Cars ship with authored CarPaint. Keep that colour, metal
    /// and roughness. The cast-skin pass keys off the USD body
    /// name and would otherwise flatten luxury paint to matte grey.
    static func preserveCarPaint(_ root: Entity) {
        polishLoadedAsset(root, venue: .street, vehicle: true)
    }

    private static func polish(_ material: RealityKit.Material,
                               entityName: String,
                               venue: Venue?,
                               vehicle: Bool) -> RealityKit.Material {
        let label = (entityName + " " + materialName(material)).lowercased()
        if var pbr = material as? PhysicallyBasedMaterial {
            if vehicle || isVehicleSurface(label) {
                return polishVehicle(pbr, label: label)
            }
            if isGlass(label) {
                pbr.blending = .transparent(
                    opacity: .init(scale: glassOpacity(for: venue)))
                pbr.roughness = .init(floatLiteral: 0.06)
                pbr.metallic = .init(floatLiteral: 0.0)
                return pbr
            }
            if isCastSurface(label) {
                pbr.metallic = .init(floatLiteral: 0.0)
                pbr.roughness = .init(floatLiteral: 0.55)
                return pbr
            }
            if isAsphalt(label) {
                // Wet evening asphalt sits in 0.58...0.68 so
                // stretched road quads stop throwing harsh
                // diagonal white streaks.
                pbr.roughness = .init(floatLiteral: Float(VelvetPackStore.number("road.roughness", 0.62)))
                pbr.metallic = .init(floatLiteral: Float(VelvetPackStore.number("road.metallic", 0.02)))
                return pbr
            }
            if isWetFloor(label) {
                pbr.roughness = .init(floatLiteral: 0.12)
                return pbr
            }
            return pbr
        }
        return material
    }

    /// Reel car recipe in RealityKit terms: detailed model,
    /// smooth clearcoat paint (no glitter texture), dark
    /// translucent glass, rough tyres, metallic rims. Values
    /// come from the downloaded pack config.
    private static func polishVehicle(
        _ material: PhysicallyBasedMaterial, label: String
    ) -> PhysicallyBasedMaterial {
        var pbr = material
        let car = VelvetPackStore.config.car
        func colour(_ values: [Float]) -> UIColor {
            UIColor(red: CGFloat(values.count > 0 ? values[0] : 1),
                    green: CGFloat(values.count > 1 ? values[1] : 1),
                    blue: CGFloat(values.count > 2 ? values[2] : 1),
                    alpha: 1)
        }
        if label.contains("glass") || label.contains("window")
            || label.contains("windshield") {
            pbr.baseColor = .init(tint: colour(car.glassTint))
            pbr.roughness = .init(floatLiteral: car.glassRoughness)
            pbr.metallic = .init(floatLiteral: 0)
            pbr.clearcoat = .init(floatLiteral: 1)
            pbr.clearcoatRoughness = .init(floatLiteral: 0.04)
            pbr.blending = .transparent(
                opacity: .init(scale: car.glassOpacity))
            return pbr
        }
        if label.contains("tire") || label.contains("tyre")
            || label.contains("rubber") {
            pbr.baseColor = .init(tint: colour(car.tireTint))
            pbr.roughness = .init(floatLiteral: car.tireRoughness)
            pbr.metallic = .init(floatLiteral: 0)
            pbr.clearcoat = .init(floatLiteral: 0)
            return pbr
        }
        if label.contains("rim") || label.contains("alloy")
            || label.contains("hub") || label.contains("chrome") {
            pbr.baseColor = .init(tint: colour(car.rimTint))
            pbr.roughness = .init(floatLiteral: car.rimRoughness)
            pbr.metallic = .init(floatLiteral: car.rimMetallic)
            pbr.clearcoat = .init(floatLiteral: 0.6)
            pbr.clearcoatRoughness = .init(floatLiteral: 0.12)
            return pbr
        }
        if label.contains("paint") || label.contains("body")
            || label.contains("carpaint") {
            // Solid tint removes the authored glitter/flake
            // texture that read as gold foil in sunlight.
            pbr.baseColor = .init(tint: colour(car.paintTint))
            pbr.roughness = .init(floatLiteral: car.paintRoughness)
            pbr.metallic = .init(floatLiteral: car.paintMetallic)
            pbr.clearcoat = .init(floatLiteral: car.clearcoat)
            pbr.clearcoatRoughness = .init(
                floatLiteral: car.clearcoatRoughness)
            return pbr
        }
        return pbr
    }

    private static func isGlass(_ label: String) -> Bool {
        label.contains("glass") && !label.contains("window")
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
            let bundleURL = Bundle.main.url(
                forResource: name, withExtension: ext)
            for url in packURLs + [bundleURL].compactMap({ $0 }) {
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
