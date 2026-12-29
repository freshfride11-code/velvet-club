//
//  PlayerCar.swift
//  Velvet City
//
//  Car ownership and driving. Three showroom cars sit in
//  marked bays on the south curb of Velvet Street, each
//  with a Velvet Auto sign. Walking up to one offers the
//  dealership sheet. Prices are set against club job
//  rewards (50 to 240 coins a shift): the sedan is a few
//  good shifts away, the sports car is a savings goal.
//
//  The owned car is a real entity in the street: it stays
//  where it was parked, persists across launches, blocks
//  the player, NPCs and traffic, and can be entered and
//  driven with throttle, brake/reverse, steering, horn
//  and headlights. Driving collision is three circles
//  along the body tested against the same street
//  colliders, people and moving traffic the walking
//  collision uses, so the car cannot pass through
//  buildings, furniture, people or traffic either.
//
//  Car model contract, same as TrafficSystem: local +x
//  is the nose, wheels are named TrafficWheelFL/FR/RL/RR
//  pivots. Heading is a floor-plane angle: forward is
//  (cos heading, sin heading) in x/z, so heading 0 faces
//  east and the entity yaw is -heading.
//

import Foundation
import RealityKit
import simd
import SwiftUI
import UIKit

/// The ten cars Velvet Auto sells. Lengths and wheel
/// radii are measured from the traffic blend files, the
/// same numbers TrafficSystem drives with.
enum PlayerCarKind: String, Codable, CaseIterable, Identifiable {
    case hatchback, sedan, taxi, convertible, suv, pickup, van, police, supercar, race
    // Legacy saved kind from the first dealership.
    // It decodes through init below, never listed.
    var id: String { rawValue }
    init?(rawValue: String) {
        switch rawValue {
        case "sports": self = .supercar
        default:
            guard let kind = Self.allCases.first(
                where: { $0.rawValue == rawValue })
            else { return nil }
            self = kind
        }
    }
    /// Pack car definition for this kind, keyed by raw
    /// value or by authored asset name. A def field
    /// only overrides when usable (non-empty label or
    /// asset, positive price/speed/acceleration), so a
    /// price-only def keeps authored physics.
    var carDef: VelvetPackStore.Config.CarDef? {
        VelvetPackStore.config.carDefs[rawValue]
            ?? VelvetPackStore.config.carDefs[authoredAssetName]
    }

    var title: String {
        if let label = carDef?.label, !label.isEmpty {
            return label
        }
        return VelvetPackStore.text(
            "car.\(rawValue).title", authoredTitle)
    }
    var authoredTitle: String {
        switch self {
        case .hatchback: return "Velvet Hatch"
        case .sedan: return "Velvet Luxury Sedan"
        case .taxi: return "Velvet Taxi"
        case .convertible: return "Velvet Convertible"
        case .suv: return "Velvet Luxury SUV"
        case .pickup: return "Velvet Pickup"
        case .van: return "Velvet Van"
        case .police: return "Velvet Patrol"
        case .supercar: return "Velvet Supercar"
        case .race: return "Velvet Coupe"
        }
    }
    var price: Int {
        if let def = carDef, Int(def.price ?? 0) > 0 {
            return Int(def.price ?? 0)
        }
        let global = VelvetPackStore.number("car.price", 0)
        if global > 0 { return Int(global) }
        return Int((VelvetPackStore.number(
            "car.\(rawValue).price", Double(authoredPrice))
            * VelvetPackStore.number("car.priceScale", 1)).rounded())
    }
    var authoredPrice: Int {
        switch self {
        case .hatchback: return 650
        case .sedan: return 1100
        case .taxi: return 1250
        case .convertible: return 2100
        case .suv: return 2400
        case .pickup: return 2300
        case .van: return 1900
        case .police: return 2600
        case .supercar: return 5200
        case .race: return 6800
        }
    }
    var detail: String {
        VelvetPackStore.text(
            "car.\(rawValue).detail", authoredDetail)
    }
    var authoredDetail: String {
        switch self {
        case .hatchback: return "Small, nimble, easy to park"
        case .sedan: return "Burgundy luxury, smooth steering"
        case .taxi: return "City cab, tight turning circle"
        case .convertible: return "Open top, light and playful"
        case .suv: return "Tall luxury, strong and steady"
        case .pickup: return "Big bed, heavy, pulls hard"
        case .van: return "Room for everyone, gentle pace"
        case .police: return "Patrol spec, brakes and grip"
        case .supercar: return "Low, wide, very fast"
        case .race: return "Candy red coupe, sharp and low"
        }
    }
    /// Showroom and owned cars use the sculpted painted
    /// USDZ files. Sedan, SUV and the former race slot
    /// load the luxury sedan, pearl SUV and candy coupe.
    var assetName: String {
        // Lookup by raw value only here: carDef itself
        // falls back to the authored asset name.
        if let asset = VelvetPackStore.config
            .carDefs[rawValue]?.asset, !asset.isEmpty,
           !asset.contains("coupe"),
           !VelvetPackStore.isBannedCar(asset) {
            return asset
        }
        let tuned = VelvetPackStore.text(
            "car.\(rawValue).asset", authoredAssetName)
        return tuned.contains("coupe")
            || VelvetPackStore.isBannedCar(tuned)
            ? authoredAssetName : tuned
    }
    var authoredAssetName: String {
        switch self {
        case .sedan: return "traffic-luxury-sedan"
        case .suv: return "traffic-luxury-suv"
        case .race: return "traffic-race"
        default: return "traffic-\(rawValue)"
        }
    }
    var length: Float {
        Float(VelvetPackStore.number(
            "car.\(rawValue).length", Double(authoredLength)))
    }
    var authoredLength: Float {
        switch self {
        case .hatchback: return 4.25
        case .sedan: return 5.10
        case .taxi: return 4.95
        case .convertible: return 4.65
        case .suv: return 5.20
        case .pickup: return 5.35
        case .van: return 5.15
        case .police: return 5.00
        case .supercar: return 4.70
        case .race: return 4.62
        }
    }
    var width: Float {
        Float(VelvetPackStore.number(
            "car.\(rawValue).width", Double(authoredWidth)))
    }
    var authoredWidth: Float {
        switch self {
        case .hatchback: return 1.82
        case .suv, .van: return 2.36
        case .race: return 2.17
        case .pickup: return 2.05
        case .supercar: return 1.98
        default: return 1.90
        }
    }
    var wheelRadius: Float {
        Float(VelvetPackStore.number(
            "car.\(rawValue).wheelRadius", Double(authoredWheelRadius)))
    }
    var authoredWheelRadius: Float {
        switch self {
        case .hatchback: return 0.33
        case .race: return 0.34
        case .supercar, .convertible: return 0.35
        case .sedan, .taxi: return 0.355
        case .police: return 0.37
        case .van: return 0.38
        case .suv: return 0.42
        case .pickup: return 0.43
        }
    }
    var wheelbase: Float {
        Float(VelvetPackStore.number(
            "car.\(rawValue).wheelbase", Double(authoredWheelbase)))
    }
    var authoredWheelbase: Float {
        switch self {
        case .hatchback: return 2.60
        case .supercar: return 2.70
        case .race, .convertible: return 2.75
        case .sedan, .taxi, .suv, .police: return 2.95
        case .van: return 3.15
        case .pickup: return 3.25
        }
    }
    var topSpeed: Float {
        if let def = carDef, Float(def.topSpeed ?? 0) > 0 {
            return Float(def.topSpeed ?? 0)
        }
        let global = VelvetPackStore.number("car.topSpeed", 0)
        if global > 0 { return Float(global) }
        return Float(VelvetPackStore.number(
            "car.\(rawValue).topSpeed", Double(authoredTopSpeed))
            * VelvetPackStore.number("car.topSpeedScale", 1))
    }
    var authoredTopSpeed: Float {
        switch self {
        case .van: return 13.5
        case .hatchback: return 15
        case .taxi: return 16
        case .sedan: return 17
        case .pickup: return 16.5
        case .suv: return 17.5
        case .convertible: return 19
        case .police: return 20
        case .supercar: return 26
        case .race: return 28
        }
    }
    var acceleration: Float {
        if let def = carDef, Float(def.acceleration ?? 0) > 0 {
            return Float(def.acceleration ?? 0)
        }
        let global = VelvetPackStore.number(
            "car.acceleration", 0)
        if global > 0 { return Float(global) }
        return Float(VelvetPackStore.number(
            "car.\(rawValue).acceleration",
            Double(authoredAcceleration))
            * VelvetPackStore.number("car.accelerationScale", 1))
    }
    var authoredAcceleration: Float {
        switch self {
        case .van: return 3.8
        case .pickup: return 4.6
        case .suv: return 5.2
        case .hatchback: return 5.4
        case .taxi: return 5.6
        case .sedan: return 6.0
        case .convertible: return 7.2
        case .police: return 7.6
        case .supercar: return 10.5
        case .race: return 11.5
        }
    }
    var brakeForce: Float {
        Float(VelvetPackStore.number(
            "car.\(rawValue).brakeForce", Double(authoredBrakeForce)))
    }
    var authoredBrakeForce: Float {
        switch self {
        case .van, .pickup: return 8.0
        case .suv: return 8.8
        case .race, .supercar: return 13.0
        case .police: return 11.5
        default: return 9.5
        }
    }
    /// Steering lock at walking pace; shrinks with speed.
    var maxSteeringLock: Float {
        Float(VelvetPackStore.number(
            "car.\(rawValue).maxSteeringLock", Double(authoredMaxSteeringLock)))
    }
    var authoredMaxSteeringLock: Float {
        switch self {
        case .taxi, .hatchback: return 0.66
        case .van, .pickup: return 0.48
        case .race, .supercar: return 0.52
        default: return 0.58
        }
    }
    /// Showroom cars sit cleanly in south-curb asphalt bays (z = 15.75),
    /// spaced 14 m apart along Biscayne Blvd strictly between Brickell Ave (-140)
    /// and Biscayne Waterfront Ave (60).
    var displayPosition: SIMD3<Float> {
        let authoredXs: [Float] = [
            -114, -100, -86, -72,
            -58, -44, -30,
            -14, 0, 16
        ]
        let index = Self.allCases.firstIndex(of: self) ?? 0
        let x = index < authoredXs.count ? authoredXs[index] : 16
        return SIMD3<Float>(x, 0, Float(VelvetPackStore.number("car.displayBayZ", 15.75)))
    }
    var accentColor: UIColor {
        switch self {
        case .hatchback: return UIColor(red: 0.05, green: 0.65, blue: 0.55, alpha: 1)
        case .sedan: return UIColor(red: 0.15, green: 0.45, blue: 0.95, alpha: 1)
        case .taxi: return UIColor(red: 0.98, green: 0.72, blue: 0.03, alpha: 1)
        case .convertible: return UIColor(red: 0.55, green: 0.05, blue: 0.65, alpha: 1)
        case .suv: return UIColor(red: 0.95, green: 0.55, blue: 0.10, alpha: 1)
        case .pickup: return UIColor(red: 0.05, green: 0.25, blue: 0.55, alpha: 1)
        case .van: return UIColor(red: 0.75, green: 0.78, blue: 0.82, alpha: 1)
        case .police: return UIColor(red: 0.10, green: 0.20, blue: 0.85, alpha: 1)
        case .supercar: return UIColor(red: 0.95, green: 0.55, blue: 0.02, alpha: 1)
        case .race: return UIColor(red: 0.95, green: 0.15, blue: 0.25, alpha: 1)
        }
    }
}

/// Saved ownership: which cars are owned, which one is
/// out on the street, and where it was parked.
struct OwnedCarState: Codable {
    var ownedKinds: [String] = []
    var activeKind: String?
    var x: Float = PlayerCarSystem.deliveryBay.x
    var z: Float = PlayerCarSystem.deliveryBay.z
    var heading: Float = 0
}

enum PlayerCarStore {
    private static let key = "velvetcity.ownedCar"

    static func load() -> OwnedCarState {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode(
                  OwnedCarState.self, from: data) else {
            return OwnedCarState()
        }
        return saved
    }

    static func save(_ state: OwnedCarState) {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

@MainActor
final class PlayerCarSystem {

    let root = Entity()

    /// South-curb asphalt delivery bay clear of cross streets (x = 22, 102)
    /// and eastbound lane (z = 12.7), with an easy pull-out facing east.
    nonisolated static var deliveryBay: SIMD3<Float> {
        SIMD3<Float>(Float(VelvetPackStore.number("car.deliveryBayX", 84)), 0,
                     Float(VelvetPackStore.number("car.deliveryBayZ", 15.75)))
    }

    private(set) var state: OwnedCarState
    private(set) var speed: Float = 0
    private(set) var steeringAngle: Float = 0
    var headlightsOn = false

    private var displayCars: [(kind: PlayerCarKind,
                               entity: Entity)] = []
    private var ownedEntity: Entity?
    private var wheels: [AssetLoader.WheelRig] = []
    private var brakeLights: [ModelEntity] = []
    private var headlight: Entity?
    private var headlightDiscs: [ModelEntity] = []
    private var wheelSpin: Float = 0
    // Staged streaming state, same contract as
    // TrafficSystem: owned car first, showroom cars
    // one file at a time behind gameplay, generation
    // token cancels a load whose street visit ended.
    private var loadStarted = false
    private var loadGeneration = 0
    private var nextShowroomIndex = 0
    private var loadingShowroom = false
    private var dealershipSignAdded = false
    private var ownedLoading = false
    private(set) var fullyLoaded = false

    init() {
        var loaded = PlayerCarStore.load()
        // Migrate any car saved at the legacy sidewalk bay (x = 30, z = 19.2)
        // or the squeezed v68 pack bay (x = 7, between showroom cars at 0 and 16)
        // onto the open Miami south-curb delivery bay.
        let atLegacySidewalk = abs(loaded.x - 30) < 2.0 && abs(loaded.z - 19.2) < 1.5
        let atSqueezedV68Bay = abs(loaded.x - 7) < 3.0 && abs(loaded.z - 15.75) < 2.0
        if atLegacySidewalk || atSqueezedV68Bay {
            loaded.x = Self.deliveryBay.x
            loaded.z = Self.deliveryBay.z
        }
        state = loaded
        root.name = "playerCarSystem"
        root.isEnabled = false
    }

    var activeKind: PlayerCarKind? {
        state.activeKind.flatMap(PlayerCarKind.init(rawValue:))
    }

    func owns(_ kind: PlayerCarKind) -> Bool {
        state.ownedKinds.contains(kind.rawValue)
    }

    var position: SIMD3<Float> {
        let y = CityMap.bridgeHeight(x: state.x, z: state.z)
        return SIMD3<Float>(state.x, y > 0.01 ? y + 0.05 : 0, state.z)
    }

    var heading: Float { state.heading }

    var forward: SIMD3<Float> {
        SIMD3<Float>(cos(state.heading), 0, sin(state.heading))
    }

    /// Right-hand side of the car, for the exit door.
    var right: SIMD3<Float> {
        SIMD3<Float>(-sin(state.heading), 0, cos(state.heading))
    }

    // MARK: - Loading

    /// Frees showroom and owned car entities when
    /// leaving the street. Ownership state persists and
    /// cars reload on next entry. No content is lost.
    /// Bumping the generation cancels any staged load
    /// still in flight from this visit.
    func unload() {
        loadGeneration += 1
        for child in Array(root.children) {
            child.removeFromParent()
        }
        displayCars = []
        ownedEntity = nil
        wheels = []
        brakeLights = []
        headlight = nil
        headlightDiscs = []
        loadStarted = false
        nextShowroomIndex = 0
        loadingShowroom = false
        dealershipSignAdded = false
        ownedLoading = false
        fullyLoaded = false
        root.isEnabled = false
    }

    /// First street stage for this system: the owned
    /// car only, so Enter Car works soon after the
    /// street turns playable. Showroom cars stream
    /// later through loadShowroom. Breadcrumb fires
    /// before the file loads.
    func loadOwnedCar(
        breadcrumb: @escaping @MainActor (String) -> Void,
        shouldContinue: @escaping @MainActor () -> Bool
    ) async {
        loadStarted = true
        if !dealershipSignAdded {
            root.addChild(makeDealershipSign())
            dealershipSignAdded = true
        }
        await reloadOwnedCar(breadcrumb: breadcrumb,
                             shouldContinue: shouldContinue)
    }

    /// Streams the ten showroom cars one file at a
    /// time, yielding between files. Each car is its
    /// own USDZ instance, never a clone. A missing
    /// file falls back to a procedural car, same rule
    /// as traffic, so the bays are never empty.
    func loadShowroom(
        staggerMs: UInt64,
        breadcrumb: @escaping @MainActor (String) -> Void,
        shouldContinue: @escaping @MainActor () -> Bool
    ) async {
        guard !loadingShowroom else { return }
        loadingShowroom = true
        loadStarted = true
        let generation = loadGeneration
        let listed = VelvetPackStore.list(
            "car.showroomKinds", []).compactMap {
            PlayerCarKind(rawValue: $0)
        }
        let allKinds = listed.isEmpty
            ? PlayerCarKind.allCases : listed
        let kinds = Array(allKinds.prefix(max(0,
            Int(VelvetPackStore.number(
                "car.maxShowroomCars",
                Double(allKinds.count))))))
        while nextShowroomIndex < kinds.count {
            guard generation == loadGeneration,
                  shouldContinue() else { break }
            let kind = kinds[nextShowroomIndex]
            breadcrumb("Street showroom "
                + "\(nextShowroomIndex + 1)/\(kinds.count): "
                + "\(kind.assetName).usdz")
            let holder = Entity()
            holder.name = "showroomCar_\(kind.rawValue)"
            if let model = await AssetLoader.loadCarInstance(
                named: kind.assetName) {
                RenderPolish.preserveCarPaint(
                    model, kind: kind.rawValue,
                    seed: Int(kind.displayPosition.x))
                holder.addChild(model)
            } else if let model = await AssetLoader.loadCarInstance(
                named: VelvetPackStore.text("car.fallbackAsset", "traffic-supercar")) {
                RenderPolish.preserveCarPaint(
                    model, kind: kind.rawValue,
                    seed: Int(kind.displayPosition.x))
                holder.addChild(model)
            }
            guard generation == loadGeneration,
                  shouldContinue() else { break }
            holder.position = kind.displayPosition
            holder.orientation = simd_quatf(
                angle: 0, axis: SIMD3<Float>(0, 1, 0))
            root.addChild(holder)
            displayCars.append((kind, holder))
            root.addChild(makeBayMarker(kind: kind))
            root.addChild(makeSign(kind: kind))
            nextShowroomIndex += 1
            try? await Task.sleep(
                nanoseconds: staggerMs * 1_000_000)
        }
        loadingShowroom = false
        fullyLoaded = nextShowroomIndex >= kinds.count
    }

    /// Rebuilds the owned car entity for the active
    /// kind. Called after a purchase or a switch, and
    /// as the first street streaming stage.
    func reloadOwnedCar(
        breadcrumb: (@MainActor (String) -> Void)? = nil,
        shouldContinue: (@MainActor () -> Bool)? = nil
    ) async {
        // Buying from a sheet outside the street must not
        // load car meshes into a club scene. The owned
        // car builds when the street streams in.
        guard loadStarted, !ownedLoading else { return }
        ownedLoading = true
        let generation = loadGeneration
        ownedEntity?.removeFromParent()
        ownedEntity = nil
        wheels = []
        brakeLights = []
        headlight = nil
        headlightDiscs = []
        if let kind = activeKind {
            breadcrumb?("Street owned car: "
                + "\(kind.assetName).usdz")
            let holder = Entity()
            holder.name = "ownedCar_\(kind.rawValue)"
            if let model = await AssetLoader.loadCarInstance(
                named: kind.assetName) {
                RenderPolish.preserveCarPaint(
                    model, kind: kind.rawValue,
                    seed: Int(kind.displayPosition.x))
                holder.addChild(model)
            } else if let model = await AssetLoader.loadCarInstance(
                named: VelvetPackStore.text("car.fallbackAsset", "traffic-supercar")) {
                RenderPolish.preserveCarPaint(
                    model, kind: kind.rawValue,
                    seed: Int(kind.displayPosition.x))
                holder.addChild(model)
            }
            // Street visit ended while the file parsed:
            // drop the entity, never add it after unload.
            if generation == loadGeneration,
               shouldContinue?() ?? true {
                collectWheels(in: holder)
                addLights(to: holder, kind: kind)
                holder.addChild(makeOwnedMarker(kind: kind))
                root.addChild(holder)
                ownedEntity = holder
                placeOwnedCar()
            }
        }
        ownedLoading = false
    }

    private func collectWheels(in root: Entity) {
        wheels = AssetLoader.collectWheelRigs(in: root)
    }

    /// Headlight spotlight at the nose, glowing discs
    /// for the lamps, brake light boxes at the rear.
    /// SpotLight shines along local -Z, so the holder
    /// turns -90 degrees to aim down local +x, the nose.
    private func addLights(to holder: Entity,
                           kind: PlayerCarKind) {
        let spot = Entity()
        spot.name = "ownedHeadlight"
        spot.position = SIMD3<Float>(kind.length / 2 + 0.2,
                                     0.7, 0)
        spot.orientation = simd_quatf(
            angle: -.pi / 2, axis: SIMD3<Float>(0, 1, 0))
        spot.components.set(SpotLightComponent(
            color: UIColor(red: 1.0, green: 0.93,
                           blue: 0.78, alpha: 1),
            intensity: 0, innerAngleInDegrees: Float(VelvetPackStore.number("car.headlightInnerAngle", 24)),
            outerAngleInDegrees: Float(VelvetPackStore.number("car.headlightOuterAngle", 42)), attenuationRadius: Float(VelvetPackStore.number("car.headlightRadius", 22))))
        holder.addChild(spot)
        headlight = spot
        for side in [-0.58, 0.58] as [Float] {
            let disc = ModelEntity(
                mesh: .generateCylinder(height: 0.05, radius: 0.13),
                materials: [UnlitMaterial(color: UIColor(
                    red: 0.45, green: 0.45, blue: 0.40, alpha: 1))])
            disc.name = "ownedHeadlightDisc"
            disc.position = SIMD3<Float>(
                kind.length / 2 + 0.02, 0.68, side)
            disc.orientation = simd_quatf(
                angle: .pi / 2, axis: SIMD3<Float>(0, 0, 1))
            holder.addChild(disc)
            headlightDiscs.append(disc)
            let brake = ModelEntity(
                mesh: .generateBox(
                    size: SIMD3<Float>(0.06, 0.12, 0.42)),
                materials: [UnlitMaterial(color: UIColor(
                    red: 0.55, green: 0.03, blue: 0.03, alpha: 1))])
            brake.name = "ownedBrakeLight"
            // Behind the authored taillight unit at
            // -length/2 - 0.045 in the USDZ.
            brake.position = SIMD3<Float>(
                -kind.length / 2 - 0.11, 0.82, side)
            holder.addChild(brake)
            brakeLights.append(brake)
        }
    }

    /// Coloured ring under a showroom car so the bay
    /// reads as a display, not street parking.
    private func makeBayMarker(kind: PlayerCarKind) -> Entity {
        let ring = ModelEntity(
            mesh: .generateCylinder(height: 0.03, radius: 3.1),
            materials: [UnlitMaterial(color: kind.accentColor)])
        ring.name = "showroomBay_\(kind.rawValue)"
        ring.scale = SIMD3<Float>(1, 1, 0.42)
        ring.position = SIMD3<Float>(
            kind.displayPosition.x, 0.03,
            kind.displayPosition.z)
        return ring
    }

    /// Gold ring under the owned car: this one is yours,
    /// find it again after a club night.
    private func makeOwnedMarker(kind: PlayerCarKind) -> Entity {
        let ring = ModelEntity(
            mesh: .generateCylinder(height: 0.03, radius: 3.1),
            materials: [UnlitMaterial(color: UIColor(
                red: 1.0, green: 0.80, blue: 0.25, alpha: 1))])
        ring.name = "ownedCarMarker"
        ring.scale = SIMD3<Float>(1, 1, 0.42)
        ring.position = SIMD3<Float>(0, 0.03, 0)
        return ring
    }

    /// Price board on the south sidewalk behind each
    /// showroom car, accent stripe on top. The price
    /// itself is in the prompt and the sheet, text
    /// geometry is not worth the API risk here.
    private func makeSign(kind: PlayerCarKind) -> Entity {
        let sign = Entity()
        sign.name = "showroomSign_\(kind.rawValue)"
        let postMaterial = SimpleMaterial(
            color: UIColor(white: 0.25, alpha: 1),
            roughness: 0.5, isMetallic: true)
        for side in [-0.7, 0.7] as [Float] {
            let post = ModelEntity(
                mesh: .generateBox(
                    size: SIMD3<Float>(0.07, 1.5, 0.07)),
                materials: [postMaterial])
            post.position = SIMD3<Float>(side, 0.75, 0)
            sign.addChild(post)
        }
        let board = ModelEntity(
            mesh: .generateBox(
                size: SIMD3<Float>(1.9, 0.85, 0.08)),
            materials: [SimpleMaterial(
                color: UIColor(red: 0.06, green: 0.06,
                               blue: 0.10, alpha: 1),
                roughness: 0.35, isMetallic: false)])
        board.position = SIMD3<Float>(0, 1.55, 0)
        sign.addChild(board)
        let stripe = ModelEntity(
            mesh: .generateBox(
                size: SIMD3<Float>(1.9, 0.16, 0.09)),
            materials: [UnlitMaterial(color: kind.accentColor)])
        stripe.position = SIMD3<Float>(0, 1.90, 0)
        sign.addChild(stripe)
        sign.position = SIMD3<Float>(
            kind.displayPosition.x, 0, 17.6)
        return sign
    }

    /// Velvet Auto board over the delivery bay.
    private func makeDealershipSign() -> Entity {
        let sign = Entity()
        sign.name = "velvetAutoSign"
        let postMaterial = SimpleMaterial(
            color: UIColor(white: 0.25, alpha: 1),
            roughness: 0.5, isMetallic: true)
        for side in [-2.6, 2.6] as [Float] {
            let post = ModelEntity(
                mesh: .generateBox(
                    size: SIMD3<Float>(0.10, 3.4, 0.10)),
                materials: [postMaterial])
            post.position = SIMD3<Float>(side, 1.7, 0)
            sign.addChild(post)
        }
        let board = ModelEntity(
            mesh: .generateBox(
                size: SIMD3<Float>(6.2, 1.1, 0.10)),
            materials: [UnlitMaterial(color: UIColor(
                red: 0.45, green: 0.08, blue: 0.55, alpha: 1))])
        board.position = SIMD3<Float>(0, 3.35, 0)
        sign.addChild(board)
        let stripe = ModelEntity(
            mesh: .generateBox(
                size: SIMD3<Float>(6.2, 0.18, 0.11)),
            materials: [UnlitMaterial(color: UIColor(
                red: 1.0, green: 0.80, blue: 0.25, alpha: 1))])
        stripe.position = SIMD3<Float>(0, 2.86, 0)
        sign.addChild(stripe)
        sign.position = SIMD3<Float>(
            Self.deliveryBay.x, 0, 17.6)
        return sign
    }

    // MARK: - Ownership

    /// Records a purchase and delivers the car to the
    /// bay. Wallet movement is the caller's job.
    func recordPurchase(_ kind: PlayerCarKind) {
        if !owns(kind) {
            state.ownedKinds.append(kind.rawValue)
        }
        deliver(kind)
    }

    /// Brings an owned car to the delivery bay and
    /// makes it the active car. Also the lost-car
    /// recovery: wherever it was left, it comes back.
    func deliver(_ kind: PlayerCarKind) {
        state.activeKind = kind.rawValue
        state.x = Self.deliveryBay.x
        state.z = Self.deliveryBay.z
        state.heading = 0
        speed = 0
        steeringAngle = 0
        save()
        placeOwnedCar()
    }

    func save() {
        PlayerCarStore.save(state)
    }

    /// Parks the car where it is and persists it.
    func park() {
        speed = 0
        steeringAngle = 0
        save()
        placeOwnedCar()
    }

    /// Moves the active owned car cleanly during Miami map fast-travel.
    func teleport(to destination: SIMD3<Float>, heading: Float) {
        state.x = destination.x
        state.z = destination.z
        state.heading = heading
        speed = 0
        steeringAngle = 0
        save()
        placeOwnedCar()
    }

    /// Summons the player's active car (or grants a starter Velvet Supercar
    /// if none is owned yet) directly to `destination` and ensures its 3D mesh
    /// is loaded so the player can hop in and drive immediately.
    func summonNear(
        _ destination: SIMD3<Float>,
        heading: Float,
        defaultKind: PlayerCarKind = .supercar
    ) async {
        if activeKind == nil {
            if !owns(defaultKind) {
                state.ownedKinds.append(defaultKind.rawValue)
            }
            state.activeKind = defaultKind.rawValue
        }
        loadStarted = true
        state.x = destination.x
        state.z = destination.z
        state.heading = heading
        speed = 0
        steeringAngle = 0
        save()
        if ownedEntity == nil {
            await reloadOwnedCar()
        } else {
            placeOwnedCar()
        }
    }

    private func placeOwnedCar() {
        guard let ownedEntity else { return }
        ownedEntity.position = position
        let pitch = CityMap.bridgePitch(
            x: state.x, z: state.z,
            forwardX: cos(state.heading),
            forwardZ: sin(state.heading))
        let qYaw = simd_quatf(
            angle: -state.heading,
            axis: SIMD3<Float>(0, 1, 0))
        let qPitch = simd_quatf(
            angle: pitch,
            axis: SIMD3<Float>(0, 0, 1))
        ownedEntity.orientation = qYaw * qPitch
    }

    // MARK: - Proximity and colliders

    /// Showroom car in reach of the player, for the
    /// View prompt. South curb bays, 3.4 m reach.
    func nearbyDisplayCar(to player: SIMD3<Float>)
        -> PlayerCarKind? {
        var best: PlayerCarKind?
        var bestDistance: Float = Float(VelvetPackStore.number("car.interactDistance", 3.4))
        // Only cars already streamed in offer a prompt;
        // a bay still loading is not an invisible car.
        for kind in displayCars.map { $0.kind } {
            let d = simd_distance(
                SIMD2<Float>(kind.displayPosition.x,
                             kind.displayPosition.z),
                SIMD2<Float>(player.x, player.z))
            if d < bestDistance {
                bestDistance = d
                best = kind
            }
        }
        return best
    }

    /// True when the player stands by the owned car
    /// door and can get in.
    func isNearOwnedCar(_ player: SIMD3<Float>) -> Bool {
        guard activeKind != nil, ownedEntity != nil
        else { return false }
        return simd_distance(
            SIMD2<Float>(state.x, state.z),
            SIMD2<Float>(player.x, player.z)) < Float(VelvetPackStore.number("car.interactDistance", 3.4))
    }

    /// Body circle radius 0.84, slightly inside the
    /// 1.96 m model width: the lanes are 2.2 m apart
    /// centre to centre with parked cars both sides,
    /// and a fatter body cannot drive the lane at all.
    /// Three circles along a car body, shared Collider
    /// form. Used for the owned and showroom cars so
    /// nobody walks through them.
    private func bodyColliders(centre: SIMD3<Float>,
                               heading: Float,
                               kind: PlayerCarKind)
        -> [Collider] {
        let fwd = SIMD2<Float>(cos(heading), sin(heading))
        let offset = kind.length / 2 - Float(VelvetPackStore.number("collision.carBodyRadius", 0.84))
        return [-offset, 0, offset].map { along in
            Collider.circle(
                x: centre.x + fwd.x * along,
                z: centre.z + fwd.y * along,
                radius: Float(VelvetPackStore.number("collision.carBodyRadius", 0.84)))
        }
    }

    /// Colliders other movers must respect: showroom
    /// cars always, owned car when it is parked. While
    /// driving, the driver is inside it, so callers
    /// pass includeOwned false for the player.
    func colliders(includeOwned: Bool = true) -> [Collider] {
        var result: [Collider] = []
        for kind in PlayerCarKind.allCases {
            result += bodyColliders(
                centre: kind.displayPosition,
                heading: 0, kind: kind)
        }
        // Sign posts are solid: showroom boards on the
        // south curb strip, Velvet Auto board at the bay.
        for kind in PlayerCarKind.allCases {
            for side in [-0.7, 0.7] as [Float] {
                result.append(.circle(
                    x: kind.displayPosition.x + side,
                    z: 17.6, radius: 0.12))
            }
        }
        for side in [-2.6, 2.6] as [Float] {
            result.append(.circle(
                x: Self.deliveryBay.x + side,
                z: 17.6, radius: 0.14))
        }
        if includeOwned, let kind = activeKind {
            result += bodyColliders(
                centre: position, heading: state.heading,
                kind: kind)
        }
        return result
    }

    // MARK: - Driving

    /// One driving step. Throttle and brake are 0 to 1,
    /// steer is -1 left to 1 right. Brake at a standstill
    /// becomes reverse, like an automatic. Returns true
    /// on the frame the car hits something, so the
    /// caller can thud and shake the camera a touch.
    @discardableResult
    func updateDriving(dt: Float, throttle: Float,
                       brake: Float, steer: Float,
                       layout: VenueLayout.Layout,
                       people: [SIMD2<Float>],
                       trafficColliders: [Collider]) -> Bool {
        guard let kind = activeKind else { return false }
        guard dt.isFinite, dt > 0,
              throttle.isFinite, brake.isFinite, steer.isFinite
        else { return false }

        // Steering eases toward the input and the lock
        // shrinks with speed, so full lock at speed
        // does not spin the car.
        let speedFactor = min(abs(speed) / max(Float(VelvetPackStore.number("car.steeringSpeedReference", 10)), 0.1), 1)
        let maxLock: Float = kind.maxSteeringLock - Float(VelvetPackStore.number("car.steeringLockSpeedDrop", 0.34)) * speedFactor
        let targetAngle = max(-1, min(1, steer)) * maxLock
        steeringAngle += (targetAngle - steeringAngle)
            * min(1, dt * Float(VelvetPackStore.number("car.steeringEaseRate", 7)))

        // Longitudinal: throttle, brake, reverse, drag.
        if throttle > 0.01 {
            let headroom = max(0, 1 - speed / kind.topSpeed)
            speed += kind.acceleration * throttle
                * (Float(VelvetPackStore.number("car.throttleCurveBase", 0.35)) + Float(VelvetPackStore.number("car.throttleCurveHeadroom", 0.65)) * headroom) * dt
        }
        if brake > 0.01 {
            if speed > 0.25 {
                speed -= kind.brakeForce * brake * dt
            } else {
                // Standstill brake is reverse gear.
                speed -= Float(VelvetPackStore.number("car.reverseAcceleration", 3.2)) * brake * dt
            }
        }
        if throttle <= 0.01 && brake <= 0.01 {
            // Engine braking and rolling drag.
            let drag: Float = Float(VelvetPackStore.number("car.dragBase", 1.4)) + abs(speed) * Float(VelvetPackStore.number("car.dragPerSpeed", 0.06))
            if speed > 0 {
                speed = max(0, speed - drag * dt)
            } else if speed < 0 {
                speed = min(0, speed + drag * dt)
            }
        }
        speed = max(-Float(VelvetPackStore.number("car.maxReverseSpeed", 6)), min(kind.topSpeed, speed))

        var collided = false
        if abs(speed) > 0.01 {
            // Bicycle model heading, then substepped
            // translation so a fast frame cannot tunnel
            // through a parked car or a person.
            let turnRate = speed / kind.wheelbase
                * tan(steeringAngle)
            let distance = abs(speed) * dt
            let steps = max(1, Int(ceil(distance / max(Float(VelvetPackStore.number("car.drivingSubstep", 0.08)), 0.001))))
            let stepDt = dt / Float(steps)
            for _ in 0..<steps {
                let newHeading = state.heading
                    + turnRate * stepDt
                let fwd = SIMD2<Float>(cos(newHeading),
                                       sin(newHeading))
                let delta = fwd * (speed * stepDt)
                let candidate = SIMD2<Float>(
                    state.x + delta.x, state.z + delta.y)
                if isClear(candidate, heading: newHeading,
                           kind: kind, layout: layout,
                           people: people,
                           trafficColliders: trafficColliders) {
                    state.x = candidate.x
                    state.z = candidate.y
                    state.heading = newHeading
                } else if isClear(
                    SIMD2<Float>(state.x + delta.x, state.z),
                    heading: state.heading, kind: kind,
                    layout: layout, people: people,
                    trafficColliders: trafficColliders) {
                    // Slide along the obstacle.
                    state.x += delta.x
                    speed *= Float(VelvetPackStore.number("car.collisionSpeedKeep", 0.55))
                    collided = true
                } else if isClear(
                    SIMD2<Float>(state.x, state.z + delta.y),
                    heading: state.heading, kind: kind,
                    layout: layout, people: people,
                    trafficColliders: trafficColliders) {
                    state.z += delta.y
                    speed *= Float(VelvetPackStore.number("car.collisionSpeedKeep", 0.55))
                    collided = true
                } else {
                    speed = 0
                    collided = true
                    break
                }
            }
        }

        let radius = max(kind.wheelRadius, 0.05)
        wheelSpin -= speed / radius * dt
        if !wheelSpin.isFinite { wheelSpin = 0 }
        if !speed.isFinite { speed = 0 }
        if !state.x.isFinite { state.x = 0 }
        if !state.z.isFinite { state.z = 0 }
        if !state.heading.isFinite { state.heading = 0 }
        syncWheels()
        setBrakeLights(brake > 0.01 || speed < -0.1)
        placeOwnedCar()
        return collided
    }

    /// True when the three body circles at a candidate
    /// centre overlap nothing: walk areas (buildings
    /// and street edges), static colliders (parked
    /// cars, furniture), showroom cars, people and
    /// moving traffic.
    private func isClear(_ centre: SIMD2<Float>,
                         heading: Float,
                         kind: PlayerCarKind,
                         layout: VenueLayout.Layout,
                         people: [SIMD2<Float>],
                         trafficColliders: [Collider]) -> Bool {
        let fwd = SIMD2<Float>(cos(heading), sin(heading))
        let offset = kind.length / 2 - Float(VelvetPackStore.number("collision.carBodyRadius", 0.84))
        // Placed trees, lamps, benches and buildings
        // block the car too, not just walkers.
        let statics = layout.colliders
            + colliders(includeOwned: false)
            + trafficColliders
            + CityColliderRegistry.near(
                SIMD3<Float>(centre.x, 0, centre.y))
        for along in [-offset, 0, offset] {
            let point = centre + fwd * along
            if Collision.isBlocked(
                point, radius: Float(VelvetPackStore.number("collision.carBodyRadius", 0.84)), areas: layout.areas,
                colliders: statics, people: people) {
                return false
            }
        }
        return true
    }

    /// Front wheels steer, all wheels roll. Steering
    /// yaw goes on the outside of the wheel pivot,
    /// spin on the inside, same axle contract traffic
    /// uses.
    private func syncWheels() {
        let rollAngle = wheelSpin
            * VelvetPackStore.config.car.wheelRollSign
        for wheel in wheels {
            wheel.apply(rollAngle: rollAngle,
                        steerAngle: -steeringAngle)
        }
    }

    private func setBrakeLights(_ on: Bool) {
        for brake in brakeLights {
            brake.model?.materials = [UnlitMaterial(color: on
                ? UIColor(red: 1.0, green: 0.08,
                          blue: 0.05, alpha: 1)
                : UIColor(red: 0.55, green: 0.03,
                          blue: 0.03, alpha: 1))]
        }
    }

    /// Headlight toggle. On means the spotlight and
    /// bright lamp discs, day or night, driver choice.
    func applyHeadlights() {
        headlight?.components.set(SpotLightComponent(
            color: UIColor(red: 1.0, green: 0.93,
                           blue: 0.78, alpha: 1),
            intensity: headlightsOn ? Float(VelvetPackStore.number("car.headlightIntensity", 9000)) : 0,
            innerAngleInDegrees: Float(VelvetPackStore.number("car.headlightInnerAngle", 24)),
            outerAngleInDegrees: Float(VelvetPackStore.number("car.headlightOuterAngle", 42)),
            attenuationRadius: Float(VelvetPackStore.number("car.headlightRadius", 22))))
        for disc in headlightDiscs {
            disc.model?.materials = [UnlitMaterial(color:
                headlightsOn
                ? UIColor(red: 1.0, green: 0.95,
                          blue: 0.80, alpha: 1)
                : UIColor(red: 0.45, green: 0.45,
                          blue: 0.40, alpha: 1))]
        }
    }

    /// Driver seat world position, for showing the
    /// player seated in the cabin while driving.
    var driverSeatPosition: SIMD3<Float> {
        position - forward * 0.2 - right * 0.42
            + SIMD3<Float>(0, 0.12, 0)
    }

    /// Player yaw facing the way the car faces.
    var driverYaw: Float {
        atan2(forward.x, forward.z)
    }

    /// Door-side exit spot, driver side first.
    var exitCandidates: [SIMD3<Float>] {
        [
            position - right * Float(VelvetPackStore.number("car.exitDistance", 1.7)),
            position + right * Float(VelvetPackStore.number("car.exitDistance", 1.7)),
            position - forward * (activeKind?.length ?? 5) / 2
                - right * 1.2,
            position + forward * (activeKind?.length ?? 5) / 2
                - right * 1.2
        ]
    }

    /// Procedural stand-in with the nose +x contract
    /// and named wheel pivots, only if a traffic USDZ
    /// is missing from the bundle.
    private static func makeFallbackCar(
        kind: PlayerCarKind) -> Entity {
        let root = Entity()
        let body = ModelEntity(
            mesh: .generateBox(
                size: SIMD3<Float>(kind.length - 0.25, 0.62,
                                   kind.width * 0.92),
                cornerRadius: 0.12),
            materials: [SimpleMaterial(
                color: kind.accentColor, roughness: 0.25,
                isMetallic: true)])
        body.position = SIMD3<Float>(0, 0.55, 0)
        root.addChild(body)
        let cabin = ModelEntity(
            mesh: .generateBox(
                size: SIMD3<Float>(2.3, 0.55, 1.62),
                cornerRadius: 0.14),
            materials: [SimpleMaterial(
                color: UIColor(red: 0.05, green: 0.10,
                               blue: 0.16, alpha: 1),
                roughness: 0.1, isMetallic: true)])
        cabin.position = SIMD3<Float>(-0.15, 1.1, 0)
        root.addChild(cabin)
        let names = ["TrafficWheelFL", "TrafficWheelFR",
                     "TrafficWheelRL", "TrafficWheelRR"]
        let axle = kind.wheelbase / 2
        let side = kind.width / 2 - 0.10
        let spots = [SIMD3<Float>(axle, kind.wheelRadius, -side),
                     SIMD3<Float>(axle, kind.wheelRadius, side),
                     SIMD3<Float>(-axle, kind.wheelRadius, -side),
                     SIMD3<Float>(-axle, kind.wheelRadius, side)]
        for (name, spot) in zip(names, spots) {
            let wheel = ModelEntity(
                mesh: .generateCylinder(
                    height: 0.26, radius: kind.wheelRadius),
                materials: [SimpleMaterial(
                    color: UIColor(red: 0.03, green: 0.03,
                                   blue: 0.03, alpha: 1),
                    roughness: 0.9, isMetallic: false)])
            wheel.name = name
            wheel.position = spot
            wheel.orientation = simd_quatf(
                angle: .pi / 2, axis: SIMD3<Float>(1, 0, 0))
            root.addChild(wheel)
        }
        return root
    }
}

// MARK: - Dealership sheet

/// Velvet Auto sheet: the ten cars, prices, wallet,
/// buy, bring-to-bay for owned cars. Opened from the
/// Cars top button or by walking up to a showroom car.
struct CarDealershipView: View {
    @ObservedObject var viewModel: GameViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var message = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Showroom bays are on the south curb. "
                         + "Bought cars are delivered to the "
                         + "Velvet Auto bay at the east end.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Wallet: \(viewModel.coins) coins")
                        .font(.headline)
                    ForEach(PlayerCarKind.allCases) { kind in
                        carCard(kind)
                    }
                    if !message.isEmpty {
                        Text(message)
                            .font(.subheadline.weight(.semibold))
                    }
                    Text("Earn coins at club jobs: DJ set, "
                         + "bartender shift and bottle service.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(20)
            }
            .navigationTitle("Velvet Auto")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func carCard(_ kind: PlayerCarKind) -> some View {
        let owned = viewModel.ownsCar(kind)
        let active = viewModel.activeCarKind == kind
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Circle()
                    .fill(Color(uiColor: kind.accentColor))
                    .frame(width: 18, height: 18)
                Text(kind.title)
                    .font(.title3.weight(.bold))
                Spacer()
                Text(owned ? "Owned" : "\(kind.price) coins")
                    .font(.headline)
            }
            Text(kind.detail)
                .foregroundStyle(.secondary)
            Text("Top speed \(Int(kind.topSpeed * 3.6)) km/h")
                .font(.caption)
                .foregroundStyle(.secondary)
            if active {
                Text("This is your car on the street, "
                     + "gold ring under it.")
                    .font(.subheadline.weight(.semibold))
                Button("Bring it to the Velvet Auto bay") {
                    message = viewModel.deliverCar(kind)
                }
                .buttonStyle(.bordered)
            } else if owned {
                Button("Drive this one, deliver to bay") {
                    message = viewModel.deliverCar(kind)
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button("Buy for \(kind.price) coins") {
                    message = viewModel.buyCar(kind)
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.coins < kind.price)
                if viewModel.coins < kind.price {
                    Text("Need \(kind.price - viewModel.coins) "
                         + "more coins.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}
