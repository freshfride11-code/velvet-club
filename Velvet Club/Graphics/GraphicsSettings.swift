//
//  GraphicsSettings.swift
//  Velvet Club
//
//  Per-effect graphics quality configuration and persistence for all 11
//  mobile graphics techniques on RealityKit (iOS 26.0).
//  Every effect ships behind its own On/Off toggle and defaults to ON so
//  real-device FPS can be measured individually or against the All Off baseline.
//

import Foundation

enum GraphicsEffectStatus: String, Sendable {
    case ready
    case planned
}

enum GraphicsSupportLevel: String, Sendable {
    case supported
    case partial
    case approximation

    var label: String {
        switch self {
        case .supported: return "Supported"
        case .partial: return "Partial"
        case .approximation: return "Approx."
        }
    }
}

/// The eleven requested visual upgrade techniques in numbered order.
enum GraphicsEffect: String, CaseIterable, Identifiable, Hashable, Sendable {
    case photoscannedAssets
    case clearcoatFlakePaint
    case dynamicReflections
    case roadParallaxOcclusion
    case leafTranslucency
    case cascadedShadows
    case waterRipples
    case volumetricSmoke
    case heatHazeShimmer
    case godRays
    case motionBlurApprox

    var id: String { rawValue }

    var indexNumber: Int {
        switch self {
        case .photoscannedAssets: return 1
        case .clearcoatFlakePaint: return 2
        case .dynamicReflections: return 3
        case .roadParallaxOcclusion: return 4
        case .leafTranslucency: return 5
        case .cascadedShadows: return 6
        case .waterRipples: return 7
        case .volumetricSmoke: return 8
        case .heatHazeShimmer: return 9
        case .godRays: return 10
        case .motionBlurApprox: return 11
        }
    }

    var title: String {
        switch self {
        case .photoscannedAssets: return "Photoscanned Assets"
        case .clearcoatFlakePaint: return "Clearcoat Flake Paint"
        case .dynamicReflections: return "Dynamic IBL Reflections"
        case .roadParallaxOcclusion: return "Road Parallax (POM)"
        case .leafTranslucency: return "Leaf Translucency"
        case .cascadedShadows: return "Enhanced Sun Shadows"
        case .waterRipples: return "Water Ripple Sim"
        case .volumetricSmoke: return "Lit 3D Smoke"
        case .heatHazeShimmer: return "Heat Shimmer"
        case .godRays: return "3D God Rays"
        case .motionBlurApprox: return "Wheel & Speed Blur"
        }
    }

    var subtitle: String {
        switch self {
        case .photoscannedAssets:
            return "Licensed trees, rocks, and hero car aero details (plus scan-*.usdz drop-in)"
        case .clearcoatFlakePaint:
            return "Glossy automotive clearcoat with 3D metallic micro-flakes"
        case .dynamicReflections:
            return "Time-of-day IBL probes and world/neon Fresnel car paint mirroring"
        case .roadParallaxOcclusion:
            return "6-step raymarched asphalt depth relief for bumps and cracks"
        case .leafTranslucency:
            return "Backlit sunlight transmission through palm and tree foliage"
        case .cascadedShadows:
            return "Car-following sun shadow focus and vehicle contact shadows"
        case .waterRipples:
            return "Animated ocean/canal wave ripples with wake rings and splashes"
        case .volumetricSmoke:
            return "Sun-lit 3D tire smoke and exhaust puff pool"
        case .heatHazeShimmer:
            return "Animated exhaust flame and heat shimmer (no grab-pass in RealityView)"
        case .godRays:
            return "Sun-aligned 3D light shafts with Fresnel edge fade"
        case .motionBlurApprox:
            return "Spin-blurred wheels and edge speed streaks (no velocity buffer)"
        }
    }

    var status: GraphicsEffectStatus {
        .ready
    }

    var supportLevel: GraphicsSupportLevel {
        switch self {
        case .photoscannedAssets,
             .clearcoatFlakePaint,
             .roadParallaxOcclusion,
             .leafTranslucency,
             .waterRipples:
            return .supported
        case .dynamicReflections,
             .cascadedShadows,
             .volumetricSmoke,
             .godRays:
            return .partial
        case .heatHazeShimmer,
             .motionBlurApprox:
            return .approximation
        }
    }

    var symbol: String {
        switch self {
        case .photoscannedAssets: return "cube.transparent.fill"
        case .clearcoatFlakePaint: return "sparkles"
        case .dynamicReflections: return "circle.lefthalf.filled"
        case .roadParallaxOcclusion: return "road.lanes"
        case .leafTranslucency: return "leaf.fill"
        case .cascadedShadows: return "sun.max.fill"
        case .waterRipples: return "water.waves"
        case .volumetricSmoke: return "smoke.fill"
        case .heatHazeShimmer: return "flame.fill"
        case .godRays: return "rays"
        case .motionBlurApprox: return "wind"
        }
    }

    static var readyEffects: [GraphicsEffect] {
        allCases.filter { $0.status == .ready }
    }

    static var plannedEffects: [GraphicsEffect] {
        allCases.filter { $0.status == .planned }
    }
}

/// Persistent per-effect toggle state. Missing keys default cleanly so
/// future effects can be added without invalidating saved preferences.
struct GraphicsQualityConfig: Codable, Equatable, Sendable {
    var photoscannedAssets: Bool = true
    var clearcoatFlakePaint: Bool = true
    var dynamicReflections: Bool = true
    var roadParallaxOcclusion: Bool = true
    var leafTranslucency: Bool = true
    var cascadedShadows: Bool = true
    var waterRipples: Bool = true
    var volumetricSmoke: Bool = true
    var heatHazeShimmer: Bool = true
    var godRays: Bool = true
    var motionBlurApprox: Bool = true

    init(
        photoscannedAssets: Bool = true,
        clearcoatFlakePaint: Bool = true,
        dynamicReflections: Bool = true,
        roadParallaxOcclusion: Bool = true,
        leafTranslucency: Bool = true,
        cascadedShadows: Bool = true,
        waterRipples: Bool = true,
        volumetricSmoke: Bool = true,
        heatHazeShimmer: Bool = true,
        godRays: Bool = true,
        motionBlurApprox: Bool = true
    ) {
        self.photoscannedAssets = photoscannedAssets
        self.clearcoatFlakePaint = clearcoatFlakePaint
        self.dynamicReflections = dynamicReflections
        self.roadParallaxOcclusion = roadParallaxOcclusion
        self.leafTranslucency = leafTranslucency
        self.cascadedShadows = cascadedShadows
        self.waterRipples = waterRipples
        self.volumetricSmoke = volumetricSmoke
        self.heatHazeShimmer = heatHazeShimmer
        self.godRays = godRays
        self.motionBlurApprox = motionBlurApprox
    }

    private enum CodingKeys: String, CodingKey {
        case photoscannedAssets
        case clearcoatFlakePaint
        case dynamicReflections
        case roadParallaxOcclusion
        case leafTranslucency
        case cascadedShadows
        case waterRipples
        case volumetricSmoke
        case heatHazeShimmer
        case godRays
        case motionBlurApprox
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = GraphicsQualityConfig.deviceDefault()
        photoscannedAssets = try container.decodeIfPresent(Bool.self, forKey: .photoscannedAssets)
            ?? fallback.photoscannedAssets
        clearcoatFlakePaint = try container.decodeIfPresent(Bool.self, forKey: .clearcoatFlakePaint)
            ?? fallback.clearcoatFlakePaint
        dynamicReflections = try container.decodeIfPresent(Bool.self, forKey: .dynamicReflections)
            ?? fallback.dynamicReflections
        roadParallaxOcclusion = try container.decodeIfPresent(Bool.self, forKey: .roadParallaxOcclusion)
            ?? fallback.roadParallaxOcclusion
        leafTranslucency = try container.decodeIfPresent(Bool.self, forKey: .leafTranslucency)
            ?? fallback.leafTranslucency
        cascadedShadows = try container.decodeIfPresent(Bool.self, forKey: .cascadedShadows)
            ?? fallback.cascadedShadows
        waterRipples = try container.decodeIfPresent(Bool.self, forKey: .waterRipples)
            ?? fallback.waterRipples
        volumetricSmoke = try container.decodeIfPresent(Bool.self, forKey: .volumetricSmoke)
            ?? fallback.volumetricSmoke
        heatHazeShimmer = try container.decodeIfPresent(Bool.self, forKey: .heatHazeShimmer)
            ?? fallback.heatHazeShimmer
        godRays = try container.decodeIfPresent(Bool.self, forKey: .godRays)
            ?? fallback.godRays
        motionBlurApprox = try container.decodeIfPresent(Bool.self, forKey: .motionBlurApprox)
            ?? fallback.motionBlurApprox
    }

    var enabledCount: Int {
        GraphicsEffect.allCases.reduce(0) { count, effect in
            count + (isEnabled(effect) ? 1 : 0)
        }
    }

    static func deviceDefault(for tier: DeviceTier = DeviceProfile.detectedTier) -> GraphicsQualityConfig {
        _ = tier
        return GraphicsQualityConfig()
    }

    static var allOff: GraphicsQualityConfig {
        GraphicsQualityConfig(
            photoscannedAssets: false,
            clearcoatFlakePaint: false,
            dynamicReflections: false,
            roadParallaxOcclusion: false,
            leafTranslucency: false,
            cascadedShadows: false,
            waterRipples: false,
            volumetricSmoke: false,
            heatHazeShimmer: false,
            godRays: false,
            motionBlurApprox: false
        )
    }

    static var readyOn: GraphicsQualityConfig {
        var config = GraphicsQualityConfig.allOff
        for effect in GraphicsEffect.readyEffects {
            config.setEnabled(true, for: effect)
        }
        return config
    }

    func isEnabled(_ effect: GraphicsEffect) -> Bool {
        switch effect {
        case .photoscannedAssets: return photoscannedAssets
        case .clearcoatFlakePaint: return clearcoatFlakePaint
        case .dynamicReflections: return dynamicReflections
        case .roadParallaxOcclusion: return roadParallaxOcclusion
        case .leafTranslucency: return leafTranslucency
        case .cascadedShadows: return cascadedShadows
        case .waterRipples: return waterRipples
        case .volumetricSmoke: return volumetricSmoke
        case .heatHazeShimmer: return heatHazeShimmer
        case .godRays: return godRays
        case .motionBlurApprox: return motionBlurApprox
        }
    }

    mutating func setEnabled(_ on: Bool, for effect: GraphicsEffect) {
        switch effect {
        case .photoscannedAssets: photoscannedAssets = on
        case .clearcoatFlakePaint: clearcoatFlakePaint = on
        case .dynamicReflections: dynamicReflections = on
        case .roadParallaxOcclusion: roadParallaxOcclusion = on
        case .leafTranslucency: leafTranslucency = on
        case .cascadedShadows: cascadedShadows = on
        case .waterRipples: waterRipples = on
        case .volumetricSmoke: volumetricSmoke = on
        case .heatHazeShimmer: heatHazeShimmer = on
        case .godRays: godRays = on
        case .motionBlurApprox: motionBlurApprox = on
        }
    }
}

@MainActor
enum GraphicsQualityStore {
    private static let defaultsKey = "velvetcity.graphics.quality.v2"

    private(set) static var current: GraphicsQualityConfig = loadFromDefaults()

    static func load() -> GraphicsQualityConfig {
        current = loadFromDefaults()
        return current
    }

    static func save(_ config: GraphicsQualityConfig) {
        current = config
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    private static func loadFromDefaults() -> GraphicsQualityConfig {
        guard let data = UserDefaults.standard.data(forKey: defaultsKey),
              let saved = try? JSONDecoder().decode(
                GraphicsQualityConfig.self, from: data) else {
            return GraphicsQualityConfig.deviceDefault()
        }
        return saved
    }
}
