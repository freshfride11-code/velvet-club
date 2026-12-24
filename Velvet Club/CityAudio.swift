//
//  CityAudio.swift
//  Velvet Club
//
//  Ambient city/club audio. All five WAVs in AssetsAudio are
//  synthesised locally (no samples, no downloads), so they are
//  licence-clean. The synchronized project folder copies them into
//  the bundle root like Assets3D, so they load by bare name.
//
//  Integration: keep one CityAudio alive, call update(...) once per
//  frame/tick from the game loop, and fire honk/carPass when street
//  cars do something worth hearing. Call everything from one queue
//  (the main queue, like the rest of the game loop).
//

import AVFoundation
import Foundation
import simd

/// All access is from the main queue, matching the game loop.
@MainActor
final class CityAudio {

    // MARK: - Players

    private let dayPlayer: AVAudioPlayer?
    private let nightPlayer: AVAudioPlayer?
    private let clubPlayer: AVAudioPlayer?
    private var honkPool: [AVAudioPlayer] = []
    private var passPool: [AVAudioPlayer] = []

    // Smoothed loop volumes, eased toward targets in update(...).
    private var dayVolume: Float = 0
    private var nightVolume: Float = 0
    private var clubVolume: Float = 0

    private var lastHonkAt: TimeInterval = 0
    private var lastPassAt: TimeInterval = 0

    /// Club door position on the street, for muffled-music falloff.
    private static let clubDoor = SIMD2<Float>(0, -4)

    init() {
        // Ambient + mix: respects the silent switch and never stops
        // the player's own music.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default,
                                 options: [.mixWithOthers])
        try? session.setActive(true)

        dayPlayer = Self.loopPlayer(named: "city-day")
        nightPlayer = Self.loopPlayer(named: "city-night")
        clubPlayer = Self.loopPlayer(named: "club-muffled")
        honkPool = (0..<3).compactMap { _ in Self.oneShotPlayer(named: "car-honk") }
        passPool = (0..<2).compactMap { _ in Self.oneShotPlayer(named: "car-pass") }

        // Loops run from the start at volume 0; update(...) fades
        // them in, so venue/day changes never restart a loop.
        dayPlayer?.play()
        nightPlayer?.play()
        clubPlayer?.play()

        // `addObserver(..., queue:using:)` takes a
        // `@Sendable` closure, which Swift 6 treats as
        // nonisolated even with `queue: .main`. Hop back
        // onto the main actor before touching players.
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session, queue: .main) { [weak self] note in
            // Notification is not Sendable. Read the
            // interruption type before the actor hop.
            let typeValue = note.userInfo?[
                AVAudioSessionInterruptionTypeKey] as? UInt
            Self.runOnMainActor {
                self?.handleInterruption(typeValue: typeValue)
            }
        }
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: session, queue: .main) { [weak self] _ in
            Self.runOnMainActor {
                self?.resume()
            }
        }
    }

    /// `queue: .main` delivers on the main thread, so the
    /// actor hop can stay synchronous. The helper itself
    /// is `nonisolated` so the `@Sendable` observer can
    /// call it from outside the main actor.
    private nonisolated static func runOnMainActor(
        _ body: @escaping @MainActor () -> Void
    ) {
        if Thread.isMainThread {
            MainActor.assumeIsolated(body)
        } else {
            Task { @MainActor in
                body()
            }
        }
    }

    private func handleInterruption(typeValue: UInt?) {
        let type = typeValue.flatMap(AVAudioSession.InterruptionType.init(rawValue:))
        if type == .ended {
            try? AVAudioSession.sharedInstance().setActive(true)
            resume()
        }
    }

    // MARK: - Per-frame mix

    /// Crossfade the three loops for the current state.
    /// - venue: where the player is.
    /// - daylight: 0 = full night, 1 = full day.
    /// - playerPosition: world position; only x/z are used, for the
    ///   club-door falloff on the street.
    /// - elapsed: seconds since the last update call (frame delta).
    func update(venue: Venue, daylight: Float,
                playerPosition: SIMD3<Float>, elapsed: Float) {
        let day = Self.clamp(daylight, 0, 1)
        // Equal-power day/night split so dawn/dusk does not dip.
        let dayMix = sqrt(day)
        let nightMix = sqrt(1 - day)

        let cityBase: Float
        let clubTarget: Float
        switch venue {
        case .street:
            cityBase = 0.55
            let dx = playerPosition.x - Self.clubDoor.x
            let dz = playerPosition.z - Self.clubDoor.y
            let distance = sqrt(dx * dx + dz * dz)
            let reach = Self.clamp(1 - distance / 14, 0, 1)
            clubTarget = 0.50 * reach * reach
        case .rooftop:
            cityBase = 0.38
            clubTarget = 0.05
        case .club:
            cityBase = 0.05
            clubTarget = 0.55
        case .boutique, .apartment:
            cityBase = 0.12
            clubTarget = 0
        case .chapel:
            cityBase = 0.08
            clubTarget = 0
        }

        // Ease toward targets; about a second to settle, so walking
        // through a door or across the street sounds continuous.
        let dt = Self.clamp(elapsed, 0, 0.1)
        let blend = 1 - exp(-dt * 2.5)
        dayVolume += (cityBase * dayMix - dayVolume) * blend
        nightVolume += (cityBase * nightMix - nightVolume) * blend
        clubVolume += (clubTarget - clubVolume) * blend

        dayPlayer?.volume = dayVolume
        nightPlayer?.volume = nightVolume
        clubPlayer?.volume = clubVolume
    }

    // MARK: - One-shots

    /// Two-tone car horn. Throttled to one blast per 0.4 s.
    func honk(volume: Float) {
        let now = Date.timeIntervalSinceReferenceDate
        guard now - lastHonkAt >= 0.4 else { return }
        lastHonkAt = now
        fire(pool: honkPool, volume: volume, pan: 0)
    }

    /// Car whooshing past. Throttled to one per 1.2 s.
    /// - pan: -1 = fully left, 1 = fully right.
    func carPass(volume: Float, pan: Float = 0) {
        let now = Date.timeIntervalSinceReferenceDate
        guard now - lastPassAt >= 1.2 else { return }
        lastPassAt = now
        fire(pool: passPool, volume: volume, pan: pan)
    }

    /// Stop every loop and one-shot (app backgrounding, mute toggle).
    /// A later update(...) will not restart loops; make a new
    /// CityAudio or call resume() to bring audio back.
    func stop() {
        dayPlayer?.stop()
        nightPlayer?.stop()
        clubPlayer?.stop()
        honkPool.forEach { $0.stop() }
        passPool.forEach { $0.stop() }
    }

    /// Restart the loops after stop(); volumes re-fade via update(...).
    func resume() {
        dayPlayer?.play()
        nightPlayer?.play()
        clubPlayer?.play()
    }

    // MARK: - Loading

    private func fire(pool: [AVAudioPlayer], volume: Float, pan: Float) {
        guard let player = pool.first(where: { !$0.isPlaying }) ?? pool.first
        else { return }
        player.volume = Self.clamp(volume, 0, 1)
        player.pan = Self.clamp(pan, -1, 1)
        player.currentTime = 0
        player.play()
    }

    private static func loopPlayer(named name: String) -> AVAudioPlayer? {
        guard let player = player(named: name) else { return nil }
        player.numberOfLoops = -1
        player.volume = 0
        player.prepareToPlay()
        return player
    }

    private static func oneShotPlayer(named name: String) -> AVAudioPlayer? {
        guard let player = player(named: name) else { return nil }
        player.numberOfLoops = 0
        player.prepareToPlay()
        return player
    }

    private static func player(named name: String) -> AVAudioPlayer? {
        guard let url = Bundle.main.url(forResource: name,
                                        withExtension: "wav")
        else { return nil }
        return try? AVAudioPlayer(contentsOf: url)
    }

    private static func clamp(_ value: Float, _ low: Float,
                              _ high: Float) -> Float {
        min(max(value, low), high)
    }
}
