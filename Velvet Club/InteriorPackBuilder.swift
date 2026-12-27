// InteriorPackBuilder.swift
// Velvet City downloadable interior pack v1: Royal Hotel lobby and
// Velvet Cinema lobby + auditorium. Enclosed shells (no sky leak),
// shape-grammar paneling, procedural PBR palette, emissive fixtures
// with real point lights, world dressing. Reel techniques applied:
// procedural architecture, interior mapping feel via recessed lit
// niches, normal/roughness contrast via PBR values, soft shadow
// grounding via AO strips, translucency-look lanterns, cinematic
// emissive finish. Built on CityMeshBank shared meshes for RAM.

import Foundation
import RealityKit
import UIKit
import simd

@MainActor
enum InteriorPackBuilder {

    // MARK: palette (PBR: roughness separates marble, brass, velvet)
    private static func pbr(_ c: UIColor, _ r: Float, _ m: Float = 0) -> PhysicallyBasedMaterial {
        var mat = PhysicallyBasedMaterial()
        mat.baseColor = .init(tint: c)
        mat.roughness = .init(floatLiteral: r)
        mat.metallic = .init(floatLiteral: m)
        return mat
    }
    private static func glow(_ c: UIColor, _ i: Float) -> PhysicallyBasedMaterial {
        var mat = pbr(c, 0.4)
        mat.emissiveColor = .init(color: c)
        mat.emissiveIntensity = i
        return mat
    }
    private static let marble   = pbr(UIColor(red: 0.92, green: 0.88, blue: 0.82, alpha: 1), 0.18)
    private static let marbleDk = pbr(UIColor(red: 0.23, green: 0.20, blue: 0.19, alpha: 1), 0.22)
    private static let brass    = pbr(UIColor(red: 0.83, green: 0.62, blue: 0.28, alpha: 1), 0.28, 1)
    private static let walnut   = pbr(UIColor(red: 0.32, green: 0.20, blue: 0.13, alpha: 1), 0.55)
    private static let cream    = pbr(UIColor(red: 0.94, green: 0.89, blue: 0.80, alpha: 1), 0.85)
    private static let velvetR  = pbr(UIColor(red: 0.45, green: 0.06, blue: 0.12, alpha: 1), 0.95)
    private static let velvetT  = pbr(UIColor(red: 0.05, green: 0.32, blue: 0.34, alpha: 1), 0.95)
    private static let navy     = pbr(UIColor(red: 0.07, green: 0.09, blue: 0.20, alpha: 1), 0.9)
    private static let carpet   = pbr(UIColor(red: 0.38, green: 0.08, blue: 0.14, alpha: 1), 1)
    private static let leather  = pbr(UIColor(red: 0.42, green: 0.24, blue: 0.15, alpha: 1), 0.6)
    private static let leaf     = pbr(UIColor(red: 0.16, green: 0.42, blue: 0.20, alpha: 1), 0.9)
    private static let screen   = glow(UIColor(red: 0.85, green: 0.92, blue: 1.0, alpha: 1), 1.6)
    private static let warmLamp = glow(UIColor(red: 1.0, green: 0.82, blue: 0.55, alpha: 1), 2.2)
    private static let neon     = glow(UIColor(red: 1.0, green: 0.25, blue: 0.55, alpha: 1), 2.6)
    private static let aoStrip  = pbr(UIColor(red: 0.05, green: 0.04, blue: 0.04, alpha: 1), 1)

    private static func box(_ holder: Entity, _ bank: CityMeshBank,
                            _ size: SIMD3<Float>, _ mat: RealityKit.Material,
                            _ at: SIMD3<Float>, _ name: String, yaw: Float = 0) {
        let e = bank.entity(mesh: bank.box(size), material: mat, at: at, name: name)
        if yaw != 0 { e.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0)) }
        holder.addChild(e)
    }
    private static func cyl(_ holder: Entity, _ bank: CityMeshBank,
                            _ h: Float, _ r: Float, _ mat: RealityKit.Material,
                            _ at: SIMD3<Float>, _ name: String) {
        holder.addChild(bank.entity(mesh: bank.cylinder(height: h, radius: r),
                                    material: mat, at: at, name: name))
    }
    private static func light(_ holder: Entity, _ at: SIMD3<Float>,
                              _ color: UIColor, _ intensity: Float, _ radius: Float) {
        let e = Entity()
        e.position = at
        e.components.set(PointLightComponent(color: color, intensity: intensity,
                                             attenuationRadius: radius))
        holder.addChild(e)
    }

    // Enclosed room shell: floor, ceiling, 4 walls, skirting, cornice,
    // wall panels, AO grounding strips. Door gap left in south wall.
    private static func shell(_ holder: Entity, _ bank: CityMeshBank,
                              w: Float, d: Float, h: Float,
                              floor: RealityKit.Material, wall: RealityKit.Material,
                              trim: RealityKit.Material, tag: String) {
        box(holder, bank, SIMD3(w, 0.1, d), floor, SIMD3(0, -0.05, 0), tag + "Floor")
        box(holder, bank, SIMD3(w, 0.15, d), cream, SIMD3(0, h + 0.07, 0), tag + "Ceiling")
        box(holder, bank, SIMD3(w, h, 0.25), wall, SIMD3(0, h / 2, -d / 2), tag + "WallN")
        box(holder, bank, SIMD3(0.25, h, d), wall, SIMD3(-w / 2, h / 2, 0), tag + "WallW")
        box(holder, bank, SIMD3(0.25, h, d), wall, SIMD3(w / 2, h / 2, 0), tag + "WallE")
        // south wall with 3m door opening
        let seg = (w - 3) / 2
        box(holder, bank, SIMD3(seg, h, 0.25), wall, SIMD3(-(1.5 + seg / 2), h / 2, d / 2), tag + "WallSL")
        box(holder, bank, SIMD3(seg, h, 0.25), wall, SIMD3(1.5 + seg / 2, h / 2, d / 2), tag + "WallSR")
        box(holder, bank, SIMD3(3, h - 3.2, 0.25), wall, SIMD3(0, 3.2 + (h - 3.2) / 2, d / 2), tag + "Lintel")
        // skirting + cornice + AO strips
        for (sx, sz, sw, sd) in [(Float(0), -d / 2 + 0.16, w, Float(0.08)),
                                 (Float(0), d / 2 - 0.16, w, Float(0.08)),
                                 (-w / 2 + 0.16, Float(0), Float(0.08), d),
                                 (w / 2 - 0.16, Float(0), Float(0.08), d)] {
            box(holder, bank, SIMD3(sw, 0.22, sd), trim, SIMD3(sx, 0.11, sz), tag + "Skirt")
            box(holder, bank, SIMD3(sw, 0.28, sd), trim, SIMD3(sx, h - 0.14, sz), tag + "Cornice")
            box(holder, bank, SIMD3(sw, 0.02, sd + 0.3), aoStrip, SIMD3(sx, 0.012, sz), tag + "AO")
        }
        // recessed wall panels (interior-mapping depth) north wall
        var x = -w / 2 + 2
        while x < w / 2 - 1 {
            box(holder, bank, SIMD3(1.6, h - 1.6, 0.06), trim, SIMD3(x, h / 2, -d / 2 + 0.16), tag + "Panel")
            box(holder, bank, SIMD3(1.3, h - 1.9, 0.06), wall, SIMD3(x, h / 2, -d / 2 + 0.2), tag + "PanelIn")
            x += 2.6
        }
    }

    private static func column(_ holder: Entity, _ bank: CityMeshBank,
                               _ at: SIMD3<Float>, _ h: Float, _ tag: String) {
        cyl(holder, bank, 0.5, 0.55, brass, SIMD3(at.x, 0.25, at.z), tag + "Base")
        cyl(holder, bank, h - 1, 0.42, marble, SIMD3(at.x, h / 2, at.z), tag + "Shaft")
        cyl(holder, bank, 0.35, 0.58, brass, SIMD3(at.x, h - 0.35, at.z), tag + "Capital")
        // fluting rings
        for i in 1...4 {
            cyl(holder, bank, 0.06, 0.45, marbleDk,
                SIMD3(at.x, Float(i) * h / 5, at.z), tag + "Ring")
        }
    }

    private static func sofa(_ holder: Entity, _ bank: CityMeshBank,
                             _ at: SIMD3<Float>, _ mat: RealityKit.Material,
                             _ yaw: Float, _ tag: String) {
        let g = Entity(); g.position = at
        g.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        holder.addChild(g)
        box(g, bank, SIMD3(2.4, 0.45, 0.95), mat, SIMD3(0, 0.35, 0), tag + "Seat")
        box(g, bank, SIMD3(2.4, 0.75, 0.25), mat, SIMD3(0, 0.75, -0.38), tag + "Back")
        box(g, bank, SIMD3(0.28, 0.35, 0.95), mat, SIMD3(-1.15, 0.65, 0), tag + "ArmL")
        box(g, bank, SIMD3(0.28, 0.35, 0.95), mat, SIMD3(1.15, 0.65, 0), tag + "ArmR")
        for cx: Float in [-0.58, 0.58] {
            box(g, bank, SIMD3(1.05, 0.16, 0.8), cream, SIMD3(cx, 0.62, 0.02), tag + "Cushion")
        }
    }

    private static func plant(_ holder: Entity, _ bank: CityMeshBank,
                              _ at: SIMD3<Float>, _ tag: String) {
        cyl(holder, bank, 0.7, 0.38, brass, SIMD3(at.x, 0.35, at.z), tag + "Pot")
        cyl(holder, bank, 0.9, 0.06, walnut, SIMD3(at.x, 1.1, at.z), tag + "Stem")
        for i in 0..<7 {
            let a = Float(i) * 0.9
            box(holder, bank, SIMD3(0.16, 0.9, 0.05), leaf,
                SIMD3(at.x + cos(a) * 0.3, 1.75, at.z + sin(a) * 0.3), tag + "Leaf", yaw: a)
        }
    }

    private static func chandelier(_ holder: Entity, _ bank: CityMeshBank,
                                   _ at: SIMD3<Float>, _ tag: String) {
        cyl(holder, bank, 1.2, 0.04, brass, SIMD3(at.x, at.y + 0.6, at.z), tag + "Rod")
        cyl(holder, bank, 0.12, 0.95, brass, at, tag + "Ring")
        cyl(holder, bank, 0.1, 0.55, brass, SIMD3(at.x, at.y - 0.35, at.z), tag + "Ring2")
        for i in 0..<10 {
            let a = Float(i) / 10 * 2 * .pi
            cyl(holder, bank, 0.28, 0.07, warmLamp,
                SIMD3(at.x + cos(a) * 0.95, at.y + 0.18, at.z + sin(a) * 0.95), tag + "Bulb")
        }
        light(holder, SIMD3(at.x, at.y - 0.4, at.z),
              UIColor(red: 1, green: 0.85, blue: 0.6, alpha: 1), 9000, 18)
    }

    // MARK: Royal Hotel lobby 26 x 18 x 7
    static func buildRoyalHotel(holder: Entity, bank: CityMeshBank) {
        shell(holder, bank, w: 26, d: 18, h: 7, floor: marble, wall: cream, trim: walnut, tag: "hotel")
        // marble checker inlay + red runner to desk
        for ix in -5...5 { for iz in -3...3 where (ix + iz) % 2 == 0 {
            box(holder, bank, SIMD3(1.9, 0.02, 1.9), marbleDk,
                SIMD3(Float(ix) * 2, 0.012, Float(iz) * 2), "hotelChecker")
        } }
        box(holder, bank, SIMD3(3.2, 0.03, 13), carpet, SIMD3(0, 0.02, 1.5), "hotelRunner")
        box(holder, bank, SIMD3(3.5, 0.015, 13.3), brass, SIMD3(0, 0.008, 1.5), "hotelRunnerTrim")
        for cx: Float in [-8, 8] { for cz: Float in [-5, 0, 5] {
            column(holder, bank, SIMD3(cx, 0, cz), 7, "hotelCol")
        } }
        chandelier(holder, bank, SIMD3(0, 5.4, 0), "hotelChand")
        chandelier(holder, bank, SIMD3(-8, 5.4, 0), "hotelChandL")
        chandelier(holder, bank, SIMD3(8, 5.4, 0), "hotelChandR")
        // reception desk, backlit crest wall, key niches
        box(holder, bank, SIMD3(7, 1.15, 1.1), walnut, SIMD3(0, 0.58, -6.4), "hotelDesk")
        box(holder, bank, SIMD3(7.4, 0.1, 1.4), marble, SIMD3(0, 1.2, -6.4), "hotelDeskTop")
        box(holder, bank, SIMD3(7, 0.5, 0.06), brass, SIMD3(0, 0.55, -5.82), "hotelDeskBand")
        box(holder, bank, SIMD3(9, 4.6, 0.15), walnut, SIMD3(0, 3.4, -8.6), "hotelCrestWall")
        cyl(holder, bank, 0.12, 0.85, neon, SIMD3(0, 4.6, -8.45), "hotelCrest")
        for i in 0..<12 {
            box(holder, bank, SIMD3(0.42, 0.55, 0.08), i % 3 == 0 ? warmLamp : brass,
                SIMD3(-3.3 + Float(i) * 0.6, 2.4, -8.48), "hotelKeyNiche")
        }
        for dx: Float in [-2.2, 0, 2.2] {
            box(holder, bank, SIMD3(0.7, 0.45, 0.05), navy, SIMD3(dx, 1.55, -6.2), "hotelMonitor")
        }
        // lounge clusters, tables, lamps, plants, art, elevators
        sofa(holder, bank, SIMD3(-5.5, 0, 2.5), velvetT, .pi / 2, "hotelSofaL")
        sofa(holder, bank, SIMD3(5.5, 0, 2.5), velvetT, -.pi / 2, "hotelSofaR")
        sofa(holder, bank, SIMD3(0, 0, 6.2), leather, .pi, "hotelSofaC")
        for tx: Float in [-3.4, 3.4] {
            cyl(holder, bank, 0.08, 0.75, marble, SIMD3(tx, 0.55, 2.5), "hotelTable")
            cyl(holder, bank, 0.55, 0.08, brass, SIMD3(tx, 0.28, 2.5), "hotelTableLeg")
            cyl(holder, bank, 1.5, 0.05, brass, SIMD3(tx, 0.75, 5.2), "hotelLampPole")
            cyl(holder, bank, 0.45, 0.34, warmLamp, SIMD3(tx, 1.65, 5.2), "hotelLampShade")
        }
        light(holder, SIMD3(0, 2.2, 3), UIColor(red: 1, green: 0.85, blue: 0.62, alpha: 1), 3500, 12)
        for px: Float in [-11, 11] { for pz: Float in [-7, 7] {
            plant(holder, bank, SIMD3(px, 0, pz), "hotelPlant")
        } }
        for ex: Float in [-10.5, 10.5] {
            box(holder, bank, SIMD3(2.2, 3.4, 0.18), brass, SIMD3(ex, 1.7, -8.75), "hotelElevator")
            box(holder, bank, SIMD3(0.06, 3.4, 0.06), marbleDk, SIMD3(ex, 1.7, -8.62), "hotelElevSplit")
            box(holder, bank, SIMD3(0.5, 0.18, 0.08), warmLamp, SIMD3(ex, 3.65, -8.62), "hotelElevLight")
        }
        for ax: Float in [-12.8, 12.8] { for az: Float in [-3.5, 3.5] {
            box(holder, bank, SIMD3(0.1, 2.2, 1.6), brass, SIMD3(ax, 3.4, az), "hotelArtFrame")
            box(holder, bank, SIMD3(0.12, 1.9, 1.3), az > 0 ? velvetR : velvetT,
                SIMD3(ax, 3.4, az), "hotelArt")
        } }
        // grand stair hint west, luggage cart east
        for i in 0..<8 {
            box(holder, bank, SIMD3(2.6, 0.22, 0.42), marble,
                SIMD3(-11.2, 0.11 + Float(i) * 0.22, -2 + Float(i) * 0.42), "hotelStair")
        }
        box(holder, bank, SIMD3(1.1, 0.12, 0.7), brass, SIMD3(10.8, 0.45, 4.5), "hotelCart")
        box(holder, bank, SIMD3(0.8, 0.65, 0.45), leather, SIMD3(10.8, 0.85, 4.5), "hotelCase")
        box(holder, bank, SIMD3(0.65, 0.5, 0.4), velvetR, SIMD3(10.8, 1.4, 4.5), "hotelCase2")
    }

    // MARK: Velvet Cinema lobby + auditorium 24 x 30 x 8
    static func buildVelvetCinema(holder: Entity, bank: CityMeshBank) {
        shell(holder, bank, w: 24, d: 30, h: 8, floor: carpet, wall: navy, trim: brass, tag: "cinema")
        // patterned carpet diamonds (from screenshot motif, denser)
        for ix in -5...5 { for iz in -7...7 where (ix + iz) % 2 == 0 {
            box(holder, bank, SIMD3(0.85, 0.02, 0.85), brass,
                SIMD3(Float(ix) * 2, 0.012, Float(iz) * 2), "cinemaDiamond", yaw: .pi / 4)
        } }
        // neon cove strips + ceiling starfield
        for sx: Float in [-11.7, 11.7] {
            box(holder, bank, SIMD3(0.1, 0.12, 29), neon, SIMD3(sx, 6.9, 0), "cinemaCove")
        }
        for i in 0..<60 {
            let px = Float((i * 37) % 21) - 10.5
            let pz = Float((i * 53) % 27) - 13.5
            cyl(holder, bank, 0.05, 0.07, warmLamp, SIMD3(px, 7.9, pz), "cinemaStar")
        }
        // concession counter south, poster cases, ticket kiosks
        box(holder, bank, SIMD3(10, 1.15, 1.2), walnut, SIMD3(0, 0.58, 12.6), "cinemaCounter")
        box(holder, bank, SIMD3(10.4, 0.1, 1.5), marble, SIMD3(0, 1.2, 12.6), "cinemaCounterTop")
        box(holder, bank, SIMD3(10, 0.35, 0.08), neon, SIMD3(0, 0.7, 11.95), "cinemaCounterGlow")
        for i in 0..<5 {
            cyl(holder, bank, 0.55, 0.3, warmLamp, SIMD3(-4 + Float(i) * 2, 1.55, 12.6), "cinemaPopcorn")
            box(holder, bank, SIMD3(1.5, 2.3, 0.1), brass, SIMD3(-9.6 + Float(i) * 4.8, 3.6, 14.75), "cinemaPosterFrame")
            box(holder, bank, SIMD3(1.25, 2.05, 0.12), [velvetR, velvetT, navy, leather, carpet][i],
                SIMD3(-9.6 + Float(i) * 4.8, 3.6, 14.72), "cinemaPoster")
        }
        light(holder, SIMD3(0, 3.4, 11), UIColor(red: 1, green: 0.8, blue: 0.55, alpha: 1), 6000, 15)
        // acoustic wall fins (shape grammar) both sides
        for side: Float in [-1, 1] {
            var z: Float = -13
            var k = 0
            while z < 10 {
                box(holder, bank, SIMD3(0.35, 6.4, 0.9), k % 2 == 0 ? navy : velvetR,
                    SIMD3(side * 11.6, 3.6, z), "cinemaFin")
                z += 1.5; k += 1
            }
        }
        // screen wall north: curved feel via 3 panels, curtains, masking
        box(holder, bank, SIMD3(15, 6.2, 0.25), screen, SIMD3(0, 4.1, -14.6), "cinemaScreen")
        box(holder, bank, SIMD3(4.5, 6.2, 0.25), screen, SIMD3(-9.4, 4.1, -14.1), "cinemaScreenL", yaw: 0.32)
        box(holder, bank, SIMD3(4.5, 6.2, 0.25), screen, SIMD3(9.4, 4.1, -14.1), "cinemaScreenR", yaw: -0.32)
        for cx: Float in [-11.2, 11.2] {
            for i in 0..<6 {
                cyl(holder, bank, 7.4, 0.34, velvetR,
                    SIMD3(cx + Float(i) * 0.42 * (cx < 0 ? 1 : -1), 3.9, -14.2), "cinemaCurtain")
            }
        }
        box(holder, bank, SIMD3(23, 0.9, 0.4), velvetR, SIMD3(0, 7.55, -14.3), "cinemaValance")
        light(holder, SIMD3(0, 4.5, -11), UIColor(red: 0.8, green: 0.88, blue: 1, alpha: 1), 8000, 20)
        // raked stadium seating: 8 rows, aisle step lights, cupholders
        for row in 0..<8 {
            let rz = -8.5 + Float(row) * 2.1
            let ry = Float(row) * 0.42
            box(holder, bank, SIMD3(20, 0.42 + ry, 2.1), marbleDk, SIMD3(0, (0.42 + ry) / 2, rz), "cinemaRake")
            for seat in 0..<12 where seat != 5 && seat != 6 {
                let sx = -9.35 + Float(seat) * 1.7
                box(holder, bank, SIMD3(1.25, 0.32, 1.05), velvetR, SIMD3(sx, 0.62 + ry, rz), "cinemaSeat")
                box(holder, bank, SIMD3(1.25, 1.05, 0.28), velvetR, SIMD3(sx, 1.05 + ry, rz + 0.5), "cinemaSeatBack")
                box(holder, bank, SIMD3(0.22, 0.5, 0.9), leather, SIMD3(sx + 0.72, 0.85 + ry, rz), "cinemaArm")
            }
            for ax: Float in [-0.85, 0.85] {
                box(holder, bank, SIMD3(0.5, 0.07, 0.16), warmLamp, SIMD3(ax, 0.48 + ry, rz - 0.95), "cinemaStepLight")
            }
        }
        // projector beam housing rear + exit signs
        box(holder, bank, SIMD3(1.2, 0.8, 1.6), marbleDk, SIMD3(0, 6.8, 13.8), "cinemaProjector")
        cyl(holder, bank, 0.3, 0.22, screen, SIMD3(0, 6.8, 12.9), "cinemaLens")
        for ex: Float in [-11.6, 11.6] {
            box(holder, bank, SIMD3(0.12, 0.45, 1.3), glow(UIColor(red: 0.2, green: 1, blue: 0.45, alpha: 1), 2),
                SIMD3(ex, 3.6, 8), "cinemaExit")
        }
    }
}
