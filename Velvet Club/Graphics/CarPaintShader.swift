//
//  CarPaintShader.swift
//  Velvet Club
//
//  Techniques #2 (Clearcoat Flake Paint) and #3 (Dynamic Fresnel Reflections):
//  upgrades vehicle paint PhysicallyBasedMaterials to the ClearcoatFlake Metal
//  CustomMaterial (.clearcoat lighting model), with safe native clearcoat
//  fallback and non-compounding material caching so toggling On/Off restores
//  the exact original USDZ materials.
//

import Foundation
import Metal
import RealityKit
import UIKit
import simd

@MainActor
enum CarPaintShader {

    private struct CachedMaterials {
        weak var entity: ModelEntity?
        let materials: [RealityKit.Material]
    }

    private static let shaderName = "clearcoatFlakeSurface"
    private static var initialized = false
    private static var cachedSurfaceShader: CustomMaterial.SurfaceShader?
    private static var originalMaterials: [ObjectIdentifier: CachedMaterials] = [:]

    /// True when the compiled Metal surface shader loaded cleanly.
    private(set) static var isMetalShaderActive: Bool = false

    static var statusLabel: String {
        if isMetalShaderActive {
            return "Metal Clearcoat Flake + Refl"
        }
        if initialized {
            return "Native Clearcoat Fallback"
        }
        return "Standby"
    }

    static func clearCache() {
        originalMaterials.removeAll()
    }

    static func evictCache(under root: Entity) {
        walk(root) { model in
            originalMaterials.removeValue(forKey: ObjectIdentifier(model))
        }
        originalMaterials = originalMaterials.filter { $0.value.entity != nil }
    }

    static func isPaintSurface(entityName: String, materialName: String) -> Bool {
        let eLower = entityName.lowercased()
        let mLower = materialName.lowercased()
        let combined = eLower + " " + mLower

        let excluded = [
            "glass", "window", "windshield", "tire", "tyre", "rubber",
            "wheel", "rim", "alloy", "chrome", "interior", "cabin",
            "seat", "headlamp", "headlight", "taillight", "brake",
            "light", "plate", "shadow", "mirror", "grill", "exhaust",
            "caliper", "trim", "aero", "blur"
        ]
        if excluded.contains(where: { combined.contains($0) }) {
            return false
        }

        let paintTokens = ["paint", "carpaint", "bodypaint", "ypaint"]
        if paintTokens.contains(where: { combined.contains($0) }) {
            return true
        }
        return eLower == "body"
    }

    /// Backwards-compatible overload when only flake toggle is specified.
    static func apply(to root: Entity, enabled: Bool, isHeroCar: Bool) {
        apply(
            to: root,
            clearcoatFlake: enabled,
            dynamicReflections: GraphicsQualityStore.current.dynamicReflections,
            isHeroCar: isHeroCar
        )
    }

    static func apply(
        to root: Entity,
        clearcoatFlake: Bool,
        dynamicReflections: Bool,
        isHeroCar: Bool
    ) {
        let anyActive = clearcoatFlake || dynamicReflections
        let shader = anyActive ? loadSurfaceShader() : nil
        walk(root) { model in
            guard var component = model.model else { return }
            let key = ObjectIdentifier(model)
            let originals: [RealityKit.Material]
            if let entry = originalMaterials[key], entry.entity === model {
                originals = entry.materials
            } else {
                originalMaterials[key] = CachedMaterials(entity: model, materials: component.materials)
                originals = component.materials
            }

            if !anyActive {
                component.materials = originals
                model.model = component
                return
            }

            var updated = false
            let nextMaterials = originals.map { material -> RealityKit.Material in
                let matName = extractMaterialName(material)
                guard isPaintSurface(entityName: model.name, materialName: matName),
                      let pbr = material as? PhysicallyBasedMaterial else {
                    return material
                }
                updated = true
                return makeClearcoatMaterial(
                    from: pbr,
                    surfaceShader: shader,
                    clearcoatFlake: clearcoatFlake,
                    dynamicReflections: dynamicReflections,
                    isHeroCar: isHeroCar
                )
            }
            if updated {
                component.materials = nextMaterials
                model.model = component
            }
        }
    }

    private static func loadSurfaceShader() -> CustomMaterial.SurfaceShader? {
        if initialized {
            return cachedSurfaceShader
        }
        initialized = true
        guard let device = MTLCreateSystemDefaultDevice(),
              let library = device.makeDefaultLibrary(),
              library.makeFunction(name: shaderName) != nil else {
            isMetalShaderActive = false
            cachedSurfaceShader = nil
            return nil
        }
        let shader = CustomMaterial.SurfaceShader(
            named: shaderName,
            in: library
        )
        cachedSurfaceShader = shader
        isMetalShaderActive = true
        return shader
    }

    private static func makeClearcoatMaterial(
        from pbr: PhysicallyBasedMaterial,
        surfaceShader: CustomMaterial.SurfaceShader?,
        clearcoatFlake: Bool,
        dynamicReflections: Bool,
        isHeroCar: Bool
    ) -> RealityKit.Material {
        let flakeStrength: Float = clearcoatFlake ? (isHeroCar ? 0.85 : 0.62) : 0.0
        let flakeScale: Float = isHeroCar ? 190.0 : 165.0
        let hasBaseTex: Float = pbr.baseColor.texture != nil ? 1.0 : 0.0
        let dynFlag: Float = dynamicReflections ? 2.0 : 0.0
        let sparkleBoost: Float = clearcoatFlake ? (isHeroCar ? 0.48 : 0.34) : 0.0

        if let surfaceShader,
           var customMat = try? CustomMaterial(
            surfaceShader: surfaceShader,
            lightingModel: .clearcoat
           ) {
            customMat.baseColor = CustomMaterial.BaseColor(pbr.baseColor)
            customMat.roughness = CustomMaterial.Roughness(pbr.roughness)
            customMat.metallic = CustomMaterial.Metallic(pbr.metallic)
            customMat.clearcoat = CustomMaterial.Clearcoat(scale: 1.0, texture: nil)
            customMat.clearcoatRoughness = CustomMaterial.ClearcoatRoughness(
                scale: dynamicReflections ? 0.03 : 0.05,
                texture: nil
            )
            customMat.custom.value = SIMD4<Float>(
                flakeStrength,
                flakeScale,
                hasBaseTex + dynFlag,
                sparkleBoost
            )
            return customMat
        }

        // Safe fallback using native PhysicallyBasedMaterial clearcoat if the
        // Metal shader library is unavailable on a given runtime.
        var fallback = pbr
        fallback.clearcoat = .init(scale: 1.0, texture: nil)
        fallback.clearcoatRoughness = .init(scale: dynamicReflections ? 0.03 : 0.05, texture: nil)
        fallback.metallic = .init(
            scale: max(pbr.metallic.scale, dynamicReflections ? 0.65 : 0.55),
            texture: pbr.metallic.texture
        )
        fallback.roughness = .init(
            scale: min(pbr.roughness.scale, dynamicReflections ? 0.22 : 0.30),
            texture: pbr.roughness.texture
        )
        return fallback
    }

    private static func extractMaterialName(_ material: RealityKit.Material) -> String {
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
}
