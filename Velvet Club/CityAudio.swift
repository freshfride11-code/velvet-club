//
//  CityAudio.swift
//  Velvet Club
//
//  Living outdoor city soundscape plus muffled club
//  music. Beds, horns, pass-bys, footsteps and district
//  layers are synthesised locally (no samples, no
//  downloads). The synchronized project folder copies
//  AssetsAudio into the bundle root, so files load by
//  bare name.
//
//  Integration: keep one CityAudio alive, call update(...)
//  once per frame from the game loop, and fire honk /
//  carPass when street cars do something worth hearing.
//  Call everything from the main queue.
//

import AVFoundation
import Foundation
import simd
import UIKit

/// All access is from the main queue, matching the game loop.
/// `@unchecked Sendable` lets NotificationCenter's `@Sendable`
/// observers capture `weak self` under Swift 6 complete checking.
@MainActor
final class CityAudio: @unchecked Sendable {

    // MARK: - Players

    private var dayPlayer: AVAudioPlayer?
    private var nightPlayer: AVAudioPlayer?
    private var clubPlayer: AVAudioPlayer?
    private var murmurPlayer: AVAudioPlayer?
    private var diningPlayer: AVAudioPlayer?
    private var plazaPlayer: AVAudioPlayer?
    private var stadiumPlayer: AVAudioPlayer?
    private var boulevardPlayer: AVAudioPlayer?
    private var oceanPlayer: AVAudioPlayer?
    private var heliPlayer: AVAudioPlayer?
    private var birdsPlayer: AVAudioPlayer?
    private var fountainPlayer: AVAudioPlayer?
    private var enginePlayer: AVAudioPlayer?
    private var honkNearPool: [AVAudioPlayer] = []
    private var honkFarPool: [AVAudioPlayer] = []
    private var passNearPool: [AVAudioPlayer] = []
    private var passFarPool: [AVAudioPlayer] = []
    private var footPool: [AVAudioPlayer] = []
    private var cheerPool: [AVAudioPlayer] = []
    private var jetPool: [AVAudioPlayer] = []

    // Smoothed loop volumes, eased toward targets in update(...).
    private var dayVolume: Float = 0
    private var nightVolume: Float = 0
    private var clubVolume: Float = 0
    private var murmurVolume: Float = 0
    private var diningVolume: Float = 0
    private var plazaVolume: Float = 0
    private var stadiumVolume: Float = 0
    private var boulevardVolume: Float = 0
    private var oceanVolume: Float = 0
    private var heliVolume: Float = 0
    private var birdsVolume: Float = 0
    private var fountainVolume: Float = 0
    private var engineVolume: Float = 0

    private var lastHonkAt: TimeInterval = 0
    private var lastPassAt: TimeInterval = 0
    private var lastFootAt: TimeInterval = 0
    private var nextAmbientHonkAt: TimeInterval = 0
    private var nextCheerAt: TimeInterval = 0
    private var nextJetAt: TimeInterval = 0
    private var clock: TimeInterval = 0
    private var footToggle = false
    private var muted = false
    private var backgrounded = false
    private var observers: [NSObjectProtocol] = []

    /// Club door position on the street, for muffled-music falloff.
    private static let clubDoor = SIMD2<Float>(0, -4)
    private static let muteKey = "velvetcity.audioMuted"

    private static let diningCentre = SIMD2<Float>(-215, -378)
    private static let plazaCentre = SIMD2<Float>(
        CityMap.plazaDanceCentre.x, CityMap.plazaDanceCentre.z)
    private static let stadiumCentre = SIMD2<Float>(176, -90)
    private static let boulevardCentre = SIMD2<Float>(0, 7)
    private static let motorCentre = SIMD2<Float>(-120, 150)

    var isMuted: Bool { muted }

    // Remote audio tuning. Every default is the shipped
    // value, so no pack means the same mix.
    private func num(_ key: String, _ def: Double) -> Float {
        Float(VelvetPackStore.number(key, def))
    }
    private func flag(_ key: String, _ def: Bool) -> Bool {
        VelvetPackStore.flag(key, def)
    }
    private var masterVolume: Float {
        num("audio.masterVolume", 1)
    }
    private var musicVolume: Float {
        num("audio.musicVolume", 1)
    }
    private var ambientVolume: Float {
        num("audio.ambientVolume", 1)
    }
    private var sfxVolume: Float {
        num("audio.sfxVolume", 1)
    }
    private var audioEnabled: Bool {
        flag("audio.enabled", true)
    }

    init() {
        muted = UserDefaults.standard.bool(forKey: Self.muteKey)
            || VelvetPackStore.flag("audio.startMuted", false)
        configureSession()
        loadPlayers()
        startLoops()
        observeSessionAndLifecycle()
        nextAmbientHonkAt = VelvetPackStore.number("audio.firstAmbientHonkDelay", 2.4)
        nextCheerAt = VelvetPackStore.number("audio.firstCheerDelay", 6.0)
        nextJetAt = VelvetPackStore.number("audio.firstJetDelay", 12.0)
    }

    // MARK: - Session

    private func configureSession() {
        // Ambient + mix: respects the silent switch and never
        // stops the player's own music.
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default,
                                 options: [.mixWithOthers])
        try? session.setActive(true)
    }

    private func observeSessionAndLifecycle() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()

        // `addObserver(..., queue:using:)` takes a
        // `@Sendable` closure, which Swift 6 treats as
        // nonisolated even with `queue: .main`. Hop back
        // onto the main actor before touching players.
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: session, queue: .main) { [weak self] note in
            let typeValue = note.userInfo?[
                AVAudioSessionInterruptionTypeKey] as? UInt
            Self.runOnMainActor {
                self?.handleInterruption(typeValue: typeValue)
            }
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: session, queue: .main) { [weak self] _ in
            Self.runOnMainActor {
                self?.resumeIfNeeded()
            }
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification,
            object: session, queue: .main) { [weak self] _ in
            Self.runOnMainActor {
                self?.handleMediaReset()
            }
        })
        observers.append(center.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil, queue: .main) { [weak self] _ in
            Self.runOnMainActor {
                self?.handleBackground()
            }
        })
        observers.append(center.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil, queue: .main) { [weak self] _ in
            Self.runOnMainActor {
                self?.handleForeground()
            }
        })
        observers.append(center.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil, queue: .main) { [weak self] _ in
            Self.runOnMainActor {
                self?.handleForeground()
            }
        })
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
            resumeIfNeeded()
        }
    }

    private func handleMediaReset() {
        configureSession()
        loadPlayers()
        startLoops()
        applyLoopVolumes()
    }

    private func handleBackground() {
        backgrounded = true
        stop()
    }

    private func handleForeground() {
        backgrounded = false
        try? AVAudioSession.sharedInstance().setActive(true)
        resumeIfNeeded()
    }

    // MARK: - Mute

    func setMuted(_ value: Bool) {
        muted = value
        UserDefaults.standard.set(value, forKey: Self.muteKey)
        if muted {
            silenceOneShots()
            applyLoopVolumes()
        } else {
            resumeIfNeeded()
        }
    }

    /// Pack applied: rebuild every loop and one-shot pool
    /// from pack-first files. Volumes, mute and background
    /// state carry over; loops restart from the top.
    func reloadPackAudio() {
        stop()
        sfxPools.removeAll()
        loadPlayers()
        if !backgrounded {
            startLoops()
        }
        applyLoopVolumes()
    }

    func toggleMuted() -> Bool {
        setMuted(!muted)
        return muted
    }

    // MARK: - Per-frame mix

    /// Crossfade loops for the current state.
    /// - venue: where the player is.
    /// - daylight: 0 = full night, 1 = full day.
    /// - playerPosition: world position; x/z drive club-door
    ///   falloff and district weights.
    /// - elapsed: seconds since the last update call.
    /// - walkSpeed: metres per second on foot; 0 when idle,
    ///   seated or driving.
    /// - driving: true while the player is in their car.
    func update(venue: Venue, daylight: Float,
                playerPosition: SIMD3<Float>, elapsed: Float,
                walkSpeed: Float = 0, driving: Bool = false) {
        let dt = Self.clamp(elapsed, 0, num("audio.maxFrameElapsed", 0.1))
        clock += TimeInterval(dt)

        let day = Self.clamp(daylight, 0, 1)
        // Equal-power day/night split so dawn/dusk does not dip.
        let dayMix = sqrt(day)
        let nightMix = sqrt(1 - day)

        let outdoor = venue == .street || venue == .rooftop
        let here = SIMD2<Float>(playerPosition.x, playerPosition.z)
        let district = CityMap.district(at: playerPosition)

        let cityBase: Float
        var clubTarget: Float = 0
        var murmurTarget: Float = 0
        var diningTarget: Float = 0
        var plazaTarget: Float = 0
        var stadiumTarget: Float = 0
        var boulevardTarget: Float = 0
        var oceanTarget: Float = 0
        var heliTarget: Float = 0
        var birdsTarget: Float = 0
        var fountainTarget: Float = 0
        var engineTarget: Float = 0

        switch venue {
        case .street:
            cityBase = num("audio.venue.street.cityBase", 0.50)
            let dx = playerPosition.x - Self.clubDoor.x
            let dz = playerPosition.z - Self.clubDoor.y
            let distance = sqrt(dx * dx + dz * dz)
            let reach = Self.clamp(1 - distance / num("audio.clubDoorReach", 16), 0, 1)
            clubTarget = num("audio.venue.street.club", 0.46) * reach * reach

            let diningW = Self.proximity(here, Self.diningCentre, num("audio.radius.dining", 78))
            let plazaW = Self.proximity(here, Self.plazaCentre, num("audio.radius.plaza", 62))
            let fountainW = Self.proximity(here, Self.plazaCentre, num("audio.radius.fountain", 24))
            let stadiumW = Self.proximity(here, Self.stadiumCentre, num("audio.radius.stadium", 88))
            let boulevardW = max(
                Self.proximity(here, Self.boulevardCentre, num("audio.radius.boulevard", 70)),
                Self.proximity(here, Self.motorCentre, num("audio.radius.motor", 72)))
            let beachW = Self.clamp((playerPosition.z - num("audio.beachStartZ", 135)) / num("audio.beachFadeDistance", 42), 0, 1)
            let canalDist = abs(playerPosition.z - num("audio.canalZ", 103))
            let canalW = Self.clamp(1 - canalDist / num("audio.canalFadeDistance", 34), 0, 1) * num("audio.canalWeight", 0.55)
            let oceanW = max(beachW, canalW)

            murmurTarget = num("audio.venue.street.murmurBase", 0.16) + num("audio.venue.street.murmurBoost", 0.10) * max(diningW, plazaW)
            diningTarget = num("audio.venue.street.dining", 0.28) * diningW
            plazaTarget = num("audio.venue.street.plaza", 0.26) * plazaW
            stadiumTarget = num("audio.venue.street.stadium", 0.30) * stadiumW
            boulevardTarget = num("audio.venue.street.boulevard", 0.24) * boulevardW
            oceanTarget = num("audio.venue.street.ocean", 0.46) * oceanW
            fountainTarget = num("audio.venue.street.fountain", 0.36) * fountainW
            birdsTarget = (num("audio.venue.street.birdsBase", 0.14) + num("audio.venue.street.birdsBoost", 0.20) * max(plazaW, oceanW)) * (num("audio.birdsNightScale", 0.35) + num("audio.birdsDayScale", 0.65) * dayMix)
            // Overhead helicopter rotor swell synced with patrol loop (~26s period)
            let heliWave = Float(0.5 + 0.5 * sin(clock * VelvetPackStore.number("audio.heliWaveRate", 0.24)))
            heliTarget = num("audio.venue.street.heli", 0.14) * heliWave * heliWave

            if district == .motorRow || district == .boulevard {
                boulevardTarget = max(boulevardTarget, num("audio.venue.street.boulevardFloor", 0.18))
            }
            if driving {
                boulevardTarget = min(num("audio.driving.boulevardCap", 0.34), boulevardTarget + num("audio.driving.boulevardBoost", 0.08))
                murmurTarget *= num("audio.driving.murmurScale", 0.55)
                engineTarget = num("audio.driving.engine", 0.28)
            }
        case .rooftop:
            cityBase = num("audio.venue.rooftop.cityBase", 0.34)
            clubTarget = num("audio.venue.rooftop.club", 0.05)
            murmurTarget = num("audio.venue.rooftop.murmur", 0.06)
            birdsTarget = num("audio.venue.rooftop.birds", 0.12) * (num("audio.rooftopBirdsNightScale", 0.4) + num("audio.rooftopBirdsDayScale", 0.6) * dayMix)
            heliTarget = num("audio.venue.rooftop.heli", 0.12) * Float(0.5 + 0.5 * sin(clock * VelvetPackStore.number("audio.heliWaveRate", 0.24)))
        case .club:
            cityBase = num("audio.venue.club.cityBase", 0.04)
            clubTarget = num("audio.venue.club.club", 0.55)
        case .boutique, .apartment, .dealership, .museum, .spa:
            cityBase = num("audio.venue.quietInterior.cityBase", 0.08)
            clubTarget = 0
        case .mall, .hotel, .gym:
            cityBase = num("audio.venue.socialInterior.cityBase", 0.08)
            murmurTarget = num("audio.venue.socialInterior.murmur", 0.22)
        case .cafe, .bistro, .burger:
            cityBase = num("audio.venue.dining.cityBase", 0.08)
            diningTarget = num("audio.venue.dining.dining", 0.26)
            murmurTarget = num("audio.venue.dining.murmur", 0.14)
        case .cinema, .casino:
            cityBase = num("audio.venue.nightlife.cityBase", 0.04)
            clubTarget = num("audio.venue.nightlife.club", 0.12)
            murmurTarget = num("audio.venue.nightlife.murmur", 0.16)
        case .arena:
            cityBase = num("audio.venue.arena.cityBase", 0.06)
            stadiumTarget = num("audio.venue.arena.stadium", 0.34)
            clubTarget = num("audio.venue.arena.club", 0.22)
        case .chapel:
            cityBase = num("audio.venue.chapel.cityBase", 0.07)
            clubTarget = 0
        }

        // Ease toward targets over about 1.2 s, so walking
        // through a door or across a district sounds continuous.
        let blend = 1 - exp(-dt * num("audio.crossfadeRate", 2.1))
        dayVolume += (cityBase * dayMix - dayVolume) * blend
        nightVolume += (cityBase * nightMix - nightVolume) * blend
        clubVolume += (clubTarget - clubVolume) * blend
        murmurVolume += (murmurTarget - murmurVolume) * blend
        diningVolume += (diningTarget - diningVolume) * blend
        plazaVolume += (plazaTarget - plazaVolume) * blend
        stadiumVolume += (stadiumTarget - stadiumVolume) * blend
        boulevardVolume += (boulevardTarget - boulevardVolume) * blend
        oceanVolume += (oceanTarget - oceanVolume) * blend
        heliVolume += (heliTarget - heliVolume) * blend
        birdsVolume += (birdsTarget - birdsVolume) * blend
        fountainVolume += (fountainTarget - fountainVolume) * blend
        engineVolume += (engineTarget - engineVolume) * blend
        if let engine = enginePlayer {
            engine.rate = driving ? Self.clamp(num("audio.engineRateBase", 0.95) + walkSpeed * num("audio.engineRatePerSpeed", 0.03), num("audio.engineRateMin", 0.95), num("audio.engineRateMax", 1.38)) : num("audio.engineRateBase", 0.95)
        }
        applyLoopVolumes()

        guard outdoor, !muted, !backgrounded else { return }
        scheduleAmbientEvents(venue: venue, district: district,
                              playerPosition: playerPosition)
        scheduleFootsteps(venue: venue, walkSpeed: walkSpeed,
                          driving: driving)
    }

    // MARK: - One-shots

    /// Two-tone car horn. Nearby traffic uses pan and
    /// distance; the player horn stays centred and close.
    /// Throttled so overlapping cars never spam.
    func honk(volume: Float, pan: Float = 0, distance: Float = 4,
              urgent: Bool = false) {
        guard audioEnabled, !muted, !backgrounded else { return }
        let now = clock
        let far = !urgent && (distance > num("audio.honkFarDistance", 18) || volume < num("audio.honkFarVolume", 0.28))
        let gap: TimeInterval = urgent
            ? VelvetPackStore.number("audio.honkUrgentGap", 0.28)
            : (far ? VelvetPackStore.number("audio.honkFarGap", 1.1)
                   : VelvetPackStore.number("audio.honkGap", 0.55))
        guard now - lastHonkAt >= gap else { return }
        lastHonkAt = now
        let pool = far ? honkFarPool : honkNearPool
        fire(pool: pool, volume: volume * num("audio.honkVolume", 1), pan: pan)
    }

    /// Car whooshing past. Throttled to one every 0.7 s.
    /// Far passes use the low-passed sample so distance
    /// reads as air, not just a quieter copy.
    /// - pan: -1 = fully left, 1 = fully right.
    func carPass(volume: Float, pan: Float = 0, distance: Float = 4) {
        guard audioEnabled, !muted, !backgrounded else { return }
        let now = clock
        guard now - lastPassAt >= VelvetPackStore.number("audio.carPassGap", 0.7) else { return }
        lastPassAt = now
        let far = distance > num("audio.carPassFarDistance", 10)
        fire(pool: far ? passFarPool : passNearPool,
             volume: volume * num("audio.carPassVolume", 1), pan: pan)
    }

    /// Stop every loop and one-shot (app backgrounding).
    /// A later resume() brings the loops back; update(...)
    /// re-fades volumes.
    func stop() {
        loopPlayers.forEach { $0?.stop() }
        silenceOneShots()
    }

    /// Restart the loops after stop(); volumes re-fade via update(...).
    func resume() {
        resumeIfNeeded()
    }

    // MARK: - Living street events

    private func scheduleAmbientEvents(venue: Venue,
                                       district: CityDistrict,
                                       playerPosition: SIMD3<Float>) {
        guard venue == .street || venue == .rooftop else { return }
        if flag("audio.ambientJets", true), clock >= nextJetAt {
            nextJetAt = clock + TimeInterval.random(
                in: VelvetPackStore.number("audio.jetIntervalMin", 22.0)...VelvetPackStore.number("audio.jetIntervalMax", 34.0))
            let pan = Float.random(in: -num("audio.jetPanRange", 0.45)...num("audio.jetPanRange", 0.45))
            fire(pool: jetPool, volume: num("audio.jetVolume", 0.22), pan: pan)
        }
        guard venue == .street else { return }
        if flag("audio.ambientHonks", true), clock >= nextAmbientHonkAt {
            let boulevard = district == .boulevard
                || district == .motorRow
                || district == .northRing
                || district == .southRing
            let wait = boulevard
                ? TimeInterval.random(in: VelvetPackStore.number("audio.ambientHonkBoulevardMin", 4.2)...VelvetPackStore.number("audio.ambientHonkBoulevardMax", 8.5))
                : TimeInterval.random(in: VelvetPackStore.number("audio.ambientHonkMin", 7.0)...VelvetPackStore.number("audio.ambientHonkMax", 13.5))
            nextAmbientHonkAt = clock + wait
            let pan = Float.random(in: -num("audio.ambientHonkPanRange", 0.85)...num("audio.ambientHonkPanRange", 0.85))
            let close = boulevard && Float.random(in: 0...1) < num("audio.ambientHonkCloseChance", 0.28)
            if close {
                honk(volume: Float.random(in: num("audio.ambientHonkCloseVolumeMin", 0.22)...num("audio.ambientHonkCloseVolumeMax", 0.38)),
                     pan: pan, distance: num("audio.ambientHonkCloseDistance", 14))
            } else {
                honk(volume: Float.random(in: num("audio.ambientHonkFarVolumeMin", 0.12)...num("audio.ambientHonkFarVolumeMax", 0.24)),
                     pan: pan, distance: num("audio.ambientHonkFarDistance", 28))
            }
        }
        if flag("audio.ambientCheers", true),
           district == .stadium, clock >= nextCheerAt {
            nextCheerAt = clock + TimeInterval.random(
                in: VelvetPackStore.number("audio.cheerIntervalMin", 8.0)...VelvetPackStore.number("audio.cheerIntervalMax", 15.0))
            let dx = playerPosition.x - num("audio.stadiumX", 206)
            let pan = Self.clamp(dx / num("audio.cheerPanDistance", 40),
                                 -num("audio.cheerPanRange", 0.7),
                                 num("audio.cheerPanRange", 0.7))
            fire(pool: cheerPool,
                 volume: Float.random(in: num("audio.cheerVolumeMin", 0.16)...num("audio.cheerVolumeMax", 0.28)),
                 pan: pan)
        } else if district != .stadium {
            nextCheerAt = max(nextCheerAt,
                              clock + VelvetPackStore.number("audio.cheerRearmDelay", 4))
        }
    }

    private func scheduleFootsteps(venue: Venue, walkSpeed: Float,
                                   driving: Bool) {
        guard flag("audio.footsteps", true),
              venue == .street, !driving,
              walkSpeed > num("audio.footstepMinSpeed", 0.45) else { return }
        let interval = TimeInterval(Self.clamp(
            num("audio.footstepStride", 1.55) / walkSpeed,
            num("audio.footstepIntervalMin", 0.34),
            num("audio.footstepIntervalMax", 0.62)))
        guard clock - lastFootAt >= interval else { return }
        lastFootAt = clock
        footToggle.toggle()
        let volume = Self.clamp(
            num("audio.footstepVolumeBase", 0.07)
                + walkSpeed * num("audio.footstepVolumePerSpeed", 0.018),
            num("audio.footstepVolumeMin", 0.07),
            num("audio.footstepVolumeMax", 0.14))
        fire(pool: footPool, volume: volume,
             pan: footToggle ? num("audio.footstepPan", 0.08)
                             : -num("audio.footstepPan", 0.08))
    }

    // MARK: - Loading

    private var loopPlayers: [AVAudioPlayer?] {
        [dayPlayer, nightPlayer, clubPlayer, murmurPlayer,
         diningPlayer, plazaPlayer, stadiumPlayer, boulevardPlayer,
         oceanPlayer, heliPlayer, birdsPlayer, fountainPlayer, enginePlayer]
    }

    private func loadPlayers() {
        dayPlayer = Self.loopPlayer(named: VelvetPackStore.text("audio.track.cityDay", "city-day"))
        nightPlayer = Self.loopPlayer(named: VelvetPackStore.text("audio.track.cityNight", "city-night"))
        clubPlayer = Self.loopPlayer(named: VelvetPackStore.text("audio.track.clubMuffled", "club-muffled"))
        murmurPlayer = Self.loopPlayer(named: VelvetPackStore.text("audio.track.streetMurmur", "street-murmur"))
        diningPlayer = Self.loopPlayer(named: VelvetPackStore.text("audio.track.diningPatio", "dining-patio"))
        plazaPlayer = Self.loopPlayer(named: VelvetPackStore.text("audio.track.plazaAir", "plaza-air"))
        stadiumPlayer = Self.loopPlayer(named: VelvetPackStore.text("audio.track.stadiumCrowd", "stadium-crowd"))
        boulevardPlayer = Self.loopPlayer(named: VelvetPackStore.text("audio.track.boulevardFlow", "boulevard-flow"))
        oceanPlayer = Self.loopPlayer(named: VelvetPackStore.text("audio.track.oceanWaves", "ocean-waves"))
        heliPlayer = Self.loopPlayer(named: VelvetPackStore.text("audio.track.heliRotor", "heli-rotor"))
        birdsPlayer = Self.loopPlayer(named: VelvetPackStore.text("audio.track.birdsAmbient", "birds-ambient"))
        fountainPlayer = Self.loopPlayer(named: VelvetPackStore.text("audio.track.fountainWater", "fountain-water"))
        enginePlayer = Self.loopPlayer(named: VelvetPackStore.text("audio.track.carEngine", "car-engine-loop"), enableRate: true)
        honkNearPool = Self.pool(names: VelvetPackStore.list("audio.pool.honkNear", ["car-honk", "car-honk-b"]), copies: max(1, Int(VelvetPackStore.number("audio.pool.honkNearCopies", 2))))
        honkFarPool = Self.pool(names: VelvetPackStore.list("audio.pool.honkFar", ["car-honk-far"]), copies: max(1, Int(VelvetPackStore.number("audio.pool.honkFarCopies", 3))))
        passNearPool = Self.pool(names: VelvetPackStore.list("audio.pool.carPassNear", ["car-pass"]), copies: max(1, Int(VelvetPackStore.number("audio.pool.carPassNearCopies", 2))))
        passFarPool = Self.pool(names: VelvetPackStore.list("audio.pool.carPassFar", ["car-pass-far"]), copies: max(1, Int(VelvetPackStore.number("audio.pool.carPassFarCopies", 2))))
        footPool = Self.pool(names: VelvetPackStore.list("audio.pool.footstep", ["footstep", "footstep-b"]), copies: max(1, Int(VelvetPackStore.number("audio.pool.footstepCopies", 2))))
        cheerPool = Self.pool(names: VelvetPackStore.list("audio.pool.stadiumCheer", ["stadium-cheer"]), copies: max(1, Int(VelvetPackStore.number("audio.pool.stadiumCheerCopies", 2))))
        jetPool = Self.pool(names: VelvetPackStore.list("audio.pool.jetFlyover", ["jet-flyover"]), copies: max(1, Int(VelvetPackStore.number("audio.pool.jetFlyoverCopies", 2))))
    }

    private func startLoops() {
        loopPlayers.forEach { $0?.play() }
    }

    private func resumeIfNeeded() {
        guard !backgrounded else { return }
        for player in loopPlayers {
            guard let player, !player.isPlaying else { continue }
            player.play()
        }
        applyLoopVolumes()
    }

    private func applyLoopVolumes() {
        let gain: Float = muted || backgrounded || !audioEnabled
            ? 0 : masterVolume
        let ambient = gain * ambientVolume
        dayPlayer?.volume = dayVolume * ambient * num("audio.volume.day", 1)
        nightPlayer?.volume = nightVolume * ambient * num("audio.volume.night", 1)
        clubPlayer?.volume = clubVolume * gain * musicVolume * num("audio.volume.club", 1)
        murmurPlayer?.volume = murmurVolume * ambient * num("audio.volume.murmur", 1)
        diningPlayer?.volume = diningVolume * ambient * num("audio.volume.dining", 1)
        plazaPlayer?.volume = plazaVolume * ambient * num("audio.volume.plaza", 1)
        stadiumPlayer?.volume = stadiumVolume * ambient * num("audio.volume.stadium", 1)
        boulevardPlayer?.volume = boulevardVolume * ambient * num("audio.volume.boulevard", 1)
        oceanPlayer?.volume = oceanVolume * ambient * num("audio.volume.ocean", 1)
        heliPlayer?.volume = heliVolume * ambient * num("audio.volume.heli", 1)
        birdsPlayer?.volume = birdsVolume * ambient * num("audio.volume.birds", 1)
        fountainPlayer?.volume = fountainVolume * ambient * num("audio.volume.fountain", 1)
        enginePlayer?.volume = engineVolume * gain * num("audio.volume.engine", 1)
    }

    enum GameSFX: String, CaseIterable, Sendable {
        case uiTap = "sfx-ui-tap"
        case uiClose = "sfx-ui-close"
        case coin = "sfx-coin"
        case purchase = "sfx-purchase"
        case door = "sfx-door"
        case sit = "sfx-sit"
        case dance = "sfx-dance"
        case emoteFlirt = "sfx-emote-flirt"
        case emoteHappy = "sfx-emote-happy"
        case emoteInspired = "sfx-emote-inspired"
        case moodLow = "sfx-mood-low"
        case npcGreet = "sfx-npc-greet"
        case bondUp = "sfx-bond-up"
        case eatDrink = "sfx-eat-drink"
        case carDoor = "sfx-car-door"
        case gift = "sfx-gift"
    }

    private var sfxPools: [GameSFX: [AVAudioPlayer]] = [:]

    func playSFX(_ sfx: GameSFX, volume: Float = 0.72) {
        guard audioEnabled, !muted, !backgrounded,
              flag("audio.sfx.\(sfx.rawValue).enabled", true)
        else { return }
        if sfxPools[sfx] == nil {
            let track = VelvetPackStore.text(
                "audio.track.\(sfx.rawValue)", sfx.rawValue)
            sfxPools[sfx] = Self.pool(
                names: VelvetPackStore.list(
                    "audio.pool.\(sfx.rawValue)", [track]),
                copies: max(1, Int(VelvetPackStore.number("audio.sfxCopies", 2))))
        }
        guard let pool = sfxPools[sfx], !pool.isEmpty else { return }
        let scaled = volume
            * num("audio.sfx.\(sfx.rawValue).volume", 1)
            * num("audio.sfxDefaultVolumeScale", 1)
        fire(pool: pool, volume: scaled, pan: 0)
    }

    /// Server rule and scene sound action: play any
    /// pack or bundled audio file by name.
    func playNamed(_ name: String, volume: Float = 0.8) {
        guard audioEnabled, !muted, !backgrounded,
              !name.isEmpty else { return }
        let track = VelvetPackStore.config.sounds[name] ?? name
        guard let player = Self.oneShotPlayer(named: track)
        else { return }
        player.volume = Self.clamp(
            volume * masterVolume * sfxVolume, 0, 1)
        player.play()
    }

    private func silenceOneShots() {
        let pools = [honkNearPool, honkFarPool, passNearPool,
                     passFarPool, footPool, cheerPool, jetPool]
        for pool in pools {
            pool.forEach { $0.stop() }
        }
        for pool in sfxPools.values {
            pool.forEach { $0.stop() }
        }
    }

    private func fire(pool: [AVAudioPlayer], volume: Float, pan: Float) {
        guard let player = pool.first(where: { !$0.isPlaying }) ?? pool.first
        else { return }
        player.volume = Self.clamp(volume * masterVolume * sfxVolume, 0, 1)
        player.pan = Self.clamp(pan, -1, 1)
        player.currentTime = 0
        player.play()
    }

    private static func loopPlayer(named name: String, enableRate: Bool = false) -> AVAudioPlayer? {
        guard let player = player(named: name) else { return nil }
        player.numberOfLoops = -1
        player.volume = 0
        player.enableRate = enableRate
        player.prepareToPlay()
        return player
    }

    private static func pool(names: [String], copies: Int) -> [AVAudioPlayer] {
        var players: [AVAudioPlayer] = []
        for _ in 0..<copies {
            for name in names {
                if let player = oneShotPlayer(named: name) {
                    players.append(player)
                }
            }
        }
        return players
    }

    private static func oneShotPlayer(named name: String) -> AVAudioPlayer? {
        guard let player = player(named: name) else { return nil }
        player.numberOfLoops = 0
        player.prepareToPlay()
        return player
    }

    /// Pack audio first; a pack file AVFoundation cannot
    /// open falls back to the bundled wav of the same name.
    private static func player(named name: String) -> AVAudioPlayer? {
        if let url = VelvetPackStore.audioURL(named: name),
           let player = try? AVAudioPlayer(contentsOf: url) {
            return player
        }
        guard let url = Bundle.main.url(forResource: name,
                                        withExtension: "wav")
        else { return nil }
        return try? AVAudioPlayer(contentsOf: url)
    }

    private static func proximity(_ here: SIMD2<Float>,
                                  _ centre: SIMD2<Float>,
                                  _ radius: Float) -> Float {
        let distance = simd_distance(here, centre)
        let t = clamp(1 - distance / radius, 0, 1)
        return t * t * (3 - 2 * t)
    }

    private static func clamp(_ value: Float, _ low: Float,
                              _ high: Float) -> Float {
        min(max(value, low), high)
    }
}
