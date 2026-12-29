//
//  GLBDecoder.swift
//  Velvet Club
//
//  Pure-Swift glTF 2.0 binary (.glb) decoder tailored for Google
//  Photorealistic 3D Tiles streamed live into iOS 26 RealityKit.
//
//  All ECEF -> local Miami ENU coordinate math runs in 64-bit Double
//  precision before subtracting the Miami origin so vertices never
//  suffer float32 planetary-scale quantization jitter.
//

import CoreGraphics
import Foundation
import ImageIO
import RealityKit
import UIKit
import simd

/// WGS84 geodetic origin anchoring Velvet Club (0, 0, 0) to real
/// Downtown Miami (25.7745 N, 80.1875 W) in right-handed local axes:
/// +X = East, +Y = Up, +Z = South (-North).
struct MiamiGeoOrigin: Sendable {
    let latitudeDeg: Double
    let longitudeDeg: Double
    let ellipsoidalHeightMeters: Double
    let originECEF: SIMD3<Double>
    let east: SIMD3<Double>
    let north: SIMD3<Double>
    let up: SIMD3<Double>

    /// Default Downtown Miami origin. In Miami the EGM96 geoid sits
    /// ~26.2 m below the WGS84 ellipsoid, so Biscayne Blvd asphalt
    /// (~2 m above mean sea level) sits near -24.2 m ellipsoidal.
    static let downtownMiami = MiamiGeoOrigin(
        latitudeDeg: 25.7745,
        longitudeDeg: -80.1875,
        ellipsoidalHeightMeters: -24.2)

    init(latitudeDeg: Double, longitudeDeg: Double, ellipsoidalHeightMeters: Double) {
        self.latitudeDeg = latitudeDeg
        self.longitudeDeg = longitudeDeg
        self.ellipsoidalHeightMeters = ellipsoidalHeightMeters

        let lat = latitudeDeg * .pi / 180.0
        let lon = longitudeDeg * .pi / 180.0
        let sinLat = sin(lat)
        let cosLat = cos(lat)
        let sinLon = sin(lon)
        let cosLon = cos(lon)

        let a = 6_378_137.0
        let e2 = 0.006694379990141316996
        let n = a / sqrt(1.0 - e2 * sinLat * sinLat)
        let x = (n + ellipsoidalHeightMeters) * cosLat * cosLon
        let y = (n + ellipsoidalHeightMeters) * cosLat * sinLon
        let z = (n * (1.0 - e2) + ellipsoidalHeightMeters) * sinLat

        self.originECEF = SIMD3<Double>(x, y, z)
        self.east = SIMD3<Double>(-sinLon, cosLon, 0.0)
        self.north = SIMD3<Double>(-sinLat * cosLon, -sinLat * sinLon, cosLat)
        self.up = SIMD3<Double>(cosLat * cosLon, cosLat * sinLon, sinLat)
    }

    func ecefToWorld(_ ecef: SIMD3<Double>) -> SIMD3<Float> {
        let d = ecef - originECEF
        return SIMD3<Float>(
            Float(simd_dot(d, east)),
            Float(simd_dot(d, up)),
            Float(-simd_dot(d, north)))
    }

    func ecefVectorToWorld(_ v: SIMD3<Double>) -> SIMD3<Float> {
        SIMD3<Float>(
            Float(simd_dot(v, east)),
            Float(simd_dot(v, up)),
            Float(-simd_dot(v, north)))
    }

    func worldToECEF(_ world: SIMD3<Float>) -> SIMD3<Double> {
        originECEF
            + east * Double(world.x)
            + up * Double(world.y)
            - north * Double(world.z)
    }
}

/// CPU-decoded glTF primitive ready to upload to RealityKit on MainActor.
struct DecodedGLBPart: Sendable {
    let positions: [SIMD3<Float>]
    let normals: [SIMD3<Float>]
    let uvs: [SIMD2<Float>]
    let indices: [UInt32]
    let textureBytes: Data?
    let textureFileExtension: String
    let baseColorRGBA: SIMD4<Float>
}

struct DecodedGLBTile: Sendable {
    let parts: [DecodedGLBPart]
    let copyright: String?
    let minWorldY: Float
    let boundsMin: SIMD3<Float>
    let boundsMax: SIMD3<Float>
    /// 15th-percentile ground vertex Y near world origin (0, 0) if this tile
    /// overlaps spawn, used to auto-align Google's real Biscayne Blvd to Y = 0.
    let spawnGroundY: Float?
}

/// Thread-safe Architecture 1 clipping mask used off-MainActor during GLB
/// decoding to surgically remove melted aerial-scan road asphalt, pancake
/// cars, and low bush/curb blobs along real-GPS Miami road corridors
/// while keeping 100% of real Miami skyscrapers solid and unbroken.
struct GLBRoadClipMask: Sendable {
    let corridors: [CityRoadPolyline]
    let sidewalkPad: Float
    let maxRoadClipY: Float

    static let miamiDefault: GLBRoadClipMask = GLBRoadClipMask(
        corridors: CityMap.roadPolylines,
        sidewalkPad: 14.0,
        maxRoadClipY: 16.5)

    func shouldClip(x: Float, y: Float, z: Float) -> Bool {
        guard y <= maxRoadClipY else { return false }
        for poly in corridors where poly.bounds.contains(x: x, z: z) {
            if poly.distanceToCenterline(x: x, z: z) <= poly.halfWidth + sidewalkPad {
                return true
            }
        }
        return false
    }
}

/// Pure-Swift glTF 2.0 binary (.glb) parser (no external dependencies).
enum GLBDecoder {

    private static let glbMagic: UInt32 = 0x46546C67 // "glTF"
    private static let jsonChunkType: UInt32 = 0x4E4F534A // "JSON"
    private static let binChunkType: UInt32 = 0x004E4942 // "BIN\0"

    /// OGC 3D Tiles 1.0 Y-up glTF to Z-up ECEF rotation:
    /// (x, y, z)_gltf -> (x, -z, y)_ecef.
    private static let yUpToZUp = simd_double4x4(
        SIMD4<Double>(1, 0, 0, 0),
        SIMD4<Double>(0, 0, 1, 0),
        SIMD4<Double>(0, -1, 0, 0),
        SIMD4<Double>(0, 0, 0, 1))

    static func decode(
        glbData: Data,
        tileTransform: simd_double4x4 = matrix_identity_double4x4,
        origin: MiamiGeoOrigin = .downtownMiami,
        applyYUpToZUp: Bool = true,
        clipMask: GLBRoadClipMask? = nil
    ) -> DecodedGLBTile? {
        guard glbData.count >= 20 else { return nil }
        guard readUInt32(glbData, at: 0) == glbMagic else { return nil }
        let version = readUInt32(glbData, at: 4)
        guard version == 2 else { return nil }

        var jsonData: Data?
        var binData = Data()
        var offset = 12
        while offset + 8 <= glbData.count {
            let chunkLen = Int(readUInt32(glbData, at: offset))
            let chunkType = readUInt32(glbData, at: offset + 4)
            let dataStart = offset + 8
            let dataEnd = dataStart + chunkLen
            guard chunkLen >= 0, dataEnd <= glbData.count else { break }
            if chunkType == jsonChunkType {
                jsonData = glbData.subdata(in: dataStart..<dataEnd)
            } else if chunkType == binChunkType {
                binData = glbData.subdata(in: dataStart..<dataEnd)
            }
            offset = dataEnd
        }

        guard let jsonBytes = jsonData,
              let rootObj = (try? JSONSerialization.jsonObject(with: jsonBytes)) as? [String: Any]
        else { return nil }

        let asset = rootObj["asset"] as? [String: Any]
        let copyright = asset?["copyright"] as? String

        let bufferViews = rootObj["bufferViews"] as? [[String: Any]] ?? []
        let accessors = rootObj["accessors"] as? [[String: Any]] ?? []
        let meshes = rootObj["meshes"] as? [[String: Any]] ?? []
        let nodes = rootObj["nodes"] as? [[String: Any]] ?? []
        let materials = rootObj["materials"] as? [[String: Any]] ?? []
        let textures = rootObj["textures"] as? [[String: Any]] ?? []
        let images = rootObj["images"] as? [[String: Any]] ?? []
        let scenes = rootObj["scenes"] as? [[String: Any]] ?? []

        // Optional CESIUM_RTC center offset in ECEF meters
        var rtcCenter = SIMD3<Double>(0, 0, 0)
        if let exts = rootObj["extensions"] as? [String: Any],
           let rtc = exts["CESIUM_RTC"] as? [String: Any],
           let c = rtc["center"] as? [NSNumber], c.count >= 3 {
            rtcCenter = SIMD3<Double>(c[0].doubleValue, c[1].doubleValue, c[2].doubleValue)
        }
        let hasRTC = simd_length_squared(rtcCenter) > 1.0

        // Collect all root node indices to traverse
        var rootNodeIndices: [Int] = []
        if let sceneIdx = rootObj["scene"] as? Int, sceneIdx >= 0, sceneIdx < scenes.count,
           let list = scenes[sceneIdx]["nodes"] as? [Int] {
            rootNodeIndices = list
        } else if let firstScene = scenes.first, let list = firstScene["nodes"] as? [Int] {
            rootNodeIndices = list
        } else if !nodes.isEmpty {
            rootNodeIndices = Array(0..<nodes.count)
        }

        let upMatrix = applyYUpToZUp ? yUpToZUp : matrix_identity_double4x4
        let baseMatrix = simd_mul(tileTransform, upMatrix)

        var decodedParts: [DecodedGLBPart] = []
        var minY: Float = .greatestFiniteMagnitude
        var bMin = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var bMax = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        var spawnYSamples: [Float] = []

        func visitNode(_ nodeIndex: Int, parentMatrix: simd_double4x4) {
            guard nodeIndex >= 0 && nodeIndex < nodes.count else { return }
            let node = nodes[nodeIndex]
            let localMatrix = parseNodeMatrix(node)
            let worldNodeMatrix = simd_mul(parentMatrix, localMatrix)

            if let meshIdx = node["mesh"] as? Int, meshIdx >= 0 && meshIdx < meshes.count {
                let mesh = meshes[meshIdx]
                let primitives = mesh["primitives"] as? [[String: Any]] ?? []
                for prim in primitives {
                    let mode = (prim["mode"] as? Int) ?? 4
                    guard mode == 4 else { continue } // TRIANGLES only
                    guard let attrs = prim["attributes"] as? [String: Any],
                          let posAccessorIdx = attrs["POSITION"] as? Int,
                          let rawPositions = readVec3Accessor(
                            index: posAccessorIdx, accessors: accessors,
                            bufferViews: bufferViews, bin: binData),
                          !rawPositions.isEmpty
                    else { continue }

                    var worldPositions: [SIMD3<Float>] = []
                    worldPositions.reserveCapacity(rawPositions.count)
                    for p in rawPositions {
                        let v4 = simd_mul(worldNodeMatrix, SIMD4<Double>(p.x, p.y, p.z, 1.0))
                        var ecef = SIMD3<Double>(v4.x, v4.y, v4.z)
                        if hasRTC { ecef += rtcCenter }
                        let wp = origin.ecefToWorld(ecef)
                        worldPositions.append(wp)
                        if wp.y < minY { minY = wp.y }
                        bMin = simd_min(bMin, wp)
                        bMax = simd_max(bMax, wp)
                        if abs(wp.x) < 22.0 && abs(wp.z) < 22.0
                            && wp.y > -20.0 && wp.y < 15.0
                            && spawnYSamples.count < 512 {
                            spawnYSamples.append(wp.y)
                        }
                    }

                    var indices: [UInt32] = []
                    if let idxAccessor = prim["indices"] as? Int,
                       let read = readIndicesAccessor(
                        index: idxAccessor, accessors: accessors,
                        bufferViews: bufferViews, bin: binData) {
                        indices = read
                    } else {
                        indices = (0..<UInt32(worldPositions.count)).map { $0 }
                    }
                    if let clipMask, indices.count >= 3 {
                        var kept: [UInt32] = []
                        kept.reserveCapacity(indices.count)
                        let posCount = worldPositions.count
                        var ti = 0
                        while ti + 2 < indices.count {
                            let i0 = Int(indices[ti])
                            let i1 = Int(indices[ti + 1])
                            let i2 = Int(indices[ti + 2])
                            if i0 < posCount && i1 < posCount && i2 < posCount {
                                let c = (worldPositions[i0] + worldPositions[i1] + worldPositions[i2]) * (1.0 / 3.0)
                                if !clipMask.shouldClip(x: c.x, y: c.y, z: c.z) {
                                    kept.append(indices[ti])
                                    kept.append(indices[ti + 1])
                                    kept.append(indices[ti + 2])
                                }
                            }
                            ti += 3
                        }
                        indices = kept
                    }
                    guard indices.count >= 3 else { continue }

                    var uvs: [SIMD2<Float>] = []
                    if let uvAccessorIdx = attrs["TEXCOORD_0"] as? Int,
                       let readUV = readVec2Accessor(
                        index: uvAccessorIdx, accessors: accessors,
                        bufferViews: bufferViews, bin: binData),
                       readUV.count == worldPositions.count {
                        uvs = readUV.map { SIMD2<Float>($0.x, 1.0 - $0.y) }
                    } else {
                        uvs = [SIMD2<Float>](repeating: .zero, count: worldPositions.count)
                    }

                    var normals: [SIMD3<Float>]
                    if let normAccessorIdx = attrs["NORMAL"] as? Int,
                       let rawNormals = readVec3Accessor(
                        index: normAccessorIdx, accessors: accessors,
                        bufferViews: bufferViews, bin: binData),
                       rawNormals.count == worldPositions.count {
                        normals = rawNormals.map { n in
                            let n4 = simd_mul(worldNodeMatrix, SIMD4<Double>(n.x, n.y, n.z, 0.0))
                            let wn = origin.ecefVectorToWorld(SIMD3<Double>(n4.x, n4.y, n4.z))
                            let len = simd_length(wn)
                            return len > 0.0001 ? wn / len : SIMD3<Float>(0, 1, 0)
                        }
                    } else {
                        normals = computeVertexNormals(positions: worldPositions, indices: indices)
                    }

                    // Material & embedded baseColor texture
                    var baseColor = SIMD4<Float>(1, 1, 1, 1)
                    var texBytes: Data?
                    var texExt = "jpg"
                    if let matIdx = prim["material"] as? Int,
                       matIdx >= 0 && matIdx < materials.count {
                        let mat = materials[matIdx]
                        if let pbr = mat["pbrMetallicRoughness"] as? [String: Any] {
                            if let factor = pbr["baseColorFactor"] as? [NSNumber], factor.count >= 4 {
                                baseColor = SIMD4<Float>(
                                    factor[0].floatValue,
                                    factor[1].floatValue,
                                    factor[2].floatValue,
                                    factor[3].floatValue)
                            }
                            if let texInfo = pbr["baseColorTexture"] as? [String: Any],
                               let texIdx = texInfo["index"] as? Int,
                               texIdx >= 0 && texIdx < textures.count,
                               let imgIdx = textures[texIdx]["source"] as? Int,
                               imgIdx >= 0 && imgIdx < images.count {
                                let img = images[imgIdx]
                                let mime = (img["mimeType"] as? String ?? "image/jpeg").lowercased()
                                if let bvIdx = img["bufferView"] as? Int,
                                   bvIdx >= 0 && bvIdx < bufferViews.count,
                                   let rawImg = sliceBufferView(bufferViews[bvIdx], bin: binData) {
                                    if mime.contains("png") {
                                        texBytes = rawImg
                                        texExt = "png"
                                    } else if mime.contains("jpeg") || mime.contains("jpg") {
                                        texBytes = rawImg
                                        texExt = "jpg"
                                    } else if let uiImg = UIImage(data: rawImg),
                                              let jpg = uiImg.jpegData(compressionQuality: 0.86) {
                                        // Transcode WebP/other image format cleanly to JPEG
                                        texBytes = jpg
                                        texExt = "jpg"
                                    }
                                }
                            }
                        }
                    }

                    decodedParts.append(DecodedGLBPart(
                        positions: worldPositions,
                        normals: normals,
                        uvs: uvs,
                        indices: indices,
                        textureBytes: texBytes,
                        textureFileExtension: texExt,
                        baseColorRGBA: baseColor))
                }
            }

            if let children = node["children"] as? [Int] {
                for child in children {
                    visitNode(child, parentMatrix: worldNodeMatrix)
                }
            }
        }

        for r in rootNodeIndices {
            visitNode(r, parentMatrix: baseMatrix)
        }

        guard !decodedParts.isEmpty else { return nil }
        var spawnGroundY: Float? = nil
        if spawnYSamples.count >= 12 {
            spawnYSamples.sort()
            let idx = max(0, min(spawnYSamples.count - 1, spawnYSamples.count * 15 / 100))
            spawnGroundY = spawnYSamples[idx]
        }
        return DecodedGLBTile(
            parts: decodedParts,
            copyright: copyright,
            minWorldY: minY.isFinite ? minY : 0,
            boundsMin: bMin,
            boundsMax: bMax,
            spawnGroundY: spawnGroundY)
    }

    /// Builds a RealityKit Entity from a CPU-decoded GLB tile on MainActor.
    @MainActor
    static func buildEntity(
        from decoded: DecodedGLBTile,
        name: String,
        tintColor: UIColor = .white
    ) -> Entity {
        let holder = Entity()
        holder.name = name

        for (partIndex, part) in decoded.parts.enumerated() {
            var descriptor = MeshDescriptor(name: "\(name)_p\(partIndex)")
            descriptor.positions = MeshBuffers.Positions(part.positions)
            descriptor.normals = MeshBuffers.Normals(part.normals)
            descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(part.uvs)
            descriptor.primitives = .triangles(part.indices)

            guard let mesh = try? MeshResource.generate(from: [descriptor]) else {
                continue
            }

            var material = UnlitMaterial()
            if let texData = part.textureBytes,
               let tex = loadTexture(data: texData, ext: part.textureFileExtension, name: "\(name)_t\(partIndex)") {
                material.color = .init(tint: tintColor, texture: .init(tex))
            } else {
                let c = part.baseColorRGBA
                material.color = .init(tint: UIColor(
                    red: CGFloat(c.x),
                    green: CGFloat(c.y),
                    blue: CGFloat(c.z),
                    alpha: CGFloat(c.w)))
            }

            let model = ModelEntity(mesh: mesh, materials: [material])
            model.name = "\(name)_m\(partIndex)"
            holder.addChild(model)
        }
        return holder
    }

    @MainActor
    private static func loadTexture(data: Data, ext: String, name: String) -> TextureResource? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("vc-3dt-\(UUID().uuidString)")
            .appendingPathExtension(ext)
        do {
            try data.write(to: url, options: .atomic)
            defer { try? FileManager.default.removeItem(at: url) }
            return try TextureResource.load(
                contentsOf: url,
                withName: name,
                options: .init(semantic: .color))
        } catch {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
    }

    // MARK: - Matrix & Accessor Helpers

    static func parseColumnMajorMatrix(_ values: [NSNumber]?) -> simd_double4x4 {
        guard let values, values.count >= 16 else { return matrix_identity_double4x4 }
        return simd_double4x4(
            SIMD4<Double>(values[0].doubleValue, values[1].doubleValue, values[2].doubleValue, values[3].doubleValue),
            SIMD4<Double>(values[4].doubleValue, values[5].doubleValue, values[6].doubleValue, values[7].doubleValue),
            SIMD4<Double>(values[8].doubleValue, values[9].doubleValue, values[10].doubleValue, values[11].doubleValue),
            SIMD4<Double>(values[12].doubleValue, values[13].doubleValue, values[14].doubleValue, values[15].doubleValue))
    }

    private static func parseNodeMatrix(_ node: [String: Any]) -> simd_double4x4 {
        if let m = node["matrix"] as? [NSNumber], m.count >= 16 {
            return parseColumnMajorMatrix(m)
        }
        var t = SIMD3<Double>(0, 0, 0)
        if let tr = node["translation"] as? [NSNumber], tr.count >= 3 {
            t = SIMD3<Double>(tr[0].doubleValue, tr[1].doubleValue, tr[2].doubleValue)
        }
        var r = simd_quatd(ix: 0, iy: 0, iz: 0, r: 1)
        if let rot = node["rotation"] as? [NSNumber], rot.count >= 4 {
            r = simd_quatd(
                ix: rot[0].doubleValue,
                iy: rot[1].doubleValue,
                iz: rot[2].doubleValue,
                r: rot[3].doubleValue)
        }
        var s = SIMD3<Double>(1, 1, 1)
        if let sc = node["scale"] as? [NSNumber], sc.count >= 3 {
            s = SIMD3<Double>(sc[0].doubleValue, sc[1].doubleValue, sc[2].doubleValue)
        }
        let rotM = simd_matrix4x4(r)
        let scaleM = simd_double4x4(diagonal: SIMD4<Double>(s.x, s.y, s.z, 1.0))
        var out = simd_mul(rotM, scaleM)
        out.columns.3 = SIMD4<Double>(t.x, t.y, t.z, 1.0)
        return out
    }

    private static func sliceBufferView(_ bv: [String: Any], bin: Data) -> Data? {
        let byteOffset = (bv["byteOffset"] as? Int) ?? 0
        guard let byteLength = bv["byteLength"] as? Int,
              byteOffset >= 0, byteLength >= 0,
              byteOffset + byteLength <= bin.count else { return nil }
        return bin.subdata(in: byteOffset..<(byteOffset + byteLength))
    }

    private static func readVec3Accessor(
        index: Int,
        accessors: [[String: Any]],
        bufferViews: [[String: Any]],
        bin: Data
    ) -> [SIMD3<Double>]? {
        guard index >= 0 && index < accessors.count else { return nil }
        let acc = accessors[index]
        guard let bvIdx = acc["bufferView"] as? Int,
              bvIdx >= 0 && bvIdx < bufferViews.count,
              let count = acc["count"] as? Int, count > 0,
              let compType = acc["componentType"] as? Int else { return nil }
        let bv = bufferViews[bvIdx]
        let baseOffset = ((bv["byteOffset"] as? Int) ?? 0) + ((acc["byteOffset"] as? Int) ?? 0)
        let normalized = (acc["normalized"] as? Bool) ?? false
        let compSize = componentByteSize(compType)
        guard compSize > 0 else { return nil }
        let stride = max(compSize * 3, (bv["byteStride"] as? Int) ?? (compSize * 3))
        guard baseOffset >= 0, baseOffset + (count - 1) * stride + compSize * 3 <= bin.count else {
            return nil
        }

        var result: [SIMD3<Double>] = []
        result.reserveCapacity(count)
        for i in 0..<count {
            let off = baseOffset + i * stride
            let x = readComponentDouble(bin, at: off, type: compType, normalized: normalized)
            let y = readComponentDouble(bin, at: off + compSize, type: compType, normalized: normalized)
            let z = readComponentDouble(bin, at: off + compSize * 2, type: compType, normalized: normalized)
            result.append(SIMD3<Double>(x, y, z))
        }
        return result
    }

    private static func readVec2Accessor(
        index: Int,
        accessors: [[String: Any]],
        bufferViews: [[String: Any]],
        bin: Data
    ) -> [SIMD2<Float>]? {
        guard index >= 0 && index < accessors.count else { return nil }
        let acc = accessors[index]
        guard let bvIdx = acc["bufferView"] as? Int,
              bvIdx >= 0 && bvIdx < bufferViews.count,
              let count = acc["count"] as? Int, count > 0,
              let compType = acc["componentType"] as? Int else { return nil }
        let bv = bufferViews[bvIdx]
        let baseOffset = ((bv["byteOffset"] as? Int) ?? 0) + ((acc["byteOffset"] as? Int) ?? 0)
        let normalized = (acc["normalized"] as? Bool) ?? false
        let compSize = componentByteSize(compType)
        guard compSize > 0 else { return nil }
        let stride = max(compSize * 2, (bv["byteStride"] as? Int) ?? (compSize * 2))
        guard baseOffset >= 0, baseOffset + (count - 1) * stride + compSize * 2 <= bin.count else {
            return nil
        }

        var result: [SIMD2<Float>] = []
        result.reserveCapacity(count)
        for i in 0..<count {
            let off = baseOffset + i * stride
            let u = Float(readComponentDouble(bin, at: off, type: compType, normalized: normalized))
            let v = Float(readComponentDouble(bin, at: off + compSize, type: compType, normalized: normalized))
            result.append(SIMD2<Float>(u, v))
        }
        return result
    }

    private static func readIndicesAccessor(
        index: Int,
        accessors: [[String: Any]],
        bufferViews: [[String: Any]],
        bin: Data
    ) -> [UInt32]? {
        guard index >= 0 && index < accessors.count else { return nil }
        let acc = accessors[index]
        guard let bvIdx = acc["bufferView"] as? Int,
              bvIdx >= 0 && bvIdx < bufferViews.count,
              let count = acc["count"] as? Int, count > 0,
              let compType = acc["componentType"] as? Int else { return nil }
        let bv = bufferViews[bvIdx]
        let baseOffset = ((bv["byteOffset"] as? Int) ?? 0) + ((acc["byteOffset"] as? Int) ?? 0)
        let compSize = componentByteSize(compType)
        guard compSize > 0 else { return nil }
        let stride = max(compSize, (bv["byteStride"] as? Int) ?? compSize)
        guard baseOffset >= 0, baseOffset + (count - 1) * stride + compSize <= bin.count else {
            return nil
        }

        var result: [UInt32] = []
        result.reserveCapacity(count)
        for i in 0..<count {
            let off = baseOffset + i * stride
            switch compType {
            case 5121: result.append(UInt32(bin[off]))
            case 5123: result.append(UInt32(readUInt16(bin, at: off)))
            case 5125: result.append(readUInt32(bin, at: off))
            default: return nil
            }
        }
        return result
    }

    private static func computeVertexNormals(
        positions: [SIMD3<Float>],
        indices: [UInt32]
    ) -> [SIMD3<Float>] {
        var acc = [SIMD3<Float>](repeating: .zero, count: positions.count)
        var i = 0
        while i + 2 < indices.count {
            let a = Int(indices[i])
            let b = Int(indices[i + 1])
            let c = Int(indices[i + 2])
            if a < positions.count && b < positions.count && c < positions.count {
                let n = simd_cross(positions[b] - positions[a], positions[c] - positions[a])
                acc[a] += n
                acc[b] += n
                acc[c] += n
            }
            i += 3
        }
        return acc.map { n in
            let len = simd_length(n)
            return len > 0.0001 ? n / len : SIMD3<Float>(0, 1, 0)
        }
    }

    private static func componentByteSize(_ compType: Int) -> Int {
        switch compType {
        case 5120, 5121: return 1 // BYTE, UNSIGNED_BYTE
        case 5122, 5123: return 2 // SHORT, UNSIGNED_SHORT
        case 5125, 5126: return 4 // UNSIGNED_INT, FLOAT
        default: return 0
        }
    }

    private static func readComponentDouble(
        _ data: Data, at offset: Int, type: Int, normalized: Bool
    ) -> Double {
        switch type {
        case 5126:
            return Double(readFloat32(data, at: offset))
        case 5120:
            let v = Int8(bitPattern: data[offset])
            return normalized ? max(-1.0, Double(v) / 127.0) : Double(v)
        case 5121:
            let v = data[offset]
            return normalized ? Double(v) / 255.0 : Double(v)
        case 5122:
            let v = Int16(bitPattern: readUInt16(data, at: offset))
            return normalized ? max(-1.0, Double(v) / 32767.0) : Double(v)
        case 5123:
            let v = readUInt16(data, at: offset)
            return normalized ? Double(v) / 65535.0 : Double(v)
        case 5125:
            return Double(readUInt32(data, at: offset))
        default:
            return 0
        }
    }

    private static func readUInt16(_ data: Data, at offset: Int) -> UInt16 {
        let b0 = UInt16(data[offset])
        let b1 = UInt16(data[offset + 1])
        return b0 | (b1 << 8)
    }

    private static func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
        let b0 = UInt32(data[offset])
        let b1 = UInt32(data[offset + 1])
        let b2 = UInt32(data[offset + 2])
        let b3 = UInt32(data[offset + 3])
        return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
    }

    private static func readFloat32(_ data: Data, at offset: Int) -> Float {
        Float(bitPattern: readUInt32(data, at: offset))
    }
}
