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
    static var sunriseHour: Float { Float(VelvetPackStore.number("weather.sunriseHour", 5.35)) }
    static var sunsetHour: Float { Float(VelvetPackStore.number("weather.sunsetHour", 19.15)) }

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
            daylight: min(1, max(0, daylight * Float(VelvetPackStore.number("weather.daylightScale", 1)))),
            nightFactor: nightFactor,
            duskFactor: mix(a.duskFactor, b.duskFactor, t),
            dawnFactor: mix(a.dawnFactor, b.dawnFactor, t),
            skyHorizon: mix(a.skyHorizon, b.skyHorizon, t),
            skyMid: mix(a.skyMid, b.skyMid, t),
            skyZenith: mix(a.skyZenith, b.skyZenith, t),
            skyCeiling: mix(a.skyCeiling, b.skyCeiling, t),
            sunColor: mix(a.sunColor, b.sunColor, t),
            sunIntensity: mix(a.sunIntensity, b.sunIntensity, t) * Float(VelvetPackStore.number("weather.sunIntensityScale", 1)),
            moonIntensity: mix(a.moonIntensity, b.moonIntensity, t) * Float(VelvetPackStore.number("weather.moonIntensityScale", 1)),
            ambientColor: mix(a.ambientColor, b.ambientColor, t),
            ambientIntensity: mix(a.ambientIntensity, b.ambientIntensity, t) * Float(VelvetPackStore.number("weather.ambientIntensityScale", 1)),
            lampGlow: VelvetPackStore.flag("weather.lampsEnabled", true) ? mix(a.lampGlow, b.lampGlow, t) * Float(VelvetPackStore.number("weather.lampGlowScale", 1)) : 0,
            windowGlow: mix(a.windowGlow, b.windowGlow, t) * Float(VelvetPackStore.number("weather.windowGlowScale", 1)),
            neonGlow: VelvetPackStore.flag("weather.neonEnabled", true) ? mix(a.neonGlow, b.neonGlow, t) * Float(VelvetPackStore.number("weather.neonGlowScale", 1)) : 0,
            starVisibility: VelvetPackStore.flag("weather.starsEnabled", true) ? mix(a.starVisibility, b.starVisibility, t) * Float(VelvetPackStore.number("weather.starVisibilityScale", 1)) : 0,
            hazeColor: mix(a.hazeColor, b.hazeColor, t),
            hazeOpacity: mix(a.hazeOpacity, b.hazeOpacity, t) * Float(VelvetPackStore.number("weather.fogDensity", 1)),
            iblExponent: mix(a.iblExponent, b.iblExponent, t) * Float(VelvetPackStore.number("weather.iblScale", 1)),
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
            skyHorizon: SIMD3(0.76, 0.90, 1.0),
            skyMid: SIMD3(0.32, 0.66, 0.99),
            skyZenith: SIMD3(0.11, 0.44, 0.95),
            skyCeiling: SIMD3(0.08, 0.36, 0.90),
            sunColor: SIMD3(1.0, 0.99, 0.96),
            sunIntensity: 6800,
            moonIntensity: 0,
            ambientColor: SIMD3(0.86, 0.93, 1.0),
            ambientIntensity: 8800,
            lampGlow: 0.0, windowGlow: 0.02, neonGlow: 0.16,
            starVisibility: 0.0,
            hazeColor: SIMD3(0.72, 0.86, 0.98),
            hazeOpacity: 0.10,
            iblExponent: 0.96),
        Key(hour: 14.0,
            daylight: 1.0, duskFactor: 0.0, dawnFactor: 0.0,
            skyHorizon: SIMD3(0.78, 0.91, 1.0),
            skyMid: SIMD3(0.30, 0.64, 0.99),
            skyZenith: SIMD3(0.10, 0.43, 0.95),
            skyCeiling: SIMD3(0.07, 0.35, 0.89),
            sunColor: SIMD3(1.0, 0.98, 0.93),
            sunIntensity: 7600,
            moonIntensity: 0,
            ambientColor: SIMD3(0.90, 0.94, 1.0),
            ambientIntensity: 9400,
            lampGlow: 0.0, windowGlow: 0.02, neonGlow: 0.18,
            starVisibility: 0.0,
            hazeColor: SIMD3(0.74, 0.86, 0.98),
            hazeOpacity: 0.10,
            iblExponent: 0.98),
        Key(hour: 16.5,
            daylight: 0.95, duskFactor: 0.16, dawnFactor: 0.0,
            skyHorizon: SIMD3(0.99, 0.72, 0.46),
            skyMid: SIMD3(0.52, 0.58, 0.86),
            skyZenith: SIMD3(0.18, 0.38, 0.78),
            skyCeiling: SIMD3(0.14, 0.30, 0.70),
            sunColor: SIMD3(1.0, 0.78, 0.52),
            sunIntensity: 5200,
            moonIntensity: 0,
            ambientColor: SIMD3(0.92, 0.78, 0.78),
            ambientIntensity: 5600,
            lampGlow: 0.22, windowGlow: 0.30, neonGlow: 0.48,
            starVisibility: 0.0,
            hazeColor: SIMD3(0.86, 0.80, 0.82),
            hazeOpacity: 0.14,
            iblExponent: 0.82),
        Key(hour: 18.0,
            daylight: 0.58, duskFactor: 0.95, dawnFactor: 0.0,
            skyHorizon: SIMD3(1.0, 0.47, 0.20),
            skyMid: SIMD3(0.74, 0.42, 0.58),
            skyZenith: SIMD3(0.20, 0.30, 0.62),
            skyCeiling: SIMD3(0.14, 0.22, 0.52),
            sunColor: SIMD3(1.0, 0.54, 0.26),
            sunIntensity: 3800,
            moonIntensity: 40,
            ambientColor: SIMD3(0.78, 0.60, 0.76),
            ambientIntensity: 3800,
            lampGlow: 0.74, windowGlow: 0.74, neonGlow: 0.95,
            starVisibility: 0.04,
            hazeColor: SIMD3(0.92, 0.52, 0.40),
            hazeOpacity: 0.24,
            iblExponent: 0.44),
        Key(hour: 19.0,
            daylight: 0.34, duskFactor: 0.72, dawnFactor: 0.0,
            skyHorizon: SIMD3(0.76, 0.42, 0.58),
            skyMid: SIMD3(0.42, 0.28, 0.58),
            skyZenith: SIMD3(0.14, 0.15, 0.38),
            skyCeiling: SIMD3(0.08, 0.10, 0.28),
            sunColor: SIMD3(0.98, 0.52, 0.54),
            sunIntensity: 1200,
            moonIntensity: 240,
            ambientColor: SIMD3(0.72, 0.58, 0.84),
            ambientIntensity: 3800,
            lampGlow: 0.82, windowGlow: 0.86, neonGlow: 0.95,
            starVisibility: 0.32,
            hazeColor: SIMD3(0.52, 0.32, 0.54),
            hazeOpacity: 0.24,
            iblExponent: 0.34),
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
