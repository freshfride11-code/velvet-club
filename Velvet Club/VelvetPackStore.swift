import Foundation

/// Downloaded content packs. One app build installs this
/// loader; after that, pack.json, sky PNGs and replacement
/// USDZ files in a stored-entry zip update in app with no
/// new build. Code and shaders still need a build.
@MainActor
enum VelvetPackStore {
    struct Config: Decodable {
        struct Sky: Decodable {
            var saturation: Float = 1.28
            var horizonWarmth: Float = 0.18
            var gradientSharpness: Float = 1.65
            var cloudOpacity: Float = 1
            var cloudHeightScale: Float = 0.52
            var cloudSpeedScale: Float = 0.72
            var cloudScale: Float = 1.18
            var sunHaloScale: Float = 1.25
            var godRayOpacity: Float = 0.20
        }
        struct Car: Decodable {
            var paintTint: [Float] = [0.72, 0.74, 0.78]
            var paintRoughness: Float = 0.24
            var paintMetallic: Float = 0.08
            var clearcoat: Float = 1
            var clearcoatRoughness: Float = 0.06
            var glassTint: [Float] = [0.035, 0.07, 0.10]
            var glassOpacity: Float = 0.58
            var glassRoughness: Float = 0.05
            var tireTint: [Float] = [0.018, 0.018, 0.02]
            var tireRoughness: Float = 0.92
            var rimTint: [Float] = [0.62, 0.64, 0.67]
            var rimRoughness: Float = 0.28
            var rimMetallic: Float = 0.85
            var groundOffset: Float = 0
            var wheelRollSign: Float = -1
            var wheelAxle: [Float] = [0, 0, 1]
        }
        var version: Int = 2
        var sky: Sky = Sky()
        var car: Car = Car()
        var assetGroundOffsets: [String: Float] = [:]
    }

    private(set) static var config = Config()
    private(set) static var generation = 0

    static var packsDirectory: URL {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Packs", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static var extractedDirectory: URL {
        packsDirectory.appendingPathComponent("Extracted", isDirectory: true)
    }

    /// Extract every downloaded stored-entry zip, then reload
    /// the newest pack.json. Deflated entries are skipped:
    /// pack zips are written stored because PNG and USDZ
    /// payloads are already compressed.
    static func refreshFromDownloads() {
        let fm = FileManager.default
        try? fm.createDirectory(at: extractedDirectory,
                                withIntermediateDirectories: true)
        let files = (try? fm.contentsOfDirectory(
            at: packsDirectory, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension.lowercased() == "zip" {
            extractStoredZip(file)
        }
        loadConfig()
    }

    static func fileURL(relativePath: String) -> URL? {
        let fm = FileManager.default
        let packs = (try? fm.contentsOfDirectory(
            at: extractedDirectory, includingPropertiesForKeys: nil)) ?? []
        // Newest extracted pack first.
        let sorted = packs.sorted {
            let a = (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
            let b = (try? $1.resourceValues(forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
            return a > b
        }
        for pack in sorted {
            let candidate = pack.appendingPathComponent(relativePath)
            if fm.fileExists(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    static func assetOverrideURL(named name: String) -> URL? {
        fileURL(relativePath: "assets/\(name).usdz")
    }

    static func skyTextureURL(named name: String) -> URL? {
        fileURL(relativePath: "sky/\(name).png")
    }

    private static func loadConfig() {
        guard let url = fileURL(relativePath: "pack.json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(Config.self, from: data)
        else { return }
        config = decoded
        generation += 1
    }

    private static func extractStoredZip(_ zip: URL) {
        guard let data = try? Data(contentsOf: zip) else { return }
        let name = zip.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "packs_", with: "")
        let destination = extractedDirectory
            .appendingPathComponent(name, isDirectory: true)
        let fm = FileManager.default
        try? fm.createDirectory(at: destination,
                                withIntermediateDirectories: true)
        var offset = 0
        while offset + 30 <= data.count {
            guard read32(data, offset) == 0x04034b50 else { break }
            let method = read16(data, offset + 8)
            let compressedSize = Int(read32(data, offset + 18))
            let nameLength = Int(read16(data, offset + 26))
            let extraLength = Int(read16(data, offset + 28))
            let nameStart = offset + 30
            let dataStart = nameStart + nameLength + extraLength
            guard dataStart + compressedSize <= data.count,
                  let entry = String(
                    data: data[nameStart..<(nameStart + nameLength)],
                    encoding: .utf8)
            else { break }
            if method == 0, !entry.hasSuffix("/"),
               !entry.contains("..") {
                let out = destination.appendingPathComponent(entry)
                try? fm.createDirectory(
                    at: out.deletingLastPathComponent(),
                    withIntermediateDirectories: true)
                try? data[dataStart..<(dataStart + compressedSize)]
                    .write(to: out, options: .atomic)
            }
            offset = dataStart + compressedSize
        }
    }

    private static func read16(_ data: Data, _ offset: Int) -> UInt16 {
        UInt16(data[offset]) | UInt16(data[offset + 1]) << 8
    }

    private static func read32(_ data: Data, _ offset: Int) -> UInt32 {
        UInt32(data[offset])
            | UInt32(data[offset + 1]) << 8
            | UInt32(data[offset + 2]) << 16
            | UInt32(data[offset + 3]) << 24
    }
}
