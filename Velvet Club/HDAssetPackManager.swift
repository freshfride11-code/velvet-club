//
//  HDAssetPackManager.swift
//  Velvet Club
//
//  Fortnite / Sims Mobile style In-Game HD Resource Pack Manager.
//  Supports:
//  1) Remote CDN pack downloads via URLSession (when remoteBaseURL is configured)
//  2) Apple On-Demand Resources (NSBundleResourceRequest) by ODR tag
//  3) Instant On-Device HD PBR Baking (512px / 1024px normal & roughness packs
//     cached to Caches/VelvetHDPacks/) so HD Outfits, HD Cars, and HD Wet Roads
//     work immediately on iPhone without needing an external server yet.
//

import Combine
import Foundation
import SwiftUI

enum HDQualityTier: String, Codable, CaseIterable, Identifiable {
    case standard = "standard"
    case hd = "hd"
    case ultraHD = "ultraHD"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .standard: return "Standard (512px)"
        case .hd: return "HD (1024px)"
        case .ultraHD: return "Ultra HD (1024px + Full)"
        }
    }

    var bakeResolution: Int {
        switch self {
        case .standard: return 512
        case .hd, .ultraHD: return 1024
        }
    }
}

enum HDPackID: String, Codable, CaseIterable, Identifiable {
    case outfitsHD = "velvet-pack-outfits-hd"
    case vehiclesHD = "velvet-pack-vehicles-hd"
    case cityRoadsHD = "velvet-pack-city-roads-hd"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .outfitsHD: return "HD Outfits, Fabrics & Skin"
        case .vehiclesHD: return "HD Vehicles & Metallic Flake"
        case .cityRoadsHD: return "HD City & Wet Asphalt Roads"
        }
    }

    var subtitle: String {
        switch self {
        case .outfitsHD:
            return "Velvet pile, satin twill, metallic sequin sparkle, lace weave, crepe & skin pore normals"
        case .vehiclesHD:
            return "Clearcoat metallic flake normal maps & deep rubber tire tread detail"
        case .cityRoadsHD:
            return "Wet asphalt aggregate, organic puddle mirror roughness & limestone sidewalk grain"
        }
    }

    var systemIcon: String {
        switch self {
        case .outfitsHD: return "sparkles"
        case .vehiclesHD: return "car.side.fill"
        case .cityRoadsHD: return "road.lanes"
        }
    }

    var odrTag: String { rawValue }

    var textures: [HDTextureKind] {
        switch self {
        case .outfitsHD:
            return [.velvetNormal, .satinNormal, .sequinNormal, .sequinRoughness,
                    .laceNormal, .crepeNormal, .skinPoreNormal]
        case .vehiclesHD:
            return [.carFlakeNormal, .tireTreadNormal]
        case .cityRoadsHD:
            return [.wetAsphaltNormal, .wetAsphaltRoughness, .limestoneNormal]
        }
    }
}

enum HDPackStatus: Equatable {
    case notInstalled
    case downloading(progress: Double)
    case installed
    case failed(String)
}

@MainActor
final class HDAssetPackManager: ObservableObject {

    static let shared = HDAssetPackManager()

    /// Optional CDN root URL (e.g. "https://cdn.velvetclub.app/packs/v3/").
    /// When nil, packs use Apple ODR if tagged or bake crisp HD PBR maps on-device.
    static var remoteBaseURL: URL? = nil

    @Published var qualityTier: HDQualityTier {
        didSet {
            UserDefaults.standard.set(qualityTier.rawValue, forKey: Self.tierKey)
        }
    }
    @Published private(set) var statuses: [HDPackID: HDPackStatus] = [:]
    @Published private(set) var statusBanner: String = ""
    @Published private(set) var isBusy: Bool = false

    private var activeODRRequests: [HDPackID: NSBundleResourceRequest] = [:]

    private static let tierKey = "velvetcity.hdQualityTier"
    private static let installedKey = "velvetcity.hdInstalledPacks"

    private init() {
        let savedTier = UserDefaults.standard.string(forKey: Self.tierKey)
            .flatMap(HDQualityTier.init(rawValue:)) ?? .hd
        qualityTier = savedTier
        refreshStatusesFromDisk()
    }

    func isInstalled(_ pack: HDPackID) -> Bool {
        if case .installed = statuses[pack] { return true }
        return false
    }

    var installedCount: Int {
        HDPackID.allCases.filter { isInstalled($0) }.count
    }

    var totalCachedBytes: Int64 {
        HDPackID.allCases.reduce(0) { acc, pack in
            acc + HDProceduralPBRBank.shared.cachedBytes(for: pack.textures)
        }
    }

    var formattedTotalSize: String {
        ByteCountFormatter.string(fromByteCount: totalCachedBytes, countStyle: .file)
    }

    func formattedPackSize(_ pack: HDPackID) -> String {
        let bytes = HDProceduralPBRBank.shared.cachedBytes(for: pack.textures)
        if bytes > 0 {
            return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        }
        let estMB = max(1, pack.textures.count * (qualityTier == .standard ? 1 : 3))
        return "~\(estMB) MB"
    }

    func refreshStatusesFromDisk() {
        let savedIDs = Set(UserDefaults.standard.stringArray(forKey: Self.installedKey) ?? [])
        for pack in HDPackID.allCases {
            let allExist = pack.textures.allSatisfy {
                FileManager.default.fileExists(atPath: HDProceduralPBRBank.fileURL(for: $0).path)
            }
            statuses[pack] = (savedIDs.contains(pack.rawValue) && allExist)
                ? .installed : .notInstalled
        }
    }

    func downloadAllPacks(onUpdated: (() -> Void)? = nil) {
        Task {
            for pack in HDPackID.allCases where !isInstalled(pack) {
                await installPack(pack)
            }
            onUpdated?()
        }
    }

    func downloadPack(_ pack: HDPackID, onUpdated: (() -> Void)? = nil) {
        Task {
            await installPack(pack)
            onUpdated?()
        }
    }

    func removePack(_ pack: HDPackID, onUpdated: (() -> Void)? = nil) {
        activeODRRequests[pack]?.endAccessingResources()
        activeODRRequests.removeValue(forKey: pack)
        HDProceduralPBRBank.shared.removeFiles(for: pack.textures)
        statuses[pack] = .notInstalled
        persistInstalledIDs()
        statusBanner = "Removed \(pack.title)."
        onUpdated?()
    }

    private func installPack(_ pack: HDPackID) async {
        guard !isBusy else { return }
        isBusy = true
        statuses[pack] = .downloading(progress: 0.02)
        statusBanner = "Preparing \(pack.title)..."

        // 1. Optional Remote CDN Pack Download path (for multi-GB hosted USDZ/4K bundles)
        if let baseURL = Self.remoteBaseURL {
            let remoteURL = baseURL.appendingPathComponent("\(pack.rawValue).zip")
            let ok = await downloadFromCDN(url: remoteURL, pack: pack)
            if ok {
                statuses[pack] = .installed
                persistInstalledIDs()
                statusBanner = "Downloaded \(pack.title) from CDN."
                isBusy = false
                return
            }
        }

        // 2. Optional Apple On-Demand Resources (ODR) request when tagged in Xcode
        let odr = NSBundleResourceRequest(tags: [pack.odrTag])
        if await odr.conditionallyBeginAccessingResources() {
            activeODRRequests[pack] = odr
        }

        // 3. On-Device HD PBR Pack Baker (generates & caches real 512/1024px PBR maps)
        let textures = pack.textures
        let res = qualityTier.bakeResolution
        var allOK = true
        for (idx, kind) in textures.enumerated() {
            statusBanner = "Building \(pack.title) (\(idx + 1)/\(textures.count))..."
            let ok = await HDProceduralPBRBank.bakeToDisk(kind: kind, resolution: res)
            if !ok { allOK = false }
            let progress = Double(idx + 1) / Double(max(1, textures.count))
            statuses[pack] = .downloading(progress: progress)
        }

        if allOK {
            HDProceduralPBRBank.shared.clearMemoryCache(for: textures)
            statuses[pack] = .installed
            persistInstalledIDs()
            statusBanner = "Installed \(pack.title) (\(formattedPackSize(pack)))."
        } else {
            statuses[pack] = .failed("Could not write HD textures to device cache.")
            statusBanner = "Failed to install \(pack.title)."
        }
        isBusy = false
    }

    private func downloadFromCDN(url: URL, pack: HDPackID) async -> Bool {
        do {
            let (tempURL, response) = try await URLSession.shared.download(from: url)
            guard let http = response as? HTTPURLResponse,
                  (200...299).contains(http.statusCode) else {
                return false
            }
            let dir = HDProceduralPBRBank.cacheDirectory
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let dest = dir.appendingPathComponent("\(pack.rawValue).zip")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.moveItem(at: tempURL, to: dest)
            statuses[pack] = .downloading(progress: 1.0)
            return true
        } catch {
            return false
        }
    }

    private func persistInstalledIDs() {
        let ids = HDPackID.allCases.filter { isInstalled($0) }.map(\.rawValue)
        UserDefaults.standard.set(ids, forKey: Self.installedKey)
    }
}
