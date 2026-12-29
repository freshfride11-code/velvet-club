//
//  CityChunkStreamer.swift
//  Velvet City
//
//  Sims-mobile 80 m chunk streaming for the expanded
//  districts. RealityKit occlusion culling needs iOS 27
//  and this game targets iOS 26, so chunks attach and
//  detach explicitly. Active chunk plus neighbours keep
//  full detail, the next ring is cheap shells, far
//  distance is skyline plus dusk haze. At most one
//  chunk loads per frame, gated by MemoryBudget and
//  thermal state. Mesh and material instances are
//  shared so Medium stays inside the RAM budget.
//

import Foundation
import RealityKit
import UIKit
import simd

enum CityChunkLOD: Int, Sendable {
    case unloaded = 0
    case skyline = 1
    case shell = 2
    case full = 3
}

@MainActor
final class CityMeshBank {

    private var boxes: [String: MeshResource] = [:]
    private var planes: [String: MeshResource] = [:]
    private var cylinders: [String: MeshResource] = [:]

    let asphalt: PhysicallyBasedMaterial
    let sidewalk: PhysicallyBasedMaterial
    let facadeWarm: PhysicallyBasedMaterial
    let facadeCool: PhysicallyBasedMaterial
    let facadeBrick: PhysicallyBasedMaterial
    let windowGlow: PhysicallyBasedMaterial
    let neonPink: PhysicallyBasedMaterial
    let neonGold: PhysicallyBasedMaterial
    let neonCyan: PhysicallyBasedMaterial
    let neonPurple: PhysicallyBasedMaterial
    let signalRed: PhysicallyBasedMaterial
    let signalYellow: PhysicallyBasedMaterial
    let signalGreen: PhysicallyBasedMaterial
    let coneOrange: PhysicallyBasedMaterial
    let lampGlow: PhysicallyBasedMaterial
    let foliage: PhysicallyBasedMaterial
    let bark: PhysicallyBasedMaterial
    let metal: PhysicallyBasedMaterial
    let water: PhysicallyBasedMaterial
    let mural: PhysicallyBasedMaterial
    let railing: PhysicallyBasedMaterial
    let plazaStone: PhysicallyBasedMaterial
    let sand: PhysicallyBasedMaterial
    let grass: PhysicallyBasedMaterial
    let lotPad: PhysicallyBasedMaterial
    let curb: PhysicallyBasedMaterial
    let lanePaint: PhysicallyBasedMaterial
    let yellowPaint: PhysicallyBasedMaterial
    let facadePastel: PhysicallyBasedMaterial
    let facadeGlass: PhysicallyBasedMaterial
    // Optional additions, nothing existing renamed:
    // stucco is the untinted Miami stucco PBR set and
    // boardwalk the beach boardwalk planks, for any
    // builder that wants them by name. The facade,
    // sand and sidewalk fields above already carry
    // the same pack textures tinted, so no caller has
    // to change to get the new look.
    let stucco: PhysicallyBasedMaterial
    let boardwalk: PhysicallyBasedMaterial
    let storefront: PhysicallyBasedMaterial
    let redCarpet: PhysicallyBasedMaterial
    let pergola: PhysicallyBasedMaterial
    let haze: UnlitMaterial

    init() {
        // Miami golden hour PBR sets from the pack
        // (textures/tex-miami-*-color|normal|rough).
        // Every slot falls back to the older texture
        // name, then to the flat material this bank
        // always shipped, so a pack without the new
        // PNGs renders exactly as before.
        // Wet road: roughness texture scaled down and
        // a thin clearcoat film, so neon and the low
        // sun smear across the asphalt like the reel.
        asphalt = Self.texturedPBR(
            colorNames: ["tex-miami-asphalt-color",
                         "tex-asphalt-color"],
            roughnessNames: ["tex-miami-asphalt-rough",
                             "tex-miami-asphalt-roughness",
                             "tex-asphalt-rough"],
            normalNames: ["tex-miami-asphalt-normal",
                          "tex-asphalt-normal"],
            fallbackColor: UIColor(red: 0.20, green: 0.21, blue: 0.23, alpha: 1),
            fallbackRoughness: Float(VelvetPackStore.number("road.roughness", 0.34)),
            metallic: Float(VelvetPackStore.number("road.metallic", 0.04)),
            roughnessScale: Float(VelvetPackStore.number("road.wetRoughnessScale", 0.85)),
            clearcoat: Float(VelvetPackStore.number("road.wetClearcoat", 0.58)),
            clearcoatRoughness: Float(VelvetPackStore.number("road.wetClearcoatRoughness", 0.14)))
        sidewalk = Self.texturedPBR(
            colorNames: ["tex-miami-sidewalk-color",
                         "tex-sidewalk-color"],
            roughnessNames: ["tex-miami-sidewalk-rough",
                             "tex-miami-sidewalk-roughness",
                             "tex-sidewalk-rough"],
            normalNames: ["tex-miami-sidewalk-normal",
                          "tex-sidewalk-normal"],
            fallbackColor: UIColor(red: 0.85, green: 0.83, blue: 0.79, alpha: 1),
            fallbackRoughness: Float(VelvetPackStore.number("sidewalk.roughness", 0.66)),
            metallic: 0.0,
            tint: UIColor(red: 1.0, green: 0.98, blue: 0.94, alpha: 1),
            roughnessScale: Float(VelvetPackStore.number("sidewalk.roughnessScale", 0.9)))
        // Art Deco stucco relief on every facade
        // flavour. The texture carries the plaster
        // grain and normal detail, the near-white
        // tint keeps each facade its own pastel.
        facadeWarm = Self.stuccoPBR(
            tint: UIColor(red: 1.0, green: 0.93, blue: 0.84, alpha: 1),
            fallbackColor: UIColor(red: 0.94, green: 0.86, blue: 0.78, alpha: 1),
            fallbackRoughness: 0.62)
        facadeCool = Self.stuccoPBR(
            tint: UIColor(red: 0.92, green: 0.96, blue: 1.0, alpha: 1),
            fallbackColor: UIColor(red: 0.90, green: 0.93, blue: 0.96, alpha: 1),
            fallbackRoughness: 0.56)
        facadeBrick = Self.stuccoPBR(
            tint: UIColor(red: 0.97, green: 0.80, blue: 0.72, alpha: 1),
            fallbackColor: UIColor(red: 0.92, green: 0.76, blue: 0.70, alpha: 1),
            fallbackRoughness: 0.66)
        facadePastel = Self.stuccoPBR(
            tint: UIColor(red: 1.0, green: 0.88, blue: 0.90, alpha: 1),
            fallbackColor: UIColor(red: 0.96, green: 0.86, blue: 0.88, alpha: 1),
            fallbackRoughness: 0.58)
        stucco = Self.stuccoPBR(
            tint: .white,
            fallbackColor: UIColor(red: 0.94, green: 0.90, blue: 0.84, alpha: 1),
            fallbackRoughness: 0.62)
        boardwalk = Self.texturedPBR(
            colorNames: ["tex-miami-boardwalk-color",
                         "tex-boardwalk-color"],
            roughnessNames: ["tex-miami-boardwalk-rough",
                             "tex-miami-boardwalk-roughness",
                             "tex-boardwalk-rough"],
            normalNames: ["tex-miami-boardwalk-normal",
                          "tex-boardwalk-normal"],
            fallbackColor: UIColor(red: 0.62, green: 0.48, blue: 0.34, alpha: 1),
            fallbackRoughness: Float(VelvetPackStore.number("boardwalk.roughness", 0.72)),
            metallic: 0.0,
            tint: UIColor(red: 1.0, green: 0.96, blue: 0.90, alpha: 1))
        facadeGlass = Self.pbr(
            UIColor(red: 0.42, green: 0.64, blue: 0.78, alpha: 1),
            roughness: 0.06, metallic: 0.62,
            clearcoat: 0.90, clearcoatRoughness: 0.05)
        // Storefront glass with a lit interior behind
        // it: clearcoat sheen plus a low warm emissive
        // so Ocean Drive frontages glow at dusk.
        storefront = Self.interiorGlowPBR(
            fallbackColor: UIColor(red: 0.24, green: 0.34, blue: 0.42, alpha: 1),
            roughness: 0.16,
            metallic: 0.10,
            emissive: UIColor(red: 1.0, green: 0.78, blue: 0.48, alpha: 1),
            glow: Float(VelvetPackStore.number("stream.storefrontGlow", 0.55)))
        sand = Self.texturedPBR(
            colorNames: ["tex-miami-sand-color",
                         "tex-sand-color"],
            roughnessNames: ["tex-miami-sand-rough",
                             "tex-miami-sand-roughness",
                             "tex-sand-rough"],
            normalNames: ["tex-miami-sand-normal",
                          "tex-sand-normal"],
            fallbackColor: UIColor(red: 0.93, green: 0.88, blue: 0.76, alpha: 1),
            fallbackRoughness: Float(VelvetPackStore.number("sand.roughness", 0.88)),
            metallic: 0.0,
            tint: UIColor(red: 1.0, green: 0.97, blue: 0.90, alpha: 1))
        grass = Self.texturedPBR(
            colorName: "tex-grass-color",
            roughnessName: nil,
            normalName: nil,
            fallbackColor: UIColor(red: 0.24, green: 0.58, blue: 0.24, alpha: 1),
            fallbackRoughness: 0.86,
            metallic: 0.0)
        // Ground pads, curbs and plaza stone share the
        // Miami sidewalk PBR set under their own tints,
        // so paving grain and joints read everywhere
        // instead of flat colour slabs.
        lotPad = Self.sidewalkPBR(
            tint: UIColor(red: 0.92, green: 0.90, blue: 0.86, alpha: 1),
            fallbackColor: UIColor(red: 0.80, green: 0.78, blue: 0.74, alpha: 1),
            fallbackRoughness: 0.78)
        curb = Self.sidewalkPBR(
            tint: UIColor(red: 1.0, green: 0.99, blue: 0.96, alpha: 1),
            fallbackColor: UIColor(red: 0.88, green: 0.87, blue: 0.84, alpha: 1),
            fallbackRoughness: 0.70)
        // Wet lane paint catches the sun and neon:
        // tighter roughness under a clearcoat film.
        lanePaint = Self.pbr(
            UIColor(red: 0.96, green: 0.96, blue: 0.94, alpha: 1),
            roughness: Float(VelvetPackStore.number("road.paintRoughness", 0.38)),
            metallic: 0,
            clearcoat: Float(VelvetPackStore.number("road.paintClearcoat", 0.45)),
            clearcoatRoughness: 0.30)
        yellowPaint = Self.pbr(
            UIColor(red: 0.95, green: 0.76, blue: 0.16, alpha: 1),
            roughness: Float(VelvetPackStore.number("road.paintRoughness", 0.38)),
            metallic: 0,
            clearcoat: Float(VelvetPackStore.number("road.paintClearcoat", 0.45)),
            clearcoatRoughness: 0.30)
        redCarpet = Self.pbr(
            UIColor(red: 0.68, green: 0.08, blue: 0.16, alpha: 1),
            roughness: 0.78, metallic: 0)
        pergola = Self.pbr(
            UIColor(red: 0.92, green: 0.90, blue: 0.86, alpha: 1),
            roughness: 0.65, metallic: 0)
        // Bloom approximation: RealityKit has no bloom
        // pass here, so neon and lit windows run hot
        // enough to clip against the dusk sky and
        // smear in the wet road clearcoat. sky.neonScale
        // was defined in pack config but never read;
        // it now scales every neon in the bank.
        let neonScale = max(0, VelvetPackStore.config.sky.neonScale)
        windowGlow = Self.interiorGlowPBR(
            fallbackColor: UIColor(red: 1.0, green: 0.84, blue: 0.52, alpha: 1),
            roughness: 0.24,
            metallic: 0.0,
            emissive: UIColor(red: 1.0, green: 0.80, blue: 0.46, alpha: 1),
            glow: Float(VelvetPackStore.number("stream.windowGlowIntensity", 1.9)))
        neonPink = Self.emissive(
            UIColor(red: 1.0, green: 0.28, blue: 0.64, alpha: 1),
            glow: Float(VelvetPackStore.number("stream.neonPinkIntensity", 2.8)) * neonScale)
        neonGold = Self.emissive(
            UIColor(red: 0.14, green: 0.92, blue: 0.88, alpha: 1),
            glow: Float(VelvetPackStore.number("stream.neonGoldIntensity", 2.6)) * neonScale)
        neonCyan = Self.emissive(
            UIColor(red: 0.10, green: 0.85, blue: 1.0, alpha: 1),
            glow: Float(VelvetPackStore.number("stream.neonCyanIntensity", 2.8)) * neonScale)
        neonPurple = Self.emissive(
            UIColor(red: 0.62, green: 0.25, blue: 1.0, alpha: 1),
            glow: Float(VelvetPackStore.number("stream.neonPurpleIntensity", 2.8)) * neonScale)
        signalRed = Self.emissive(
            UIColor(red: 1.0, green: 0.12, blue: 0.10, alpha: 1),
            glow: Float(VelvetPackStore.number("strip.signalGlow", 3.2)))
        signalYellow = Self.emissive(
            UIColor(red: 1.0, green: 0.72, blue: 0.10, alpha: 1),
            glow: Float(VelvetPackStore.number("strip.signalGlow", 3.2)))
        signalGreen = Self.emissive(
            UIColor(red: 0.15, green: 1.0, blue: 0.35, alpha: 1),
            glow: Float(VelvetPackStore.number("strip.signalGlow", 3.2)))
        coneOrange = Self.pbr(
            UIColor(red: 0.98, green: 0.42, blue: 0.08, alpha: 1),
            roughness: 0.55, metallic: 0)
        lampGlow = Self.emissive(
            UIColor(red: 1.0, green: 0.88, blue: 0.62, alpha: 1),
            glow: Float(VelvetPackStore.number("stream.lampGlowIntensity", 3.0)))
        // Leaf translucency approximation: a low green
        // emissive stands in for sunlight passing
        // through palm fronds, so crowns glow from
        // inside at golden hour instead of going flat
        // dark against the sky. Optional frond colour
        // and normal maps join in if the pack ships
        // them, flat green if not.
        foliage = Self.foliagePBR()
        bark = Self.pbr(
            UIColor(red: 0.36, green: 0.28, blue: 0.22, alpha: 1),
            roughness: 0.9, metallic: 0)
        metal = Self.pbr(
            UIColor(red: 0.74, green: 0.76, blue: 0.79, alpha: 1),
            roughness: 0.30, metallic: 0.75)
        water = Self.texturedPBR(
            colorName: "tex-water-color",
            roughnessName: nil,
            normalName: "tex-water-normal",
            fallbackColor: UIColor(red: 0.08, green: 0.64, blue: 0.69, alpha: 1),
            fallbackRoughness: 0.12,
            metallic: 0.16)
        mural = Self.texturedPBR(
            colorName: "tex-miami-mural",
            roughnessName: nil,
            normalName: nil,
            fallbackColor: UIColor(red: 0.14, green: 0.72, blue: 0.92, alpha: 1),
            fallbackRoughness: 0.62,
            metallic: 0.0)
        railing = Self.pbr(
            UIColor(red: 0.86, green: 0.87, blue: 0.89, alpha: 1),
            roughness: 0.38, metallic: 0.45)
        plazaStone = Self.sidewalkPBR(
            tint: UIColor(red: 0.98, green: 0.95, blue: 0.88, alpha: 1),
            fallbackColor: UIColor(red: 0.86, green: 0.84, blue: 0.78, alpha: 1),
            fallbackRoughness: 0.62)
        // Miami haze is warm, not blue-grey: peach
        // tint the low sun scatters through.
        var hazeMaterial = UnlitMaterial(
            color: UIColor(red: 0.98, green: 0.76, blue: 0.58, alpha: 1))
        hazeMaterial.blending = .transparent(
            opacity: .init(floatLiteral: Float(VelvetPackStore.number("stream.hazeMaterialOpacity", 0.20))))
        hazeMaterial.opacityThreshold = 0
        hazeMaterial.faceCulling = .none
        hazeMaterial.readsDepth = true
        hazeMaterial.writesDepth = false
        haze = hazeMaterial
    }

    func box(_ size: SIMD3<Float>) -> MeshResource {
        let sx: Float = size.x.isFinite ? max(size.x, 0.01) : 0.01
        let sy: Float = size.y.isFinite ? max(size.y, 0.01) : 0.01
        let sz: Float = size.z.isFinite ? max(size.z, 0.01) : 0.01
        let safe = SIMD3<Float>(sx, sy, sz)
        let key = String(format: "b%.2f_%.2f_%.2f", sx, sy, sz)
        if let cached = boxes[key] { return cached }
        let mesh = MeshResource.generateBox(size: safe)
        boxes[key] = mesh
        return mesh
    }

    func plane(width: Float, depth: Float) -> MeshResource {
        let w: Float = width.isFinite ? max(width, 0.01) : 0.01
        let d: Float = depth.isFinite ? max(depth, 0.01) : 0.01
        let key = String(format: "p%.2f_%.2f", w, d)
        if let cached = planes[key] { return cached }
        let mesh = MeshResource.generatePlane(width: w, depth: d)
        planes[key] = mesh
        return mesh
    }

    func cylinder(height: Float, radius: Float) -> MeshResource {
        let h: Float = height.isFinite ? max(height, 0.01) : 0.01
        let r: Float = radius.isFinite ? max(radius, 0.01) : 0.01
        let key = String(format: "c%.2f_%.2f", h, r)
        if let cached = cylinders[key] { return cached }
        let mesh = MeshResource.generateCylinder(
            height: h, radius: r)
        cylinders[key] = mesh
        return mesh
    }

    func entity(mesh: MeshResource,
                material: RealityKit.Material,
                at position: SIMD3<Float>,
                name: String) -> ModelEntity {
        let entity = ModelEntity(mesh: mesh, materials: [material])
        entity.position = position
        entity.name = name
        return entity
    }

    private static func pbr(_ color: UIColor,
                            roughness: Float,
                            metallic: Float,
                            clearcoat: Float = 0,
                            clearcoatRoughness: Float = 0.3)
        -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: color)
        material.roughness = .init(floatLiteral: roughness)
        material.metallic = .init(floatLiteral: metallic)
        if clearcoat > 0 {
            material.clearcoat = .init(floatLiteral: clearcoat)
            material.clearcoatRoughness = .init(
                floatLiteral: clearcoatRoughness)
        }
        return material
    }

    /// First pack texture that loads, trying each
    /// candidate name in order. This is the existing
    /// VelvetPackStore texture lookup (pack textures/
    /// first, bundle second) widened to name lists so
    /// tex-miami-* sets win over the older tex-* sets
    /// and either naming of the roughness map works.
    private static func packTexture(
        named candidates: [String],
        semantic: TextureResource.Semantic
    ) -> TextureResource? {
        for name in candidates {
            guard let url = textureURL(named: name) else {
                continue
            }
            if let texture = try? TextureResource.load(
                contentsOf: url,
                withName: name,
                options: .init(semantic: semantic)) {
                return texture
            }
        }
        return nil
    }

    private static func texturedPBR(
        colorName: String,
        roughnessName: String?,
        normalName: String? = nil,
        fallbackColor: UIColor,
        fallbackRoughness: Float,
        metallic: Float
    ) -> PhysicallyBasedMaterial {
        texturedPBR(
            colorNames: [colorName],
            roughnessNames: roughnessName.map { [$0] } ?? [],
            normalNames: normalName.map { [$0] } ?? [],
            fallbackColor: fallbackColor,
            fallbackRoughness: fallbackRoughness,
            metallic: metallic)
    }

    /// Colour, roughness and normal maps each resolve
    /// independently: a pack shipping only the normal
    /// map still gets the relief over the flat colour,
    /// and a pack shipping none gets the exact flat
    /// material the bank always made. Tint multiplies
    /// the colour map, so one stucco or sidewalk set
    /// serves every pastel in the bank.
    private static func texturedPBR(
        colorNames: [String],
        roughnessNames: [String],
        normalNames: [String],
        fallbackColor: UIColor,
        fallbackRoughness: Float,
        metallic: Float,
        tint: UIColor = .white,
        roughnessScale: Float = 1.0,
        clearcoat: Float = 0,
        clearcoatRoughness: Float = 0.3,
        uvScale: Float = 4.0
    ) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        if let colorTex = packTexture(
            named: colorNames, semantic: .color) {
            material.baseColor = .init(
                tint: tint, texture: .init(colorTex))
        } else {
            material.baseColor = .init(tint: fallbackColor)
        }
        if let roughTex = packTexture(
            named: roughnessNames, semantic: .raw) {
            material.roughness = .init(
                scale: roughnessScale,
                texture: .init(roughTex))
        } else {
            material.roughness = .init(
                floatLiteral: fallbackRoughness)
        }
        if let normalTex = packTexture(
            named: normalNames, semantic: .normal) {
            material.normal = .init(texture: .init(normalTex))
        }
        material.metallic = .init(floatLiteral: metallic)
        if clearcoat > 0 {
            material.clearcoat = .init(floatLiteral: clearcoat)
            material.clearcoatRoughness = .init(
                floatLiteral: clearcoatRoughness)
        }
        if uvScale > 1.0 {
            material.textureCoordinateTransform = .init(
                scale: SIMD2<Float>(uvScale, uvScale))
        }
        return material
    }

    private static func stuccoPBR(
        tint: UIColor,
        fallbackColor: UIColor,
        fallbackRoughness: Float
    ) -> PhysicallyBasedMaterial {
        texturedPBR(
            colorNames: ["tex-miami-stucco-color",
                         "tex-stucco-color"],
            roughnessNames: ["tex-miami-stucco-rough",
                             "tex-miami-stucco-roughness",
                             "tex-stucco-rough"],
            normalNames: ["tex-miami-stucco-normal",
                          "tex-stucco-normal"],
            fallbackColor: fallbackColor,
            fallbackRoughness: fallbackRoughness,
            metallic: 0.0,
            tint: tint,
            roughnessScale: Float(VelvetPackStore.number(
                "stucco.roughnessScale", 0.92)))
    }

    private static func sidewalkPBR(
        tint: UIColor,
        fallbackColor: UIColor,
        fallbackRoughness: Float
    ) -> PhysicallyBasedMaterial {
        texturedPBR(
            colorNames: ["tex-miami-sidewalk-color",
                         "tex-sidewalk-color"],
            roughnessNames: ["tex-miami-sidewalk-rough",
                             "tex-miami-sidewalk-roughness",
                             "tex-sidewalk-rough"],
            normalNames: ["tex-miami-sidewalk-normal",
                          "tex-sidewalk-normal"],
            fallbackColor: fallbackColor,
            fallbackRoughness: fallbackRoughness,
            metallic: 0.0,
            tint: tint,
            roughnessScale: Float(VelvetPackStore.number(
                "sidewalk.roughnessScale", 0.9)))
    }

    /// Interior mapping approximation. True interior
    /// mapping needs a custom shader RealityKit does
    /// not expose here, so a pack interior texture
    /// (lit room, curtains, ceiling light) rides as
    /// both base colour and emissive map: windows
    /// read as rooms with depth instead of flat
    /// glowing quads, and the emissive map keeps the
    /// dark parts of the room dark. No texture in the
    /// pack, flat warm glow as before.
    private static func interiorGlowPBR(
        fallbackColor: UIColor,
        roughness: Float,
        metallic: Float,
        emissive: UIColor,
        glow: Float
    ) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        material.roughness = .init(floatLiteral: roughness)
        material.metallic = .init(floatLiteral: metallic)
        material.clearcoat = .init(floatLiteral: Float(
            VelvetPackStore.number("window.clearcoat", 0.6)))
        material.clearcoatRoughness = .init(floatLiteral: 0.12)
        if let interior = packTexture(
            named: ["tex-miami-window-interior",
                    "tex-window-interior",
                    "tex-miami-interior-window",
                    "tex-interior-window"],
            semantic: .color) {
            material.baseColor = .init(
                tint: fallbackColor, texture: .init(interior))
            material.emissiveColor = .init(
                color: emissive, texture: .init(interior))
        } else {
            material.baseColor = .init(tint: fallbackColor)
            material.emissiveColor = .init(color: emissive)
        }
        material.emissiveIntensity = glow
        return material
    }

    private static func foliagePBR() -> PhysicallyBasedMaterial {
        var material = texturedPBR(
            colorNames: ["tex-miami-frond-color",
                         "tex-miami-palm-frond-color",
                         "tex-palm-leaf-color"],
            roughnessNames: ["tex-miami-frond-rough",
                             "tex-miami-frond-roughness"],
            normalNames: ["tex-miami-frond-normal",
                          "tex-miami-palm-frond-normal",
                          "tex-palm-leaf-normal"],
            fallbackColor: UIColor(
                red: 0.18, green: 0.48, blue: 0.22, alpha: 1),
            fallbackRoughness: Float(VelvetPackStore.number(
                "foliage.roughness", 0.72)),
            metallic: 0.0)
        // Backlit leaf glow. Kept low: this is sunlight
        // through the frond, not a neon sign.
        material.emissiveColor = .init(color: UIColor(
            red: 0.10, green: 0.38, blue: 0.13, alpha: 1))
        material.emissiveIntensity = Float(VelvetPackStore.number(
            "foliage.translucency", 0.18))
        return material
    }

    private static func textureURL(named name: String) -> URL? {
        VelvetPackStore.textureURL(named: name)
            ?? Bundle.main.url(forResource: name, withExtension: "jpg")
            ?? Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "AssetsLook")
            ?? Bundle.main.url(forResource: name, withExtension: "png")
            ?? Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "AssetsLook")
    }

    private static func emissive(_ color: UIColor,
                                 glow: Float) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: color)
        material.roughness = .init(floatLiteral: Float(
            VelvetPackStore.number("stream.neonRoughness", 0.22)))
        material.metallic = .init(floatLiteral: 0.0)
        material.emissiveColor = .init(color: color)
        material.emissiveIntensity = glow
        return material
    }
}

@MainActor
final class CityChunkStreamer {

    let root = Entity()

    private struct Record {
        var lod: CityChunkLOD
        var entity: Entity?
    }

    private var records: [Int: Record] = [:]
    private var pending: [(key: Int, lod: CityChunkLOD, dist: Float)] = []
    private var bank = CityMeshBank()
    private var baseGround: Entity?
    private var skylineRoot: Entity?
    private var hazeRoot: Entity?
    private var railRoot: Entity?
    private let skyLife = CitySkyLife()
    private var attached = false
    private var hybridNearOnly = false
    private var lastPlayerChunk = -1
    private var lastLookaheadChunk = -1
    private var glowWindows: [ModelEntity] = []
    private var glowLamps: [ModelEntity] = []
    // Neon keeps the hue it was built with (pink,
    // teal-gold, cyan, purple). Repainting every sign
    // one pink at dusk flattened the strip.
    private var glowNeon: [(entity: ModelEntity,
                             hue: SIMD3<Float>)] = []
    private var hazeBand: ModelEntity?
    private var hazeBandInner: ModelEntity?
    private var glowCacheDirty = true
    private var lastGlowBucket = -1
    private var atmosphereTimer: Float = 0
    private var lastAtmosphere: CityAtmosphereSample?

    init() {
        root.name = "cityChunkStreamer"
        root.isEnabled = false
    }

    /// districtDefs["street"] multipliers; a field
    /// only applies when positive, else the matching
    /// district.street.* number (default 1).
    private static var districtPropDensity: Float {
        if let def = VelvetPackStore.config
            .districtDefs["street"],
           Float(def.propDensity ?? 0) > 0 {
            return Float(def.propDensity ?? 1)
        }
        return Float(VelvetPackStore.number(
            "district.street.propDensity", 1))
    }

    private static var districtLightScale: Float {
        if let def = VelvetPackStore.config
            .districtDefs["street"],
           Float(def.lightScale ?? 0) > 0 {
            return Float(def.lightScale ?? 1)
        }
        return Float(VelvetPackStore.number(
            "district.street.lightScale", 1))
    }

    /// Absolute fog override from districtDefs when
    /// positive, else nil (sample haze is used).
    private static var districtFogDensity: Float? {
        if let def = VelvetPackStore.config
            .districtDefs["street"],
           Float(def.fogDensity ?? 0) > 0 {
            return Float(def.fogDensity ?? 0)
        }
        let tuned = Float(VelvetPackStore.number(
            "district.street.fogDensity", 0))
        return tuned > 0 ? tuned : nil
    }

    func attach(to parent: Entity) {
        if root.parent == nil {
            parent.addChild(root)
        }
        attached = true
        root.isEnabled = true
        glowCacheDirty = true
        if baseGround == nil {
            let baseHolder = Entity()
            baseHolder.name = "cityBaseGround"
            // Unbroken Caribbean-blue Biscayne Bay & Atlantic Ocean horizon
            // plane sitting safely below chunk ground (y = 0) and Gerstner
            // water (y = -0.05) so distant horizons never show empty sky void.
            let seaHorizon = bank.entity(
                mesh: bank.plane(
                    width: max(7200, Float(VelvetPackStore.number("stream.seaWidth", 7200))),
                    depth: max(5600, Float(VelvetPackStore.number("stream.seaDepth", 5600)))),
                material: bank.water,
                at: SIMD3<Float>(600, -0.45, 0),
                name: "atlanticHorizonWater")
            baseHolder.addChild(seaHorizon)
            root.addChild(baseHolder)
            baseGround = baseHolder
        }
        if skylineRoot == nil,
           VelvetPackStore.flag("stream.skylineEnabled", true) {
            skylineRoot = makeSkyline()
            if let skylineRoot { root.addChild(skylineRoot) }
        }
        if hazeRoot == nil,
           VelvetPackStore.flag("stream.hazeEnabled", true) {
            hazeRoot = makeHaze()
            if let hazeRoot { root.addChild(hazeRoot) }
        }
        if railRoot == nil {
            railRoot = makePerimeterRailings()
            if let railRoot { root.addChild(railRoot) }
        }
        if VelvetPackStore.flag("stream.skyLifeEnabled", true) {
            skyLife.attach(to: root)
        }
    }

    /// Pack applied: rebuild the material bank so pack
    /// textures load pack-first on the next chunk build.
    /// Live chunk entities keep the materials they were
    /// built with until they unload and restream.
    func reloadPackMaterials() {
        bank = CityMeshBank()
    }

    func unload() {
        pending.removeAll()
        skyLife.unload()
        for child in Array(root.children) {
            child.removeFromParent()
        }
        records.removeAll()
        CityColliderRegistry.clearAll()
        baseGround = nil
        skylineRoot = nil
        hazeRoot = nil
        railRoot = nil
        lastPlayerChunk = -1
        lastLookaheadChunk = -1
        glowWindows.removeAll()
        glowLamps.removeAll()
        glowNeon.removeAll()
        hazeBand = nil
        hazeBandInner = nil
        glowCacheDirty = true
        lastGlowBucket = -1
        root.isEnabled = false
        attached = false
        AssetLoader.purgeRigidCache()
    }

    /// Call once per frame on the street. Uses velocity/heading-biased
    /// predictive lookahead so chunks ahead of your windshield stream in
    /// before you arrive when driving fast across Miami.
    func update(playerPosition: SIMD3<Float>,
                venue: Venue,
                footprintMB: Double,
                dt: Float,
                forwardXZ: SIMD2<Float> = .zero,
                speed: Float = 0,
                hybridNearOnly: Bool = false) {
        guard venue == .street, attached else {
            root.isEnabled = false
            skyLife.update(dt: dt, active: false)
            return
        }
        root.isEnabled = true
        if self.hybridNearOnly != hybridNearOnly {
            self.hybridNearOnly = hybridNearOnly
            lastPlayerChunk = -1
            lastLookaheadChunk = -1
        }
        // In 2-Zone Hybrid mode real Google 3D Tiles own the distant skyline,
        // so hide synthetic skyline boxes and perimeter railings.
        skylineRoot?.isEnabled = !hybridNearOnly
        railRoot?.isEnabled = !hybridNearOnly
        updateHaze()
        skyLife.update(dt: dt, active: VelvetPackStore.flag("stream.skyLifeEnabled", true))

        let coord = CityMap.chunkCoord(for: playerPosition)
        let playerKey = pack(coord.ix, coord.iz)
        let clampedSpeed = max(0, speed)
        let fwdLen = hypot(forwardXZ.x, forwardXZ.y)
        let unitFwd = fwdLen > 0.01
            ? SIMD2<Float>(forwardXZ.x / fwdLen, forwardXZ.y / fwdLen)
            : .zero
        let lookAheadDist = hybridNearOnly
            ? min(110.0, clampedSpeed * 2.5)
            : min(220.0, clampedSpeed * 4.5)
        let lookPos = SIMD3<Float>(
            playerPosition.x + unitFwd.x * lookAheadDist,
            0,
            playerPosition.z + unitFwd.y * lookAheadDist)
        let lookCoord = CityMap.chunkCoord(for: lookPos)
        let lookKey = pack(lookCoord.ix, lookCoord.iz)

        if let hazeRoot {
            hazeRoot.position = SIMD3<Float>(playerPosition.x, 0, playerPosition.z)
        }
        if records[playerKey]?.entity == nil {
            // Always build the player's own chunk immediately
            // so the street never opens into an empty sky void.
            apply(key: playerKey, lod: .full)
        }
        if playerKey != lastPlayerChunk || lookKey != lastLookaheadChunk {
            lastPlayerChunk = playerKey
            lastLookaheadChunk = lookKey
            rebuildPending(
                around: coord,
                playerPos: playerPosition,
                lookPos: lookPos,
                unitForward: unitFwd,
                speed: clampedSpeed)
        } else if pending.isEmpty {
            rebuildPending(
                around: coord,
                playerPos: playerPosition,
                lookPos: lookPos,
                unitForward: unitFwd,
                speed: clampedSpeed)
        }

        let burst = (dt == 0 || clampedSpeed >= 12.0) ? 2 : 1
        streamChunks(footprintMB: footprintMB, maxCount: burst)
        atmosphereTimer += dt
        if let lastAtmosphere {
            applyAtmosphere(lastAtmosphere, force: false)
        }
    }

    /// Ramps chunk windows, lamps, neon and horizon
    /// haze with the city clock. Walks cached glow
    /// entities only; never rebuilds chunk geometry.
    func applyAtmosphere(_ sample: CityAtmosphereSample,
                         force: Bool) {
        lastAtmosphere = sample
        guard attached, root.isEnabled else { return }
        if glowCacheDirty {
            rebuildGlowCache()
        }
        let bucket = Int(sample.windowGlow * 20)
            + Int(sample.lampGlow * 20) * 32
            + Int(sample.neonGlow * 20) * 1024
        guard force || bucket != lastGlowBucket
                || atmosphereTimer >= Float(VelvetPackStore.number("stream.atmosphereRefreshSeconds", 0.35)) else { return }
        atmosphereTimer = 0
        lastGlowBucket = bucket
        // Peaks run hot on purpose: with no bloom pass
        // the emissive itself has to clip against the
        // dusk sky and reflect in the wet road.
        paintGlow(glowWindows, glow: sample.windowGlow,
                  day: SIMD3<Float>(0.42, 0.52, 0.64),
                  night: SIMD3<Float>(1.0, 0.78, 0.42),
                  peak: Float(VelvetPackStore.number("stream.windowGlowPeak", 2.1)) * Self.districtLightScale,
                  preserveInteriorTexture: true)
        paintGlow(glowLamps, glow: sample.lampGlow,
                  day: SIMD3<Float>(0.46, 0.48, 0.50),
                  night: SIMD3<Float>(1.0, 0.84, 0.52),
                  peak: Float(VelvetPackStore.number("stream.lampGlowPeak", 3.0)) * Self.districtLightScale)
        paintNeonGlow(glow: sample.neonGlow,
                      peak: Float(VelvetPackStore.number("stream.neonGlowPeak", 2.8))
                          * max(0, VelvetPackStore.config.sky.neonScale)
                          * Self.districtLightScale)
        paintHaze(sample)
    }

    // MARK: - Streaming

    private func rebuildPending(around coord: (ix: Int, iz: Int),
                                playerPos: SIMD3<Float>,
                                lookPos: SIMD3<Float>,
                                unitForward: SIMD2<Float>,
                                speed: Float) {
        pending.removeAll(keepingCapacity: true)
        // stream.radius / stream.shellRadius override
        // the device budget radii when positive.
        let radiusOverride = Float(VelvetPackStore.number("stream.radius", 0))
        let shellOverride = Float(VelvetPackStore.number("stream.shellRadius", 0))
        let baseFullR = radiusOverride > 0 ? radiusOverride
            : max(CityMap.chunkSize * 1.45,
                  DeviceProfile.budget.chunkFullRadius
                      * Float(VelvetPackStore.number("stream.radiusScale", 1)))
        let baseShellR = shellOverride > 0 ? shellOverride
            : max(CityMap.chunkSize * 2.75,
                  DeviceProfile.budget.chunkShellRadius
                      * Float(VelvetPackStore.number("stream.shellRadiusScale", 1)))
        let thermal = PerformanceGovernor.shared.appliedThermal
        let rawFullLimit = thermal == .serious || thermal == .critical
            ? CityMap.chunkSize * Float(VelvetPackStore.number("stream.thermalFullRadiusScale", 0.9)) : baseFullR
        let rawShellLimit = thermal == .critical
            ? rawFullLimit : baseShellR
        let hybridFullCap = max(220.0, Google3DTilesConfig.hybridNearRadiusMeters - 20.0)
        let hybridShellCap = Google3DTilesConfig.hybridNearRadiusMeters + 30.0
        let fullLimit = hybridNearOnly ? min(rawFullLimit, hybridFullCap) : rawFullLimit
        let shellLimit = hybridNearOnly ? min(rawShellLimit, hybridShellCap) : rawShellLimit
        let hasForwardBias = (unitForward.x != 0 || unitForward.y != 0) && speed > 1.5
        let forwardBonusMax: Float = min(150.0, 55.0 + speed * 4.0)

        for iz in 0..<CityMap.chunkCountZ {
            for ix in 0..<CityMap.chunkCountX {
                let centre = CityMap.chunkCentre(ix: ix, iz: iz)
                let dx = centre.x - playerPos.x
                let dz = centre.z - playerPos.z
                let distance = hypot(dx, dz)
                let lookDistance = hasForwardBias
                    ? hypot(centre.x - lookPos.x, centre.z - lookPos.z)
                    : distance
                let effectiveRadius = min(distance, lookDistance)

                let wanted: CityChunkLOD
                if effectiveRadius <= fullLimit {
                    wanted = .full
                } else if effectiveRadius <= shellLimit {
                    wanted = .shell
                } else {
                    wanted = .skyline
                }
                let key = pack(ix, iz)
                let current = records[key]?.lod ?? .unloaded
                if current != wanted {
                    var priorityDist = distance
                    if hasForwardBias && distance > 1.0 && wanted != .skyline {
                        let dot = (dx * unitForward.x + dz * unitForward.y) / distance
                        if dot > 0 {
                            priorityDist = max(0, distance - dot * forwardBonusMax)
                        }
                    }
                    pending.append((key, wanted, priorityDist))
                }
            }
        }
        pending.sort { lhs, rhs in
            if abs(lhs.dist - rhs.dist) > 1 {
                return lhs.dist < rhs.dist
            }
            return lhs.lod.rawValue > rhs.lod.rawValue
        }
    }

    private func streamChunks(footprintMB: Double, maxCount: Int) {
        var remaining = max(1, maxCount)
        while remaining > 0 && !pending.isEmpty {
            remaining -= 1
            let next = pending.removeFirst()
            let immediateNeighbor = next.dist <= CityMap.chunkSize * Float(VelvetPackStore.number("stream.immediateNeighborScale", 1.5))
            if !immediateNeighbor {
                if PerformanceGovernor.shared.pauseBackgroundStreaming {
                    return
                }
                if next.lod == .full || next.lod == .shell {
                    if !MemoryBudget.allows(.cityChunks, footprintMB: footprintMB) {
                        if next.lod == .full {
                            pending.insert((next.key, .shell, next.dist), at: 0)
                        }
                        return
                    }
                }
            }
            apply(key: next.key, lod: next.lod)
            // Only burst on fast upgrades when memory headroom is healthy.
            if remaining > 0 && !MemoryBudget.allows(.cityChunks, footprintMB: footprintMB) {
                return
            }
        }
    }

    private func apply(key: Int, lod: CityChunkLOD) {
        let ix = key / 1000
        let iz = key % 1000
        // Footprints belong to the chunk holder being
        // replaced; drop them before rebuilding so a
        // downgraded chunk leaves no invisible walls.
        CityColliderRegistry.clear(
            owner: "cityChunkFull_\(ix)_\(iz)")
        CityColliderRegistry.clear(
            owner: "cityChunkShell_\(ix)_\(iz)")
        records[key]?.entity?.removeFromParent()
        if lod == .skyline || lod == .unloaded {
            records[key] = Record(lod: .skyline, entity: nil)
            return
        }
        let entity = lod == .full
            ? makeFullChunk(ix: ix, iz: iz)
            : makeShellChunk(ix: ix, iz: iz)
        // Server removals, recolours and transforms
        // survive restreaming.
        ServerSceneDSL.applyOverrides(
            to: entity, venue: "street")
        root.addChild(entity)
        records[key] = Record(lod: lod, entity: entity)
        glowCacheDirty = true
        lastGlowBucket = -1
        if let lastAtmosphere {
            applyAtmosphere(lastAtmosphere, force: true)
        }
    }

    // MARK: - Chunk builders

    private func makeShellChunk(ix: Int, iz: Int) -> Entity {
        let holder = Entity()
        holder.name = "cityChunkShell_\(ix)_\(iz)"
        let origin = CityMap.chunkOrigin(ix: ix, iz: iz)
        holder.position = origin
        VenueBuilder.buildChunk(
            holder: holder, origin: origin, bank: bank, full: false)
        return holder
    }

    private func makeFullChunk(ix: Int, iz: Int) -> Entity {
        let holder = Entity()
        holder.name = "cityChunkFull_\(ix)_\(iz)"
        let origin = CityMap.chunkOrigin(ix: ix, iz: iz)
        holder.position = origin
        VenueBuilder.buildChunk(
            holder: holder, origin: origin, bank: bank, full: true)
        return holder
    }

    /// Long roads split every 6 m so evening asphalt
    /// reflects softly without stretched-quad streaks.
    private func addRoadTiles(to holder: Entity,
                              origin: SIMD3<Float>,
                              detailed: Bool) {
        let tile: Float = Float(VelvetPackStore.number("stream.roadTileSize", 6))
        var z: Float = 0
        while z < CityMap.chunkSize {
            var x: Float = 0
            while x < CityMap.chunkSize {
                let world = SIMD3<Float>(
                    origin.x + x + tile * 0.5, 0,
                    origin.z + z + tile * 0.5)
                if isRoad(world) {
                    // Wet patches: per-tile roughness
                    // jitter in the wet band so some tiles
                    // mirror the neon and some only sheen.
                    // With a roughness map the jitter rides
                    // its scale, keeping the map detail;
                    // flat asphalt jitters the value.
                    let wetMin = Float(VelvetPackStore.number(
                        "road.wetRoughnessMin", 0.34))
                    let wetMax = Float(VelvetPackStore.number(
                        "road.wetRoughnessMax", 0.52))
                    let jitter = abs(sin(
                        world.x * 0.17 + world.z * 0.11))
                    var material = bank.asphalt
                    if material.roughness.texture != nil {
                        let scaleMin = Float(VelvetPackStore.number(
                            "road.wetScaleMin", 0.48))
                        let scaleMax = Float(VelvetPackStore.number(
                            "road.wetScaleMax", 0.78))
                        material.roughness.scale = scaleMin
                            + (scaleMax - scaleMin) * jitter
                    } else {
                        material.roughness = .init(
                            floatLiteral: wetMin
                                + (wetMax - wetMin) * jitter)
                    }
                    let road = bank.entity(
                        mesh: bank.plane(width: tile, depth: tile),
                        material: material,
                        at: SIMD3<Float>(x + tile * 0.5, 0.015,
                                         z + tile * 0.5),
                        name: "asphaltTile")
                    holder.addChild(road)
                } else if detailed && isWalkPad(world)
                            && !isBoulevardCore(world) {
                    let pad = bank.entity(
                        mesh: bank.plane(width: tile, depth: tile),
                        material: bank.sidewalk,
                        at: SIMD3<Float>(x + tile * 0.5, 0.012,
                                         z + tile * 0.5),
                        name: "sidewalkTile")
                    holder.addChild(pad)
                }
                x += tile
            }
            z += tile
        }
    }

    private func addBuildingShells(to holder: Entity,
                                   origin: SIMD3<Float>,
                                   full: Bool) {
        let lots: [(Float, Float, Float, Float, Float)] = [
            (-196, -156, -148, -124, 14),
            (-100, -72, -148, -124, 12),
            (88, 128, -148, -124, 13),
            (-196, -156, -204, -184, 16),
            (88, 128, -204, -184, 15),
            (-196, -148, 40, 68, 11),
            (88, 136, 40, 68, 12),
            (-196, -156, 124, 148, 10),
            (-148, -108, 124, 148, 11),
            (-196, -156, 180, 200, 9),
            (-100, -60, 180, 200, 10),
            (64, 104, 124, 148, 12),
            (116, 156, 124, 148, 13),
            (64, 104, 180, 200, 11),
            (164, 200, 180, 200, 12)
        ]
        for lot in lots {
            let cx = (lot.0 + lot.1) * 0.5
            let cz = (lot.2 + lot.3) * 0.5
            guard contains(origin: origin, x: cx, z: cz) else { continue }
            let width = lot.1 - lot.0
            let depth = lot.3 - lot.2
            let height = lot.4
            let local = SIMD3<Float>(cx - origin.x, height * 0.5, cz - origin.z)
            let material = abs(Int(cx + cz)) % 2 == 0
                ? bank.facadeWarm : bank.facadeCool
            let shell = bank.entity(
                mesh: bank.box(SIMD3<Float>(width, height, depth)),
                material: material,
                at: local,
                name: "districtShell")
            holder.addChild(shell)
            if full {
                var fallbacks: [Entity] = [shell]
                fallbacks.append(contentsOf: addWindows(
                    to: holder, local: local,
                    width: width, height: height, depth: depth))
                let variants = ["city-building-a", "city-building-b", "city-building-c"]
                let count = max(1, min(Int(VelvetPackStore.number("stream.maxShellBuildingsPerLot", 3)), Int((width / Float(VelvetPackStore.number("stream.shellBuildingWidth", 12.0))).rounded(.down))))
                let spacing = width / Float(count)
                let startX = (lot.0 - origin.x) + spacing * 0.5
                let baseIndex = abs(Int(cx) + Int(cz))
                for i in 0..<count {
                    let pick = variants[(baseIndex + i) % variants.count]
                    let pos = SIMD3<Float>(
                        startX + Float(i) * spacing, 0, cz - origin.z)
                    upgradeWithUSDZ(
                        named: pick,
                        into: holder,
                        at: pos,
                        yaw: cz < 0 ? 0 : Float.pi,
                        replacing: i == 0 ? fallbacks : [])
                }
            }
        }
    }

    @discardableResult
    private func addWindows(to holder: Entity,
                            local: SIMD3<Float>,
                            width: Float, height: Float, depth: Float) -> [Entity] {
        var added: [Entity] = []
        let rows = max(1, Int(height / Float(VelvetPackStore.number("stream.windowRowHeight", 3.2))))
        for row in 0..<rows {
            let y = 1.6 + Float(row) * 3.0
            let window = bank.entity(
                mesh: bank.box(SIMD3<Float>(width * 0.62, 0.7, 0.08)),
                material: bank.windowGlow,
                at: SIMD3<Float>(local.x, y, local.z + depth * 0.5 + 0.05),
                name: "litWindow")
            holder.addChild(window)
            added.append(window)
        }
        return added
    }

    private func addStreetFurniture(to holder: Entity,
                                    origin: SIMD3<Float>) {
        var x = origin.x + 8
        while x < origin.x + CityMap.chunkSize {
            for zOff: Float in [-96, 92, 4.4] {
                let world = SIMD3<Float>(x, 0, zOff)
                guard contains(origin: origin, x: world.x, z: world.z)
                else { continue }
                addLamp(to: holder, origin: origin, world: world)
            }
            x += max(1, Float(VelvetPackStore.number("stream.furnitureSpacing", 16))
                / max(Self.districtPropDensity, 0.05))
        }
        if origin.z > 20 && origin.z < 100 {
            addTree(to: holder, origin: origin,
                    world: SIMD3<Float>(origin.x + 18, 0, origin.z + 22))
        }
    }

    private func addLamp(to holder: Entity,
                         origin: SIMD3<Float>,
                         world: SIMD3<Float>) {
        let local = SIMD3<Float>(
            world.x - origin.x, 0, world.z - origin.z)
        let pole = bank.entity(
            mesh: bank.cylinder(height: Float(VelvetPackStore.number("stream.lampHeight", 5.2)), radius: 0.08),
            material: bank.metal,
            at: SIMD3<Float>(local.x, 2.6, local.z),
            name: "lampPole")
        let head = bank.entity(
            mesh: bank.box(SIMD3<Float>(0.38, 0.18, 0.38)),
            material: bank.lampGlow,
            at: SIMD3<Float>(local.x, 5.3, local.z),
            name: "StreetLampHeads")
        holder.addChild(pole)
        holder.addChild(head)
        upgradeWithUSDZ(
            named: "city-lamp",
            into: holder,
            at: local,
            replacing: [pole, head])
    }

    private func addTree(to holder: Entity,
                         origin: SIMD3<Float>,
                         world: SIMD3<Float>) {
        guard contains(origin: origin, x: world.x, z: world.z) else { return }
        let localX = world.x - origin.x
        let localZ = world.z - origin.z
        let trunk = bank.entity(
            mesh: bank.cylinder(height: 2.4, radius: 0.16),
            material: bank.bark,
            at: SIMD3<Float>(localX, 1.2, localZ),
            name: "treeTrunk")
        let crown = bank.entity(
            mesh: bank.cylinder(height: 2.2, radius: 1.15),
            material: bank.foliage,
            at: SIMD3<Float>(localX, 3.1, localZ),
            name: "treeCrown")
        holder.addChild(trunk)
        holder.addChild(crown)
        upgradeWithUSDZ(
            named: "city-palm",
            into: holder,
            at: SIMD3<Float>(localX, 0, localZ),
            yaw: Float(abs(Int(world.x * 7 + world.z * 3)) % 6),
            replacing: [trunk, crown])
    }

    private func addVenuesIfPresent(to holder: Entity,
                                    origin: SIMD3<Float>) {
        for venue in CityMap.venues {
            guard contains(origin: origin,
                           x: venue.buildingCentre.x,
                           z: venue.buildingCentre.z) else { continue }
            addVenueBuilding(to: holder, origin: origin, venue: venue)
        }
    }

    private func addVenueBuilding(to holder: Entity,
                                  origin: SIMD3<Float>,
                                  venue: CityVenueSpot) {
        let local = SIMD3<Float>(
            venue.buildingCentre.x - origin.x, 0,
            venue.buildingCentre.z - origin.z)
        let size: SIMD3<Float>
        let glow: PhysicallyBasedMaterial
        switch venue.id {
        case "cafe":
            size = SIMD3<Float>(32, 8, 20)
            glow = bank.neonGold
        case "bistro":
            size = SIMD3<Float>(28, 10, 22)
            glow = bank.neonPink
        case "burger":
            size = SIMD3<Float>(32, 7.5, 20)
            glow = bank.neonGold
        default:
            size = SIMD3<Float>(50, 18, 52)
            glow = bank.neonPink
        }
        let venueScale = Float(VelvetPackStore.number("venue.buildingScale", 1))
        let scaledSize = size * venueScale
        holder.addChild(bank.entity(
            mesh: bank.box(scaledSize),
            material: bank.facadeBrick,
            at: SIMD3<Float>(local.x, scaledSize.y * 0.5, local.z),
            name: "venueBody_\(venue.id)"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(size.x * 0.7, 1.1, 0.18)),
            material: glow,
            at: SIMD3<Float>(local.x, size.y - 0.8, local.z + size.z * 0.5 + 0.12),
            name: "venueSign_\(venue.id)"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(size.x * 0.55, 1.6, 0.1)),
            material: bank.windowGlow,
            at: SIMD3<Float>(local.x, 2.2, local.z + size.z * 0.5 + 0.08),
            name: "venueWindow_\(venue.id)"))
        let counterLocal = SIMD3<Float>(
            venue.counter.x - origin.x, 0.55,
            venue.counter.z - origin.z)
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(4.8, 1.1, 1.2)),
            material: bank.metal,
            at: counterLocal,
            name: "venueCounter_\(venue.id)"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(4.8, 0.08, 1.2)),
            material: glow,
            at: SIMD3<Float>(counterLocal.x, 1.14, counterLocal.z),
            name: "venueCounterGlow_\(venue.id)"))
        if venue.id == "cafe" || venue.id == "bistro" || venue.id == "burger" {
            for offsetX: Float in [-5.5, 5.5] {
                upgradeWithUSDZ(
                    named: "city-cafe-table",
                    into: holder,
                    at: SIMD3<Float>(counterLocal.x + offsetX, 0, counterLocal.z + 3.2),
                    replacing: [])
            }
        }
    }

    private func addPlazaIfPresent(to holder: Entity,
                                   origin: SIMD3<Float>) {
        let centre = CityMap.plazaDanceCentre
        guard contains(origin: origin, x: centre.x, z: centre.z)
        else { return }
        let local = SIMD3<Float>(
            centre.x - origin.x, 0, centre.z - origin.z)
        holder.addChild(bank.entity(
            mesh: bank.plane(width: 48, depth: 48),
            material: bank.plazaStone,
            at: SIMD3<Float>(local.x, 0.02, local.z),
            name: "plazaPad"))
        holder.addChild(bank.entity(
            mesh: bank.cylinder(height: 0.55, radius: 3.0),
            material: bank.plazaStone,
            at: SIMD3<Float>(local.x, 0.28, local.z),
            name: "fountainBasin"))
        holder.addChild(bank.entity(
            mesh: bank.cylinder(height: 0.18, radius: 2.3),
            material: bank.water,
            at: SIMD3<Float>(local.x, 0.58, local.z),
            name: "fountainWater"))
        holder.addChild(bank.entity(
            mesh: bank.cylinder(height: 1.6, radius: 0.22),
            material: bank.metal,
            at: SIMD3<Float>(local.x, 1.2, local.z),
            name: "fountainSpout"))
        for offset: SIMD2<Float> in [
            SIMD2<Float>(-12, -12), SIMD2<Float>(12, -12),
            SIMD2<Float>(-12, 12), SIMD2<Float>(12, 12)
        ] {
            addTree(to: holder, origin: origin,
                    world: SIMD3<Float>(centre.x + offset.x, 0,
                                        centre.z + offset.y))
            addLamp(to: holder, origin: origin,
                    world: SIMD3<Float>(centre.x + offset.x * 0.6, 0,
                                        centre.z + offset.y * 0.6))
        }
        for bench: SIMD2<Float> in [
            SIMD2<Float>(-7, -11.4), SIMD2<Float>(15, -11.4),
            SIMD2<Float>(-7, 11.2), SIMD2<Float>(15, 11.2)
        ] {
            let benchPos = SIMD3<Float>(local.x + bench.x, 0, local.z + bench.y)
            let fallback = bank.entity(
                mesh: bank.box(SIMD3<Float>(2.2, 0.42, 0.55)),
                material: bank.bark,
                at: SIMD3<Float>(benchPos.x, 0.28, benchPos.z),
                name: "plazaBench")
            holder.addChild(fallback)
            upgradeWithUSDZ(
                named: "city-bench",
                into: holder,
                at: benchPos,
                yaw: bench.y < 0 ? 0 : Float.pi,
                replacing: [fallback])
        }
    }

    /// Asynchronously swaps a procedural city prop or facade
    /// with its shared USDZ prototype clone when present in
    /// the app bundle. Keeps the fallback if absent or unloaded.
    private func upgradeWithUSDZ(
        named assetName: String,
        into holder: Entity,
        at local: SIMD3<Float>,
        yaw: Float = 0,
        targetFootprint: SIMD2<Float>? = nil,
        replacing fallbacks: [Entity]
    ) {
        guard CityAssetCatalog.shared.exists(assetName) else {
            return
        }
        VenueBuilder.registerCollider(
            assetName: assetName, holder: holder,
            local: local, yaw: yaw,
            fitFootprint: targetFootprint)
        Task { @MainActor in
            guard holder.parent != nil,
                  let clone = await AssetLoader.loadRigidClone(named: assetName),
                  holder.parent != nil else { return }
            if let footprint = targetFootprint {
                let bounds = clone.visualBounds(relativeTo: nil)
                let sx = bounds.extents.x > 0.5 ? footprint.x / bounds.extents.x : 1
                let sz = bounds.extents.z > 0.5 ? footprint.y / bounds.extents.z : 1
                let uniform = min(max(min(sx, sz), 0.5), 2.5)
                clone.scale = SIMD3<Float>(repeating: uniform)
            }
            clone.name = assetName
            clone.position = local
            clone.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
            holder.addChild(clone)
            ServerSceneDSL.applyOverrides(
                to: clone, venue: "street")
            for item in fallbacks {
                item.removeFromParent()
            }
        }
    }

    private func addStadiumIfPresent(to holder: Entity,
                                     origin: SIMD3<Float>) {
        let centre = SIMD3<Float>(206, 0, -128)
        guard contains(origin: origin, x: centre.x, z: centre.z)
        else { return }
        let local = SIMD3<Float>(
            centre.x - origin.x, 0, centre.z - origin.z)
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(50, 16, 52)),
            material: bank.facadeCool,
            at: SIMD3<Float>(local.x, 8, local.z),
            name: "arenaBowl"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(54, 1.2, 8)),
            material: bank.neonPink,
            at: SIMD3<Float>(local.x, 16.4, local.z + 22),
            name: "arenaMarquee"))
        for tower: SIMD2<Float> in [
            SIMD2<Float>(-38, -22), SIMD2<Float>(32, -22),
            SIMD2<Float>(-38, 20), SIMD2<Float>(32, 20)
        ] {
            holder.addChild(bank.entity(
                mesh: bank.cylinder(height: 18, radius: 0.35),
                material: bank.metal,
                at: SIMD3<Float>(local.x + tower.x, 9,
                                 local.z + tower.y),
                name: "floodTower"))
            holder.addChild(bank.entity(
                mesh: bank.box(SIMD3<Float>(2.4, 0.5, 1.1)),
                material: bank.lampGlow,
                at: SIMD3<Float>(local.x + tower.x, 18.2,
                                 local.z + tower.y),
                name: "floodHead"))
        }
        holder.addChild(bank.entity(
            mesh: bank.plane(width: 70, depth: 36),
            material: bank.plazaStone,
            at: SIMD3<Float>(
                176 - origin.x, 0.02, -82 - origin.z),
            name: "concoursePlaza"))
    }

    private func addSignposts(to holder: Entity,
                              origin: SIMD3<Float>) {
        for post in CityMap.signposts {
            guard contains(origin: origin,
                           x: post.position.x,
                           z: post.position.z) else { continue }
            let local = SIMD3<Float>(
                post.position.x - origin.x, 0,
                post.position.z - origin.z)
            holder.addChild(bank.entity(
                mesh: bank.cylinder(height: 3.2, radius: 0.08),
                material: bank.metal,
                at: SIMD3<Float>(local.x, 1.6, local.z),
                name: "signPole"))
            let board = bank.entity(
                mesh: bank.box(SIMD3<Float>(3.4, 0.7, 0.1)),
                material: bank.neonGold,
                at: SIMD3<Float>(local.x, 3.1, local.z),
                name: "districtSign")
            board.orientation = simd_quatf(
                angle: post.yaw, axis: SIMD3<Float>(0, 1, 0))
            holder.addChild(board)
            let textMesh = MeshResource.generateText(
                post.title,
                extrusionDepth: 0.04,
                font: .systemFont(ofSize: 0.28, weight: .bold),
                alignment: .center)
            let label = ModelEntity(
                mesh: textMesh,
                materials: [bank.neonPink])
            label.name = "districtSign"
            label.position = SIMD3<Float>(
                local.x, 3.05, local.z + 0.08)
            label.orientation = board.orientation
            holder.addChild(label)
        }
    }

    private func makeSkyline() -> Entity {
        let holder = Entity()
        holder.name = "citySkyline"
        let catalog = CityAssetCatalog.shared
        let heightScale = Float(VelvetPackStore.number("stream.skylineScale", 1))
        let skyscraperPool = catalog.miamiSkyscrapers.isEmpty
            ? catalog.skyscrapers : catalog.miamiSkyscrapers

        // Far-horizon iconic Miami skyline towers (Brickell, Midtown, and
        // South Beach) rendered with real 3D USDZ skyscrapers so distant
        // silhouettes across Biscayne Bay look authentic instead of blank boxes.
        // Skip the immediate Velvet Club core where chunk lots already place
        // full-detail USDZ towers on exact footprints.
        for (index, tower) in CityMap.skylineTowers.enumerated() {
            if abs(tower.x) < 260 && abs(tower.z) < 220 {
                continue
            }
            let targetH = max(56, tower.h * heightScale)
            if let asset = catalog.pick(from: skyscraperPool, seed: index * 37 + 11) {
                let tx = tower.x
                let tz = tower.z
                let tw = tower.w
                let td = tower.d
                let yaw = Float(index % 4) * (Float.pi * 0.5)
                Task { @MainActor in
                    guard holder.parent != nil,
                          let clone = await AssetLoader.loadRigidClone(named: asset),
                          holder.parent != nil else { return }
                    let b = clone.visualBounds(relativeTo: nil)
                    let ex = max(b.extents.x, 0.1)
                    let ey = max(b.extents.y, 0.1)
                    let ez = max(b.extents.z, 0.1)
                    if ex.isFinite && ey.isFinite && ez.isFinite {
                        let sX = min(2.4, max(0.75, tw / ex))
                        let sZ = min(2.4, max(0.75, td / ez))
                        let sXZ = min(sX, sZ)
                        let sY = min(3.4, max(1.0, targetH / ey))
                        clone.scale = clone.scale * SIMD3<Float>(sXZ, sY, sXZ)
                        var pos = SIMD3<Float>(tx, 0, tz)
                        if b.min.y.isFinite && abs(b.min.y) > 0.02 {
                            pos.y -= b.min.y * sY
                        }
                        clone.position = pos
                    } else {
                        clone.position = SIMD3<Float>(tx, 0, tz)
                    }
                    clone.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
                    clone.name = "skylineTower_\(index)"
                    holder.addChild(clone)
                }
            }
        }

        // Offshore Atlantic cruise ship & Biscayne Bay superyacht landmarks
        let seaVessels: [(x: Float, z: Float, yaw: Float, asset: String)] = [
            (2345, 90, 0, "sea-cruise-ship"),
            (810, 320, Float.pi * 0.45, "sea-superyacht"),
            (1320, -280, -Float.pi * 0.35, "landmark-yacht")
        ]
        for vessel in seaVessels where catalog.exists(vessel.asset) {
            Task { @MainActor in
                guard holder.parent != nil,
                      let clone = await AssetLoader.loadRigidClone(named: vessel.asset),
                      holder.parent != nil else { return }
                let bounds = clone.visualBounds(relativeTo: nil)
                var pos = SIMD3<Float>(vessel.x, 0, vessel.z)
                if bounds.min.y.isFinite && abs(bounds.min.y) > 0.02 {
                    pos.y -= bounds.min.y
                }
                clone.position = pos
                clone.orientation = simd_quatf(angle: vessel.yaw, axis: SIMD3<Float>(0, 1, 0))
                holder.addChild(clone)
            }
        }
        return holder
    }

    /// Layered Miami haze following the player across the 3.6 km city:
    /// an outer horizon ring plus a softer inner band.
    private func makeHaze() -> Entity {
        let holder = Entity()
        holder.name = "duskHorizonHaze"
        var skyHaze = UnlitMaterial(
            color: UIColor(red: 0.98, green: 0.76, blue: 0.58, alpha: 1))
        skyHaze.blending = .transparent(opacity: .init(floatLiteral: Float(VelvetPackStore.number("stream.hazeOpacity", 0.12))))
        skyHaze.opacityThreshold = 0
        skyHaze.faceCulling = .none
        skyHaze.readsDepth = true
        skyHaze.writesDepth = false
        let band = bank.entity(
            mesh: bank.cylinder(height: Float(VelvetPackStore.number("stream.hazeHeight", 56)), radius: Float(VelvetPackStore.number("stream.hazeRadius", 540))),
            material: skyHaze,
            at: SIMD3<Float>(0, 24, 0),
            name: "hazeBand")
        holder.addChild(band)
        hazeBand = band
        if VelvetPackStore.flag("stream.hazeInnerEnabled", true) {
            var innerHaze = skyHaze
            innerHaze.blending = .transparent(opacity: .init(floatLiteral: Float(VelvetPackStore.number("stream.hazeInnerOpacity", 0.05))))
            let inner = bank.entity(
                mesh: bank.cylinder(height: Float(VelvetPackStore.number("stream.hazeInnerHeight", 28)), radius: Float(VelvetPackStore.number("stream.hazeInnerRadius", 340))),
                material: innerHaze,
                at: SIMD3<Float>(0, 12, 0),
                name: "hazeBandInner")
            holder.addChild(inner)
            hazeBandInner = inner
        }
        return holder
    }

    private func updateHaze() {
        hazeRoot?.isEnabled = true
        if hybridNearOnly {
            let baseInnerR = max(1.0, Float(VelvetPackStore.number("stream.hazeInnerRadius", 340)))
            let targetHandoffR = Google3DTilesConfig.hybridNearRadiusMeters + 6.0
            let xzScale = max(0.35, min(1.0, targetHandoffR / baseInnerR))
            hazeBandInner?.scale = SIMD3<Float>(xzScale, 0.85, xzScale)
            hazeBand?.scale = SIMD3<Float>(1.15, 1.0, 1.15)
        } else {
            hazeBandInner?.scale = .one
            hazeBand?.scale = .one
        }
    }

    private func makePerimeterRailings() -> Entity {
        let holder = Entity()
        holder.name = "cityPerimeterRailings"
        let minX = CityMap.minX + CityMap.railingInset
        let maxX = CityMap.maxX - CityMap.railingInset
        let minZ = CityMap.minZ + CityMap.railingInset
        let maxZ = CityMap.maxZ - CityMap.railingInset
        let height: Float = Float(VelvetPackStore.number("stream.railingHeight", 1.15))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(maxX - minX, height, 0.24)),
            material: bank.railing,
            at: SIMD3<Float>((minX + maxX) * 0.5, height * 0.5, minZ),
            name: "railNorth"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(maxX - minX, height, 0.24)),
            material: bank.railing,
            at: SIMD3<Float>((minX + maxX) * 0.5, height * 0.5, maxZ),
            name: "railSouth"))
        holder.addChild(bank.entity(
            mesh: bank.box(SIMD3<Float>(0.24, height, maxZ - minZ)),
            material: bank.railing,
            at: SIMD3<Float>(minX, height * 0.5, (minZ + maxZ) * 0.5),
            name: "railWest"))
        return holder
    }

    // MARK: - Spatial helpers

    private func contains(origin: SIMD3<Float>,
                          x: Float, z: Float) -> Bool {
        x >= origin.x && x < origin.x + CityMap.chunkSize
            && z >= origin.z && z < origin.z + CityMap.chunkSize
    }

    private func isBoulevardCore(_ world: SIMD3<Float>) -> Bool {
        CityMap.boulevard.contains(x: world.x, z: world.z)
    }

    private func isRoad(_ world: SIMD3<Float>) -> Bool {
        CityMap.isRoad(x: world.x, z: world.z)
    }

    private func isWalkPad(_ world: SIMD3<Float>) -> Bool {
        CityMap.walkAreas.contains {
            $0.contains(SIMD2<Float>(world.x, world.z), radius: 0)
        }
    }

    private func pack(_ ix: Int, _ iz: Int) -> Int {
        ix * 1000 + iz
    }

    private func rebuildGlowCache() {
        // Hues survive rescans: after the first dusk
        // repaint a sign's material holds the blended
        // day colour, not its authored neon hue.
        var knownHues: [ObjectIdentifier: SIMD3<Float>] = [:]
        for entry in glowNeon {
            knownHues[ObjectIdentifier(entry.entity)] = entry.hue
        }
        glowWindows.removeAll(keepingCapacity: true)
        glowLamps.removeAll(keepingCapacity: true)
        glowNeon.removeAll(keepingCapacity: true)
        walkGlow(root, knownHues: knownHues)
        glowCacheDirty = false
    }

    private func walkGlow(
        _ entity: Entity,
        knownHues: [ObjectIdentifier: SIMD3<Float>]
    ) {
        if let model = entity as? ModelEntity {
            let name = model.name
            if name == "litWindow" || name.hasPrefix("venueWindow_") {
                glowWindows.append(model)
            } else if name == "StreetLampHeads" || name == "floodHead" {
                glowLamps.append(model)
            } else if name.hasPrefix("venueSign_")
                        || name.hasPrefix("venueCounterGlow_")
                        || name == "arenaMarquee"
                        || name == "districtSign" {
                let hue = knownHues[ObjectIdentifier(model)]
                    ?? Self.authoredHue(of: model)
                glowNeon.append((entity: model, hue: hue))
            } else if name == "hazeBand" {
                hazeBand = model
            } else if name == "hazeBandInner" {
                hazeBandInner = model
            }
        }
        for child in entity.children {
            walkGlow(child, knownHues: knownHues)
        }
    }

    /// Authored neon hue from the material the chunk
    /// was built with, pink if it cannot be read.
    private static func authoredHue(
        of model: ModelEntity
    ) -> SIMD3<Float> {
        if let pbr = model.model?.materials.first
            as? PhysicallyBasedMaterial {
            var red: CGFloat = 0
            var green: CGFloat = 0
            var blue: CGFloat = 0
            var alpha: CGFloat = 0
            if pbr.baseColor.tint.getRed(
                &red, green: &green, blue: &blue,
                alpha: &alpha) {
                return SIMD3<Float>(
                    Float(red), Float(green), Float(blue))
            }
        }
        return SIMD3<Float>(1.0, 0.42, 0.68)
    }

    private func paintGlow(_ entities: [ModelEntity],
                           glow: Float,
                           day: SIMD3<Float>,
                           night: SIMD3<Float>,
                           peak: Float,
                           preserveInteriorTexture: Bool = false) {
        let colour = day + (night - day) * glow
        let ui = UIColor(
            red: CGFloat(colour.x),
            green: CGFloat(colour.y),
            blue: CGFloat(colour.z),
            alpha: 1)
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: ui)
        material.roughness = .init(floatLiteral: Float(
            VelvetPackStore.number("stream.glowRoughness", 0.24)))
        material.metallic = .init(floatLiteral: 0)
        // Lit windows keep their interior texture
        // through the repaint, tinted by the clock
        // colour, so rooms stay rooms at every hour.
        var interior: PhysicallyBasedMaterial.Texture?
        if preserveInteriorTexture {
            for entity in entities {
                if let pbr = entity.model?.materials.first
                    as? PhysicallyBasedMaterial,
                   let texture = pbr.emissiveColor.texture {
                    interior = texture
                    break
                }
            }
        }
        if let interior {
            material.baseColor = .init(
                tint: ui, texture: interior)
        }
        if glow > 0.04 {
            if let interior {
                material.emissiveColor = .init(
                    color: ui, texture: interior)
            } else {
                material.emissiveColor = .init(color: ui)
            }
            material.emissiveIntensity = Float(VelvetPackStore.number("stream.glowEmissiveBase", 0.18)) + glow * peak
        }
        for entity in entities {
            entity.model?.materials = [material]
        }
    }

    /// Each sign ramps in its own hue: washed out by
    /// day, full authored colour and hot emissive by
    /// dusk. One material per distinct hue.
    private func paintNeonGlow(glow: Float, peak: Float) {
        var materials: [String: PhysicallyBasedMaterial] = [:]
        for entry in glowNeon {
            let key = String(
                format: "%.2f_%.2f_%.2f",
                entry.hue.x, entry.hue.y, entry.hue.z)
            if materials[key] == nil {
                let day = entry.hue * Float(VelvetPackStore.number(
                    "stream.neonDayScale", 0.62))
                    + SIMD3<Float>(repeating: Float(
                        VelvetPackStore.number(
                            "stream.neonDayLift", 0.18)))
                let colour = day + (entry.hue - day) * glow
                let ui = UIColor(
                    red: CGFloat(min(colour.x, 1)),
                    green: CGFloat(min(colour.y, 1)),
                    blue: CGFloat(min(colour.z, 1)),
                    alpha: 1)
                var material = PhysicallyBasedMaterial()
                material.baseColor = .init(tint: ui)
                material.roughness = .init(floatLiteral: Float(
                    VelvetPackStore.number(
                        "stream.neonRoughness", 0.22)))
                material.metallic = .init(floatLiteral: 0)
                if glow > 0.04 {
                    material.emissiveColor = .init(color: ui)
                    material.emissiveIntensity = Float(
                        VelvetPackStore.number(
                            "stream.glowEmissiveBase", 0.18))
                        + glow * peak
                }
                materials[key] = material
            }
            if let material = materials[key] {
                entry.entity.model?.materials = [material]
            }
        }
    }

    private func paintHaze(_ sample: CityAtmosphereSample) {
        guard let hazeBand else { return }
        // Warm the sample haze toward peach as the sun
        // drops: Miami air at golden hour, not the
        // blue-grey fog of a northern city. A little
        // warmth stays even at midday.
        let warmth = Float(VelvetPackStore.number(
            "weather.hazeWarmth", 0.38))
            * (0.25 + 0.75 * max(sample.duskFactor,
                                 sample.dawnFactor))
        let peach = SIMD3<Float>(1.0, 0.64, 0.42)
        let colour = sample.hazeColor
            + (peach - sample.hazeColor) * min(max(warmth, 0), 1)
        let fog = (Self.districtFogDensity
            ?? sample.hazeOpacity * Float(VelvetPackStore.number("weather.fogDensity", 1)))
            * Float(VelvetPackStore.number("weather.miamiHazeScale", 1.15))
        func hazeMaterial(opacity: Float) -> UnlitMaterial {
            var material = UnlitMaterial(
                color: UIColor(
                    red: CGFloat(min(colour.x, 1)),
                    green: CGFloat(min(colour.y, 1)),
                    blue: CGFloat(min(colour.z, 1)),
                    alpha: 1))
            material.blending = .transparent(
                opacity: .init(floatLiteral: min(max(opacity, 0), 0.65)))
            material.opacityThreshold = 0
            material.faceCulling = .none
            material.readsDepth = true
            material.writesDepth = false
            return material
        }
        hazeBand.model?.materials = [hazeMaterial(opacity: fog)]
        if let hazeBandInner {
            hazeBandInner.model?.materials = [hazeMaterial(
                opacity: fog * Float(VelvetPackStore.number(
                    "stream.hazeInnerScale", 0.45)))]
        }
    }
}
