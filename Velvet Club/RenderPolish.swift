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

    static func clearCachedIBL() {
        cachedDuskEnvironment = nil
    }

    /// Loads the dusk equirectangular HDRI once and caches the
    /// compiled EnvironmentResource for instant reuse across
    /// venue switches.
    @MainActor
    static func applyImageBasedLighting(to root: Entity) async {
        let environment: EnvironmentResource
        if let cached = cachedDuskEnvironment {
            environment = cached
        } else {
            guard let image = loadEquirectangular() else { return }
            do {
                let compiled = try await EnvironmentResource(
                    equirectangular: image, withName: "VelvetDusk")
                cachedDuskEnvironment = compiled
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
    static func preserveCarPaint(_ root: Entity, isHero: Bool = false) {
        polishLoadedAsset(root, venue: .street, vehicle: true)
        let config = GraphicsQualityStore.current
        CarPaintShader.apply(
            to: root,
            clearcoatFlake: config.clearcoatFlakePaint,
            dynamicReflections: config.dynamicReflections,
            isHeroCar: isHero
        )
    }

    private static func polish(_ material: RealityKit.Material,
                               entityName: String,
                               venue: Venue?,
                               vehicle: Bool) -> RealityKit.Material {
        let label = (entityName + " " + materialName(material)).lowercased()
        if var pbr = material as? PhysicallyBasedMaterial {
            if vehicle || isVehicleSurface(label) {
                return polishVehicleMaterial(pbr, label: label)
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
                // Dark wet evening asphalt with subtle clearcoat puddle sheen
                // (neutral dark base so neon reflections never turn purple).
                pbr.roughness = .init(floatLiteral: 0.34)
                pbr.metallic = .init(floatLiteral: 0.02)
                pbr.clearcoat = .init(floatLiteral: 0.42)
                pbr.clearcoatRoughness = .init(floatLiteral: 0.18)
                return pbr
            }
            if isWetFloor(label) {
                pbr.roughness = .init(floatLiteral: 0.08)
                pbr.clearcoat = .init(floatLiteral: 0.85)
                pbr.clearcoatRoughness = .init(floatLiteral: 0.05)
                return pbr
            }
            return pbr
        }
        return material
    }

    /// Automotive clearcoat paint, smoked reflective windshield/windows,
    /// bright alloy rims/grille, and satin-dark rubber tires.
    private static func polishVehicleMaterial(
        _ material: PhysicallyBasedMaterial,
        label: String
    ) -> PhysicallyBasedMaterial {
        var pbr = material
        if label.contains("glass") || label.contains("window") || label.contains("windshield") {
            pbr.baseColor = .init(tint: UIColor(red: 0.04, green: 0.06, blue: 0.10, alpha: 1))
            pbr.roughness = .init(floatLiteral: 0.04)
            pbr.metallic = .init(floatLiteral: 0.14)
            pbr.clearcoat = .init(floatLiteral: 1.0)
            pbr.clearcoatRoughness = .init(floatLiteral: 0.03)
            pbr.blending = .transparent(opacity: .init(scale: 0.72))
            return pbr
        }
        if label.contains("tire") || label.contains("rubber") {
            pbr.baseColor = .init(tint: UIColor(red: 0.08, green: 0.085, blue: 0.095, alpha: 1))
            pbr.roughness = .init(floatLiteral: 0.78)
            pbr.metallic = .init(floatLiteral: 0.0)
            pbr.clearcoat = .init(floatLiteral: 0.0)
            if HDAssetPackManager.shared.isInstalled(.vehiclesHD),
               let treadTex = HDProceduralPBRBank.shared.texture(for: .tireTreadNormal) {
                pbr.normal = .init(texture: .init(treadTex))
            }
            return pbr
        }
        if label.contains("rim") || label.contains("alloy") || label.contains("chrome")
            || label.contains("grille") || label.contains("exhaust") || label.contains("trim") {
            pbr.roughness = .init(floatLiteral: 0.16)
            pbr.metallic = .init(floatLiteral: 0.92)
            pbr.clearcoat = .init(floatLiteral: 0.6)
            pbr.clearcoatRoughness = .init(floatLiteral: 0.08)
            return pbr
        }
        if label.contains("headlight") || label.contains("taillight") || label.contains("lamp") {
            pbr.roughness = .init(floatLiteral: 0.08)
            pbr.clearcoat = .init(floatLiteral: 1.0)
            return pbr
        }
        // Car paint body panels: glossy metallic-flake basecoat + crisp automotive clearcoat
        pbr.roughness = .init(floatLiteral: 0.18)
        pbr.metallic = .init(floatLiteral: 0.62)
        pbr.specular = .init(floatLiteral: 0.88)
        pbr.clearcoat = .init(floatLiteral: 1.0)
        pbr.clearcoatRoughness = .init(floatLiteral: 0.05)
        if HDAssetPackManager.shared.isInstalled(.vehiclesHD),
           let flakeTex = HDProceduralPBRBank.shared.texture(for: .carFlakeNormal) {
            pbr.normal = .init(texture: .init(flakeTex))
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

    private static func loadEquirectangular() -> CGImage? {
        let candidates = [
            ("dusk-hdri", "jpg"),
            ("dusk", "png")
        ]
        for (name, ext) in candidates {
            if let url = Bundle.main.url(forResource: name, withExtension: ext),
               let source = CGImageSourceCreateWithURL(url as CFURL, nil),
               let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                return image
            }
        }
        return nil
    }
}
