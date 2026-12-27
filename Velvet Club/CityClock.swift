//
//  CityClock.swift
//  Velvet City
//
//  Velvet City's own accelerated clock. On launch the
//  hour matches the player's local time of day, so a
//  morning start is morning in the city. After that the
//  clock runs at one in-game minute per real second:
//  a full 24 hour Velvet City day lasts 24 real minutes.
//

import Foundation

/// Named stretches of the Velvet City day. Hour ranges
/// match the living sky: dawn, morning, midday, sunset,
/// dusk and night, with no hard visual cuts between them.
enum CityTimePhase: String, Sendable, CaseIterable {
    case dawn
    case morning
    case midday
    case sunset
    case dusk
    case night

    var label: String {
        switch self {
        case .dawn: return "Dawn"
        case .morning: return "Morning"
        case .midday: return "Midday"
        case .sunset: return "Sunset"
        case .dusk: return "Dusk"
        case .night: return "Night"
        }
    }

    /// SF Symbol for the compact HUD clock pill.
    var symbolName: String {
        switch self {
        case .dawn: return "sunrise.fill"
        case .morning: return "sun.max.fill"
        case .midday: return "sun.max.fill"
        case .sunset: return "sunset.fill"
        case .dusk: return "moon.fill"
        case .night: return "moon.stars.fill"
        }
    }

    var blurb: String {
        switch self {
        case .dawn:
            return "Soft rose light on the horizon. Lamps fade as the sun comes up."
        case .morning:
            return "Crisp morning sun across Velvet Boulevard."
        case .midday:
            return "High sun, clear sky, street lamps off."
        case .sunset:
            return "Golden hour. Windows and lamps start to glow."
        case .dusk:
            return "Velvet twilight. Neon, stadium lights and apartment windows come alive."
        case .night:
            return "Deep night sky, pooled lamp glow and cool moonlight."
        }
    }

    static func phase(at hours: Float) -> CityTimePhase {
        let wrapped = CityClock.wrapHours(hours)
        let dawn = Float(VelvetPackStore.number("clock.dawnStartHour", 5))
        let morning = Float(VelvetPackStore.number("clock.morningStartHour", 7))
        let midday = Float(VelvetPackStore.number("clock.middayStartHour", 11))
        let sunset = Float(VelvetPackStore.number("clock.sunsetStartHour", 16.5))
        let dusk = Float(VelvetPackStore.number("clock.duskStartHour", 19))
        let night = Float(VelvetPackStore.number("clock.nightStartHour", 20.5))
        switch wrapped {
        case dawn..<morning: return .dawn
        case morning..<midday: return .morning
        case midday..<sunset: return .midday
        case sunset..<dusk: return .sunset
        case dusk..<night: return .dusk
        default: return .night
        }
    }
}

/// Accelerated city clock. Value type so the game loop
/// can advance it with no extra actor hops.
struct CityClock: Sendable {

    /// Cinematic pace: 0.15 in-game minutes per real second
    /// (~6.7 real minutes per in-game hour, ~18 min golden sunset).
    static var gameMinutesPerRealSecond: Float { Float(VelvetPackStore.number("clock.minutesPerSecond", 0.15)) }
    /// 160 real minutes for one full Velvet City day.
    static var realSecondsPerGameDay: Float {
        24 * 60 / max(gameMinutesPerRealSecond, 0.0001)
    }

    /// Clock time in hours, 0 up to but not including 24.
    private(set) var hours: Float

    init(hours: Float) {
        self.hours = Self.wrapHours(hours)
    }

    /// Seeds the clock from the player's local time of day.
    static func startingFromLocalTime(
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> CityClock {
        let parts = calendar.dateComponents(
            [.hour, .minute, .second], from: now)
        if !VelvetPackStore.flag("clock.startFromLocalTime", true) {
            return CityClock(hours: Float(VelvetPackStore.number("clock.startHour", 12)))
        }
        let hour = Float(parts.hour ?? 12)
        let minute = Float(parts.minute ?? 0)
        let second = Float(parts.second ?? 0)
        return CityClock(hours: hour + minute / 60 + second / 3600)
    }

    var phase: CityTimePhase {
        CityTimePhase.phase(at: hours)
    }

    var hour24: Int {
        Int(hours) % 24
    }

    var minute: Int {
        Int((hours - Float(hour24)) * 60) % 60
    }

    /// Compact 12-hour stamp, for example `8:24 AM`.
    var formattedTime: String {
        let hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12
        let suffix = hour24 < 12 ? "AM" : "PM"
        return String(format: "%d:%02d %@", hour12, minute, suffix)
    }

    /// HUD line, for example `8:24 AM · Morning`.
    var hudLabel: String {
        "\(formattedTime) · \(phase.label)"
    }

    var paceLabel: String {
        VelvetPackStore.text("clock.paceLabel", "Cinematic pace · ~18 min sunset")
    }

    /// Advances by real seconds. Hitch or background
    /// jumps are the caller's job to clamp.
    mutating func advance(realSeconds: Float) {
        guard realSeconds > 0, realSeconds.isFinite else { return }
        let gameHours = realSeconds
            * Float(VelvetPackStore.number("clock.rateScale", 1))
            * (Self.gameMinutesPerRealSecond / 60)
        hours = Self.wrapHours(hours + gameHours)
    }

    mutating func setHours(_ value: Float) {
        hours = Self.wrapHours(value)
    }

    mutating func syncToLocalTime(
        now: Date = Date(),
        calendar: Calendar = .current
    ) {
        self = Self.startingFromLocalTime(now: now, calendar: calendar)
    }

    static func wrapHours(_ hours: Float) -> Float {
        var wrapped = hours.truncatingRemainder(dividingBy: 24)
        if wrapped < 0 { wrapped += 24 }
        if wrapped >= 24 { wrapped -= 24 }
        return wrapped
    }
}
