//
//  HDProceduralPBRBank.swift
//  Velvet Club
//
//  On-device HD PBR texture baker & disk cache (512px / 1024px).
//  Generates real normal maps and roughness maps for:
//  - HD Outfits & Skin (velvet micro-pile, satin twill, sequin facets,
//    lace weave, matte crepe, fine skin pores)
//  - HD Vehicles (metallic flake normal map, tire tread normal map)
//  - HD City & Wet Roads (wet asphalt aggregate + puddle roughness map,
//    limestone sidewalk grain)
//
//  Baked PNGs persist in Caches/VelvetHDPacks/textures/ so they load
//  instantly across launches without re-baking.
//

import CoreGraphics
import Foundation
import ImageIO
import RealityKit
import UIKit
import UniformTypeIdentifiers

enum HDTextureKind: String, CaseIterable, Sendable {
    case velvetNormal = "hd_velvet_normal"
    case satinNormal = "hd_satin_normal"
    case sequinNormal = "hd_sequin_normal"
    case sequinRoughness = "hd_sequin_roughness"
    case laceNormal = "hd_lace_normal"
    case crepeNormal = "hd_crepe_normal"
    case skinPoreNormal = "hd_skin_pore_normal"
    case carFlakeNormal = "hd_car_flake_normal"
    case tireTreadNormal = "hd_tire_tread_normal"
    case wetAsphaltNormal = "hd_wet_asphalt_normal"
    case wetAsphaltRoughness = "hd_wet_asphalt_roughness"
    case limestoneNormal = "hd_limestone_normal"

    var semantic: TextureResource.Semantic {
        switch self {
        case .sequinRoughness, .wetAsphaltRoughness:
            return .raw
        default:
            return .normal
        }
    }
}

@MainActor
final class HDProceduralPBRBank {

    static let shared = HDProceduralPBRBank()

    private var loadedResources: [HDTextureKind: TextureResource] = [:]

    private init() {}

    nonisolated static var cacheDirectory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("VelvetHDPacks/textures", isDirectory: true)
    }

    func texture(for kind: HDTextureKind) -> TextureResource? {
        if let cached = loadedResources[kind] {
            return cached
        }
        let fileURL = Self.fileURL(for: kind)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return nil
        }
        if let tex = try? TextureResource.load(
            contentsOf: fileURL,
            withName: kind.rawValue,
            options: .init(semantic: kind.semantic)) {
            loadedResources[kind] = tex
            return tex
        }
        return nil
    }

    func clearMemoryCache(for kinds: [HDTextureKind]) {
        for kind in kinds {
            loadedResources.removeValue(forKey: kind)
        }
    }

    func removeFiles(for kinds: [HDTextureKind]) {
        clearMemoryCache(for: kinds)
        for kind in kinds {
            let url = Self.fileURL(for: kind)
            try? FileManager.default.removeItem(at: url)
        }
    }

    func cachedBytes(for kinds: [HDTextureKind]) -> Int64 {
        var total: Int64 = 0
        for kind in kinds {
            let url = Self.fileURL(for: kind)
            if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
               let size = attrs[.size] as? NSNumber {
                total += size.int64Value
            }
        }
        return total
    }

    nonisolated static func fileURL(for kind: HDTextureKind) -> URL {
        cacheDirectory.appendingPathComponent("\(kind.rawValue).png")
    }

    /// Bakes one HD texture off the main thread and writes it to the disk cache.
    nonisolated static func bakeToDisk(kind: HDTextureKind, resolution: Int) async -> Bool {
        let size = max(128, min(1024, resolution))
        return await Task.detached(priority: .userInitiated) {
            let dir = cacheDirectory
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let url = fileURL(for: kind)
            guard let cgImage = generateImage(kind: kind, size: size) else {
                return false
            }
            guard let dest = CGImageDestinationCreateWithURL(
                url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
                return false
            }
            CGImageDestinationAddImage(dest, cgImage, nil)
            return CGImageDestinationFinalize(dest)
        }.value
    }

    // MARK: - Procedural Height -> Normal & Roughness Generators

    nonisolated private static func generateImage(kind: HDTextureKind, size: Int) -> CGImage? {
        var rgba = [UInt8](repeating: 255, count: size * size * 4)
        let fSize = Float(size)

        switch kind {
        case .sequinRoughness:
            for y in 0..<size {
                for x in 0..<size {
                    let u = Float(x) / fSize
                    let v = Float(y) / fSize
                    let row = floor(v * 64.0)
                    let cellX = (u * 64.0 + (Int(row) % 2 == 0 ? 0.0 : 0.5)).truncatingRemainder(dividingBy: 1.0)
                    let cellY = (v * 64.0).truncatingRemainder(dividingBy: 1.0)
                    let dx = cellX - 0.5
                    let dy = cellY - 0.5
                    let dist = sqrt(dx * dx + dy * dy)
                    // Shiny low-roughness metallic sequin discs on matte backing
                    let rough: Float = dist < 0.38 ? (0.12 + 0.08 * hash2D(Int(u * 64), Int(row))) : 0.78
                    let byte = UInt8(max(0, min(255, Int(rough * 255.0))))
                    let idx = (y * size + x) * 4
                    rgba[idx] = byte
                    rgba[idx + 1] = byte
                    rgba[idx + 2] = byte
                    rgba[idx + 3] = 255
                }
            }

        case .wetAsphaltRoughness:
            for y in 0..<size {
                for x in 0..<size {
                    let u = Float(x) / fSize
                    let v = Float(y) / fSize
                    // Organic low-frequency puddle mask + high-frequency road grain
                    let p1 = sin(u * 6.28318 * 2.0 + cos(v * 6.28318 * 2.0)) * 0.5 + 0.5
                    let p2 = cos(u * 6.28318 * 3.0 - v * 6.28318 * 2.0) * 0.5 + 0.5
                    let puddle = p1 * 0.6 + p2 * 0.4
                    let grain = hash2D(x, y) * 0.14
                    let rough: Float = puddle > 0.62 ? (0.05 + grain * 0.25) : (0.38 + grain)
                    let byte = UInt8(max(0, min(255, Int(rough * 255.0))))
                    let idx = (y * size + x) * 4
                    rgba[idx] = byte
                    rgba[idx + 1] = byte
                    rgba[idx + 2] = byte
                    rgba[idx + 3] = 255
                }
            }

        default:
            // Generate heightfield then compute tangent-space normal map
            var heights = [Float](repeating: 0, count: size * size)
            for y in 0..<size {
                for x in 0..<size {
                    heights[y * size + x] = sampleHeight(kind: kind, x: x, y: y, size: size)
                }
            }
            let strength = normalStrength(for: kind)
            for y in 0..<size {
                let ym = (y - 1 + size) % size
                let yp = (y + 1) % size
                for x in 0..<size {
                    let xm = (x - 1 + size) % size
                    let xp = (x + 1) % size
                    let dx = (heights[y * size + xp] - heights[y * size + xm]) * strength
                    let dy = (heights[yp * size + x] - heights[ym * size + x]) * strength
                    let len = sqrt(dx * dx + dy * dy + 1.0)
                    let nx = (-dx / len) * 0.5 + 0.5
                    let ny = (-dy / len) * 0.5 + 0.5
                    let nz = (1.0 / len) * 0.5 + 0.5
                    let idx = (y * size + x) * 4
                    rgba[idx] = UInt8(max(0, min(255, Int(nx * 255.0))))
                    rgba[idx + 1] = UInt8(max(0, min(255, Int(ny * 255.0))))
                    rgba[idx + 2] = UInt8(max(0, min(255, Int(nz * 255.0))))
                    rgba[idx + 3] = 255
                }
            }
        }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        guard let provider = CGDataProvider(data: Data(rgba) as CFData) else {
            return nil
        }
        return CGImage(
            width: size,
            height: size,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent)
    }

    nonisolated private static func normalStrength(for kind: HDTextureKind) -> Float {
        switch kind {
        case .velvetNormal: return 1.8
        case .satinNormal: return 1.1
        case .sequinNormal: return 4.2
        case .laceNormal: return 3.4
        case .crepeNormal: return 2.2
        case .skinPoreNormal: return 0.9
        case .carFlakeNormal: return 1.5
        case .tireTreadNormal: return 4.5
        case .wetAsphaltNormal: return 2.6
        case .limestoneNormal: return 2.0
        default: return 1.5
        }
    }

    nonisolated private static func sampleHeight(kind: HDTextureKind, x: Int, y: Int, size: Int) -> Float {
        let fSize = Float(size)
        let u = Float(x) / fSize
        let v = Float(y) / fSize
        switch kind {
        case .velvetNormal:
            let pile = hash2D(x, y) * 0.55
            let nap = sin(v * 6.28318 * 48.0 + sin(u * 6.28318 * 6.0) * 1.4) * 0.25 + 0.25
            return pile + nap
        case .satinNormal:
            // Fine diagonal silk twill weave
            return sin((u + v) * 6.28318 * 96.0) * 0.35 + sin((u - v) * 6.28318 * 32.0) * 0.15 + 0.5
        case .sequinNormal:
            let row = floor(v * 64.0)
            let cx = (u * 64.0 + (Int(row) % 2 == 0 ? 0.0 : 0.5)).truncatingRemainder(dividingBy: 1.0) - 0.5
            let cy = (v * 64.0).truncatingRemainder(dividingBy: 1.0) - 0.5
            let r = sqrt(cx * cx + cy * cy)
            if r < 0.38 {
                let tilt = (hash2D(Int(u * 64), Int(row)) - 0.5) * 0.5
                return 0.85 - r * 0.6 + cx * tilt
            }
            return 0.15
        case .laceNormal:
            let w1 = abs(sin(u * 6.28318 * 24.0) * cos(v * 6.28318 * 24.0))
            let w2 = abs(sin((u + v) * 6.28318 * 16.0))
            return max(w1, w2 * 0.7)
        case .crepeNormal:
            let warp = sin(u * 6.28318 * 72.0) * 0.25
            let weft = cos(v * 6.28318 * 72.0) * 0.25
            return 0.5 + warp + weft + (hash2D(x, y) - 0.5) * 0.35
        case .skinPoreNormal:
            let fine = hash2D(x / 2, y / 2) * 0.6 + hash2D(x, y) * 0.4
            return fine
        case .carFlakeNormal:
            // Random metallic paint flake facets
            let flake = hash2D(x / 2, y / 2)
            return flake > 0.72 ? flake : 0.5
        case .tireTreadNormal:
            let chevron = sin((v * 20.0 + abs(u - 0.5) * 8.0) * 6.28318)
            let groove: Float = (abs(u - 0.32) < 0.04 || abs(u - 0.68) < 0.04) ? 0.0 : 1.0
            return (chevron > -0.25 ? 0.85 : 0.2) * groove
        case .wetAsphaltNormal:
            let p1 = sin(u * 6.28318 * 2.0 + cos(v * 6.28318 * 2.0)) * 0.5 + 0.5
            let p2 = cos(u * 6.28318 * 3.0 - v * 6.28318 * 2.0) * 0.5 + 0.5
            let puddle = p1 * 0.6 + p2 * 0.4
            let aggregate = hash2D(x, y) * 0.65 + hash2D(x / 2, y / 2) * 0.35
            return puddle > 0.62 ? 0.5 : aggregate
        case .limestoneNormal:
            let slabX = (u * 4.0).truncatingRemainder(dividingBy: 1.0)
            let slabY = (v * 4.0).truncatingRemainder(dividingBy: 1.0)
            let joint: Float = (slabX < 0.025 || slabY < 0.025) ? 0.15 : 0.75
            return joint + (hash2D(x / 2, y / 2) - 0.5) * 0.22
        default:
            return 0.5
        }
    }

    nonisolated private static func hash2D(_ x: Int, _ y: Int) -> Float {
        var n = UInt32(bitPattern: Int32(truncatingIfNeeded: x &* 374761393 &+ y &* 668265263))
        n = (n ^ (n >> 13)) &* 1274126177
        n = n ^ (n >> 16)
        return Float(n & 0xFFFF) / 65535.0
    }
}
