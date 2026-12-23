//
//  GameViewModel.swift
//  Velvet Club
//
//  Owns the scene entities and the per-frame update loop.
//  Movement, camera orbit, NPC sway, dance and emote animation,
//  nearest NPC tracking and local chat state all live here.
//  Chat is a local placeholder. No backend yet.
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

    // Scene entities. Player and NPC roots persist for the whole
    // session; their visual child swaps from capsule to Blender
    // character when the USDZ assets load.
    private var sceneRoot: Entity?
    private var player: Entity?
    private var playerMarker: Entity?
    private var camera: Entity?
    private var npcEntities: [String: Entity] = [:]

    // Loaded cast assets, kept so the player toggle can swap
    // models without reloading files
    private var playerAssets: [PlayerGender: AssetLoader.LoadedCharacter] = [:]
    private var castLoaded: Bool = false

    // Per-NPC animation state. Dance floor NPCs dance, the rest
    // idle, and everyone dances while the player dances.
    private struct NPCAnimation {
        var owner: Entity
        var idle: AnimationResource?
        var dance: AnimationResource?
        var dancing: Bool
    }
    private var npcAnimations: [String: NPCAnimation] = [:]

    // Player animation state: walk while the thumbstick moves,
    // idle when still, dance on the Dance button
    private enum PlayerClipState {
        case idle, walk, dance
    }
    private var playerAnimationOwner: Entity?
    private var playerIdleClip: AnimationResource?
    private var playerDanceClip: AnimationResource?
    private var playerWalkClip: AnimationResource?
    private var playerClipState: PlayerClipState?
    private var isPlayerMoving: Bool = false

    // Player and camera state
    private var playerPosition = SIMD3<Float>(0, 0, 4.2)
    private var playerYaw: Float = .pi
    private var cameraYaw: Float = 0
    private var cameraPitch: Float = 0.34
    private let cameraDistance: Float = 6.2
    private let moveSpeed: Float = 3.2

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

    /// Builds the procedural scene synchronously, so the first
    /// frame already has the club and capsule avatars. Blender
    /// USDZ assets then load and swap in; any failure leaves the
    /// procedural version on screen. Never a blank scene.
    func buildScene() -> Entity {
        let root = ClubScene.build()
        sceneRoot = root

        // Player root with capsule visual, swapped later if the
        // character USDZ loads
        let playerRoot = Entity()
        playerRoot.addChild(AvatarFactory.makeAvatar(
            bodyColor: UIColor(red: 0.95, green: 0.75, blue: 0.20, alpha: 1),
            skinColor: UIColor(red: 0.55, green: 0.36, blue: 0.24, alpha: 1),
            hairColor: UIColor(red: 0.06, green: 0.05, blue: 0.05, alpha: 1)))
        playerRoot.position = playerPosition
        root.addChild(playerRoot)
        player = playerRoot

        let marker = AvatarFactory.makePlayerMarker(
            color: UIColor(red: 1.0, green: 0.80, blue: 0.25, alpha: 1))
        marker.position = SIMD3<Float>(playerPosition.x, 0.03, playerPosition.z)
        root.addChild(marker)
        playerMarker = marker

        // NPC roots at their home spots, capsule visuals for now
        for npc in NPCData.all {
            let entity = Entity()
            entity.addChild(AvatarFactory.makeAvatar(bodyColor: npc.bodyColor,
                                                     skinColor: npc.skinColor,
                                                     hairColor: npc.hairColor))
            entity.position = npc.homePosition
            entity.orientation = simd_quatf(angle: npc.facingYaw, axis: SIMD3<Float>(0, 1, 0))
            root.addChild(entity)
            npcEntities[npc.id] = entity
        }

        // Camera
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

    /// Loads the club and final cast USDZ files after the first
    /// frame so the loading label can show. Each asset swaps in
    /// on its own success; failures keep the procedural club and
    /// capsule avatars. Never a blank scene.
    private func loadBlenderAssets() {
        Task { @MainActor in
            // Let the loading label render before loading starts
            try? await Task.sleep(nanoseconds: 150_000_000)

            var clubLoaded = false
            if let club = await AssetLoader.load(named: AssetLoader.clubName),
               let root = sceneRoot {
                root.addChild(AssetLoader.makeClubHolder(from: club))
                root.findEntity(named: "proceduralClub")?.isEnabled = false
                clubLoaded = true
            }

            // Rocketbox NPC models, four files pairs cycled over
            // the six NPCs. Lena reuses f1 and Marcus reuses m1
            // at a variant scale.
            var npcAssets: [NPCModel: AssetLoader.LoadedCharacter] = [:]
            for model in NPCModel.allCases {
                if let asset = await AssetLoader.loadCharacter(
                    idleName: "npc-\(model.rawValue)-idle",
                    danceName: "npc-\(model.rawValue)-dance") {
                    npcAssets[model] = asset
                }
            }
            let heightScales: [Float] = [1.0, 1.0, 0.98, 1.02, 0.94, 1.05]
            for (index, npc) in NPCData.all.enumerated() {
                guard let asset = npcAssets[npc.model],
                      let entity = npcEntities[npc.id] else { continue }
                let owner = installVisual(
                    of: entity, with: asset,
                    heightScale: heightScales[index % heightScales.count])
                var animation = NPCAnimation(owner: owner, idle: asset.idle,
                                             dance: asset.dance,
                                             dancing: npc.dancesOnFloor)
                playNPCClip(&animation)
                npcAnimations[npc.id] = animation
            }

            // Mixamo player bases, both kept for the creator toggle
            for gender in [PlayerGender.female, PlayerGender.male] {
                if let asset = await AssetLoader.loadCharacter(
                    idleName: "player-\(gender.rawValue)-idle",
                    danceName: "player-\(gender.rawValue)-dance",
                    walkName: "player-\(gender.rawValue)-walk") {
                    playerAssets[gender] = asset
                }
            }
            applyPlayerVisual()

            castLoaded = !npcAssets.isEmpty || !playerAssets.isEmpty
            isLoadingAssets = false
            if clubLoaded && castLoaded {
                assetStatus = "Club and cast loaded"
            } else if castLoaded {
                assetStatus = "Cast loaded, club fallback"
            } else if clubLoaded {
                assetStatus = "Club loaded, cast fallback"
            } else {
                assetStatus = "Procedural fallback"
            }
        }
    }

    /// Replaces the capsule child of a root with a cloned cast
    /// character and returns the hierarchy node that owns its
    /// skeleton animations, for clip playback.
    private func installVisual(of root: Entity,
                               with asset: AssetLoader.LoadedCharacter,
                               heightScale: Float) -> Entity {
        let clone = asset.entity.clone(recursive: true)
        let holder = AssetLoader.makeCharacterHolder(from: clone,
                                                     heightScale: heightScale)
        for child in Array(root.children) {
            child.removeFromParent()
        }
        root.addChild(holder)
        return AssetLoader.animations(in: holder)?.owner ?? holder
    }

    /// Plays the clip matching an NPC animation state. A missing
    /// clip leaves the character still and procedural bob covers
    /// the motion in updateNPCs.
    private func playNPCClip(_ animation: inout NPCAnimation) {
        let clip = animation.dancing ? animation.dance : animation.idle
        if let clip {
            animation.owner.playAnimation(clip.repeat(),
                                          transitionDuration: 0.25)
        }
    }

    /// Creator toggle: persists the choice and swaps the player
    /// model and clips. Before assets load it only records the
    /// choice; a missing model keeps the capsule or the current
    /// visual, never a blank player.
    func setPlayerGender(_ gender: PlayerGender) {
        playerGender = gender
        UserDefaults.standard.set(gender.rawValue, forKey: "playerGender")
        applyPlayerVisual()
    }

    private func applyPlayerVisual() {
        guard let player, let asset = playerAssets[playerGender] else {
            return
        }
        playerAnimationOwner = installVisual(of: player, with: asset,
                                             heightScale: 1.0)
        playerIdleClip = asset.idle
        playerDanceClip = asset.dance
        playerWalkClip = asset.walk
        playerClipState = nil
        updatePlayerAnimation()
    }

    /// Picks the player clip for the current state and plays it
    /// on change only, so clips are not restarted every frame.
    private func updatePlayerAnimation() {
        let desired: PlayerClipState
        if elapsed < danceEndsAt {
            desired = .dance
        } else if isPlayerMoving {
            desired = .walk
        } else {
            desired = .idle
        }
        guard desired != playerClipState else { return }
        playerClipState = desired
        let clip: AnimationResource?
        switch desired {
        case .idle: clip = playerIdleClip
        case .walk: clip = playerWalkClip ?? playerIdleClip
        case .dance: clip = playerDanceClip
        }
        if let owner = playerAnimationOwner, let clip {
            owner.playAnimation(clip.repeat(), transitionDuration: 0.2)
        }
    }

    // MARK: - Input from controls

    func orbitCamera(deltaX: Float, deltaY: Float) {
        cameraYaw -= deltaX * 0.005
        cameraPitch = min(max(cameraPitch + deltaY * 0.004, 0.12), 0.70)
    }

    func startDance() {
        danceEndsAt = elapsed + 4
        // Player dance clip plays through updatePlayerAnimation,
        // NPCs join in through updateNPCs. Missing clips fall
        // back to procedural bounce and spin.
        updatePlayerAnimation()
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
        updatePlayerAnimation()
        updateNPCs()
        updateCamera()
        updateNearestNPC()
        updateFrameCounter(now: link.timestamp)

        if emoteVisible && elapsed > emoteEndsAt {
            emoteVisible = false
        }
    }

    private func updatePlayer(dt: Float) {
        guard let player else { return }

        // Move relative to where the camera faces
        let forward = SIMD3<Float>(-sin(cameraYaw), 0, -cos(cameraYaw))
        let right = SIMD3<Float>(cos(cameraYaw), 0, -sin(cameraYaw))
        let move = right * stickVector.x + forward * (-stickVector.y)
        let length = simd_length(move)
        isPlayerMoving = length > 0.05
        if isPlayerMoving {
            let direction = move / max(length, 1)
            playerPosition += direction * moveSpeed * dt
            playerPosition.x = min(max(playerPosition.x, -7.4), 7.4)
            playerPosition.z = min(max(playerPosition.z, -5.4), 5.4)
            playerYaw = atan2(direction.x, direction.z)
        }

        // Vertical bounce for dance and emote hop
        var bounce: Float = 0
        var yaw = playerYaw
        if elapsed < danceEndsAt && playerDanceClip == nil {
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

        player.position = SIMD3<Float>(playerPosition.x, bounce, playerPosition.z)
        player.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        playerMarker?.position = SIMD3<Float>(playerPosition.x, 0.03, playerPosition.z)
    }

    private func updateNPCs() {
        // Dance floor NPCs always dance. Everyone else idles
        // until the player dances, then the whole room joins in.
        let playerDancing = elapsed < danceEndsAt
        for (index, npc) in NPCData.all.enumerated() {
            guard let entity = npcEntities[npc.id] else { continue }
            let wantsDance = npc.dancesOnFloor || playerDancing
            var hasClipForState = false
            if var animation = npcAnimations[npc.id] {
                if animation.dancing != wantsDance {
                    animation.dancing = wantsDance
                    playNPCClip(&animation)
                    npcAnimations[npc.id] = animation
                }
                hasClipForState = wantsDance
                    ? animation.dance != nil
                    : animation.idle != nil
            }
            // Procedural bob and sway only where no clip covers
            // the current state, capsule fallback included
            let phase = elapsed * 2.4 + Float(index) * 1.3
            var bob: Float = 0
            if !hasClipForState {
                bob = abs(sin(phase)) * (wantsDance ? 0.12 : 0.07)
            }
            entity.position = SIMD3<Float>(npc.homePosition.x, bob, npc.homePosition.z)
            let swayAngle: Float = hasClipForState ? 0 : sin(phase) * 0.10
            let sway = simd_quatf(angle: swayAngle, axis: SIMD3<Float>(0, 0, 1))
            let facing = simd_quatf(angle: npc.facingYaw, axis: SIMD3<Float>(0, 1, 0))
            entity.orientation = facing * sway
        }
    }

    private func updateCamera() {
        guard let camera else { return }
        let target = SIMD3<Float>(playerPosition.x, 1.25, playerPosition.z)
        let offset = SIMD3<Float>(
            sin(cameraYaw) * cos(cameraPitch),
            sin(cameraPitch),
            cos(cameraYaw) * cos(cameraPitch)) * cameraDistance
        var position = target + offset
        // Keep the camera inside the room shell
        position.x = min(max(position.x, -7.7), 7.7)
        position.z = min(max(position.z, -5.7), 5.7)
        position.y = min(max(position.y, 0.6), 3.3)
        camera.position = position
        camera.look(at: target, from: position, relativeTo: nil)
    }

    private func nearestNPC() -> NPC? {
        NPCData.all.min { a, b in
            simd_distance(a.homePosition, playerPosition)
                < simd_distance(b.homePosition, playerPosition)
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
