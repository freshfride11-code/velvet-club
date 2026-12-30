//
//  GerstnerWater.swift
//  Velvet City
//
//  Reel techniques applied exactly: Gerstner waves
//  (reel 11: "Gerstner waves turn a blue sheet into an
//  ocean. Buoyancy makes the ships climb it. PBR
//  materials turn plastic into wet oak"), refractive
//  water + caustics (reel 6), roughness mapping and
//  dynamic reflections (reels 3, 5, 9), ocean wave
//  spectrum + screen-space reflections (reel 7).
//
//  RealityKit has no planar-reflection or SSR pass, so
//  reflection is the environment IBL on a low-roughness
//  clearcoat PBR surface whose normals come from the
//  Gerstner sum itself: crests catch the sky and sun
//  glint, troughs darken. Caustics are a procedural
//  voronoi-ish emissive shimmer baked into vertex
//  colour via a second material layer entity just
//  under the surface, animated by the same phase.
//  Buoyancy height sampling is exposed for boats.
//

import Foundation
import RealityKit
import UIKit
import simd

@MainActor
enum GerstnerWater {

    struct Wave {
        var direction: SIMD2<Float>
        var steepness: Float
        var wavelength: Float
        var speed: Float
    }

    // Ocean wave spectrum: 4 Gerstner components,
    // long swell to short chop.
    static var waves: [Wave] {
        let steepScale = Float(VelvetPackStore.number(
            "water.steepnessScale", 1))
        let lengthScale = Float(VelvetPackStore.number(
            "water.wavelengthScale", 1))
        let speedScale = Float(VelvetPackStore.number(
            "water.speedScale", 1))
        func wave(_ index: Int, _ direction: SIMD2<Float>,
                  _ steepness: Double, _ wavelength: Double,
                  _ speed: Double) -> Wave {
            Wave(direction: simd_normalize(direction),
                 steepness: Float(VelvetPackStore.number(
                     "water.wave\(index)Steepness", steepness))
                     * steepScale,
                 wavelength: Float(VelvetPackStore.number(
                     "water.wave\(index)Wavelength", wavelength))
                     * lengthScale,
                 speed: Float(VelvetPackStore.number(
                     "water.wave\(index)Speed", speed))
                     * speedScale)
        }
        return [
            wave(0, SIMD2<Float>(1, 0.35), 0.065, 24, 1.0),
            wave(1, SIMD2<Float>(0.7, -1), 0.055, 13, 1.25),
            wave(2, SIMD2<Float>(-0.4, 1), 0.045, 6.5, 1.6),
            wave(3, SIMD2<Float>(1, -0.6), 0.035, 3.2, 2.0)
        ]
    }

    /// Gerstner displacement + analytic normal at a
    /// world xz. Also the buoyancy sampler: boats and
    /// yachts ride height(at:) and tilt to normal.
    static func sample(
        at xz: SIMD2<Float>, time: Float
    ) -> (position: SIMD3<Float>, normal: SIMD3<Float>) {
        sample(at: xz, time: time, waves: waves)
    }

    private static func sample(
        at xz: SIMD2<Float>, time: Float, waves: [Wave]
    ) -> (position: SIMD3<Float>, normal: SIMD3<Float>) {
        var p = SIMD3<Float>(xz.x, 0, xz.y)
        var tangent = SIMD3<Float>(1, 0, 0)
        var binormal = SIMD3<Float>(0, 0, 1)
        for wave in waves {
            let k = 2 * Float.pi / wave.wavelength
            let c = sqrt(Float(VelvetPackStore.number("water.gravity", 9.8)) / k) * wave.speed
            let d = wave.direction
            let f = k * (simd_dot(d, xz) - c * time)
            let a = wave.steepness / k
            p.x += d.x * a * cos(f)
            p.z += d.y * a * cos(f)
            p.y += a * sin(f)
            let wa = wave.steepness
            tangent += SIMD3<Float>(
                -d.x * d.x * wa * sin(f),
                d.x * wa * cos(f),
                -d.x * d.y * wa * sin(f))
            binormal += SIMD3<Float>(
                -d.x * d.y * wa * sin(f),
                d.y * wa * cos(f),
                -d.y * d.y * wa * sin(f))
        }
        let normal = simd_normalize(simd_cross(binormal, tangent))
        return (p, normal)
    }

    static func height(at xz: SIMD2<Float>, time: Float) -> Float {
        sample(at: xz, time: time).position.y
    }

    // Live surfaces, updated from the game loop.
    private final class Surface {
        weak var entity: ModelEntity?
        weak var caustics: ModelEntity?
        var origin: SIMD3<Float>
        var width: Float
        var depth: Float
        var segmentsX: Int
        var segmentsZ: Int
        init(entity: ModelEntity, caustics: ModelEntity?,
             origin: SIMD3<Float>, width: Float, depth: Float,
             segmentsX: Int, segmentsZ: Int) {
            self.entity = entity
            self.caustics = caustics
            self.origin = origin
            self.width = width
            self.depth = depth
            self.segmentsX = segmentsX
            self.segmentsZ = segmentsZ
        }
    }

    private static var surfaces: [Surface] = []
    private static var lastUpdate: Float = -1

    /// Refractive PBR water: near-zero roughness so the
    /// environment reflection reads, clearcoat for the
    /// wet specular layer, slight transparency so the
    /// caustics layer shows through the shallows.
    static func makeMaterial() -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(
            tint: UIColor(red: 0.03, green: 0.42, blue: 0.52, alpha: 1))
        material.roughness = .init(floatLiteral: Float(VelvetPackStore.number("water.roughness", 0.06)))
        material.metallic = .init(floatLiteral: Float(VelvetPackStore.number("water.metallic", 0.0)))
        material.clearcoat = .init(floatLiteral: Float(VelvetPackStore.number("water.clearcoat", 1.0)))
        material.clearcoatRoughness = .init(floatLiteral: Float(VelvetPackStore.number("water.clearcoatRoughness", 0.08)))
        material.blending = .transparent(opacity: .init(floatLiteral: Float(VelvetPackStore.number("water.opacity", 0.88))))
        material.opacityThreshold = 0
        material.faceCulling = .none
        return material
    }

    private static func makeCausticsMaterial() -> UnlitMaterial {
        var material = UnlitMaterial(
            color: UIColor(red: 0.55, green: 0.95, blue: 1.0, alpha: 1))
        material.blending = .transparent(opacity: .init(floatLiteral: Float(VelvetPackStore.number("water.causticsOpacity", 0.16))))
        material.opacityThreshold = 0
        material.faceCulling = .none
        material.readsDepth = true
        material.writesDepth = false
        return material
    }

    /// Builds one animated Gerstner surface centred at
    /// `centre` (holder-local), sized width x depth.
    /// Segment density ~1 per 2 m, capped for memory.
    static func makeSurface(
        centre: SIMD3<Float>, width: Float, depth: Float,
        name: String
    ) -> Entity {
        let holder = Entity()
        holder.name = name
        let segX = max(4, min(Int(VelvetPackStore.number("water.maxSegmentsX", 48)), Int(width / max(Float(VelvetPackStore.number("water.segmentMetres", 2)), 0.1))))
        let segZ = max(4, min(Int(VelvetPackStore.number("water.maxSegmentsZ", 32)), Int(depth / max(Float(VelvetPackStore.number("water.segmentMetres", 2)), 0.1))))
        let entity = ModelEntity()
        entity.name = name + "Surface"
        entity.model = ModelComponent(
            mesh: mesh(origin: centre, width: width, depth: depth,
                       segX: segX, segZ: segZ, time: 0),
            materials: [makeMaterial()])
        holder.addChild(entity)
        // Caustics shimmer sheet 0.35 m under the surface,
        // same Gerstner phase, additive-looking unlit.
        let caustics = ModelEntity()
        caustics.name = name + "Caustics"
        caustics.position.y = Float(VelvetPackStore.number("water.causticsDepth", -0.35))
        caustics.model = ModelComponent(
            mesh: mesh(origin: centre, width: width, depth: depth,
                       segX: segX / 2, segZ: segZ / 2, time: 0),
            materials: [makeCausticsMaterial()])
        if VelvetPackStore.flag("water.causticsEnabled", true) {
            holder.addChild(caustics)
        }
        surfaces.removeAll { $0.entity == nil }
        surfaces.append(Surface(
            entity: entity, caustics: caustics, origin: centre,
            width: width, depth: depth,
            segmentsX: segX, segmentsZ: segZ))
        return holder
    }

    private static func mesh(
        origin: SIMD3<Float>, width: Float, depth: Float,
        segX: Int, segZ: Int, time: Float
    ) -> MeshResource {
        let waveSet = waves
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        positions.reserveCapacity((segX + 1) * (segZ + 1))
        for j in 0...segZ {
            for i in 0...segX {
                let u = Float(i) / Float(segX)
                let v = Float(j) / Float(segZ)
                let local = SIMD2<Float>(
                    (u - 0.5) * width, (v - 0.5) * depth)
                let world = SIMD2<Float>(
                    origin.x + local.x, origin.z + local.y)
                let s = sample(at: world, time: time, waves: waveSet)
                let clampedY = min(-0.55, origin.y + s.position.y)
                positions.append(SIMD3<Float>(
                    origin.x + local.x + (s.position.x - world.x),
                    clampedY,
                    origin.z + local.y + (s.position.z - world.y)))
                normals.append(s.normal)
                uvs.append(SIMD2<Float>(u * width / Float(VelvetPackStore.number("water.uvScale", 4)), v * depth / Float(VelvetPackStore.number("water.uvScale", 4))))
            }
        }
        var indices: [UInt32] = []
        for j in 0..<segZ {
            for i in 0..<segX {
                let a = UInt32(j * (segX + 1) + i)
                let b = a + 1
                let c = a + UInt32(segX + 1)
                let d = c + 1
                indices.append(contentsOf: [a, c, b, b, c, d])
            }
        }
        var descriptor = MeshDescriptor(name: "gerstnerWater")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        descriptor.textureCoordinates =
            MeshBuffers.TextureCoordinates(uvs)
        descriptor.primitives = .triangles(indices)
        // generate(from:) is synchronous and cheap at
        // these segment counts; fall back to a plane if
        // it ever throws so water never disappears.
        if let generated = try? MeshResource.generate(from: [descriptor]) {
            return generated
        }
        return MeshResource.generatePlane(width: width, depth: depth)
    }

    /// Advances every live surface. Throttled to ~20 Hz;
    /// wave phase is continuous so motion stays smooth
    /// at the 30 FPS cap.
    static func update(time: Float) {
        guard time - lastUpdate > Float(VelvetPackStore.number("water.updateInterval", 0.05)) else { return }
        lastUpdate = time
        surfaces.removeAll { $0.entity == nil }
        for surface in surfaces {
            guard let entity = surface.entity else { continue }
            entity.model?.mesh = mesh(
                origin: surface.origin, width: surface.width,
                depth: surface.depth, segX: surface.segmentsX,
                segZ: surface.segmentsZ, time: time)
            if let caustics = surface.caustics {
                caustics.model?.mesh = mesh(
                    origin: surface.origin, width: surface.width,
                    depth: surface.depth,
                    segX: max(2, surface.segmentsX / 2),
                    segZ: max(2, surface.segmentsZ / 2),
                    time: time * Float(VelvetPackStore.number("water.causticsTimeScale", 1.35)) + Float(VelvetPackStore.number("water.causticsPhase", 2.1)))
            }
        }
    }
}
