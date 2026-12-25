//
//  CityAtmosphere.swift
//  Velvet City
//
//  Smooth 24 hour lighting sample for Velvet City.
//  Keyframes cover dawn, morning, midday, golden hour,
//  dusk and night. CityEnvironment and the chunk
//  streamer read one sample; they never rebuild
//  geometry on a clock tick.
//

import Foundation
import simd

/// One interpolated lighting moment. All colours are
/// linear 0...1 RGB. Glow values are 0...1 ramps.
struct CityAtmosphereSample: Sendable {
    var hours: Float
    var phase: CityTimePhase
    var daylight: Float
    var nightFactor: Float
    var duskFactor: Float
    var dawnFactor: Float
    var skyHorizon: SIMD3<Float>
    var skyMid: SIMD3<Float>
    var skyZenith: SIMD3<Float>
    var skyCeiling: SIMD3<Float>
    var sunColor: SIMD3<Float>
    var sunIntensity: Float
    var moonIntensity: Float
    var ambientColor: SIMD3<Float>
    var ambientIntensity: Float
    var lampGlow: Float
    var windowGlow: Float
    var neonGlow: Float
    var starVisibility: Float
    var hazeColor: SIMD3<Float>
    var hazeOpacity: Float
    var iblExponent: Float
    var sunAngle: Float
    var sunSin: Float
    var moonSin: Float
}

enum CityAtmosphere {

    /// Sun clears the horizon a little after 5:00 and
    /// drops a little before 19:30, so dawn and dusk
    /// have room to breathe.
    static let sunriseHour: Float = 5.35
    static let sunsetHour: Float = 19.15

    static func sample(hours: Float) -> CityAtmosphereSample {
        let wrapped = CityClock.wrapHours(hours)
        let phase = CityTimePhase.phase(at: wrapped)
        let pair = surroundingKeys(wrapped)
        let span = hourSpan(from: pair.0.hour, to: pair.1.hour)
        let travelled = hourSpan(from: pair.0.hour, to: wrapped)
        let t = span > 0.0001 ? smoothstep(0, 1, travelled / span) : 0
        let a = pair.0
        let b = pair.1

        let sunAngle = sunAngle(hours: wrapped)
        let sunSin = sin(sunAngle)
        let moonSin = sin(sunAngle + Float.pi)

        let daylight = mix(a.daylight, b.daylight, t)
        let nightFactor = 1 - daylight
        return CityAtmosphereSample(
            hours: wrapped,
            phase: phase,
            daylight: daylight,
            nightFactor: nightFactor,
            duskFactor: mix(a.duskFactor, b.duskFactor, t),
            dawnFactor: mix(a.dawnFactor, b.dawnFactor, t),
            skyHorizon: mix(a.skyHorizon, b.skyHorizon, t),
            skyMid: mix(a.skyMid, b.skyMid, t),
            skyZenith: mix(a.skyZenith, b.skyZenith, t),
            skyCeiling: mix(a.skyCeiling, b.skyCeiling, t),
            sunColor: mix(a.sunColor, b.sunColor, t),
            sunIntensity: mix(a.sunIntensity, b.sunIntensity, t),
            moonIntensity: mix(a.moonIntensity, b.moonIntensity, t),
            ambientColor: mix(a.ambientColor, b.ambientColor, t),
            ambientIntensity: mix(a.ambientIntensity, b.ambientIntensity, t),
            lampGlow: mix(a.lampGlow, b.lampGlow, t),
            windowGlow: mix(a.windowGlow, b.windowGlow, t),
            neonGlow: mix(a.neonGlow, b.neonGlow, t),
            starVisibility: mix(a.starVisibility, b.starVisibility, t),
            hazeColor: mix(a.hazeColor, b.hazeColor, t),
            hazeOpacity: mix(a.hazeOpacity, b.hazeOpacity, t),
            iblExponent: mix(a.iblExponent, b.iblExponent, t),
            sunAngle: sunAngle,
            sunSin: sunSin,
            moonSin: moonSin)
    }

    /// Day arc from sunrise to sunset, then the moon
    /// takes the opposite side through the night.
    static func sunAngle(hours: Float) -> Float {
        let wrapped = CityClock.wrapHours(hours)
        let dayLength = sunsetHour - sunriseHour
        if wrapped >= sunriseHour && wrapped <= sunsetHour {
            return (wrapped - sunriseHour) / dayLength * Float.pi
        }
        let nightLength = 24 - dayLength
        let nightHours: Float
        if wrapped > sunsetHour {
            nightHours = wrapped - sunsetHour
        } else {
            nightHours = wrapped + (24 - sunsetHour)
        }
        return Float.pi + nightHours / nightLength * Float.pi
    }

    // MARK: - Keyframes

    private struct Key {
        var hour: Float
        var daylight: Float
        var duskFactor: Float
        var dawnFactor: Float
        var skyHorizon: SIMD3<Float>
        var skyMid: SIMD3<Float>
        var skyZenith: SIMD3<Float>
        var skyCeiling: SIMD3<Float>
        var sunColor: SIMD3<Float>
        var sunIntensity: Float
        var moonIntensity: Float
        var ambientColor: SIMD3<Float>
        var ambientIntensity: Float
        var lampGlow: Float
        var windowGlow: Float
        var neonGlow: Float
        var starVisibility: Float
        var hazeColor: SIMD3<Float>
        var hazeOpacity: Float
        var iblExponent: Float
    }

    /// Hours wrap, so 24 is stored as a copy of midnight
    /// and interpolation across 20:30...5:00 stays smooth.
    private static let keys: [Key] = [
        Key(hour: 0.0,
            daylight: 0.08, duskFactor: 0.0, dawnFactor: 0.0,
            skyHorizon: SIMD3(0.11, 0.11, 0.22),
            skyMid: SIMD3(0.06, 0.08, 0.19),
            skyZenith: SIMD3(0.025, 0.04, 0.11),
            skyCeiling: SIMD3(0.015, 0.025, 0.08),
            sunColor: SIMD3(0.35, 0.28, 0.40),
            sunIntensity: 0,
            moonIntensity: 780,
            ambientColor: SIMD3(0.46, 0.54, 0.86),
            ambientIntensity: 2900,
            lampGlow: 0.92, windowGlow: 1.0, neonGlow: 1.0,
            starVisibility: 1.0,
            hazeColor: SIMD3(0.12, 0.11, 0.22),
            hazeOpacity: 0.22,
            iblExponent: 0.24),
        Key(hour: 5.0,
            daylight: 0.08, duskFactor: 0.05, dawnFactor: 0.35,
            skyHorizon: SIMD3(0.42, 0.22, 0.38),
            skyMid: SIMD3(0.18, 0.16, 0.36),
            skyZenith: SIMD3(0.06, 0.08, 0.22),
            skyCeiling: SIMD3(0.03, 0.04, 0.12),
            sunColor: SIMD3(1.0, 0.55, 0.38),
            sunIntensity: 400,
            moonIntensity: 280,
            ambientColor: SIMD3(0.55, 0.48, 0.72),
            ambientIntensity: 2800,
            lampGlow: 0.82, windowGlow: 0.70, neonGlow: 0.78,
            starVisibility: 0.55,
            hazeColor: SIMD3(0.38, 0.22, 0.36),
            hazeOpacity: 0.26,
            iblExponent: 0.18),
        Key(hour: 6.0,
            daylight: 0.38, duskFactor: 0.10, dawnFactor: 1.0,
            skyHorizon: SIMD3(0.98, 0.62, 0.48),
            skyMid: SIMD3(0.72, 0.48, 0.58),
            skyZenith: SIMD3(0.22, 0.28, 0.55),
            skyCeiling: SIMD3(0.16, 0.22, 0.48),
            sunColor: SIMD3(1.0, 0.62, 0.38),
            sunIntensity: 2800,
            moonIntensity: 40,
            ambientColor: SIMD3(0.92, 0.72, 0.62),
            ambientIntensity: 4600,
            lampGlow: 0.38, windowGlow: 0.28, neonGlow: 0.42,
            starVisibility: 0.12,
            hazeColor: SIMD3(0.86, 0.52, 0.46),
            hazeOpacity: 0.30,
            iblExponent: 0.28),
        Key(hour: 7.0,
            daylight: 0.72, duskFactor: 0.0, dawnFactor: 0.45,
            skyHorizon: SIMD3(0.92, 0.78, 0.62),
            skyMid: SIMD3(0.62, 0.74, 0.92),
            skyZenith: SIMD3(0.32, 0.54, 0.90),
            skyCeiling: SIMD3(0.26, 0.48, 0.86),
            sunColor: SIMD3(1.0, 0.86, 0.62),
            sunIntensity: 5200,
            moonIntensity: 0,
            ambientColor: SIMD3(0.95, 0.88, 0.78),
            ambientIntensity: 6800,
            lampGlow: 0.06, windowGlow: 0.08, neonGlow: 0.22,
            starVisibility: 0.0,
            hazeColor: SIMD3(0.78, 0.74, 0.70),
            hazeOpacity: 0.18,
            iblExponent: 0.40),
        Key(hour: 9.0,
            daylight: 0.92, duskFactor: 0.0, dawnFactor: 0.08,
            skyHorizon: SIMD3(0.86, 0.90, 0.98),
            skyMid: SIMD3(0.48, 0.74, 0.98),
            skyZenith: SIMD3(0.28, 0.56, 0.96),
            skyCeiling: SIMD3(0.24, 0.50, 0.94),
            sunColor: SIMD3(1.0, 0.97, 0.92),
            sunIntensity: 4200,
            moonIntensity: 0,
            ambientColor: SIMD3(0.78, 0.86, 0.98),
            ambientIntensity: 7200,
            lampGlow: 0.0, windowGlow: 0.04, neonGlow: 0.16,
            starVisibility: 0.0,
            hazeColor: SIMD3(0.70, 0.80, 0.90),
            hazeOpacity: 0.14,
            iblExponent: 0.72),
        Key(hour: 11.0,
            daylight: 1.0, duskFactor: 0.0, dawnFactor: 0.0,
            skyHorizon: SIMD3(0.82, 0.90, 0.98),
            skyMid: SIMD3(0.42, 0.72, 0.98),
            skyZenith: SIMD3(0.24, 0.52, 0.96),
            skyCeiling: SIMD3(0.20, 0.46, 0.94),
            sunColor: SIMD3(1.0, 0.98, 0.94),
            sunIntensity: 4600,
            moonIntensity: 0,
            ambientColor: SIMD3(0.76, 0.86, 0.98),
            ambientIntensity: 7600,
            lampGlow: 0.0, windowGlow: 0.03, neonGlow: 0.14,
            starVisibility: 0.0,
            hazeColor: SIMD3(0.68, 0.80, 0.92),
            hazeOpacity: 0.12,
            iblExponent: 0.78),
        Key(hour: 14.0,
            daylight: 1.0, duskFactor: 0.0, dawnFactor: 0.0,
            skyHorizon: SIMD3(0.74, 0.84, 0.96),
            skyMid: SIMD3(0.42, 0.68, 0.96),
            skyZenith: SIMD3(0.22, 0.50, 0.94),
            skyCeiling: SIMD3(0.18, 0.44, 0.90),
            sunColor: SIMD3(1.0, 0.96, 0.88),
            sunIntensity: 6800,
            moonIntensity: 0,
            ambientColor: SIMD3(0.88, 0.90, 0.98),
            ambientIntensity: 8400,
            lampGlow: 0.0, windowGlow: 0.04, neonGlow: 0.16,
            starVisibility: 0.0,
            hazeColor: SIMD3(0.70, 0.78, 0.88),
            hazeOpacity: 0.13,
            iblExponent: 0.52),
        Key(hour: 16.5,
            daylight: 0.88, duskFactor: 0.28, dawnFactor: 0.0,
            skyHorizon: SIMD3(0.96, 0.72, 0.42),
            skyMid: SIMD3(0.78, 0.58, 0.48),
            skyZenith: SIMD3(0.28, 0.42, 0.78),
            skyCeiling: SIMD3(0.22, 0.34, 0.70),
            sunColor: SIMD3(1.0, 0.78, 0.42),
            sunIntensity: 5600,
            moonIntensity: 0,
            ambientColor: SIMD3(0.98, 0.82, 0.62),
            ambientIntensity: 7000,
            lampGlow: 0.12, windowGlow: 0.18, neonGlow: 0.28,
            starVisibility: 0.0,
            hazeColor: SIMD3(0.90, 0.58, 0.36),
            hazeOpacity: 0.22,
            iblExponent: 0.42),
        Key(hour: 18.0,
            daylight: 0.52, duskFactor: 1.0, dawnFactor: 0.0,
            skyHorizon: SIMD3(0.98, 0.42, 0.16),
            skyMid: SIMD3(0.86, 0.38, 0.32),
            skyZenith: SIMD3(0.22, 0.24, 0.52),
            skyCeiling: SIMD3(0.16, 0.18, 0.44),
            sunColor: SIMD3(1.0, 0.48, 0.18),
            sunIntensity: 3400,
            moonIntensity: 40,
            ambientColor: SIMD3(0.95, 0.62, 0.42),
            ambientIntensity: 4800,
            lampGlow: 0.48, windowGlow: 0.52, neonGlow: 0.58,
            starVisibility: 0.08,
            hazeColor: SIMD3(0.92, 0.40, 0.28),
            hazeOpacity: 0.32,
            iblExponent: 0.34),
        Key(hour: 19.0,
            daylight: 0.28, duskFactor: 0.72, dawnFactor: 0.0,
            skyHorizon: SIMD3(0.62, 0.28, 0.42),
            skyMid: SIMD3(0.32, 0.22, 0.48),
            skyZenith: SIMD3(0.10, 0.12, 0.34),
            skyCeiling: SIMD3(0.06, 0.08, 0.24),
            sunColor: SIMD3(0.95, 0.38, 0.28),
            sunIntensity: 900,
            moonIntensity: 180,
            ambientColor: SIMD3(0.62, 0.48, 0.72),
            ambientIntensity: 3200,
            lampGlow: 0.78, windowGlow: 0.80, neonGlow: 0.84,
            starVisibility: 0.35,
            hazeColor: SIMD3(0.42, 0.22, 0.40),
            hazeOpacity: 0.30,
            iblExponent: 0.24),
        Key(hour: 20.5,
            daylight: 0.10, duskFactor: 0.12, dawnFactor: 0.0,
            skyHorizon: SIMD3(0.15, 0.13, 0.27),
            skyMid: SIMD3(0.08, 0.10, 0.22),
            skyZenith: SIMD3(0.03, 0.045, 0.13),
            skyCeiling: SIMD3(0.02, 0.03, 0.09),
            sunColor: SIMD3(0.40, 0.28, 0.38),
            sunIntensity: 0,
            moonIntensity: 720,
            ambientColor: SIMD3(0.48, 0.56, 0.88),
            ambientIntensity: 3000,
            lampGlow: 0.92, windowGlow: 1.0, neonGlow: 1.0,
            starVisibility: 0.92,
            hazeColor: SIMD3(0.16, 0.13, 0.26),
            hazeOpacity: 0.24,
            iblExponent: 0.25),
        Key(hour: 24.0,
            daylight: 0.08, duskFactor: 0.0, dawnFactor: 0.0,
            skyHorizon: SIMD3(0.11, 0.11, 0.22),
            skyMid: SIMD3(0.06, 0.08, 0.19),
            skyZenith: SIMD3(0.025, 0.04, 0.11),
            skyCeiling: SIMD3(0.015, 0.025, 0.08),
            sunColor: SIMD3(0.35, 0.28, 0.40),
            sunIntensity: 0,
            moonIntensity: 780,
            ambientColor: SIMD3(0.46, 0.54, 0.86),
            ambientIntensity: 2900,
            lampGlow: 0.92, windowGlow: 1.0, neonGlow: 1.0,
            starVisibility: 1.0,
            hazeColor: SIMD3(0.12, 0.11, 0.22),
            hazeOpacity: 0.22,
            iblExponent: 0.24)
    ]

    private static func surroundingKeys(_ hours: Float) -> (Key, Key) {
        let wrapped = hours >= 24 ? 0 : hours
        for index in 0..<(keys.count - 1) {
            let left = keys[index]
            let right = keys[index + 1]
            if wrapped >= left.hour && wrapped <= right.hour {
                return (left, right)
            }
        }
        return (keys[0], keys[1])
    }

    private static func hourSpan(from start: Float, to end: Float) -> Float {
        var delta = end - start
        if delta < 0 { delta += 24 }
        return delta
    }

    private static func mix(_ a: Float, _ b: Float, _ t: Float) -> Float {
        a + (b - a) * t
    }

    private static func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>,
                            _ t: Float) -> SIMD3<Float> {
        a + (b - a) * t
    }

    private static func smoothstep(_ edge0: Float, _ edge1: Float,
                                   _ value: Float) -> Float {
        let t = min(max((value - edge0) / (edge1 - edge0), 0), 1)
        return t * t * (3 - 2 * t)
    }
}
