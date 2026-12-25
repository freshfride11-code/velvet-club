//
//  DeviceProfile.swift
//  Velvet Club
//
//  Five hardware tiers for every iOS 26 iPhone, keyed by
//  the utsname machine identifier. Unknown and Simulator
//  devices fall back to physical RAM. Thermal state can
//  only step quality down from the tier base, and it
//  restores the base only after nominal holds for 60 s.
//

import Darwin
import Foundation
import QuartzCore
import UIKit

enum DeviceTier: String, Sendable, Comparable, CaseIterable {
    case safe
    case low
    case medium
    case high
    case ultra

    private var rank: Int {
        switch self {
        case .safe: return 0
        case .low: return 1
        case .medium: return 2
        case .high: return 3
        case .ultra: return 4
        }
    }

    static func < (lhs: DeviceTier, rhs: DeviceTier) -> Bool {
        lhs.rank < rhs.rank
    }

    var displayName: String {
        switch self {
        case .safe: return "Safe"
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        case .ultra: return "Ultra"
        }
    }
}

struct TierBudget: Sendable {
    var steadyFootprintTargetMB: Int
    var availableMemoryFloorMB: Int
    var emergencyShedMB: Int
    var renderScale: Float
    var fpsCap: Int
    var maxHeroNPCs: Int
    var maxRealCrowdSkeletons: Int
    var maxMovingTrafficCars: Int
    var maxParkedCars: Int
    var shadowLights: Int
    var movingHeadsLit: Int
    var lasers: Int
    var emberScale: Float
    var streetLightPool: Int
    var sunShadowDistance: Float
    var chunkFullRadius: Float
    var chunkShellRadius: Float
}

enum DeviceProfile {

    static let machineIdentifier: String = readMachineIdentifier()

    static let detectedTier: DeviceTier = resolveTier(
        machine: machineIdentifier,
        physicalMemoryBytes: ProcessInfo.processInfo.physicalMemory)

    static let budget: TierBudget = budget(
        for: detectedTier, machine: machineIdentifier)

    @MainActor
    static var hudLabel: String {
        let scale = PerformanceGovernor.shared.effectiveRenderScale
        return String(
            format: "%@ %.1fx",
            detectedTier.displayName, scale)
    }

    static func budget(for tier: DeviceTier, machine: String) -> TierBudget {
        switch tier {
        case .ultra:
            return TierBudget(
                steadyFootprintTargetMB: 3200,
                availableMemoryFloorMB: 700,
                emergencyShedMB: 350,
                renderScale: 3.0,
                fpsCap: 60,
                maxHeroNPCs: 8,
                maxRealCrowdSkeletons: 12,
                maxMovingTrafficCars: 13,
                maxParkedCars: 14,
                shadowLights: 4,
                movingHeadsLit: 4,
                lasers: 16,
                emberScale: 1.0,
                streetLightPool: 4,
                sunShadowDistance: 56,
                chunkFullRadius: 240,
                chunkShellRadius: 400)
        case .high:
            return TierBudget(
                steadyFootprintTargetMB: 2400,
                availableMemoryFloorMB: 600,
                emergencyShedMB: 300,
                renderScale: 2.5,
                fpsCap: machine == "iPhone18,4" ? 45 : 60,
                maxHeroNPCs: 6,
                maxRealCrowdSkeletons: 8,
                maxMovingTrafficCars: 10,
                maxParkedCars: 10,
                shadowLights: 3,
                movingHeadsLit: 4,
                lasers: 12,
                emberScale: 1.0,
                streetLightPool: 4,
                sunShadowDistance: 48,
                chunkFullRadius: 200,
                chunkShellRadius: 320)
        case .medium:
            return TierBudget(
                steadyFootprintTargetMB: 1800,
                availableMemoryFloorMB: 500,
                emergencyShedMB: 250,
                renderScale: 2.0,
                fpsCap: 30,
                maxHeroNPCs: 4,
                maxRealCrowdSkeletons: 6,
                maxMovingTrafficCars: 6,
                maxParkedCars: 6,
                shadowLights: 2,
                movingHeadsLit: 2,
                lasers: 8,
                emberScale: 0.5,
                streetLightPool: 4,
                sunShadowDistance: 40,
                chunkFullRadius: 160,
                chunkShellRadius: 240)
        case .low:
            return TierBudget(
                steadyFootprintTargetMB: 1200,
                availableMemoryFloorMB: 400,
                emergencyShedMB: 200,
                renderScale: 2.0,
                fpsCap: 30,
                maxHeroNPCs: 3,
                maxRealCrowdSkeletons: 3,
                maxMovingTrafficCars: 4,
                maxParkedCars: 4,
                shadowLights: 1,
                movingHeadsLit: 2,
                lasers: 4,
                emberScale: 0.25,
                streetLightPool: 3,
                sunShadowDistance: 32,
                chunkFullRadius: 120,
                chunkShellRadius: 200)
        case .safe:
            return TierBudget(
                steadyFootprintTargetMB: 900,
                availableMemoryFloorMB: 350,
                emergencyShedMB: 150,
                renderScale: 1.5,
                fpsCap: 30,
                maxHeroNPCs: 2,
                maxRealCrowdSkeletons: 0,
                maxMovingTrafficCars: 2,
                maxParkedCars: 2,
                shadowLights: 0,
                movingHeadsLit: 1,
                lasers: 0,
                emberScale: 0.15,
                streetLightPool: 2,
                sunShadowDistance: 24,
                chunkFullRadius: 80,
                chunkShellRadius: 160)
        }
    }

    static func resolveTier(machine: String,
                            physicalMemoryBytes: UInt64) -> DeviceTier {
        if let mapped = tierByMachine[machine] {
            return mapped
        }
        let gigabytes = Double(physicalMemoryBytes) / 1_073_741_824
        if gigabytes >= 10 { return .ultra }
        if gigabytes >= 7 { return .high }
        if gigabytes >= 5 { return .medium }
        if gigabytes >= 3.5 { return .low }
        return .safe
    }

    /// All 34 listed iOS 26 iPhone identifiers, plus the
    /// extra 18-series machines named in the tier tables.
    static let tierByMachine: [String: DeviceTier] = [
        // Ultra
        "iPhone19,3": .ultra, // 18 Pro Max
        "iPhone19,7": .ultra, // 18 Pro Max alternate
        "iPhone19,2": .ultra, // 18 Pro
        "iPhone19,4": .ultra, // Duo
        "iPhone18,2": .ultra, // 17 Pro Max
        "iPhone18,1": .ultra, // 17 Pro
        // High
        "iPhone18,4": .high,  // Air
        "iPhone18,3": .high,  // 17
        "iPhone18,5": .high,  // 17e
        "iPhone17,2": .high,  // 16 Pro Max
        "iPhone17,1": .high,  // 16 Pro
        "iPhone17,4": .high,  // 16 Plus
        "iPhone17,3": .high,  // 16
        "iPhone17,5": .high,  // 16e
        "iPhone16,2": .high,  // 15 Pro Max
        "iPhone16,1": .high,  // 15 Pro
        // Medium, including the 14 Pro Max test device
        "iPhone15,3": .medium, // 14 Pro Max
        "iPhone15,2": .medium, // 14 Pro
        "iPhone15,5": .medium, // 15 Plus
        "iPhone15,4": .medium, // 15
        "iPhone14,8": .medium, // 14 Plus
        "iPhone14,7": .medium, // 14
        "iPhone14,3": .medium, // 13 Pro Max
        "iPhone14,2": .medium, // 13 Pro
        "iPhone13,4": .medium, // 12 Pro Max
        "iPhone13,3": .medium, // 12 Pro
        // Low
        "iPhone14,5": .low, // 13
        "iPhone14,4": .low, // 13 mini
        "iPhone14,6": .low, // SE 3rd
        "iPhone13,2": .low, // 12
        "iPhone13,1": .low, // 12 mini
        "iPhone12,1": .low, // 11
        "iPhone12,3": .low, // 11 Pro
        "iPhone12,5": .low, // 11 Pro Max
        // Safe
        "iPhone12,8": .safe // SE 2nd gen
    ]

    private static func readMachineIdentifier() -> String {
        var info = utsname()
        uname(&info)
        return withUnsafePointer(to: &info.machine) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: 1) {
                String(cString: $0)
            }
        }
    }
}

/// Live thermal overlay. Quality never rises above the
/// device tier. Step-up waits until `.nominal` holds 60 s.
@MainActor
final class PerformanceGovernor {

    static let shared = PerformanceGovernor()

    private(set) var appliedThermal: ProcessInfo.ThermalState = .nominal
    private var nominalSince: Date?
    private var observersStarted = false

    var effectiveFPS: Int {
        let base = DeviceProfile.budget.fpsCap
        switch appliedThermal {
        case .nominal:
            return base
        case .fair:
            let fairCap = DeviceProfile.detectedTier >= .high ? 45 : 30
            return min(base, fairCap)
        case .serious, .critical:
            return min(base, 30)
        @unknown default:
            return min(base, 30)
        }
    }

    var renderScaleDelta: Float {
        switch appliedThermal {
        case .nominal:
            return 0
        case .fair:
            return DeviceProfile.detectedTier >= .medium ? -0.25 : 0
        case .serious:
            return -0.5
        case .critical:
            return -0.75
        @unknown default:
            return -0.5
        }
    }

    var effectsScale: Float {
        switch appliedThermal {
        case .nominal: return 1.0
        case .fair: return 0.85
        case .serious: return 0.5
        case .critical: return 0.25
        @unknown default: return 0.5
        }
    }

    var pauseBackgroundStreaming: Bool {
        appliedThermal == .critical
    }

    var effectiveRenderScale: Float {
        let native = Self.nativeScreenScale()
        let requested = DeviceProfile.budget.renderScale + renderScaleDelta
        return max(1.0, min(requested, native))
    }

    /// iOS 26 isolates the deprecated shared screen to
    /// the main actor. Prefer the connected scene screen
    /// and fall back to the tier budget when no window
    /// scene is connected yet.
    private static func nativeScreenScale() -> Float {
        for scene in UIApplication.shared.connectedScenes {
            if let windowScene = scene as? UIWindowScene {
                return Float(windowScene.screen.scale)
            }
        }
        return max(1.0, DeviceProfile.budget.renderScale)
    }

    var effectiveLasers: Int {
        let scaled = Float(DeviceProfile.budget.lasers) * effectsScale
        return max(0, Int(scaled.rounded(.down)))
    }

    var effectiveMovingHeadsLit: Int {
        let scaled = Float(DeviceProfile.budget.movingHeadsLit) * effectsScale
        return max(DeviceProfile.budget.movingHeadsLit > 0 ? 1 : 0,
                   Int(scaled.rounded(.down)))
    }

    func start() {
        guard !observersStarted else { return }
        observersStarted = true
        appliedThermal = ProcessInfo.processInfo.thermalState
        if appliedThermal == .nominal {
            nominalSince = Date()
        }
        NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil,
            queue: .main
        ) { _ in
            PerformanceGovernor.hopToMain {
                PerformanceGovernor.shared.handleThermalChange()
            }
        }
    }

    func handleThermalChange() {
        let current = ProcessInfo.processInfo.thermalState
        if current == .nominal {
            if nominalSince == nil {
                nominalSince = Date()
            }
            if let started = nominalSince,
               Date().timeIntervalSince(started) >= 60 {
                appliedThermal = .nominal
            }
        } else {
            nominalSince = nil
            if rank(current) > rank(appliedThermal) {
                appliedThermal = current
            }
        }
        RenderScale.applyToVisibleMetalLayers()
    }

    /// Called from the frame loop so the 60 s nominal
    /// hold can restore the tier base without another
    /// thermal notification.
    func tickNominalHold() {
        guard ProcessInfo.processInfo.thermalState == .nominal else {
            return
        }
        if nominalSince == nil {
            nominalSince = Date()
        }
        if appliedThermal != .nominal,
           let started = nominalSince,
           Date().timeIntervalSince(started) >= 60 {
            appliedThermal = .nominal
            RenderScale.applyToVisibleMetalLayers()
        }
    }

    private func rank(_ state: ProcessInfo.ThermalState) -> Int {
        switch state {
        case .nominal: return 0
        case .fair: return 1
        case .serious: return 2
        case .critical: return 3
        @unknown default: return 2
        }
    }

    /// `queue: .main` still delivers a `@Sendable` closure,
    /// which Swift 6 treats as nonisolated. Hop before
    /// touching governor state or Metal layers.
    nonisolated static func hopToMain(
        _ body: @escaping @MainActor () -> Void
    ) {
        if Thread.isMainThread {
            MainActor.assumeIsolated(body)
        } else {
            Task { @MainActor in
                body()
            }
        }
    }
}

/// Walks the RealityView backing hierarchy and lowers
/// `CAMetalLayer` contents scale to the tier budget.
@MainActor
enum RenderScale {

    static func applyToVisibleMetalLayers() {
        let scale = CGFloat(PerformanceGovernor.shared.effectiveRenderScale)
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                apply(scale: scale, native: window.screen.scale, in: window)
            }
        }
    }

    private static func apply(scale: CGFloat, native: CGFloat, in view: UIView) {
        let clamped = max(1.0, min(scale, native))
        if view.layer is CAMetalLayer {
            view.contentScaleFactor = clamped
            view.layer.contentsScale = clamped
        }
        for child in view.subviews {
            apply(scale: clamped, native: native, in: child)
        }
    }
}
