//
//  CityEnvironment.swift
//  Velvet Club
//
//  Day and night cycle for the outdoor venues (street
//  and rooftop). The clock starts at the player's local
//  time of day, then runs at one in-game minute per
//  real second. CityAtmosphere paints dawn, morning,
//  midday, sunset, dusk and night with no hard cuts.
//
//  App coordinates: x east, z south, y up. The sky is
//  a large inward-facing dome with a generated vertical
//  gradient. Clouds are clusters of soft alpha sprites,
//  never solid spheres: procedural PNG colour and opacity
//  textures ship in AssetsSky, with a generated fallback
//  sprite if a texture fails to load. Transparency is
//  explicit code-side blending with an opacity texture,
//  depth writing off, and depth testing on, so buildings
//  occlude clouds and sprite edges stay soft.
//
//  Integration: add root to the scene at the origin
//  (unrotated), call update once per frame, and call
//  applyTimeOfDay(to:) with the street holder once its
//  USDZ has loaded so window, lamp head and traffic
//  lens materials follow the cycle. update also keeps
//  refreshing that holder afterwards. The camera far
//  plane must reach past the sky dome around the
//  535 x 440 m city, so set it to 780 or more.
//

import CoreGraphics
import Foundation
import ImageIO
import RealityKit
import simd
import UIKit

@MainActor
final class CityEnvironmentController {

    /// Everything the cycle owns: sky, sun, moon,
    /// stars, clouds and lights. Add at the origin.
    /// update enables it only on street and rooftop.
    let root = Entity()

    /// 0 at night, 1 in full day. Ramps through dawn
    /// and dusk while the sun crosses the horizon.
    private(set) var daylight: Float = 1

    /// 1 - daylight, for neon and lamp style blends.
    private(set) var nightFactor: Float = 0

    /// True once daylight falls below 0.35, which is
    /// also roughly when the street lamps are lit.
    private(set) var isNight = false

    /// Clock time in hours, 0 to 24. Starts at the
    /// player's local time of day.
    var timeOfDayHours: Float { clock.hours }

    /// Live Velvet City clock, seeded from local time.
    private(set) var clock: CityClock

    /// Latest interpolated sky and light sample.
    private(set) var atmosphere: CityAtmosphereSample

    /// Traffic sync for cars: true while east-west
    /// traffic has green. The 18 second cycle is
    /// east-west green 7, yellow 2, north-south
    /// green 7, yellow 2, then it repeats.
    private(set) var trafficGreenForEastWest = true
    private(set) var trafficYellowForEastWest = false
    private(set) var trafficPhaseSeconds: Float = 0

    /// Seconds for one full 24 hour cycle.
    static var cycleDurationSeconds: Float {
        CityClock.realSecondsPerGameDay
    }

    /// districtDefs["street"] light multiplier when a
    /// usable lightScale is set, else 1.
    static var districtLightScale: Float {
        if let def = VelvetPackStore.config
            .districtDefs["street"],
           Float(def.lightScale ?? 0) > 0 {
            return Float(def.lightScale ?? 1)
        }
        return Float(VelvetPackStore.number(
            "district.street.lightScale", 1))
    }

    // City centre and sky extents. The dome sits well
    // past the 535 x 440 m district grid and inside the
    // camera far plane. Clouds stay inside the dome
    // ellipsoid so the dome depth never clips them.
    private static let centre = SIMD3<Float>(0, 0, 0)
    private static var skyRadius: Float { Float(VelvetPackStore.number("weather.skyRadius", 3200)) }
    private static var skySquash: Float { Float(VelvetPackStore.number("weather.skySquash", 0.62)) }

    private var sunSin: Float = 0
    private var moonSin: Float = 0
    private var duskFactor: Float = 0
    private var elapsed: Float = 0

    private var skyDome: ModelEntity?
    private var photoSkyTexture: TextureResource?
    private var photoSkyLoaded = false
    private let sunGroup = Entity()
    private let moonGroup = Entity()
    private var sunGlow: ModelEntity?
    private var sunHalo: ModelEntity?
    private var sunCore: ModelEntity?
    /// Widest, faintest glow layer: the god-ray and
    /// haze-scatter approximation around the low sun.
    private var sunRays: ModelEntity?
    private var moonGlow: ModelEntity?
    private var moonDisc: ModelEntity?
    private let starsRoot = Entity()
    private var starSprites: [(entity: ModelEntity,
                               phase: Float,
                               baseScale: Float)] = []

    private enum CloudLayer: Int {
        case cirrus = 0
        case cumulus = 1
        case stratus = 2
    }

    private struct CloudGroup {
        let root: Entity
        let speed: Float
        let wind: SIMD3<Float>
        let baseY: Float
        let phase: Float
        let layer: CloudLayer
    }

    private struct CloudSprite {
        let entity: ModelEntity
        let group: Entity
        let variant: String
        let layer: CloudLayer
        let opacity: Float
    }

    private var cloudsRoot: Entity?
    private var cloudGroups: [CloudGroup] = []
    private var cloudSprites: [CloudSprite] = []
    private var textureCache: [String: TextureResource] = [:]
    private var skyTexture: TextureResource?
    private var fallbackCloudTextures:
        (colour: TextureResource, opacity: TextureResource)?

    private let sunLight = Entity()
    private let moonLight = Entity()
    private let ambientLight = Entity()
    private let skyFillLight = Entity()
    private var lampLights: [(entity: Entity,
                               position: SIMD3<Float>)] = []

    // Venue material cache. The holder is weak: the
    // view model owns it. Rescanned when a different
    // holder is supplied, or while the cache is still
    // empty because the USDZ had not loaded yet.
    private weak var cachedVenueRoot: Entity?
    private var windowCache: [String: [ModelEntity]] = [:]
    private var lampHeadCache: [ModelEntity] = []
    private var trafficCache: [String: [ModelEntity]] = [:]
    private var ledAdCache: [ModelEntity] = []
    private weak var ferrisRotor: Entity?
    private var ferrisCabins: [Entity] = []
    private var ferrisAngle: Float = 0
    private var ledAdTimer: Float = 0
    private var ledAdPhase: Int = 0
    private var lastVenueBucket = -1
    private var rescanTimer: Float = 0

    private var lastVisualDaylight: Float = -1
    private var lastVisualDusk: Float = -1
    private var lastVisualHours: Float = -1
    private var visualRefreshTimer: Float = 0
    private var lightRefreshTimer: Float = 0
    private var lastSunIntensity: Float = -1
    private var lastMoonIntensity: Float = -1
    private var lastAmbientIntensity: Float = -1
    private var lastLampGlow: Float = -1
    private var skyPixels: [UInt8] = []
    private weak var sceneRoot: Entity?
    private var lastIBLExponent: Float = -1

    private enum TrafficState: Int {
        case eastWestGreen
        case eastWestYellow
        case northSouthGreen
        case northSouthYellow
    }

    private var trafficState: TrafficState {
        let green = Float(VelvetPackStore.number("trafficLight.greenSeconds", 7))
        let yellow = Float(VelvetPackStore.number("trafficLight.yellowSeconds", 2))
        switch trafficPhaseSeconds {
        case ..<green: return .eastWestGreen
        case ..<(green + yellow): return .eastWestYellow
        case ..<(green * 2 + yellow): return .northSouthGreen
        default: return .northSouthYellow
        }
    }

    init(startHour: Float? = nil) {
        if let startHour {
            clock = CityClock(hours: startHour)
        } else {
            // Open at golden hour, matching the reference:
            // low warm sun, orange horizon, neon contrast.
            // Pack config can move this hour by server pack.
            clock = CityClock(
                hours: VelvetPackStore.config.sky.preferredHour)
        }
        atmosphere = CityAtmosphere.sample(hours: clock.hours)
        root.name = "cityEnvironment"
        // Hidden until the first update, which shows
        // it only on street and rooftop. The game
        // starts indoors, so no sky in the club.
        root.isEnabled = false
        buildSky()
        buildSunAndMoon()
        buildStars()
        buildClouds()
        buildLights()
        computeState()
        refreshVisuals(force: true)
        placeBodies()
    }

    // MARK: - Per frame update

    /// Advances the clock, moves the sun, moon and
    /// clouds, sets light intensities and returns
    /// daylight. Root is shown only outdoors, but the
    /// clock keeps running indoors so coming back out
    /// lands at the right time. dt is clamped to one
    /// second so a hitch or backgrounding does not
    /// jump the sky.
    @discardableResult
    func update(dt: Float, venue: Venue,
                playerPosition: SIMD3<Float>) -> Float {
        let step = min(max(dt, 0), Float(VelvetPackStore.number("weather.maxDt", 1)))
        clock.advance(realSeconds: step)
        let lightCycle = max(1,
            (Float(VelvetPackStore.number("trafficLight.greenSeconds", 7))
                + Float(VelvetPackStore.number("trafficLight.yellowSeconds", 2))) * 2)
        trafficPhaseSeconds = (trafficPhaseSeconds + step)
            .truncatingRemainder(dividingBy: lightCycle)
        computeState()

        let outdoor = venue == .street || venue == .rooftop
        root.isEnabled = outdoor
        if outdoor {
            skyDome?.position = SIMD3<Float>(playerPosition.x, 0, playerPosition.z)
        }

        elapsed += step
        visualRefreshTimer += step
        lightRefreshTimer += step
        placeBodies()
        driftClouds(dt: step, playerPosition: playerPosition)
        updateStars()
        updateLights(venue: venue, playerPosition: playerPosition)
        cycleLedAds(dt: dt)
        rotateFerrisWheel(dt: step)
        refreshVisuals(force: false)
        refreshVenueMaterials(force: false, dt: step)
        refreshImageBasedLighting(force: false)
        return daylight
    }

    /// Jumps the clock, for testing a time of day
    /// without waiting out the cycle.
    /// Downloaded pack arrived: drop cached sky/cloud
    /// textures so pack PNGs and config apply without
    /// relaunching the app.
    func reloadPackTextures() {
        textureCache.removeAll()
        fallbackCloudTextures = nil
        Self.interiorWindowTexture = nil
        Self.interiorWindowLookupDone = false
        // Pack halo sizing applies live too.
        let haloScale = max(0.1,
            VelvetPackStore.config.sky.sunHaloScale)
        let raySize = Float(VelvetPackStore.number(
            "weather.sunRaySize", 168)) * haloScale
        sunRays?.scale = SIMD3<Float>(raySize, raySize, 1)
        sunGlow?.scale = SIMD3<Float>(
            86 * haloScale, 86 * haloScale, 1)
        sunHalo?.scale = SIMD3<Float>(
            42 * haloScale, 42 * haloScale, 1)
        // Rebuild clouds so pack height, size and opacity
        // apply live, and land on the pack golden hour.
        cloudsRoot?.removeFromParent()
        cloudsRoot = nil
        cloudGroups = []
        cloudSprites = []
        buildClouds()
        clock.setHours(VelvetPackStore.config.sky.preferredHour)
        computeState()
        placeBodies()
        lastSunIntensity = -1
        lastAmbientIntensity = -1
        refreshVisuals(force: true)
        refreshVenueMaterials(force: true, dt: 0)
        refreshImageBasedLighting(force: true)
    }

    func setTimeOfDay(hours: Float) {
        clock.setHours(hours)
        computeState()
        placeBodies()
        refreshVisuals(force: true)
        refreshVenueMaterials(force: true, dt: 0)
        refreshImageBasedLighting(force: true)
    }

    /// Re-seeds the clock from local time. Used once
    /// when launch loading ends so the first playable
    /// frame still matches morning, afternoon or night.
    func syncClockToLocalTime() {
        clock.syncToLocalTime()
        computeState()
        placeBodies()
        refreshVisuals(force: true)
        refreshVenueMaterials(force: true, dt: 0)
        refreshImageBasedLighting(force: true)
    }

    /// Scene root that owns the dusk HDRI light. IBL
    /// intensity follows the clock; the HDRI itself
    /// is loaded once by RenderPolish.
    func bindSceneRoot(_ root: Entity) {
        sceneRoot = root
        refreshImageBasedLighting(force: true)
    }

    // MARK: - Venue materials

    /// Finds the named window, lamp head and traffic
    /// lens entities under a venue holder and applies
    /// the current time of day to them. Safe to call
    /// every frame: the tree scan is cached per holder
    /// and materials only change when the light or the
    /// traffic phase actually moves. Pass nil to clear.
    ///
    /// Names read from the street USDZ:
    /// StreetWindows_win_warm, _cool, _dim, _glass and
    /// _interior, StreetLampHeads, TrafficLightRed,
    /// TrafficLightYellow and TrafficLightGreen. A
    /// suffix after _ . or - is tolerated, and optional
    /// TrafficLightNSRed/Yellow/Green heads, if present,
    /// run the opposite phase. Replacing materials
    /// assumes each named entity is one material slot,
    /// which is how the merged window groups export.
    func applyTimeOfDay(to venueRoot: Entity?) {
        guard let venueRoot else {
            cachedVenueRoot = nil
            windowCache = [:]
            lampHeadCache = []
            trafficCache = [:]
            lastVenueBucket = -1
            return
        }
        if cachedVenueRoot !== venueRoot || cacheIsEmpty {
            scanVenue(venueRoot)
            cachedVenueRoot = venueRoot
            lastVenueBucket = -1
        }
        refreshVenueMaterials(force: true, dt: 0)
    }

    /// Drops the cached venue entities so the next
    /// applyTimeOfDay rescans. Call after the street
    /// USDZ finishes loading into a holder that was
    /// already supplied while still empty or partial.
    func invalidateVenueCache() {
        cachedVenueRoot = nil
        windowCache = [:]
        lampHeadCache = []
        trafficCache = [:]
        lastVenueBucket = -1
    }

    private var cacheIsEmpty: Bool {
        windowCache.isEmpty && lampHeadCache.isEmpty
            && trafficCache.isEmpty
    }

    private func refreshVenueMaterials(force: Bool, dt: Float) {
        guard let holder = cachedVenueRoot else { return }
        rescanTimer += dt
        let rescanInterval: Float = cacheIsEmpty ? 1.0 : 2.0
        if force || rescanTimer >= rescanInterval {
            rescanTimer = 0
            scanVenue(holder)
            lastVenueBucket = -1
        }
        let bucket = Int(daylight * 40)
            + trafficState.rawValue * 100
        guard force || bucket != lastVenueBucket else { return }
        lastVenueBucket = bucket
        applyVenueMaterials()
    }

    private func applyVenueMaterials() {
        for (category, entities) in windowCache {
            guard let spec = Self.windowColours[category]
            else { continue }
            let colour = Self.lerp(spec.day, spec.night,
                                   atmosphere.windowGlow)
            let material = Self.windowMaterial(
                colour: colour,
                daylight: 1 - atmosphere.windowGlow)
            for entity in entities {
                entity.model?.materials = [material]
            }
        }

        let lampColour = Self.lerp(
            SIMD3<Float>(0.42, 0.44, 0.46),
            SIMD3<Float>(1.0, 0.74, 0.34), atmosphere.lampGlow)
        let lampMaterial = Self.windowMaterial(
            colour: lampColour,
            daylight: 1 - atmosphere.lampGlow,
            interior: false)
        for entity in lampHeadCache {
            entity.model?.materials = [lampMaterial]
        }

        let state = trafficState
        let active: [String: Bool] = [
            "ewGreen": state == .eastWestGreen,
            "ewYellow": state == .eastWestYellow,
            "ewRed": state == .northSouthGreen
                || state == .northSouthYellow,
            "nsGreen": state == .northSouthGreen,
            "nsYellow": state == .northSouthYellow,
            "nsRed": state == .eastWestGreen
                || state == .eastWestYellow
        ]
        for (key, entities) in trafficCache {
            let material = UnlitMaterial(color: Self.uiColour(
                Self.lensColour(key: key,
                                active: active[key] ?? false)))
            for entity in entities {
                entity.model?.materials = [material]
            }
        }
    }

    // Interior mapping approximation texture, looked
    // up once per pack generation. Cleared by
    // reloadPackTextures so a downloaded pack's
    // interior map applies without relaunching.
    private static var interiorWindowTexture: TextureResource?
    private static var interiorWindowLookupDone = false

    private static func interiorTexture() -> TextureResource? {
        if interiorWindowLookupDone {
            return interiorWindowTexture
        }
        interiorWindowLookupDone = true
        for name in ["tex-miami-window-interior",
                     "tex-window-interior",
                     "tex-miami-interior-window",
                     "tex-interior-window"] {
            guard let url = VelvetPackStore.textureURL(named: name)
            else { continue }
            if let texture = try? TextureResource.load(
                contentsOf: url,
                withName: name,
                options: .init(semantic: .color)) {
                interiorWindowTexture = texture
                return texture
            }
        }
        return nil
    }

    /// Day glass stays a lit blue-grey. As night
    /// comes on the same colour gains emissive glow
    /// so windows and lamp heads light without a
    /// material-type snap at dusk. When the pack
    /// ships an interior texture it rides as base
    /// and emissive map, so lit windows read as
    /// rooms (curtains, ceiling light, dark corners)
    /// instead of flat glowing quads. Clearcoat
    /// keeps a glass sheen over the room at dusk.
    private static func windowMaterial(
        colour: SIMD3<Float>, daylight: Float,
        interior: Bool = true
    ) -> RealityKit.Material {
        var material = PhysicallyBasedMaterial()
        material.roughness = .init(floatLiteral: Float(
            VelvetPackStore.number("weather.windowRoughness", 0.18)))
        material.metallic = .init(floatLiteral: 0.04)
        material.clearcoat = .init(floatLiteral: Float(
            VelvetPackStore.number("window.clearcoat", 0.6)))
        material.clearcoatRoughness = .init(floatLiteral: 0.12)
        let glow = Self.clamp(1 - daylight, 0, 1)
        if interior, let interior = interiorTexture() {
            material.baseColor = .init(
                tint: uiColour(colour),
                texture: .init(interior))
            if glow > 0.04 {
                material.emissiveColor = .init(
                    color: uiColour(colour),
                    texture: .init(interior))
                material.emissiveIntensity = Float(VelvetPackStore.number("weather.windowEmissiveBase", 0.25)) + glow * Float(VelvetPackStore.number("weather.windowEmissiveScale", 2.6))
            }
        } else {
            material.baseColor = .init(tint: uiColour(colour))
            if glow > 0.04 {
                material.emissiveColor = .init(color: uiColour(colour))
                material.emissiveIntensity = Float(VelvetPackStore.number("weather.windowEmissiveBase", 0.25)) + glow * Float(VelvetPackStore.number("weather.windowEmissiveScale", 2.6))
            }
        }
        return material
    }

    private static let windowColours:
        [String: (day: SIMD3<Float>, night: SIMD3<Float>)] = [
            "warm": (SIMD3<Float>(0.45, 0.55, 0.65),
                     SIMD3<Float>(1.0, 0.72, 0.35)),
            "cool": (SIMD3<Float>(0.50, 0.62, 0.72),
                     SIMD3<Float>(0.75, 0.85, 1.0)),
            "dim": (SIMD3<Float>(0.35, 0.42, 0.50),
                    SIMD3<Float>(0.55, 0.38, 0.18)),
            "glass": (SIMD3<Float>(0.42, 0.55, 0.68),
                      SIMD3<Float>(0.05, 0.08, 0.14)),
            "interior": (SIMD3<Float>(0.55, 0.58, 0.60),
                         SIMD3<Float>(1.0, 0.80, 0.50))
        ]

    private static func lensColour(key: String,
                                   active: Bool) -> SIMD3<Float> {
        if key.hasSuffix("Red") {
            return active ? SIMD3<Float>(1.0, 0.10, 0.06)
                : SIMD3<Float>(0.07, 0.02, 0.02)
        }
        if key.hasSuffix("Yellow") {
            return active ? SIMD3<Float>(1.0, 0.80, 0.05)
                : SIMD3<Float>(0.07, 0.05, 0.01)
        }
        return active ? SIMD3<Float>(0.06, 1.0, 0.28)
            : SIMD3<Float>(0.01, 0.06, 0.02)
    }

    private func scanVenue(_ venueRoot: Entity) {
        windowCache = [:]
        lampHeadCache = []
        trafficCache = [:]
        ledAdCache = []
        ferrisRotor = nil
        ferrisCabins = []
        var seen = Set<ObjectIdentifier>()

        func collect(_ entity: Entity) -> [ModelEntity] {
            var found: [ModelEntity] = []
            if let model = entity as? ModelEntity,
               seen.insert(ObjectIdentifier(model)).inserted {
                found.append(model)
            }
            for child in entity.children {
                found += collect(child)
            }
            return found
        }

        func walk(_ entity: Entity) {
            if let category = Self.windowCategory(entity.name) {
                windowCache[category, default: []]
                    .append(contentsOf: collect(entity))
                return
            }
            if Self.matches(entity.name, "StreetLampHeads") {
                lampHeadCache.append(contentsOf: collect(entity))
                return
            }
            if entity.name == "ferrisWheelRotor" {
                ferrisRotor = entity
            }
            if entity.name == "ferrisCabin" {
                ferrisCabins.append(entity)
            }
            if entity.name.hasPrefix("ledAdScreen_") {
                ledAdCache.append(contentsOf: collect(entity))
                return
            }
            if let key = Self.trafficKey(entity.name) {
                trafficCache[key, default: []]
                    .append(contentsOf: collect(entity))
                return
            }
            for child in entity.children {
                walk(child)
            }
        }
        walk(venueRoot)
    }

    private static func matches(_ name: String,
                                _ target: String) -> Bool {
        name == target
            || name.hasPrefix(target + "_")
            || name.hasPrefix(target + ".")
            || name.hasPrefix(target + "-")
    }

    private static func windowCategory(_ name: String) -> String? {
        let names: [(String, String)] = [
            ("StreetWindows_win_warm", "warm"),
            ("StreetWindows_win_cool", "cool"),
            ("StreetWindows_win_dim", "dim"),
            ("StreetWindows_win_glass", "glass"),
            ("StreetWindows_win_interior", "interior")
        ]
        for pair in names where matches(name, pair.0) {
            return pair.1
        }
        return nil
    }

    private static func trafficKey(_ name: String) -> String? {
        // North-south variants first so their longer
        // names are never read as the east-west set.
        let names: [(String, String)] = [
            ("TrafficLightNSRed", "nsRed"),
            ("TrafficLightNSYellow", "nsYellow"),
            ("TrafficLightNSGreen", "nsGreen"),
            ("TrafficLightRed", "ewRed"),
            ("TrafficLightYellow", "ewYellow"),
            ("TrafficLightGreen", "ewGreen")
        ]
        for pair in names where matches(name, pair.0) {
            return pair.1
        }
        return nil
    }

    // MARK: - Clock and sky state

    private func computeState() {
        atmosphere = CityAtmosphere.sample(hours: clock.hours)
        sunSin = atmosphere.sunSin
        moonSin = atmosphere.moonSin
        daylight = atmosphere.daylight
        nightFactor = atmosphere.nightFactor
        isNight = daylight < Float(VelvetPackStore.number("weather.nightThreshold", 0.35))
        duskFactor = max(atmosphere.duskFactor, atmosphere.dawnFactor)
        trafficGreenForEastWest = trafficState == .eastWestGreen
        trafficYellowForEastWest = trafficState == .eastWestYellow
    }

    /// Sun and moon ride opposite arcs. The sun plane
    /// sits north of the city, the moon plane south,
    /// so both cross the sky the player looks at from
    /// the street instead of passing overhead unseen.
    private func placeBodies() {
        let sunAngle = atmosphere.sunAngle
        let sunPosition = SIMD3<Float>(
            Self.centre.x + cos(sunAngle) * Float(VelvetPackStore.number("weather.sunDistance", 2900)),
            sin(sunAngle) * Float(VelvetPackStore.number("weather.sunHeight", 1350)),
            Self.centre.z - Float(VelvetPackStore.number("weather.sunNorthOffset", 240)))
        sunGroup.position = sunPosition
        let sunVisible = atmosphere.sunIntensity > 100 && sunSin > -0.06
        sunGroup.isEnabled = sunVisible
        sunRays?.isEnabled = false
        sunGlow?.isEnabled = false
        sunHalo?.isEnabled = sunVisible
        sunCore?.isEnabled = sunVisible
        sunGroup.look(at: Self.centre, from: sunPosition,
                      relativeTo: nil)

        let moonAngle = sunAngle + Float.pi
        let moonPosition = SIMD3<Float>(
            Self.centre.x + cos(moonAngle) * Float(VelvetPackStore.number("weather.moonDistance", 2850)),
            sin(moonAngle) * Float(VelvetPackStore.number("weather.moonHeight", 1280)),
            Self.centre.z + Float(VelvetPackStore.number("weather.moonSouthOffset", 260)))
        moonGroup.position = moonPosition
        moonGroup.isEnabled = moonSin > -0.07 && daylight < 0.35
        moonGroup.look(at: Self.centre, from: moonPosition,
                       relativeTo: nil)
    }


    /// LED ad screens cycle bright colour washes every
    /// few seconds, offset per screen, like a video wall.
    /// Genuinely rolling wheel: rotor turns about
    /// its X axle, cabins counter-turn the same
    /// angle so they hang upright all the way round.
    private func rotateFerrisWheel(dt: Float) {
        guard let rotor = ferrisRotor, rotor.parent != nil else { return }
        let speed = Float(VelvetPackStore.number(
            "ferris.rotationSpeed", 0.12))
        ferrisAngle = (ferrisAngle + speed * dt)
            .truncatingRemainder(dividingBy: Float.pi * 2)
        rotor.orientation = simd_quatf(
            angle: ferrisAngle, axis: SIMD3<Float>(1, 0, 0))
        let counter = simd_quatf(
            angle: -ferrisAngle, axis: SIMD3<Float>(1, 0, 0))
        for cabin in ferrisCabins where cabin.parent != nil {
            cabin.orientation = counter
        }
    }

    private func cycleLedAds(dt: Float) {
        guard !ledAdCache.isEmpty else { return }
        ledAdTimer += dt
        let period = Float(VelvetPackStore.number("ads.ledCycleSeconds", 4))
        guard ledAdTimer >= period else { return }
        ledAdTimer = 0
        ledAdPhase += 1
        let hues: [UIColor] = [.systemPink, .cyan, .orange, .green, .purple, .red]
        for (i, entity) in ledAdCache.enumerated() {
            guard var component = entity.model else { continue }
            component.materials = component.materials.map { material in
                guard var pbr = material as? PhysicallyBasedMaterial else { return material }
                pbr.emissiveColor = .init(color: hues[(i + ledAdPhase) % hues.count],
                                          texture: pbr.emissiveColor.texture)
                pbr.emissiveIntensity = Float(VelvetPackStore.number("ads.ledIntensity", 2.6))
                return pbr
            }
            entity.model = component
        }
    }

    private func updateLights(venue: Venue,
                              playerPosition: SIMD3<Float>) {
        let sunPosition = sunGroup.position
        sunLight.look(at: Self.centre, from: sunPosition,
                      relativeTo: nil)
        let moonPosition = moonGroup.position
        moonLight.look(at: Self.centre, from: moonPosition,
                       relativeTo: nil)

        // Soft fill that follows the player so faces
        // and facades never go flat black at night or
        // washed out at noon. Clamped to the city.
        ambientLight.position = SIMD3<Float>(
            Self.clamp(playerPosition.x, CityMap.fillMinX, CityMap.fillMaxX),
            16,
            Self.clamp(playerPosition.z, CityMap.fillMinZ, CityMap.fillMaxZ))

        // Intensity writes are throttled. Direction still
        // tracks every frame so the sun arc stays smooth.
        let rewriteLights = lightRefreshTimer >= Float(VelvetPackStore.number("weather.lightRefreshSeconds", 0.25))
            || lastSunIntensity < 0
        if rewriteLights {
            lightRefreshTimer = 0
            let skyCfg = VelvetPackStore.config.sky
            let sunStrength = atmosphere.sunIntensity * Float(VelvetPackStore.number("weather.sunScale", 0.92)) * Self.districtLightScale
                * skyCfg.sunIntensity * skyCfg.exposure
            sunLight.isEnabled = sunStrength > 20 && sunSin > -0.04
            if abs(sunStrength - lastSunIntensity) > 8
                || lastSunIntensity < 0 {
                lastSunIntensity = sunStrength
                let warmSun = Self.lerp(
                    atmosphere.sunColor,
                    SIMD3<Float>(1.0, 0.52, 0.24),
                    skyCfg.sunWarmth * max(atmosphere.duskFactor,
                                           atmosphere.dawnFactor))
                sunLight.components.set(DirectionalLightComponent(
                    color: Self.uiColour(warmSun),
                    intensity: sunStrength,
                    isRealWorldProxy: false))
            }
            skyFillLight.look(
                at: Self.centre,
                from: SIMD3<Float>(0, 80, 0),
                relativeTo: nil)
            skyFillLight.components.set(DirectionalLightComponent(
                color: Self.uiColour(atmosphere.ambientColor),
                intensity: (Float(VelvetPackStore.number("weather.skyFillBase", 1400)) + atmosphere.daylight * Float(VelvetPackStore.number("weather.skyFillPerDaylight", 2200)))
                    * skyCfg.skyFillScale * skyCfg.exposure,
                isRealWorldProxy: false))

            let moonStrength = atmosphere.moonIntensity
                * Self.clamp(moonSin * Float(VelvetPackStore.number("weather.moonRamp", 1.6)), 0, 1) * Float(VelvetPackStore.number("weather.moonScale", 1))
            moonLight.isEnabled = moonStrength > 18 && moonSin > -0.02
            if abs(moonStrength - lastMoonIntensity) > 6
                || lastMoonIntensity < 0 {
                lastMoonIntensity = moonStrength
                moonLight.components.set(DirectionalLightComponent(
                    color: UIColor(red: 0.62, green: 0.72,
                                   blue: 0.95, alpha: 1),
                    intensity: moonStrength,
                    isRealWorldProxy: false))
            }

            if abs(atmosphere.ambientIntensity - lastAmbientIntensity) > 20
                || lastAmbientIntensity < 0 {
                lastAmbientIntensity = atmosphere.ambientIntensity
                ambientLight.components.set(PointLightComponent(
                    color: Self.uiColour(atmosphere.ambientColor),
                    intensity: atmosphere.ambientIntensity * Float(VelvetPackStore.number("weather.ambientScale", 0.55))
                        * skyCfg.ambientScale * skyCfg.exposure
                        * Self.districtLightScale,
                    attenuationRadius: Float(VelvetPackStore.number("weather.ambientRadius", 240))))
            }
        }

        // Fixed pool of real street lights. Lamp heads,
        // neon and windows stay emissive. The pool
        // relocates to the nearest anchors as the player
        // walks, staying inside RealityKit's light budget.
        relocateLightPool(playerPosition: playerPosition,
                          venue: venue,
                          lampStrength: atmosphere.lampGlow)
    }

    private func relocateLightPool(playerPosition: SIMD3<Float>,
                                   venue: Venue,
                                   lampStrength: Float) {
        guard venue == .street, lampStrength > 0.02,
              VelvetPackStore.flag("weather.lampsEnabled", true)
        else {
            for lamp in lampLights {
                lamp.entity.isEnabled = false
            }
            return
        }
        var ranked = CityMap.lightAnchors.map { anchor -> (SIMD3<Float>, Float) in
            let dx = anchor.x - playerPosition.x
            let dz = anchor.z - playerPosition.z
            return (anchor, dx * dx + dz * dz)
        }
        ranked.sort { $0.1 < $1.1 }
        for index in lampLights.indices {
            let lamp = lampLights[index]
            if index < ranked.count {
                let target = ranked[index].0
                var position = lamp.entity.position
                position += (target - position) * Float(VelvetPackStore.number("weather.lampFollowFactor", 0.18))
                lamp.entity.position = position
                lampLights[index].position = position
                let distance = sqrt(ranked[index].1)
                let near = Self.smoothstep(Float(VelvetPackStore.number("weather.lampNearFar", 48)), Float(VelvetPackStore.number("weather.lampNearClose", 18)), distance)
                let intensity = Float(VelvetPackStore.number("weather.lampIntensity", 1350)) * lampStrength * max(near, Float(VelvetPackStore.number("weather.lampMinNear", 0.35))) * Self.districtLightScale
                lamp.entity.isEnabled = intensity > 20
                if lamp.entity.isEnabled {
                    lamp.entity.components.set(PointLightComponent(
                        color: UIColor(red: 1.0, green: 0.80,
                                       blue: 0.52, alpha: 1),
                        intensity: intensity,
                        attenuationRadius: Float(VelvetPackStore.number("weather.lampRadius", 22))))
                }
            } else {
                lamp.entity.isEnabled = false
            }
        }
        lastLampGlow = lampStrength
    }

    // MARK: - Sky, stars and cloud colours

    /// Recolours the dome gradient, stars, cloud layers
    /// and sun and moon sprites. Throttled to visible
    /// change so a frame does not reassign a hundred
    /// materials for nothing.
    private func refreshVisuals(force: Bool) {
        if !force {
            let hoursMoved = abs(clock.hours - lastVisualHours)
            if visualRefreshTimer < Float(VelvetPackStore.number("weather.visualRefreshSeconds", 0.40)),
               hoursMoved < 0.04,
               abs(daylight - lastVisualDaylight) < 0.008,
               abs(duskFactor - lastVisualDusk) < 0.008 {
                return
            }
        }
        visualRefreshTimer = 0
        lastVisualDaylight = daylight
        lastVisualDusk = duskFactor
        lastVisualHours = clock.hours

        if let dome = skyDome {
            var material = UnlitMaterial(
                applyPostProcessToneMap: false)
            if let gradient = makeSkyGradientTexture() {
                material.color = .init(
                    tint: .white,
                    texture: .init(gradient))
            } else {
                material.color = .init(tint: Self.uiColour(
                    atmosphere.skyMid))
            }
            material.faceCulling = .none
            material.readsDepth = true
            material.writesDepth = false
            dome.model?.materials = [material]
        }

        starsRoot.isEnabled = VelvetPackStore.flag("weather.starsEnabled", true) && atmosphere.starVisibility > Float(VelvetPackStore.number("weather.starThreshold", 0.04))
        if starsRoot.isEnabled {
            let starColour = Self.lerp(
                SIMD3<Float>(0.35, 0.42, 0.62),
                SIMD3<Float>(0.94, 0.96, 1.0),
                atmosphere.starVisibility)
            let material = spriteMaterial(
                named: "star-sprite",
                tint: starColour,
                alpha: 0.18 + atmosphere.starVisibility * 0.82)
            for star in starSprites {
                star.entity.model?.materials = [material]
            }
        }

        // Layer tints: cirrus catches sunset colour
        // longest, low stratus goes darkest first, and
        // night clouds keep a moonlit blue-grey read
        // instead of vanishing into the sky.
        var materials: [String: UnlitMaterial] = [:]
        for sprite in cloudSprites {
            let key = "\(sprite.variant)-\(sprite.layer.rawValue)-\(Int(sprite.opacity * 20))"
            if materials[key] == nil {
                materials[key] = spriteMaterial(
                    named: sprite.variant,
                    tint: cloudTint(layer: sprite.layer),
                    alpha: sprite.opacity)
            }
            if let material = materials[key] {
                sprite.entity.model?.materials = [material]
            }
        }

        let sunLift = Self.clamp(sunSin * 2.2, 0, 1)
        let glowColour = Self.lerp(
            SIMD3<Float>(1.0, 0.38, 0.12),
            SIMD3<Float>(1.0, 0.78, 0.42), sunLift)
        // Golden hour scatter runs strong: the low sun
        // floods the haze. Pack scales the whole stack,
        // sky.godRayOpacity sets the wide ray layer.
        let glowScale = Float(VelvetPackStore.number(
            "weather.sunGlowScale", 1.18))
        let glowAlpha = min(0.96, (0.42 + duskFactor * 0.52
            + daylight * 0.10) * glowScale)
        let rayAlpha = min(0.85,
            VelvetPackStore.config.sky.godRayOpacity
                * (0.35 + duskFactor * 1.15)
                * Float(VelvetPackStore.number(
                    "weather.godRayScale", 1.25)))
        sunRays?.model?.materials = [spriteMaterial(
            named: "sun-glow",
            tint: Self.lerp(glowColour,
                            SIMD3<Float>(1, 0.72, 0.44), 0.35),
            alpha: rayAlpha)]
        sunGlow?.model?.materials = [spriteMaterial(
            named: "sun-glow", tint: glowColour,
            alpha: glowAlpha)]
        sunHalo?.model?.materials = [spriteMaterial(
            named: "sun-glow",
            tint: Self.lerp(glowColour,
                            SIMD3<Float>(1, 0.92, 0.72), 0.45),
            alpha: min(glowAlpha + 0.28, 0.96))]
        let coreColour = Self.lerp(
            SIMD3<Float>(1.0, 0.58, 0.22),
            SIMD3<Float>(1.0, 0.97, 0.86), sunLift)
        sunCore?.model?.materials = [spriteMaterial(
            named: "sun-glow", tint: coreColour, alpha: 1)]

        // Moon stays faintly visible by day, bright
        // and pale at night, with a soft halo.
        let moonColour = Self.lerp(
            SIMD3<Float>(0.62, 0.68, 0.78),
            SIMD3<Float>(0.93, 0.95, 0.99), nightFactor)
        moonDisc?.model?.materials = [spriteMaterial(
            named: "moon-disc", tint: moonColour,
            alpha: 0.45 + nightFactor * 0.55)]
        moonGlow?.model?.materials = [spriteMaterial(
            named: "sun-glow",
            tint: SIMD3<Float>(0.62, 0.72, 0.95),
            alpha: 0.06 + nightFactor * 0.30)]
    }

    private func cloudTint(layer: CloudLayer) -> SIMD3<Float> {
        let day: SIMD3<Float>
        let night: SIMD3<Float>
        let dusk: SIMD3<Float>
        let duskWeight: Float
        switch layer {
        case .cirrus:
            day = SIMD3<Float>(0.99, 0.99, 1.0)
            night = SIMD3<Float>(0.16, 0.20, 0.32)
            dusk = SIMD3<Float>(1.0, 0.62, 0.48)
            duskWeight = 0.72
        case .cumulus:
            day = SIMD3<Float>(0.97, 0.98, 1.0)
            night = SIMD3<Float>(0.13, 0.17, 0.28)
            dusk = SIMD3<Float>(0.98, 0.56, 0.42)
            duskWeight = 0.58
        case .stratus:
            day = SIMD3<Float>(0.88, 0.91, 0.97)
            night = SIMD3<Float>(0.09, 0.12, 0.21)
            dusk = SIMD3<Float>(0.82, 0.46, 0.40)
            duskWeight = 0.46
        }
        let warm = max(atmosphere.duskFactor, atmosphere.dawnFactor)
        let base = Self.lerp(night, day, daylight)
        return Self.lerp(base, dusk, warm * duskWeight)
    }

    /// Vertical gradient for the dome, generated from
    /// the same day, dusk and night colours the old
    /// panels used, but smooth. Image top is zenith,
    /// middle is horizon, bottom is below-horizon haze.
    private func makeSkyGradientTexture() -> TextureResource? {
        let levels = skyColours()
        let width = 8
        let height = 256
        if skyPixels.count != width * height * 4 {
            skyPixels = [UInt8](
                repeating: 255, count: width * height * 4)
        }
        for row in 0..<height {
            let v = Float(row) / Float(height - 1)
            let colour: SIMD3<Float>
            let sharp = max(0.6, VelvetPackStore.config.sky.gradientSharpness)
            if v < 0.34 {
                colour = Self.lerp(
                    levels[3], levels[2],
                    pow(Self.smoothstep(0, 0.34, v), sharp))
            } else if v < 0.46 {
                colour = Self.lerp(
                    levels[2], levels[1],
                    pow(Self.smoothstep(0.34, 0.46, v), sharp))
            } else if v < 0.505 {
                colour = Self.lerp(
                    levels[1], levels[0],
                    pow(Self.smoothstep(0.46, 0.505, v), sharp))
            } else {
                let below = Self.lerp(
                    levels[0],
                    SIMD3<Float>(0.08, 0.36, 0.48),
                    Self.smoothstep(0.505, 0.72, v))
                colour = below
            }
            let grey = (colour.x + colour.y + colour.z) / 3
            let sat = VelvetPackStore.config.sky.saturation
            let warm = VelvetPackStore.config.sky.horizonWarmth
                * max(0, 1 - abs(v - 0.5) * 8)
            var tuned = SIMD3<Float>(
                grey + (colour.x - grey) * sat + warm * 0.35,
                grey + (colour.y - grey) * sat + warm * 0.12,
                grey + (colour.z - grey) * sat - warm * 0.18)
            // Miami haze band hugging the horizon: warm
            // peach air the skyline and sea melt into,
            // strongest at dawn and dusk, never fully
            // gone at midday. This is the gradient half
            // of the fog; the chunk haze bands are the
            // geometry half.
            let hazeBand = max(0, 1 - abs(v - 0.505) * 14)
            let hazeStrength = Float(VelvetPackStore.number(
                "weather.horizonHaze", 0.30))
                * hazeBand * hazeBand
                * (0.30 + 0.70 * max(atmosphere.duskFactor,
                                     atmosphere.dawnFactor))
            let peach = SIMD3<Float>(1.0, 0.66, 0.44)
            tuned = tuned + (peach - tuned)
                * Self.clamp(hazeStrength, 0, 1)
            for column in 0..<width {
                let index = (row * width + column) * 4
                skyPixels[index] = UInt8(
                    Self.clamp(tuned.x, 0, 1) * 255)
                skyPixels[index + 1] = UInt8(
                    Self.clamp(tuned.y, 0, 1) * 255)
                skyPixels[index + 2] = UInt8(
                    Self.clamp(tuned.z, 0, 1) * 255)
                skyPixels[index + 3] = 255
            }
        }
        guard let image = Self.makeCGImage(
            pixels: skyPixels, width: width, height: height)
        else { return nil }
        // iOS 18+ made TextureResource(image:options:) async
        // and renamed it. Keep the sky path synchronous with
        // replace(withImage:) after the first compile-safe load.
        if let skyTexture {
            try? skyTexture.replace(
                withImage: image,
                options: .init(semantic: .color))
            return skyTexture
        }
        let created = Self.makeTexture(
            from: image, semantic: .color, name: "city-sky-gradient")
        skyTexture = created
        return created
    }

    /// Horizon, mid, zenith and ceiling colours from
    /// the live atmosphere sample, already blended
    /// across dawn, day, sunset, dusk and night.
    private func skyColours() -> [SIMD3<Float>] {
        [
            atmosphere.skyHorizon,
            atmosphere.skyMid,
            atmosphere.skyZenith,
            atmosphere.skyCeiling
        ]
    }

    // MARK: - Building the scene

    private func buildSky() {
        // Inward dome with explicit UVs: v = 0 is zenith,
        // matching the generated morning gradient. Face
        // culling stays off and depth writes stay off so
        // the dome cannot vanish into a black RealityView
        // clear colour or clip nearby facades.
        let mesh = Self.makeSkyDomeMesh(radius: Self.skyRadius)
            ?? .generateSphere(radius: Self.skyRadius)
        let dome = ModelEntity(
            mesh: mesh,
            materials: [UnlitMaterial(
                color: UIColor(red: 0.46, green: 0.72, blue: 0.96, alpha: 1))])
        dome.name = "skyDome"
        dome.position = Self.centre
        dome.orientation = simd_quatf(angle: -Float.pi * 0.45, axis: SIMD3<Float>(0, 1, 0))
        skyDome = dome
        root.addChild(dome)
    }

    private static func makeSkyDomeMesh(radius: Float) -> MeshResource? {
        let stacks = 18
        let slices = 28
        var positions: [SIMD3<Float>] = []
        var normals: [SIMD3<Float>] = []
        var uvs: [SIMD2<Float>] = []
        var indices: [UInt32] = []
        for stack in 0...stacks {
            let v = Float(stack) / Float(stacks)
            let phi = v * Float.pi
            let y = cos(phi)
            let ring = sin(phi)
            for slice in 0...slices {
                let u = Float(slice) / Float(slices)
                let theta = u * Float.pi * 2
                let x = ring * cos(theta)
                let z = ring * sin(theta)
                positions.append(SIMD3<Float>(x, y, z) * radius)
                normals.append(SIMD3<Float>(-x, -y, -z))
                uvs.append(SIMD2<Float>(u, v))
            }
        }
        let stride = slices + 1
        for stack in 0..<stacks {
            for slice in 0..<slices {
                let a = UInt32(stack * stride + slice)
                let b = a + 1
                let c = a + UInt32(stride)
                let d = c + 1
                indices.append(contentsOf: [a, c, b, b, c, d])
            }
        }
        var descriptor = MeshDescriptor(name: "citySkyDome")
        descriptor.positions = MeshBuffers.Positions(positions)
        descriptor.normals = MeshBuffers.Normals(normals)
        descriptor.textureCoordinates = MeshBuffers.TextureCoordinates(uvs)
        descriptor.primitives = .triangles(indices)
        return try? MeshResource.generate(from: [descriptor])
    }

    private func buildSunAndMoon() {
        // Layered glow sprites, no solid discs. Group
        // look direction puts local -z toward the
        // centre, planes are double-sided by material.
        // sky.sunHaloScale and sky.godRayOpacity were
        // defined in pack config but never read; they
        // now size the halo layers and set the wide
        // god-ray scatter layer behind them.
        let haloScale = max(0.1,
            VelvetPackStore.config.sky.sunHaloScale)
        let rays = makeSprite(
            name: "sunRays",
            width: Float(VelvetPackStore.number(
                "weather.sunRaySize", 168)) * haloScale,
            height: Float(VelvetPackStore.number(
                "weather.sunRaySize", 168)) * haloScale)
        rays.position = SIMD3<Float>(0, 0, 5)
        let glow = makeSprite(
            name: "sunGlow",
            width: 86 * haloScale, height: 86 * haloScale)
        glow.position = SIMD3<Float>(0, 0, 3)
        let halo = makeSprite(
            name: "sunHalo",
            width: 42 * haloScale, height: 42 * haloScale)
        halo.position = SIMD3<Float>(0, 0, 1.5)
        let core = makeSprite(
            name: "sunCore", width: 17, height: 17)
        sunGroup.name = "sun"
        sunGroup.addChild(rays)
        sunGroup.addChild(glow)
        sunGroup.addChild(halo)
        sunGroup.addChild(core)
        sunRays = rays
        sunGlow = glow
        sunHalo = halo
        sunCore = core
        root.addChild(sunGroup)

        let moonHalo = makeSprite(
            name: "moonGlow", width: 34, height: 34)
        moonHalo.position = SIMD3<Float>(0, 0, 2)
        let moon = makeSprite(
            name: "moonDisc", width: 12.5, height: 12.5)
        moonGroup.name = "moon"
        moonGroup.addChild(moonHalo)
        moonGroup.addChild(moon)
        moonGlow = moonHalo
        moonDisc = moon
        root.addChild(moonGroup)
    }

    private func buildStars() {
        starsRoot.name = "stars"
        // Soft point sprites on the upper dome, seeded
        // so the field is the same every launch. Sizes
        // vary, a subset twinkles in updateStars.
        var random = SeededRandom(seed: 0x51A7)
        for index in 0..<max(0, Int(VelvetPackStore.number("weather.starCount", 110))) {
            let azimuth = random.nextFloat() * 2 * Float.pi
            let elevation = 0.14 + random.nextFloat() * 1.28
            let radius: Float = Float(VelvetPackStore.number("weather.starRadius", 2800))
            let horizontal = radius * cos(elevation)
            let position = SIMD3<Float>(
                Self.centre.x + horizontal * cos(azimuth),
                radius * sin(elevation) * Self.skySquash,
                Self.centre.z + horizontal * sin(azimuth))
            let size = Float(VelvetPackStore.number("weather.starSizeBase", 11.0)) + random.nextFloat() * Float(VelvetPackStore.number("weather.starSizeRange", 18.0))
            let star = makeSprite(
                name: "star_\(index)",
                width: size, height: size)
            star.position = position
            star.look(at: Self.centre, from: position,
                      relativeTo: nil)
            starsRoot.addChild(star)
            starSprites.append((
                star, random.nextFloat() * 6.28, size))
        }
        starsRoot.isEnabled = false
        root.addChild(starsRoot)
    }

    private func updateStars() {
        guard starsRoot.isEnabled else { return }
        for star in starSprites {
            let twinkle = Float(VelvetPackStore.number("weather.starTwinkleBase", 0.82))
                + Float(VelvetPackStore.number("weather.starTwinkleAmount", 0.18)) * sin(elapsed * Float(VelvetPackStore.number("weather.starTwinkleSpeed", 2.1)) + star.phase)
            let size = star.baseScale * twinkle
            star.entity.scale = SIMD3<Float>(size, size, 1)
        }
    }

    private func buildClouds() {
        let clouds = Entity()
        clouds.name = "clouds"
        var random = SeededRandom(seed: 0xC10D)

        // Three layers at different heights, sizes and
        // drift speeds. Each cloud is a cluster of
        // overlapping soft sprites at varied depth, so
        // it reads volumetric from the street and the
        // rooftop instead of one flat cutout.
        //
        // Speeds are set by what the eye sees, not by
        // real weather. At typical placement distance
        // (cirrus about 90m, cumulus 114m, stratus
        // 124m) the old 0.45/0.85/1.25 m/s moved a
        // mid-width cloud only 4 to 13 percent of its
        // own width in 10 seconds, so the sky looked
        // parked. The speeds below give about 1.0, 1.5
        // and 1.9 degrees per second and 13, 44 and 43
        // percent of width per 10 seconds: clearly
        // moving inside 5 seconds, still calm, and a
        // full dome crossing takes roughly 80 to 160
        // seconds. Lower layers run faster, so the
        // parallax between layers reads at a glance.
        // Cirrus stays slowest on purpose: it is the
        // widest and highest layer, so the same metres
        // per second would look like racing wisps.
        let specs: [(layer: CloudLayer, count: Int,
                     variants: [String],
                     yRange: ClosedRange<Float>,
                     widthRange: ClosedRange<Float>,
                     sprites: Int, speed: Float,
                     opacity: Float)] = [
            // Heights clear the tallest towers: no cloud
            // sprite bottom comes near a roofline. Widths
            // and opacity are down from the old blanket.
            (.cirrus, VelvetPackStore.flag("weather.cloudsEnabled", true) ? max(0, Int(VelvetPackStore.number("weather.cloudCirrusCount", 7))) : 0,
             VelvetPackStore.list("weather.cloudCirrusVariants", ["cloud-cirrus-a", "cloud-cirrus-b"]),
             Float(VelvetPackStore.number("weather.cloudCirrusMinHeight", 132))...Float(VelvetPackStore.number("weather.cloudCirrusMaxHeight", 162)), Float(VelvetPackStore.number("weather.cloudCirrusMinWidth", 84))...Float(VelvetPackStore.number("weather.cloudCirrusMaxWidth", 132)), max(1, Int(VelvetPackStore.number("weather.cloudCirrusSprites", 2))), Float(VelvetPackStore.number("weather.cloudCirrusSpeed", 0.9)), Float(VelvetPackStore.number("weather.cloudCirrusOpacity", 0.34))),
            (.cumulus, VelvetPackStore.flag("weather.cloudsEnabled", true) ? max(0, Int(VelvetPackStore.number("weather.cloudCumulusCount", 14))) : 0,
             VelvetPackStore.list("weather.cloudCumulusVariants", ["cloud-cumulus-a", "cloud-cumulus-b", "cloud-cumulus-c"]),
             Float(VelvetPackStore.number("weather.cloudCumulusMinHeight", 112))...Float(VelvetPackStore.number("weather.cloudCumulusMaxHeight", 142)), Float(VelvetPackStore.number("weather.cloudCumulusMinWidth", 54))...Float(VelvetPackStore.number("weather.cloudCumulusMaxWidth", 90)), max(1, Int(VelvetPackStore.number("weather.cloudCumulusSprites", 3))), Float(VelvetPackStore.number("weather.cloudCumulusSpeed", 1.4)), Float(VelvetPackStore.number("weather.cloudCumulusOpacity", 0.52))),
            (.stratus, VelvetPackStore.flag("weather.cloudsEnabled", true) ? max(0, Int(VelvetPackStore.number("weather.cloudStratusCount", 6))) : 0,
             VelvetPackStore.list("weather.cloudStratusVariants", ["cloud-stratus-a"]),
             Float(VelvetPackStore.number("weather.cloudStratusMinHeight", 106))...Float(VelvetPackStore.number("weather.cloudStratusMaxHeight", 130)), Float(VelvetPackStore.number("weather.cloudStratusMinWidth", 70))...Float(VelvetPackStore.number("weather.cloudStratusMaxWidth", 108)), max(1, Int(VelvetPackStore.number("weather.cloudStratusSprites", 2))), Float(VelvetPackStore.number("weather.cloudStratusSpeed", 1.8)), Float(VelvetPackStore.number("weather.cloudStratusOpacity", 0.38)))
        ]

        for spec in specs {
            for index in 0..<spec.count {
                let group = Entity()
                group.name = "cloud_\(spec.layer.rawValue)_\(index)"
                let skyCfg = VelvetPackStore.config.sky
                let y = max(skyCfg.cloudMinHeight,
                    (spec.yRange.lowerBound
                        + random.nextFloat()
                        * (spec.yRange.upperBound
                           - spec.yRange.lowerBound))
                        * max(0.25, skyCfg.cloudHeightScale))
                // Place evenly around the entire 360-degree horizon so every
                // street, waterfront, and ocean view has rich Miami clouds.
                let azimuth = Self.cloudAzimuth(
                    random: &random, index: index)
                let horizontal = Self.maxCloudRadius(y: y)
                    * (0.58 + random.nextFloat() * 0.36)
                group.position = SIMD3<Float>(
                    Self.centre.x + cos(azimuth) * horizontal,
                    y,
                    Self.centre.z + sin(azimuth) * horizontal)
                let baseWidth = (spec.widthRange.lowerBound
                    + random.nextFloat()
                    * (spec.widthRange.upperBound
                       - spec.widthRange.lowerBound))
                    * VelvetPackStore.config.sky.cloudScale
                let aspect: Float = spec.layer == .cumulus
                    ? 0.44 : 0.22

                for spriteIndex in 0..<spec.sprites {
                    let variant = spec.variants.isEmpty
                        ? "cloud-cumulus-a"
                        : spec.variants[
                            (index + spriteIndex)
                                % spec.variants.count]
                    let spread = Float(spriteIndex)
                        - Float(spec.sprites - 1) / 2
                    let width = baseWidth
                        * (0.65 + random.nextFloat() * 0.38)
                    let sprite = makeSprite(
                        name: "\(group.name)_sprite\(spriteIndex)",
                        width: width,
                        height: width * aspect
                            * (0.85 + random.nextFloat() * 0.3))
                    sprite.position = SIMD3<Float>(
                        spread * baseWidth * 0.20
                            + (random.nextFloat() - 0.5) * 5,
                        (random.nextFloat() - 0.5)
                            * baseWidth * aspect * 0.16,
                        (random.nextFloat() - 0.5) * 14)
                    if random.nextFloat() > 0.5 {
                        sprite.scale.x = -abs(sprite.scale.x)
                    }
                    group.addChild(sprite)
                    cloudSprites.append(CloudSprite(
                        entity: sprite,
                        group: group,
                        variant: variant,
                        layer: spec.layer,
                        opacity: min(1, spec.opacity
                            * VelvetPackStore.config.sky.cloudOpacity
                            * (0.82 + random.nextFloat() * 0.18))))
                }
                clouds.addChild(group)
                cloudGroups.append(CloudGroup(
                    root: group,
                    speed: spec.speed
                        * VelvetPackStore.config.sky.cloudSpeedScale
                        * (0.85 + random.nextFloat() * 0.3),
                    wind: Self.windDirection(layer: spec.layer),
                    baseY: y,
                    phase: random.nextFloat() * 6.28,
                    layer: spec.layer))
            }
        }
        cloudsRoot = clouds
        root.addChild(clouds)
    }

    /// Azimuths in app coordinates, z south. Covers all 8 compass sectors
    /// evenly so north Brickell, east/west Strip, and south Biscayne Bay all have clouds.
    private static func cloudAzimuth(
        random: inout SeededRandom, index: Int
    ) -> Float {
        let centres: [Float] = [
            -Float.pi / 2, Float.pi / 2, 0, Float.pi,
            -Float.pi / 4, Float.pi / 4,
            -3 * Float.pi / 4, 3 * Float.pi / 4
        ]
        let centre = centres[index % centres.count]
        return centre + (random.nextFloat() - 0.5) * 0.85
    }

    /// Largest horizontal distance from centre that
    /// keeps a cloud inside the squashed dome.
    private static func maxCloudRadius(y: Float) -> Float {
        let normalisedY = min(y / (skyRadius * skySquash), 0.96)
        return skyRadius
            * sqrt(max(0, 1 - normalisedY * normalisedY))
            * 0.92
    }

    /// One wind for the whole sky, mostly eastward
    /// with a slight southward push (z is south), so
    /// clouds cross the street vista diagonally
    /// instead of sliding along one axis. Lower
    /// layers veer a few degrees further south,
    /// which separates them from the layer above
    /// over a minute of watching. Unit length, y 0.
    private static func windDirection(
        layer: CloudLayer
    ) -> SIMD3<Float> {
        let south: Float
        switch layer {
        case .cirrus: south = Float(VelvetPackStore.number("weather.windSouthCirrus", 0.16))
        case .cumulus: south = Float(VelvetPackStore.number("weather.windSouthCumulus", 0.22))
        case .stratus: south = Float(VelvetPackStore.number("weather.windSouthStratus", 0.28))
        }
        return simd_normalize(SIMD3<Float>(1, 0, south))
    }

    private func driftClouds(
        dt: Float, playerPosition: SIMD3<Float>
    ) {
        guard dt > 0 else { return }
        for cloud in cloudGroups {
            // Slow gust swell per cloud, bounded to
            // plus or minus 18 percent on a roughly
            // 48 second cycle, each cloud out of step
            // with the rest. Motion breathes instead
            // of running at one metronome speed. A
            // surging cumulus can briefly match a
            // lulling stratus, which reads as weather,
            // while the layer averages keep their
            // order.
            let gust = 1 + Float(VelvetPackStore.number("weather.cloudGustAmount", 0.18))
                * sin(elapsed * Float(VelvetPackStore.number("weather.cloudGustSpeed", 0.13)) + cloud.phase * 2.3)
            cloud.root.position += cloud.wind
                * (cloud.speed * gust * dt)
            cloud.root.position.y = cloud.baseY
                + sin(elapsed * Float(VelvetPackStore.number("weather.cloudBobSpeed", 0.05)) + cloud.phase) * Float(VelvetPackStore.number("weather.cloudBobAmount", 0.7))
            let limit = Self.maxCloudRadius(
                y: cloud.root.position.y)
            // Split the offset from centre into a part
            // along the wind and a perpendicular part.
            // The perpendicular part is the cloud lane:
            // it never changes while drifting, so wrap
            // keeps it and only flips the along-wind
            // part to the far side of the dome. The
            // cloud re-enters opposite where it left,
            // at the rim and out of the view centre,
            // and the layer never empties. This also
            // handles the southward drift, which the
            // old west-edge wrap ignored.
            let offset = SIMD3<Float>(
                cloud.root.position.x - Self.centre.x, 0,
                cloud.root.position.z - Self.centre.z)
            let along = simd_dot(offset, cloud.wind)
            if simd_length_squared(offset) > limit * limit,
               along > 0 {
                var lane = offset - cloud.wind * along
                var laneLength = simd_length(lane)
                if laneLength > limit {
                    // Only reachable if the bob shrank
                    // the limit under the lane. Pull the
                    // lane inside so the cloud cannot
                    // stick outside the dome re-wrapping.
                    lane *= (limit * 0.98) / laneLength
                    laneLength = limit * 0.98
                }
                let reentry = -sqrt(max(
                    0, limit * limit - laneLength * laneLength))
                let wrapped = lane + cloud.wind * reentry
                cloud.root.position.x = Self.centre.x + wrapped.x
                cloud.root.position.z = Self.centre.z + wrapped.z
            }
        }
        // Cylindrical billboarding: sprites yaw to face
        // the player, staying upright like real cloud
        // layers. No flat edge-on clouds.
        for sprite in cloudSprites {
            let world = sprite.group.position
                + sprite.entity.position
            let yaw = atan2(playerPosition.x - world.x,
                            playerPosition.z - world.z)
            let flip: Float = sprite.entity.scale.x < 0
                ? -1 : 1
            let width = abs(sprite.entity.scale.x)
            let height = sprite.entity.scale.y
            sprite.entity.orientation = simd_quatf(
                angle: yaw, axis: SIMD3<Float>(0, 1, 0))
            sprite.entity.scale = SIMD3<Float>(
                width * flip, height, 1)
        }
    }

    // MARK: - Sprite materials and textures

    /// Unit plane scaled to size. Scale x may be
    /// flipped for texture variety, billboarding in
    /// driftClouds preserves the flip.
    private func makeSprite(
        name: String, width: Float, height: Float
    ) -> ModelEntity {
        let sprite = ModelEntity(
            mesh: .generatePlane(width: 1, height: 1, cornerRadius: 0),
            materials: [UnlitMaterial(color: .white)])
        sprite.name = name
        sprite.scale = SIMD3<Float>(width, height, 1)
        return sprite
    }

    /// Explicit transparent blending with a separate
    /// opacity texture. This is the code-side route:
    /// PNG alpha alone, or Blender USDZ alpha, rendered
    /// solid on device before. Opacity threshold stays
    /// at zero so soft edges blend instead of masking.
    /// Depth writing off stops sprite clusters cutting
    /// hard holes in each other, depth reading on lets
    /// buildings occlude clouds correctly.
    private func spriteMaterial(
        named name: String,
        tint: SIMD3<Float>,
        alpha: Float
    ) -> UnlitMaterial {
        var material = UnlitMaterial(
            applyPostProcessToneMap: false)
        let fallback = fallbackTextures()
        let colourTexture = texture(named: name) ?? fallback?.colour
        let opacityTexture = texture(
            named: name + "-opacity", raw: true)
            ?? fallback?.opacity
        if let colourTexture {
            material.color = .init(
                tint: Self.uiColour(tint, alpha: alpha),
                texture: .init(colourTexture))
        } else {
            material.color = .init(
                tint: Self.uiColour(tint, alpha: alpha))
        }
        if let opacityTexture {
            material.blending = .transparent(
                opacity: PhysicallyBasedMaterial.Opacity(
                    texture: .init(opacityTexture)))
        } else {
            material.blending = .transparent(
                opacity: .init(floatLiteral: alpha))
        }
        material.opacityThreshold = 0
        material.faceCulling = .none
        material.readsDepth = true
        material.writesDepth = false
        return material
    }

    private func texture(
        named name: String, raw: Bool = false
    ) -> TextureResource? {
        let key = raw ? name + "|raw" : name
        if let cached = textureCache[key] {
            return cached
        }
        guard let url = VelvetPackStore.skyTextureURL(named: name)
                ?? Self.bundleURL(forResource: name, withExtension: "png")
        else { return nil }
        let loaded = try? TextureResource.load(
            contentsOf: url,
            withName: name,
            options: .init(semantic: raw ? .raw : .color))
        if let loaded {
            textureCache[key] = loaded
        }
        return loaded
    }

    /// Generated soft puff used only if a shipped PNG
    /// is missing, so a bundle mistake can never bring
    /// back solid sphere clouds or white rectangles.
    private func fallbackTextures()
        -> (colour: TextureResource, opacity: TextureResource)?
    {
        if let fallbackCloudTextures {
            return fallbackCloudTextures
        }
        let width = 256
        let height = 128
        var colourPixels = [UInt8](
            repeating: 0, count: width * height * 4)
        var opacityPixels = [UInt8](
            repeating: 0, count: width * height * 4)
        let puffs: [(Float, Float, Float, Float)] = [
            (0.50, 0.52, 0.34, 0.34),
            (0.34, 0.58, 0.24, 0.28),
            (0.66, 0.57, 0.26, 0.30),
            (0.44, 0.40, 0.22, 0.26),
            (0.59, 0.42, 0.20, 0.24)
        ]
        for row in 0..<height {
            for column in 0..<width {
                let u = Float(column) / Float(width - 1)
                let v = Float(row) / Float(height - 1)
                var density: Float = 0
                for puff in puffs {
                    let dx = (u - puff.0) / puff.2
                    let dy = (v - puff.1) / puff.3
                    density = max(
                        density,
                        exp(-(dx * dx + dy * dy) * 2.4))
                }
                let edge = Self.smoothstep(0, 0.08, u)
                    * Self.smoothstep(1, 0.92, u)
                    * Self.smoothstep(0, 0.10, v)
                    * Self.smoothstep(1, 0.90, v)
                let alpha = Self.clamp(
                    pow(density, 1.35) * edge, 0, 1)
                let shade = 0.68 + (1 - v) * 0.32
                let index = (row * width + column) * 4
                colourPixels[index] = UInt8(shade * 255)
                colourPixels[index + 1] = UInt8(
                    min(shade * 1.02, 1) * 255)
                colourPixels[index + 2] = UInt8(255)
                colourPixels[index + 3] = UInt8(alpha * 255)
                let grey = UInt8(alpha * 255)
                opacityPixels[index] = grey
                opacityPixels[index + 1] = grey
                opacityPixels[index + 2] = grey
                opacityPixels[index + 3] = 255
            }
        }
        let colourImage = Self.makeCGImage(
            pixels: colourPixels, width: width, height: height)
        let opacityImage = Self.makeCGImage(
            pixels: opacityPixels, width: width, height: height)
        let colour = colourImage.flatMap {
            Self.makeTexture(
                from: $0, semantic: .color, name: "city-cloud-fallback")
        }
        let opacity = opacityImage.flatMap {
            Self.makeTexture(
                from: $0, semantic: .raw, name: "city-cloud-fallback-opacity")
        }
        // Texture creation from a valid CGImage is the
        // documented route. The white 1x1 last resort
        // only guards a broken graphics context.
        let white = Self.whiteTexture()
        if let colourTex = colour ?? white,
           let opacityTex = opacity ?? white {
            let fallback = (colour: colourTex, opacity: opacityTex)
            fallbackCloudTextures = fallback
            return fallback
        }
        if let colour {
            let fallback = (colour: colour, opacity: colour)
            fallbackCloudTextures = fallback
            return fallback
        }
        if let opacity {
            let fallback = (colour: opacity, opacity: opacity)
            fallbackCloudTextures = fallback
            return fallback
        }
        if let white {
            let fallback = (colour: white, opacity: white)
            fallbackCloudTextures = fallback
            return fallback
        }
        return nil
    }

    private static func whiteTexture() -> TextureResource? {
        if let cached = cachedWhiteTexture { return cached }
        guard let image = makeCGImage(
            pixels: [255, 255, 255, 255], width: 1, height: 1),
              let texture = makeTexture(
                from: image, semantic: .color, name: "city-white")
        else { return nil }
        cachedWhiteTexture = texture
        return texture
    }

    private static var cachedWhiteTexture: TextureResource?

    /// Pack-first lookup, then the bundle, which still
    /// finds files when the synchronized Xcode group copies
    /// AssetsSky into a subdirectory instead of flattening
    /// to the root. Sky PNGs check the pack sky folder,
    /// other textures the pack textures folder.
    private static func bundleURL(
        forResource name: String, withExtension ext: String
    ) -> URL? {
        if ext == "png",
           let url = VelvetPackStore.skyTextureURL(named: name) {
            return url
        }
        if let url = VelvetPackStore.textureURL(named: name),
           url.pathExtension.lowercased() == ext {
            return url
        }
        if let url = VelvetPackStore.fileURL(
            relativePath: "sky/\(name).\(ext)") {
            return url
        }
        if let url = Bundle.main.url(
            forResource: name, withExtension: ext) {
            return url
        }
        let subdirs = ["AssetsSky", "AssetsLook", "AssetsAudio", "Assets3D"]
        for folder in subdirs {
            if let url = Bundle.main.url(
                forResource: name, withExtension: ext,
                subdirectory: folder) {
                return url
            }
        }
        return nil
    }

    /// iOS 26 RealityKit only offers an async
    /// `TextureResource(image:withName:options:)`. Write a
    /// temporary PNG and use the synchronous loader so sky
    /// and fallback sprites can still build on the main actor.
    private static func makeTexture(
        from image: CGImage,
        semantic: TextureResource.Semantic,
        name: String
    ) -> TextureResource? {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("velvet-\(name)-\(UUID().uuidString)")
            .appendingPathExtension("png")
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, "public.png" as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        defer { try? FileManager.default.removeItem(at: url) }
        return try? TextureResource.load(
            contentsOf: url,
            withName: name,
            options: .init(semantic: semantic))
    }

    private static func makeCGImage(
        pixels: [UInt8], width: Int, height: Int
    ) -> CGImage? {
        guard let provider = CGDataProvider(
            data: Data(pixels) as CFData)
        else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(
                rawValue: CGImageAlphaInfo.premultipliedLast
                    .rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent)
    }

    private func buildLights() {
        sunLight.name = "sunLight"
        if DeviceProfile.budget.shadowLights > 0 {
            RenderPolish.enableSunShadows(
                on: sunLight,
                maximumDistance: DeviceProfile.budget.sunShadowDistance)
        }
        root.addChild(sunLight)
        moonLight.name = "moonLight"
        root.addChild(moonLight)
        ambientLight.name = "cityAmbientLight"
        root.addChild(ambientLight)
        skyFillLight.name = "citySkyFillLight"
        root.addChild(skyFillLight)

        // Fixed pool, not one entity per lamp. Medium
        // uses four real lights that slide to the nearest
        // anchors. Every lamp head stays emissive.
        let lamps = Entity()
        lamps.name = "streetLampLights"
        let poolCap = Int(VelvetPackStore.number("weather.lampPoolCap", 0))
        let pool = max(1, poolCap > 0
            ? min(poolCap, DeviceProfile.budget.streetLightPool)
            : DeviceProfile.budget.streetLightPool)
        for index in 0..<pool {
            let position = SIMD3<Float>(0, 5.4, 4.25)
            let light = Entity()
            light.name = "streetLampLight_\(index)"
            light.position = position
            light.isEnabled = false
            lamps.addChild(light)
            lampLights.append((light, position))
        }
        root.addChild(lamps)
    }

    /// Nudges the existing dusk HDRI brighter by day
    /// and quieter at night. Does not reload the
    /// environment resource or add lights.
    private func refreshImageBasedLighting(force: Bool) {
        guard let sceneRoot else { return }
        guard var ibl = sceneRoot.components[
            ImageBasedLightComponent.self] else { return }
        // Dusk boost: the dusk HDRI carries more of
        // the golden hour bounce on stucco and wet
        // road exactly when the sun is low.
        let exponent = atmosphere.iblExponent
            * VelvetPackStore.config.sky.exposure
            * Float(VelvetPackStore.number("weather.iblScale", 1))
            + max(atmosphere.duskFactor, atmosphere.dawnFactor)
                * Float(VelvetPackStore.number(
                    "weather.iblDuskBoost", 0.58))
        guard force || abs(exponent - lastIBLExponent) > 0.015
        else { return }
        lastIBLExponent = exponent
        ibl.intensityExponent = exponent
        sceneRoot.components.set(ibl)
    }

    // MARK: - Small helpers

    private static func clamp(_ value: Float,
                              _ low: Float,
                              _ high: Float) -> Float {
        min(max(value, low), high)
    }

    /// Smooth ramp from 0 at edge0 to 1 at edge1.
    /// Edges may be reversed for a falling ramp.
    private static func smoothstep(_ edge0: Float,
                                   _ edge1: Float,
                                   _ value: Float) -> Float {
        let t = clamp((value - edge0) / (edge1 - edge0), 0, 1)
        return t * t * (3 - 2 * t)
    }

    private static func lerp(_ a: Float, _ b: Float,
                             _ t: Float) -> Float {
        a + (b - a) * clamp(t, 0, 1)
    }

    private static func lerp(_ a: SIMD3<Float>,
                             _ b: SIMD3<Float>,
                             _ t: Float) -> SIMD3<Float> {
        a + (b - a) * clamp(t, 0, 1)
    }

    private static func uiColour(_ rgb: SIMD3<Float>) -> UIColor {
        uiColour(rgb, alpha: 1)
    }

    private static func uiColour(
        _ rgb: SIMD3<Float>, alpha: Float
    ) -> UIColor {
        UIColor(red: CGFloat(clamp(rgb.x, 0, 1)),
                green: CGFloat(clamp(rgb.y, 0, 1)),
                blue: CGFloat(clamp(rgb.z, 0, 1)),
                alpha: CGFloat(clamp(alpha, 0, 1)))
    }

    /// Tiny deterministic generator so stars and
    /// clouds sit in the same place every launch.
    private struct SeededRandom {
        private var state: UInt64

        init(seed: UInt64) {
            state = seed &* 0x9E3779B97F4A7C15 &+ 1
        }

        mutating func nextFloat() -> Float {
            state = state &* 6364136223846793005
                &+ 1442695040888963407
            return Float((state >> 33) & 0xFFFFFF)
                / Float(0x1000000)
        }
    }
}
