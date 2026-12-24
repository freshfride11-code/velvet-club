//
//  GameViewModel.swift
//  Velvet Club
//
//  Owns the scene entities and the per-frame update loop.
//  Movement, camera orbit, NPC wander and dance, animated
//  dance floor tiles and light beams, nearest NPC tracking
//  and local chat state all live here. Chat runs the Phase 4 local NPC engine.
//  Phase 2 venues: VenueLayout holds bounds, obstacles, seats,
//  doors, spawn and NPC placements per venue. Switching loads
//  that venue USDZ once and caches it, hides club crowd, tiles,
//  beams, signs, props and club cast outside the club, and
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

    /// Installs loaded clip entities. Returns false when no
    /// file loaded, so the caller keeps the capsule.
    func install(_ visual: AssetLoader.CharacterVisual,
                 heightScale: Float) -> Bool {
        guard visual.hasAny else { return false }
        for child in Array(root.children) where child.name != "clubSign" {
            child.removeFromParent()
        }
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

    /// World position of the right hand joint in the active
    /// clip holder, if the skeleton exposes a named hand node.
    /// Sign carriers grip the pole there. Falls back to nil and
    /// the caller uses a fixed offset beside the body.
    func rightHandWorldPosition() -> SIMD3<Float>? {
        guard let state, let holder = holders[state] else { return nil }
        var found: Entity?
        func walk(_ entity: Entity) {
            if found != nil { return }
            let name = entity.name.lowercased()
            if name.contains("righthand") || name.contains("hand_r")
                || name.contains("right_hand") {
                found = entity
                return
            }
            for child in entity.children { walk(child) }
        }
        walk(holder)
        return found?.position(relativeTo: nil)
    }

    func installCapsule(_ capsule: Entity) {
        capsule.name = "capsuleVisual"
        root.addChild(capsule)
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
    private var citySky: Entity?
    private var crowdEntities: [Entity] = []
    private var clubPropEntities: [Entity] = []
    private var nearbyDoor: VenueLayout.Door?
    private var isSwitchingVenue = false

    private struct VenueNPCBrain {
        var placement: VenueLayout.NPCPlacement
        var rig = CharacterRig()
        var position: SIMD3<Float>
        var yaw: Float
        var waypointIndex = 0
        var pauseUntil: Float = 0
        var walking = false
    }
    private var venueNPCBrains: [String: VenueNPCBrain] = [:]
    private var venueNPCVenue: [String: Venue] = [:]
    private var loadedVenueNPCIDs: Set<String> = []
    private var loadingVenueNPCIDs: Set<String> = []

    // Animated effects collected by name after scene build
    private var tiles: [ModelEntity] = []
    private var beams: [Entity] = []
    private var clubLights: [Entity] = []
    private var mirrorBall: Entity?
    private var clubTileGroups: [Entity] = []
    private var clubBeamGroups: [Entity] = []
    private var crowdCount = 0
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
        let root = ClubScene.build()
        sceneRoot = root
        proceduralClub = root.findEntity(named: "proceduralClub")
        collectEffects(in: root)

        // Venue lights and club door markers. Both toggle
        // per venue in applyVenueVisibility.
        let lights = VenueScene.makeVenueLights()
        root.addChild(lights)
        venueLights = lights
        let sky = VenueScene.makeSky()
        root.addChild(sky)
        citySky = sky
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

        let cameraEntity = Entity()
        var cameraComponent = PerspectiveCameraComponent()
        cameraComponent.fieldOfViewInDegrees = 62
        cameraComponent.near = 0.08
        cameraComponent.far = 700
        cameraEntity.components.set(cameraComponent)
        root.addChild(cameraEntity)
        camera = cameraEntity

        applyVenueVisibility()
        updateCamera()
        updateNearestNPC()
        loadBlenderAssets()
        return root
    }

    /// Glowing bottle-service sign carried by two NPCs as they
    /// walk the room. Pole and board, attached to the NPC root
    /// so it travels and turns with them.
    private func makeClubSign(index: Int) -> Entity {
        let sign = Entity()
        sign.name = "clubSign"
        let pole = ModelEntity(
            mesh: .generateBox(size: SIMD3<Float>(0.05, 1.5, 0.05)),
            materials: [SimpleMaterial(
                color: UIColor(white: 0.75, alpha: 1),
                roughness: 0.4, isMetallic: true)])
        pole.position = SIMD3<Float>(0.55, 1.55, 0)
        sign.addChild(pole)
        let board = ModelEntity(
            mesh: .generateBox(size: SIMD3<Float>(0.95, 0.55, 0.06)),
            materials: [UnlitMaterial(
                color: ClubScene.fxPalette[index % ClubScene.fxPalette.count])])
        board.position = SIMD3<Float>(0.55, 2.45, 0)
        sign.addChild(board)
        let stripe = ModelEntity(
            mesh: .generateBox(size: SIMD3<Float>(0.8, 0.12, 0.07)),
            materials: [UnlitMaterial(color: .white)])
        stripe.position = SIMD3<Float>(0.55, 2.45, 0)
        sign.addChild(stripe)
        return sign
    }

    private func collectEffects(in root: Entity) {
        tiles = []
        beams = []
        clubLights = []
        func walk(_ entity: Entity) {
            if entity.name.hasPrefix("tile_"),
               let tile = entity as? ModelEntity {
                tiles.append(tile)
            } else if entity.name.hasPrefix("beam_") {
                beams.append(entity)
            } else if entity.name.hasPrefix("clubLight_") {
                clubLights.append(entity)
            } else if entity.name == "mirrorBall" {
                mirrorBall = entity
            }
            for child in entity.children { walk(child) }
        }
        walk(root)
        tiles.sort { $0.name < $1.name }
        beams.sort { $0.name < $1.name }
        clubLights.sort { $0.name < $1.name }
    }

    /// Loads club and cast USDZ files after the first frame.
    /// Each character loads its own instances; nothing is
    /// cloned or shared between characters. Failures keep the
    /// procedural club and capsules. Never a blank scene.
    private func loadBlenderAssets() {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard let root = sceneRoot else { return }

            if let citySky {
                await VenueScene.paintSky(citySky)
            }
            assetStatus = "Loading club"
            var clubNote = "procedural club"
            if let club = await AssetLoader.load(named: AssetLoader.clubName) {
                let loaded = AssetLoader.makeClubHolder(from: club)
                root.addChild(loaded.holder)
                blenderClub = loaded.holder
                clubUSDZLoaded = true
                proceduralClub?.isEnabled = false
                // Club USDZ has its own tiles, beams and haze.
                // Procedural duplicates caused double geometry
                // and pastel wash, so they switch off here.
                for tile in tiles { tile.isEnabled = false }
                // Swift beams stay: club USDZ beam cones are
                // stripped from the export and the FX file
                // cones rendered solid grey on device.
                mirrorBall?.isEnabled = false
                collectClubGroups(in: loaded.holder)
                clubNote = loaded.boundsNote
            }
            // Player may already be in another venue via the
            // menu while the club file was loading.
            applyVenueVisibility()

            assetStatus = "Loading lighting and FX"
            await loadTableProps(into: root)
            applyVenueVisibility()

            assetStatus = "Loading cast"
            var castCount = 0
            var clipCount = 0
            let heightScales: [Float] = [1.0, 1.0, 0.98, 1.02, 0.94, 1.05]
            for (index, npc) in NPCData.all.enumerated() {
                let visual = await AssetLoader.loadCharacter(
                    idleName: "npc-\(npc.model.rawValue)-idle",
                    danceName: "npc-\(npc.model.rawValue)-dance",
                    walkName: "npc-\(npc.model.rawValue)-walk",
                    signWalkName: npc.carriesSign
                        ? "npc-\(npc.model.rawValue)-signwalk" : nil)
                guard var brain = npcBrains[npc.id] else { continue }
                if brain.rig.install(
                    visual,
                    heightScale: heightScales[index % heightScales.count]) {
                    castCount += 1
                    if brain.rig.anyClipFound { clipCount += 1 }
                    brain.rig.show(npc.dancesOnFloor ? .dance : .idle)
                }
                npcBrains[npc.id] = brain
            }
            await loadSignBoards()
            applyVenueVisibility()

            for gender in [PlayerGender.female, PlayerGender.male] {
                let visual = await AssetLoader.loadCharacter(
                    idleName: "player-\(gender.rawValue)-idle",
                    danceName: "player-\(gender.rawValue)-dance",
                    walkName: "player-\(gender.rawValue)-walk",
                    sitName: "player-\(gender.rawValue)-sit")
                if visual.hasAny {
                    playerVisuals[gender] = visual
                }
            }
            applyPlayerVisual()
            if playerRig.anyClipFound { clipCount += 1 }

            assetStatus = "Loading crowd"
            crowdCount = await loadCrowd(into: root)
            applyVenueVisibility()

            isLoadingAssets = false
            if castCount > 0 && clipCount == 0 {
                assetStatus = "\(clubNote), cast loaded, NO CLIPS FOUND"
            } else if castCount > 0 {
                assetStatus = "\(clubNote), cast, clips, crowd \(crowdCount)"
            } else {
                assetStatus = "\(clubNote), cast fallback, crowd \(crowdCount)"
            }
        }
    }

    /// Named groups inside the club USDZ for beat animation.
    /// Club beam and haze groups switch off. Swift beams
    /// carry the effect; club cones rendered as solid grey
    /// on device because USD alpha did not transfer.
    private func collectClubGroups(in holder: Entity) {
        clubTileGroups = []
        clubBeamGroups = []
        func walk(_ entity: Entity) {
            if entity.name.hasPrefix("DanceTiles_") {
                clubTileGroups.append(entity)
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
            if let loaded = await AssetLoader.load(named: "bottle-bucket") {
                let bucket = AssetLoader.makeMeterProp(loaded)
                bucket.name = "clubProp"
                bucket.position = spot
                bucket.isEnabled = currentVenue == .club
                root.addChild(bucket)
                clubPropEntities.append(bucket)
            }
        }
    }

    /// Real illuminated sign boards replace the procedural
    /// signs. Origin is the grip point, board overhead, pole
    /// vertical. Position follows the hand joint each frame.
    private func loadSignBoards() async {
        for npc in NPCData.all where npc.carriesSign {
            guard let loaded = await AssetLoader.load(named: "sign-board"),
                  let brain = npcBrains[npc.id] else { continue }
            let sign = AssetLoader.makeMeterProp(loaded)
            sign.name = "clubSign"
            brain.rig.root.findEntity(named: "clubSign")?
                .removeFromParent()
            sign.position = SIMD3<Float>(0.48, 1.02, 0.10)
            sign.isEnabled = currentVenue == .club
            brain.rig.root.addChild(sign)
            signEntities[npc.id] = sign
        }
    }

    /// Crowd: 24 dancing on the floor, 12 idle at bar, VIP
    /// and tables. Every person loads its own file instance
    /// and plays the clip inside that hierarchy, random start
    /// offset and speed so nobody dances in sync. Sequential
    /// loading with HUD progress, capped at 36 for frame rate.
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
        var placed = 0
        // Dance floor grid, jittered, mostly facing the DJ
        for row in 0..<4 {
            for column in 0..<6 {
                let index = row * 6 + column
                let name = danceFiles[index % danceFiles.count]
                guard let entity = await AssetLoader.load(named: name)
                else { continue }
                let holder = AssetLoader.makeCharacterHolder(
                    from: entity, heightScale: rand(0.94...1.05))
                holder.position = SIMD3<Float>(
                    -5.5 + Float(column) * 2.2 + rand(-0.35...0.35),
                    0.12,
                    -5.3 + Float(row) * 2.2 + rand(-0.35...0.35))
                holder.orientation = simd_quatf(
                    angle: .pi + rand(-0.55...0.55),
                    axis: SIMD3<Float>(0, 1, 0))
                holder.name = "crowdDance"
                holder.isEnabled = currentVenue == .club
                root.addChild(holder)
                crowdEntities.append(holder)
                AssetLoader.playOwnAnimation(
                    in: entity, speed: rand(0.92...1.08),
                    timeOffset: TimeInterval(rand(0...3)))
                placed += 1
                if placed % 6 == 0 {
                    assetStatus = "Loading crowd \(placed) of 36"
                }
            }
        }
        // Idle clusters: bar front, VIP rope, high tables
        let idleSpots: [SIMD3<Float>] = [
            SIMD3<Float>(-15.4, 0, -6), SIMD3<Float>(-15.4, 0, 0.8),
            SIMD3<Float>(-15.4, 0, 6.4), SIMD3<Float>(13.6, 0, -7),
            SIMD3<Float>(13.6, 0, 0.6), SIMD3<Float>(13.6, 0, 7.4),
            SIMD3<Float>(-10.2, 0, -6), SIMD3<Float>(-10.2, 0, 9.5),
            SIMD3<Float>(10.3, 0, -7), SIMD3<Float>(10.3, 0, 9.5),
            SIMD3<Float>(-6, 0, 8.6), SIMD3<Float>(5, 0, 8.6)
        ]
        for (index, spot) in idleSpots.enumerated() {
            let name = idleFiles[index % idleFiles.count]
            guard let entity = await AssetLoader.load(named: name)
            else { continue }
            let holder = AssetLoader.makeCharacterHolder(
                from: entity, heightScale: rand(0.94...1.05))
            holder.position = spot
            holder.orientation = simd_quatf(
                angle: rand(0...6.28), axis: SIMD3<Float>(0, 1, 0))
            holder.name = "crowdIdle"
            holder.isEnabled = currentVenue == .club
            root.addChild(holder)
            crowdEntities.append(holder)
            AssetLoader.playOwnAnimation(
                in: entity, speed: rand(0.92...1.08),
                timeOffset: TimeInterval(rand(0...3)))
            placed += 1
        }
        return placed
    }

    /// Creator gender choice: persists the choice and swaps
    /// the player model. Before assets load it only records
    /// the choice.
    func setPlayerGender(_ gender: PlayerGender) {
        var updated = appearance
        updated.gender = gender
        applyAppearance(updated)
    }

    private func applyPlayerVisual() {
        guard playerInstalledGender != playerGender,
              let visual = playerVisuals[playerGender] else {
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

    // MARK: - Input from controls

    func orbitCamera(deltaX: Float, deltaY: Float) {
        cameraYaw -= deltaX * 0.005
        // Pitch limits keep the camera above the floor and
        // below the ceiling at every orbit angle
        cameraPitch = min(max(cameraPitch + deltaY * 0.004, 0.16), 0.92)
    }

    func startDance() {
        if isSeated { standUp() }
        danceEndsAt = elapsed + 4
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
        playerPosition = seat.position
        playerYaw = seat.yaw
        stickVector = .zero
    }

    /// Stand back up in front of the seat.
    func standUp() {
        guard isSeated, let seat = seatedSeat else { return }
        isSeated = false
        seatedSeat = nil
        let forward = SIMD3<Float>(sin(seat.yaw), 0, cos(seat.yaw))
        playerPosition = currentLayout.resolve(
            seat.position + forward * 1.1)
        playerYaw = seat.yaw
    }

    func startEmote() {
        emoteEndsAt = elapsed + 0.9
        emoteVisible = true
    }

    func openChat() {
        guard let npc = nearestNPC() else { return }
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

        if previewMode {
            // Creator preview: player turns on the spot,
            // camera drifts slowly the other way.
            playerYaw += dt * 0.6
            cameraYaw -= dt * 0.15
        }
        updatePlayer(dt: dt)
        updateNPCs(dt: dt)
        updateEffects()
        updateCamera()
        updateNearestNPC()
        if currentVenue == .club {
            updateNearbyJob()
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
        if isSwitchingVenue {
            stickVector = .zero
            isPlayerMoving = false
            playerRig.show(.idle)
            return
        }
        if isSeated, let seat = seatedSeat {
            playerRig.show(.sit)
            // Sit clip hips at 0.58m, feet on floor at root
            // y=0. Root rises so butt meets the cushion.
            let rootY = max(seat.seatHeight - 0.48, 0)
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
            playerPosition = currentLayout.resolve(
                playerPosition + direction * moveSpeed * dt)
            playerYaw = atan2(direction.x, direction.z)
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

        playerRig.root.position = SIMD3<Float>(
            playerPosition.x, bounce, playerPosition.z)
        playerRig.root.orientation = simd_quatf(
            angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        playerMarker?.position = SIMD3<Float>(
            playerPosition.x, 0.06, playerPosition.z)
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
        for (index, npc) in NPCData.all.enumerated() {
            guard var brain = npcBrains[npc.id] else { continue }
            let inChat = showChat && chatNPC.id == npc.id

            if inChat {
                brain.walking = false
                brain.target = nil
                let toPlayer = playerPosition - brain.position
                brain.yaw = atan2(toPlayer.x, toPlayer.z)
                brain.rig.show(.idle)
            } else if playerDancing {
                brain.walking = false
                brain.rig.show(.dance)
            } else if brain.walking, let target = brain.target {
                let toTarget = target - brain.position
                let distance = simd_length(SIMD2<Float>(toTarget.x, toTarget.z))
                if distance < 0.35 {
                    brain.walking = false
                    brain.target = nil
                    brain.pauseUntil = elapsed + (npc.carriesSign ? 1.5 : Float.random(in: 3...8))
                    brain.nextDecisionAt = brain.pauseUntil
                    brain.rig.show(npc.dancesOnFloor ? .dance : .idle)
                } else {
                    let direction = toTarget / distance
                    brain.position = ClubLayout.resolve(
                        brain.position + direction * 1.25 * dt)
                    brain.yaw = atan2(direction.x, direction.z)
                    brain.rig.show(npc.carriesSign ? .signWalk : .walk)
                }
            } else {
                brain.rig.show(npc.dancesOnFloor ? .dance : .idle)
                if elapsed >= brain.nextDecisionAt {
                    // Pick a wander target away from here. Dance
                    // floor regulars mostly stay on the floor.
                    // Sign girls loop dance floor, VIP front,
                    // bar front, board overhead the whole way
                    let signLoop: [SIMD3<Float>] = [
                        SIMD3<Float>(0, 0, 2.5),
                        SIMD3<Float>(9, 0, -2),
                        SIMD3<Float>(13.8, 0, 4),
                        SIMD3<Float>(8, 0, 9.5),
                        SIMD3<Float>(-8, 0, 9.5),
                        SIMD3<Float>(-15.8, 0, 4),
                        SIMD3<Float>(-15.8, 0, -5),
                        SIMD3<Float>(-9, 0, -2)
                    ]
                    let pool = npc.carriesSign ? signLoop
                        : npc.dancesOnFloor
                        ? Array(ClubLayout.waypoints.prefix(7))
                        : ClubLayout.waypoints
                    var pick = pool[Int.random(in: 0..<pool.count)]
                    if simd_distance(pick, brain.position) < 3 {
                        pick = pool[(index + 3) % pool.count]
                    }
                    brain.target = pick
                    brain.walking = true
                    brain.nextDecisionAt = elapsed + Float.random(in: 14...24)
                }
            }

            // Procedural bob only where no clip covers the state
            var bob: Float = 0
            if !brain.rig.hasClipForState && !brain.walking {
                let phase = elapsed * 2.4 + Float(index) * 1.3
                bob = abs(sin(phase)) * (npc.dancesOnFloor ? 0.12 : 0.06)
            }
            brain.rig.root.position = SIMD3<Float>(
                brain.position.x, bob, brain.position.z)
            brain.rig.root.orientation = simd_quatf(
                angle: brain.yaw, axis: SIMD3<Float>(0, 1, 0))
            if let sign = signEntities[npc.id] {
                // Grip at the right hand joint when the skeleton
                // exposes it, fixed offset otherwise. Sign
                // orientation stays identity in root space, so
                // the pole is vertical and board faces with her.
                if let hand = brain.rig.rightHandWorldPosition() {
                    sign.position = brain.rig.root.convert(
                        position: hand, from: nil)
                } else {
                    sign.position = SIMD3<Float>(0.48, 1.02, 0.10)
                }
                sign.orientation = simd_quatf(
                    angle: 0, axis: SIMD3<Float>(0, 1, 0))
            }
            npcBrains[npc.id] = brain
        }
    }

    /// Animated dance floor, sweeping beams, cycling lights.
    /// Tile colours step a few times a second, beams rotate
    /// every frame, light colours step about once a second.
    /// Cheap: 35 tiles, 6 beams, 6 lights.
    private func updateEffects() {
        // Tiles, beams and club light pulse are club only.
        // Their entities are hidden outside the club too.
        guard currentVenue == .club else { return }
        if elapsed >= nextTileChangeAt {
            nextTileChangeAt = elapsed + 0.28
            fxStep += 1
            let palette = ClubScene.fxPalette
            // Procedural tiles, fallback room only
            for (index, tile) in tiles.enumerated() where tile.isEnabled {
                let color = palette[(index + fxStep) % palette.count]
                tile.model?.materials = [UnlitMaterial(color: color)]
            }
            // Club USDZ tile groups: saturated unlit cycle,
            // darker than the pastel render Allen rejected
            for (index, group) in clubTileGroups.enumerated() {
                let color = palette[(index + fxStep) % palette.count]
                setUnlitColor(color, in: group)
            }
            // CO2 fog jets pulse on the beat, not constant
        }
        for (index, beam) in beams.enumerated() where beam.isEnabled {
            let phase = elapsed * (0.55 + Float(index) * 0.07)
                + Float(index) * 1.05
            let yaw = simd_quatf(angle: phase, axis: SIMD3<Float>(0, 1, 0))
            let tilt = simd_quatf(angle: 0.62 + sin(phase * 1.7) * 0.28,
                                  axis: SIMD3<Float>(1, 0, 0))
            beam.orientation = yaw * tilt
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
        let distance = previewMode ? Float(3.4) : layout.cameraDistance
        let pitch = previewMode ? Float(0.22) : cameraPitch
        let targetY: Float = previewMode ? 1.15 : 1.45
        let target = SIMD3<Float>(playerPosition.x, targetY, playerPosition.z)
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
        // Outdoor venues open the lens so cars, facades and
        // the skyline share the frame with the player.
        if var lens = camera.components[PerspectiveCameraComponent.self] {
            let outdoor = currentVenue == .street
                || currentVenue == .rooftop
            lens.fieldOfViewInDegrees = previewMode ? 62 : (outdoor ? 70 : 62)
            lens.near = 0.08
            lens.far = 700
            camera.components.set(lens)
        }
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
            if venue != .club && venueHolders[venue] == nil {
                let layout = VenueLayout.layout(for: venue)
                if let model = await AssetLoader.load(
                    named: venue.assetName) {
                    let loaded = AssetLoader.makeVenueHolder(
                        from: model, venue: venue)
                    loaded.holder.isEnabled = false
                    root.addChild(loaded.holder)
                    venueHolders[venue] = loaded.holder
                    note = loaded.boundsNote
                } else {
                    let fallback = VenueScene.makeFallbackRoom(
                        layout: layout)
                    fallback.isEnabled = false
                    root.addChild(fallback)
                    venueHolders[venue] = fallback
                    note = "\(venue.assetName) missing, fallback room"
                }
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
        playerPosition = currentLayout.resolve(spawn)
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
    /// crowd, tiles, beams, signs, props, club lights and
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
        for beam in beams { beam.isEnabled = inClub }
        mirrorBall?.isEnabled = inClub && !clubUSDZLoaded
        for light in clubLights { light.isEnabled = inClub }
        for entity in crowdEntities { entity.isEnabled = inClub }
        for entity in clubPropEntities { entity.isEnabled = inClub }
        for sign in signEntities.values { sign.isEnabled = inClub }
        for brain in npcBrains.values {
            brain.rig.root.isEnabled = inClub
        }
        checkpointMarker?.isEnabled = inClub && bottleRouteActive
        venueLights?.isEnabled = !inClub
        citySky?.isEnabled = currentVenue == .street
            || currentVenue == .rooftop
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
        for placement in layout.npcPlacements {
            let npc = placement.npc
            guard !loadedVenueNPCIDs.contains(npc.id),
                  !loadingVenueNPCIDs.contains(npc.id)
            else { continue }
            loadingVenueNPCIDs.insert(npc.id)
            Task { @MainActor in
                let visual = await AssetLoader.loadCharacter(
                    idleName: "npc-\(npc.model.rawValue)-idle",
                    danceName: "npc-\(npc.model.rawValue)-dance",
                    walkName: "npc-\(npc.model.rawValue)-walk")
                loadingVenueNPCIDs.remove(npc.id)
                guard var brain = venueNPCBrains[npc.id] else { return }
                if brain.rig.install(
                    visual, heightScale: placement.scale) {
                    loadedVenueNPCIDs.insert(npc.id)
                    brain.rig.show(.idle)
                }
                venueNPCBrains[npc.id] = brain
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
                brain.rig.show(.idle)
            } else if playerDancing {
                brain.walking = false
                brain.rig.show(.dance)
            } else if placement.behaviour == .wander,
                      !placement.waypoints.isEmpty {
                if brain.walking {
                    let target = placement.waypoints[
                        brain.waypointIndex % placement.waypoints.count]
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
                        let direction = toTarget / distance
                        brain.position = layout.resolve(
                            brain.position + direction * 1.2 * dt)
                        brain.yaw = atan2(direction.x, direction.z)
                        brain.rig.show(.walk)
                    }
                } else {
                    brain.rig.show(.idle)
                    if elapsed >= brain.pauseUntil {
                        brain.walking = true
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
                brain.position.x, bob, brain.position.z)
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
