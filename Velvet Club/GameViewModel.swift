//
//  GameViewModel.swift
//  Velvet Club
//
//  Owns the scene entities and the per-frame update loop.
//  Movement, camera orbit, NPC wander and dance, animated
//  dance floor tiles and light beams, nearest NPC tracking
//  and local chat state all live here. Chat is a local
//  placeholder. No backend yet.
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
enum PlayerGender: String {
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
            (.walk, visual.walk)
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
    @Published var assetStatus: String = "Loading club assets"
    @Published var playerGender: PlayerGender =
        PlayerGender(rawValue: UserDefaults.standard.string(
            forKey: "playerGender") ?? "") ?? .female

    // Chat state
    @Published var chatNPC: NPC = NPCData.all[0]
    @Published var chatMessages: [ChatMessage] = []
    @Published var chatScore: Int = 0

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

    // Animated effects collected by name after scene build
    private var tiles: [ModelEntity] = []
    private var beams: [Entity] = []
    private var clubLights: [Entity] = []
    private var mirrorBall: Entity?
    private var clubTileGroups: [Entity] = []
    private var clubBeamGroups: [Entity] = []
    private var clubFog: Entity?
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
    private let cameraDistance: Float = 7.6
    private let moveSpeed: Float = 3.4
    private var isPlayerMoving = false

    // Animation state
    private var elapsed: Float = 0
    private var danceEndsAt: Float = -1
    private var danceSpin: Float = 0
    private var emoteEndsAt: Float = -1

    // Relationship and chat bookkeeping (local only)
    private var scores: [String: Int] = RelationshipStore.loadAll()
    private var messagesByNPC: [String: [ChatMessage]] = [:]
    private var replyCountByNPC: [String: Int] = [:]

    // Frame loop
    private var displayLink: CADisplayLink?
    private var lastTimestamp: CFTimeInterval = 0
    private var frameCounter: Int = 0
    private var fpsWindowStart: CFTimeInterval = 0

    override init() {
        super.init()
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
        collectEffects(in: root)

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

        let cameraEntity = Entity()
        var cameraComponent = PerspectiveCameraComponent()
        cameraComponent.fieldOfViewInDegrees = 62
        cameraEntity.components.set(cameraComponent)
        root.addChild(cameraEntity)
        camera = cameraEntity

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

            assetStatus = "Loading club"
            var clubNote = "procedural club"
            if let club = await AssetLoader.load(named: AssetLoader.clubName) {
                let loaded = AssetLoader.makeClubHolder(from: club)
                root.addChild(loaded.holder)
                root.findEntity(named: "proceduralClub")?.isEnabled = false
                // Club USDZ has its own tiles, beams and haze.
                // Procedural duplicates caused double geometry
                // and pastel wash, so they switch off here.
                for tile in tiles { tile.isEnabled = false }
                for beam in beams { beam.isEnabled = false }
                mirrorBall?.isEnabled = false
                collectClubGroups(in: loaded.holder)
                clubNote = loaded.boundsNote
            }

            assetStatus = "Loading lighting and FX"
            await loadEnvironmentLighting(into: root)
            if let fx = await AssetLoader.load(named: "fx-haze-lasers") {
                // FX origin is dance floor centre in venue
                // space. App dance centre is z -2.
                fx.position = SIMD3<Float>(0, 0, -1)
                root.addChild(fx)
            }
            await loadTableProps(into: root)

            assetStatus = "Loading cast"
            var castCount = 0
            var clipCount = 0
            let heightScales: [Float] = [1.0, 1.0, 0.98, 1.02, 0.94, 1.05]
            for (index, npc) in NPCData.all.enumerated() {
                let visual = await AssetLoader.loadCharacter(
                    idleName: "npc-\(npc.model.rawValue)-idle",
                    danceName: "npc-\(npc.model.rawValue)-dance",
                    walkName: "npc-\(npc.model.rawValue)-walk")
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

            for gender in [PlayerGender.female, PlayerGender.male] {
                let visual = await AssetLoader.loadCharacter(
                    idleName: "player-\(gender.rawValue)-idle",
                    danceName: "player-\(gender.rawValue)-dance",
                    walkName: "player-\(gender.rawValue)-walk")
                if visual.hasAny {
                    playerVisuals[gender] = visual
                }
            }
            applyPlayerVisual()
            if playerRig.anyClipFound { clipCount += 1 }

            assetStatus = "Loading crowd"
            crowdCount = await loadCrowd(into: root)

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
    /// Club beam and haze groups switch off: fx-haze-lasers
    /// carries fainter beams, club cones read as solid
    /// triangles over the crowd in proof renders.
    private func collectClubGroups(in holder: Entity) {
        clubTileGroups = []
        clubBeamGroups = []
        func walk(_ entity: Entity) {
            if entity.name.hasPrefix("DanceTiles_") {
                clubTileGroups.append(entity)
            } else if entity.name.hasPrefix("Beams_")
                        || entity.name == "Haze" {
                entity.isEnabled = false
            } else if entity.name == "FogJets" {
                clubFog = entity
            }
            for child in entity.children { walk(child) }
        }
        walk(holder)
        clubTileGroups.sort { $0.name < $1.name }
    }

    /// Image based lighting from the club environment EXR.
    /// Fill and reflection colour only, intensityExponent 0.6
    /// per REALISM.md. Failure keeps point lights only.
    private func loadEnvironmentLighting(into root: Entity) async {
        guard let url = Bundle.main.url(
            forResource: "club-env-1024", withExtension: "exr"),
            let resource = try? await EnvironmentResource(fromImage: url)
        else { return }
        let light = Entity()
        light.name = "clubIBL"
        light.components.set(ImageBasedLightComponent(
            source: .single(resource), intensityExponent: 0.6))
        root.addChild(light)
        root.components.set(ImageBasedLightReceiverComponent(
            imageBasedLight: light))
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
                bucket.position = spot
                root.addChild(bucket)
            }
        }
    }

    /// Real illuminated sign boards replace the procedural
    /// signs. Origin is the grip point, board overhead, pole
    /// vertical. Position follows the hand joint each frame.
    private func loadSignBoards() async {
        for npc in NPCData.all where npc.carriesSign {
            guard let sign = await AssetLoader.load(named: "sign-board"),
                  let brain = npcBrains[npc.id] else { continue }
            sign.name = "clubSign"
            brain.rig.root.findEntity(named: "clubSign")?
                .removeFromParent()
            sign.position = SIMD3<Float>(0.48, 1.02, 0.10)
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
                root.addChild(holder)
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
            root.addChild(holder)
            AssetLoader.playOwnAnimation(
                in: entity, speed: rand(0.92...1.08),
                timeOffset: TimeInterval(rand(0...3)))
            placed += 1
        }
        return placed
    }

    /// Creator toggle: persists the choice and swaps the player
    /// model. Before assets load it only records the choice.
    func setPlayerGender(_ gender: PlayerGender) {
        playerGender = gender
        UserDefaults.standard.set(gender.rawValue, forKey: "playerGender")
        applyPlayerVisual()
    }

    private func applyPlayerVisual() {
        guard playerInstalledGender != playerGender,
              let visual = playerVisuals[playerGender] else {
            return
        }
        if playerRig.install(visual, heightScale: 1.0) {
            playerInstalledGender = playerGender
            playerRig.show(.idle)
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
        danceEndsAt = elapsed + 4
    }

    func startEmote() {
        emoteEndsAt = elapsed + 0.9
        emoteVisible = true
    }

    func openChat() {
        guard let npc = nearestNPC() else { return }
        chatNPC = npc
        chatScore = scores[npc.id] ?? 0
        chatMessages = messagesByNPC[npc.id] ?? []
        showChat = true
    }

    /// One chat exchange. Local placeholder replies, varied by count.
    func sendChatLine(_ line: String) {
        let npc = chatNPC
        var messages = messagesByNPC[npc.id] ?? []
        messages.append(ChatMessage(fromPlayer: true, text: line))

        let replyIndex = replyCountByNPC[npc.id] ?? 0
        let reply = npc.replies[replyIndex % npc.replies.count]
        replyCountByNPC[npc.id] = replyIndex + 1
        messages.append(ChatMessage(fromPlayer: false, text: reply))

        messagesByNPC[npc.id] = messages
        chatMessages = messages

        let newScore = min(100, (scores[npc.id] ?? 0) + 8)
        scores[npc.id] = newScore
        RelationshipStore.save(score: newScore, for: npc.id)
        chatScore = newScore
        updateNearestNPC()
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

        updatePlayer(dt: dt)
        updateNPCs(dt: dt)
        updateEffects()
        updateCamera()
        updateNearestNPC()
        updateFrameCounter(now: link.timestamp)

        if emoteVisible && elapsed > emoteEndsAt {
            emoteVisible = false
        }
    }

    private func updatePlayer(dt: Float) {
        let forward = SIMD3<Float>(-sin(cameraYaw), 0, -cos(cameraYaw))
        let right = SIMD3<Float>(cos(cameraYaw), 0, -sin(cameraYaw))
        let move = right * stickVector.x + forward * (-stickVector.y)
        let length = simd_length(move)
        isPlayerMoving = length > 0.05
        if isPlayerMoving {
            let direction = move / max(length, 1)
            playerPosition = ClubLayout.resolve(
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
                    brain.pauseUntil = elapsed + Float.random(in: 3...8)
                    brain.nextDecisionAt = brain.pauseUntil
                    brain.rig.show(npc.dancesOnFloor ? .dance : .idle)
                } else {
                    let direction = toTarget / distance
                    brain.position = ClubLayout.resolve(
                        brain.position + direction * 1.25 * dt)
                    brain.yaw = atan2(direction.x, direction.z)
                    brain.rig.show(.walk)
                }
            } else {
                brain.rig.show(npc.dancesOnFloor ? .dance : .idle)
                if elapsed >= brain.nextDecisionAt {
                    // Pick a wander target away from here. Dance
                    // floor regulars mostly stay on the floor.
                    let pool = npc.dancesOnFloor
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
            clubFog?.isEnabled = fxStep % 4 < 2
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
        let target = SIMD3<Float>(playerPosition.x, 1.45, playerPosition.z)
        let offset = SIMD3<Float>(
            sin(cameraYaw) * cos(cameraPitch),
            sin(cameraPitch),
            cos(cameraYaw) * cos(cameraPitch)) * cameraDistance
        var position = target + offset
        position.x = min(max(position.x, ClubLayout.cameraMinX),
                         ClubLayout.cameraMaxX)
        position.z = min(max(position.z, ClubLayout.cameraMinZ),
                         ClubLayout.cameraMaxZ)
        position.y = min(max(position.y, ClubLayout.cameraMinY),
                         ClubLayout.cameraMaxY)
        camera.position = position
        camera.look(at: target, from: position, relativeTo: nil)
    }

    private func nearestNPC() -> NPC? {
        NPCData.all.min { a, b in
            let aPos = npcBrains[a.id]?.position ?? a.homePosition
            let bPos = npcBrains[b.id]?.position ?? b.homePosition
            return simd_distance(aPos, playerPosition)
                < simd_distance(bPos, playerPosition)
        }
    }

    private func updateNearestNPC() {
        guard let npc = nearestNPC() else { return }
        if nearestNPCName != npc.name {
            nearestNPCName = npc.name
        }
        let stage = NPCData.stageLabel(forScore: scores[npc.id] ?? 0)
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
