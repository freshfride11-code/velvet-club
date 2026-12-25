//
//  DeviceCache.swift
//  Velvet Club
//
//  Persistent on-device cache stored in Library/Caches/VelvetCityCache/
//  plus memory-aware prototype retention helpers.
//  Caches pre-computed USDZ bounds/normalization transforms by
//  (asset name, bundle file size) so repeated launches and venue
//  transitions skip expensive full-hierarchy vertex walks, while
//  respecting iOS storage conventions and memory warnings.
//

import Foundation
import simd

struct CachedAssetBounds: Codable, Sendable {
    let fileSize: Int
    let minX: Float
    let minY: Float
    let minZ: Float
    let extentX: Float
    let extentY: Float
    let extentZ: Float
    let centerX: Float
    let centerY: Float
    let centerZ: Float
}

@MainActor
final class DeviceCache {

    static let shared = DeviceCache()

    private let cacheDirectory: URL
    private let boundsFileURL: URL
    private let versionKey = "vc.cache.appVersion"

    private var boundsTable: [String: CachedAssetBounds] = [:]
    private var dirty = false

    private init() {
        let base = FileManager.default.urls(
            for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        cacheDirectory = base.appendingPathComponent(
            "VelvetCityCache", isDirectory: true)
        boundsFileURL = cacheDirectory.appendingPathComponent("bounds-v1.json")
        ensureDirectoryAndVersion()
        loadFromDisk()
    }

    // MARK: - Bounds Cache

    func cachedBounds(for assetName: String,
                      bundleURL: URL) -> CachedAssetBounds? {
        guard let entry = boundsTable[assetName],
              let size = Self.fileSize(at: bundleURL),
              entry.fileSize == size else {
            return nil
        }
        return entry
    }

    func storeBounds(for assetName: String,
                     bundleURL: URL,
                     min: SIMD3<Float>,
                     extents: SIMD3<Float>,
                     center: SIMD3<Float>) {
        guard let size = Self.fileSize(at: bundleURL),
              min.y.isFinite, extents.x.isFinite else { return }
        boundsTable[assetName] = CachedAssetBounds(
            fileSize: size,
            minX: min.x, minY: min.y, minZ: min.z,
            extentX: extents.x, extentY: extents.y, extentZ: extents.z,
            centerX: center.x, centerY: center.y, centerZ: center.z)
        dirty = true
        saveToDisk()
    }

    // MARK: - Cache Stats & Management

    var cachedEntryCount: Int {
        boundsTable.count
    }

    func diskUsageBytes() -> Int64 {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]) else { return 0 }
        var total: Int64 = 0
        for url in items {
            if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    func formattedSummary(inMemoryPrototypes: Int) -> String {
        let kb = max(1, Int((Double(diskUsageBytes()) / 1024.0).rounded()))
        if inMemoryPrototypes > 0 {
            return "\(inMemoryPrototypes) warm · \(kb) KB"
        }
        return "\(boundsTable.count) indexed · \(kb) KB"
    }

    /// Clears both on-device disk cache and in-memory asset caches.
    func clearAll() {
        boundsTable.removeAll()
        dirty = false
        try? FileManager.default.removeItem(at: cacheDirectory)
        try? FileManager.default.createDirectory(
            at: cacheDirectory, withIntermediateDirectories: true)
        AssetLoader.purgeAllCaches()
        RenderPolish.clearCachedIBL()
    }

    // MARK: - Persistence

    private func ensureDirectoryAndVersion() {
        let fm = FileManager.default
        let currentVersion = Self.appVersionStamp()
        let savedVersion = UserDefaults.standard.string(forKey: versionKey)
        if savedVersion != currentVersion {
            try? fm.removeItem(at: cacheDirectory)
            UserDefaults.standard.set(currentVersion, forKey: versionKey)
        }
        if !fm.fileExists(atPath: cacheDirectory.path) {
            try? fm.createDirectory(
                at: cacheDirectory, withIntermediateDirectories: true)
        }
    }

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: boundsFileURL),
              let decoded = try? JSONDecoder().decode(
                [String: CachedAssetBounds].self, from: data) else {
            return
        }
        boundsTable = decoded
    }

    private func saveToDisk() {
        guard dirty else { return }
        dirty = false
        guard let data = try? JSONEncoder().encode(boundsTable) else { return }
        try? data.write(to: boundsFileURL, options: [.atomic])
    }

    private static func fileSize(at url: URL) -> Int? {
        (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
    }

    private static func appVersionStamp() -> String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short)-\(build)"
    }
}
