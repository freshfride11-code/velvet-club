//
//  VelvetPackStore.swift
//  Velvet City
//
//  Downloaded content packs, format v4. One app build
//  installs this loader; after that, pack.json plus
//  replacement assets, interiors, outfits, districts,
//  textures, sky images and audio in a zip update in
//  app with no new build. Code and shaders still need
//  a build.
//
//  API for other systems (all @MainActor):
//    VelvetPackStore.config            merged pack config
//    VelvetPackStore.generation        bumps when the
//                                      active set or any
//                                      extracted pack
//                                      changes; drop
//                                      caches keyed on it
//    VelvetPackStore.activePacks       [PackInfo], newest
//                                      version first
//    VelvetPackStore.installedPacks    incl. disabled
//    VelvetPackStore.activeRecords     [PackRecord] from
//                                      the active list
//    VelvetPackStore.statusLine        human status
//    VelvetPackStore.lastError         last pack error
//    VelvetPackStore.refreshFromDownloads()
//                                      extract new or
//                                      changed zips in
//                                      Application
//                                      Support/Packs and
//                                      rebuild config.
//                                      Never prunes.
//    VelvetPackStore.fileURL(relativePath:)
//                                      exact relative
//                                      path, highest pack
//                                      version first
//    VelvetPackStore.assetOverrideURL(named:)
//                                      assets/, interiors/,
//                                      outfits/, districts/,
//                                      then pack root
//                                      (.usdz)
//    VelvetPackStore.interiorAssetURL(venueID:)
//                                      config.interiorAssets
//                                      mapping, then
//                                      interiors/, assets/
//    VelvetPackStore.outfitAssetURL(named:)
//    VelvetPackStore.districtAssetURL(named:)
//    VelvetPackStore.textureURL(named:)
//                                      textures/, sky/
//                                      (png/jpg/jpeg/heic)
//    VelvetPackStore.skyTextureURL(named:)
//                                      sky/, textures/
//    VelvetPackStore.audioURL(named:)
//                                      audio/, sounds/
//                                      (m4a/mp3/wav/caf/aac)
//    VelvetPackStore.assetNames        [String] .usdz
//                                      basenames in active
//                                      packs plus catalog
//                                      additions, sorted
//    VelvetPackStore.assetNames(in:)   one subdirectory
//    VelvetPackStore.textureNames / audioNames
//    VelvetPackStore.setActivePacks([PackRecord])
//                                      persist the active
//                                      list (the only way
//                                      packs get disabled
//                                      or pruned)
//    VelvetPackStore.pruneInactivePacks() -> Int
//                                      delete zip and
//                                      extracted files for
//                                      packs not on the
//                                      active list. Only
//                                      call after a
//                                      successful manifest.
//    VelvetPackStore.rollbackPack(id:) -> Bool
//                                      swap in the kept
//                                      previous extraction
//    VelvetPackStore.sha256Hex(ofFileAt:) -> String?
//
//  Config sections (every field optional in pack.json;
//  missing or wrong-typed fields keep the lower pack's
//  value, then the bundled default):
//    config.id / version / schema / minBuild
//    config.sky.*            saturation, warmth, clouds
//    config.car.*            paint, glass, tyres, rims,
//                            groundOffset, wheelAxle
//    config.interior.*       light/emissive/ambient
//                            scales, tints, fog
//    config.outfit.*         saturation, roughness, ...
//    config.district.*       prop density, light, fog
//    config.water.*          tint, roughness, opacity,
//                            wave and caustics scales
//    config.materials        [name: MaterialOverride]
//                            tint/roughness/metallic/
//                            clearcoat/emissive/
//                            opacity/texture, all
//                            optional per material
//    config.outfitColourways [{id, label, rgb:[r,g,b]}]
//    config.interiorAssets   [venueID: assetName]
//    config.districtAssets   [district: [assetName]]
//                            pools; a flat [assetName]
//                            array in pack.json is
//                            accepted as the "all"
//                            pool. districtAssetNames
//                            is the flat [String].
//    config.outfitAssets     [outfitID: assetName]
//    config.assetGroundOffsets [assetName: Float]
//    config.assetScales      [assetName: Float]
//    config.catalogAdditions [assetName]
//    config.catalog          {additions, buildings,
//                            interiors, outfits,
//                            props, cars, districts}
//
//  Pack zip layout (stored or deflate entries; a single
//  wrapping folder is unwrapped):
//    pack.json
//    assets/<name>.usdz     interiors/<name>.usdz
//    outfits/<name>.usdz    districts/<name>.usdz
//    textures/<name>.png    sky/<name>.png
//    audio/<name>.m4a
//
//  Safety: central-directory parsing (data descriptors
//  and ZIP64 sizes supported), CRC32 per entry, path
//  traversal and symlink entries rejected, entry count
//  and uncompressed size capped, extraction staged and
//  validated before an atomic swap that keeps the
//  previous extraction as a rollback backup. A pack
//  whose schema is newer than supportedSchema, whose
//  minBuild exceeds this build, or whose pack.json is
//  malformed is rejected and the previous extraction
//  stays live. Config dictionaries merge field by
//  field from the lowest active version up, so a small
//  high-version pack can override one sky value without
//  restating everything. Arrays replace, not append.
//

import Compression
import CryptoKit
import Foundation

@MainActor
enum VelvetPackStore {

    /// Highest pack.json schema this build understands.
    nonisolated static let supportedSchema = 5

    /// This build's CFBundleVersion as an integer, for
    /// minBuild checks. 0 when unparseable.
    nonisolated static var currentBuild: Int {
        let raw = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
        let digits = raw.prefix { $0.isNumber }
        return Int(digits) ?? 0
    }

    // MARK: - Config

    struct Config: Decodable, Equatable {
        struct Sky: Decodable, Equatable {
            var saturation: Float = 1.28
            var horizonWarmth: Float = 0.18
            var gradientSharpness: Float = 1.65
            var cloudOpacity: Float = 0.55
            var cloudHeightScale: Float = 1
            var cloudMinHeight: Float = 108
            var cloudSpeedScale: Float = 0.55
            var cloudScale: Float = 0.72
            var sunHaloScale: Float = 1.35
            var godRayOpacity: Float = 0.28
            var sunIntensity: Float = 0.82
            var exposure: Float = 0.78
            var preferredHour: Float = 18.05
            var ambientScale: Float = 0.58
            var skyFillScale: Float = 0.42
            var sunWarmth: Float = 0.72
            var neonScale: Float = 1.3

            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                let d = Sky()
                saturation = velvetClamp(c.velvetValue(Float.self, forKey: .saturation, default: d.saturation), 0, 4)
                horizonWarmth = velvetClamp(c.velvetValue(Float.self, forKey: .horizonWarmth, default: d.horizonWarmth), -1, 1)
                gradientSharpness = velvetClamp(c.velvetValue(Float.self, forKey: .gradientSharpness, default: d.gradientSharpness), 0.1, 8)
                cloudOpacity = velvetClamp(c.velvetValue(Float.self, forKey: .cloudOpacity, default: d.cloudOpacity), 0, 1)
                cloudHeightScale = velvetClamp(c.velvetValue(Float.self, forKey: .cloudHeightScale, default: d.cloudHeightScale), 0, 8)
                cloudMinHeight = velvetClamp(c.velvetValue(Float.self, forKey: .cloudMinHeight, default: d.cloudMinHeight), 0, 240)
                cloudSpeedScale = velvetClamp(c.velvetValue(Float.self, forKey: .cloudSpeedScale, default: d.cloudSpeedScale), 0, 8)
                cloudScale = velvetClamp(c.velvetValue(Float.self, forKey: .cloudScale, default: d.cloudScale), 0, 8)
                sunHaloScale = velvetClamp(c.velvetValue(Float.self, forKey: .sunHaloScale, default: d.sunHaloScale), 0, 8)
                godRayOpacity = velvetClamp(c.velvetValue(Float.self, forKey: .godRayOpacity, default: d.godRayOpacity), 0, 1)
                sunIntensity = velvetClamp(c.velvetValue(Float.self, forKey: .sunIntensity, default: d.sunIntensity), 0, 8)
                exposure = velvetClamp(c.velvetValue(Float.self, forKey: .exposure, default: d.exposure), 0, 4)
                preferredHour = velvetClamp(c.velvetValue(Float.self, forKey: .preferredHour, default: d.preferredHour), 0, 23.99)
                ambientScale = velvetClamp(c.velvetValue(Float.self, forKey: .ambientScale, default: d.ambientScale), 0, 4)
                skyFillScale = velvetClamp(c.velvetValue(Float.self, forKey: .skyFillScale, default: d.skyFillScale), 0, 4)
                sunWarmth = velvetClamp(c.velvetValue(Float.self, forKey: .sunWarmth, default: d.sunWarmth), 0, 1)
                neonScale = velvetClamp(c.velvetValue(Float.self, forKey: .neonScale, default: d.neonScale), 0, 4)
            }
            enum CodingKeys: String, CodingKey {
                case saturation, horizonWarmth, gradientSharpness
                case cloudOpacity, cloudHeightScale, cloudMinHeight
                case cloudSpeedScale, cloudScale, sunHaloScale
                case godRayOpacity, sunIntensity, exposure
                case preferredHour, ambientScale, skyFillScale
                case sunWarmth, neonScale
            }
        }

        struct Car: Decodable, Equatable {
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
            // Permanent user ban: the white coupe with
            // red oval tail lights. It spawned as both
            // coupe-classic and plain coupe (showroom
            // race slot, parked and moving traffic), so
            // both names are banned in code. Pack lists
            // only add to this; no pack can unban it.
            var bannedKinds: [String] = [
                "coupe-classic", "coupe"]
            var bannedAssets: [String] = [
                "traffic-coupe-classic", "traffic-coupe"]
            /// Saturation multiplier for authored paint.
            /// Paint colour itself is preserved per car;
            /// paintTint is only a fallback for a car
            /// whose authored paint is pale grey.
            var paintSaturation: Float = 1.35

            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                let d = Car()
                paintTint = velvetRGB(c.velvetValue([Float].self, forKey: .paintTint, default: d.paintTint), fallback: d.paintTint)
                paintRoughness = velvetClamp(c.velvetValue(Float.self, forKey: .paintRoughness, default: d.paintRoughness), 0, 1)
                paintMetallic = velvetClamp(c.velvetValue(Float.self, forKey: .paintMetallic, default: d.paintMetallic), 0, 1)
                clearcoat = velvetClamp(c.velvetValue(Float.self, forKey: .clearcoat, default: d.clearcoat), 0, 1)
                clearcoatRoughness = velvetClamp(c.velvetValue(Float.self, forKey: .clearcoatRoughness, default: d.clearcoatRoughness), 0, 1)
                glassTint = velvetRGB(c.velvetValue([Float].self, forKey: .glassTint, default: d.glassTint), fallback: d.glassTint)
                glassOpacity = velvetClamp(c.velvetValue(Float.self, forKey: .glassOpacity, default: d.glassOpacity), 0, 1)
                glassRoughness = velvetClamp(c.velvetValue(Float.self, forKey: .glassRoughness, default: d.glassRoughness), 0, 1)
                tireTint = velvetRGB(c.velvetValue([Float].self, forKey: .tireTint, default: d.tireTint), fallback: d.tireTint)
                tireRoughness = velvetClamp(c.velvetValue(Float.self, forKey: .tireRoughness, default: d.tireRoughness), 0, 1)
                rimTint = velvetRGB(c.velvetValue([Float].self, forKey: .rimTint, default: d.rimTint), fallback: d.rimTint)
                rimRoughness = velvetClamp(c.velvetValue(Float.self, forKey: .rimRoughness, default: d.rimRoughness), 0, 1)
                rimMetallic = velvetClamp(c.velvetValue(Float.self, forKey: .rimMetallic, default: d.rimMetallic), 0, 1)
                groundOffset = velvetFinite(c.velvetValue(Float.self, forKey: .groundOffset, default: d.groundOffset), fallback: 0)
                wheelRollSign = c.velvetValue(Float.self, forKey: .wheelRollSign, default: d.wheelRollSign) < 0 ? -1 : 1
                wheelAxle = velvetVec3(c.velvetValue([Float].self, forKey: .wheelAxle, default: d.wheelAxle), fallback: d.wheelAxle)
                bannedKinds = Array(Set(d.bannedKinds + c.velvetValue([String].self, forKey: .bannedKinds, default: []))).sorted()
                bannedAssets = Array(Set(d.bannedAssets + c.velvetValue([String].self, forKey: .bannedAssets, default: []))).sorted()
                paintSaturation = velvetClamp(c.velvetValue(Float.self, forKey: .paintSaturation, default: d.paintSaturation), 0, 3)
            }
            enum CodingKeys: String, CodingKey {
                case paintTint, paintRoughness, paintMetallic
                case clearcoat, clearcoatRoughness, glassTint
                case glassOpacity, glassRoughness, tireTint
                case tireRoughness, rimTint, rimRoughness
                case rimMetallic, groundOffset, wheelRollSign
                case wheelAxle, bannedKinds, bannedAssets
                case paintSaturation
            }
        }

        struct Interior: Decodable, Equatable {
            var lightIntensityScale: Float = 1
            var emissiveScale: Float = 1
            var ambientScale: Float = 1
            var fogDensity: Float = 0
            var wallTint: [Float] = [1, 1, 1]
            var floorTint: [Float] = [1, 1, 1]
            var floorRoughness: Float = 0.35

            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                let d = Interior()
                lightIntensityScale = velvetClamp(c.velvetValue(Float.self, forKey: .lightIntensityScale, default: d.lightIntensityScale), 0, 8)
                emissiveScale = velvetClamp(c.velvetValue(Float.self, forKey: .emissiveScale, default: d.emissiveScale), 0, 8)
                ambientScale = velvetClamp(c.velvetValue(Float.self, forKey: .ambientScale, default: d.ambientScale), 0, 8)
                fogDensity = velvetClamp(c.velvetValue(Float.self, forKey: .fogDensity, default: d.fogDensity), 0, 1)
                wallTint = velvetRGB(c.velvetValue([Float].self, forKey: .wallTint, default: d.wallTint), fallback: d.wallTint)
                floorTint = velvetRGB(c.velvetValue([Float].self, forKey: .floorTint, default: d.floorTint), fallback: d.floorTint)
                floorRoughness = velvetClamp(c.velvetValue(Float.self, forKey: .floorRoughness, default: d.floorRoughness), 0, 1)
            }
            enum CodingKeys: String, CodingKey {
                case lightIntensityScale, emissiveScale, ambientScale
                case fogDensity, wallTint, floorTint, floorRoughness
            }
        }

        struct Outfit: Decodable, Equatable {
            var saturation: Float = 1
            var roughness: Float = 0.85
            var metallic: Float = 0
            var tintScale: Float = 1
            var emissiveScale: Float = 1

            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                let d = Outfit()
                saturation = velvetClamp(c.velvetValue(Float.self, forKey: .saturation, default: d.saturation), 0, 4)
                roughness = velvetClamp(c.velvetValue(Float.self, forKey: .roughness, default: d.roughness), 0, 1)
                metallic = velvetClamp(c.velvetValue(Float.self, forKey: .metallic, default: d.metallic), 0, 1)
                tintScale = velvetClamp(c.velvetValue(Float.self, forKey: .tintScale, default: d.tintScale), 0, 4)
                emissiveScale = velvetClamp(c.velvetValue(Float.self, forKey: .emissiveScale, default: d.emissiveScale), 0, 8)
            }
            enum CodingKeys: String, CodingKey {
                case saturation, roughness, metallic, tintScale, emissiveScale
            }
        }

        struct District: Decodable, Equatable {
            var propDensityScale: Float = 1
            var lightIntensityScale: Float = 1
            var assetScale: Float = 1
            var fogDensity: Float = 0
            var saturation: Float = 1
            var groundTint: [Float] = [1, 1, 1]

            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                let d = District()
                propDensityScale = velvetClamp(c.velvetValue(Float.self, forKey: .propDensityScale, default: d.propDensityScale), 0, 4)
                lightIntensityScale = velvetClamp(c.velvetValue(Float.self, forKey: .lightIntensityScale, default: d.lightIntensityScale), 0, 8)
                assetScale = velvetClamp(c.velvetValue(Float.self, forKey: .assetScale, default: d.assetScale), 0.01, 100)
                fogDensity = velvetClamp(c.velvetValue(Float.self, forKey: .fogDensity, default: d.fogDensity), 0, 1)
                saturation = velvetClamp(c.velvetValue(Float.self, forKey: .saturation, default: d.saturation), 0, 4)
                groundTint = velvetRGB(c.velvetValue([Float].self, forKey: .groundTint, default: d.groundTint), fallback: d.groundTint)
            }
            enum CodingKeys: String, CodingKey {
                case propDensityScale, lightIntensityScale, assetScale
                case fogDensity, saturation, groundTint
            }
        }

        struct Water: Decodable, Equatable {
            var tint: [Float] = [0.03, 0.42, 0.52]
            var roughness: Float = 0.06
            var metallic: Float = 0
            var clearcoat: Float = 1
            var clearcoatRoughness: Float = 0.08
            var opacity: Float = 0.88
            var waveHeightScale: Float = 1
            var waveSpeedScale: Float = 1
            var causticsOpacity: Float = 0.16
            var normalScale: Float = 1

            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                let d = Water()
                tint = velvetRGB(c.velvetValue([Float].self, forKey: .tint, default: d.tint), fallback: d.tint)
                roughness = velvetClamp(c.velvetValue(Float.self, forKey: .roughness, default: d.roughness), 0, 1)
                metallic = velvetClamp(c.velvetValue(Float.self, forKey: .metallic, default: d.metallic), 0, 1)
                clearcoat = velvetClamp(c.velvetValue(Float.self, forKey: .clearcoat, default: d.clearcoat), 0, 1)
                clearcoatRoughness = velvetClamp(c.velvetValue(Float.self, forKey: .clearcoatRoughness, default: d.clearcoatRoughness), 0, 1)
                opacity = velvetClamp(c.velvetValue(Float.self, forKey: .opacity, default: d.opacity), 0, 1)
                waveHeightScale = velvetClamp(c.velvetValue(Float.self, forKey: .waveHeightScale, default: d.waveHeightScale), 0, 8)
                waveSpeedScale = velvetClamp(c.velvetValue(Float.self, forKey: .waveSpeedScale, default: d.waveSpeedScale), 0, 8)
                causticsOpacity = velvetClamp(c.velvetValue(Float.self, forKey: .causticsOpacity, default: d.causticsOpacity), 0, 1)
                normalScale = velvetClamp(c.velvetValue(Float.self, forKey: .normalScale, default: d.normalScale), 0, 8)
            }
            enum CodingKeys: String, CodingKey {
                case tint, roughness, metallic, clearcoat
                case clearcoatRoughness, opacity, waveHeightScale
                case waveSpeedScale, causticsOpacity, normalScale
            }
        }

        /// One named material override. Every field is
        /// optional: only the named properties change.
        struct MaterialOverride: Decodable, Equatable {
            var tint: [Float]?
            var roughness: Float?
            var metallic: Float?
            var clearcoat: Float?
            var clearcoatRoughness: Float?
            var emissive: [Float]?
            var emissiveIntensity: Float?
            var opacity: Float?
            var texture: String?

            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                tint = c.velvetOptional([Float].self, forKey: .tint)
                    .map { velvetRGB($0, fallback: [1, 1, 1]) }
                roughness = c.velvetOptional(Float.self, forKey: .roughness)
                    .map { velvetClamp($0, 0, 1) }
                metallic = c.velvetOptional(Float.self, forKey: .metallic)
                    .map { velvetClamp($0, 0, 1) }
                clearcoat = c.velvetOptional(Float.self, forKey: .clearcoat)
                    .map { velvetClamp($0, 0, 1) }
                clearcoatRoughness = c.velvetOptional(Float.self, forKey: .clearcoatRoughness)
                    .map { velvetClamp($0, 0, 1) }
                emissive = c.velvetOptional([Float].self, forKey: .emissive)
                    .map { velvetRGB($0, fallback: [0, 0, 0]) }
                emissiveIntensity = c.velvetOptional(Float.self, forKey: .emissiveIntensity)
                    .map { velvetClamp($0, 0, 64) }
                opacity = c.velvetOptional(Float.self, forKey: .opacity)
                    .map { velvetClamp($0, 0, 1) }
                texture = c.velvetOptional(String.self, forKey: .texture)
            }
            enum CodingKeys: String, CodingKey {
                case tint, roughness, metallic, clearcoat
                case clearcoatRoughness, emissive
                case emissiveIntensity, opacity, texture
            }
        }

        struct OutfitColourway: Decodable, Equatable, Identifiable {
            var id: String
            var label: String
            var rgb: [Float]
            var red: Float { rgb.count > 0 ? rgb[0] : 1 }
            var green: Float { rgb.count > 1 ? rgb[1] : 1 }
            var blue: Float { rgb.count > 2 ? rgb[2] : 1 }

            init(id: String, label: String, rgb: [Float]) {
                self.id = id
                self.label = label
                self.rgb = velvetRGB(rgb, fallback: [1, 1, 1])
            }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = c.velvetValue(String.self, forKey: .id, default: "")
                label = c.velvetValue(String.self, forKey: .label, default: id)
                let raw = c.velvetOptional([Float].self, forKey: .rgb)
                    ?? c.velvetOptional([Float].self, forKey: .color)
                    ?? c.velvetOptional([Float].self, forKey: .colour)
                    ?? [1, 1, 1]
                rgb = velvetRGB(raw, fallback: [1, 1, 1])
            }
            enum CodingKeys: String, CodingKey {
                case id, label, rgb, color, colour
            }
        }


        // MARK: Remote content definitions (schema 4)
        // Everything below is data, never code. A pack can
        // retune, retext, respawn and reprice the game and
        // drive the rule interpreter, but it cannot ship
        // Swift or shader code (App Store rule). New
        // systems need one build that reads new data.

        struct SpawnEntry: Decodable, Equatable {
            var id: String?
            var kind: String?
            var asset: String?
            var weight: Double?
            var count: Int?
            var speed: Double?
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = c.velvetOptional(String.self, forKey: .id)
                kind = c.velvetOptional(String.self, forKey: .kind) ?? id
                asset = c.velvetOptional(String.self, forKey: .asset)
                weight = c.velvetOptional(Double.self, forKey: .weight)
                count = c.velvetOptional(Int.self, forKey: .count)
                speed = c.velvetOptional(Double.self, forKey: .speed)
            }
            enum CodingKeys: String, CodingKey { case id, kind, asset, weight, count, speed }
        }

        struct QuestDef: Decodable, Equatable, Identifiable {
            var id: String = ""
            var title: String = ""
            var description: String = ""
            var rewardCoins: Int = 0
            var rewardGems: Int = 0
            var rewardXP: Int = 0
            var targetCount: Int = 1
            var venueID: String?
            var npcID: String?
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = c.velvetValue(String.self, forKey: .id, default: "")
                title = c.velvetValue(String.self, forKey: .title, default: id)
                description = c.velvetValue(String.self, forKey: .description, default: "")
                rewardCoins = c.velvetValue(Int.self, forKey: .rewardCoins, default: 0)
                rewardGems = c.velvetValue(Int.self, forKey: .rewardGems, default: 0)
                rewardXP = c.velvetValue(Int.self, forKey: .rewardXP, default: 0)
                targetCount = max(1, c.velvetValue(Int.self, forKey: .targetCount, default: 1))
                venueID = c.velvetOptional(String.self, forKey: .venueID)
                npcID = c.velvetOptional(String.self, forKey: .npcID)
            }
            enum CodingKeys: String, CodingKey {
                case id, title, description, rewardCoins, rewardGems
                case rewardXP, targetCount, venueID, npcID
            }
        }

        struct NPCDef: Decodable, Equatable {
            var name: String?
            var role: String?
            var venueID: String?
            var lines: [String] = []
            var friendshipGain: Double?
            var walkSpeed: Double?
            var spawnWeight: Double?
            var homePosition: [Float]?
            var facingYawDeg: Float?
            var bodyColor: [Float]?
            var skinColor: [Float]?
            var hairColor: [Float]?
            var dancesOnFloor: Bool?
            var carriesSign: Bool?
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                name = c.velvetOptional(String.self, forKey: .name)
                role = c.velvetOptional(String.self, forKey: .role)
                venueID = c.velvetOptional(String.self, forKey: .venueID)
                lines = c.velvetValue([String].self, forKey: .lines, default: [])
                friendshipGain = c.velvetOptional(Double.self, forKey: .friendshipGain)
                walkSpeed = c.velvetOptional(Double.self, forKey: .walkSpeed)
                spawnWeight = c.velvetOptional(Double.self, forKey: .spawnWeight)
                homePosition = c.velvetOptional([Float].self, forKey: .homePosition)
                facingYawDeg = c.velvetOptional(Float.self, forKey: .facingYawDeg)
                bodyColor = c.velvetOptional([Float].self, forKey: .bodyColor)
                skinColor = c.velvetOptional([Float].self, forKey: .skinColor)
                hairColor = c.velvetOptional([Float].self, forKey: .hairColor)
                dancesOnFloor = c.velvetOptional(Bool.self, forKey: .dancesOnFloor)
                carriesSign = c.velvetOptional(Bool.self, forKey: .carriesSign)
            }
            enum CodingKeys: String, CodingKey {
                case name, role, venueID, lines, friendshipGain, walkSpeed, spawnWeight
                case homePosition, facingYawDeg, bodyColor, skinColor
                case hairColor, dancesOnFloor, carriesSign
            }
        }

        struct JobDef: Decodable, Equatable, Identifiable {
            var id: String = ""
            var title: String = ""
            var pay: Int = 0
            var durationSeconds: Double = 60
            var venueID: String?
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = c.velvetValue(String.self, forKey: .id, default: "")
                title = c.velvetValue(String.self, forKey: .title, default: id)
                pay = c.velvetValue(Int.self, forKey: .pay, default: 0)
                durationSeconds = max(1, c.velvetValue(Double.self, forKey: .durationSeconds, default: 60))
                venueID = c.velvetOptional(String.self, forKey: .venueID)
            }
            enum CodingKeys: String, CodingKey { case id, title, pay, durationSeconds, venueID }
        }

        struct ShopItemDef: Decodable, Equatable, Identifiable {
            var id: String = ""
            var label: String = ""
            var price: Int = 0
            var gemsPrice: Int = 0
            var asset: String?
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = c.velvetValue(String.self, forKey: .id, default: "")
                label = c.velvetValue(String.self, forKey: .label, default: id)
                price = c.velvetValue(Int.self, forKey: .price, default: 0)
                gemsPrice = c.velvetValue(Int.self, forKey: .gemsPrice, default: 0)
                asset = c.velvetOptional(String.self, forKey: .asset)
            }
            enum CodingKeys: String, CodingKey { case id, label, price, gemsPrice, asset }
        }

        struct CarDef: Decodable, Equatable {
            var label: String?
            var price: Double?
            var topSpeed: Double?
            var acceleration: Double?
            var asset: String?
            var scale: Double?
            var groundOffset: Double?
            /// Vivid paint RGB for this kind, used when
            /// the authored paint is pale or grey.
            var paint: [Float]?
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                label = c.velvetOptional(String.self, forKey: .label)
                price = c.velvetOptional(Double.self, forKey: .price)
                topSpeed = c.velvetOptional(Double.self, forKey: .topSpeed)
                acceleration = c.velvetOptional(Double.self, forKey: .acceleration)
                asset = c.velvetOptional(String.self, forKey: .asset)
                scale = c.velvetOptional(Double.self, forKey: .scale)
                groundOffset = c.velvetOptional(Double.self, forKey: .groundOffset)
                paint = c.velvetOptional([Float].self, forKey: .paint)
            }
            enum CodingKeys: String, CodingKey {
                case label, price, topSpeed, acceleration, asset, scale, groundOffset, paint
            }
        }

        struct VenueDef: Decodable, Equatable {
            var label: String?
            var asset: String?
            var capacity: Int?
            var entryFee: Int?
            var openHour: Double?
            var closeHour: Double?
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                label = c.velvetOptional(String.self, forKey: .label)
                asset = c.velvetOptional(String.self, forKey: .asset)
                capacity = c.velvetOptional(Int.self, forKey: .capacity)
                entryFee = c.velvetOptional(Int.self, forKey: .entryFee)
                openHour = c.velvetOptional(Double.self, forKey: .openHour)
                closeHour = c.velvetOptional(Double.self, forKey: .closeHour)
            }
            enum CodingKeys: String, CodingKey {
                case label, asset, capacity, entryFee, openHour, closeHour
            }
        }

        struct DistrictDef: Decodable, Equatable {
            var label: String?
            var propDensity: Double?
            var lightScale: Double?
            var fogDensity: Double?
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                label = c.velvetOptional(String.self, forKey: .label)
                propDensity = c.velvetOptional(Double.self, forKey: .propDensity)
                lightScale = c.velvetOptional(Double.self, forKey: .lightScale)
                fogDensity = c.velvetOptional(Double.self, forKey: .fogDensity)
            }
            enum CodingKeys: String, CodingKey { case label, propDensity, lightScale, fogDensity }
        }

        struct OutfitDef: Decodable, Equatable {
            var label: String?
            var price: Int?
            var asset: String?
            var rgb: [Float]?
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                label = c.velvetOptional(String.self, forKey: .label)
                price = c.velvetOptional(Int.self, forKey: .price)
                asset = c.velvetOptional(String.self, forKey: .asset)
                rgb = c.velvetOptional([Float].self, forKey: .rgb)
            }
            enum CodingKeys: String, CodingKey { case label, price, asset, rgb }
        }

        struct RuleCondition: Decodable, Equatable {
            var key: String = ""
            var op: String = ">="
            var value: Double = 0
            var text: String?
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                key = c.velvetValue(String.self, forKey: .key, default: "")
                op = c.velvetValue(String.self, forKey: .op, default: ">=")
                value = c.velvetValue(Double.self, forKey: .value, default: 0)
                text = c.velvetOptional(String.self, forKey: .text)
            }
            enum CodingKeys: String, CodingKey { case key, op, value, text }
        }

        struct RuleAction: Decodable, Equatable {
            // type: coins, gems, xp, flag, text, quest,
            // spawn, sound, venue, weather, hour
            var type: String = ""
            var key: String = ""
            var value: Double = 0
            var text: String?
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                type = c.velvetValue(String.self, forKey: .type, default: "")
                key = c.velvetValue(String.self, forKey: .key, default: "")
                value = c.velvetValue(Double.self, forKey: .value, default: 0)
                text = c.velvetOptional(String.self, forKey: .text)
            }
            enum CodingKeys: String, CodingKey { case type, key, value, text }
        }

        struct Rule: Decodable, Equatable, Identifiable {
            var id: String = ""
            var trigger: String = "tick"
            var conditions: [RuleCondition] = []
            var actions: [RuleAction] = []
            var once: Bool = false
            var cooldownSeconds: Double = 0
            var enabled: Bool = true
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = c.velvetValue(String.self, forKey: .id, default: "")
                trigger = c.velvetValue(String.self, forKey: .trigger, default: "tick")
                conditions = c.velvetValue([RuleCondition].self, forKey: .conditions, default: [])
                actions = c.velvetValue([RuleAction].self, forKey: .actions, default: [])
                once = c.velvetValue(Bool.self, forKey: .once, default: false)
                cooldownSeconds = max(0, c.velvetValue(Double.self, forKey: .cooldownSeconds, default: 0))
                enabled = c.velvetValue(Bool.self, forKey: .enabled, default: true)
            }
            enum CodingKeys: String, CodingKey {
                case id, trigger, conditions, actions, once, cooldownSeconds, enabled
            }
        }


        // MARK: Scene DSL (schema 5)
        // Generic server scene editing. This is the last
        // build contract: after this interpreter ships, a
        // pack changes the city itself, not only tuning.
        // Ops spawn, remove, move, scale, rotate, hide,
        // recolour and relight anything, add or remove
        // colliders, and set any config key. Data only,
        // never executable code.

        struct SceneCollider: Decodable, Equatable {
            var type: String = "circle"
            var radius: Float?
            var width: Float?
            var depth: Float?
            var offset: [Float]?
            var enabled: Bool = true
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                type = c.velvetValue(String.self, forKey: .type, default: "circle")
                radius = c.velvetOptional(Float.self, forKey: .radius)
                width = c.velvetOptional(Float.self, forKey: .width)
                depth = c.velvetOptional(Float.self, forKey: .depth)
                offset = c.velvetOptional([Float].self, forKey: .offset)
                enabled = c.velvetValue(Bool.self, forKey: .enabled, default: true)
            }
            enum CodingKeys: String, CodingKey {
                case type, radius, width, depth, offset, enabled
            }
        }

        struct SceneLight: Decodable, Equatable {
            var type: String = "point"
            var color: [Float]?
            var colour: [Float]?
            var intensity: Float?
            var radius: Float?
            var innerAngle: Float?
            var outerAngle: Float?
            var enabled: Bool = true
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                type = c.velvetValue(String.self, forKey: .type, default: "point")
                color = c.velvetOptional([Float].self, forKey: .color)
                colour = c.velvetOptional([Float].self, forKey: .colour)
                intensity = c.velvetOptional(Float.self, forKey: .intensity)
                radius = c.velvetOptional(Float.self, forKey: .radius)
                innerAngle = c.velvetOptional(Float.self, forKey: .innerAngle)
                outerAngle = c.velvetOptional(Float.self, forKey: .outerAngle)
                enabled = c.velvetValue(Bool.self, forKey: .enabled, default: true)
            }
            enum CodingKeys: String, CodingKey {
                case type, color, colour, intensity, radius
                case innerAngle, outerAngle, enabled
            }
            var rgb: [Float]? { color ?? colour }
        }

        struct SceneAnimation: Decodable, Equatable {
            var type: String = "spin"
            var axis: [Float]?
            var speed: Float?
            var amplitude: Float?
            var phase: Float?
            var target: [Float]?
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                type = c.velvetValue(String.self, forKey: .type, default: "spin")
                axis = c.velvetOptional([Float].self, forKey: .axis)
                speed = c.velvetOptional(Float.self, forKey: .speed)
                amplitude = c.velvetOptional(Float.self, forKey: .amplitude)
                phase = c.velvetOptional(Float.self, forKey: .phase)
                target = c.velvetOptional([Float].self, forKey: .target)
            }
            enum CodingKeys: String, CodingKey {
                case type, axis, speed, amplitude, phase, target
            }
        }

        /// One scene operation. Every field optional so a
        /// pack states only what changes. op vocabulary:
        /// spawn, remove, hide, show, transform, move,
        /// scale, rotate, material, light, colliderAdd,
        /// colliderRemove, setNumber, setFlag, setText,
        /// ui, camera, traffic, npc, venue, weather,
        /// hour, sound, toast, quest, coins, gems, xp.
        /// target matches an entity name exactly, or with
        /// match=contains/prefix/suffix. venue absent or
        /// "all" applies in every venue; otherwise the op
        /// applies only in that venue raw value.
        struct SceneOp: Decodable, Equatable, Identifiable {
            var id: String = ""
            var op: String = "spawn"
            var target: String?
            var match: String?
            var venue: String?
            var asset: String?
            var shape: String?
            var text: String?
            var position: [Float]?
            var offset: [Float]?
            var rotationDeg: [Float]?
            var yawDeg: Float?
            var scale: Float?
            var scaleXYZ: [Float]?
            var size: [Float]?
            var radius: Float?
            var height: Float?
            var color: [Float]?
            var colour: [Float]?
            var emissive: [Float]?
            var emissiveIntensity: Float?
            var opacity: Float?
            var roughness: Float?
            var metallic: Float?
            var clearcoat: Float?
            var clearcoatRoughness: Float?
            var texture: String?
            var normalTexture: String?
            var materialName: String?
            var unlit: Bool?
            var visible: Bool?
            var enabled: Bool = true
            var count: Int?
            var layout: String?
            var spacing: Float?
            var spacingZ: Float?
            var columns: Int?
            var areaRadius: Float?
            var jitter: Float?
            var seed: Int?
            var key: String?
            var value: Double?
            var flagValue: Bool?
            var collider: SceneCollider?
            var light: SceneLight?
            var animation: SceneAnimation?
            var children: [SceneOp] = []
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = c.velvetValue(String.self, forKey: .id, default: "")
                op = c.velvetValue(String.self, forKey: .op, default: "spawn")
                target = c.velvetOptional(String.self, forKey: .target)
                match = c.velvetOptional(String.self, forKey: .match)
                venue = c.velvetOptional(String.self, forKey: .venue)
                asset = c.velvetOptional(String.self, forKey: .asset)
                shape = c.velvetOptional(String.self, forKey: .shape)
                text = c.velvetOptional(String.self, forKey: .text)
                position = c.velvetOptional([Float].self, forKey: .position)
                offset = c.velvetOptional([Float].self, forKey: .offset)
                rotationDeg = c.velvetOptional([Float].self, forKey: .rotationDeg)
                yawDeg = c.velvetOptional(Float.self, forKey: .yawDeg)
                scale = c.velvetOptional(Float.self, forKey: .scale)
                scaleXYZ = c.velvetOptional([Float].self, forKey: .scaleXYZ)
                size = c.velvetOptional([Float].self, forKey: .size)
                radius = c.velvetOptional(Float.self, forKey: .radius)
                height = c.velvetOptional(Float.self, forKey: .height)
                color = c.velvetOptional([Float].self, forKey: .color)
                colour = c.velvetOptional([Float].self, forKey: .colour)
                emissive = c.velvetOptional([Float].self, forKey: .emissive)
                emissiveIntensity = c.velvetOptional(Float.self, forKey: .emissiveIntensity)
                opacity = c.velvetOptional(Float.self, forKey: .opacity)
                roughness = c.velvetOptional(Float.self, forKey: .roughness)
                metallic = c.velvetOptional(Float.self, forKey: .metallic)
                clearcoat = c.velvetOptional(Float.self, forKey: .clearcoat)
                clearcoatRoughness = c.velvetOptional(Float.self, forKey: .clearcoatRoughness)
                texture = c.velvetOptional(String.self, forKey: .texture)
                normalTexture = c.velvetOptional(String.self, forKey: .normalTexture)
                materialName = c.velvetOptional(String.self, forKey: .materialName)
                unlit = c.velvetOptional(Bool.self, forKey: .unlit)
                visible = c.velvetOptional(Bool.self, forKey: .visible)
                enabled = c.velvetValue(Bool.self, forKey: .enabled, default: true)
                count = c.velvetOptional(Int.self, forKey: .count)
                layout = c.velvetOptional(String.self, forKey: .layout)
                spacing = c.velvetOptional(Float.self, forKey: .spacing)
                spacingZ = c.velvetOptional(Float.self, forKey: .spacingZ)
                columns = c.velvetOptional(Int.self, forKey: .columns)
                areaRadius = c.velvetOptional(Float.self, forKey: .areaRadius)
                jitter = c.velvetOptional(Float.self, forKey: .jitter)
                seed = c.velvetOptional(Int.self, forKey: .seed)
                key = c.velvetOptional(String.self, forKey: .key)
                value = c.velvetOptional(Double.self, forKey: .value)
                flagValue = c.velvetOptional(Bool.self, forKey: .flagValue)
                collider = c.velvetOptional(SceneCollider.self, forKey: .collider)
                light = c.velvetOptional(SceneLight.self, forKey: .light)
                animation = c.velvetOptional(SceneAnimation.self, forKey: .animation)
                children = c.velvetValue([SceneOp].self, forKey: .children, default: [])
            }
            enum CodingKeys: String, CodingKey {
                case id, op, target, match, venue, asset, shape, text
                case position, offset, rotationDeg, yawDeg, scale
                case scaleXYZ, size, radius, height, color, colour
                case emissive, emissiveIntensity, opacity, roughness
                case metallic, clearcoat, clearcoatRoughness, texture
                case normalTexture, materialName, unlit, visible, enabled
                case count, layout, spacing, spacingZ, columns
                case areaRadius, jitter, seed, key, value, flagValue
                case collider, light, animation, children
            }
            var rgb: [Float]? { color ?? colour }
        }

        struct SceneSection: Decodable, Equatable {
            var dslVersion: Int = 1
            var enabled: Bool = true
            var id: String?
            var ops: [SceneOp] = []
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                dslVersion = c.velvetValue(Int.self, forKey: .dslVersion, default: 1)
                enabled = c.velvetValue(Bool.self, forKey: .enabled, default: true)
                id = c.velvetOptional(String.self, forKey: .id)
                ops = c.velvetValue([SceneOp].self, forKey: .ops, default: [])
                if ops.isEmpty {
                    ops = c.velvetValue([SceneOp].self, forKey: .nodes, default: [])
                }
            }
            enum CodingKeys: String, CodingKey {
                case dslVersion, enabled, id, ops, nodes
            }
        }

        /// Generic HUD element override by element id,
        /// e.g. "hud.dock.map", "hud.quest", "controls.sit".
        struct UIOverride: Decodable, Equatable {
            var visible: Bool?
            var text: String?
            var icon: String?
            var color: [Float]?
            var colour: [Float]?
            var opacity: Double?
            var scale: Double?
            var offsetX: Double?
            var offsetY: Double?
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                visible = c.velvetOptional(Bool.self, forKey: .visible)
                text = c.velvetOptional(String.self, forKey: .text)
                icon = c.velvetOptional(String.self, forKey: .icon)
                color = c.velvetOptional([Float].self, forKey: .color)
                colour = c.velvetOptional([Float].self, forKey: .colour)
                opacity = c.velvetOptional(Double.self, forKey: .opacity)
                scale = c.velvetOptional(Double.self, forKey: .scale)
                offsetX = c.velvetOptional(Double.self, forKey: .offsetX)
                offsetY = c.velvetOptional(Double.self, forKey: .offsetY)
            }
            enum CodingKeys: String, CodingKey {
                case visible, text, icon, color, colour
                case opacity, scale, offsetX, offsetY
            }
            var rgb: [Float]? { color ?? colour }
        }


        /// Server venue layout override: spawn, doors,
        /// seats, walk areas and colliders for a venue,
        /// so venue structure changes ship in a pack.
        struct VenueDoorDef: Decodable, Equatable {
            var id: String = ""
            var position: [Float] = []
            var destination: String = "street"
            var spawn: [Float] = []
            var spawnYawDeg: Float?
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = c.velvetValue(String.self, forKey: .id, default: "")
                position = c.velvetValue([Float].self, forKey: .position, default: [])
                destination = c.velvetValue(String.self, forKey: .destination, default: "street")
                spawn = c.velvetValue([Float].self, forKey: .spawn, default: [])
                spawnYawDeg = c.velvetOptional(Float.self, forKey: .spawnYawDeg)
            }
            enum CodingKeys: String, CodingKey {
                case id, position, destination, spawn, spawnYawDeg
            }
        }
        struct VenueSeatDef: Decodable, Equatable {
            var position: [Float] = []
            var yawDeg: Float?
            var seatHeight: Float?
            var floorHeight: Float?
            var label: String?
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                position = c.velvetValue([Float].self, forKey: .position, default: [])
                yawDeg = c.velvetOptional(Float.self, forKey: .yawDeg)
                seatHeight = c.velvetOptional(Float.self, forKey: .seatHeight)
                floorHeight = c.velvetOptional(Float.self, forKey: .floorHeight)
                label = c.velvetOptional(String.self, forKey: .label)
            }
            enum CodingKeys: String, CodingKey {
                case position, yawDeg, seatHeight, floorHeight, label
            }
        }
        struct VenueColliderDef: Decodable, Equatable {
            var type: String = "circle"
            var position: [Float] = []
            var radius: Float?
            var width: Float?
            var depth: Float?
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                type = c.velvetValue(String.self, forKey: .type, default: "circle")
                position = c.velvetValue([Float].self, forKey: .position, default: [])
                radius = c.velvetOptional(Float.self, forKey: .radius)
                width = c.velvetOptional(Float.self, forKey: .width)
                depth = c.velvetOptional(Float.self, forKey: .depth)
            }
            enum CodingKeys: String, CodingKey {
                case type, position, radius, width, depth
            }
        }
        struct VenueLayoutOverride: Decodable, Equatable {
            var spawn: [Float]?
            var spawnYawDeg: Float?
            var cameraDistance: Float?
            var width: Float?
            var depth: Float?
            var wallHeight: Float?
            var doors: [VenueDoorDef]?
            var removeDoorIDs: [String] = []
            var seats: [VenueSeatDef]?
            var colliders: [VenueColliderDef]?
            var extraColliders: [VenueColliderDef] = []
            var walkAreas: [[Float]]?
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                spawn = c.velvetOptional([Float].self, forKey: .spawn)
                spawnYawDeg = c.velvetOptional(Float.self, forKey: .spawnYawDeg)
                cameraDistance = c.velvetOptional(Float.self, forKey: .cameraDistance)
                width = c.velvetOptional(Float.self, forKey: .width)
                depth = c.velvetOptional(Float.self, forKey: .depth)
                wallHeight = c.velvetOptional(Float.self, forKey: .wallHeight)
                doors = c.velvetOptional([VenueDoorDef].self, forKey: .doors)
                removeDoorIDs = c.velvetValue([String].self, forKey: .removeDoorIDs, default: [])
                seats = c.velvetOptional([VenueSeatDef].self, forKey: .seats)
                colliders = c.velvetOptional([VenueColliderDef].self, forKey: .colliders)
                extraColliders = c.velvetValue([VenueColliderDef].self, forKey: .extraColliders, default: [])
                walkAreas = c.velvetOptional([[Float]].self, forKey: .walkAreas)
            }
            enum CodingKeys: String, CodingKey {
                case spawn, spawnYawDeg, cameraDistance, width
                case depth, wallHeight, doors, removeDoorIDs
                case seats, colliders, extraColliders, walkAreas
            }
        }

        /// Server-driven full-screen map data. Places,
        /// district labels, road segments and bounds live
        /// in the pack so they can change without a build;
        /// empty fields fall back to the bundled manifest.
        /// Coordinates are world xz metres, north is -z.
        struct MapPlaceDef: Decodable, Equatable {
            var id: String = ""
            var name: String = ""
            /// Marker point [x, z] (door or building centre).
            var pin: [Float] = []
            /// Route end point [x, z] (door or counter).
            var target: [Float] = []
            /// Pin colour [r, g, b] in 0...1.
            var color: [Float] = []
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                id = c.velvetValue(String.self, forKey: .id, default: "")
                name = c.velvetValue(String.self, forKey: .name, default: "")
                pin = c.velvetValue([Float].self, forKey: .pin, default: [])
                target = c.velvetValue([Float].self, forKey: .target, default: [])
                color = c.velvetValue([Float].self, forKey: .color, default: [])
            }
            enum CodingKeys: String, CodingKey {
                case id, name, pin, target, color
            }
        }

        struct MapLabelDef: Decodable, Equatable {
            var name: String = ""
            /// Anchor point [x, z].
            var at: [Float] = []
            /// Major labels show at full-city zoom.
            var major: Bool = false
            /// "district" or "water".
            var style: String = "district"
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                name = c.velvetValue(String.self, forKey: .name, default: "")
                at = c.velvetValue([Float].self, forKey: .at, default: [])
                major = c.velvetValue(Bool.self, forKey: .major, default: false)
                style = c.velvetValue(String.self, forKey: .style, default: "district")
            }
            enum CodingKeys: String, CodingKey {
                case name, at, major, style
            }
        }

        struct MapRoadSegmentDef: Decodable, Equatable {
            var name: String = ""
            /// "eastWest", "northSouth" or "polyline".
            var kind: String = "polyline"
            var halfWidth: Float = 6
            /// Centreline points [[x, z], ...].
            var points: [[Float]] = []
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                name = c.velvetValue(String.self, forKey: .name, default: "")
                kind = c.velvetValue(String.self, forKey: .kind, default: "polyline")
                halfWidth = c.velvetValue(Float.self, forKey: .halfWidth, default: 6)
                points = c.velvetValue([[Float]].self, forKey: .points, default: [])
            }
            enum CodingKeys: String, CodingKey {
                case name, kind, halfWidth, points
            }
        }

        struct MapData: Decodable, Equatable {
            /// [minX, maxX, minZ, maxZ]. Empty = bundled.
            var bounds: [Float] = []
            var places: [MapPlaceDef] = []
            var districtLabels: [MapLabelDef] = []
            var roadSegments: [MapRoadSegmentDef] = []
            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                bounds = c.velvetValue([Float].self, forKey: .bounds, default: [])
                places = c.velvetValue([MapPlaceDef].self, forKey: .places, default: [])
                    .filter { !$0.id.isEmpty && $0.pin.count >= 2 }
                districtLabels = c.velvetValue([MapLabelDef].self, forKey: .districtLabels, default: [])
                    .filter { !$0.name.isEmpty && $0.at.count >= 2 }
                roadSegments = c.velvetValue([MapRoadSegmentDef].self, forKey: .roadSegments, default: [])
                    .filter { $0.points.count >= 2 }
            }
            enum CodingKeys: String, CodingKey {
                case bounds, places, districtLabels, roadSegments
            }
        }

        struct Catalog: Decodable, Equatable {
            var additions: [String] = []
            var buildings: [String] = []
            var interiors: [String] = []
            var outfits: [String] = []
            var props: [String] = []
            var cars: [String] = []
            var districts: [String] = []

            var allAdditions: [String] {
                additions + buildings + interiors + outfits
                    + props + cars + districts
            }

            init() {}
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                additions = c.velvetValue([String].self, forKey: .additions, default: [])
                buildings = c.velvetValue([String].self, forKey: .buildings, default: [])
                interiors = c.velvetValue([String].self, forKey: .interiors, default: [])
                outfits = c.velvetValue([String].self, forKey: .outfits, default: [])
                props = c.velvetValue([String].self, forKey: .props, default: [])
                cars = c.velvetValue([String].self, forKey: .cars, default: [])
                districts = c.velvetValue([String].self, forKey: .districts, default: [])
            }
            enum CodingKeys: String, CodingKey {
                case additions, buildings, interiors, outfits
                case props, cars, districts
            }
        }

        /// Pack id from the highest active pack.json.
        var id: String?
        var name: String?
        /// Highest active pack version. 0 = defaults only.
        var version: Int = 0
        /// pack.json schema. Supported up to
        /// VelvetPackStore.supportedSchema.
        var schema: Int = VelvetPackStore.supportedSchema
        /// Minimum CFBundleVersion this pack needs.
        var minBuild: Int = 0
        var sky: Sky = Sky()
        var car: Car = Car()
        var interior: Interior = Interior()
        var outfit: Outfit = Outfit()
        var district: District = District()
        var water: Water = Water()
        var materials: [String: MaterialOverride] = [:]
        var outfitColourways: [OutfitColourway] = []
        var interiorAssets: [String: String] = [:]
        var districtAssets: [String: [String]] = [:]
        var outfitAssets: [String: String] = [:]
        var assetGroundOffsets: [String: Float] = [:]
        var assetScales: [String: Float] = [:]
        var catalogAdditions: [String] = []
        var catalog: Catalog = Catalog()
        // Schema 4 generic remote config. Keys are dotted
        // paths, e.g. "player.walkSpeed", "traffic.maxCars".
        var flags: [String: Bool] = [:]
        var numbers: [String: Double] = [:]
        var strings: [String: String] = [:]
        var texts: [String: String] = [:]
        var localeTexts: [String: [String: String]] = [:]
        var lists: [String: [String]] = [:]
        var prices: [String: Int] = [:]
        var rewards: [String: Int] = [:]
        var spawnTables: [String: [SpawnEntry]] = [:]
        var quests: [QuestDef] = []
        var npcOverrides: [String: NPCDef] = [:]
        var jobs: [JobDef] = []
        var shopItems: [ShopItemDef] = []
        var carDefs: [String: CarDef] = [:]
        var venueDefs: [String: VenueDef] = [:]
        var districtDefs: [String: DistrictDef] = [:]
        var outfitDefs: [String: OutfitDef] = [:]
        var uiColors: [String: [Float]] = [:]
        var dialogue: [String: [String]] = [:]
        var animations: [String: String] = [:]
        var sounds: [String: String] = [:]
        var rules: [Rule] = []
        var scene: SceneSection = SceneSection()
        var sceneOps: [SceneOp] = []
        var uiOverrides: [String: UIOverride] = [:]
        var venueLayoutOverrides: [String: VenueLayoutOverride] = [:]
        var mapData: MapData = MapData()
        /// All scene ops, section first then top level.
        var allSceneOps: [SceneOp] {
            (scene.enabled ? scene.ops : []) + sceneOps
        }

        var allCatalogAdditions: [String] {
            catalogAdditions + catalog.allAdditions
        }

        /// Flat district asset names across every pool.
        var districtAssetNames: [String] {
            Array(Set(districtAssets.values.flatMap { $0 })).sorted()
        }

        init() {}
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = c.velvetOptional(String.self, forKey: .id)
            name = c.velvetOptional(String.self, forKey: .name)
            version = max(0, c.velvetValue(Int.self, forKey: .version, default: 0))
            schema = c.velvetValue(Int.self, forKey: .schema, default: VelvetPackStore.supportedSchema)
            minBuild = max(0, c.velvetValue(Int.self, forKey: .minBuild, default: 0))
            sky = c.velvetValue(Sky.self, forKey: .sky, default: Sky())
            car = c.velvetValue(Car.self, forKey: .car, default: Car())
            interior = c.velvetValue(Interior.self, forKey: .interior, default: Interior())
            outfit = c.velvetValue(Outfit.self, forKey: .outfit, default: Outfit())
            district = c.velvetValue(District.self, forKey: .district, default: District())
            water = c.velvetValue(Water.self, forKey: .water, default: Water())
            materials = c.velvetValue([String: MaterialOverride].self, forKey: .materials, default: [:])
            outfitColourways = c.velvetValue([OutfitColourway].self, forKey: .outfitColourways, default: [])
                .filter { !$0.id.isEmpty }
            interiorAssets = c.velvetValue([String: String].self, forKey: .interiorAssets, default: [:])
            if let pools = c.velvetOptional([String: [String]].self, forKey: .districtAssets) {
                districtAssets = pools
            } else if let flat = c.velvetOptional([String].self, forKey: .districtAssets),
                      !flat.isEmpty {
                districtAssets = ["all": flat]
            } else {
                districtAssets = [:]
            }
            outfitAssets = c.velvetValue([String: String].self, forKey: .outfitAssets, default: [:])
            assetGroundOffsets = c.velvetValue([String: Float].self, forKey: .assetGroundOffsets, default: [:])
                .filter { $0.value.isFinite }
            assetScales = c.velvetValue([String: Float].self, forKey: .assetScales, default: [:])
                .filter { $0.value.isFinite && $0.value > 0 }
            catalogAdditions = c.velvetValue([String].self, forKey: .catalogAdditions, default: [])
            catalog = c.velvetValue(Catalog.self, forKey: .catalog, default: Catalog())
            flags = c.velvetValue([String: Bool].self, forKey: .flags, default: [:])
            let featureFlags = c.velvetValue([String: Bool].self, forKey: .featureFlags, default: [:])
            for (k, v) in featureFlags where flags[k] == nil { flags[k] = v }
            numbers = c.velvetValue([String: Double].self, forKey: .numbers, default: [:])
                .filter { $0.value.isFinite }
            strings = c.velvetValue([String: String].self, forKey: .strings, default: [:])
            texts = c.velvetValue([String: String].self, forKey: .texts, default: [:])
            localeTexts = c.velvetValue([String: [String: String]].self, forKey: .localeTexts, default: [:])
            lists = c.velvetValue([String: [String]].self, forKey: .lists, default: [:])
            prices = c.velvetValue([String: Int].self, forKey: .prices, default: [:])
            rewards = c.velvetValue([String: Int].self, forKey: .rewards, default: [:])
            spawnTables = c.velvetValue([String: [SpawnEntry]].self, forKey: .spawnTables, default: [:])
            quests = c.velvetValue([QuestDef].self, forKey: .quests, default: [])
                .filter { !$0.id.isEmpty }
            npcOverrides = c.velvetValue([String: NPCDef].self, forKey: .npcOverrides, default: [:])
            jobs = c.velvetValue([JobDef].self, forKey: .jobs, default: [])
                .filter { !$0.id.isEmpty }
            shopItems = c.velvetValue([ShopItemDef].self, forKey: .shopItems, default: [])
                .filter { !$0.id.isEmpty }
            carDefs = c.velvetValue([String: CarDef].self, forKey: .carDefs, default: [:])
            venueDefs = c.velvetValue([String: VenueDef].self, forKey: .venueDefs, default: [:])
            districtDefs = c.velvetValue([String: DistrictDef].self, forKey: .districtDefs, default: [:])
            outfitDefs = c.velvetValue([String: OutfitDef].self, forKey: .outfitDefs, default: [:])
            uiColors = c.velvetValue([String: [Float]].self, forKey: .uiColors, default: [:])
            dialogue = c.velvetValue([String: [String]].self, forKey: .dialogue, default: [:])
            animations = c.velvetValue([String: String].self, forKey: .animations, default: [:])
            sounds = c.velvetValue([String: String].self, forKey: .sounds, default: [:])
            rules = c.velvetValue([Rule].self, forKey: .rules, default: [])
                .filter { !$0.id.isEmpty && !$0.actions.isEmpty }
            scene = c.velvetValue(SceneSection.self, forKey: .scene, default: SceneSection())
            sceneOps = c.velvetValue([SceneOp].self, forKey: .sceneOps, default: [])
            uiOverrides = c.velvetValue([String: UIOverride].self, forKey: .uiOverrides, default: [:])
            venueLayoutOverrides = c.velvetValue([String: VenueLayoutOverride].self, forKey: .venueLayoutOverrides, default: [:])
            mapData = c.velvetValue(MapData.self, forKey: .mapData, default: MapData())
        }
        enum CodingKeys: String, CodingKey {
            case id, name, version, schema, minBuild
            case sky, car, interior, outfit, district, water
            case materials, outfitColourways, interiorAssets
            case districtAssets, outfitAssets
            case assetGroundOffsets, assetScales
            case catalogAdditions, catalog
            case flags, featureFlags, numbers, strings, texts
            case localeTexts, lists, prices, rewards
            case spawnTables, quests, npcOverrides, jobs
            case shopItems, carDefs, venueDefs, districtDefs
            case outfitDefs, uiColors, dialogue, animations
            case sounds, rules, scene, sceneOps, uiOverrides
            case venueLayoutOverrides, mapData
        }
    }

    // MARK: - Pack metadata

    /// One entry of the persisted active list, as sent
    /// by the manifest. Also the etag/size/sha256 cache
    /// record the downloader compares against.
    struct PackRecord: Codable, Equatable, Identifiable {
        var id: String
        var key: String
        var version: Int = 0
        var schema: Int = VelvetPackStore.supportedSchema
        var minBuild: Int = 0
        var size: Int64 = 0
        var etag: String?
        var sha256: String?

        init(id: String, key: String, version: Int = 0,
             schema: Int = VelvetPackStore.supportedSchema,
             minBuild: Int = 0, size: Int64 = 0,
             etag: String? = nil, sha256: String? = nil) {
            self.id = id
            self.key = key
            self.version = version
            self.schema = schema
            self.minBuild = minBuild
            self.size = size
            self.etag = etag
            self.sha256 = sha256?.lowercased()
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            key = c.velvetValue(String.self, forKey: .key, default: "")
            id = c.velvetValue(String.self, forKey: .id,
                               default: VelvetPackStore.packID(forKey: key))
            version = max(0, c.velvetValue(Int.self, forKey: .version, default: 0))
            schema = c.velvetValue(Int.self, forKey: .schema, default: VelvetPackStore.supportedSchema)
            minBuild = max(0, c.velvetValue(Int.self, forKey: .minBuild, default: 0))
            size = max(0, c.velvetValue(Int64.self, forKey: .size, default: 0))
            etag = c.velvetOptional(String.self, forKey: .etag)
            sha256 = c.velvetOptional(String.self, forKey: .sha256)?.lowercased()
        }

        enum CodingKeys: String, CodingKey {
            case id, key, version, schema, minBuild, size, etag, sha256
        }

        /// Every name this record can be matched by.
        var aliases: Set<String> {
            var names: Set<String> = [id]
            if !key.isEmpty {
                names.insert(VelvetPackStore.packID(forKey: key))
                names.insert((key as NSString).lastPathComponent)
            }
            return names
        }
    }

    /// An extracted pack on disk.
    struct PackInfo: Equatable, Identifiable {
        var id: String
        var aliases: Set<String>
        var version: Int
        var schema: Int
        var minBuild: Int
        var directory: URL
        var zipURL: URL?
        var isActive: Bool
        var isCompatible: Bool
        var fileCount: Int
        var totalBytes: Int64
        var modifiedAt: Date
    }

    enum PackError: Error, LocalizedError {
        case invalidZip(String)
        case unsafePath(String)
        case unsupported(String)
        case incompatible(String)
        case hashMismatch(String)
        case io(String)

        var errorDescription: String? {
            switch self {
            case .invalidZip(let m): return "Invalid pack zip: \(m)"
            case .unsafePath(let m): return "Unsafe pack path: \(m)"
            case .unsupported(let m): return "Unsupported pack: \(m)"
            case .incompatible(let m): return "Incompatible pack: \(m)"
            case .hashMismatch(let m): return "Pack hash mismatch: \(m)"
            case .io(let m): return "Pack file error: \(m)"
            }
        }
    }

    // MARK: - State

    private nonisolated static let configLock = NSLock()
    private nonisolated(unsafe) static var configStorage = Config()
    /// Merged pack config. Lock-guarded so nonisolated
    /// systems (collision, clock, car kinds) and per-frame
    /// paths can read tuning without hopping actors.
    nonisolated static var config: Config {
        get {
            configLock.lock()
            defer { configLock.unlock() }
            return configStorage
        }
        set {
            configLock.lock()
            defer { configLock.unlock() }
            configStorage = newValue
        }
    }

    /// Normalised ban check for a car kind or asset name.
    /// Accepts "coupe-classic", "traffic-coupe-classic"
    /// and "traffic-coupe-classic.usdz" alike.
    nonisolated static func isBannedCar(_ name: String) -> Bool {
        func norm(_ value: String) -> String {
            var v = value.lowercased()
            if v.hasSuffix(".usdz") { v = String(v.dropLast(5)) }
            if v.hasPrefix("traffic-") { v = String(v.dropFirst(8)) }
            return v
        }
        let target = norm(name)
        let banned = config.car.bannedKinds + config.car.bannedAssets
        return banned.contains { norm($0) == target }
    }

    // MARK: - Remote config accessors (schema 4)
    // Every system reads tuning through these so a pack
    // can change it live. Defaults are the bundled values.

    // Runtime overrides written by scene ops and rules.
    // They sit above pack values so a server op can set
    // any camera, traffic, NPC, HUD or gameplay key live
    // without restating the whole pack. Cleared when a
    // new pack applies, then that pack's ops rewrite them.
    private nonisolated(unsafe) static var runtimeNumbers: [String: Double] = [:]
    private nonisolated(unsafe) static var runtimeFlags: [String: Bool] = [:]
    private nonisolated(unsafe) static var runtimeTexts: [String: String] = [:]

    nonisolated static func setRuntimeNumber(_ key: String, _ value: Double?) {
        configLock.lock(); defer { configLock.unlock() }
        runtimeNumbers[key] = value.flatMap { $0.isFinite ? $0 : nil }
    }
    nonisolated static func setRuntimeFlag(_ key: String, _ value: Bool?) {
        configLock.lock(); defer { configLock.unlock() }
        runtimeFlags[key] = value
    }
    nonisolated static func setRuntimeText(_ key: String, _ value: String?) {
        configLock.lock(); defer { configLock.unlock() }
        runtimeTexts[key] = value
    }
    nonisolated static func clearRuntimeOverrides() {
        configLock.lock(); defer { configLock.unlock() }
        runtimeNumbers.removeAll()
        runtimeFlags.removeAll()
        runtimeTexts.removeAll()
    }

    /// True when the active remote pack explicitly targets the
    /// extended 3.6 km x 2.6 km Miami v2 world (`world.miamiV2: true`).
    /// Pre-v2 packs (v68-v70) keep their interiors, audio, UI, economy,
    /// and vehicle assets active, while their old 535 m diorama spatial
    /// bounds and city-suppression flags are quarantined.
    nonisolated static var isMiamiV2Pack: Bool {
        configLock.lock()
        let runtime = runtimeFlags["world.miamiV2"]
        configLock.unlock()
        return runtime ?? config.flags["world.miamiV2"] ?? false
    }

    private nonisolated static let legacyDioramaBlockedFlags: Set<String> = [
        "stream.skylineEnabled",
        "miami.enabled",
        "miami.beachPropsEnabled",
        "miami.skylineEnabled",
        "miami.palmUplightsEnabled",
        "miami.propsEnabled",
        "strip.dressingEnabled",
        "strip.signalsEnabled",
        "venue.furnitureEnabled",
        "venue.muralsEnabled",
        "venue.signpostsEnabled",
    ]

    private nonisolated static let legacyDioramaBlockedNumbers: Set<String> = [
        "traffic.minX", "traffic.maxX", "traffic.minZ", "traffic.maxZ",
        "traffic.northboundLaneX", "traffic.southboundLaneX",
        "traffic.stadiumNorthLaneX", "traffic.stadiumSouthLaneX",
        "car.deliveryBayX", "car.deliveryBayZ", "car.displayBayZ",
        "stream.groundWidth", "stream.groundDepth",
        "stream.seaWidth", "stream.seaDepth",
        "stream.hazeRadius", "stream.radius", "stream.shellRadius",
        "stream.skylinePoolSize",
        "venue.groundTileSize", "venue.roadSegmentLength",
        "venue.sidewalkTileSize",
        "ferris.x", "ferris.z", "ferris.yaw",
        "camera.far",
    ]

    /// Legacy v68 set catalog.*Prefix to "v16-none-" / "v52-none-" to
    /// hide bundled 3D USDZ buildings behind its 5,595 old diorama ops.
    private nonisolated static let legacyDioramaBlockedTexts: Set<String> = [
        "catalog.buildingPrefix",
        "catalog.skyscrapersPrefix",
        "catalog.shopsPrefix",
        "catalog.landmarksPrefix",
        "catalog.villasPrefix",
        "catalog.trafficCarsPrefix",
        "catalog.airportsPrefix",
        "catalog.campusesPrefix",
        "catalog.harborsPrefix",
        "catalog.transitsPrefix",
    ]

    /// Legacy v68 blacklisted 454 bundled USDZ buildings/landmarks in
    /// catalog.excludedAssets and set catalog.miami* to ["v16-none"].
    private nonisolated static let legacyDioramaBlockedLists: Set<String> = [
        "catalog.excludedAssets",
        "catalog.miamiArtDeco",
        "catalog.miamiSkyscrapers",
        "catalog.miamiVillas",
        "strip.crosswalkXs",
        "car.displayBayXs",
    ]

    nonisolated static func flag(_ key: String, _ def: Bool) -> Bool {
        if key != "world.miamiV2",
           !isMiamiV2Pack,
           legacyDioramaBlockedFlags.contains(key) {
            return def
        }
        configLock.lock()
        let runtime = runtimeFlags[key]
        configLock.unlock()
        return runtime ?? config.flags[key] ?? def
    }

    nonisolated static func number(_ key: String, _ def: Double) -> Double {
        if !isMiamiV2Pack,
           legacyDioramaBlockedNumbers.contains(key) {
            return def
        }
        configLock.lock()
        let runtime = runtimeNumbers[key]
        configLock.unlock()
        if let runtime, runtime.isFinite { return runtime }
        guard let value = config.numbers[key], value.isFinite else { return def }
        return value
    }

    nonisolated static func text(_ key: String, _ def: String) -> String {
        if !isMiamiV2Pack,
           legacyDioramaBlockedTexts.contains(key) {
            return def
        }
        configLock.lock()
        let runtime = runtimeTexts[key]
        configLock.unlock()
        if let runtime { return runtime }
        let language = Locale.current.language.languageCode?.identifier ?? "en"
        if let value = config.localeTexts[language]?[key] { return value }
        if let value = config.texts[key] { return value }
        if let value = config.strings[key] { return value }
        return def
    }

    nonisolated static func list(_ key: String, _ def: [String]) -> [String] {
        if !isMiamiV2Pack,
           legacyDioramaBlockedLists.contains(key) {
            return def
        }
        return config.lists[key] ?? def
    }

    nonisolated static func price(_ id: String, _ def: Int) -> Int {
        if let value = config.prices[id] { return value }
        if let item = config.shopItems.first(where: { $0.id == id }) { return item.price }
        if let car = config.carDefs[id]?.price { return Int(car) }
        if let outfit = config.outfitDefs[id]?.price { return outfit }
        return def
    }

    nonisolated static func reward(_ id: String, _ def: Int) -> Int {
        if let value = config.rewards[id] { return value }
        if let quest = config.quests.first(where: { $0.id == id }) { return quest.rewardCoins }
        return def
    }

    nonisolated static func dialogueLines(_ key: String, _ def: [String]) -> [String] {
        config.dialogue[key] ?? config.npcOverrides[key]?.lines ?? def
    }

    nonisolated static func uiOverride(_ id: String) -> Config.UIOverride? {
        config.uiOverrides[id]
    }

    private nonisolated(unsafe) static var firedOnceRules: Set<String> = []
    private nonisolated(unsafe) static var ruleLastFired: [String: Date] = [:]

    /// Data-driven rule interpreter. Packs define trigger,
    /// conditions and actions in pack.json; the app only
    /// executes the fixed action vocabulary. This is how
    /// server content changes logic parameters without
    /// downloading executable code.
    nonisolated static func evaluateRules(trigger: String,
                              context: [String: Double] = [:]) -> [Config.RuleAction] {
        let now = Date()
        var output: [Config.RuleAction] = []
        for rule in config.rules where rule.enabled && rule.trigger == trigger {
            if rule.once && firedOnceRules.contains(rule.id) { continue }
            if rule.cooldownSeconds > 0,
               let last = ruleLastFired[rule.id],
               now.timeIntervalSince(last) < rule.cooldownSeconds { continue }
            let passes = rule.conditions.allSatisfy { condition in
                if let expected = condition.text {
                    let actual = text(condition.key, "")
                    switch condition.op {
                    case "==": return actual == expected
                    case "!=": return actual != expected
                    case "contains": return actual.contains(expected)
                    default: return false
                    }
                }
                let actual = context[condition.key]
                    ?? config.numbers[condition.key]
                    ?? (config.flags[condition.key] == true ? 1 : 0)
                switch condition.op {
                case "==": return actual == condition.value
                case "!=": return actual != condition.value
                case ">": return actual > condition.value
                case ">=": return actual >= condition.value
                case "<": return actual < condition.value
                case "<=": return actual <= condition.value
                default: return false
                }
            }
            guard passes else { continue }
            if rule.once { firedOnceRules.insert(rule.id) }
            ruleLastFired[rule.id] = now
            output.append(contentsOf: rule.actions)
        }
        return output
    }

    private nonisolated(unsafe) static var generationStorage = 0
    /// Lock-guarded so nonisolated systems and static
    /// layout defaults can read it without actor hops.
    nonisolated static var generation: Int {
        get {
            configLock.lock()
            defer { configLock.unlock() }
            return generationStorage
        }
        set {
            configLock.lock()
            defer { configLock.unlock() }
            generationStorage = newValue
        }
    }
    private(set) static var activePacks: [PackInfo] = []
    private(set) static var installedPacks: [PackInfo] = []
    private(set) static var activeRecords: [PackRecord] = []
    private(set) static var hasActivePackList = false
    private(set) static var statusLine = "No downloaded packs"
    private(set) static var lastError: String?

    private static var lastFingerprint: String?
    private static var cachedAssetNames: [String]?
    private static var rolledBackFingerprints: [String: String] = [:]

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

    private static var previousDirectory: URL {
        extractedDirectory.appendingPathComponent(".previous", isDirectory: true)
    }

    private static var activeListURL: URL {
        packsDirectory.appendingPathComponent("active-packs.json")
    }

    private static var storeStateURL: URL {
        packsDirectory.appendingPathComponent("pack-store-state.json")
    }

    /// Pack id for a manifest key, matching the legacy
    /// on-disk naming: "packs/city-v3.zip" is stored as
    /// "packs_city-v3.zip" and extracted to "city-v3".
    nonisolated static func packID(forKey key: String) -> String {
        let file = (key as NSString).lastPathComponent
        return packID(forZipFilename: file)
    }

    nonisolated static func packID(forZipFilename filename: String) -> String {
        var base = (filename as NSString).deletingPathExtension
        if base.hasPrefix("packs_") { base = String(base.dropFirst(6)) }
        if base.hasPrefix("pack_") { base = String(base.dropFirst(5)) }
        let cleaned = base.map { ch -> Character in
            ch.isLetter || ch.isNumber || ch == "-" || ch == "_" || ch == "."
                ? ch : "_"
        }
        let id = String(cleaned).trimmingCharacters(
            in: CharacterSet(charactersIn: "."))
        return id.isEmpty ? "pack" : id
    }

    /// Version parsed from a name like "city-v12" or
    /// "city_12". 0 when the name carries no version.
    nonisolated static func version(inName name: String) -> Int {
        let parts = name.split(whereSeparator: { $0 == "-" || $0 == "_" })
        guard let last = parts.last else { return 0 }
        if let value = Int(last) { return max(0, value) }
        if (last.hasPrefix("v") || last.hasPrefix("V")),
           let value = Int(last.dropFirst()) {
            return max(0, value)
        }
        return 0
    }

    nonisolated static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func sha256Hex(ofFileAt url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else {
            return nil
        }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk: Data?
            do { chunk = try handle.read(upToCount: 1 << 20) }
            catch { return nil }
            guard let chunk, !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize()
            .map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Refresh and active list

    /// Extract every new or changed zip in the packs
    /// directory, then rebuild the active set and merged
    /// config. Unchanged packs are skipped via their
    /// extraction state (zip size, mtime, etag), so a
    /// cached launch does no extraction work. Inactive
    /// packs (not on the active list) are not extracted.
    /// This never deletes anything: removal only happens
    /// through setActivePacks + pruneInactivePacks after
    /// a successful manifest fetch.
    static func refreshFromDownloads() {
        let fm = FileManager.default
        try? fm.createDirectory(at: extractedDirectory,
                                withIntermediateDirectories: true)
        loadActiveListFromDisk()
        loadStoreState()
        lastError = nil
        let files = ((try? fm.contentsOfDirectory(
            at: packsDirectory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension.lowercased() == "zip" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for zip in files {
            let id = packID(forZipFilename: zip.lastPathComponent)
            if hasActivePackList, record(matching: [id]) == nil {
                continue
            }
            if rolledBackFingerprints[id] == zipFingerprint(zip) {
                continue
            }
            do {
                try extractIfNeeded(zip: zip, id: id)
            } catch {
                // Previous extraction (if any) stays live.
                lastError = "\(id): \(error.localizedDescription)"
            }
        }
        rebuildState()
    }

    /// Persist the active list and rebuild. Packs not on
    /// the list are disabled immediately; their files
    /// stay until pruneInactivePacks. Call only with a
    /// list from a successful manifest fetch, never on
    /// a network failure, so offline cache survives.
    static func setActivePacks(_ records: [PackRecord]) {
        activeRecords = records
        hasActivePackList = true
        let payload: [String: Any] = [
            "schema": supportedSchema,
            "packs": records.map { record -> [String: Any] in
                var dict: [String: Any] = [
                    "id": record.id, "key": record.key,
                    "version": record.version,
                    "schema": record.schema,
                    "minBuild": record.minBuild,
                    "size": record.size,
                ]
                if let etag = record.etag { dict["etag"] = etag }
                if let sha = record.sha256 { dict["sha256"] = sha }
                return dict
            },
        ]
        if let data = try? JSONSerialization.data(
            withJSONObject: payload, options: [.sortedKeys]) {
            try? data.write(to: activeListURL, options: .atomic)
        }
        rebuildState()
    }

    /// Forget the active list: every extracted pack
    /// becomes active again. Debug and recovery only.
    static func clearActivePackList() {
        activeRecords = []
        hasActivePackList = false
        try? FileManager.default.removeItem(at: activeListURL)
        rebuildState()
    }

    /// Enable or disable one pack by rewriting the
    /// active list. Materialises the list from the
    /// currently active packs when none exists yet.
    static func setPackEnabled(_ id: String, enabled: Bool) {
        var records = hasActivePackList ? activeRecords
            : activePacks.map {
                PackRecord(id: $0.id, key: $0.zipURL?.lastPathComponent ?? "",
                           version: $0.version, schema: $0.schema,
                           minBuild: $0.minBuild)
            }
        if enabled {
            if record(matching: [id], in: records) == nil {
                let known = installedPacks.first { $0.aliases.contains(id) }
                records.append(PackRecord(
                    id: known?.id ?? id,
                    key: known?.zipURL?.lastPathComponent ?? "",
                    version: known?.version ?? 0,
                    schema: known?.schema ?? supportedSchema,
                    minBuild: known?.minBuild ?? 0))
            }
        } else {
            records.removeAll { $0.aliases.contains(id) }
        }
        setActivePacks(records)
    }

    /// Delete zip, extracted files, previous backup and
    /// partial download for every pack not on the active
    /// list. No-op without an active list, so a missing
    /// or failed manifest can never prune the cache.
    /// Returns how many packs were removed.
    @discardableResult
    static func pruneInactivePacks() -> Int {
        guard hasActivePackList else { return 0 }
        let fm = FileManager.default
        var removed = 0
        var handled: Set<String> = []
        for pack in installedPacks where !pack.isActive {
            try? fm.removeItem(at: pack.directory)
            try? fm.removeItem(at: previousDirectory
                .appendingPathComponent(pack.directory.lastPathComponent,
                                        isDirectory: true))
            if let zip = pack.zipURL {
                try? fm.removeItem(at: zip)
                try? fm.removeItem(at: zip.appendingPathExtension("part"))
                handled.insert(zip.lastPathComponent)
            }
            removed += 1
        }
        // Zips that were never extracted (or whose pack
        // was already gone) and are not on the list.
        let files = (try? fm.contentsOfDirectory(
            at: packsDirectory, includingPropertiesForKeys: nil)) ?? []
        for file in files
        where file.pathExtension.lowercased() == "zip"
            && !handled.contains(file.lastPathComponent) {
            let id = packID(forZipFilename: file.lastPathComponent)
            if record(matching: [id]) == nil {
                try? fm.removeItem(at: file)
                try? fm.removeItem(at: file.appendingPathExtension("part"))
                removed += 1
            }
        }
        if removed > 0 { rebuildState() }
        return removed
    }

    /// Swap the live extraction with the kept previous
    /// one. The current zip is fingerprinted so the next
    /// refresh does not immediately re-extract the
    /// rolled-back version; a newly downloaded zip (new
    /// size or mtime) extracts normally.
    @discardableResult
    static func rollbackPack(id: String) -> Bool {
        guard let pack = installedPacks.first(
            where: { $0.aliases.contains(id) }) else { return false }
        let previous = previousDirectory.appendingPathComponent(
            pack.directory.lastPathComponent, isDirectory: true)
        guard FileManager.default.fileExists(atPath: previous.path)
        else { return false }
        do {
            try swapDirectories(pack.directory, previous)
        } catch {
            lastError = "Rollback failed: \(error.localizedDescription)"
            return false
        }
        if let zip = pack.zipURL {
            rolledBackFingerprints[pack.directory.lastPathComponent] =
                zipFingerprint(zip)
            saveStoreState()
        }
        rebuildState()
        return true
    }

    private static func record(
        matching aliases: Set<String>,
        in records: [PackRecord]? = nil
    ) -> PackRecord? {
        (records ?? activeRecords).first {
            !$0.aliases.isDisjoint(with: aliases)
        }
    }

    private struct ActiveListFile: Decodable {
        var packs: [PackRecord] = []
        init(from decoder: Decoder) throws {
            if var unkeyed = try? decoder.unkeyedContainer() {
                while !unkeyed.isAtEnd {
                    if let pack = try? unkeyed.decode(PackRecord.self) {
                        packs.append(pack)
                    } else {
                        break
                    }
                }
                return
            }
            let c = try decoder.container(keyedBy: CodingKeys.self)
            packs = c.velvetValue([PackRecord].self, forKey: .packs, default: [])
            if packs.isEmpty {
                packs = c.velvetValue([PackRecord].self, forKey: .active, default: [])
            }
        }
        enum CodingKeys: String, CodingKey { case packs, active }
    }

    private static func loadActiveListFromDisk() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: activeListURL.path) else {
            if !hasActivePackList { activeRecords = [] }
            return
        }
        let rawCount: Int? = {
            guard let data = try? Data(contentsOf: activeListURL),
                  let object = try? JSONSerialization.jsonObject(with: data)
            else { return nil }
            if let array = object as? [Any] { return array.count }
            if let dict = object as? [String: Any] {
                if let packs = dict["packs"] as? [Any] { return packs.count }
                if let active = dict["active"] as? [Any] { return active.count }
            }
            return nil
        }()
        guard let data = try? Data(contentsOf: activeListURL),
              let decoded = try? JSONDecoder().decode(
                ActiveListFile.self, from: data),
              rawCount == decoded.packs.count,
              decoded.packs.allSatisfy({ !$0.id.isEmpty })
        else {
            // Corrupt list: keep everything cached and
            // active rather than disabling the game.
            hasActivePackList = false
            activeRecords = []
            lastError = "Active pack list unreadable; using cached packs"
            return
        }
        hasActivePackList = true
        activeRecords = decoded.packs
    }

    private struct StoreState: Codable {
        var rolledBackFingerprints: [String: String] = [:]
    }

    private static func loadStoreState() {
        guard let data = try? Data(contentsOf: storeStateURL),
              let state = try? JSONDecoder().decode(
                StoreState.self, from: data)
        else { return }
        rolledBackFingerprints = state.rolledBackFingerprints
    }

    private static func saveStoreState() {
        let state = StoreState(
            rolledBackFingerprints: rolledBackFingerprints)
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: storeStateURL, options: .atomic)
        }
    }

    private static func zipFingerprint(_ zip: URL) -> String {
        let attrs = try? FileManager.default
            .attributesOfItem(atPath: zip.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? -1
        let modified = (attrs?[.modificationDate] as? Date)?
            .timeIntervalSince1970 ?? -1
        return "\(zip.lastPathComponent)|\(size)|\(modified)"
    }

    // MARK: - Rebuild active set and merged config

    private static func rebuildState() {
        let fm = FileManager.default
        try? fm.createDirectory(at: extractedDirectory,
                                withIntermediateDirectories: true)
        let dirs = ((try? fm.contentsOfDirectory(
            at: extractedDirectory,
            includingPropertiesForKeys: [.isDirectoryKey,
                                         .contentModificationDateKey])) ?? [])
            .filter {
                !$0.lastPathComponent.hasPrefix(".")
                    && ((try? $0.resourceValues(forKeys: [.isDirectoryKey]))?
                        .isDirectory ?? false)
            }
        let zips = ((try? fm.contentsOfDirectory(
            at: packsDirectory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension.lowercased() == "zip" }
        var packs: [PackInfo] = []
        var configDicts: [(pack: PackInfo, dict: [String: Any])] = []
        for dir in dirs {
            let dirName = dir.lastPathComponent
            var aliases: Set<String> = [dirName]
            var packConfig: Config?
            var configDict: [String: Any]?
            var compatible = true
            let configURL = dir.appendingPathComponent("pack.json")
            if let data = try? Data(contentsOf: configURL) {
                if let object = try? JSONSerialization.jsonObject(with: data),
                   let dict = object as? [String: Any],
                   let decoded = try? JSONDecoder().decode(
                    Config.self, from: data) {
                    configDict = dict
                    packConfig = decoded
                    if let id = decoded.id, !id.isEmpty {
                        aliases.insert(id)
                    }
                    if decoded.schema > supportedSchema
                        || (decoded.minBuild > 0
                            && currentBuild > 0
                            && decoded.minBuild > currentBuild) {
                        compatible = false
                    }
                } else {
                    compatible = false
                    if lastError == nil {
                        lastError = "\(dirName): pack.json is malformed"
                    }
                }
            }
            let zip = zips.first {
                packID(forZipFilename: $0.lastPathComponent) == dirName
            }
            if let zip { aliases.insert(zip.lastPathComponent) }
            let matchedRecord = record(matching: aliases)
            if let matchedRecord { aliases.formUnion(matchedRecord.aliases) }
            let state = extractState(in: dir)
            let modified = (try? dir.resourceValues(
                forKeys: [.contentModificationDateKey]))?
                .contentModificationDate ?? .distantPast
            let packVersion = [matchedRecord?.version ?? 0,
                               packConfig?.version ?? 0,
                               version(inName: dirName)].max() ?? 0
            let isActive = compatible
                && (!hasActivePackList || matchedRecord != nil)
            let info = PackInfo(
                id: packConfig?.id.flatMap { $0.isEmpty ? nil : $0 }
                    ?? matchedRecord?.id ?? dirName,
                aliases: aliases,
                version: packVersion,
                schema: packConfig?.schema ?? matchedRecord?.schema
                    ?? supportedSchema,
                minBuild: packConfig?.minBuild ?? matchedRecord?.minBuild ?? 0,
                directory: dir,
                zipURL: zip,
                isActive: isActive,
                isCompatible: compatible,
                fileCount: state?.fileCount ?? 0,
                totalBytes: state?.totalBytes ?? 0,
                modifiedAt: modified)
            packs.append(info)
            if isActive, let configDict {
                configDicts.append((info, configDict))
            }
        }
        let order: (PackInfo, PackInfo) -> Bool = { a, b in
            if a.version != b.version { return a.version > b.version }
            if a.schema != b.schema { return a.schema > b.schema }
            if a.modifiedAt != b.modifiedAt {
                return a.modifiedAt > b.modifiedAt
            }
            return a.id < b.id
        }
        installedPacks = packs.sorted(by: order)
        activePacks = installedPacks.filter { $0.isActive }

        // Merge config dictionaries lowest version first
        // so higher packs override field by field.
        var merged: [String: Any] = [:]
        for entry in configDicts.sorted(by: { order($1.pack, $0.pack) }) {
            merged = mergeConfigDicts(base: merged, overlay: entry.dict)
        }
        var newConfig = Config()
        if !merged.isEmpty,
           let data = try? JSONSerialization.data(withJSONObject: merged),
           let decoded = try? JSONDecoder().decode(Config.self, from: data) {
            newConfig = decoded
        }
        if newConfig.version == 0 {
            newConfig.version = activePacks.map { $0.version }.max() ?? 0
        }
        if newConfig.id == nil {
            newConfig.id = activePacks.first?.id
        }
        config = newConfig

        let fingerprint = activePacks.map { pack -> String in
            let stateData = (try? Data(contentsOf: pack.directory
                .appendingPathComponent(Self.extractStateName))) ?? Data()
            let configData = (try? Data(contentsOf: pack.directory
                .appendingPathComponent("pack.json"))) ?? Data()
            return "\(pack.id)|\(pack.version)|"
                + "\(sha256Hex(of: stateData))|\(sha256Hex(of: configData))"
        }.joined(separator: ";")
        if let last = lastFingerprint {
            if last != fingerprint {
                generation += 1
                cachedAssetNames = nil
            }
        } else if !activePacks.isEmpty {
            generation += 1
            cachedAssetNames = nil
        }
        lastFingerprint = fingerprint

        if let lastError {
            statusLine = lastError
        } else if activePacks.isEmpty {
            statusLine = hasActivePackList
                ? "No active packs" : "No downloaded packs"
        } else {
            let names = activePacks.map {
                $0.version > 0 ? "\($0.id) v\($0.version)" : $0.id
            }.joined(separator: ", ")
            statusLine = "Active packs: \(names)"
        }
    }

    private static func mergeConfigDicts(
        base: [String: Any], overlay: [String: Any]
    ) -> [String: Any] {
        var result = base
        for (key, value) in overlay {
            if let baseDict = result[key] as? [String: Any],
               let overlayDict = value as? [String: Any] {
                result[key] = mergeConfigDicts(
                    base: baseDict, overlay: overlayDict)
            } else {
                result[key] = value
            }
        }
        return result
    }

    // MARK: - File lookup

    /// Exact relative path inside a pack, highest active
    /// version first. Traversal outside the pack is
    /// rejected.
    static func fileURL(relativePath: String) -> URL? {
        fileURLs(relativePath: relativePath).first
    }

    /// Every active pack's copy, highest version first.
    static func fileURLs(relativePath: String) -> [URL] {
        guard let safe = sanitizedRelativePath(relativePath) else {
            return []
        }
        return activePacks.compactMap { pack in
            let candidate = pack.directory
                .appendingPathComponent(safe)
            return isRegularFile(candidate) ? candidate : nil
        }
    }

    static func assetOverrideURL(named name: String) -> URL? {
        namedFileURL(name: name,
                     subdirectories: ["assets", "interiors",
                                      "outfits", "districts", ""],
                     extensions: ["usdz"])
    }

    /// Interior for a venue: config.interiorAssets maps
    /// venueID to an asset name; unmapped venues use
    /// their own id as the asset name.
    static func interiorAssetURL(venueID: String) -> URL? {
        let asset = config.interiorAssets[venueID] ?? venueID
        return namedFileURL(name: asset,
                            subdirectories: ["interiors", "assets", ""],
                            extensions: ["usdz"])
    }

    static func outfitAssetURL(named name: String) -> URL? {
        let asset = config.outfitAssets[name] ?? name
        return namedFileURL(name: asset,
                            subdirectories: ["outfits", "assets", ""],
                            extensions: ["usdz"])
    }

    static func districtAssetURL(named name: String) -> URL? {
        namedFileURL(name: name,
                     subdirectories: ["districts", "assets", ""],
                     extensions: ["usdz"])
    }

    static func textureURL(named name: String) -> URL? {
        namedFileURL(name: name,
                     subdirectories: ["textures", "sky", "assets"],
                     extensions: ["png", "jpg", "jpeg", "heic"])
    }

    static func skyTextureURL(named name: String) -> URL? {
        namedFileURL(name: name,
                     subdirectories: ["sky", "textures"],
                     extensions: ["png", "jpg", "jpeg", "heic"])
    }

    static func audioURL(named name: String) -> URL? {
        namedFileURL(name: name,
                     subdirectories: ["audio", "sounds", ""],
                     extensions: ["m4a", "mp3", "wav", "caf", "aac"])
    }

    /// .usdz basenames across active packs (assets,
    /// interiors, outfits, districts) plus catalog
    /// additions from config, deduplicated and sorted.
    /// Cached until the active set changes.
    static var assetNames: [String] {
        if let cachedAssetNames { return cachedAssetNames }
        var names = Set<String>()
        for sub in ["assets", "interiors", "outfits", "districts"] {
            names.formUnion(namesIn(subdirectory: sub,
                                    extensions: ["usdz"]))
        }
        for addition in config.allCatalogAdditions {
            names.insert((addition as NSString)
                .deletingPathExtension
                .components(separatedBy: "/").last ?? addition)
        }
        for name in config.districtAssetNames {
            names.insert((name as NSString).deletingPathExtension)
        }
        let sorted = names.filter { !$0.isEmpty }.sorted()
        cachedAssetNames = sorted
        return sorted
    }

    static func assetNames(in subdirectory: String) -> [String] {
        namesIn(subdirectory: subdirectory, extensions: ["usdz"]).sorted()
    }

    static var textureNames: [String] {
        var names = Set<String>()
        for sub in ["textures", "sky"] {
            names.formUnion(namesIn(
                subdirectory: sub,
                extensions: ["png", "jpg", "jpeg", "heic"]))
        }
        return names.sorted()
    }

    static var audioNames: [String] {
        var names = Set<String>()
        for sub in ["audio", "sounds"] {
            names.formUnion(namesIn(
                subdirectory: sub,
                extensions: ["m4a", "mp3", "wav", "caf", "aac"]))
        }
        return names.sorted()
    }

    static func hasAsset(named name: String) -> Bool {
        assetOverrideURL(named: name) != nil
            || assetNames.contains(
                (name as NSString).deletingPathExtension)
    }

    private static func namedFileURL(
        name: String, subdirectories: [String], extensions: [String]
    ) -> URL? {
        guard let safeName = sanitizedRelativePath(name),
              !safeName.isEmpty else { return nil }
        let hasExtension = !(safeName as NSString).pathExtension.isEmpty
        // Highest pack version wins over category order:
        // a newer pack's districts/ beats an older
        // pack's assets/.
        for pack in activePacks {
            for sub in subdirectories {
                let base = sub.isEmpty ? pack.directory
                    : pack.directory.appendingPathComponent(sub, isDirectory: true)
                if hasExtension {
                    let candidate = base.appendingPathComponent(safeName)
                    if isRegularFile(candidate) { return candidate }
                } else {
                    for ext in extensions {
                        let candidate = base.appendingPathComponent(
                            "\(safeName).\(ext)")
                        if isRegularFile(candidate) { return candidate }
                    }
                }
            }
        }
        return nil
    }

    private static func namesIn(
        subdirectory: String, extensions: [String]
    ) -> Set<String> {
        guard let safe = sanitizedRelativePath(subdirectory) else {
            return []
        }
        var names = Set<String>()
        let fm = FileManager.default
        for pack in activePacks {
            let root = pack.directory.appendingPathComponent(
                safe, isDirectory: true)
            guard let enumerator = fm.enumerator(
                at: root, includingPropertiesForKeys: [.isRegularFileKey])
            else { continue }
            for case let url as URL in enumerator {
                if extensions.contains(url.pathExtension.lowercased()) {
                    names.insert(url.deletingPathExtension()
                        .lastPathComponent)
                }
            }
        }
        return names
    }

    private static func isRegularFile(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(
            atPath: url.path, isDirectory: &isDirectory)
            && !isDirectory.boolValue
    }

    /// Normalised relative path, or nil when it would
    /// escape the pack (absolute, "..", drive, NUL).
    nonisolated static func sanitizedRelativePath(
        _ path: String
    ) -> String? {
        if path.contains("\0") { return nil }
        let unified = path.replacingOccurrences(of: "\\", with: "/")
        if unified.hasPrefix("/") { return nil }
        var parts: [String] = []
        for part in unified.split(separator: "/", omittingEmptySubsequences: true) {
            let component = String(part)
            if component == "." { continue }
            if component == ".." || component.contains(":") {
                return nil
            }
            parts.append(component)
        }
        return parts.joined(separator: "/")
    }

    // MARK: - Extraction

    private static let extractStateName = ".velvet-extracted.json"
    private static let maxEntries = 20_000
    private static let maxTotalUncompressed: Int64 = 8 << 30
    private static let maxEntryUncompressed: Int64 = 2 << 30
    private static let maxDeflateEntry: Int64 = 512 << 20

    private struct ExtractState: Codable {
        var zipName: String
        var zipSize: Int64
        var zipModified: TimeInterval
        var etag: String?
        var sha256: String?
        var fileCount: Int
        var totalBytes: Int64
    }

    private static func extractState(in directory: URL) -> ExtractState? {
        guard let data = try? Data(contentsOf: directory
            .appendingPathComponent(extractStateName)) else { return nil }
        return try? JSONDecoder().decode(ExtractState.self, from: data)
    }

    private static func extractIfNeeded(zip: URL, id: String) throws {
        let fm = FileManager.default
        let destination = extractedDirectory
            .appendingPathComponent(id, isDirectory: true)
        let attrs = try fm.attributesOfItem(atPath: zip.path)
        let zipSize = (attrs[.size] as? NSNumber)?.int64Value ?? -1
        let zipModified = (attrs[.modificationDate] as? Date)?
            .timeIntervalSince1970 ?? -1
        let activeRecord = record(matching: [id])
        if let state = extractState(in: destination),
           state.zipName == zip.lastPathComponent,
           state.zipSize == zipSize,
           abs(state.zipModified - zipModified) < 0.001,
           activeRecord?.etag == nil || state.etag == activeRecord?.etag,
           activeRecord?.sha256 == nil || state.sha256 == activeRecord?.sha256 {
            return
        }
        if let expected = activeRecord?.sha256 {
            guard let actual = sha256Hex(ofFileAt: zip),
                  actual == expected.lowercased()
            else {
                throw PackError.hashMismatch(
                    "\(zip.lastPathComponent) does not match manifest sha256")
            }
        }
        if let expectedSize = activeRecord?.size, expectedSize > 0,
           zipSize != expectedSize {
            throw PackError.invalidZip(
                "\(zip.lastPathComponent) is \(zipSize) bytes, "
                + "manifest says \(expectedSize)")
        }
        try extractZip(zip, id: id, destination: destination,
                       record: activeRecord, zipSize: zipSize,
                       zipModified: zipModified)
        // A fresh extraction supersedes any rollback.
        if rolledBackFingerprints.removeValue(forKey: id) != nil {
            saveStoreState()
        }
    }

    /// Extract to a staging directory, validate, then
    /// swap into place keeping the previous extraction
    /// under Extracted/.previous/<id> for rollback. Any
    /// failure leaves the live extraction untouched.
    private static func extractZip(
        _ zip: URL, id: String, destination: URL,
        record: PackRecord?, zipSize: Int64, zipModified: TimeInterval
    ) throws {
        let fm = FileManager.default
        let staging = extractedDirectory.appendingPathComponent(
            ".staging-\(id)-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        do {
            let result = try unzip(zip, into: staging)
            try unwrapSingleFolder(in: staging)
            try validateExtractedPack(in: staging, id: id)
            let state = ExtractState(
                zipName: zip.lastPathComponent, zipSize: zipSize,
                zipModified: zipModified, etag: record?.etag,
                sha256: record?.sha256,
                fileCount: result.fileCount,
                totalBytes: result.totalBytes)
            let stateData = try JSONEncoder().encode(state)
            try stateData.write(
                to: staging.appendingPathComponent(extractStateName),
                options: .atomic)
            try swapIntoPlace(staging: staging, destination: destination)
        } catch {
            try? fm.removeItem(at: staging)
            throw error
        }
    }

    private static func swapIntoPlace(
        staging: URL, destination: URL
    ) throws {
        let fm = FileManager.default
        let previous = previousDirectory.appendingPathComponent(
            destination.lastPathComponent, isDirectory: true)
        try fm.createDirectory(at: previousDirectory,
                               withIntermediateDirectories: true)
        var backup: URL?
        if fm.fileExists(atPath: destination.path) {
            let temp = extractedDirectory.appendingPathComponent(
                ".backup-\(UUID().uuidString)", isDirectory: true)
            try fm.moveItem(at: destination, to: temp)
            backup = temp
        }
        do {
            try fm.moveItem(at: staging, to: destination)
        } catch {
            if let backup {
                try? fm.moveItem(at: backup, to: destination)
            }
            throw PackError.io(
                "could not install extracted pack: "
                + error.localizedDescription)
        }
        if let backup {
            try? fm.removeItem(at: previous)
            try? fm.moveItem(at: backup, to: previous)
        }
    }

    private static func swapDirectories(_ a: URL, _ b: URL) throws {
        let fm = FileManager.default
        let temp = extractedDirectory.appendingPathComponent(
            ".swap-\(UUID().uuidString)", isDirectory: true)
        try fm.moveItem(at: a, to: temp)
        do {
            try fm.moveItem(at: b, to: a)
            try fm.moveItem(at: temp, to: b)
        } catch {
            if !fm.fileExists(atPath: a.path) {
                try? fm.moveItem(at: temp, to: a)
            }
            throw error
        }
    }

    /// Zips sometimes wrap everything in one folder.
    /// Unwrap when the root holds only that folder and
    /// it contains pack.json or a known content folder.
    private static func unwrapSingleFolder(in staging: URL) throws {
        let fm = FileManager.default
        let children = try fm.contentsOfDirectory(
            at: staging, includingPropertiesForKeys: [.isDirectoryKey])
            .filter { $0.lastPathComponent != "__MACOSX" }
        guard children.count == 1, let only = children.first,
              (try? only.resourceValues(forKeys: [.isDirectoryKey]))?
                .isDirectory == true
        else { return }
        let known: Set<String> = ["assets", "interiors", "outfits",
                                  "districts", "textures", "sky", "audio"]
        let inner = (try? fm.contentsOfDirectory(
            at: only, includingPropertiesForKeys: nil)) ?? []
        let looksLikePack = inner.contains {
            $0.lastPathComponent == "pack.json"
                || known.contains($0.lastPathComponent)
        }
        guard looksLikePack else { return }
        for child in inner {
            try fm.moveItem(
                at: child,
                to: staging.appendingPathComponent(child.lastPathComponent))
        }
        try fm.removeItem(at: only)
    }

    private static func validateExtractedPack(
        in staging: URL, id: String
    ) throws {
        let fm = FileManager.default
        let children = (try? fm.contentsOfDirectory(
            at: staging, includingPropertiesForKeys: nil)) ?? []
        guard !children.isEmpty else {
            throw PackError.invalidZip("\(id) extracted to nothing")
        }
        let configURL = staging.appendingPathComponent("pack.json")
        guard fm.fileExists(atPath: configURL.path) else { return }
        guard let data = try? Data(contentsOf: configURL),
              let object = try? JSONSerialization.jsonObject(with: data),
              object is [String: Any],
              let decoded = try? JSONDecoder().decode(Config.self, from: data)
        else {
            throw PackError.invalidZip("\(id) has a malformed pack.json")
        }
        if decoded.schema > supportedSchema {
            throw PackError.incompatible(
                "\(id) needs pack schema \(decoded.schema), "
                + "this build supports \(supportedSchema)")
        }
        if decoded.minBuild > 0, currentBuild > 0,
           decoded.minBuild > currentBuild {
            throw PackError.incompatible(
                "\(id) needs build \(decoded.minBuild), "
                + "this is build \(currentBuild)")
        }
    }

    // MARK: - Zip reader (stored + deflate)

    private struct ZipEntry {
        var path: String
        var method: UInt16
        var flags: UInt16
        var crc: UInt32
        var compressedSize: Int64
        var uncompressedSize: Int64
        var localHeaderOffset: Int64
        var externalAttributes: UInt32
        var versionMadeBy: UInt16
    }

    private static func unzip(
        _ zip: URL, into staging: URL
    ) throws -> (fileCount: Int, totalBytes: Int64) {
        let fm = FileManager.default
        let handle: FileHandle
        do {
            handle = try FileHandle(forReadingFrom: zip)
        } catch {
            throw PackError.io("cannot open \(zip.lastPathComponent)")
        }
        defer { try? handle.close() }
        let fileSize = Int64((try? fm.attributesOfItem(
            atPath: zip.path)[.size] as? NSNumber)?.int64Value ?? 0)
        guard fileSize > 0 else {
            throw PackError.invalidZip("\(zip.lastPathComponent) is empty")
        }
        let entries = try readCentralDirectory(
            handle: handle, fileSize: fileSize)
            ?? readLocalHeaders(handle: handle, fileSize: fileSize)
        guard entries.count <= maxEntries else {
            throw PackError.unsupported(
                "\(entries.count) entries exceeds \(maxEntries)")
        }
        var total: Int64 = 0
        var seen: Set<String> = []
        var fileCount = 0
        for entry in entries {
            if entry.path.hasSuffix("/") { continue }
            let base = (entry.path as NSString).lastPathComponent
            if entry.path.hasPrefix("__MACOSX/") || base == ".DS_Store" {
                continue
            }
            guard let safe = sanitizedRelativePath(entry.path),
                  !safe.isEmpty
            else {
                throw PackError.unsafePath(entry.path)
            }
            // Unix symlink entries must never be created.
            if entry.versionMadeBy >> 8 == 3,
               entry.externalAttributes >> 16 & 0o170000 == 0o120000 {
                throw PackError.unsafePath("symlink entry \(entry.path)")
            }
            guard seen.insert(safe).inserted else {
                throw PackError.invalidZip("duplicate entry \(safe)")
            }
            guard entry.flags & 0x1 == 0 else {
                throw PackError.unsupported("encrypted entry \(safe)")
            }
            guard entry.method == 0 || entry.method == 8 else {
                throw PackError.unsupported(
                    "compression method \(entry.method) for \(safe)")
            }
            guard entry.uncompressedSize >= 0,
                  entry.uncompressedSize <= maxEntryUncompressed,
                  entry.compressedSize >= 0
            else {
                throw PackError.unsupported("entry too large: \(safe)")
            }
            total += entry.uncompressedSize
            guard total <= maxTotalUncompressed else {
                throw PackError.unsupported("pack expands past size cap")
            }
            if entry.method == 8,
               entry.compressedSize > maxDeflateEntry + (1 << 20) {
                throw PackError.unsupported(
                    "deflate entry too large: \(safe)")
            }
            if entry.method == 8, entry.uncompressedSize > 10 << 20,
               entry.compressedSize > 0,
               entry.uncompressedSize / entry.compressedSize > 200 {
                throw PackError.unsupported(
                    "suspicious compression ratio for \(safe)")
            }
            let output = staging.appendingPathComponent(safe)
            let stagingPath = staging.standardizedFileURL.path + "/"
            guard output.standardizedFileURL.path.hasPrefix(stagingPath)
            else {
                throw PackError.unsafePath(entry.path)
            }
            try fm.createDirectory(
                at: output.deletingLastPathComponent(),
                withIntermediateDirectories: true)
            try extractEntry(entry, handle: handle,
                             fileSize: fileSize, to: output)
            fileCount += 1
        }
        guard fileCount > 0 else {
            throw PackError.invalidZip("no files in \(zip.lastPathComponent)")
        }
        return (fileCount, total)
    }

    private static func extractEntry(
        _ entry: ZipEntry, handle: FileHandle,
        fileSize: Int64, to output: URL
    ) throws {
        let header = try readExact(handle, offset: entry.localHeaderOffset,
                                   length: 30)
        guard header.velvetU32(0) == 0x04034b50 else {
            throw PackError.invalidZip("bad local header for \(entry.path)")
        }
        let nameLength = Int(header.velvetU16(26) ?? 0)
        let extraLength = Int(header.velvetU16(28) ?? 0)
        let dataStart = entry.localHeaderOffset + 30
            + Int64(nameLength) + Int64(extraLength)
        guard dataStart >= 0,
              dataStart + entry.compressedSize <= fileSize
        else {
            throw PackError.invalidZip("entry overruns zip: \(entry.path)")
        }
        var crc = CRC32()
        if entry.method == 0 {
            guard entry.compressedSize == entry.uncompressedSize else {
                throw PackError.invalidZip(
                    "stored entry size mismatch: \(entry.path)")
            }
            _ = FileManager.default.createFile(atPath: output.path, contents: nil)
            let out = try FileHandle(forWritingTo: output)
            defer { try? out.close() }
            var remaining = entry.compressedSize
            var offset = dataStart
            while remaining > 0 {
                let chunk = try readExact(
                    handle, offset: offset,
                    length: Int(min(remaining, 1 << 20)))
                crc.update(chunk)
                try out.write(contentsOf: chunk)
                offset += Int64(chunk.count)
                remaining -= Int64(chunk.count)
            }
        } else {
            guard entry.uncompressedSize <= maxDeflateEntry else {
                throw PackError.unsupported(
                    "deflate entry too large: \(entry.path)")
            }
            let compressed = try readExact(
                handle, offset: dataStart,
                length: Int(entry.compressedSize))
            let plain = try inflate(compressed,
                                    expected: Int(entry.uncompressedSize),
                                    path: entry.path)
            crc.update(plain)
            try plain.write(to: output, options: .atomic)
        }
        guard crc.value == entry.crc else {
            throw PackError.invalidZip("CRC mismatch for \(entry.path)")
        }
    }

    /// Raw DEFLATE (zip method 8) via the Compression
    /// framework. COMPRESSION_ZLIB is the raw deflate
    /// stream, without a zlib header, which is exactly
    /// what zip stores.
    private static func inflate(
        _ compressed: Data, expected: Int, path: String
    ) throws -> Data {
        if expected == 0 { return Data() }
        var destination = [UInt8](repeating: 0, count: expected)
        let written = destination.withUnsafeMutableBufferPointer {
            dest -> Int in
            guard let destBase = dest.baseAddress else { return 0 }
            return compressed.withUnsafeBytes { sourceRaw -> Int in
                guard let source = sourceRaw
                    .bindMemory(to: UInt8.self).baseAddress
                else { return 0 }
                return compression_decode_buffer(
                    destBase, expected, source, compressed.count,
                    nil, COMPRESSION_ZLIB)
            }
        }
        guard written == expected else {
            throw PackError.invalidZip(
                "deflate failed for \(path): got \(written) of \(expected) bytes")
        }
        return Data(destination)
    }

    private static func readExact(
        _ handle: FileHandle, offset: Int64, length: Int
    ) throws -> Data {
        guard offset >= 0, length >= 0 else {
            throw PackError.invalidZip("negative read")
        }
        if length == 0 { return Data() }
        do {
            try handle.seek(toOffset: UInt64(offset))
            var data = Data()
            data.reserveCapacity(length)
            while data.count < length {
                guard let chunk = try handle.read(
                    upToCount: length - data.count), !chunk.isEmpty
                else {
                    throw PackError.invalidZip("unexpected end of zip")
                }
                data.append(chunk)
            }
            return data
        } catch let error as PackError {
            throw error
        } catch {
            throw PackError.io(error.localizedDescription)
        }
    }

    /// Central directory parse: authoritative sizes and
    /// offsets, so data-descriptor entries work. Returns
    /// nil when there is no end-of-central-directory
    /// record, letting the caller fall back to a local
    /// header scan for hand-written zips.
    private static func readCentralDirectory(
        handle: FileHandle, fileSize: Int64
    ) throws -> [ZipEntry]? {
        let tailLength = Int(min(fileSize, 65_557 + 22))
        let tail = try readExact(
            handle, offset: fileSize - Int64(tailLength),
            length: tailLength)
        var eocdOffset: Int?
        if tail.count >= 22 {
            for index in stride(from: tail.count - 22, through: 0, by: -1)
            where tail.velvetU32(index) == 0x06054b50 {
                let comment = Int(tail.velvetU16(index + 20) ?? 0)
                if index + 22 + comment == tail.count {
                    eocdOffset = index
                    break
                }
            }
        }
        guard let eocd = eocdOffset else { return nil }
        let disk = tail.velvetU16(eocd + 4) ?? 0
        let cdDisk = tail.velvetU16(eocd + 6) ?? 0
        guard disk == 0, cdDisk == 0 else {
            throw PackError.unsupported("multi-disk zip")
        }
        var entryCount = Int64(tail.velvetU16(eocd + 10) ?? 0)
        var cdSize = Int64(tail.velvetU32(eocd + 12) ?? 0)
        var cdOffset = Int64(tail.velvetU32(eocd + 16) ?? 0)
        if entryCount == 0xFFFF || cdSize == 0xFFFF_FFFF
            || cdOffset == 0xFFFF_FFFF {
            // ZIP64 end of central directory, located by
            // the locator record just before the EOCD.
            let eocdAbsolute = fileSize - Int64(tailLength) + Int64(eocd)
            guard eocdAbsolute >= 20 else {
                throw PackError.invalidZip("missing ZIP64 locator")
            }
            let locator = try readExact(
                handle, offset: eocdAbsolute - 20, length: 20)
            guard locator.velvetU32(0) == 0x07064b50,
                  let zip64Offset = locator.velvetU64(8)
            else {
                throw PackError.invalidZip("bad ZIP64 locator")
            }
            let record = try readExact(
                handle, offset: Int64(clamping: zip64Offset), length: 56)
            guard record.velvetU32(0) == 0x06064b50 else {
                throw PackError.invalidZip("bad ZIP64 record")
            }
            entryCount = Int64(clamping: record.velvetU64(32) ?? 0)
            cdSize = Int64(clamping: record.velvetU64(40) ?? 0)
            cdOffset = Int64(clamping: record.velvetU64(48) ?? 0)
        }
        guard entryCount >= 0, entryCount <= Int64(maxEntries),
              cdSize >= 0, cdSize <= 64 << 20,
              cdOffset >= 0, cdOffset + cdSize <= fileSize
        else {
            throw PackError.invalidZip("central directory out of bounds")
        }
        let directory = try readExact(
            handle, offset: cdOffset, length: Int(cdSize))
        var entries: [ZipEntry] = []
        var offset = 0
        while offset + 46 <= directory.count {
            guard directory.velvetU32(offset) == 0x02014b50 else {
                throw PackError.invalidZip("bad central directory entry")
            }
            let nameLength = Int(directory.velvetU16(offset + 28) ?? 0)
            let extraLength = Int(directory.velvetU16(offset + 30) ?? 0)
            let commentLength = Int(directory.velvetU16(offset + 32) ?? 0)
            let nameStart = offset + 46
            let extraStart = nameStart + nameLength
            let next = extraStart + extraLength + commentLength
            guard next <= directory.count,
                  let path = String(
                    data: directory[nameStart..<extraStart],
                    encoding: .utf8)
            else {
                throw PackError.invalidZip("bad entry name")
            }
            var uncompressed = Int64(directory.velvetU32(offset + 24) ?? 0)
            var compressed = Int64(directory.velvetU32(offset + 20) ?? 0)
            var localOffset = Int64(directory.velvetU32(offset + 42) ?? 0)
            // ZIP64 extra field carries the real values
            // for any field left at the sentinel.
            var extra = extraStart
            let extraEnd = extraStart + extraLength
            while extra + 4 <= extraEnd {
                let tag = directory.velvetU16(extra) ?? 0
                let size = Int(directory.velvetU16(extra + 2) ?? 0)
                let body = extra + 4
                guard body + size <= extraEnd else { break }
                if tag == 0x0001 {
                    var cursor = body
                    if uncompressed == 0xFFFF_FFFF {
                        uncompressed = Int64(clamping: directory.velvetU64(cursor) ?? 0)
                        cursor += 8
                    }
                    if compressed == 0xFFFF_FFFF {
                        compressed = Int64(clamping: directory.velvetU64(cursor) ?? 0)
                        cursor += 8
                    }
                    if localOffset == 0xFFFF_FFFF {
                        localOffset = Int64(clamping: directory.velvetU64(cursor) ?? 0)
                    }
                }
                extra = body + size
            }
            entries.append(ZipEntry(
                path: path,
                method: directory.velvetU16(offset + 10) ?? 0,
                flags: directory.velvetU16(offset + 8) ?? 0,
                crc: directory.velvetU32(offset + 16) ?? 0,
                compressedSize: compressed,
                uncompressedSize: uncompressed,
                localHeaderOffset: localOffset,
                externalAttributes: directory.velvetU32(offset + 38) ?? 0,
                versionMadeBy: directory.velvetU16(offset + 4) ?? 0))
            offset = next
        }
        guard Int64(entries.count) == entryCount else {
            throw PackError.invalidZip(
                "central directory count mismatch")
        }
        return entries
    }

    /// Fallback for zips without a central directory.
    /// Entries using data descriptors carry no sizes in
    /// the local header and are rejected here; normal
    /// writers always emit a central directory.
    private static func readLocalHeaders(
        handle: FileHandle, fileSize: Int64
    ) throws -> [ZipEntry] {
        var entries: [ZipEntry] = []
        var offset: Int64 = 0
        while offset + 30 <= fileSize {
            let header = try readExact(handle, offset: offset, length: 30)
            guard header.velvetU32(0) == 0x04034b50 else { break }
            let flags = header.velvetU16(6) ?? 0
            let nameLength = Int(header.velvetU16(26) ?? 0)
            let extraLength = Int(header.velvetU16(28) ?? 0)
            let nameData = try readExact(
                handle, offset: offset + 30, length: nameLength)
            guard let path = String(data: nameData, encoding: .utf8) else {
                throw PackError.invalidZip("bad entry name")
            }
            let compressed = Int64(header.velvetU32(18) ?? 0)
            if flags & 0x8 != 0, compressed == 0 {
                throw PackError.unsupported(
                    "data descriptor entry without central directory")
            }
            entries.append(ZipEntry(
                path: path,
                method: header.velvetU16(8) ?? 0,
                flags: flags,
                crc: header.velvetU32(14) ?? 0,
                compressedSize: compressed,
                uncompressedSize: Int64(header.velvetU32(22) ?? 0),
                localHeaderOffset: offset,
                externalAttributes: 0,
                versionMadeBy: 0))
            offset += 30 + Int64(nameLength) + Int64(extraLength)
                + compressed
        }
        guard !entries.isEmpty else {
            throw PackError.invalidZip("no zip entries found")
        }
        return entries
    }
}

// MARK: - Decoding and value helpers

fileprivate extension KeyedDecodingContainer {
    /// Partial decode: missing or wrong-typed values
    /// fall back instead of failing the whole config.
    func velvetValue<T: Decodable>(
        _ type: T.Type, forKey key: Key, default fallback: T
    ) -> T {
        ((try? decodeIfPresent(type, forKey: key)) ?? nil) ?? fallback
    }

    func velvetOptional<T: Decodable>(
        _ type: T.Type, forKey key: Key
    ) -> T? {
        ((try? decodeIfPresent(type, forKey: key)) ?? nil) ?? nil
    }
}

private func velvetFinite(_ value: Float, fallback: Float) -> Float {
    value.isFinite ? value : fallback
}

private func velvetClamp(_ value: Float, _ low: Float, _ high: Float) -> Float {
    guard value.isFinite else { return low }
    return min(high, max(low, value))
}

private func velvetRGB(_ values: [Float], fallback: [Float]) -> [Float] {
    (0..<3).map { index in
        let value = index < values.count ? values[index] : fallback[index]
        return velvetClamp(value, 0, 1)
    }
}

private func velvetVec3(_ values: [Float], fallback: [Float]) -> [Float] {
    let padded = (0..<3).map { index in
        velvetFinite(index < values.count ? values[index] : fallback[index],
                     fallback: fallback[index])
    }
    let length = sqrt(padded.reduce(Float(0)) { $0 + $1 * $1 })
    guard length > 0.0001 else { return fallback }
    return padded.map { $0 / length }
}

extension Data {
    fileprivate func velvetU16(_ offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= count else { return nil }
        return UInt16(self[offset]) | UInt16(self[offset + 1]) << 8
    }

    fileprivate func velvetU32(_ offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= count else { return nil }
        return UInt32(self[offset])
            | UInt32(self[offset + 1]) << 8
            | UInt32(self[offset + 2]) << 16
            | UInt32(self[offset + 3]) << 24
    }

    fileprivate func velvetU64(_ offset: Int) -> UInt64? {
        guard offset >= 0, offset + 8 <= count else { return nil }
        var value: UInt64 = 0
        for index in 0..<8 {
            value |= UInt64(self[offset + index]) << UInt64(index * 8)
        }
        return value
    }
}

/// Incremental CRC32 (IEEE) for zip entry checks.
private struct CRC32 {
    private static let table: [UInt32] = (0..<256).map { seed in
        var crc = UInt32(seed)
        for _ in 0..<8 {
            crc = crc & 1 != 0 ? 0xEDB88320 ^ (crc >> 1) : crc >> 1
        }
        return crc
    }

    private var state: UInt32 = 0xFFFF_FFFF
    var value: UInt32 { state ^ 0xFFFF_FFFF }

    mutating func update(_ data: Data) {
        for byte in data {
            let index = Int((state ^ UInt32(byte)) & 0xFF)
            state = Self.table[index] ^ (state >> 8)
        }
    }
}
