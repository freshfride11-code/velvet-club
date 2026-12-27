//
//  WorldSurfaceShaders.swift
//  Velvet Club
//
//  Manages RealityKit Metal surface shaders for world materials:
//    #4  Road Parallax Occlusion Mapping (roadParallaxSurface)
//    #5  Leaf Translucency (leafTranslucencySurface)
//    #7  Water Ripple Simulation (waterRippleSurface)
//    #8  Volumetric Smoke helper (volumetricSmokeSurface)
//    #9  Heat Shimmer helper (heatHazeShimmerSurface)
//    #10 God Rays helper (godRaySurface)
//
//  Also hosts DynamicIBLProbes (#3) which synthesizes and caches lightweight
//  day / golden-hour / night equirectangular reflection probes so cars mirror
//  the live time-of-day sky and neon boulevard without runtime capture cameras.
//

import CoreGraphics
import Foundation
import Metal
import RealityKit
import UIKit
import simd

@MainActor
enum WorldSurfaceShaders {

    private struct CachedMaterials {
        weak var entity: ModelEntity?
        let materials: [RealityKit.Material]
    }

    private static var initialized = false
    private static var library: MTLLibrary?
    private static var cachedShaders: [String: CustomMaterial.SurfaceShader] = [:]
    private static var originalMaterials: [ObjectIdentifier: CachedMaterials] = [:]

    static var isMetalAvailable: Bool {
        ensureLibrary() != nil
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

    static func surfaceShader(named name: String) -> CustomMaterial.SurfaceShader? {
        if let cached = cachedShaders[name] {
            return cached
        }
        guard let lib = ensureLibrary(),
              lib.makeFunction(name: name) != nil else {
            return nil
        }
        let shader = CustomMaterial.SurfaceShader(named: name, in: lib)
        cachedShaders[name] = shader
        return shader
    }

    private static func ensureLibrary() -> MTLLibrary? {
        if initialized {
            return library
        }
        initialized = true
        library = MTLCreateSystemDefaultDevice()?.makeDefaultLibrary()
        return library
    }

    private static func originalMaterials(for model: ModelEntity, current: [RealityKit.Material]) -> [RealityKit.Material] {
        let key = ObjectIdentifier(model)
        if let entry = originalMaterials[key], entry.entity === model {
            return entry.materials
        }
        originalMaterials[key] = CachedMaterials(entity: model, materials: current)
        return current
    }

    // MARK: - #4 Road Parallax Occlusion Mapping

    static func makeRoadMaterial(
        from base: PhysicallyBasedMaterial,
        enabled: Bool,
        pomDepth: Float = 0.036
    ) -> RealityKit.Material {
        guard enabled,
              let shader = surfaceShader(named: "roadParallaxSurface"),
              var mat = try? CustomMaterial(
                surfaceShader: shader,
                lightingModel: .lit
              ) else {
            return base
        }
        mat.baseColor = CustomMaterial.BaseColor(base.baseColor)
        mat.normal = CustomMaterial.Normal(base.normal)
        mat.roughness = CustomMaterial.Roughness(base.roughness)
        mat.metallic = CustomMaterial.Metallic(base.metallic)
        let hasColor: Float = base.baseColor.texture != nil ? 1.0 : 0.0
        let hasNormal: Float = base.normal.texture != nil ? 1.0 : 0.0
        let hasRough: Float = base.roughness.texture != nil ? 1.0 : 0.0
        mat.custom.value = SIMD4<Float>(pomDepth, hasColor, hasNormal, hasRough)
        return mat
    }

    static func applyRoadParallax(to root: Entity, enabled: Bool) {
        walk(root) { model in
            let lower = model.name.lowercased()
            let isRoad = lower.contains("asphalt")
                || lower.contains("road")
                || lower.contains("streetground")
            guard isRoad,
                  !lower.contains("stripe"),
                  !lower.contains("lane"),
                  !lower.contains("marking"),
                  var component = model.model else { return }

            let originals = originalMaterials(for: model, current: component.materials)
            if !enabled {
                component.materials = originals
                model.model = component
                return
            }
            component.materials = originals.map { material in
                guard let pbr = material as? PhysicallyBasedMaterial else {
                    return material
                }
                return makeRoadMaterial(from: pbr, enabled: true)
            }
            model.model = component
        }
    }

    // MARK: - #5 Leaf Translucency

    static func makeFoliageMaterial(
        from base: PhysicallyBasedMaterial,
        enabled: Bool,
        sunDirection: SIMD3<Float>,
        strength: Float = 0.72
    ) -> RealityKit.Material {
        guard enabled,
              let shader = surfaceShader(named: "leafTranslucencySurface"),
              var mat = try? CustomMaterial(
                surfaceShader: shader,
                lightingModel: .lit
              ) else {
            return base
        }
        mat.baseColor = CustomMaterial.BaseColor(base.baseColor)
        mat.roughness = CustomMaterial.Roughness(base.roughness)
        mat.metallic = CustomMaterial.Metallic(base.metallic)
        let dir = simd_length(sunDirection) > 0.001
            ? simd_normalize(sunDirection)
            : SIMD3<Float>(0.45, 0.65, 0.60)
        let texFlag: Float = base.baseColor.texture != nil ? 2.0 : 0.0
        mat.custom.value = SIMD4<Float>(dir.x, dir.y, dir.z, strength + texFlag)
        return mat
    }

    static func applyLeafTranslucency(
        to root: Entity,
        enabled: Bool,
        sunDirection: SIMD3<Float>
    ) {
        let dir = simd_length(sunDirection) > 0.001
            ? simd_normalize(sunDirection)
            : SIMD3<Float>(0.45, 0.65, 0.60)
        walk(root) { model in
            let lower = model.name.lowercased()
            let excluded = ["trunk", "bark", "wood", "pot", "planter", "lamp", "light", "pole", "sign", "bench"]
            guard !excluded.contains(where: { lower.contains($0) }) else { return }
            let isLeaf = lower.contains("foliage")
                || lower.contains("palmcrown")
                || lower.contains("leaf")
                || lower.contains("frond")
                || lower.contains("bush")
                || lower.contains("hedge")
                || lower.contains("canopy")
            guard isLeaf, var component = model.model else { return }

            let originals = originalMaterials(for: model, current: component.materials)
            if !enabled {
                component.materials = originals
                model.model = component
                return
            }
            component.materials = originals.map { material in
                guard let pbr = material as? PhysicallyBasedMaterial else {
                    return material
                }
                return makeFoliageMaterial(from: pbr, enabled: true, sunDirection: dir)
            }
            model.model = component
        }
    }

    // MARK: - #7 Water Ripple Simulation

    static func makeWaterMaterial(
        from base: PhysicallyBasedMaterial,
        enabled: Bool,
        wakeOrigin: SIMD2<Float>,
        wakeAge: Float,
        wakeStrength: Float
    ) -> RealityKit.Material {
        guard enabled,
              let shader = surfaceShader(named: "waterRippleSurface"),
              var mat = try? CustomMaterial(
                surfaceShader: shader,
                lightingModel: .clearcoat
              ) else {
            return base
        }
        mat.baseColor = CustomMaterial.BaseColor(base.baseColor)
        mat.roughness = CustomMaterial.Roughness(scale: 0.08, texture: nil)
        mat.metallic = CustomMaterial.Metallic(scale: 0.14, texture: nil)
        mat.clearcoat = CustomMaterial.Clearcoat(scale: 1.0, texture: nil)
        mat.clearcoatRoughness = CustomMaterial.ClearcoatRoughness(scale: 0.05, texture: nil)
        mat.custom.value = SIMD4<Float>(
            wakeOrigin.x,
            wakeOrigin.y,
            max(wakeAge, 0.0),
            min(max(wakeStrength, 0.0), 1.0)
        )
        return mat
    }

    static func applyWaterRipples(
        to root: Entity,
        enabled: Bool,
        wakeOrigin: SIMD2<Float>,
        wakeAge: Float,
        wakeStrength: Float
    ) {
        walk(root) { model in
            let lower = model.name.lowercased()
            let isWater = lower.contains("water")
                || lower.contains("canal")
                || lower.contains("pool")
                || lower.contains("fountain")
                || lower.contains("atlantic")
            guard isWater,
                  !lower.contains("tower"),
                  !lower.contains("slide"),
                  !lower.contains("drinking"),
                  var component = model.model else { return }

            let originals = originalMaterials(for: model, current: component.materials)
            if !enabled {
                component.materials = originals
                model.model = component
                return
            }
            component.materials = originals.map { material in
                guard let pbr = material as? PhysicallyBasedMaterial else {
                    return material
                }
                return makeWaterMaterial(
                    from: pbr,
                    enabled: true,
                    wakeOrigin: wakeOrigin,
                    wakeAge: wakeAge,
                    wakeStrength: wakeStrength
                )
            }
            model.model = component
        }
    }

    /// Updates wake uniforms in-place on already-applied CustomMaterial water meshes
    /// to avoid allocating new CustomMaterial instances while driving near water.
    static func updateWaterWakeUniforms(
        in root: Entity,
        wakeOrigin: SIMD2<Float>,
        wakeAge: Float,
        wakeStrength: Float
    ) {
        let packed = SIMD4<Float>(
            wakeOrigin.x,
            wakeOrigin.y,
            max(wakeAge, 0.0),
            min(max(wakeStrength, 0.0), 1.0)
        )
        walk(root) { model in
            let lower = model.name.lowercased()
            let isWater = lower.contains("water")
                || lower.contains("canal")
                || lower.contains("pool")
                || lower.contains("fountain")
                || lower.contains("atlantic")
            guard isWater,
                  !lower.contains("tower"),
                  !lower.contains("slide"),
                  !lower.contains("drinking"),
                  var component = model.model else { return }

            var changed = false
            component.materials = component.materials.map { material in
                guard var custom = material as? CustomMaterial else {
                    return material
                }
                changed = true
                custom.custom.value = packed
                return custom
            }
            if changed {
                model.model = component
            }
        }
    }

    // MARK: - Helpers for FX materials (#8, #9, #10)

    static func makeSmokeMaterial(
        sunDirection: SIMD3<Float>,
        opacity: Float
    ) -> RealityKit.Material {
        let dir = simd_length(sunDirection) > 0.001
            ? simd_normalize(sunDirection)
            : SIMD3<Float>(0.45, 0.65, 0.60)
        let safeOpacity = min(max(opacity, 0.0), 1.0)
        if let shader = surfaceShader(named: "volumetricSmokeSurface"),
           var mat = try? CustomMaterial(
            surfaceShader: shader,
            lightingModel: .lit
           ) {
            mat.blending = .transparent(opacity: .init(scale: safeOpacity, texture: nil))
            mat.readsDepth = true
            mat.writesDepth = false
            mat.custom.value = SIMD4<Float>(dir.x, dir.y, dir.z, safeOpacity)
            return mat
        }
        var fallback = PhysicallyBasedMaterial()
        fallback.baseColor = .init(tint: UIColor(white: 0.88, alpha: CGFloat(safeOpacity)))
        fallback.roughness = .init(scale: 0.92, texture: nil)
        fallback.metallic = .init(scale: 0.0, texture: nil)
        fallback.blending = .transparent(opacity: .init(scale: safeOpacity, texture: nil))
        return fallback
    }

    static func makeHeatShimmerMaterial(
        throttle: Float,
        flamePop: Float,
        speedNorm: Float,
        alphaScale: Float = 0.85
    ) -> RealityKit.Material {
        if let shader = surfaceShader(named: "heatHazeShimmerSurface"),
           var mat = try? CustomMaterial(
            surfaceShader: shader,
            lightingModel: .lit
           ) {
            mat.blending = .transparent(opacity: .init(scale: 0.65, texture: nil))
            mat.faceCulling = .none
            mat.readsDepth = true
            mat.writesDepth = false
            mat.custom.value = SIMD4<Float>(throttle, flamePop, speedNorm, alphaScale)
            return mat
        }
        let safeAlpha = min(max(alphaScale * 0.45, 0.0), 1.0)
        var fallback = UnlitMaterial(
            color: UIColor(red: 1.0, green: 0.56, blue: 0.16, alpha: CGFloat(safeAlpha))
        )
        fallback.blending = .transparent(opacity: .init(scale: safeAlpha, texture: nil))
        fallback.readsDepth = true
        fallback.writesDepth = false
        fallback.faceCulling = .none
        return fallback
    }

    static func makeGodRayMaterial(
        color: SIMD3<Float>,
        opacity: Float
    ) -> RealityKit.Material {
        let safeOpacity = min(max(opacity, 0.0), 1.0)
        if let shader = surfaceShader(named: "godRaySurface"),
           var mat = try? CustomMaterial(
            surfaceShader: shader,
            lightingModel: .lit
           ) {
            mat.blending = .transparent(opacity: .init(scale: safeOpacity, texture: nil))
            mat.faceCulling = .none
            mat.readsDepth = true
            mat.writesDepth = false
            mat.custom.value = SIMD4<Float>(color.x, color.y, color.z, safeOpacity)
            return mat
        }
        var fallback = UnlitMaterial(
            color: UIColor(
                red: CGFloat(color.x),
                green: CGFloat(color.y),
                blue: CGFloat(color.z),
                alpha: CGFloat(safeOpacity)
            )
        )
        fallback.blending = .transparent(opacity: .init(scale: safeOpacity, texture: nil))
        fallback.readsDepth = true
        fallback.writesDepth = false
        fallback.faceCulling = .none
        return fallback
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

// MARK: - #3 Dynamic Time-of-Day IBL Reflection Probes

@MainActor
enum DynamicIBLProbes {

    enum ProbePhase: String, Sendable {
        case day
        case golden
        case night
    }

    private static var cachedProbes: [ProbePhase: EnvironmentResource] = [:]
    private static var activePhase: ProbePhase?
    private static var isLoading = false
    private static var generation = 0

    static func clearCache() {
        generation += 1
        cachedProbes.removeAll()
        activePhase = nil
        isLoading = false
    }

    static func phase(daylight: Float, goldenHour: Float) -> ProbePhase {
        if daylight < 0.28 {
            return .night
        }
        if goldenHour > 0.35 || daylight < 0.65 {
            return .golden
        }
        return .day
    }

    static func apply(
        to sceneRoot: Entity,
        enabled: Bool,
        daylight: Float,
        goldenHour: Float,
        intensityExponent: Float
    ) {
        guard enabled else {
            generation += 1
            if activePhase != nil {
                activePhase = nil
                Task { @MainActor in
                    await RenderPolish.applyImageBasedLighting(to: sceneRoot)
                }
            }
            return
        }

        let desired = phase(daylight: daylight, goldenHour: goldenHour)
        if desired == activePhase,
           var existing = sceneRoot.components[ImageBasedLightComponent.self] {
            existing.intensityExponent = intensityExponent
            sceneRoot.components.set(existing)
            return
        }

        if let probe = cachedProbes[desired] {
            var ibl = ImageBasedLightComponent(source: .single(probe))
            ibl.intensityExponent = intensityExponent
            sceneRoot.components.set(ibl)
            sceneRoot.components.set(ImageBasedLightReceiverComponent(imageBasedLight: sceneRoot))
            activePhase = desired
            return
        }

        guard !isLoading else { return }
        isLoading = true
        let capturedGen = generation
        Task { @MainActor in
            defer { isLoading = false }
            guard let cgImage = synthesizeEquirectangular(for: desired),
                  let env = try? await EnvironmentResource(
                    equirectangular: cgImage,
                    withName: "VelvetProbe_\(desired.rawValue)"
                  ) else {
                return
            }
            guard capturedGen == generation else { return }
            cachedProbes[desired] = env
            activePhase = desired
            var ibl = ImageBasedLightComponent(source: .single(env))
            ibl.intensityExponent = intensityExponent
            sceneRoot.components.set(ibl)
            sceneRoot.components.set(ImageBasedLightReceiverComponent(imageBasedLight: sceneRoot))
        }
    }

    /// Generates a lightweight 256x128 equirectangular sky/horizon/neon probe
    /// using CoreGraphics (no external HDR files required).
    private static func synthesizeEquirectangular(for phase: ProbePhase) -> CGImage? {
        let width = 256
        let height = 128
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        let colors: [CGColor]
        switch phase {
        case .day:
            colors = [
                UIColor(red: 0.16, green: 0.44, blue: 0.88, alpha: 1).cgColor,
                UIColor(red: 0.54, green: 0.78, blue: 0.96, alpha: 1).cgColor,
                UIColor(red: 0.98, green: 0.94, blue: 0.86, alpha: 1).cgColor,
                UIColor(red: 0.24, green: 0.26, blue: 0.28, alpha: 1).cgColor
            ]
        case .golden:
            colors = [
                UIColor(red: 0.18, green: 0.22, blue: 0.52, alpha: 1).cgColor,
                UIColor(red: 0.88, green: 0.42, blue: 0.52, alpha: 1).cgColor,
                UIColor(red: 1.00, green: 0.72, blue: 0.34, alpha: 1).cgColor,
                UIColor(red: 0.14, green: 0.12, blue: 0.16, alpha: 1).cgColor
            ]
        case .night:
            colors = [
                UIColor(red: 0.03, green: 0.04, blue: 0.12, alpha: 1).cgColor,
                UIColor(red: 0.10, green: 0.08, blue: 0.24, alpha: 1).cgColor,
                UIColor(red: 0.45, green: 0.14, blue: 0.44, alpha: 1).cgColor,
                UIColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 1).cgColor
            ]
        }

        let locations: [CGFloat] = [0.0, 0.38, 0.52, 1.0]
        if let gradient = CGGradient(
            colorsSpace: colorSpace,
            colors: colors as CFArray,
            locations: locations
        ) {
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: CGFloat(height)),
                end: CGPoint(x: 0, y: 0),
                options: []
            )
        }

        // Subtle horizontal magenta/cyan boulevard light streaks for car reflections
        ctx.setFillColor(UIColor(red: 0.96, green: 0.24, blue: 0.62, alpha: phase == .night ? 0.48 : 0.22).cgColor)
        ctx.fill(CGRect(x: 24, y: 58, width: 62, height: 10))
        ctx.setFillColor(UIColor(red: 0.14, green: 0.90, blue: 0.95, alpha: phase == .night ? 0.46 : 0.20).cgColor)
        ctx.fill(CGRect(x: 158, y: 58, width: 62, height: 10))

        return ctx.makeImage()
    }
}
