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
            let loadedImage: CGImage?
            if desired == .golden,
               let url = Bundle.main.url(forResource: "tex-miami-sunset-ibl", withExtension: "jpg", subdirectory: "AssetsLook")
                   ?? Bundle.main.url(forResource: "tex-miami-sunset-ibl", withExtension: "jpg"),
               let data = try? Data(contentsOf: url),
               let uiImg = UIImage(data: data),
               let cg = uiImg.cgImage {
                loadedImage = cg
            } else {
                loadedImage = synthesizeEquirectangular(for: desired)
            }
            guard let cgImage = loadedImage,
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

    /// Generates a rich 512x256 equirectangular Miami sky, glowing sun disc,
    /// warm horizon cloud bands, skyline light ribbons, and turquoise bay bounce
    /// so glass skyscrapers, metallic cars, and wet road puddles catch realistic reflections.
    private static func synthesizeEquirectangular(for phase: ProbePhase) -> CGImage? {
        let width = 512
        let height = 256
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
        let locations: [CGFloat] = [0.0, 0.28, 0.48, 0.54, 1.0]
        switch phase {
        case .day:
            colors = [
                UIColor(red: 0.14, green: 0.44, blue: 0.88, alpha: 1).cgColor,
                UIColor(red: 0.46, green: 0.76, blue: 0.96, alpha: 1).cgColor,
                UIColor(red: 0.96, green: 0.95, blue: 0.90, alpha: 1).cgColor,
                UIColor(red: 0.18, green: 0.46, blue: 0.54, alpha: 1).cgColor,
                UIColor(red: 0.14, green: 0.18, blue: 0.22, alpha: 1).cgColor
            ]
        case .golden:
            colors = [
                UIColor(red: 0.14, green: 0.22, blue: 0.54, alpha: 1).cgColor,
                UIColor(red: 0.86, green: 0.44, blue: 0.48, alpha: 1).cgColor,
                UIColor(red: 1.00, green: 0.76, blue: 0.36, alpha: 1).cgColor,
                UIColor(red: 0.24, green: 0.30, blue: 0.34, alpha: 1).cgColor,
                UIColor(red: 0.10, green: 0.11, blue: 0.14, alpha: 1).cgColor
            ]
        case .night:
            colors = [
                UIColor(red: 0.02, green: 0.03, blue: 0.10, alpha: 1).cgColor,
                UIColor(red: 0.08, green: 0.07, blue: 0.22, alpha: 1).cgColor,
                UIColor(red: 0.42, green: 0.16, blue: 0.44, alpha: 1).cgColor,
                UIColor(red: 0.08, green: 0.14, blue: 0.20, alpha: 1).cgColor,
                UIColor(red: 0.03, green: 0.04, blue: 0.06, alpha: 1).cgColor
            ]
        }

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

        // Bright sun glow disc for sharp metallic car & wet puddle specular highlights
        if phase != .night {
            let sunCenter = CGPoint(x: phase == .golden ? 164 : 210, y: phase == .golden ? 140 : 186)
            let sunColors: [CGColor] = [
                UIColor(red: 1.0, green: 0.98, blue: 0.90, alpha: 1.0).cgColor,
                UIColor(red: 1.0, green: phase == .golden ? 0.72 : 0.92, blue: phase == .golden ? 0.32 : 0.76, alpha: 0.75).cgColor,
                UIColor(red: 1.0, green: 0.55, blue: 0.25, alpha: 0.0).cgColor
            ]
            if let sunGrad = CGGradient(colorsSpace: colorSpace, colors: sunColors as CFArray, locations: [0.0, 0.28, 1.0]) {
                ctx.drawRadialGradient(
                    sunGrad,
                    startCenter: sunCenter,
                    startRadius: 2,
                    endCenter: sunCenter,
                    endRadius: phase == .golden ? 86 : 64,
                    options: []
                )
            }
        }

        // Soft warm sunlit cloud streaks across upper sky for realistic glass tower reflections
        let cloudColor = phase == .night
            ? UIColor(red: 0.22, green: 0.16, blue: 0.36, alpha: 0.22)
            : (phase == .golden
               ? UIColor(red: 1.0, green: 0.80, blue: 0.56, alpha: 0.36)
               : UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 0.42))
        ctx.setFillColor(cloudColor.cgColor)
        for (cx, cy, cw, ch) in [(48, 178, 118, 14), (210, 196, 142, 16), (368, 172, 112, 12), (112, 152, 96, 10)] {
            ctx.fillEllipse(in: CGRect(x: cx, y: cy, width: cw, height: ch))
        }

        // Horizon skyline window glow & Miami boulevard neon reflections
        let warmAlpha: CGFloat = phase == .night ? 0.55 : (phase == .golden ? 0.36 : 0.16)
        ctx.setFillColor(UIColor(red: 1.0, green: 0.82, blue: 0.46, alpha: warmAlpha).cgColor)
        for x in stride(from: 12, to: width - 16, by: 28) {
            ctx.fill(CGRect(x: x, y: 122, width: 14, height: 10))
        }
        ctx.setFillColor(UIColor(red: 0.98, green: 0.26, blue: 0.64, alpha: phase == .night ? 0.52 : 0.26).cgColor)
        ctx.fill(CGRect(x: 42, y: 114, width: 96, height: 10))
        ctx.setFillColor(UIColor(red: 0.12, green: 0.92, blue: 0.96, alpha: phase == .night ? 0.50 : 0.24).cgColor)
        ctx.fill(CGRect(x: 312, y: 114, width: 104, height: 10))

        return ctx.makeImage()
    }
}
