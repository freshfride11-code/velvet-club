//
//  GameViewModel.swift
//  Velvet Club
//
//  Owns the scene entities and the per-frame update loop.
//  Movement, camera orbit, NPC wander and dance, animated
//  dance floor tiles and moving heads, nearest NPC tracking
//  and local chat state all live here. Chat runs the Phase 4 local NPC engine.
//  Phase 2 venues: VenueLayout holds bounds, obstacles, seats,
//  doors, spawn and NPC placements per venue. Switching loads
//  that venue USDZ once and caches it, hides club crowd, tiles,
//  moving heads, signs, props and club cast outside the club, and
//  falls back to a procedural room if the venue file is missing.
//  Backend model later, local engine stays as fallback.
//
//  Placement and animation rules, learned from Allen's phone
//  video of build velvet-adhoc-202612231918:
//  - Club, cast, bounds and camera share ClubLayout. The old
//    16 metre room coordinates put the cast outside the club
//    mesh that rendered, so the room looked empty and the
//    characters stood in black void.
//  - Every character loads its own entity instance per clip
//    and plays the animation inside that instance. Clips
//    extracted from one file and played on a clone from
//    another file left everyone in rest pose, sliding.
//  - Camera is clamped inside the 40 by 30 shell and above
//    the floor, so it cannot go under the club or through
//    walls into the void.
//

import Combine
import Darwin
import Foundation
import RealityKit
import simd
import UIKit

/// Player character choice in the creator toggle. Raw values
/// are the asset file stems: player-female-idle.usdz and so on.
/// The choice persists in UserDefaults.
enum PlayerGender: String, Codable {
    case female
    case male
}

/// One character on screen: a root the game moves, one holder
/// per clip state, only the active holder visible. Playing a
/// state shows its holder and starts the animation that
/// shipped inside that holder's own entity.
private final class CharacterRig {
    let root = Entity()
    private var holders: [AssetLoader.ClipState: Entity] = [:]
    private var clipEntities: [AssetLoader.ClipState: Entity] = [:]
    private(set) var state: AssetLoader.ClipState?
    private(set) var hasClipForState = false
    private(set) var anyClipFound = false
    private var capsule: Entity?

    /// Installs loaded clip entities. Returns false when no
    /// file loaded, so the caller keeps the capsule.
    func install(_ visual: AssetLoader.CharacterVisual,
                 heightScale: Float) -> Bool {
        guard visual.hasAny else { return false }
        for child in Array(root.children)
        where child.name != "clubSign" && child !== capsule {
            child.removeFromParent()
        }
        capsule?.isEnabled = false
        holders = [:]
        clipEntities = [:]
        let pairs: [(AssetLoader.ClipState, Entity?)] = [
            (.idle, visual.idle), (.dance, visual.dance),
            (.walk, visual.walk), (.sit, visual.sit),
            (.signWalk, visual.signWalk)
        ]
        for (clipState, entity) in pairs {
            guard let entity else { continue }
            let holder = AssetLoader.makeCharacterHolder(
                from: entity, heightScale: heightScale)
            holder.isEnabled = false
            RenderPolish.polishLoadedAsset(holder, venue: nil)
            root.addChild(holder)
            holders[clipState] = holder
            clipEntities[clipState] = entity
            if AssetLoader.animations(in: entity) != nil {
                anyClipFound = true
            }
        }
        state = nil
        return true
    }

    func installCapsule(_ capsule: Entity) {
        capsule.name = "capsuleVisual"
        self.capsule = capsule
        root.addChild(capsule)
    }

    /// Installs one streamed clip without touching clips
    /// already resident. Playable-first loading installs
    /// idle, then walk and dance land behind gameplay.
    func installClip(_ clipState: AssetLoader.ClipState,
                     entity: Entity, heightScale: Float) {
        holders[clipState]?.removeFromParent()
        let holder = AssetLoader.makeCharacterHolder(
            from: entity, heightScale: heightScale)
        holder.isEnabled = false
        RenderPolish.polishLoadedAsset(holder, venue: nil)
        root.addChild(holder)
        holders[clipState] = holder
        clipEntities[clipState] = entity
        capsule?.isEnabled = false
        if AssetLoader.animations(in: entity) != nil {
            anyClipFound = true
        }
        // Re-show current state so a late dance or walk
        // clip replaces the idle fallback at once.
        if let current = state {
            state = nil
            show(current)
        }
    }

    func hasClip(_ clipState: AssetLoader.ClipState) -> Bool {
        holders[clipState] != nil
    }

    /// Frees one on-demand clip (dance, sit) after use.
    /// Idle and walk stay resident, the Fortnite rule:
    /// only the LOD and clips in use live in memory.
    func unloadClip(_ clipState: AssetLoader.ClipState) {
        guard clipState != .idle, clipState != .walk,
              let holder = holders[clipState] else { return }
        if state == clipState {
            state = nil
            show(.idle)
        }
        holder.removeFromParent()
        holders[clipState] = nil
        clipEntities[clipState] = nil
    }

    /// Frees every USDZ clip and restores the capsule.
    /// Venue cast unloads on exit and streams back on
    /// entry, so only the current venue cast is resident.
    func unloadClips() {
        for holder in holders.values {
            holder.removeFromParent()
        }
        holders = [:]
        clipEntities = [:]
        state = nil
        anyClipFound = false
        hasClipForState = false
        capsule?.isEnabled = true
    }

    /// Shows one clip state and starts its own animation.
    /// Repeated calls with the same state do nothing, so clips
    /// are not restarted every frame.
    func show(_ newState: AssetLoader.ClipState) {
        guard newState != state else { return }
        state = newState
        // Fall back across states when a file is missing: walk
        // shows idle, dance shows idle, never a blank character.
        let order: [AssetLoader.ClipState]
        switch newState {
        case .walk: order = [.walk, .idle, .dance]
        case .dance: order = [.dance, .idle, .walk]
        case .idle: order = [.idle, .dance, .walk]
        case .sit: order = [.sit, .idle, .dance]
        case .signWalk: order = [.signWalk, .walk, .idle]
        }
        var shown: AssetLoader.ClipState?
        for candidate in order where holders[candidate] != nil {
            shown = candidate
            break
        }
        for (clipState, holder) in holders {
            holder.isEnabled = clipState == shown
        }
        hasClipForState = false
        if let shown, let entity = clipEntities[shown] {
            hasClipForState = AssetLoader.playOwnAnimation(in: entity)
        }
    }
}

final class GameViewModel: NSObject, ObservableObject {

    // HUD state
    @Published var nearestNPCName: String = ""
    @Published var nearestStage: String = "Stranger"
    @Published var framesPerSecond: Int = 0
    @Published var showChat: Bool = false
    @Published var emoteVisible: Bool = false
    @Published var isLoadingAssets: Bool = true
    /// Real milestone progress for the loading screen,
    /// 0 to 1. Stages land as files finish, never faked.
    @Published var loadingProgress: Double = 0.02
    @Published var loadingStage: String = "Opening Velvet City"
    /// Last stage reached before a crash, read at launch
    /// from the breadcrumb the previous run persisted.
    /// Empty when the previous run finished loading.
    @Published var previousCrashStage: String = ""
    @Published var isSeated: Bool = false
    @Published var nearbySeatLabel: String = ""
    @Published var assetStatus: String = "Loading club assets"
    @Published var playerGender: PlayerGender = .female

    // Phase 2 venue state for the HUD, door prompt and
    // venue menu. venueLoadingText is empty when idle.
    @Published var currentVenue: Venue = .club
    @Published var nearbyDoorLabel: String = ""
    @Published var venueLoadingText: String = ""

    var venueDisplayName: String { currentVenue.displayName }
    var currentLayout: VenueLayout.Layout {
        VenueLayout.layout(for: currentVenue)
    }

    // Phase 3 creator and economy state. Loaded from
    // PlayerStore in init, saved on every change.
    @Published var appearance: PlayerAppearance = PlayerAppearance()
    @Published var coins: Int = PlayerStore.startingCoins
    @Published var transactions: [WalletTransaction] = []
    @Published var ownedItemIDs: Set<String> = ShopCatalog.starterOwnedIDs
    @Published var equippedRingID: String?
    @Published var jobProgress: [String: JobProgress] = [:]
    @Published var nearbyJob: JobKind?
    @Published var previewMode: Bool = false
    @Published var bottleRouteActive: Bool = false
    @Published var bottleCheckpointIndex: Int = 0
    @Published var bottleCheckpointLabel: String = ""
    @Published var bottleCheckpointDistance: Int = 0
    @Published var jobBanner: String = ""

    // Car ownership and driving state for the HUD.
    @Published var isDriving: Bool = false
    @Published var drivingSpeedKmh: Int = 0
    @Published var drivingGear: String = "P"
    @Published var headlightsOn: Bool = false
    @Published var nearbyCarLabel: String = ""
    @Published var nearbyShowroomKind: PlayerCarKind?
    @Published var ownedCarName: String = ""

    // Chat state
    @Published var chatNPC: NPC = NPCData.all[0]
    @Published var chatMessages: [ChatMessage] = []
    @Published var chatScore: Int = 0
    @Published var chatStage: RelationshipStage = .stranger
    @Published var chatMemoryHint: String?
    @Published var chatNextGate: String = ""
    @Published var chatProgress: Double = 0
    @Published var chatNotice: String?
    @Published var isTyping: Bool = false

    // Input, set by the SwiftUI controls
    var stickVector: SIMD2<Float> = .zero
    // Driving pedals, set by hold buttons in ContentView.
    var driveThrottle: Float = 0
    var driveBrake: Float = 0
    var driveSteerButtons: Float = 0

    // Scene entities
    private var sceneRoot: Entity?
    private var camera: Entity?
    private var playerMarker: Entity?
    private let playerRig = CharacterRig()
    private var playerVisuals: [PlayerGender: AssetLoader.CharacterVisual] = [:]
    private var playerInstalledGender: PlayerGender?

    // NPC brains: position, heading, wander target, timers
    private struct NPCBrain {
        var rig = CharacterRig()
        var position: SIMD3<Float>
        var yaw: Float
        var target: SIMD3<Float>?
        var pauseUntil: Float = 0
        var nextDecisionAt: Float = 0
        var walking = false
        var routeIndex = 0
        var path: [SIMD3<Float>] = []
        var pathIndex = 0
        var stuckSince: Float = -1
        var lastProgressPosition = SIMD3<Float>(0, 0, 0)
    }
    private var npcBrains: [String: NPCBrain] = [:]

    // Phase 2 venue entities. Club room pair, cached venue
    // holders, door markers, venue lights, crowd and props
    // tracked so visibility can switch per venue. Venue NPC
    // brains are separate from club brains and only update
    // in their own venue.
    private var proceduralClub: Entity?
    private var blenderClub: Entity?
    private var clubUSDZLoaded = false
    private var venueHolders: [Venue: Entity] = [:]
    private var doorMarkerGroup: Entity?
    private var venueLights: Entity?
    private var crowdEntities: [Entity] = []
    private var crowdPositions: [SIMD2<Float>] = []
    private var clubPropEntities: [Entity] = []
    private var nearbyDoor: VenueLayout.Door?
    private var isSwitchingVenue = false

    // Batch C city life: day/night sky and lights,
    // moving traffic with dynamic colliders, and city
    // ambience audio. Updated every frame in step.
    private let cityEnvironment = CityEnvironmentController()
    private let traffic = TrafficSystem()
    private let playerCar = PlayerCarSystem()
    private let cityAudio = CityAudio()
    private var daylight: Float = 1

    private struct VenueNPCBrain {
        var placement: VenueLayout.NPCPlacement
        var rig = CharacterRig()
        var position: SIMD3<Float>
        var yaw: Float
        var waypointIndex = 0
        var path: [SIMD3<Float>] = []
        var pathIndex = 0
        var pauseUntil: Float = 0
        var walking = false
    }
    private var venueNPCBrains: [String: VenueNPCBrain] = [:]
    private var venueNPCVenue: [String: Venue] = [:]
    private var loadedVenueNPCIDs: Set<String> = []
    private var loadingVenueNPCIDs: Set<String> = []

    // Animated effects collected by name after scene build
    private var tiles: [ModelEntity] = []
    private var movingHeads: [Entity] = []
    private var goboPools: [Entity] = []
    private var clubLights: [Entity] = []
    // Layered stage lighting entities, see ClubScene
    private var stageUps: [Entity] = []
    private var platformGlows: [Entity] = []
    private var ledHalos: [ModelEntity] = []
    private var reflections: [ModelEntity] = []
    private var strobes: [ModelEntity] = []
    private var blinders: [ModelEntity] = []
    private var mirrorBall: Entity?
    private var clubTileGroups: [Entity] = []
    private var clubBeamGroups: [Entity] = []
    private var crowdCount = 0
    private var crowdAnimationStarted = false
    private var crowdControllers: [(holder: Entity,
        controller: AnimationPlaybackController,
        baseSpeed: Float)] = []
    private var nextCrowdThrottleAt: Float = 0
    private var loadingPlayerGender: PlayerGender?
    private var onDemandLoading: Set<String> = []
    private var npcDanceLastShown: [String: Float] = [:]
    private var crowdImpostorSpecs: [(index: Int, file: String,
        position: SIMD3<Float>, yaw: Float, scale: Float,
        speed: Float)] = []
    private var crowdUpgradeStarted = false
    private var crowdUpgradesStopped = false
    private var streetSystemsLoaded = false
    private var signEntities: [String: Entity] = [:]
    private var fxStep: Int = 0
    private var nextTileChangeAt: Float = 0
    private var nextLightChangeAt: Float = 0

    // Player and camera state
    private var playerPosition = ClubLayout.playerSpawn
    private var playerYaw: Float = .pi
    private var cameraYaw: Float = 0
    private var cameraPitch: Float = 0.42
    private let moveSpeed: Float = 3.4
    private var isPlayerMoving = false
    private var seatedSeat: VenueLayout.Seat?
    private var standPosition = ClubLayout.playerSpawn

    // Animation state
    private var elapsed: Float = 0
    private var danceEndsAt: Float = -1
    private var danceSpin: Float = 0
    private var emoteEndsAt: Float = -1

    // Relationship, memory and chat bookkeeping (local only).
    // Phase 4 engine. Server sync replaces the stores later.
    private var relationshipStates: [String: RelationshipState] =
        RelationshipStateStore.loadAll()
    private var npcMemories: [String: NPCMemory] =
        NPCMemoryStore.loadAll()

    // Phase 3 working state: tint originals, route marker
    // and timers. Originals clear whenever the player model
    // is reinstalled, so stale entity keys never tint the
    // wrong mesh.
    private var tintOriginalMaterials: [ObjectIdentifier: [RealityKit.Material]] = [:]
    private var tintOriginalHairScales: [ObjectIdentifier: SIMD3<Float>] = [:]
    private var checkpointMarker: ModelEntity?
    private var bottleRouteStartedAt: Float = 0
    private var jobBannerEndsAt: Float = -1

    // Frame loop
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    private var frameCounter: Int = 0
    private var nextPromptCheckAt: Float = 0
    private var nextLayerColourAt: Float = 0
    private var lastStrobeOn = false
    private var lastBlinderOn = false
    private var nextCarSaveAt: Float = 0
    private var fpsWindowStart: CFTimeInterval = 0

    override init() {
        super.init()
        appearance = PlayerStore.loadAppearance()
        playerGender = appearance.gender
        let wallet = PlayerStore.loadWallet()
        coins = wallet.coins
        transactions = wallet.transactions
        ownedItemIDs = PlayerStore.loadOwnedItemIDs()
        equippedRingID = PlayerStore.loadEquippedRingID()
        jobProgress = PlayerStore.loadJobProgress()
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "vc.loading.incomplete"),
           let stage = defaults.string(
               forKey: "vc.loading.stage") {
            let mb = defaults.double(forKey: "vc.loading.mb")
            previousCrashStage =
                "Last run stopped at: \(stage) (\(Int(mb)) MB)"
        }
        defaults.set(true, forKey: "vc.loading.incomplete")
        // Memory pressure: shed optional residency before
        // iOS jetsams the app. On-demand clips unload and
        // crowd upgrades stop; core scene stays.
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.crowdUpgradesStopped = true
            self.crowdImpostorSpecs = []
            self.playerRig.unloadClip(.dance)
            self.playerRig.unloadClip(.sit)
            for npc in NPCData.all
            where !npc.dancesOnFloor && !npc.carriesSign {
                self.npcBrains[npc.id]?.rig.unloadClip(.dance)
            }
            self.assetStatus = "Memory trimmed to stay alive"
        }
        startLoop()
    }

    deinit {
        displayLink?.invalidate()
    }

    // MARK: - Scene assembly

    /// Builds the procedural club synchronously at ClubLayout
    /// size, so frame one already shows the big room, animated
    /// tiles, beams and capsule avatars standing on the dance
    /// floor. USDZ assets then swap in per file.
    func buildScene() -> Entity {
        if let sceneRoot { return sceneRoot }
        let root = ClubScene.build()
        sceneRoot = root
        proceduralClub = root.findEntity(named: "proceduralClub")
        collectEffects(in: root)

        // Venue lights and club door markers. Both toggle
        // per venue in applyVenueVisibility.
        let lights = VenueScene.makeVenueLights()
        root.addChild(lights)
        venueLights = lights
        let markers = VenueScene.makeDoorMarkers(
            layout: VenueLayout.layout(for: .club))
        root.addChild(markers)
        doorMarkerGroup = markers

        playerRig.installCapsule(AvatarFactory.makeAvatar(
            bodyColor: UIColor(red: 0.95, green: 0.75, blue: 0.20, alpha: 1),
            skinColor: UIColor(red: 0.55, green: 0.36, blue: 0.24, alpha: 1),
            hairColor: UIColor(red: 0.06, green: 0.05, blue: 0.05, alpha: 1)))
        playerRig.root.position = playerPosition
        playerRig.root.orientation = simd_quatf(
            angle: playerYaw, axis: SIMD3<Float>(0, 1, 0))
        root.addChild(playerRig.root)

        let marker = AvatarFactory.makePlayerMarker(
            color: UIColor(red: 1.0, green: 0.80, blue: 0.25, alpha: 1))
        marker.position = SIMD3<Float>(playerPosition.x, 0.06, playerPosition.z)
        root.addChild(marker)
        playerMarker = marker

        // Saved look on the capsule right away. The USDZ
        // player gets the same tint when it swaps in.
        applyAppearanceTint()

        // Bottle service checkpoint ring, hidden until a
        // route starts. Gold disc, pulses in the frame loop.
        let checkpoint = ModelEntity(
            mesh: .generateSphere(radius: 0.85),
            materials: [UnlitMaterial(
                color: UIColor(red: 1.0, green: 0.80, blue: 0.25, alpha: 1))])
        checkpoint.name = "bottleCheckpoint"
        checkpoint.scale = SIMD3<Float>(1, 0.05, 1)
        checkpoint.isEnabled = false
        root.addChild(checkpoint)
        checkpointMarker = checkpoint

        for (index, npc) in NPCData.all.enumerated() {
            var brain = NPCBrain(position: npc.homePosition, yaw: npc.facingYaw)
            brain.rig.installCapsule(AvatarFactory.makeAvatar(
                bodyColor: npc.bodyColor, skinColor: npc.skinColor,
                hairColor: npc.hairColor))
            if npc.carriesSign {
                brain.rig.root.addChild(makeClubSign(index: index))
            }
            brain.rig.root.position = npc.homePosition
            brain.rig.root.orientation = simd_quatf(
                angle: npc.facingYaw, axis: SIMD3<Float>(0, 1, 0))
            brain.nextDecisionAt = Float(index) * 2.5
            if npc.carriesSign {
                brain.routeIndex = npc.id == "sofia" ? 0 : 3
            }
            root.addChild(brain.rig.root)
            npcBrains[npc.id] = brain
        }

        // Venue cast: capsule rigs now, USDZ idle and walk
        // clips load on first entry to each venue so launch
        // does not parse ten extra characters. Hidden until
        // their venue is current.
        for venue in Venue.allCases where venue != .club {
            let layout = VenueLayout.layout(for: venue)
            for placement in layout.npcPlacements {
                let npc = placement.npc
                var brain = VenueNPCBrain(
                    placement: placement,
                    position: npc.homePosition,
                    yaw: npc.facingYaw)
                brain.rig.installCapsule(AvatarFactory.makeAvatar(
                    bodyColor: npc.bodyColor, skinColor: npc.skinColor,
                    hairColor: npc.hairColor))
                brain.rig.root.name = "venueNPC_\(npc.id)"
                brain.rig.root.position = npc.homePosition
                brain.rig.root.orientation = simd_quatf(
                    angle: npc.facingYaw, axis: SIMD3<Float>(0, 1, 0))
                brain.rig.root.isEnabled = false
                root.addChild(brain.rig.root)
                venueNPCBrains[npc.id] = brain
                venueNPCVenue[npc.id] = venue
            }
        }

        // Sky, traffic and ambience roots. Environment
        // shows only outdoors, traffic only on the street.
        root.addChild(cityEnvironment.root)
        root.addChild(traffic.root)
        root.addChild(playerCar.root)
        ownedCarName = playerCar.activeKind?.title ?? ""
        // Traffic and showroom cars stream in only when
        // the player enters the street. Loading 38 car
        // meshes beside the club cast crashed launch.

        let cameraEntity = Entity()
        var cameraComponent = PerspectiveCameraComponent()
        // Horizontal FOV keeps a cinematic ~75 degree frame on
        // 19.5:9 landscape phones. A 62 degree vertical lens
        // became a wide fish-eye once the long axis was width.
        cameraComponent.fieldOfViewOrientation = .horizontal
        cameraComponent.fieldOfViewInDegrees = 75
        cameraComponent.near = 0.1
        cameraComponent.far = 450
        cameraEntity.components.set(cameraComponent)
        root.addChild(cameraEntity)
        camera = cameraEntity

        applyVenueVisibility()
        updateCamera()
        updateNearestNPC()
        loadBlenderAssets()
        return root
    }

    /// Glowing bottle-service sign held overhead with
    /// two hands. Origin midway between the grips at
    /// grip height, two poles up to the board. This is
    /// the fallback until the sign-board USDZ loads,
    /// and the player sign on the bottle route.
    // Measured from the two-hand bake: grips at
    // x +-0.30, height 1.92, 0.02 in front of root.
    static let signGripOffset = SIMD3<Float>(0, 1.92, 0.02)

    private func makeClubSign(index: Int) -> Entity {
        let sign = Entity()
        sign.name = "clubSign"
        let poleMaterial = SimpleMaterial(
            color: UIColor(white: 0.75, alpha: 1),
            roughness: 0.4, isMetallic: true)
        for side: Float in [-0.30, 0.30] {
            let pole = ModelEntity(
                mesh: .generateBox(
                    size: SIMD3<Float>(0.035, 0.75, 0.035)),
                materials: [poleMaterial])
            pole.position = SIMD3<Float>(side, 0.32, 0)
            sign.addChild(pole)
        }
        let board = ModelEntity(
            mesh: .generateBox(
                size: SIMD3<Float>(1.05, 0.38, 0.05)),
            materials: [UnlitMaterial(
                color: ClubScene.fxPalette[
                    index % ClubScene.fxPalette.count])])
        board.position = SIMD3<Float>(0, 0.74, 0)
        sign.addChild(board)
        let stripe = ModelEntity(
            mesh: .generateBox(
                size: SIMD3<Float>(0.9, 0.12, 0.06)),
            materials: [UnlitMaterial(color: .white)])
        stripe.position = SIMD3<Float>(0, 0.74, 0)
        sign.addChild(stripe)
        sign.position = Self.signGripOffset
        return sign
    }

    private func collectEffects(in root: Entity) {
        tiles = []
        movingHeads = []
        goboPools = []
        clubLights = []
        stageUps = []
        platformGlows = []
        ledHalos = []
        reflections = []
        strobes = []
        blinders = []
        func walk(_ entity: Entity) {
            if entity.name.hasPrefix("tile_"),
               let tile = entity as? ModelEntity {
                tiles.append(tile)
            } else if entity.name.hasPrefix("movingHead_") {
                movingHeads.append(entity)
            } else if entity.name.hasPrefix("gobo_") {
                goboPools.append(entity)
            } else if entity.name.hasPrefix("clubLight_") {
                clubLights.append(entity)
            } else if entity.name.hasPrefix("stageUp_") {
                stageUps.append(entity)
            } else if entity.name.hasPrefix("platformGlow_") {
                platformGlows.append(entity)
            } else if entity.name.hasPrefix("ledHalo_"),
                      let model = entity as? ModelEntity {
                ledHalos.append(model)
            } else if entity.name.hasPrefix("reflection_"),
                      let model = entity as? ModelEntity {
                reflections.append(model)
            } else if entity.name.hasPrefix("strobe_"),
                      let model = entity as? ModelEntity {
                strobes.append(model)
            } else if entity.name.hasPrefix("blinder_"),
                      let model = entity as? ModelEntity {
                blinders.append(model)
            } else if entity.name == "mirrorBall" {
                mirrorBall = entity
            }
            for child in entity.children { walk(child) }
        }
        walk(root)
        tiles.sort { $0.name < $1.name }
        movingHeads.sort { $0.name < $1.name }
        goboPools.sort { $0.name < $1.name }
        clubLights.sort { $0.name < $1.name }
        stageUps.sort { $0.name < $1.name }
        platformGlows.sort { $0.name < $1.name }
        ledHalos.sort { $0.name < $1.name }
        reflections.sort { $0.name < $1.name }
        strobes.sort { $0.name < $1.name }
        blinders.sort { $0.name < $1.name }
    }

    /// Colour scaled toward black for emissive layer
    /// materials, stands in for alpha and bloom falloff.
    private func dimmedColour(_ color: UIColor,
                              by factor: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0
        var b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return UIColor(red: r * factor, green: g * factor,
                       blue: b * factor, alpha: 1)
    }

    /// Slow coordinated colour for the back layers: green,
    /// magenta, cyan crossfade over 24 seconds so LED halo,
    /// uplights and reflections agree instead of rainbow
    /// cycling independently.
    private func layerColour(offset: Float) -> UIColor {
        let palette: [(CGFloat, CGFloat, CGFloat)] = [
            (0.02, 0.95, 0.28), (0.95, 0.05, 0.42),
            (0.0, 0.72, 0.95)
        ]
        let cycle = (elapsed / 8 + offset)
            .truncatingRemainder(dividingBy: 3)
        let index = Int(cycle) % 3
        let next = (index + 1) % 3
        let blend = CGFloat(cycle - Float(Int(cycle)))
        let a = palette[index], b = palette[next]
        return UIColor(
            red: a.0 + (b.0 - a.0) * blend,
            green: a.1 + (b.1 - a.1) * blend,
            blue: a.2 + (b.2 - a.2) * blend, alpha: 1)
    }

    /// Resident memory of this process in MB, from Mach
    /// task info. The loading screen and optional streams
    /// check this watermark before adding residency:
    /// crowd upgrades and HDRI defer under pressure,
    /// exactly like a streaming pool budget.
    func residentMemoryMB() -> Double {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<mach_task_basic_info>.size
                / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(
                to: integer_t.self, capacity: Int(count)) { rebound in
                task_info(mach_task_self_,
                          task_flavor_t(MACH_TASK_BASIC_INFO),
                          rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        return Double(info.resident_size) / 1_000_000
    }

    /// Crash breadcrumb: persisted before the next load
    /// starts, so a death names its exact stage, person
    /// and file next launch.
    private func persistBreadcrumb(_ stage: String,
                                   progress: Double) {
        let defaults = UserDefaults.standard
        defaults.set(stage, forKey: "vc.loading.stage")
        defaults.set(progress, forKey: "vc.loading.progress")
        defaults.set(residentMemoryMB(),
                     forKey: "vc.loading.mb")
    }

    private func setLoading(_ progress: Double, _ stage: String) {
        loadingProgress = progress
        loadingStage = stage
        assetStatus = stage
        persistBreadcrumb(stage, progress: progress)
    }

    /// On-demand player clip: dance and sit load when
    /// first used and unload after, never resident at
    /// launch. Idle fallback covers the short load.
    private func ensurePlayerClip(_ clipState: AssetLoader.ClipState) {
        guard !playerRig.hasClip(clipState) else { return }
        let stem: String
        switch clipState {
        case .dance: stem = "dance"
        case .sit: stem = "sit"
        default: return
        }
        let key = "player-\(stem)"
        guard !onDemandLoading.contains(key) else { return }
        onDemandLoading.insert(key)
        let gender = playerGender
        Task { @MainActor in
            if let entity = await AssetLoader.load(
                named: "player-\(gender.rawValue)-\(stem)"),
               playerGender == gender {
                playerRig.installClip(clipState, entity: entity,
                                      heightScale: 1.0)
                applyAppearanceTint()
                if clipState == .dance, elapsed < danceEndsAt {
                    playerRig.show(.dance)
                }
                if clipState == .sit, isSeated {
                    playerRig.show(.sit)
                }
            }
            onDemandLoading.remove(key)
        }
    }

    /// On-demand NPC dance clip, unloaded after the
    /// dance ends. Sign carriers keep signWalk resident
    /// instead of walk, it is their working clip.
    private func ensureNPCDance(_ npc: NPC) {
        guard !npc.carriesSign,
              let brain = npcBrains[npc.id],
              !brain.rig.hasClip(.dance) else { return }
        let scales: [Float] = [1.0, 1.0, 0.98, 1.02, 0.94, 1.05]
        let npcIndex = NPCData.all.firstIndex { $0.id == npc.id } ?? 0
        let heightScale = scales[npcIndex % scales.count]
        let key = "npc-\(npc.id)-dance"
        guard !onDemandLoading.contains(key) else { return }
        onDemandLoading.insert(key)
        Task { @MainActor in
            if let entity = await AssetLoader.load(
                named: "npc-\(npc.model.rawValue)-dance"),
               let current = npcBrains[npc.id] {
                current.rig.installClip(.dance, entity: entity,
                                        heightScale: heightScale)
                if elapsed < danceEndsAt || npc.dancesOnFloor {
                    current.rig.show(.dance)
                }
            }
            onDemandLoading.remove(key)
        }
    }

    private func ensureVenueNPCDance(_ npc: NPC) {
        guard !npc.carriesSign,
              let brain = venueNPCBrains[npc.id],
              !brain.rig.hasClip(.dance) else { return }
        let key = "venue-\(npc.id)-dance"
        guard !onDemandLoading.contains(key) else { return }
        onDemandLoading.insert(key)
        let scale = brain.placement.scale
        Task { @MainActor in
            if let entity = await AssetLoader.load(
                named: "npc-\(npc.model.rawValue)-dance"),
               let current = venueNPCBrains[npc.id] {
                current.rig.installClip(.dance, entity: entity,
                                        heightScale: scale)
                if elapsed < danceEndsAt {
                    current.rig.show(.dance)
                }
            }
            onDemandLoading.remove(key)
        }
    }

    /// Loads club and cast USDZ files after the first frame.
    /// Each character loads its own instances; nothing is
    /// cloned or shared between characters. Failures keep the
    /// procedural club and capsules. Never a blank scene.
    private func loadBlenderAssets() {
        Task { @MainActor in
            // One frame so the procedural club is on screen,
            // then assets swap in. The dusk sky is already
            // painted, so this wait never flashes navy.
            try? await Task.sleep(nanoseconds: 16_000_000)
            guard let root = sceneRoot else { return }

            setLoading(0.05, "Building the club")
            var clubNote = "procedural club"
            if let club = await AssetLoader.load(named: AssetLoader.clubName) {
                let loaded = AssetLoader.makeClubHolder(from: club)
                root.addChild(loaded.holder)
                RenderPolish.polishLoadedAsset(loaded.holder, venue: .club)
                blenderClub = loaded.holder
                clubUSDZLoaded = true
                proceduralClub?.isEnabled = false
                for tile in tiles { tile.isEnabled = false }
                mirrorBall?.isEnabled = false
                collectClubGroups(in: loaded.holder)
                clubNote = loaded.boundsNote
            }
            applyVenueVisibility()
            setLoading(0.14, "Club ready")

            // Resident budget, Fortnite style: only clips
            // in use live in memory. Player and cast keep
            // idle plus walk (sign carriers keep signWalk
            // instead of walk). Dance and sit load on
            // demand and unload after use. The loading
            // screen holds input until this core plus the
            // first crowd tier is resident and checked
            // against the memory watermark.
            let heightScales: [Float] = [1.0, 1.0, 0.98, 1.02, 0.94, 1.05]
            func heightScale(for npc: NPC) -> Float {
                let index = NPCData.all.firstIndex { $0.id == npc.id } ?? 0
                return heightScales[index % heightScales.count]
            }
            func streamNPC(_ npc: NPC,
                           _ clipState: AssetLoader.ClipState,
                           _ stem: String) async -> Bool {
                guard let entity = await AssetLoader.load(
                    named: "npc-\(npc.model.rawValue)-\(stem)"),
                      let brain = npcBrains[npc.id] else {
                    return false
                }
                brain.rig.installClip(clipState, entity: entity,
                                      heightScale: heightScale(for: npc))
                return true
            }
            func streamPlayer(_ gender: PlayerGender,
                              _ clipState: AssetLoader.ClipState,
                              _ stem: String) async -> Bool {
                guard let entity = await AssetLoader.load(
                    named: "player-\(gender.rawValue)-\(stem)")
                else { return false }
                if clipState == .idle {
                    var visual = AssetLoader.CharacterVisual()
                    visual.idle = entity
                    playerVisuals = [gender: visual]
                    if playerRig.install(visual, heightScale: 1.0) {
                        playerInstalledGender = gender
                        playerRig.show(.idle)
                        applyAppearanceTint()
                    }
                } else if playerInstalledGender == gender {
                    playerRig.installClip(clipState, entity: entity,
                                          heightScale: 1.0)
                    applyAppearanceTint()
                }
                return true
            }

            setLoading(0.18, "Loading your character")
            let launchGender = playerGender
            _ = await streamPlayer(launchGender, .idle, "idle")
            setLoading(0.26, "Loading your character")
            _ = await streamPlayer(launchGender, .walk, "walk")
            applyVenueVisibility()

            let sortedCast = NPCData.all.sorted { a, b in
                simd_distance(a.homePosition, playerPosition)
                    < simd_distance(b.homePosition, playerPosition)
            }
            var castCount = 0
            for (index, npc) in sortedCast.enumerated() {
                setLoading(0.30 + 0.20 * Double(index)
                               / Double(max(sortedCast.count, 1)),
                           "Loading the cast")
                if await streamNPC(npc, .idle, "idle") {
                    castCount += 1
                    npcBrains[npc.id]?.rig.show(.idle)
                }
                try? await Task.sleep(nanoseconds: 80_000_000)
            }
            for (index, npc) in sortedCast.enumerated() {
                setLoading(0.50 + 0.16 * Double(index)
                               / Double(max(sortedCast.count, 1)),
                           "Loading the cast")
                if npc.carriesSign {
                    _ = await streamNPC(npc, .signWalk, "signwalk")
                } else {
                    _ = await streamNPC(npc, .walk, "walk")
                }
                try? await Task.sleep(nanoseconds: 80_000_000)
            }
            await loadSignBoards()
            applyVenueVisibility()
            setLoading(0.68, "Setting the lights")
            await loadTableProps(into: root)
            applyVenueVisibility()

            setLoading(0.72, "Filling the dance floor")
            crowdCount = await loadCrowd(into: root)
            applyVenueVisibility()

            // Watermark check before opening the doors.
            // Optional residency (crowd upgrades, HDRI)
            // only streams later with real headroom.
            let resident = residentMemoryMB()
            setLoading(1.0, "Welcome to Velvet City")
            try? await Task.sleep(nanoseconds: 250_000_000)
            UserDefaults.standard.set(
                false, forKey: "vc.loading.incomplete")
            isLoadingAssets = false
            assetStatus = castCount > 0
                ? "\(clubNote), cast \(castCount), crowd \(crowdCount), \(Int(resident)) MB"
                : "\(clubNote), cast fallback, crowd \(crowdCount)"

            // Behind gameplay, optional only: HDRI first
            // if the watermark allows, then crowd
            // impostors upgrade one by one while headroom
            // lasts. Under pressure they stay impostors
            // and the club stays full either way.
            // HDRI image based lighting is off by default
            // in the mobile LOD tier: environment compile
            // is a launch spike and the spot/point rig
            // already carries the club. Function kept in
            // RenderPolish for a later opt-in quality tier.
            // Crowd upgrades wait for 30 seconds of real
            // gameplay first. Entry already showed a full
            // club; nothing optional loads during the
            // fragile first moments.
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            await upgradeCrowdImpostors(into: root)
        }
    }

    /// Named groups inside the club USDZ for beat animation.
    /// Club beam and haze groups switch off, neon groups dim
    /// so the ceiling strip grid stops shouting over the
    /// room. Moving head spotlights carry the light.
    private func collectClubGroups(in holder: Entity) {
        clubTileGroups = []
        clubBeamGroups = []
        func walk(_ entity: Entity) {
            if entity.name.hasPrefix("DanceTiles_") {
                clubTileGroups.append(entity)
            } else if entity.name.hasPrefix("NeonStrips_") {
                // Dim every neon group to 38 percent. Ceiling
                // strips share these groups, so the grid calms
                // down while signs and wall strips still read.
                let suffix = String(entity.name.dropFirst(11))
                let dim: [String: UIColor] = [
                    "green": UIColor(red: 0.01, green: 0.36, blue: 0.11, alpha: 1),
                    "magenta": UIColor(red: 0.36, green: 0.02, blue: 0.16, alpha: 1),
                    "cyan": UIColor(red: 0.0, green: 0.27, blue: 0.36, alpha: 1),
                    "purple": UIColor(red: 0.16, green: 0.03, blue: 0.36, alpha: 1),
                    "gold": UIColor(red: 0.38, green: 0.27, blue: 0.08, alpha: 1)
                ]
                if let color = dim[suffix] {
                    setUnlitColor(color, in: entity)
                }
            } else if entity.name.hasPrefix("Beams_")
                        || entity.name == "Haze"
                        || entity.name == "FogJets" {
                // Stripped from the export; disabled here too
                // so an old club file can never show grey
                // solid cones again.
                entity.isEnabled = false
            }
            for child in entity.children { walk(child) }
        }
        walk(holder)
        clubTileGroups.sort { $0.name < $1.name }
    }

    /// Bottle buckets on VIP tables and the bar counter.
    /// Each prop loads as its own instance.
    private func loadTableProps(into root: Entity) async {
        let spots: [SIMD3<Float>] = [
            SIMD3<Float>(16.9, 1.05, -4.3),
            SIMD3<Float>(16.9, 1.05, 4.3),
            SIMD3<Float>(-6.5, 1.05, 12.1),
            SIMD3<Float>(-17.9, 1.22, 0)
        ]
        for spot in spots {
            if let bucket = await AssetLoader.load(named: "bottle-bucket") {
                bucket.name = "clubProp"
                bucket.position = spot
                bucket.isEnabled = currentVenue == .club
                root.addChild(bucket)
                clubPropEntities.append(bucket)
            }
        }
    }

    /// Real illuminated sign boards replace the procedural
    /// signs. Origin midway between the grips, board
    /// overhead on two poles. Attached at the fixed
    /// offset measured from the two-hand signwalk bake.
    /// Never track a skeleton joint entity for this:
    /// RealityKit joint entities stay at rest pose while
    /// skinning moves the mesh, which put the board at
    /// waist height behind the girl on Allen phone.
    private func loadSignBoards() async {
        for npc in NPCData.all where npc.carriesSign {
            guard let sign = await AssetLoader.load(named: "sign-board"),
                  let brain = npcBrains[npc.id] else { continue }
            sign.name = "clubSign"
            brain.rig.root.findEntity(named: "clubSign")?
                .removeFromParent()
            sign.position = Self.signGripOffset
            sign.isEnabled = currentVenue == .club
            brain.rig.root.addChild(sign)
            signEntities[npc.id] = sign
        }
    }

    /// Soft contact shadow disc under a character. Spot
    /// shadow casting is not exposed for RealityKit spot
    /// lights on iOS, a dark disc grounds feet and sells
    /// the light falloff layer.
    private func addBlobShadow(to holder: Entity) {
        let disc = ModelEntity(
            mesh: .generateCylinder(height: 0.012, radius: 0.44),
            materials: [UnlitMaterial(
                color: UIColor(white: 0.02, alpha: 1))])
        disc.name = "blobShadow"
        disc.position.y = 0.015
        disc.scale = SIMD3<Float>(1, 1, 1.25)
        holder.addChild(disc)
    }

    /// Crowd, two residency tiers like a streaming LOD
    /// system. All 36 people are placed and visible so
    /// the club is full: 6 real skinned dancers and
    /// idlers resident at launch, 30 three-mesh
    /// impostors in club colours. Breadcrumb evidence:
    /// the crash died in this stage at 258 MB, so entry
    /// real tier is 6 max. Impostors upgrade one every
    /// 2 seconds after 30 seconds of gameplay, only
    /// while the memory watermark allows. Nobody is
    /// deleted, residency is budgeted.
    private func loadCrowd(into root: Entity) async -> Int {
        let danceFiles = [
            "crowd-f1-a-dance", "crowd-f1-b-dance",
            "crowd-f2-a-dance", "crowd-f2-b-dance",
            "crowd-m1-a-dance", "crowd-m1-b-dance",
            "crowd-m2-a-dance", "crowd-m2-b-dance"
        ]
        let idleFiles = [
            "crowd-f1-a-idle", "crowd-f2-a-idle",
            "crowd-m1-a-idle", "crowd-m2-a-idle"
        ]
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func rand(_ range: ClosedRange<Float>) -> Float {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let unit = Float((seed >> 33) % 10000) / 10000
            return range.lowerBound
                + unit * (range.upperBound - range.lowerBound)
        }
        struct Spec {
            let file: String
            let position: SIMD3<Float>
            let yaw: Float
            let scale: Float
            let speed: Float
        }
        var specs: [Spec] = []
        for row in 0..<4 {
            for column in 0..<6 {
                let index = row * 6 + column
                specs.append(Spec(
                    file: danceFiles[index % danceFiles.count],
                    position: SIMD3<Float>(
                        -5.5 + Float(column) * 2.2 + rand(-0.35...0.35),
                        0.12,
                        -5.3 + Float(row) * 2.2 + rand(-0.35...0.35)),
                    yaw: .pi + rand(-0.55...0.55),
                    scale: rand(0.94...1.05),
                    speed: rand(0.92...1.08)))
            }
        }
        let idleSpots: [SIMD3<Float>] = [
            SIMD3<Float>(-14.6, 0, -6), SIMD3<Float>(-14.6, 0, 0.8),
            SIMD3<Float>(-14.6, 0, 6.4), SIMD3<Float>(10.4, 0, -7),
            SIMD3<Float>(10.4, 0, 0.6), SIMD3<Float>(10.4, 0, 7.4),
            SIMD3<Float>(-9.9, 0, 6), SIMD3<Float>(-9.9, 0, -9.5),
            SIMD3<Float>(10.6, 0, 7), SIMD3<Float>(10.6, 0, -9.5),
            SIMD3<Float>(-6, 0, 8.6), SIMD3<Float>(5, 0, 8.6)
        ]
        for (index, spot) in idleSpots.enumerated() {
            specs.append(Spec(
                file: idleFiles[index % idleFiles.count],
                position: spot,
                yaw: rand(0...6.28),
                scale: rand(0.94...1.05),
                speed: rand(0.92...1.08)))
        }
        // One in six is real at entry, spread across
        // floor and idlers: 6 skeletons, 30 impostors.
        var placed = 0
        for (index, spec) in specs.enumerated() {
            crowdPositions.append(SIMD2<Float>(
                spec.position.x, spec.position.z))
            // Breadcrumb per person, before any load, so
            // a death names the exact person and file.
            persistBreadcrumb(
                "Filling the dance floor person \(index + 1)"
                    + "/\(specs.count) \(spec.file)",
                progress: 0.72 + 0.22 * Double(index)
                    / Double(max(specs.count, 1)))
            if index % 6 == 0,
               let entity = await AssetLoader.load(named: spec.file) {
                let holder = AssetLoader.makeCharacterHolder(
                    from: entity, heightScale: spec.scale)
                RenderPolish.polishLoadedAsset(holder, venue: nil)
                holder.position = spec.position
                holder.orientation = simd_quatf(
                    angle: spec.yaw, axis: SIMD3<Float>(0, 1, 0))
                addBlobShadow(to: holder)
                holder.name = "crowdReal"
                holder.isEnabled = currentVenue == .club
                root.addChild(holder)
                crowdEntities.append(holder)
                if let controller = AssetLoader.startOwnAnimation(
                    in: entity, speed: spec.speed,
                    timeOffset: TimeInterval(rand(0...3))) {
                    crowdControllers.append((holder: holder,
                        controller: controller,
                        baseSpeed: spec.speed))
                    crowdAnimationStarted = true
                }
            } else {
                let impostor = makeCrowdImpostor(index: index)
                impostor.position = spec.position
                impostor.orientation = simd_quatf(
                    angle: spec.yaw, axis: SIMD3<Float>(0, 1, 0))
                impostor.scale = SIMD3<Float>(repeating: spec.scale)
                addBlobShadow(to: impostor)
                impostor.name = "crowdImpostor"
                impostor.isEnabled = currentVenue == .club
                root.addChild(impostor)
                crowdEntities.append(impostor)
                crowdImpostorSpecs.append((
                    index: index, file: spec.file,
                    position: spec.position, yaw: spec.yaw,
                    scale: spec.scale, speed: spec.speed))
            }
            placed += 1
            if placed % 6 == 0 {
                setLoading(0.72 + 0.22 * Double(placed)
                               / Double(max(specs.count, 1)),
                           "Filling the dance floor")
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }
        return placed
    }

    /// Three-mesh club person: body, head, hair. About
    /// three draw calls and no skeleton or textures, so
    /// the room reads full at a fraction of the cost
    /// until the real file streams in.
    private func makeCrowdImpostor(index: Int) -> Entity {
        let outfits: [UIColor] = [
            UIColor(red: 0.75, green: 0.10, blue: 0.25, alpha: 1),
            UIColor(red: 0.10, green: 0.35, blue: 0.65, alpha: 1),
            UIColor(red: 0.08, green: 0.08, blue: 0.10, alpha: 1),
            UIColor(red: 0.85, green: 0.65, blue: 0.15, alpha: 1),
            UIColor(red: 0.45, green: 0.15, blue: 0.65, alpha: 1),
            UIColor(red: 0.90, green: 0.88, blue: 0.85, alpha: 1)
        ]
        let skins: [UIColor] = [
            UIColor(red: 0.45, green: 0.28, blue: 0.18, alpha: 1),
            UIColor(red: 0.65, green: 0.45, blue: 0.30, alpha: 1),
            UIColor(red: 0.85, green: 0.65, blue: 0.50, alpha: 1),
            UIColor(red: 0.35, green: 0.20, blue: 0.13, alpha: 1)
        ]
        let root = Entity()
        let body = ModelEntity(
            mesh: .generateCylinder(height: 1.25, radius: 0.24),
            materials: [SimpleMaterial(
                color: outfits[index % outfits.count],
                roughness: 0.7, isMetallic: false)])
        body.position.y = 0.72
        root.addChild(body)
        let head = ModelEntity(
            mesh: .generateSphere(radius: 0.21),
            materials: [SimpleMaterial(
                color: skins[index % skins.count],
                roughness: 0.7, isMetallic: false)])
        head.position.y = 1.62
        root.addChild(head)
        let hair = ModelEntity(
            mesh: .generateSphere(radius: 0.225),
            materials: [SimpleMaterial(
                color: UIColor(red: 0.05, green: 0.04,
                               blue: 0.04, alpha: 1),
                roughness: 0.85, isMetallic: false)])
        hair.position = SIMD3<Float>(0, 1.70, -0.03)
        hair.scale = SIMD3<Float>(1, 0.72, 1)
        root.addChild(hair)
        return root
    }

    /// Upgrades impostors to real crowd files behind
    /// gameplay, one at a time, only while resident
    /// memory stays under the watermark. Stops cleanly
    /// under pressure and leaves the rest as impostors.
    private func upgradeCrowdImpostors(into root: Entity) async {
        guard !crowdUpgradeStarted else { return }
        crowdUpgradeStarted = true
        var upgraded = 0
        while let spec = crowdImpostorSpecs.first {
            // Sims budget: upgrades only in the club, fail
            // closed on memory read, cap 12 so real crowd
            // never passes 18 resident skeletons. A memory
            // warning stops upgrades for the session.
            guard currentVenue == .club, upgraded < 12,
                  !crowdUpgradesStopped else { return }
            let resident = residentMemoryMB()
            guard resident > 0, resident < 460 else { return }
            persistBreadcrumb(
                "Crowd upgrade person \(spec.index + 1)"
                    + " \(spec.file)",
                progress: 1.0)
            guard spec.index < crowdEntities.count,
                  let entity = await AssetLoader.load(
                      named: spec.file) else {
                crowdImpostorSpecs.removeFirst()
                continue
            }
            // Warning landed during the load: discard the
            // new skeleton instead of installing it.
            guard !crowdUpgradesStopped else {
                crowdImpostorSpecs = []
                return
            }
            let holder = AssetLoader.makeCharacterHolder(
                from: entity, heightScale: spec.scale)
            RenderPolish.polishLoadedAsset(holder, venue: nil)
            holder.position = spec.position
            holder.orientation = simd_quatf(
                angle: spec.yaw, axis: SIMD3<Float>(0, 1, 0))
            addBlobShadow(to: holder)
            holder.name = "crowdReal"
            holder.isEnabled = currentVenue == .club
            crowdEntities[spec.index].removeFromParent()
            crowdEntities[spec.index] = holder
            root.addChild(holder)
            if let controller = AssetLoader.startOwnAnimation(
                in: entity, speed: spec.speed,
                timeOffset: TimeInterval(spec.index % 3)) {
                crowdControllers.append((holder: holder,
                    controller: controller,
                    baseSpeed: spec.speed))
            }
            crowdImpostorSpecs.removeFirst()
            upgraded += 1
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }

    /// Creator gender choice: persists the choice and swaps
    /// the player model. Before assets load it only records
    /// the choice.
    func setPlayerGender(_ gender: PlayerGender) {
        tintOriginalMaterials = [:]
        tintOriginalHairScales = [:]
        var updated = appearance
        updated.gender = gender
        applyAppearance(updated)
    }

    private func applyPlayerVisual() {
        guard playerInstalledGender != playerGender else {
            return
        }
        guard let visual = playerVisuals[playerGender] else {
            // Unselected body is never resident. It
            // streams in only when the creator asks,
            // and the old body frees on install.
            loadPlayerBody(playerGender)
            return
        }
        if playerRig.install(visual, heightScale: 1.0) {
            playerInstalledGender = playerGender
            // Tint originals stay cached by entity. Both
            // gender models are reused on swap, so clearing
            // would recapture already tinted materials as
            // the originals and compound the tint.
            playerRig.show(.idle)
            applyAppearanceTint()
        }
    }

    /// Streams the requested player body clip by clip:
    /// idle swaps in first, walk, dance and sit follow.
    private func loadPlayerBody(_ gender: PlayerGender) {
        guard loadingPlayerGender != gender else { return }
        loadingPlayerGender = gender
        Task { @MainActor in
            if let entity = await AssetLoader.load(
                named: "player-\(gender.rawValue)-idle") {
                var visual = AssetLoader.CharacterVisual()
                visual.idle = entity
                playerVisuals = [gender: visual]
                if playerGender == gender,
                   playerRig.install(visual, heightScale: 1.0) {
                    playerInstalledGender = gender
                    playerRig.show(.idle)
                    applyAppearanceTint()
                }
            }
            // Only walk joins idle as resident. Dance
            // and sit load on demand for this body too.
            let rest: [(AssetLoader.ClipState, String)] = [
                (.walk, "walk")
            ]
            for (clipState, stem) in rest {
                try? await Task.sleep(nanoseconds: 150_000_000)
                guard playerGender == gender,
                      let entity = await AssetLoader.load(
                        named: "player-\(gender.rawValue)-\(stem)")
                else { continue }
                playerRig.installClip(clipState, entity: entity,
                                      heightScale: 1.0)
                applyAppearanceTint()
            }
            if loadingPlayerGender == gender {
                loadingPlayerGender = nil
            }
        }
    }

    // MARK: - Input from controls

    func orbitCamera(deltaX: Float, deltaY: Float) {
        cameraYaw -= deltaX * 0.005
        // Pitch limits keep the camera above the floor and
        // below the ceiling at every orbit angle
        cameraPitch = min(max(cameraPitch + deltaY * 0.004, 0.16), 0.92)
    }

    func startDance() {
        guard !isDriving, !isLoadingAssets else { return }
        if isSeated { standUp() }
        danceEndsAt = elapsed + 4
        // Dance clips are on demand, not resident.
        ensurePlayerClip(.dance)
        if currentVenue == .club {
            for npc in NPCData.all where !npc.carriesSign {
                npcDanceLastShown[npc.id] = elapsed
                ensureNPCDance(npc)
            }
        } else {
            for placement in currentLayout.npcPlacements
            where !placement.npc.carriesSign {
                ensureVenueNPCDance(placement.npc)
            }
        }
    }

    /// Sit on the nearest seat in reach. Snaps to the seat,
    /// faces outward, thumbstick disabled while seated.
    func sitDown() {
        guard !isSeated, !isSwitchingVenue,
              let seat = currentLayout.nearestSeat(to: playerPosition)
        else { return }
        standPosition = playerPosition
        seatedSeat = seat
        isSeated = true
        ensurePlayerClip(.sit)
        playerPosition = seat.position
        playerYaw = seat.yaw
        stickVector = .zero
    }

    /// Stand back up in front of the seat. Resolve
    /// pushes out of the seat furniture and people, so
    /// standing from a pew or sofa lands in open floor.
    func standUp() {
        guard isSeated, let seat = seatedSeat else { return }
        isSeated = false
        playerRig.show(.idle)
        playerRig.unloadClip(.sit)
        seatedSeat = nil
        let forward = SIMD3<Float>(sin(seat.yaw), 0, cos(seat.yaw))
        let side = SIMD3<Float>(forward.z, 0, -forward.x)
        // First exit that resolves to open floor near
        // where it aimed: front, front corners, sides.
        // Tight spots like the boutique ottoman between
        // display tables need the corner exits.
        let exits = [forward * 1.1,
                     forward * 1.0 + side * 0.8,
                     forward * 1.0 - side * 0.8,
                     side * 1.1, side * -1.1]
        var landed = currentLayout.resolve(
            seat.position + exits[0],
            people: peoplePositions(),
            extraColliders: currentVenue == .street
                ? streetExtraColliders() : [])
        for exit in exits {
            let aimed = seat.position + exit
            let resolved = currentLayout.resolve(
                aimed, people: peoplePositions(),
                extraColliders: currentVenue == .street
                    ? streetExtraColliders() : [])
            if simd_distance(resolved, aimed) < 0.15 {
                landed = resolved
                break
            }
        }
        playerPosition = landed
        playerYaw = seat.yaw
    }

    /// Floor positions of everyone else in the current
    /// venue, for body collision. Nobody walks through
    /// a person. Club crowd included.
    private func peoplePositions(
        excludingNPC id: String? = nil,
        includePlayer: Bool = false) -> [SIMD2<Float>] {
        var people: [SIMD2<Float>] = []
        if includePlayer {
            people.append(SIMD2<Float>(playerPosition.x,
                                       playerPosition.z))
        }
        if currentVenue == .club {
            for (npcID, brain) in npcBrains where npcID != id {
                people.append(SIMD2<Float>(brain.position.x,
                                           brain.position.z))
            }
            people.append(contentsOf: crowdPositions)
        } else {
            for (npcID, brain) in venueNPCBrains
            where npcID != id
                && venueNPCVenue[npcID] == currentVenue {
                people.append(SIMD2<Float>(brain.position.x,
                                           brain.position.z))
            }
        }
        return people
    }

    func startEmote() {
        emoteEndsAt = elapsed + 0.9
        emoteVisible = true
    }

    func openChat() {
        guard !isDriving, let npc = nearestNPC() else { return }
        if SafetyStore.blockedNPCs.contains(npc.id) {
            chatNPC = npc
            chatNotice = "You blocked \(npc.name). Unblock in chat to talk again."
            chatMessages = []
            showChat = true
            return
        }
        chatNPC = npc
        chatNotice = nil
        var state = relationshipState(for: npc.id)
        state.registerVisit(today: RelationshipEngine.todayString())
        relationshipStates[npc.id] = state
        persistSocial()
        refreshChatHeader()
        let memory = npcMemory(for: npc.id)
        chatMessages = memory.chatHistory.map {
            ChatMessage(fromPlayer: $0.fromPlayer, text: $0.text)
        }
        showChat = true
    }

    /// One chat exchange through the Phase 4 local engine.
    /// Backend model replaces the reply source later. The
    /// local engine stays as offline fallback.
    func sendChatLine(_ line: String) {
        let clean = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !isTyping else { return }
        let npc = chatNPC
        guard let personality = NPCBrainData.personality(for: npc.id)
        else {
            // Venue NPC without a Phase 4 personality yet:
            // answer from its local reply lines so chat is
            // never a dead button.
            chatMessages.append(ChatMessage(fromPlayer: true, text: line))
            guard !npc.replies.isEmpty else { return }
            let reply = npc.replies[chatMessages.count % npc.replies.count]
            chatMessages.append(ChatMessage(fromPlayer: false, text: reply))
            return
        }
        if SafetyStore.blockedNPCs.contains(npc.id) {
            chatNotice = "You blocked \(npc.name)."
            return
        }

        var state = relationshipState(for: npc.id)
        var memory = npcMemory(for: npc.id)
        state.registerVisit(today: RelationshipEngine.todayString())
        state.conversations += 1
        memory.appendChat(fromPlayer: true, text: clean)
        chatMessages.append(ChatMessage(fromPlayer: true, text: clean))
        isTyping = true

        let outcome = NPCReplyEngine.reply(
            to: clean, personality: personality,
            state: state, memory: memory)
        let intentKey = outcome.intent.rawValue
        memory.replyIndexByIntent[intentKey] =
            (memory.replyIndexByIntent[intentKey] ?? 0) + 1
        memory.noteTopic(intentKey)
        if let fact = outcome.factToRemember {
            memory.remember(fact)
        }
        if let milestone = outcome.milestone {
            memory.addMilestone(milestone)
        }
        if outcome.intent == .date, state.stage != .stranger {
            state.datesCompleted += 1
        }
        if outcome.intent == .gift {
            state.giftsGiven += 1
        }
        if outcome.intent == .dance {
            state.dancesTogether += 1
        }
        let gained = state.addPoints(
            outcome.points, today: RelationshipEngine.todayString())
        if gained == 0, outcome.points > 0 {
            chatNotice = "Daily bond cap reached. Come back tomorrow."
        } else {
            chatNotice = nil
        }
        if let promoted = RelationshipEngine.autoPromote(&state) {
            memory.addMilestone("Became \(promoted.rawValue)")
            chatNotice = "You are now \(promoted.rawValue) with \(npc.name)."
        }

        relationshipStates[npc.id] = state
        npcMemories[npc.id] = memory
        persistSocial()
        refreshChatHeader()

        let replyText = outcome.reply
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) {
            [weak self] in
            guard let self else { return }
            var updated = self.npcMemory(for: npc.id)
            updated.appendChat(fromPlayer: false, text: replyText)
            self.npcMemories[npc.id] = updated
            NPCMemoryStore.saveAll(self.npcMemories)
            if self.chatNPC.id == npc.id {
                self.chatMessages.append(
                    ChatMessage(fromPlayer: false, text: replyText))
                self.chatMemoryHint = updated.memoryHint
            }
            self.isTyping = false
        }
        updateNearestNPC()
    }

    /// Proposal flow. Ring is the equipped boutique ring;
    /// without one the blocker names where to buy it.
    func proposeToChatNPC() {
        let hasRing = equippedRingID != nil
        let npc = chatNPC
        var state = relationshipState(for: npc.id)
        state.proposalsMade += 1
        if RelationshipEngine.proposalAccepted(state, hasRing: hasRing) {
            state.stage = .engaged
            var memory = npcMemory(for: npc.id)
            memory.addMilestone("Engaged at Velvet Club")
            npcMemories[npc.id] = memory
            chatNotice = "\(npc.name) said yes. Book the chapel."
        } else {
            chatNotice = RelationshipEngine.proposalBlocker(
                state, hasRing: hasRing) ?? "Not yet."
        }
        relationshipStates[npc.id] = state
        persistSocial()
        refreshChatHeader()
    }

    /// Chapel wedding, only inside the chapel venue.
    func marryChatNPC() {
        guard currentVenue == .chapel else {
            chatNotice = "Go to Velvet Chapel to marry."
            return
        }
        let npc = chatNPC
        var state = relationshipState(for: npc.id)
        guard RelationshipEngine.canMarry(state) else {
            chatNotice = "Wedding needs Engaged stage and score 90."
            return
        }
        state.stage = .married
        state.marriedAt = RelationshipEngine.todayString()
        var memory = npcMemory(for: npc.id)
        memory.addMilestone("Married at The Chapel")
        npcMemories[npc.id] = memory
        relationshipStates[npc.id] = state
        persistSocial()
        refreshChatHeader()
        chatNotice = "Married. Pastor Eli did the honours."
    }

    func blockChatNPC() {
        SafetyStore.block(chatNPC.id)
        var state = relationshipState(for: chatNPC.id)
        state.blocked = true
        relationshipStates[chatNPC.id] = state
        persistSocial()
        chatNotice = "Blocked \(chatNPC.name). They will not approach you."
        refreshChatHeader()
    }

    func unblockChatNPC() {
        SafetyStore.unblock(chatNPC.id)
        var state = relationshipState(for: chatNPC.id)
        state.blocked = false
        relationshipStates[chatNPC.id] = state
        persistSocial()
        chatNotice = nil
        refreshChatHeader()
    }

    func reportChatNPC(reason: String) {
        SafetyStore.fileReport(npcID: chatNPC.id, reason: reason)
        chatNotice = "Report saved. Our team reviews safety reports."
    }

    private func relationshipState(for npcID: String) -> RelationshipState {
        RelationshipStateStore.state(for: npcID, in: relationshipStates)
    }

    private func npcMemory(for npcID: String) -> NPCMemory {
        npcMemories[npcID] ?? NPCMemory(npcID: npcID)
    }

    private func persistSocial() {
        RelationshipStateStore.saveAll(relationshipStates)
        NPCMemoryStore.saveAll(npcMemories)
    }

    private func refreshChatHeader() {
        let state = relationshipState(for: chatNPC.id)
        chatScore = state.score
        chatStage = state.stage
        chatProgress = RelationshipEngine.progressToNext(state)
        chatNextGate = RelationshipEngine.nextGateText(state)
        chatMemoryHint = npcMemory(for: chatNPC.id).memoryHint
    }

    // MARK: - Frame loop

    private func startLoop() {
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func step(_ link: CADisplayLink) {
        if lastTimestamp == 0 {
            lastTimestamp = link.timestamp
            fpsWindowStart = link.timestamp
            return
        }
        let dt = Float(min(link.timestamp - lastTimestamp, 0.05))
        lastTimestamp = link.timestamp
        elapsed += dt

        if isLoadingAssets {
            // Loading screen holds input and gameplay
            // until the core is resident. Effects and
            // camera stay alive behind it, nothing moves.
            stickVector = .zero
            updateEffects()
            updateCamera()
            updateFrameCounter(now: link.timestamp)
            return
        }
        if previewMode {
            // Creator preview: player turns on the spot,
            // camera drifts slowly the other way.
            playerYaw += dt * 0.6
            cameraYaw -= dt * 0.15
        }
        daylight = cityEnvironment.update(
            dt: dt, venue: currentVenue,
            playerPosition: playerPosition)
        traffic.update(
            dt: dt, venue: currentVenue,
            playerPosition: playerPosition,
            daylight: daylight,
            trafficGreen: cityEnvironment.trafficGreenForEastWest
                && !cityEnvironment.trafficYellowForEastWest,
            audio: cityAudio,
            playerCarPosition: playerCar.activeKind != nil
                ? playerCar.position : nil)
        cityAudio.update(venue: currentVenue,
                         daylight: daylight,
                         playerPosition: playerPosition,
                         elapsed: dt)
        RooftopFire.update(elapsed: elapsed, venue: currentVenue)
        updatePlayer(dt: dt)
        updateNPCs(dt: dt)
        updateCrowdThrottle()
        updateEffects()
        updateCamera()
        // Simulation budget, Sims style: prompts and
        // nearest-NPC checks run at 5 Hz, not per frame.
        // Movement and animation stay per frame.
        if elapsed >= nextPromptCheckAt {
            nextPromptCheckAt = elapsed + 0.2
            updateNearestNPC()
            if currentVenue == .club {
                updateNearbyJob()
            }
        }
        if currentVenue == .club {
            updateBottleRoute()
        } else if nearbyJob != nil {
            // Job zones are club coordinates. Never offer a
            // club job at matching coordinates elsewhere.
            nearbyJob = nil
        }
        updateFrameCounter(now: link.timestamp)

        if emoteVisible && elapsed > emoteEndsAt {
            emoteVisible = false
        }
        if !jobBanner.isEmpty && elapsed > jobBannerEndsAt {
            jobBanner = ""
        }
    }

    private func updatePlayer(dt: Float) {
        if isDriving {
            updateDriving(dt: dt)
            return
        }
        // Contextual seat prompt for the Sit button, from
        // the current venue seats
        let label = isSeated || isSwitchingVenue ? ""
            : (currentLayout.nearestSeat(to: playerPosition)?.label ?? "")
        if label != nearbySeatLabel { nearbySeatLabel = label }
        // Door prompt for the Enter button
        let door = isSeated || isSwitchingVenue || previewMode
            ? nil
            : currentLayout.nearestDoor(to: playerPosition)
        nearbyDoor = door
        let doorLabel = door?.promptLabel ?? ""
        if doorLabel != nearbyDoorLabel { nearbyDoorLabel = doorLabel }
        updateCarPrompts()
        if isSwitchingVenue {
            stickVector = .zero
            isPlayerMoving = false
            playerRig.show(.idle)
            return
        }
        if isSeated, let seat = seatedSeat {
            playerRig.show(.sit)
            // Sit clip butt sits about 0.48 m above the
            // root, feet at the root. Root rises from the
            // seat floor so the butt meets the cushion
            // and feet stay on that floor for sofas.
            let rootY = seat.floorHeight
                + max(seat.seatHeight - seat.floorHeight
                      - 0.48, 0)
            playerRig.root.position = SIMD3<Float>(
                seat.position.x, rootY, seat.position.z)
            playerRig.root.orientation = simd_quatf(
                angle: seat.yaw, axis: SIMD3<Float>(0, 1, 0))
            playerMarker?.position = SIMD3<Float>(
                seat.position.x, 0.06, seat.position.z)
            return
        }
        if previewMode {
            // Creator preview: stand still and turn. The
            // thumbstick is ignored until the sheet closes.
            stickVector = .zero
            isPlayerMoving = false
            playerRig.show(.idle)
            playerRig.root.position = SIMD3<Float>(
                playerPosition.x, 0, playerPosition.z)
            playerRig.root.orientation = simd_quatf(
                angle: playerYaw, axis: SIMD3<Float>(0, 1, 0))
            playerMarker?.position = SIMD3<Float>(
                playerPosition.x, 0.06, playerPosition.z)
            return
        }
        let forward = SIMD3<Float>(-sin(cameraYaw), 0, -cos(cameraYaw))
        let right = SIMD3<Float>(cos(cameraYaw), 0, -sin(cameraYaw))
        let move = right * stickVector.x + forward * (-stickVector.y)
        let length = simd_length(move)
        isPlayerMoving = length > 0.05
        if isPlayerMoving {
            let direction = move / max(length, 1)
            // Substepped capsule move: walls, tables,
            // cars, furniture and people all block, and
            // push-out slides along them.
            playerPosition = currentLayout.move(
                from: playerPosition,
                delta: direction * moveSpeed * dt
                    * min(length, 1),
                people: peoplePositions(),
                extraColliders: currentVenue == .street
                    ? streetExtraColliders() : [])
            playerYaw = atan2(direction.x, direction.z)
        }

        // Dance clip unloads once the dance is over.
        if danceEndsAt > 0, elapsed >= danceEndsAt {
            danceEndsAt = -1
            playerRig.unloadClip(.dance)
        }
        // Clip state: dance beats walk beats idle
        if elapsed < danceEndsAt {
            playerRig.show(.dance)
        } else if isPlayerMoving {
            playerRig.show(.walk)
        } else {
            playerRig.show(.idle)
        }

        // Procedural bounce only when no clip covers the state
        var bounce: Float = 0
        var yaw = playerYaw
        if elapsed < danceEndsAt && !playerRig.hasClipForState {
            bounce = abs(sin(elapsed * 7)) * 0.22
            danceSpin += dt * 3.6
            yaw += danceSpin
        } else {
            danceSpin = 0
        }
        if elapsed < emoteEndsAt {
            let progress = 1 - (emoteEndsAt - elapsed) / 0.9
            bounce += sin(progress * .pi) * 0.35
        }

        let groundY = currentLayout.groundHeight(
            at: playerPosition)
        playerRig.root.position = SIMD3<Float>(
            playerPosition.x, groundY + bounce,
            playerPosition.z)
        playerRig.root.orientation = simd_quatf(
            angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        playerMarker?.position = SIMD3<Float>(
            playerPosition.x, groundY + 0.06,
            playerPosition.z)
    }

    /// NPC behaviour: dance floor regulars dance, everyone
    /// dances while the player dances, otherwise people wander
    /// between bar, tables, dance floor and DJ front, pausing
    /// to idle. The NPC in an open chat stops and faces you.
    private func updateNPCs(dt: Float) {
        if currentVenue != .club {
            updateVenueNPCs(dt: dt)
            return
        }
        let playerDancing = elapsed < danceEndsAt
        // On-demand dance clips unload 20 s after last
        // use. Dance-floor regulars keep theirs, it is
        // their working clip like signWalk for carriers.
        if !playerDancing {
            for npc in NPCData.all
            where !npc.dancesOnFloor && !npc.carriesSign {
                if let last = npcDanceLastShown[npc.id],
                   elapsed - last > 20 {
                    npcBrains[npc.id]?.rig.unloadClip(.dance)
                    npcDanceLastShown[npc.id] = nil
                }
            }
        }
        for (index, npc) in NPCData.all.enumerated() {
            guard var brain = npcBrains[npc.id] else { continue }
            let inChat = showChat && chatNPC.id == npc.id

            if inChat {
                brain.walking = false
                brain.target = nil
                let toPlayer = playerPosition - brain.position
                brain.yaw = atan2(toPlayer.x, toPlayer.z)
                brain.rig.show(npc.carriesSign
                    ? .signWalk : .idle)
            } else if playerDancing && !npc.carriesSign {
                brain.walking = false
                brain.rig.show(.dance)
            } else if brain.walking, let target = brain.target {
                // Follow the planned path around furniture,
                // steering only avoids people on the way.
                while brain.pathIndex < brain.path.count - 1
                    && simd_distance(
                        brain.path[brain.pathIndex],
                        brain.position) < 0.4 {
                    brain.pathIndex += 1
                }
                let stepTarget = brain.pathIndex < brain.path.count
                    ? brain.path[brain.pathIndex] : target
                let toTarget = target - brain.position
                let distance = simd_length(SIMD2<Float>(toTarget.x, toTarget.z))
                if distance < 0.35 {
                    brain.walking = false
                    brain.target = nil
                    brain.pauseUntil = elapsed + (npc.carriesSign ? 0 : Float.random(in: 3...8))
                    brain.nextDecisionAt = brain.pauseUntil
                    if npc.dancesOnFloor, !npc.carriesSign {
                        npcDanceLastShown[npc.id] = elapsed
                        ensureNPCDance(npc)
                    }
                    brain.rig.show(npc.carriesSign ? .signWalk
                        : npc.dancesOnFloor ? .dance : .idle)
                } else {
                    // Steer around tables, ropes, crowd and
                    // the player, then capsule move so
                    // nothing is ever walked through.
                    let layout = currentLayout
                    let people = peoplePositions(
                        excludingNPC: npc.id, includePlayer: true)
                    // Close path points are followed
                    // directly: steering probes cannot
                    // thread door gaps, capsule collision
                    // still stops any penetration.
                    let toStep = stepTarget - brain.position
                    let direction = simd_length(
                        SIMD2<Float>(toStep.x, toStep.z)) < 1.2
                        ? toStep / max(simd_length(
                            SIMD2<Float>(toStep.x, toStep.z)),
                            0.001)
                        : layout.steer(
                            from: brain.position,
                            toward: stepTarget,
                            people: people)
                    brain.position = layout.move(
                        from: brain.position,
                        delta: direction * 1.25 * dt,
                        people: people)
                    brain.yaw = atan2(direction.x, direction.z)
                    brain.rig.show(npc.carriesSign ? .signWalk : .walk)
                    // Stuck check: blocked by a person or
                    // furniture for 1.5 s means pause and
                    // pick a fresh target, never grind.
                    if simd_distance(brain.position,
                                     brain.lastProgressPosition) > 0.25 {
                        brain.lastProgressPosition = brain.position
                        brain.stuckSince = -1
                    } else if brain.stuckSince < 0 {
                        brain.stuckSince = elapsed
                    } else if elapsed - brain.stuckSince > 1.5 {
                        brain.walking = false
                        brain.target = nil
                        brain.stuckSince = -1
                        brain.pauseUntil = elapsed + 2
                        brain.nextDecisionAt = brain.pauseUntil
                    }
                }
            } else {
                brain.rig.show(npc.carriesSign ? .signWalk
                    : npc.dancesOnFloor ? .dance : .idle)
                if elapsed >= brain.nextDecisionAt {
                    if npc.carriesSign {
                        // Sequential loop around the dance
                        // floor, board overhead showing the
                        // whole way. Sofia and Lena start
                        // half a loop apart.
                        brain.routeIndex = (brain.routeIndex + 1)
                            % ClubLayout.signLoop.count
                        brain.target = ClubLayout.signLoop[
                            brain.routeIndex]
                    } else {
                        let pool = npc.dancesOnFloor
                            ? Array(ClubLayout.waypoints.prefix(7))
                            : ClubLayout.waypoints
                        var pick = pool[Int.random(in: 0..<pool.count)]
                        if simd_distance(pick, brain.position) < 3 {
                            pick = pool[(index + 3) % pool.count]
                        }
                        brain.target = pick
                    }
                    brain.walking = true
                    if let target = brain.target {
                        brain.path = currentLayout.path(
                            from: brain.position, to: target)
                        brain.pathIndex = 0
                    }
                    brain.lastProgressPosition = brain.position
                    brain.stuckSince = -1
                    brain.nextDecisionAt = elapsed + Float.random(in: 14...24)
                }
            }

            // Procedural bob only where no clip covers the state
            var bob: Float = 0
            if !brain.rig.hasClipForState && !brain.walking {
                let phase = elapsed * 2.4 + Float(index) * 1.3
                bob = abs(sin(phase)) * (npc.dancesOnFloor ? 0.12 : 0.06)
            }
            let npcGroundY = currentLayout.groundHeight(
                at: brain.position)
            brain.rig.root.position = SIMD3<Float>(
                brain.position.x, npcGroundY + bob,
                brain.position.z)
            brain.rig.root.orientation = simd_quatf(
                angle: brain.yaw, axis: SIMD3<Float>(0, 1, 0))
            if let sign = signEntities[npc.id] {
                // Fixed offset between the baked overhead
                // hands. Board stays above her head,
                // facing the way she walks.
                sign.position = Self.signGripOffset
                sign.orientation = simd_quatf(
                    angle: 0, axis: SIMD3<Float>(0, 1, 0))
            }
            npcBrains[npc.id] = brain
        }
    }

    /// Animated dance floor, moving heads, pulsing lights.
    /// Tile colours step a few times a second, spot targets
    /// and gobo pools move every frame, intensities pulse on
    /// the beat. Cheap: 35 tiles, 6 spots, 4 point lights.
    private func updateEffects() {
        // Tiles, beams and club light pulse are club only.
        // Their entities are hidden outside the club too.
        guard currentVenue == .club else { return }
        if elapsed >= nextTileChangeAt {
            nextTileChangeAt = elapsed + 0.28
            fxStep += 1
            let palette = ClubScene.tilePalette
            // Procedural tiles, fallback room only
            for (index, tile) in tiles.enumerated() where tile.isEnabled {
                let color = palette[(index + fxStep) % palette.count]
                tile.model?.materials = [UnlitMaterial(color: color)]
            }
            // Club USDZ dance tiles keep their glossy marble
            // PBR. Recolouring them unlit every beat flattened
            // the floor and killed the LED reflections.
            // CO2 fog jets pulse on the beat, not constant
        }
        // Moving heads: aim each spotlight at a lissajous
        // target on the dance floor, gobo pool rides the
        // target. Light pools sweep the tiles and crowd.
        let centre = ClubLayout.danceFloorCentre
        for (index, head) in movingHeads.enumerated()
        where head.isEnabled {
            let phase = elapsed * (0.42 + Float(index) * 0.05)
                + Float(index) * 1.13
            let target = SIMD3<Float>(
                centre.x + sin(phase) * 4.6,
                0.1,
                centre.z + cos(phase * 0.83) * 3.1)
            let direction = simd_normalize(target - head.position)
            // SpotLight shines along local -Z. Rotate -Z onto
            // the target direction with an axis angle quat.
            let forward = SIMD3<Float>(0, 0, -1)
            let axis = simd_cross(forward, direction)
            let axisLength = simd_length(axis)
            if axisLength > 0.0001 {
                let angle = acos(max(-1, min(1,
                    simd_dot(forward, direction))))
                head.orientation = simd_quatf(
                    angle: angle, axis: axis / axisLength)
            }
            if index < goboPools.count {
                let pool = goboPools[index]
                pool.position = SIMD3<Float>(target.x, 0.16, target.z)
                let pulse = 1 + sin(elapsed * 2.4
                    + Float(index) * 1.7) * 0.16
                pool.scale = SIMD3<Float>(pulse, 1, pulse)
            }
        }
        // Back layers move slow and coordinated. LED halo
        // and reflection streaks share the cycle colour,
        // platform glow offsets per platform, uplights
        // breathe opposite the truss chase. Material
        // writes are budgeted to 10 Hz: allocating new
        // materials every frame churns the GPU pipeline.
        guard elapsed >= nextLayerColourAt else {
            updateStrobesAndLights()
            return
        }
        nextLayerColourAt = elapsed + 0.1
        let backColour = layerColour(offset: 0)
        for halo in ledHalos {
            halo.model?.materials = [UnlitMaterial(
                color: dimmedColour(backColour, by: 0.55))]
        }
        for (index, streak) in reflections.enumerated() {
            let shimmer = 0.22 + 0.10 * sin(
                elapsed * 1.7 + Float(index) * 1.3)
            streak.model?.materials = [UnlitMaterial(
                color: dimmedColour(
                    layerColour(offset: Float(index) * 0.5),
                    by: CGFloat(shimmer)))]
        }
        for (index, glow) in platformGlows.enumerated() {
            let colour = layerColour(
                offset: Float(index) * 0.75)
            let pulse = 0.42 + 0.14 * sin(
                elapsed * 2.2 + Float(index) * 1.57)
            setUnlitColor(
                dimmedColour(colour, by: CGFloat(pulse)),
                in: glow)
        }
        updateStrobesAndLights()
    }

    private func updateStrobesAndLights() {
        // Strobe accent: one brief flash every 3.6 seconds,
        // 90ms. Audience blinders: warm wash 160ms every
        // 7.2 seconds, offset. Rare and short, no rapid
        // flashing, panels sit dim grey between hits.
        let strobeOn = elapsed.truncatingRemainder(
            dividingBy: 3.6) < 0.09
        let blinderOnNow = (elapsed + 1.8)
            .truncatingRemainder(dividingBy: 7.2) < 0.16
        guard strobeOn != lastStrobeOn
            || blinderOnNow != lastBlinderOn
            || elapsed >= nextLightChangeAt else { return }
        lastStrobeOn = strobeOn
        lastBlinderOn = blinderOnNow
        for panel in strobes {
            panel.model?.materials = [UnlitMaterial(
                color: strobeOn
                    ? UIColor(white: 1, alpha: 1)
                    : UIColor(white: 0.18, alpha: 1))]
        }
        let blinderPhase = (elapsed + 1.8)
            .truncatingRemainder(dividingBy: 7.2)
        let blinderOn = blinderPhase < 0.16
        for panel in blinders {
            panel.model?.materials = [UnlitMaterial(
                color: blinderOn
                    ? UIColor(red: 1, green: 0.88,
                              blue: 0.70, alpha: 1)
                    : UIColor(white: 0.15, alpha: 1))]
        }
        if mirrorBall?.isEnabled == true {
            mirrorBall?.orientation = simd_quatf(
                angle: elapsed * 0.4, axis: SIMD3<Float>(0, 1, 0))
        }
        if elapsed >= nextLightChangeAt {
            nextLightChangeAt = elapsed + 0.45
            // Pulse intensity on the beat, colours stay as the
            // rig defines them. Recolouring every light every
            // second washed the room and killed the green key.
            for (index, light) in clubLights.enumerated()
            where index < ClubScene.lightRig.count {
                let spec = ClubScene.lightRig[index]
                let pulse: Float = (fxStep + index) % 2 == 0 ? 1.18 : 0.82
                light.components.set(PointLightComponent(
                    color: spec.color,
                    intensity: spec.intensity * pulse,
                    attenuationRadius: spec.radius))
            }
            // Spot intensities chase on the same beat, offset
            // per head so pools breathe instead of blinking.
            for (index, head) in movingHeads.enumerated()
            where index < min(4, ClubScene.movingHeadRig.count) {
                let spec = ClubScene.movingHeadRig[index]
                let pulse: Float = (fxStep + index) % 2 == 0
                    ? 1.22 : 0.78
                head.components.set(SpotLightComponent(
                    color: spec.color,
                    intensity: spec.intensity * pulse,
                    innerAngleInDegrees: 17,
                    outerAngleInDegrees: 31,
                    attenuationRadius: 17))
            }
            // Stage uplights breathe on the same beat,
            // colour follows the slow back layer cycle.
            for (index, up) in stageUps.enumerated()
            where index < ClubScene.stageUpRig.count {
                let spec = ClubScene.stageUpRig[index]
                let pulse: Float = (fxStep + index) % 2 == 0
                    ? 1.15 : 0.85
                up.components.set(SpotLightComponent(
                    color: layerColour(
                        offset: Float(index) * 1.0),
                    intensity: spec.intensity * pulse,
                    innerAngleInDegrees: 24,
                    outerAngleInDegrees: 42,
                    attenuationRadius: 13))
            }
        }
    }

    private func setUnlitColor(_ color: UIColor, in entity: Entity) {
        if let model = entity as? ModelEntity {
            model.model?.materials = [UnlitMaterial(color: color)]
        }
        for child in entity.children {
            setUnlitColor(color, in: child)
        }
    }

    /// Third person camera: orbit behind the player, clamped
    /// inside the room shell and above the floor at all times.
    /// Near a wall the clamp shortens the shot instead of
    /// clipping through into the void.
    private func updateCamera() {
        guard let camera else { return }
        // Creator preview moves in close so the look fills
        // the top half of the screen above the sheet.
        let layout = currentLayout
        if isDriving {
            // Chase camera: eases in behind the car and
            // looks ahead of the nose. Drag still orbits,
            // then the follow pulls it back behind.
            let desiredYaw = -playerCar.heading - .pi / 2
            var delta = desiredYaw - cameraYaw
            while delta > .pi { delta -= 2 * .pi }
            while delta < -.pi { delta += 2 * .pi }
            cameraYaw += delta * 0.045
            cameraPitch += (0.34 - cameraPitch) * 0.05
        }
        let distance = previewMode ? Float(3.4)
            : isDriving ? Float(11.5) : layout.cameraDistance
        let pitch = previewMode ? Float(0.22) : cameraPitch
        let targetY: Float = previewMode ? 1.15 : 1.45
        let lookAhead = isDriving
            ? playerCar.forward * 2.2 : SIMD3<Float>.zero
        let target = SIMD3<Float>(
            playerPosition.x + lookAhead.x, targetY,
            playerPosition.z + lookAhead.z)
        let offset = SIMD3<Float>(
            sin(cameraYaw) * cos(pitch),
            sin(pitch),
            cos(cameraYaw) * cos(pitch)) * distance
        var position = target + offset
        position.x = min(max(position.x, layout.cameraMinX),
                         layout.cameraMaxX)
        position.z = min(max(position.z, layout.cameraMinZ),
                         layout.cameraMaxZ)
        position.y = min(max(position.y, layout.cameraMinY),
                         layout.cameraMaxY)
        camera.position = position
        camera.look(at: target, from: position, relativeTo: nil)
    }

    private func nearestNPC() -> NPC? {
        if currentVenue == .club {
            return NPCData.all.min { a, b in
                let aPos = npcBrains[a.id]?.position ?? a.homePosition
                let bPos = npcBrains[b.id]?.position ?? b.homePosition
                return simd_distance(aPos, playerPosition)
                    < simd_distance(bPos, playerPosition)
            }
        }
        let placements = currentLayout.npcPlacements
        return placements.map(\.npc).min { a, b in
            let aPos = venueNPCBrains[a.id]?.position ?? a.homePosition
            let bPos = venueNPCBrains[b.id]?.position ?? b.homePosition
            return simd_distance(aPos, playerPosition)
                < simd_distance(bPos, playerPosition)
        }
    }

    private func updateNearestNPC() {
        guard let npc = nearestNPC() else { return }
        if nearestNPCName != npc.name {
            nearestNPCName = npc.name
        }
        let stage = relationshipState(for: npc.id).stage.rawValue
        if nearestStage != stage {
            nearestStage = stage
        }
    }

    /// Animation LOD for the crowd, checked four times
    /// a second: full speed near the player, slowed at
    /// mid distance, paused across the room or outside
    /// the club. People stay visible, only their
    /// skeleton updates are budgeted.
    private func updateCrowdThrottle() {
        guard elapsed >= nextCrowdThrottleAt else { return }
        nextCrowdThrottleAt = elapsed + 0.25
        for entry in crowdControllers {
            if currentVenue != .club {
                entry.controller.speed = 0
                continue
            }
            let distance = simd_distance(
                entry.holder.position, playerPosition)
            if distance < 14 {
                entry.controller.speed = entry.baseSpeed
            } else if distance < 24 {
                entry.controller.speed = entry.baseSpeed * 0.55
            } else {
                entry.controller.speed = 0
            }
        }
    }

    private func updateFrameCounter(now: CFTimeInterval) {
        frameCounter += 1
        let window = now - fpsWindowStart
        if window >= 0.5 {
            framesPerSecond = Int((Double(frameCounter) / window).rounded())
            frameCounter = 0
            fpsWindowStart = now
        }
    }
}

// MARK: - Phase 2 venue switching

extension GameViewModel {

    /// Door prompt button. Enters the nearby door
    /// destination at its inside-door spawn.
    func enterNearbyDoor() {
        guard let door = nearbyDoor else { return }
        switchVenue(to: door.destination,
                    spawn: door.spawn, spawnYaw: door.spawnYaw)
    }

    /// Venue menu entry for testing. Spawns at the venue
    /// door facing into the room, same as walking in.
    func switchVenueFromMenu(_ venue: Venue) {
        let layout = VenueLayout.layout(for: venue)
        switchVenue(to: venue, spawn: layout.spawn,
                    spawnYaw: layout.spawnYaw)
    }

    /// Loads the destination venue USDZ on first switch
    /// and caches it, procedural fallback room if the
    /// file is missing, then teleports the player to the
    /// door spawn. Movement freezes behind the loading
    /// HUD while the file loads. Club needs no load: its
    /// procedural and USDZ rooms already exist.
    func switchVenue(to venue: Venue,
                     spawn: SIMD3<Float>, spawnYaw: Float) {
        guard !isSwitchingVenue, !previewMode,
              let root = sceneRoot else { return }
        if isDriving {
            showJobBanner("Park and get out of the car first.")
            return
        }
        if venue == currentVenue {
            // Menu tap on the current venue: back to its
            // door spawn, no reload.
            if isSeated {
                isSeated = false
                seatedSeat = nil
            }
            teleportPlayer(to: spawn, yaw: spawnYaw)
            return
        }
        isSwitchingVenue = true
        venueLoadingText = "Loading \(venue.displayName)"
        nearbyDoorLabel = ""
        nearbyDoor = nil
        nearbySeatLabel = ""
        stickVector = .zero
        showChat = false
        if isSeated {
            isSeated = false
            seatedSeat = nil
        }
        if bottleRouteActive {
            // Bottle route checkpoints and the carried
            // sign belong to the club.
            cancelBottleRoute()
        }
        danceEndsAt = -1

        Task { @MainActor in
            var note = ""
            // Free the venue being left before loading the
            // next one. Only one venue mesh lives in
            // memory at a time, plus the club home scene.
            // Every venue reloads from its bundle file on
            // entry, so no content is deleted.
            for (heldVenue, holder) in Array(venueHolders) {
                if heldVenue != venue {
                    holder.removeFromParent()
                    venueHolders[heldVenue] = nil
                }
            }
            cityEnvironment.invalidateVenueCache()
            RooftopFire.uninstall()
            if venue != .street && streetSystemsLoaded {
                traffic.unload()
                playerCar.unload()
                streetSystemsLoaded = false
            }
            if venue != .club && venueHolders[venue] == nil {
                let layout = VenueLayout.layout(for: venue)
                if let model = await AssetLoader.load(
                    named: venue.assetName) {
                    let loaded = AssetLoader.makeVenueHolder(
                        from: model, venue: venue)
                    RenderPolish.polishLoadedAsset(
                        loaded.holder, venue: venue)
                    loaded.holder.isEnabled = false
                    root.addChild(loaded.holder)
                    venueHolders[venue] = loaded.holder
                    if venue == .street {
                        cityEnvironment.applyTimeOfDay(
                            to: loaded.holder)
                    }
                    if venue == .rooftop {
                        RooftopFire.install(on: loaded.holder)
                    }
                    note = loaded.boundsNote
                } else {
                    let fallback = VenueScene.makeFallbackRoom(
                        layout: layout)
                    fallback.isEnabled = false
                    root.addChild(fallback)
                    venueHolders[venue] = fallback
                    if venue == .rooftop {
                        RooftopFire.install(on: fallback)
                    }
                    note = "\(venue.assetName) missing, fallback room"
                }
            }

            if venue == .street && !streetSystemsLoaded {
                venueLoadingText = "Loading traffic"
                await traffic.loadIfNeeded()
                venueLoadingText = "Loading cars"
                await playerCar.loadIfNeeded()
                streetSystemsLoaded = true
            }
            currentVenue = venue
            // Door markers move with the venue
            doorMarkerGroup?.removeFromParent()
            let markers = VenueScene.makeDoorMarkers(
                layout: currentLayout)
            root.addChild(markers)
            doorMarkerGroup = markers
            if let venueLights {
                VenueScene.placeVenueLights(
                    venueLights, layout: currentLayout)
            }
            applyVenueVisibility()
            teleportPlayer(to: spawn, yaw: spawnYaw)
            loadVenueNPCVisuals(for: venue)
            if !note.isEmpty {
                assetStatus = note
            }
            venueLoadingText = ""
            isSwitchingVenue = false
            updateNearestNPC()
        }
    }

    private func teleportPlayer(to spawn: SIMD3<Float>, yaw: Float) {
        playerPosition = currentLayout.resolve(
            spawn,
            extraColliders: currentVenue == .street
                ? streetExtraColliders() : [])
        playerYaw = yaw
        // Camera behind the player, facing the way they face
        cameraYaw = yaw + .pi
        stickVector = .zero
        playerRig.root.position = playerPosition
        playerRig.root.orientation = simd_quatf(
            angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        playerMarker?.position = SIMD3<Float>(
            playerPosition.x, 0.06, playerPosition.z)
        updateCamera()
    }

    /// One visibility rule for every venue switch and for
    /// assets that finish loading after a switch. Club
    /// crowd, tiles, moving heads, signs, props, club lights and
    /// club cast show only in the club. Venue holders and
    /// venue cast show only in their venue. Venue lights
    /// show only outside the club.
    func applyVenueVisibility() {
        let inClub = currentVenue == .club
        proceduralClub?.isEnabled = inClub && !clubUSDZLoaded
        blenderClub?.isEnabled = inClub && clubUSDZLoaded
        for tile in tiles {
            tile.isEnabled = inClub && !clubUSDZLoaded
        }
        for group in clubTileGroups { group.isEnabled = inClub }
        for head in movingHeads { head.isEnabled = inClub }
        for pool in goboPools { pool.isEnabled = inClub }
        mirrorBall?.isEnabled = inClub && !clubUSDZLoaded
        for light in clubLights { light.isEnabled = inClub }
        for up in stageUps { up.isEnabled = inClub }
        for glow in platformGlows { glow.isEnabled = inClub }
        for halo in ledHalos { halo.isEnabled = inClub }
        for streak in reflections { streak.isEnabled = inClub }
        for panel in strobes { panel.isEnabled = inClub }
        for panel in blinders { panel.isEnabled = inClub }
        for entity in crowdEntities { entity.isEnabled = inClub }
        // Crowd controllers start on load and the
        // distance throttle pauses them outside the
        // club. Restarting here would resync everyone.
        for entity in clubPropEntities { entity.isEnabled = inClub }
        for sign in signEntities.values { sign.isEnabled = inClub }
        for brain in npcBrains.values {
            brain.rig.root.isEnabled = inClub
        }
        checkpointMarker?.isEnabled = inClub && bottleRouteActive
        venueLights?.isEnabled = !inClub
            && currentVenue != .street
            && currentVenue != .rooftop
        traffic.root.isEnabled = currentVenue == .street
        playerCar.root.isEnabled = currentVenue == .street
        for (venue, holder) in venueHolders {
            holder.isEnabled = venue == currentVenue
        }
        for (npcID, brain) in venueNPCBrains {
            brain.rig.root.isEnabled =
                venueNPCVenue[npcID] == currentVenue
        }
    }

    /// Loads idle and walk clips for a venue cast on first
    /// entry. Capsules show until files land. Each NPC
    /// loads its own instances, same rule as the club cast.
    private func loadVenueNPCVisuals(for venue: Venue) {
        let layout = VenueLayout.layout(for: venue)
        // Only the current venue cast is resident.
        // Leaving frees every other venue cast back to
        // capsules; entry streams idle first, then
        // walk and dance behind gameplay.
        for (npcID, brain) in venueNPCBrains
        where venueNPCVenue[npcID] != venue {
            brain.rig.unloadClips()
            loadedVenueNPCIDs.remove(npcID)
        }
        Task { @MainActor in
            for placement in layout.npcPlacements {
                let npc = placement.npc
                guard !loadedVenueNPCIDs.contains(npc.id),
                      !loadingVenueNPCIDs.contains(npc.id),
                      let brain = venueNPCBrains[npc.id]
                else { continue }
                loadingVenueNPCIDs.insert(npc.id)
                if let entity = await AssetLoader.load(
                    named: "npc-\(npc.model.rawValue)-idle") {
                    brain.rig.installClip(.idle, entity: entity,
                                          heightScale: placement.scale)
                    brain.rig.show(.idle)
                    loadedVenueNPCIDs.insert(npc.id)
                }
                loadingVenueNPCIDs.remove(npc.id)
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
            try? await Task.sleep(nanoseconds: 400_000_000)
            for placement in layout.npcPlacements {
                let npc = placement.npc
                guard currentVenue == venue,
                      let brain = venueNPCBrains[npc.id]
                else { continue }
                if let entity = await AssetLoader.load(
                    named: "npc-\(npc.model.rawValue)-walk") {
                    brain.rig.installClip(.walk, entity: entity,
                                          heightScale: placement.scale)
                }
                try? await Task.sleep(nanoseconds: 150_000_000)
                // Dance is on demand here too, loaded by
                // startDance and freed on venue exit.
            }
        }
    }

    /// Simple per venue NPC state: wander placements loop
    /// their waypoints with idle pauses, idle placements
    /// stand at their spot, the chat NPC stops and faces
    /// the player. Movement resolves against the current
    /// venue bounds and obstacles. Club brains do not run
    /// outside the club and resume on return.
    private func updateVenueNPCs(dt: Float) {
        let layout = currentLayout
        let playerDancing = elapsed < danceEndsAt
        for placement in layout.npcPlacements {
            let npc = placement.npc
            guard var brain = venueNPCBrains[npc.id] else { continue }
            let inChat = showChat && chatNPC.id == npc.id

            if inChat {
                brain.walking = false
                let toPlayer = playerPosition - brain.position
                brain.yaw = atan2(toPlayer.x, toPlayer.z)
                brain.rig.show(npc.carriesSign
                    ? .signWalk : .idle)
            } else if playerDancing && !npc.carriesSign {
                brain.walking = false
                brain.rig.show(.dance)
            } else if placement.behaviour == .wander,
                      !placement.waypoints.isEmpty {
                if brain.walking {
                    let target = placement.waypoints[
                        brain.waypointIndex % placement.waypoints.count]
                    while brain.pathIndex < brain.path.count - 1
                        && simd_distance(
                            brain.path[brain.pathIndex],
                            brain.position) < 0.4 {
                        brain.pathIndex += 1
                    }
                    let stepTarget = brain.pathIndex
                        < brain.path.count
                        ? brain.path[brain.pathIndex] : target
                    let toTarget = target - brain.position
                    let distance = simd_length(
                        SIMD2<Float>(toTarget.x, toTarget.z))
                    if distance < 0.4 {
                        brain.walking = false
                        brain.waypointIndex += 1
                        brain.pauseUntil = elapsed
                            + Float.random(in: 2...6)
                        brain.rig.show(.idle)
                    } else {
                        let people = peoplePositions(
                            excludingNPC: npc.id,
                            includePlayer: true)
                        let toStep = stepTarget - brain.position
                        let stepLength = simd_length(
                            SIMD2<Float>(toStep.x, toStep.z))
                        let direction = stepLength < 1.2
                            ? toStep / max(stepLength, 0.001)
                            : layout.steer(
                                from: brain.position,
                                toward: stepTarget,
                                people: people)
                        brain.position = layout.move(
                            from: brain.position,
                            delta: direction * 1.2 * dt,
                            people: people,
                            extraColliders:
                                currentVenue == .street
                                ? streetExtraColliders() : [])
                        brain.yaw = atan2(direction.x, direction.z)
                        brain.rig.show(.walk)
                    }
                } else {
                    brain.rig.show(.idle)
                    if elapsed >= brain.pauseUntil {
                        brain.walking = true
                        let target = placement.waypoints[
                            brain.waypointIndex
                                % placement.waypoints.count]
                        brain.path = layout.path(
                            from: brain.position, to: target)
                        brain.pathIndex = 0
                    }
                }
            } else {
                brain.walking = false
                brain.rig.show(.idle)
            }

            var bob: Float = 0
            if !brain.rig.hasClipForState && !brain.walking {
                bob = abs(sin(elapsed * 2.2
                    + Float(brain.waypointIndex))) * 0.05
            }
            brain.rig.root.position = SIMD3<Float>(
                brain.position.x,
                layout.groundHeight(at: brain.position) + bob,
                brain.position.z)
            brain.rig.root.orientation = simd_quatf(
                angle: brain.yaw, axis: SIMD3<Float>(0, 1, 0))
            venueNPCBrains[npc.id] = brain
        }
    }
}

// MARK: - Phase 3 creator, wallet, shop and jobs

extension GameViewModel {

    // MARK: Appearance

    /// Recolours the player model from the current
    /// appearance. Safe before assets load: the capsule is
    /// tinted, and the USDZ player is tinted on install.
    func applyAppearanceTint() {
        AppearanceTint.apply(
            appearance, to: playerRig.root,
            originalMaterials: &tintOriginalMaterials,
            originalHairScales: &tintOriginalHairScales)
    }

    /// Creator preview: show a draft look live without
    /// saving it. Gender swaps the base model too.
    func previewAppearance(_ draft: PlayerAppearance) {
        appearance = draft
        if playerGender != draft.gender {
            playerGender = draft.gender
            applyPlayerVisual()
        }
        applyAppearanceTint()
    }

    /// Creator Apply: save the look and keep showing it.
    func applyAppearance(_ newAppearance: PlayerAppearance) {
        previewAppearance(newAppearance)
        PlayerStore.saveAppearance(appearance)
    }

    /// Creator closed without Apply: back to the saved look.
    func revertAppearance(to saved: PlayerAppearance) {
        previewAppearance(saved)
    }

    /// Creator sheet open or closed. Preview stands the
    /// player up, stops any dance and locks movement.
    func setPreviewMode(_ on: Bool) {
        previewMode = on
        if on {
            if isSeated { standUp() }
            danceEndsAt = -1
            stickVector = .zero
        }
    }

    // MARK: Wallet

    /// Adds coins and logs the movement.
    func earnCoins(_ amount: Int, label: String) {
        guard amount > 0 else { return }
        coins += amount
        recordTransaction(label: label, amount: amount)
    }

    /// Spends coins when the balance covers it. Returns
    /// false and changes nothing when it does not.
    @discardableResult
    func spendCoins(_ amount: Int, label: String) -> Bool {
        guard amount >= 0, coins >= amount else { return false }
        coins -= amount
        recordTransaction(label: label, amount: -amount)
        return true
    }

    private func recordTransaction(label: String, amount: Int) {
        transactions.insert(
            WalletTransaction(label: label, amount: amount), at: 0)
        transactions = Array(
            transactions.prefix(PlayerStore.transactionLogLimit))
        PlayerStore.saveWallet(coins: coins, transactions: transactions)
    }

    // MARK: Shop and inventory

    func isOwned(_ itemID: String) -> Bool {
        ownedItemIDs.contains(itemID)
    }

    /// True when this outfit or shoe colourway is owned
    /// and can be worn from the creator.
    func isColourwayOwned(kind: ShopItemKind,
                          colourwayID: String) -> Bool {
        isOwned("\(kind.rawValue)-\(colourwayID)")
    }

    func isEquipped(_ item: ShopItem) -> Bool {
        switch item.kind {
        case .outfit:
            return appearance.outfitColourwayID == item.colourwayID
        case .shoes:
            return appearance.shoeColourID == item.colourwayID
        case .ring:
            return equippedRingID == item.id
        }
    }

    /// Buys an item and equips it. Returns a plain message
    /// for the shop sheet, success or the reason it failed.
    func buyItem(_ item: ShopItem) -> String {
        if isOwned(item.id) {
            return "\(item.name) is already owned."
        }
        guard spendCoins(item.price, label: "Bought \(item.name)") else {
            return "Not enough coins. \(item.name) costs \(item.price), you have \(coins)."
        }
        ownedItemIDs.insert(item.id)
        PlayerStore.saveOwnedItemIDs(ownedItemIDs)
        equipItem(item)
        return "Bought and equipped \(item.name)."
    }

    /// Equips an owned item. Outfits and shoes update the
    /// appearance and tint. Rings record the carried ring
    /// for the later proposal flow. Returns false when the
    /// item is not owned.
    @discardableResult
    func equipItem(_ item: ShopItem) -> Bool {
        guard isOwned(item.id) else { return false }
        switch item.kind {
        case .outfit:
            guard let colourwayID = item.colourwayID else { return false }
            var updated = appearance
            updated.outfitColourwayID = colourwayID
            applyAppearance(updated)
        case .shoes:
            guard let colourwayID = item.colourwayID else { return false }
            var updated = appearance
            updated.shoeColourID = colourwayID
            applyAppearance(updated)
        case .ring:
            equippedRingID = item.id
            PlayerStore.saveEquippedRingID(item.id)
        }
        return true
    }

    // MARK: Jobs

    func progress(for kind: JobKind) -> JobProgress {
        jobProgress[kind.rawValue] ?? JobProgress()
    }

    /// Seconds left on this job cooldown, 0 when ready.
    func jobCooldownRemaining(_ kind: JobKind) -> TimeInterval {
        guard let last = progress(for: kind).lastCompletedAt else {
            return 0
        }
        let readyAt = last.addingTimeInterval(kind.cooldownSeconds)
        return max(0, readyAt.timeIntervalSinceNow)
    }

    /// Pays a finished job, records progress and starts the
    /// cooldown. Reward is base plus bonus scaled by score.
    /// Returns coins paid, 0 when still on cooldown, which
    /// also stops a double tap paying twice.
    @discardableResult
    func completeJob(_ kind: JobKind, score: Int, maxScore: Int) -> Int {
        guard currentVenue == .club,
              jobCooldownRemaining(kind) <= 0 else { return 0 }
        let fraction = maxScore > 0
            ? min(max(Double(score) / Double(maxScore), 0), 1) : 0
        let reward = kind.baseReward
            + Int((Double(kind.bonusReward) * fraction).rounded())
        var record = progress(for: kind)
        record.completions += 1
        record.totalEarned += reward
        record.bestScore = max(record.bestScore, score)
        record.lastCompletedAt = Date()
        jobProgress[kind.rawValue] = record
        PlayerStore.saveJobProgress(jobProgress)
        earnCoins(reward, label: kind.title)
        return reward
    }

    /// Contextual job for the Job button, from the zone the
    /// player is standing in. Updated only on change so the
    /// HUD does not rerender every frame.
    func updateNearbyJob() {
        guard currentVenue == .club else {
            if nearbyJob != nil { nearbyJob = nil }
            return
        }
        let zones: [(JobKind, ClubLayout.JobZone)] = [
            (.dj, ClubLayout.djJobZone),
            (.bartender, ClubLayout.barJobZone),
            (.bottleService, ClubLayout.bottleJobZone)
        ]
        var found: JobKind?
        for (kind, zone) in zones {
            let d = simd_distance(
                SIMD2<Float>(zone.anchor.x, zone.anchor.z),
                SIMD2<Float>(playerPosition.x, playerPosition.z))
            if d <= zone.radius {
                found = kind
                break
            }
        }
        if found != nearbyJob {
            nearbyJob = found
        }
    }

    // MARK: Bottle service route

    /// Starts the sign route from the VIP tables. The
    /// player carries the club sign and follows the gold
    /// checkpoint ring. Returns false when on cooldown or
    /// a route is already running.
    @discardableResult
    func startBottleRoute() -> Bool {
        guard currentVenue == .club, !bottleRouteActive,
              jobCooldownRemaining(.bottleService) <= 0 else {
            return false
        }
        bottleRouteActive = true
        bottleCheckpointIndex = 0
        bottleRouteStartedAt = elapsed
        if isSeated { standUp() }
        if playerRig.root.findEntity(named: "clubSign") == nil {
            playerRig.root.addChild(makeClubSign(index: 2))
        }
        showCheckpoint()
        showJobBanner("Bottle service started. Follow the gold ring.")
        return true
    }

    func cancelBottleRoute() {
        guard bottleRouteActive else { return }
        endBottleRoute()
        showJobBanner("Bottle service cancelled. No pay.")
    }

    private func showCheckpoint() {
        let route = ClubLayout.bottleRoute
        guard bottleCheckpointIndex < route.count else { return }
        let checkpoint = route[bottleCheckpointIndex]
        bottleCheckpointLabel = checkpoint.label
        checkpointMarker?.position = SIMD3<Float>(
            checkpoint.position.x, 0.05, checkpoint.position.z)
        checkpointMarker?.isEnabled = true
    }

    private func endBottleRoute() {
        bottleRouteActive = false
        checkpointMarker?.isEnabled = false
        playerRig.root.findEntity(named: "clubSign")?
            .removeFromParent()
    }

    /// Per frame route check: distance readout, checkpoint
    /// reached, finish pays with a time bonus. Full bonus
    /// at 45 seconds or faster, none at 105 seconds.
    func updateBottleRoute() {
        guard bottleRouteActive else { return }
        let route = ClubLayout.bottleRoute
        guard bottleCheckpointIndex < route.count else { return }
        if let marker = checkpointMarker {
            let pulse = 1 + sin(elapsed * 4) * 0.15
            marker.scale = SIMD3<Float>(pulse, 0.05, pulse)
        }
        let target = route[bottleCheckpointIndex].position
        let distance = simd_distance(
            SIMD2<Float>(target.x, target.z),
            SIMD2<Float>(playerPosition.x, playerPosition.z))
        let rounded = Int(distance.rounded())
        if rounded != bottleCheckpointDistance {
            bottleCheckpointDistance = rounded
        }
        guard distance < 1.7 else { return }
        bottleCheckpointIndex += 1
        if bottleCheckpointIndex < route.count {
            showCheckpoint()
            showJobBanner(
                "Checkpoint \(bottleCheckpointIndex) of \(route.count). Next: \(bottleCheckpointLabel).")
            return
        }
        let seconds = elapsed - bottleRouteStartedAt
        let bonusFraction = min(max((105 - seconds) / 60, 0), 1)
        let score = Int((bonusFraction * 100).rounded())
        endBottleRoute()
        let reward = completeJob(.bottleService, score: score,
                                 maxScore: 100)
        showJobBanner(
            "Bottle service done in \(Int(seconds.rounded())) seconds. Earned \(reward) coins.")
    }

    private func showJobBanner(_ text: String) {
        jobBanner = text
        jobBannerEndsAt = elapsed + 6
    }
}

// MARK: - Car ownership and driving

extension GameViewModel {

    var activeCarKind: PlayerCarKind? { playerCar.activeKind }

    func ownsCar(_ kind: PlayerCarKind) -> Bool {
        playerCar.owns(kind)
    }

    /// Street dynamic colliders for walking and NPCs:
    /// moving traffic plus showroom and owned cars.
    func streetExtraColliders() -> [Collider] {
        traffic.dynamicColliders + playerCar.colliders()
    }

    /// Buy from the dealership sheet. Wallet first,
    /// then delivery to the Velvet Auto bay.
    func buyCar(_ kind: PlayerCarKind) -> String {
        if ownsCar(kind) {
            return deliverCar(kind)
        }
        guard spendCoins(kind.price,
                         label: "Bought \(kind.title)") else {
            return "Not enough coins. \(kind.title) costs "
                + "\(kind.price), you have \(coins). "
                + "Club jobs pay 50 to 240 a shift."
        }
        playerCar.recordPurchase(kind)
        ownedCarName = kind.title
        Task { @MainActor in
            await playerCar.reloadOwnedCar()
        }
        showJobBanner(
            "\(kind.title) delivered to the Velvet Auto bay, "
            + "east end of the street. Walk up and tap Enter Car.")
        return "Bought \(kind.title). It is waiting at the "
            + "Velvet Auto bay at the east end, gold ring "
            + "under it."
    }

    /// Bring an owned car back to the delivery bay.
    /// Refused while driving another car.
    func deliverCar(_ kind: PlayerCarKind) -> String {
        guard ownsCar(kind) else {
            return "You do not own the \(kind.title) yet."
        }
        guard !isDriving else {
            return "Park and get out first."
        }
        playerCar.deliver(kind)
        ownedCarName = kind.title
        Task { @MainActor in
            await playerCar.reloadOwnedCar()
        }
        return "\(kind.title) is at the Velvet Auto bay, "
            + "east end of the street."
    }

    /// Enter Car prompt when standing by the owned car,
    /// View prompt by a showroom car. Street only.
    func updateCarPrompts() {
        guard currentVenue == .street, !isSeated,
              !previewMode, !isSwitchingVenue else {
            if !nearbyCarLabel.isEmpty { nearbyCarLabel = "" }
            if nearbyShowroomKind != nil {
                nearbyShowroomKind = nil
            }
            return
        }
        let label = playerCar.isNearOwnedCar(playerPosition)
            ? "Enter Car" : ""
        if label != nearbyCarLabel { nearbyCarLabel = label }
        let showroom = label.isEmpty
            ? playerCar.nearbyDisplayCar(to: playerPosition)
            : nil
        if showroom != nearbyShowroomKind {
            nearbyShowroomKind = showroom
        }
    }

    func enterCar() {
        guard currentVenue == .street, !isDriving,
              playerCar.activeKind != nil,
              playerCar.isNearOwnedCar(playerPosition)
        else { return }
        if isSeated { standUp() }
        isDriving = true
        danceEndsAt = -1
        stickVector = .zero
        driveThrottle = 0
        driveBrake = 0
        driveSteerButtons = 0
        nearbyCarLabel = ""
        nearbyShowroomKind = nil
        nearbyDoorLabel = ""
        nearbyDoor = nil
        nearbySeatLabel = ""
        playerPosition = playerCar.position
        playerYaw = playerCar.driverYaw
        cameraYaw = -playerCar.heading - .pi / 2
        cameraPitch = 0.34
        showJobBanner(
            "Driving \(ownedCarName). Gas, brake and "
            + "steering on screen, horn and lights too.")
    }

    /// Park and get out. Only at a standstill, lands
    /// beside the driver door on open floor.
    func exitCar() {
        guard isDriving else { return }
        guard abs(playerCar.speed) < 0.5 else {
            showJobBanner("Stop the car before getting out.")
            return
        }
        playerCar.park()
        isDriving = false
        driveThrottle = 0
        driveBrake = 0
        driveSteerButtons = 0
        stickVector = .zero
        drivingSpeedKmh = 0
        drivingGear = "P"
        var landed: SIMD3<Float>?
        for candidate in playerCar.exitCandidates {
            let resolved = currentLayout.resolve(
                candidate, people: peoplePositions(),
                extraColliders: streetExtraColliders())
            if simd_distance(resolved, candidate) < 0.2 {
                landed = resolved
                break
            }
        }
        playerPosition = landed ?? currentLayout.resolve(
            playerCar.exitCandidates[0],
            people: peoplePositions(),
            extraColliders: streetExtraColliders())
        playerYaw = playerCar.driverYaw
        playerRig.show(.idle)
        showJobBanner(
            "Parked. \(ownedCarName) stays here, gold ring "
            + "under it.")
    }

    func honkCar() {
        guard isDriving else { return }
        cityAudio.honk(volume: 1)
    }

    func toggleHeadlights() {
        guard isDriving else { return }
        headlightsOn.toggle()
        playerCar.headlightsOn = headlightsOn
        playerCar.applyHeadlights()
    }

    /// Driving frame: pedals and steering in, physics
    /// and collision in PlayerCarSystem, player seated
    /// in the cabin, HUD speed and gear out. Traffic
    /// already brakes for playerPosition, which is the
    /// car centre while driving.
    func updateDriving(dt: Float) {
        nearbySeatLabel = ""
        nearbyDoorLabel = ""
        nearbyDoor = nil
        // Thumbstick steers, pedals drive. Stick up is
        // gas and stick down is brake as a fallback.
        let steer = max(-1, min(1,
            stickVector.x + driveSteerButtons))
        let throttle = max(driveThrottle,
                           max(0, -stickVector.y))
        let brake = max(driveBrake,
                        max(0, stickVector.y))
        let collided = playerCar.updateDriving(
            dt: dt, throttle: throttle, brake: brake,
            steer: steer, layout: currentLayout,
            people: peoplePositions(),
            trafficColliders: traffic.dynamicColliders)
        if collided && abs(playerCar.speed) < 0.1 {
            showJobBanner(
                "Blocked. Reverse out or steer around.")
        }
        playerPosition = playerCar.position
        playerYaw = playerCar.driverYaw
        let kmh = Int((abs(playerCar.speed) * 3.6).rounded())
        if kmh != drivingSpeedKmh { drivingSpeedKmh = kmh }
        let gear = playerCar.speed < -0.2 ? "R"
            : playerCar.speed > 0.2 ? "D" : "N"
        if gear != drivingGear { drivingGear = gear }
        playerRig.show(.sit)
        playerRig.root.position = playerCar.driverSeatPosition
        playerRig.root.orientation = simd_quatf(
            angle: playerYaw, axis: SIMD3<Float>(0, 1, 0))
        playerMarker?.position = SIMD3<Float>(
            playerPosition.x, 0.06, playerPosition.z)
        // Persist the parked spot as we go, cheap and
        // only while the car actually moves.
        if abs(playerCar.speed) > 0.2 {
            if elapsed >= nextCarSaveAt {
                nextCarSaveAt = elapsed + 2
                playerCar.save()
            }
        }
    }
}
