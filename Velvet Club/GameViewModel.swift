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
//  that venue USDZ once and caches it, hides club tiles,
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
//  - Each character keeps one holder per clip. Walk, dance,
//    sit and signwalk play on the skinned entity they
//    shipped with. Prototypes clone per person so Maya and
//    Lena share npc-f1 without reparsing the USDZ.
//  - Camera is clamped inside the 40 by 30 shell and above
//    the floor, so it cannot go under the club or through
//    walls into the void.
//

import Combine
import Darwin
import Foundation
import QuartzCore
import RealityKit
import simd
import UIKit

/// Player character choice in the creator toggle. Raw values
/// are the asset file stems: player-female-idle.usdz and so on.
/// The choice persists in UserDefaults.
enum PlayerGender: String, Codable, Sendable {
    case female
    case male
}

/// One character on screen: a root the game moves, one holder
/// per clip state, only the active holder visible. Playing a
/// state shows its holder and starts the animation that
/// shipped inside that holder's own entity.
@MainActor
private final class CharacterRig {
    let root = Entity()
    private var holders: [AssetLoader.ClipState: Entity] = [:]
    private var clipEntities: [AssetLoader.ClipState: Entity] = [:]
    private(set) var state: AssetLoader.ClipState?
    private(set) var hasClipForState = false
    private(set) var anyClipFound = false
    private var capsule: Entity?
    private var heightScale: Float = 1
    private var avatarVisible = true

    /// Installs loaded clip entities. Returns false when no
    /// file loaded, so the caller keeps the capsule.
    func install(_ visual: AssetLoader.CharacterVisual,
                 heightScale: Float,
                 polish: Bool = false) -> Bool {
        guard visual.hasAny else { return false }
        self.heightScale = heightScale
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
            attach(clipState, entity: entity, polish: polish)
        }
        state = nil
        applyAvatarVisibility()
        return true
    }

    func installCapsule(_ capsule: Entity) {
        capsule.name = "capsuleVisual"
        self.capsule = capsule
        root.addChild(capsule)
    }

    /// Installs the idle clip entity. Walk and other clips
    /// attach later as their own skinned holders.
    func installIdle(_ entity: Entity, heightScale: Float,
                     polish: Bool = false,
                     startAnimation: Bool = true) {
        installClip(.idle, entity: entity, heightScale: heightScale,
                    polish: polish, startAnimation: startAnimation)
    }

    /// Installs one streamed clip without touching clips
    /// already resident. Playable-first loading installs
    /// idle, then walk and dance land behind gameplay.
    func installClip(_ clipState: AssetLoader.ClipState,
                     entity: Entity, heightScale: Float,
                     polish: Bool = false,
                     startAnimation: Bool = true) {
        self.heightScale = heightScale
        holders[clipState]?.removeFromParent()
        attach(clipState, entity: entity, polish: polish)
        capsule?.isEnabled = false
        if startAnimation {
            if let current = state {
                state = nil
                show(current)
            } else {
                show(clipState)
            }
        } else {
            for (other, otherHolder) in holders {
                otherHolder.isEnabled = avatarVisible
                    && other == clipState
            }
            state = nil
        }
        applyAvatarVisibility()
    }

    /// Uses the height scale already stored from idle.
    func installClip(_ clipState: AssetLoader.ClipState,
                     entity: Entity,
                     polish: Bool = false,
                     startAnimation: Bool = true) {
        installClip(clipState, entity: entity,
                    heightScale: heightScale,
                    polish: polish,
                    startAnimation: startAnimation)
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
        capsule?.isEnabled = avatarVisible
    }

    /// First-person hides the local mesh so the camera
    /// never sits inside the head. Third-person restores it.
    func setAvatarVisible(_ visible: Bool) {
        avatarVisible = visible
        applyAvatarVisibility()
    }

    /// Shows one clip state and starts its own animation.
    /// Repeated calls with the same state do nothing, so clips
    /// are not restarted every frame.
    func show(_ newState: AssetLoader.ClipState) {
        guard newState != state else { return }
        state = newState
        let order: [AssetLoader.ClipState]
        switch newState {
        case .walk: order = [.walk, .idle, .dance]
        case .dance: order = [.dance, .idle, .walk]
        case .idle: order = [.idle, .dance, .walk]
        case .sit: order = [.sit, .idle, .dance]
        case .signWalk: order = [.signWalk, .walk, .idle]
        case .talk: order = [.talk, .idle]
        case .flirt: order = [.flirt, .idle]
        case .laugh: order = [.laugh, .idle]
        case .wave: order = [.wave, .idle]
        }
        var shown: AssetLoader.ClipState?
        for candidate in order where holders[candidate] != nil {
            shown = candidate
            break
        }
        hasClipForState = false
        for (clipState, holder) in holders {
            let active = clipState == shown
            holder.isEnabled = avatarVisible && active
            if active, let entity = clipEntities[clipState] {
                hasClipForState = AssetLoader.playOwnAnimation(in: entity)
            }
        }
        if shown == nil {
            capsule?.isEnabled = avatarVisible
        }
    }

    private func attach(_ clipState: AssetLoader.ClipState,
                        entity: Entity, polish: Bool) {
        let holder = AssetLoader.makeCharacterHolder(
            from: entity, heightScale: heightScale)
        holder.isEnabled = false
        if polish {
            RenderPolish.polishLoadedAsset(holder, venue: nil)
        }
        root.addChild(holder)
        holders[clipState] = holder
        clipEntities[clipState] = entity
        if AssetLoader.animations(in: entity) != nil {
            anyClipFound = true
        }
    }

    private func applyAvatarVisibility() {
        if !avatarVisible {
            for holder in holders.values {
                holder.isEnabled = false
            }
            capsule?.isEnabled = false
            root.findEntity(named: "clubSign")?.isEnabled = false
            return
        }
        root.findEntity(named: "clubSign")?.isEnabled = true
        if holders.isEmpty {
            capsule?.isEnabled = true
            return
        }
        capsule?.isEnabled = false
        if let current = state {
            state = nil
            show(current)
        } else {
            for (clipState, holder) in holders {
                holder.isEnabled = clipState == .idle
            }
        }
    }
}

@MainActor
final class GameViewModel: NSObject, ObservableObject {

    // HUD state
    @Published var nearestNPCName: String = ""
    @Published var nearestStage: String = "Stranger"
    @Published var framesPerSecond: Int = 0
    /// Frame cap from the active device tier and thermal
    /// overlay. iPhone 14 Pro Max is Medium, 30 Hz.
    var frameRateCap: Int { PerformanceGovernor.shared.effectiveFPS }
    @Published var deviceTierLabel: String = DeviceProfile.hudLabel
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
    @Published var nearbyVenueLabel: String = ""
    @Published var nearbyVenuePrompt: String = ""
    @Published var nearbyCheerLabel: String = ""
    @Published var nearbyDeliveryLabel: String = ""
    @Published var bag: [BagStack] = CityOpenWorldStore.loadBag()
    @Published var equippedMerchID: String? = CityOpenWorldStore.loadEquipped()
    @Published var energy: Int = CityOpenWorldStore.loadEnergy()
    @Published var mood: Int = CityOpenWorldStore.loadMood()
    @Published var socialNeed: Int = SimsNeedsStore.loadSocial()
    @Published var hungerNeed: Int = SimsNeedsStore.loadHunger()
    @Published var simsMoodState: SimsMoodState = .happy
    @Published var activeEmotionBanner: SimsEmotionBanner?
    @Published var activeSpeechBubble: NPCSpeechBubble?
    @Published var hasCloseNPC: Bool = false
    @Published var ownedDecorIDs: Set<String> = ApartmentDecorStore.loadOwned()
    @Published var placedDecorIDs: Set<String> = ApartmentDecorStore.loadPlaced()
    @Published var cityToast: String = ""
    /// Bumps when a pack applies so SwiftUI HUD reads
    /// fresh server text, colours and visibility.
    @Published var packRevision: Int = 0
    @Published var delivery: DeliveryRun = DeliveryRun()
    private var simsNeedsAccum: Float = 0
    private var flirtyUntil: Float = -1
    private var inspiredUntil: Float = -1
    private var energizedUntil: Float = -1
    private var emotionBannerEndsAt: Float = -1
    private var speechBubbleEndsAt: Float = -1
    private var npcGreetCooldown: [String: Float] = [:]
    private var npcGreetLineIndex: [String: Int] = [:]
    private var apartmentDecorHolder: Entity?
    private var playerSocialClip: AssetLoader.ClipState?
    private var playerSocialEndsAt: Float = -1
    @Published var playerMapPosition = SIMD3<Float>(0, 0, 1.5)
    @Published var playerMapYaw: Float = .pi
    @Published var cameraMapYaw: Float = 0
    @Published var showCityMap: Bool = false
    /// Player-set map waypoint and its road route. Route
    /// points are world xz, refreshed as the player moves.
    @Published var mapWaypoint: MapWaypoint?
    @Published var mapRoutePoints: [SIMD2<Float>] = []
    @Published var mapRouteDistance: Float = 0
    private var mapRouteOrigin = SIMD2<Float>(0, 0)
    private var mapRouteRefreshedAt: Float = -10
    @Published var cityClockTime: String = ""
    @Published var cityClockPhase: String = ""
    @Published var cityClockSymbol: String = "sun.max.fill"
    @Published var cityClockDetail: String = ""
    @Published var showCityClockInfo: Bool = false
    @Published var assetStatus: String = "Loading your apartment"
    @Published var playerGender: PlayerGender = .female

    // Phase 2 venue state for the HUD, door prompt and
    // venue menu. venueLoadingText is empty when idle.
    @Published var currentVenue: Venue = .apartment
    @Published var nearbyDoorLabel: String = ""
    @Published var venueLoadingText: String = ""
    /// Full-screen place fade, 0 clear and 1 black.
    /// Venue switches fade out, load, settle the spawn
    /// camera, then fade in. Pure SwiftUI opacity.
    @Published var placeFadeOpacity: Double = 0
    @Published var placeFadeLabel: String = ""
    /// FPS and memory readout. Off by default so the
    /// top-right corner stays clear on the phone.
    @Published var frameTimeMs: Double = 16.7
    @Published var graphicsQuality: GraphicsQualityConfig =
        GraphicsQualityConfig.deviceDefault()

    func applyGraphicsPreset(_ preset: GraphicsQualityConfig) {
        graphicsQuality = preset
        GraphicsQualityStore.save(preset)
    }

    func setGraphicsEffect(_ effect: GraphicsEffect, enabled: Bool) {
        var config = graphicsQuality
        config.setEnabled(enabled, for: effect)
        graphicsQuality = config
        GraphicsQualityStore.save(config)
    }
    @Published var showDebugHUD: Bool =
        UserDefaults.standard.bool(forKey: "velvetclub.debugHUD")
    @Published var realWorldMiamiEnabled: Bool = Google3DTilesConfig.isEnabled
    @Published var realWorldMiamiHybrid: Bool = Google3DTilesConfig.hybridModeEnabled
    @Published var google3DTilesAPIKey: String = Google3DTilesConfig.storedAPIKey
    @Published var google3DTilesStatus: String = Google3DTilesConfig.resolvedAPIKey.isEmpty
        ? "Enter Google key or Cesium token"
        : (Google3DTilesConfig.isEnabled ? "Ready" : "Off")
    @Published var google3DTilesAttribution: String = ""
    @Published var google3DTilesHeightOffset: Float = Google3DTilesConfig.heightOffsetMeters

    var venueDisplayName: String { currentVenue.displayName }
    var hudLocationName: String {
        if currentVenue == .street {
            return CityMap.district(at: playerMapPosition).displayName
        }
        return currentVenue.displayName
    }
    var placeFadeDuration: Double { 0.35 }
    var currentLayout: VenueLayout.Layout {
        VenueLayout.layout(for: currentVenue)
    }

    // Phase 3 creator and economy state. Loaded from
    // PlayerStore in init, saved on every change.
    @Published var appearance: PlayerAppearance = PlayerAppearance()
    @Published var coins: Int = PlayerStore.startingCoins
    /// Pack currencies. Gems buy gem-priced shop items,
    /// XP is a progression counter; both are paid by
    /// quests and rules and persist locally.
    @Published var gems: Int = 0
    @Published var xp: Int = 0
    /// Pack quest progress by quest id, and quests
    /// already paid out. Definitions live in the pack
    /// config, so a new pack can add quests live.
    @Published var questProgress: [String: Int] = [:]
    @Published var completedQuestIDs: Set<String> = []
    /// Flag and text values written by pack rule actions.
    /// They sit over the pack config for this device.
    @Published var ruleFlags: [String: Bool] = [:]
    @Published var ruleTexts: [String: String] = [:]
    private var nextRuleTickAt: Float = 0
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
    @Published var audioMuted: Bool = false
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
    @MainActor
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
    // holders, door markers, venue lights and props
    // tracked so visibility can switch per venue. Venue NPC
    // brains are separate from club brains and only update
    // in their own venue.
    private var proceduralClub: Entity?
    private var blenderClub: Entity?
    private var clubUSDZLoaded = false
    private var venueHolders: [Venue: Entity] = [:]
    private var doorMarkerGroup: Entity?
    private var venueLights: Entity?
    private var clubPropEntities: [Entity] = []
    private var nearbyDoor: VenueLayout.Door?
    private var isSwitchingVenue = false

    // Batch C city life: day/night sky and lights,
    // moving traffic with dynamic colliders, and city
    // ambience audio. Updated every frame in step.
    private let cityEnvironment = CityEnvironmentController()

    /// Downloaded pack is extracted and the store has
    /// refreshed. Purge every prototype cache, rebuild the
    /// asset catalog pools, and reload sky, IBL, chunk
    /// materials and audio live. Limit: entities already in
    /// the scene (current venue holder, streamed chunks,
    /// cast rigs, traffic and player car clones) keep the
    /// meshes and materials they parsed with; pack versions
    /// load on the next venue entry, chunk restream or car
    /// spawn, because the prototypes they would clone from
    /// are gone and the catalog now lists pack assets.
    func applyDownloadedPack() {
        packRevision += 1
        if let root = sceneRoot {
            applyServerScene(root: root)
        }
        applyRuleActions(trigger: "packApplied")
        AssetLoader.purgeAll()
        CityAssetCatalog.shared.refresh()
        RenderPolish.clearCachedIBL()
        cityEnvironment.reloadPackTextures()
        cityChunks.reloadPackMaterials()
        cityAudio.reloadPackAudio()
        duskIBLApplied = false
        if let root = sceneRoot {
            applyDuskIBL(to: root)
        }
    }

    /// Rebuild the server scene for the current venue
    /// and run the ops only the view model owns.
    func applyServerScene(root: Entity) {
        let deferred = ServerSceneDSL.apply(
            root: root, venue: currentVenue.rawValue)
        for op in deferred {
            switch op.op {
            case "toast":
                if let text = op.text, !text.isEmpty {
                    showCityToast(text)
                }
            case "quest":
                if let id = op.key ?? op.target {
                    advanceQuest(
                        id: id,
                        by: max(1, Int(op.value ?? 1)))
                }
            case "coins":
                coins = max(0, coins + Int(op.value ?? 0))
            case "gems":
                gems = max(0, gems + Int(op.value ?? 0))
                persistPackEconomy()
            case "xp":
                xp = max(0, xp + Int(op.value ?? 0))
                persistPackEconomy()
            case "sound":
                if let name = op.key ?? op.target ?? op.text {
                    cityAudio.playNamed(name)
                }
            case "venueTravel", "travel":
                if let raw = op.key ?? op.target,
                   let venue = Venue(rawValue: raw) {
                    Task { @MainActor in
                        self.switchVenueFromMenu(venue)
                    }
                }
            default:
                break
            }
        }
    }

    // MARK: - Pack config, quests and rules

    /// Flag read with rule-written values on top.
    func configFlag(_ key: String, _ fallback: Bool) -> Bool {
        ruleFlags[key] ?? VelvetPackStore.flag(key, fallback)
    }

    /// Text read with rule-written values on top.
    func configText(_ key: String, _ fallback: String) -> String {
        ruleTexts[key] ?? VelvetPackStore.text(key, fallback)
    }

    func configNumber(_ key: String, _ fallback: Double) -> Double {
        VelvetPackStore.number(key, fallback)
    }

    func configInt(_ key: String, _ fallback: Int) -> Int {
        Int(VelvetPackStore.number(key, Double(fallback)))
    }

    /// Quest definitions from the active pack.
    var questDefs: [VelvetPackStore.Config.QuestDef] {
        VelvetPackStore.config.quests
    }

    /// Numbers a pack rule condition can test.
    func ruleContext(
        extra: [String: Double] = [:]
    ) -> [String: Double] {
        var context: [String: Double] = [
            "coins": Double(coins),
            "gems": Double(gems),
            "xp": Double(xp),
            "energy": Double(energy),
            "mood": Double(mood),
            "social": Double(socialNeed),
            "hunger": Double(hungerNeed),
            "elapsedSeconds": Double(elapsed),
            "completedQuests": Double(completedQuestIDs.count)
        ]
        for (key, value) in ruleFlags {
            context[key] = value ? 1 : 0
        }
        for (key, value) in extra {
            context[key] = value
        }
        return context
    }

    /// Run pack rules for one trigger and apply the
    /// actions this build understands: coins, gems, xp,
    /// flag, text and quest. Spawn, sound, venue,
    /// weather and hour actions are left to the systems
    /// that own them and are ignored here.
    func applyRuleActions(trigger: String,
                          extra: [String: Double] = [:]) {
        guard configFlag("feature.rules", true) else { return }
        let actions = VelvetPackStore.evaluateRules(
            trigger: trigger, context: ruleContext(extra: extra))
        for action in actions {
            switch action.type {
            case "coins":
                let amount = Int(action.value.rounded())
                if amount != 0 {
                    coins = max(0, coins + amount)
                    recordTransaction(
                        label: configText(
                            "rules.coinLabel", "City reward"),
                        amount: amount)
                }
            case "gems":
                gems = max(0, gems + Int(action.value.rounded()))
                persistPackEconomy()
            case "xp":
                xp = max(0, xp + Int(action.value.rounded()))
                persistPackEconomy()
            case "flag":
                if !action.key.isEmpty {
                    ruleFlags[action.key] =
                        action.value != 0
                        || action.text == "true"
                    persistPackEconomy()
                }
            case "text":
                if !action.key.isEmpty {
                    ruleTexts[action.key] = action.text ?? ""
                    persistPackEconomy()
                    if action.key == "toast",
                       let toast = action.text, !toast.isEmpty {
                        showCityToast(toast)
                    }
                }
            case "quest":
                advanceQuest(id: action.key,
                             by: max(1, Int(action.value.rounded())))
            case "scene", "spawn", "remove", "hide", "show",
                 "material", "transform":
                // Re-run the server scene; the pack ops
                // describe what spawns or changes.
                if let root = sceneRoot {
                    applyServerScene(root: root)
                }
            case "setNumber", "camera", "traffic", "npc",
                 "weather":
                let prefix = action.type == "setNumber"
                    ? "" : action.type + "."
                let key = action.key.hasPrefix(prefix)
                    ? action.key : prefix + action.key
                VelvetPackStore.setRuntimeNumber(
                    key, action.value)
                packRevision += 1
            case "hour":
                VelvetPackStore.setRuntimeNumber(
                    "sky.preferredHour", action.value)
                VelvetPackStore.setRuntimeNumber(
                    "clock.hourOverride", action.value)
            case "sound":
                cityAudio.playNamed(
                    action.text ?? action.key)
            case "venue", "venueTravel", "travel":
                if let venue = Venue(
                    rawValue: action.text ?? action.key) {
                    Task { @MainActor in
                        self.switchVenueFromMenu(venue)
                    }
                }
            case "ui":
                if !action.key.isEmpty {
                    VelvetPackStore.setRuntimeFlag(
                        action.key, action.value != 0)
                    packRevision += 1
                }
            case "toast":
                if let text = action.text, !text.isEmpty {
                    showCityToast(text)
                }
            default:
                break
            }
        }
    }

    /// Advance every pack quest this event counts for.
    /// A quest with an npcID counts chats and quick
    /// social actions with that NPC. A venue-only quest
    /// counts entering that venue and finishing a job
    /// there. A quest with neither only moves through a
    /// rule quest action.
    func advanceQuests(event: String, npcID: String? = nil) {
        guard configFlag("feature.quests", true) else { return }
        for def in questDefs
        where !completedQuestIDs.contains(def.id) {
            let counts: Bool
            if let questNPC = def.npcID {
                counts = questNPC == npcID
                    && (def.venueID == nil
                        || def.venueID == currentVenue.rawValue)
                    && (event == "chat" || event == "quickSocial")
            } else if let questVenue = def.venueID {
                counts = questVenue == currentVenue.rawValue
                    && (event == "venueEnter"
                        || event == "jobCompleted")
            } else {
                counts = false
            }
            if counts {
                advanceQuest(id: def.id, by: 1)
            }
        }
    }

    /// Add progress to one quest and pay it out once
    /// the target is reached. Coin reward reads the
    /// rewards table by quest id over the definition;
    /// gems, XP and target read quest.<id>.* numbers
    /// over the definition.
    func advanceQuest(id: String, by amount: Int) {
        guard configFlag("feature.quests", true),
              let def = questDefs.first(where: { $0.id == id }),
              !completedQuestIDs.contains(id) else { return }
        let target = max(1, configInt(
            "quest.\(id).targetCount", def.targetCount))
        let progress = min(
            target, (questProgress[id] ?? 0) + max(1, amount))
        questProgress[id] = progress
        if progress < target {
            persistPackEconomy()
            return
        }
        completedQuestIDs.insert(id)
        let coinReward = VelvetPackStore.reward(
            "quest.\(id).rewardCoins",
            VelvetPackStore.reward(id, def.rewardCoins))
        let gemReward = max(0, configInt(
            "quest.\(id).rewardGems", def.rewardGems))
        let xpReward = max(0, configInt(
            "quest.\(id).rewardXP", def.rewardXP))
        let questTitle = configText(
            "quest.\(id).title", def.title)
        if coinReward > 0 {
            earnCoins(coinReward, label: questTitle)
        }
        gems += gemReward
        xp += xpReward
        persistPackEconomy()
        showCityToast(configText(
            "quest.completedToast", "Quest complete: {title}")
            .replacingOccurrences(of: "{title}",
                                  with: questTitle))
        applyRuleActions(
            trigger: "questCompleted",
            extra: ["quest.progress": Double(progress),
                    "quest.target": Double(target),
                    "quest.rewardCoins": Double(coinReward),
                    "quest.rewardGems": Double(gemReward),
                    "quest.rewardXP": Double(xpReward)])
        applyRuleActions(trigger: "quest.\(id).completed")
    }

    private func persistPackEconomy() {
        let defaults = UserDefaults.standard
        defaults.set(gems, forKey: "vc.economy.gems")
        defaults.set(xp, forKey: "vc.economy.xp")
        defaults.set(Array(completedQuestIDs).sorted(),
                     forKey: "vc.quests.completed")
        if let data = try? JSONEncoder().encode(questProgress) {
            defaults.set(data, forKey: "vc.quests.progress")
        }
        if let data = try? JSONEncoder().encode(ruleFlags) {
            defaults.set(data, forKey: "vc.rules.flags")
        }
        if let data = try? JSONEncoder().encode(ruleTexts) {
            defaults.set(data, forKey: "vc.rules.texts")
        }
    }

    private func loadPackEconomy() {
        let defaults = UserDefaults.standard
        gems = max(0, defaults.integer(forKey: "vc.economy.gems"))
        xp = max(0, defaults.integer(forKey: "vc.economy.xp"))
        completedQuestIDs = Set(
            defaults.stringArray(forKey: "vc.quests.completed")
                ?? [])
        if let data = defaults.data(forKey: "vc.quests.progress"),
           let saved = try? JSONDecoder().decode(
               [String: Int].self, from: data) {
            questProgress = saved
        }
        if let data = defaults.data(forKey: "vc.rules.flags"),
           let saved = try? JSONDecoder().decode(
               [String: Bool].self, from: data) {
            ruleFlags = saved
        }
        if let data = defaults.data(forKey: "vc.rules.texts"),
           let saved = try? JSONDecoder().decode(
               [String: String].self, from: data) {
            ruleTexts = saved
        }
    }

    /// Venue model load with pack interior override: try
    /// the config-named interior asset first, then the
    /// shipped venue file, so a broken pack interior never
    /// drops the player into the fallback room. AssetLoader
    /// itself already falls back pack file to bundle file
    /// for whichever name is loading.
    private func loadVenueModel(interiorAsset: String,
                                venue: Venue)
        async -> (model: Entity, assetName: String)? {
        if let model = await AssetLoader.loadVenueClone(
            named: interiorAsset) {
            return (model, interiorAsset)
        }
        guard interiorAsset != venue.assetName,
              let model = await AssetLoader.loadVenueClone(
                named: venue.assetName) else { return nil }
        return (model, venue.assetName)
    }

    private let traffic = TrafficSystem()
    private let streetCrowd = StreetCrowdSystem()
    private let playerCar = PlayerCarSystem()
    private let cityAudio = CityAudio()
    private let cityChunks = CityChunkStreamer()
    private let google3DTiles = Google3DTilesStreamer()
    private let realMiamiStreet = RealMiamiStreetLayer()
    private var daylight: Float = 1
    private var duskIBLApplied = false
    private var lastPublishedClockMinute = -1
    private var nearbyVenue: CityVenueSpot?
    private var cityToastEndsAt: Float = 0
    private var plazaTipCooldownUntil: Float = 0
    private var arenaCheerCooldownUntil: Float = 0
    var activeVenueSpot: CityVenueSpot? { nearbyVenue }

    /// World positions of named Miami street locals for radar dots.
    var streetLocalMapPositions: [SIMD3<Float>] {
        venueNPCBrains.compactMap { (npcID, brain) in
            venueNPCVenue[npcID] == .street ? brain.position : nil
        }
    }

    @MainActor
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
    private var nextStreetNPCStreamCheckAt: Float = 0

    // Animated effects collected by name after scene build
    private var tiles: [ModelEntity] = []
    private var movingHeads: [Entity] = []
    private var laserPivots: [Entity] = []
    private var laserHolders: [Entity] = []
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
    private var loadingPlayerGender: PlayerGender?
    private var onDemandLoading: Set<String> = []
    private var npcDanceLastShown: [String: Float] = [:]
    // STREET-EXIT FIX state, used only by the venue
    // switching section below: deferred street load
    // generation, club residency shed on street entry
    // and its reload generation on club return.
    private var streetLoadGeneration = 0
    private var clubResidencyUnloaded = false
    private var clubReloadGeneration = 0
    /// Bumped whenever the player leaves the club so an
    /// in-flight launch stream cannot reinstall cast,
    /// signs, props or effects into another venue.
    private var launchStreamGeneration = 0
    private var venueNPCLoadGeneration = 0
    private var memoryPressureActive = false
    private var launchStreamFinished = false
    private var signEntities: [String: Entity] = [:]
    private var clubEffectsInstalled = false
    private var lastHaloColour: UIColor?
    private var lastReflectionColours: [Int: UIColor] = [:]
    // Shared effect materials, allocated once. Per-frame
    // UnlitMaterial allocation churned pipeline states.
    private let sharedTileMaterials: [UnlitMaterial] =
        ClubScene.tilePalette.map { UnlitMaterial(color: $0) }
    private let sharedStrobeOn = UnlitMaterial(
        color: UIColor(white: 1, alpha: 1))
    private let sharedStrobeOff = UnlitMaterial(
        color: UIColor(white: 0.18, alpha: 1))
    private let sharedBlinderOn = UnlitMaterial(
        color: UIColor(red: 1, green: 0.88, blue: 0.70, alpha: 1))
    private let sharedBlinderOff = UnlitMaterial(
        color: UIColor(white: 0.15, alpha: 1))
    private var fxStep: Int = 0
    private var nextTileChangeAt: Float = 0
    private var nextLightChangeAt: Float = 0

    // Player and camera state
    private var playerPosition = VenueLayout.layout(for: .apartment).spawn
    private var playerYaw: Float = VenueLayout.layout(for: .apartment).spawnYaw
    private var cameraYaw: Float = 0
    private var cameraPitch: Float = CityCamera.defaultPitch
    /// Player walk speed, player.walkSpeed in a pack.
    private var moveSpeed: Float {
        Float(max(0, configNumber("player.walkSpeed", 4.6)))
    }

    private var emoteDuration: Float {
        Float(max(0.05, configNumber(
            "player.emoteDurationSeconds", 0.9)))
    }
    private var walkSpeedCurrent: Float = 0
    private var cameraSmoothedPosition = SIMD3<Float>(0, 2.15, 6)
    private var cameraSmoothedTarget = SIMD3<Float>(0, 1.45, 0)
    private var cameraLiveForward = SIMD3<Float>(0, 0, -1)
    private var cameraLiveRight = SIMD3<Float>(1, 0, 0)
    private var lastCameraDt: Float = 1.0 / 30.0
    private var cameraSnapNext = true
    private var orbitIdleSeconds: Float = 10
    private var isPlayerMoving = false
    private var seatedSeat: VenueLayout.Seat?
    private var standPosition = VenueLayout.layout(for: .apartment).spawn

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

    // Frame loop. `deinit` is nonisolated under Swift 6,
    // so the link is stored unsafely and invalidated
    // through `assumeIsolated` on the main thread.
    nonisolated(unsafe) private var displayLink: CADisplayLink?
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
        audioMuted = cityAudio.isMuted
        let wallet = PlayerStore.loadWallet()
        coins = wallet.coins
        transactions = wallet.transactions
        ownedItemIDs = PlayerStore.loadOwnedItemIDs()
        equippedRingID = PlayerStore.loadEquippedRingID()
        jobProgress = PlayerStore.loadJobProgress()
        loadPackEconomy()
        applyRuleActions(trigger: "launch")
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
        // iOS jetsams the app. On-demand clips unload;
        // core scene stays.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleMemoryWarning),
            name: UIApplication.didReceiveMemoryWarningNotification,
            object: nil)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleThermalChange),
            name: ProcessInfo.thermalStateDidChangeNotification,
            object: nil)
        PerformanceGovernor.shared.start()
        deviceTierLabel = DeviceProfile.hudLabel
        publishCityClock(force: true)
        startLoop()
    }

    deinit {
        // Only touch the display-link token and
        // NotificationCenter. RealityKit, governor and
        // HUD state stay on the main actor.
        let link = displayLink
        displayLink = nil
        MainActor.assumeIsolated {
            link?.invalidate()
        }
        NotificationCenter.default.removeObserver(self)
    }

    /// Shed optional residency before iOS jetsams the
    /// process. Core venue, player idle/walk and the
    /// current capsule fallbacks stay so the scene never
    /// goes blank.
    ///
    /// `#selector` handlers are `nonisolated` under Swift 6
    /// even though UIKit posts this warning on the main
    /// thread. RealityKit clip unloads and the car cache
    /// stay on the main actor, so the trim runs there
    /// before this callback returns and jetsam can fire.
    @objc private nonisolated func handleMemoryWarning() {
        runOnMainActor {
            self.trimResidencyForMemoryWarning()
        }
    }

    /// Thermal notifications arrive on the main thread,
    /// but Swift 6 still treats `#selector` as
    /// `nonisolated`. Hop before touching the governor,
    /// display link, or Metal layers.
    @objc private nonisolated func handleThermalChange() {
        runOnMainActor {
            PerformanceGovernor.shared.handleThermalChange()
            self.applyFrameRateCap()
            self.deviceTierLabel = DeviceProfile.hudLabel
        }
    }

    @MainActor
    private func trimResidencyForMemoryWarning() {
        memoryPressureActive = true
        playerRig.unloadClip(.dance)
        playerRig.unloadClip(.sit)
        for npc in NPCData.all
        where !npc.dancesOnFloor && !npc.carriesSign {
            npcBrains[npc.id]?.rig.unloadClip(.dance)
        }
        for brain in venueNPCBrains.values {
            brain.rig.unloadClip(.dance)
            brain.rig.unloadClip(.walk)
        }
        tintOriginalMaterials.removeAll()
        tintOriginalHairScales.removeAll()
        AssetLoader.purgeOptionalCaches()
        shedOptionalClubEffects()
        if currentVenue != .street {
            streetLoadGeneration += 1
            traffic.unload()
            playerCar.unload()
            streetCrowd.unload()
            cityChunks.unload()
            google3DTiles.unload()
            realMiamiStreet.unload()
            AssetLoader.purgeCarCache()
        } else {
            // Stop further street streaming; already
            // visible cars stay so the road is not empty.
            streetLoadGeneration += 1
            streetCrowd.shedForMemoryWarning()
            google3DTiles.shedForMemoryWarning()
        }
        assetStatus = "Memory trimmed to stay alive"
    }

    /// Re-enter the main actor from a `nonisolated` UIKit
    /// callback. Memory warnings arrive on the main thread,
    /// so `assumeIsolated` keeps the trim synchronous.
    private nonisolated func runOnMainActor(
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

    // MARK: - Scene assembly

    /// Builds the procedural club synchronously at ClubLayout
    /// size, so frame one already shows the big room, animated
    /// tiles, beams and capsule avatars standing on the dance
    /// floor. USDZ assets then swap in per file.
    func buildScene() -> Entity {
        if let sceneRoot { return sceneRoot }
        let root = ClubScene.build()
        sceneRoot = root
        RenderScale.applyToVisibleMetalLayers()
        proceduralClub = root.findEntity(named: "proceduralClub")
        collectEffects(in: root)

        // Venue lights and door markers for the starting venue.
        let lights = VenueScene.makeVenueLights()
        VenueScene.placeVenueLights(lights, layout: currentLayout)
        root.addChild(lights)
        venueLights = lights
        let markers = VenueScene.makeDoorMarkers(
            layout: currentLayout)
        root.addChild(markers)
        doorMarkerGroup = markers
        if currentVenue != .club {
            let fallback = VenueScene.makeFallbackRoom(layout: currentLayout)
            root.addChild(fallback)
            venueHolders[currentVenue] = fallback
            unloadClubResidencyForStreet()
        }

        playerRig.installCapsule(AvatarFactory.makeAvatar(
            bodyColor: UIColor(red: 0.95, green: 0.75, blue: 0.20, alpha: 1),
            skinColor: UIColor(red: 0.55, green: 0.36, blue: 0.24, alpha: 1),
            hairColor: UIColor(red: 0.06, green: 0.05, blue: 0.05, alpha: 1)))
        playerRig.root.position = playerPosition
        playerRig.root.orientation = simd_quatf(
            angle: playerYaw, axis: SIMD3<Float>(0, 1, 0))
        root.addChild(playerRig.root)

        playerMarker = nil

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
        cityEnvironment.bindSceneRoot(root)
        root.addChild(traffic.root)
        root.addChild(streetCrowd.root)
        root.addChild(playerCar.root)
        root.addChild(cityChunks.root)
        google3DTiles.attach(to: root)
        realMiamiStreet.attach(to: root)
        ownedCarName = playerCar.activeKind?.title ?? ""
        // Traffic and showroom cars stream in only when
        // the player enters the street. Loading 38 car
        // meshes beside the club cast crashed launch.

        let cameraEntity = Entity()
        var cameraComponent = PerspectiveCameraComponent()
        // Horizontal FOV keeps a cinematic ~75 degree frame on
        // 19.5:9 landscape phones. A 62 degree vertical lens
        // became a wide fish-eye once the long axis was width.
        cameraComponent.fieldOfViewOrientation = .vertical
        cameraComponent.fieldOfViewInDegrees =
            CityCamera.fovDegrees
        cameraComponent.near = Float(VelvetPackStore.number("camera.near", 0.1))
        cameraComponent.far = Float(VelvetPackStore.number("camera.far", 4800))
        cameraEntity.components.set(cameraComponent)
        root.addChild(cameraEntity)
        camera = cameraEntity
        applyServerScene(root: root)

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
        laserPivots = []
        laserHolders = []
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
            } else if entity.name.hasPrefix("laserHolder_") {
                laserHolders.append(entity)
            } else if entity.name.hasPrefix("laser_") {
                laserPivots.append(entity)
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
        laserPivots.sort { $0.name < $1.name }
        laserHolders.sort { $0.name < $1.name }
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

    /// Live Jetsam headroom in MB from
    /// `os_proc_available_memory()`. Optional streams
    /// check this before parsing another USDZ.
    func availableMemoryMB() -> Double {
        MemoryBudget.availableMemoryMB()
    }

    private func hasMemoryHeadroom(
        for stage: MemoryBudget.Stage) -> Bool {
        MemoryBudget.allows(stage, footprintMB: physFootprintMB())
    }

    /// Drops lasers and layered lights under memory
    /// pressure. Tiles and the four moving-head spots
    /// stay so the club still reads as a club.
    private func shedOptionalClubEffects() {
        for pivot in laserPivots { pivot.removeFromParent() }
        laserPivots = []
        for holder in laserHolders { holder.removeFromParent() }
        laserHolders = []
        for up in stageUps { up.removeFromParent() }
        stageUps = []
        for glow in platformGlows { glow.removeFromParent() }
        platformGlows = []
        for halo in ledHalos { halo.removeFromParent() }
        ledHalos = []
        for streak in reflections { streak.removeFromParent() }
        reflections = []
        for panel in strobes { panel.removeFromParent() }
        strobes = []
        for panel in blinders { panel.removeFromParent() }
        blinders = []
        clubEffectsInstalled = false
    }

    /// Resident memory of this process in MB, from Mach
    /// task info. The loading screen and optional streams
    /// check this watermark before adding residency:
    /// optional streams defer under pressure,
    /// exactly like a streaming pool budget.
    /// Jetsam footprint in MB (`phys_footprint`).
    /// Breadcrumbs persist this instead of resident_size.
    func physFootprintMB() -> Double {
        let footprint = MemoryBudget.physFootprintMB()
        if footprint > 0 { return footprint }
        return residentMemoryMB()
    }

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
        defaults.set(physFootprintMB(),
                     forKey: "vc.loading.mb")
        defaults.set(MemoryBudget.availableMemoryMB(),
                     forKey: "vc.loading.availableMB")
        defaults.synchronize()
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
        guard !onDemandLoading.contains(key),
              !memoryPressureActive else { return }
        onDemandLoading.insert(key)
        let gender = playerGender
        Task { @MainActor in
            if memoryPressureActive { 
                onDemandLoading.remove(key)
                return
            }
            if hasMemoryHeadroom(for: .secondaryAnimation),
               let clip = await AssetLoader.loadClipClone(
                named: "player-\(gender.rawValue)-\(stem)"),
               playerGender == gender,
               !memoryPressureActive {
                playerRig.installClip(
                    clipState, entity: clip,
                    startAnimation: false)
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
        let key = "npc-\(npc.id)-dance"
        guard !onDemandLoading.contains(key),
              !memoryPressureActive else { return }
        onDemandLoading.insert(key)
        Task { @MainActor in
            if hasMemoryHeadroom(for: .secondaryAnimation),
               let clip = await AssetLoader.loadClipClone(
                named: "npc-\(npc.model.rawValue)-dance"),
               currentVenue == .club,
               !clubResidencyUnloaded,
               !memoryPressureActive,
               let current = npcBrains[npc.id] {
                current.rig.installClip(.dance, entity: clip)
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
        guard !onDemandLoading.contains(key),
              !memoryPressureActive else { return }
        onDemandLoading.insert(key)
        Task { @MainActor in
            if hasMemoryHeadroom(for: .secondaryAnimation),
               let clip = await AssetLoader.loadClipClone(
                named: "npc-\(npc.model.rawValue)-dance"),
               venueNPCVenue[npc.id] == currentVenue,
               !memoryPressureActive,
               let current = venueNPCBrains[npc.id] {
                current.rig.installClip(.dance, entity: clip)
                if elapsed < danceEndsAt {
                    current.rig.show(.dance)
                }
            }
            onDemandLoading.remove(key)
        }
    }

    /// Radical safe launch sequence. The build before
    /// lasers opened the club; the laser build died at
    /// Loading your character, because the full effect
    /// rig built synchronously, club materials rewrote,
    /// then the first skeleton parsed, installed, tinted
    /// and animated in one pile-up. Now: club geometry
    /// only, player enters playable on the capsule, then
    /// player mesh, cast one by one, effects group by
    /// group, sign boards last, all behind gameplay with
    /// a breadcrumb and a yield between every substep.
    private func stillLaunchClub(_ generation: Int) -> Bool {
        generation == launchStreamGeneration
            && currentVenue == .club
            && !clubResidencyUnloaded
    }

    private func loadBlenderAssets() {
        launchStreamGeneration += 1
        let generation = launchStreamGeneration
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 16_000_000)
            guard let root = sceneRoot else { return }
            @MainActor func crumb(_ stage: String, _ progress: Double) {
                setLoading(progress, stage)
            }
            func yieldMs(_ ms: UInt64) async {
                try? await Task.sleep(
                    nanoseconds: ms * 1_000_000)
            }

            if currentVenue != .club {
                let startVenue = currentVenue
                let layout = VenueLayout.layout(for: startVenue)
                let interiorAsset = VelvetPackStore.config
                    .interiorAssets[startVenue.rawValue] ?? startVenue.assetName
                crumb("Loading \(startVenue.displayName)", 0.10)
                if let loadedModel = await loadVenueModel(
                    interiorAsset: interiorAsset, venue: startVenue),
                   generation == launchStreamGeneration,
                   currentVenue == startVenue {
                    let loaded = AssetLoader.makeVenueHolder(
                        from: loadedModel.model, venue: startVenue,
                        assetName: loadedModel.assetName)
                    RenderPolish.polishLoadedAsset(
                        loaded.holder, venue: startVenue)
                    venueHolders[startVenue]?.removeFromParent()
                    root.addChild(loaded.holder)
                    venueHolders[startVenue] = loaded.holder
                } else if venueHolders[startVenue] == nil {
                    let fallback = VenueScene.makeFallbackRoom(layout: layout)
                    root.addChild(fallback)
                    venueHolders[startVenue] = fallback
                }
                syncApartmentDecorVisibility(for: startVenue)
                applyVenueVisibility()
                await yieldMs(80)

                let launchGender = playerGender
                crumb("Loading your character", 0.35)
                if let entity = await AssetLoader.loadRigClone(
                    named: "player-\(launchGender.rawValue)-idle"),
                   playerGender == launchGender,
                   generation == launchStreamGeneration {
                    var visual = AssetLoader.CharacterVisual()
                    visual.idle = entity
                    playerVisuals = [launchGender: visual]
                    playerRig.installIdle(
                        entity, heightScale: 1.0,
                        polish: false, startAnimation: false)
                    playerInstalledGender = launchGender
                    await yieldMs(80)
                    applyAppearanceTint()
                    playerRig.show(.idle)
                }
                crumb("Loading movement animation", 0.65)
                if hasMemoryHeadroom(for: .secondaryAnimation),
                   let clip = await AssetLoader.loadClipClone(
                    named: "player-\(launchGender.rawValue)-walk"),
                   playerInstalledGender == launchGender,
                   generation == launchStreamGeneration {
                    playerRig.installClip(
                        .walk, entity: clip, heightScale: 1.0,
                        polish: false, startAnimation: false)
                    applyAppearanceTint()
                }
                loadVenueNPCVisuals(for: startVenue)
                applyDuskIBL(to: root)
                publishCityClock(force: true)
                updateNearestNPC()
                isLoadingAssets = false
                launchStreamFinished = true
                clearVenueBreadcrumb()
                assetStatus = "\(startVenue.displayName) ready"
                return
            }

            crumb("Launch: club geometry parse "
                + "\(AssetLoader.clubName).usdz", 0.05)
            var clubNote = "procedural club"
            if let club = await AssetLoader.loadVenueClone(
                named: AssetLoader.clubName),
               stillLaunchClub(generation) {
                crumb("Launch: club geometry install", 0.12)
                let loaded = AssetLoader.makeClubHolder(
                    from: club)
                root.addChild(loaded.holder)
                blenderClub = loaded.holder
                clubUSDZLoaded = true
                // Drop the procedural room instead of
                // leaving hundreds of unique box meshes
                // resident beside the USDZ club.
                proceduralClub?.removeFromParent()
                proceduralClub = nil
                collectClubGroups(in: loaded.holder,
                                  materialPolish: false)
                clubNote = loaded.boundsNote
            }
            applyVenueVisibility()
            await yieldMs(150)

            let heightScales: [Float] = [
                1.0, 1.0, 0.98, 1.02, 0.94, 1.05]
            func heightScale(for npc: NPC) -> Float {
                let index = NPCData.all.firstIndex {
                    $0.id == npc.id
                } ?? 0
                return heightScales[
                    index % heightScales.count]
            }

            // Player mesh: parse, install, tint and animation
            // remain four separate yielded steps before the
            // doors open so the player never enters as a capsule.
            let launchGender = playerGender
            crumb("Loading your character", 0.20)
            if let entity = await AssetLoader.loadRigClone(
                named: "player-\(launchGender.rawValue)-idle"),
               playerGender == launchGender,
               generation == launchStreamGeneration {
                crumb("Installing your character", 0.24)
                var visual = AssetLoader.CharacterVisual()
                visual.idle = entity
                playerVisuals = [launchGender: visual]
                playerRig.installIdle(
                    entity, heightScale: 1.0,
                    polish: false, startAnimation: false)
                playerInstalledGender = launchGender
                await yieldMs(160)
                crumb("Styling your character", 0.28)
                applyAppearanceTint()
                await yieldMs(140)
                crumb("Starting character animation", 0.32)
                playerRig.show(.idle)
            }
            await yieldMs(180)
            crumb("Loading movement animation", 0.36)
            if hasMemoryHeadroom(for: .secondaryAnimation),
               let clip = await AssetLoader.loadClipClone(
                named: "player-\(launchGender.rawValue)-walk"),
               playerInstalledGender == launchGender,
               generation == launchStreamGeneration {
                crumb("Installing movement animation", 0.40)
                playerRig.installClip(
                    .walk, entity: clip, heightScale: 1.0,
                    polish: false, startAnimation: false)
                applyAppearanceTint()
            }

            // Load every club NPC's real 3D idle rig sequentially
            // with yields and headroom checks before dismissing
            // the loading screen, so nobody stands in the club
            // as a capsule fallback figure.
            let sortedCast = Array(NPCData.all.sorted { a, b in
                simd_distance(a.homePosition, playerPosition)
                    < simd_distance(b.homePosition,
                                    playerPosition)
            }.prefix(DeviceProfile.budget.maxHeroNPCs))
            var castCount = 0
            let totalCast = max(sortedCast.count, 1)
            for (index, npc) in sortedCast.enumerated() {
                guard stillLaunchClub(generation) else { return }
                let stepProgress = 0.44 + 0.42 * (Double(index) / Double(totalCast))
                if !hasMemoryHeadroom(for: .castIdle) {
                    crumb("Launch: cast idle deferred, "
                        + "headroom "
                        + "\(Int(availableMemoryMB())) MB",
                        stepProgress)
                    break
                }
                await yieldMs(140)
                crumb("Loading \(npc.name) (\(index + 1)/\(sortedCast.count))",
                      stepProgress)
                if let entity = await AssetLoader.loadRigClone(
                    named: "npc-\(npc.model.rawValue)-idle"),
                   stillLaunchClub(generation),
                   let brain = npcBrains[npc.id] {
                    brain.rig.installIdle(
                        entity,
                        heightScale: heightScale(for: npc),
                        polish: false,
                        startAnimation: false)
                    castCount += 1
                    await yieldMs(100)
                    guard stillLaunchClub(generation) else { return }
                    brain.rig.show(.idle)
                }
            }

            // Core world, player and cast are now resident.
            // Open the club doors and stream secondary walk
            // clips, club effects and props behind gameplay.
            // Keep the curated Golden Hour Sunset start rather
            // than snapping to real-world night on late-night plays.
            crumb("Opening Velvet Club", 0.90)
            publishCityClock(force: true)
            isLoadingAssets = false
            assetStatus = "\(clubNote), cast \(castCount) ready"
            await yieldMs(250)

            for npc in sortedCast {
                guard stillLaunchClub(generation) else { return }
                if !hasMemoryHeadroom(for: .secondaryAnimation) {
                    crumb("Launch: cast walk deferred, "
                        + "headroom "
                        + "\(Int(availableMemoryMB())) MB",
                        0.91)
                    break
                }
                let stem = npc.carriesSign
                    ? "signwalk" : "walk"
                await yieldMs(200)
                crumb("Launch: cast \(stem) parse "
                    + "npc-\(npc.model.rawValue)-\(stem).usdz",
                    0.91)
                if let clip = await AssetLoader.loadClipClone(
                    named: "npc-\(npc.model.rawValue)-\(stem)"),
                   stillLaunchClub(generation),
                   let brain = npcBrains[npc.id] {
                    crumb("Launch: cast \(stem) install "
                        + npc.id, 0.91)
                    brain.rig.installClip(
                        npc.carriesSign ? .signWalk : .walk,
                        entity: clip,
                        polish: false,
                        startAnimation: false)
                }
            }

            // Effects last, group by group, after every
            // skeleton is already running.
            guard stillLaunchClub(generation) else { return }
            if hasMemoryHeadroom(for: .effects) {
                await installClubEffectsStaggered(into: root)
            } else {
                crumb("Launch: effects deferred, headroom "
                    + "\(Int(availableMemoryMB())) MB", 0.70)
            }
            guard stillLaunchClub(generation) else { return }

            crumb("Launch: sign boards parse "
                + "sign-board.usdz", 0.92)
            if hasMemoryHeadroom(for: .clubProps) {
                await loadSignBoards()
            }
            guard stillLaunchClub(generation) else { return }
            await yieldMs(300)
            crumb("Launch: table props parse "
                + "bottle-bucket.usdz", 0.96)
            if hasMemoryHeadroom(for: .clubProps) {
                await loadTableProps(into: root)
            }
            guard stillLaunchClub(generation) else { return }
            applyVenueVisibility()
            applyDuskIBL(to: root)
            crumb("Launch: complete", 1.0)
            launchStreamFinished = true
            UserDefaults.standard.set(
                false, forKey: "vc.loading.incomplete")
            UserDefaults.standard.synchronize()
            assetStatus = "\(clubNote), cast \(castCount), "
                + "\(Int(physFootprintMB())) MB footprint, "
                + "\(Int(availableMemoryMB())) MB headroom"
        }
    }

    /// Installs tiles and heads, then lasers, then the
    /// layered lights and club material polish, with a
    /// breadcrumb and yield between groups. Used by
    /// launch and club return. Idempotent.
    private func installClubEffectsStaggered(
        into root: Entity) async {
        guard !clubEffectsInstalled else { return }
        guard currentVenue == .club, !clubResidencyUnloaded
        else { return }
        guard hasMemoryHeadroom(for: .effects) else { return }
        clubEffectsInstalled = true
        persistBreadcrumb(
            "Effects: tiles and moving heads install",
            progress: 0.70)
        ClubScene.addTileAndHeadEffects(to: root)
        collectEffects(in: root)
        applyVenueVisibility()
        try? await Task.sleep(nanoseconds: 400_000_000)
        guard currentVenue == .club, !clubResidencyUnloaded
        else { return }
        persistBreadcrumb(
            "Effects: lasers install 16 shared materials",
            progress: 0.76)
        ClubScene.addLaserEffects(to: root)
        collectEffects(in: root)
        applyVenueVisibility()
        try? await Task.sleep(nanoseconds: 400_000_000)
        guard currentVenue == .club, !clubResidencyUnloaded
        else { return }
        persistBreadcrumb(
            "Effects: layered lights install",
            progress: 0.82)
        ClubScene.addLayeredEffects(to: root)
        collectEffects(in: root)
        applyVenueVisibility()
        try? await Task.sleep(nanoseconds: 400_000_000)
        guard currentVenue == .club, !clubResidencyUnloaded
        else { return }
        if let holder = blenderClub {
            persistBreadcrumb(
                "Effects: club material polish",
                progress: 0.86)
            RenderPolish.polishLoadedAsset(
                holder, venue: .club)
            collectClubGroups(in: holder,
                              materialPolish: true)
        }
        applyVenueVisibility()
    }

    /// Named groups inside the club USDZ for beat animation.
    /// Club beam and haze groups switch off, neon groups dim
    /// so the ceiling strip grid stops shouting over the
    /// room. Moving head spotlights carry the light.
    private func collectClubGroups(in holder: Entity,
                                   materialPolish: Bool = false) {
        clubTileGroups = []
        clubBeamGroups = []
        func walk(_ entity: Entity) {
            if entity.name.hasPrefix("DanceTiles_") {
                clubTileGroups.append(entity)
                // Dark saturated tiles under the lasers,
                // same palette as the procedural floor.
                // Absolute colours, so recollecting the
                // groups never darkens them twice. PBR
                // roughness and texture stay, only the
                // base tint and emissive drop.
                let suffix = String(entity.name.dropFirst(11))
                let dark: [String: UIColor] = [
                    "green": UIColor(red: 0.0, green: 0.34, blue: 0.13, alpha: 1),
                    "magenta": UIColor(red: 0.40, green: 0.02, blue: 0.19, alpha: 1),
                    "cyan": UIColor(red: 0.0, green: 0.28, blue: 0.40, alpha: 1),
                    "purple": UIColor(red: 0.17, green: 0.03, blue: 0.40, alpha: 1),
                    "gold": UIColor(red: 0.40, green: 0.26, blue: 0.05, alpha: 1)
                ]
                if materialPolish, let color = dark[suffix] {
                    darkenDanceTiles(color, in: entity)
                }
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
                if materialPolish, let color = dim[suffix] {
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

    /// One dance tile group recoloured dark and saturated
    /// in place, keeping its PBR surface. Emissive drops
    /// with the tint so the tiles stop outshining the
    /// lasers and the crowd standing on them.
    private func darkenDanceTiles(_ color: UIColor,
                                  in entity: Entity) {
        if let model = entity as? ModelEntity,
           var component = model.model {
            component.materials = component.materials.map {
                material in
                if var pbr = material
                    as? PhysicallyBasedMaterial {
                    pbr.baseColor.tint = color
                    pbr.emissiveColor = .init(color: color)
                    pbr.emissiveIntensity = 0.55
                    return pbr
                }
                if var simple = material as? SimpleMaterial {
                    simple.color.tint = color
                    return simple
                }
                if var unlit = material as? UnlitMaterial {
                    unlit.color.tint = color
                    return unlit
                }
                return material
            }
            model.model = component
        }
        for child in entity.children {
            darkenDanceTiles(color, in: child)
        }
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
        guard clubPropEntities.isEmpty else { return }
        for spot in spots {
            if let bucket = await AssetLoader.loadRigidClone(named: "bottle-bucket") {
                guard currentVenue == .club,
                      !clubResidencyUnloaded else { return }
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
            if signEntities[npc.id] != nil { continue }
            guard let sign = await AssetLoader.loadRigidClone(named: "sign-board"),
                  currentVenue == .club,
                  !clubResidencyUnloaded,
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
        var swapped = visual
        if let idle = visual.idle {
            swapped.idle = idle.clone(recursive: true)
        }
        if let walk = visual.walk {
            swapped.walk = walk.clone(recursive: true)
        }
        if playerRig.install(swapped, heightScale: 1.0) {
            playerInstalledGender = playerGender
            // Tint originals stay cached by entity. Both
            // gender models are reused on swap, so clearing
            // would recapture already tinted materials as
            // the originals and compound the tint.
            playerRig.show(.idle)
            applyAppearanceTint()
            playerRig.setAvatarVisible(true)
            if !playerRig.hasClip(.walk) {
                loadPlayerBody(playerGender)
            }
        }
    }

    /// Streams the requested player body clip by clip:
    /// idle swaps in first, walk, dance and sit follow.
    private func loadPlayerBody(_ gender: PlayerGender) {
        guard loadingPlayerGender != gender else { return }
        loadingPlayerGender = gender
        Task { @MainActor in
            if let entity = await AssetLoader.loadRigClone(
                named: "player-\(gender.rawValue)-idle") {
                var visual = AssetLoader.CharacterVisual()
                visual.idle = entity
                playerVisuals = [gender: visual]
                if playerGender == gender,
                   playerRig.install(visual, heightScale: 1.0,
                                     polish: false) {
                    playerInstalledGender = gender
                    try? await Task.sleep(
                        nanoseconds: 300_000_000)
                    applyAppearanceTint()
                    try? await Task.sleep(
                        nanoseconds: 300_000_000)
                    playerRig.show(.idle)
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
                      hasMemoryHeadroom(for: .secondaryAnimation),
                      let clip = await AssetLoader.loadClipClone(
                        named: "player-\(gender.rawValue)-\(stem)")
                else { continue }
                playerRig.installClip(clipState, entity: clip,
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
        cameraYaw -= deltaX * Float(configNumber(
            "camera.orbitSensitivityX", 0.005))
        // Gentle pitch band: standard third-person everywhere, never zoomed or top-down.
        cameraPitch = min(max(cameraPitch + deltaY * Float(
            configNumber("camera.orbitSensitivityY", 0.003)),
                              CityCamera.minPitch),
                          CityCamera.maxPitch)
        orbitIdleSeconds = 0
    }

    func startDance() {
        guard !isDriving, !isLoadingAssets,
              configFlag("feature.dance", true) else { return }
        if isSeated { standUp() }
        danceEndsAt = elapsed + Float(max(0.1, configNumber(
            "player.danceDurationSeconds", 4)))
        cityAudio.playSFX(.dance, volume: 0.78)
        Haptics.heavy()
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
        awardPlazaDanceTips()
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
        cityAudio.playSFX(.sit, volume: 0.65)
        Haptics.tap()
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
        cityAudio.playSFX(.sit, volume: 0.55)
        Haptics.tap()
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
    /// a person.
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
        } else {
            for (npcID, brain) in venueNPCBrains
            where npcID != id
                && venueNPCVenue[npcID] == currentVenue
                && (currentVenue != .street || brain.rig.root.isEnabled) {
                people.append(SIMD2<Float>(brain.position.x,
                                           brain.position.z))
            }
            if currentVenue == .street {
                for pos in streetCrowd.activePositions {
                    if hypot(pos.x - playerPosition.x,
                             pos.z - playerPosition.z) <= 28 {
                        people.append(SIMD2<Float>(pos.x, pos.z))
                    }
                }
            }
        }
        return people
    }

    func startEmote() {
        emoteEndsAt = elapsed + emoteDuration
        emoteVisible = true
        cityAudio.playSFX(.emoteHappy, volume: 0.72)
        Haptics.medium()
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
        guard !clean.isEmpty, !isTyping,
              configFlag("feature.chat", true) else { return }
        let npc = chatNPC
        cityAudio.playSFX(.npcGreet, volume: 0.62)
        Haptics.tap()
        triggerSocialClip(
            playerClip: .talk, npc: npc, npcClip: .talk,
            duration: Float(max(0.1, configNumber(
                "chat.socialClipDurationSeconds", 3.2))))
        guard let personality = NPCBrainData.personality(for: npc.id)
        else {
            // Venue NPC without a Phase 4 personality yet:
            // answer from its local reply lines so chat is
            // never a dead button.
            chatMessages.append(ChatMessage(fromPlayer: true, text: line))
            guard !npc.replies.isEmpty else { return }
            let reply = npc.replies[chatMessages.count % npc.replies.count]
            chatMessages.append(ChatMessage(fromPlayer: false, text: reply))
            advanceQuests(event: "chat", npcID: npc.id)
            applyRuleActions(trigger: "chat")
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
            chatNotice = configText(
                "chat.dailyCapNotice",
                "Daily bond cap reached. Come back tomorrow.")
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
        advanceQuests(event: "chat", npcID: npc.id)
        applyRuleActions(
            trigger: "chat",
            extra: ["chat.points": Double(outcome.points),
                    "relationship.score": Double(state.score),
                    "relationship.conversations":
                        Double(state.conversations)])

        let replyText = outcome.reply
        // Capture only Sendable values. `NPC` holds UIColor
        // and cannot cross a Swift 6 DispatchQueue `@Sendable`
        // closure. Stay on the main actor with Task.sleep.
        let npcID = npc.id
        let replyDelay = max(0, configNumber(
            "chat.replyDelaySeconds", 0.7))
        Task { @MainActor [weak self] in
            try? await Task.sleep(
                nanoseconds: UInt64(
                    replyDelay * 1_000_000_000))
            guard let self else { return }
            var updated = self.npcMemory(for: npcID)
            updated.appendChat(fromPlayer: false, text: replyText)
            self.npcMemories[npcID] = updated
            NPCMemoryStore.saveAll(self.npcMemories)
            if self.chatNPC.id == npcID {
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
            chatNotice = configText(
                "relationship.proposalAccepted",
                "{name} said yes. Book the chapel.")
                .replacingOccurrences(of: "{name}",
                                      with: npc.name)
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
            chatNotice = configText(
                "relationship.marryWrongVenue",
                "Go to Velvet Chapel to marry.")
            return
        }
        let npc = chatNPC
        var state = relationshipState(for: npc.id)
        guard RelationshipEngine.canMarry(state) else {
            let threshold = RelationshipEngine
                .gate(to: .married)?.score ?? 90
            chatNotice = "Wedding needs Engaged stage and score \(threshold)."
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
        chatNotice = configText(
            "relationship.marriedNotice",
            "Married. Pastor Eli did the honours.")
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
        applyFrameRateCap(on: link)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func applyFrameRateCap(on link: CADisplayLink? = nil) {
        let cap = Float(PerformanceGovernor.shared.effectiveFPS)
        let target = link ?? displayLink
        target?.preferredFrameRateRange = CAFrameRateRange(
            minimum: cap, maximum: cap, preferred: cap)
    }

    /// CADisplayLink selectors are `nonisolated` under
    /// Swift 6. The link is added to the main run loop,
    /// so the hop stays synchronous.
    @objc private nonisolated func step(_ link: CADisplayLink) {
        // Display links added to the main run loop always
        // fire on the main thread. CADisplayLink is not
        // Sendable, so read the timestamp (a Sendable
        // Double) before the actor hop instead of sending
        // the link itself into the isolated closure.
        let timestamp = link.timestamp
        MainActor.assumeIsolated {
            self.performStep(timestamp: timestamp)
        }
    }

    private func performStep(timestamp: CFTimeInterval) {
        if lastTimestamp == 0 {
            lastTimestamp = timestamp
            fpsWindowStart = timestamp
            return
        }
        // No software gate. The preferred 30 Hz range
        // above is the cap; a fixed-grid skip loop was
        // added in the crashing build and is removed.
        // dt clamp below bounds every step regardless
        // of callback rate.
        // dt clamp: never simulate more than 1/20 s in
        // one step, so a hitch cannot tunnel movement.
        let rawDt = timestamp - lastTimestamp
        lastTimestamp = timestamp
        guard rawDt.isFinite, rawDt > 0 else { return }
        // dt clamp: never simulate more than 1/20 s in
        // one step, so a hitch cannot tunnel movement.
        let dt = Float(min(rawDt, 1.0 / 20.0))
        lastCameraDt = dt
        orbitIdleSeconds += dt
        elapsed += dt
        PerformanceGovernor.shared.tickNominalHold()
        applyFrameRateCap()
        if MemoryBudget.shouldEmergencyShed(
            footprintMB: physFootprintMB()),
           !memoryPressureActive {
            trimResidencyForMemoryWarning()
        }

        if isLoadingAssets {
            // Loading screen holds input and gameplay
            // until the core is resident. Effects and
            // camera stay alive behind it, nothing moves.
            stickVector = .zero
            updateEffects()
            updateCamera()
            updateFrameCounter(now: timestamp)
            return
        }
        if previewMode {
            // Creator preview: player turns on the spot,
            // camera drifts slowly the other way.
            playerYaw += dt * Float(configNumber(
                "player.previewTurnRate", 0.6))
            cameraYaw -= dt * Float(configNumber(
                "camera.previewDriftRate", 0.15))
        }
        daylight = cityEnvironment.update(
            dt: dt, venue: currentVenue,
            playerPosition: playerPosition)
        publishCityClock(force: false)
        let activeCarPosition: SIMD3<Float>? = playerCar.activeKind != nil
            ? playerCar.position : nil
        streetCrowd.update(
            dt: dt,
            venue: currentVenue,
            playerPosition: playerPosition,
            playerCarPosition: activeCarPosition)
        var streetPedestrians: [SIMD3<Float>] = []
        if currentVenue == .street {
            for (npcID, brain) in venueNPCBrains
            where venueNPCVenue[npcID] == .street && brain.rig.root.isEnabled {
                streetPedestrians.append(brain.position)
            }
            streetPedestrians.append(contentsOf: streetCrowd.activePositions)
            refreshStreetNPCVisualsIfNeeded(force: false)
        }
        traffic.update(
            dt: dt, venue: currentVenue,
            playerPosition: playerPosition,
            daylight: daylight,
            trafficGreen: cityEnvironment.trafficGreenForEastWest
                && !cityEnvironment.trafficYellowForEastWest,
            audio: cityAudio,
            playerCarPosition: activeCarPosition,
            npcPositions: streetPedestrians,
            cameraYaw: cameraYaw)
        let walkSpeed: Float
        if isDriving || isSeated || !isPlayerMoving {
            walkSpeed = 0
        } else {
            walkSpeed = moveSpeed * min(simd_length(stickVector), 1)
        }
        cityAudio.update(venue: currentVenue,
                         daylight: daylight,
                         playerPosition: playerPosition,
                         elapsed: dt,
                         walkSpeed: walkSpeed,
                         driving: isDriving)
        RooftopFire.update(elapsed: elapsed, venue: currentVenue)
        ServerSceneDSL.tick(dt: dt)
        if currentVenue == .street { GerstnerWater.update(time: elapsed) }
        updateSimsNeeds(dt: dt)
        if elapsed >= nextRuleTickAt {
            nextRuleTickAt = elapsed + Float(max(0.1,
                configNumber("rules.tickIntervalSeconds", 1)))
            applyRuleActions(trigger: "tick")
        }
        let streamForwardXZ: SIMD2<Float>
        let streamSpeed: Float
        if isDriving {
            let sign: Float = playerCar.speed < -0.5 ? -1 : 1
            streamForwardXZ = SIMD2<Float>(
                playerCar.forward.x * sign,
                playerCar.forward.z * sign)
            streamSpeed = abs(playerCar.speed)
        } else {
            streamForwardXZ = SIMD2<Float>(sin(playerYaw), cos(playerYaw))
            streamSpeed = walkSpeed
        }
        let real3DActive = currentVenue == .street && Google3DTilesConfig.isActive
        let hybridActive = real3DActive && Google3DTilesConfig.hybridModeEnabled
        if real3DActive {
            google3DTiles.applyAtmosphere(cityEnvironment.atmosphere)
            google3DTiles.update(
                playerPosition: playerPosition,
                venue: currentVenue,
                footprintMB: physFootprintMB(),
                dt: dt)
            if google3DTilesStatus != google3DTiles.statusMessage {
                google3DTilesStatus = google3DTiles.statusMessage
            }
            if google3DTilesAttribution != google3DTiles.attributionText {
                google3DTilesAttribution = google3DTiles.attributionText
            }
            if hybridActive {
                realMiamiStreet.update(
                    playerPosition: playerPosition,
                    venue: currentVenue)
            } else if realMiamiStreet.root.isEnabled {
                realMiamiStreet.unload()
            }
            if google3DTiles.visibleTileCount > 0 && cityChunks.root.isEnabled {
                cityChunks.unload()
            }
        } else {
            if !google3DTilesAttribution.isEmpty {
                google3DTilesAttribution = ""
            }
            if realMiamiStreet.root.isEnabled {
                realMiamiStreet.unload()
            }
            cityChunks.update(
                playerPosition: playerPosition,
                venue: currentVenue,
                footprintMB: physFootprintMB(),
                dt: dt,
                forwardXZ: streamForwardXZ,
                speed: streamSpeed,
                hybridNearOnly: false)
            cityChunks.applyAtmosphere(
                cityEnvironment.atmosphere, force: false)
        }
        playerMapPosition = playerPosition
        playerMapYaw = playerYaw
        cameraMapYaw = cameraYaw
        updateMapWaypoint()
        updatePlayer(dt: dt)
        updateNPCs(dt: dt)
        updateEffects()
        updateCamera()
        // Simulation budget, Sims style: prompts and
        // nearest-NPC checks run at 5 Hz, not per frame.
        // Movement and animation stay per frame.
        if elapsed >= nextPromptCheckAt {
            nextPromptCheckAt = elapsed + Float(max(0.02,
                configNumber("ui.promptCheckIntervalSeconds",
                             0.2)))
            updateNearestNPC()
            if currentVenue == .club {
                updateNearbyJob()
            }
            updateOpenWorldPrompts()
        }
        if currentVenue == .club {
            updateBottleRoute()
        } else if nearbyJob != nil {
            // Job zones are club coordinates. Never offer a
            // club job at matching coordinates elsewhere.
            nearbyJob = nil
        }
        updateFrameCounter(now: timestamp)

        if emoteVisible && elapsed > emoteEndsAt {
            emoteVisible = false
        }
        if !jobBanner.isEmpty && elapsed > jobBannerEndsAt {
            jobBanner = ""
        }
        if !cityToast.isEmpty && elapsed > cityToastEndsAt {
            cityToast = ""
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
            return
        }
        let axes = CityCamera.horizontalAxes(
            cameraPosition: cameraSmoothedPosition,
            lookTarget: cameraSmoothedTarget,
            fallbackYaw: cameraYaw)
        cameraLiveForward = axes.forward
        cameraLiveRight = axes.right
        let move = cameraLiveRight * stickVector.x
            + cameraLiveForward * (-stickVector.y)
        let length = simd_length(move)
        isPlayerMoving = length > Float(configNumber(
            "player.stickDeadzone", 0.05))
        let wantedSpeed = isPlayerMoving
            ? moveSpeed * simsMoodState.walkSpeedMultiplier * min(length, 1) : 0
        walkSpeedCurrent += (wantedSpeed - walkSpeedCurrent)
            * (1 - exp(-Float(configNumber(
                "player.accelerationRate", 14)) * dt))
        if isPlayerMoving {
            let direction = move / length
            // Substepped capsule move: walls, tables,
            // cars, furniture and people all block, and
            // push-out slides along them.
            playerPosition = currentLayout.move(
                from: playerPosition,
                delta: direction * walkSpeedCurrent * dt,
                people: peoplePositions(),
                extraColliders: currentVenue == .street
                    ? streetExtraColliders() : [])
            let targetYaw = atan2(direction.x, direction.z)
            playerYaw = CityCamera.dampAngle(
                current: playerYaw, target: targetYaw,
                dt: dt,
                rate: Float(configNumber(
                    "player.turnRate", 14)))
        } else {
            walkSpeedCurrent = 0
        }

        // Dance clip unloads once the dance is over.
        if danceEndsAt > 0, elapsed >= danceEndsAt {
            danceEndsAt = -1
            playerRig.unloadClip(.dance)
        }
        // On-demand social clips unload once finished.
        if playerSocialEndsAt > 0, elapsed >= playerSocialEndsAt {
            playerSocialEndsAt = -1
            if let clip = playerSocialClip {
                playerRig.unloadClip(clip)
                playerSocialClip = nil
            }
        }
        // Clip state: dance beats walk beats social beats idle
        if elapsed < danceEndsAt {
            playerRig.show(.dance)
        } else if isPlayerMoving {
            playerRig.show(.walk)
        } else if elapsed < playerSocialEndsAt, let socialClip = playerSocialClip {
            playerRig.show(socialClip)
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
            let progress = 1 - (emoteEndsAt - elapsed) / emoteDuration
            bounce += sin(progress * .pi) * 0.35
        }

        // Unified Y = 0 ground plane: Google3DTilesStreamer auto-calibrates
        // its own root.position.y so Google's Biscayne Blvd aligns to Y = 0
        // alongside Ava, traffic cars, player supercars, and RealMiamiStreetLayer.
        let groundY = currentLayout.groundHeight(at: playerPosition)
        playerRig.root.position = SIMD3<Float>(
            playerPosition.x, groundY + bounce,
            playerPosition.z)
        playerRig.root.orientation = simd_quatf(
            angle: yaw, axis: SIMD3<Float>(0, 1, 0))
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
                    let pauseMin = Float(max(0, configNumber(
                        "npc.pauseMinSeconds", 3)))
                    let pauseMax = max(pauseMin, Float(
                        configNumber("npc.pauseMaxSeconds", 8)))
                    brain.pauseUntil = elapsed + (npc.carriesSign
                        ? 0 : Float.random(in: pauseMin...pauseMax))
                    brain.nextDecisionAt = brain.pauseUntil
                    if npc.dancesOnFloor, !npc.carriesSign {
                        npcDanceLastShown[npc.id] = elapsed
                        ensureNPCDance(npc)
                    }
                    brain.rig.show(npc.carriesSign ? .signWalk
                        : npc.dancesOnFloor ? .dance : .idle)
                } else {
                    // Steer around tables, ropes and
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
                    let npcSpeed = Float(npc.walkSpeed
                        ?? max(0, configNumber(
                            "npc.walkSpeed", 1.25)))
                    brain.position = layout.move(
                        from: brain.position,
                        delta: direction * npcSpeed * dt,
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
                    } else if elapsed - brain.stuckSince
                        > Float(configNumber(
                            "npc.stuckSeconds", 1.5)) {
                        brain.walking = false
                        brain.target = nil
                        brain.stuckSince = -1
                        brain.pauseUntil = elapsed + Float(
                            configNumber(
                                "npc.stuckPauseSeconds", 2))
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
                    let decisionMin = Float(max(0,
                        configNumber(
                            "npc.decisionMinSeconds", 14)))
                    let decisionMax = max(decisionMin, Float(
                        configNumber(
                            "npc.decisionMaxSeconds", 24)))
                    brain.nextDecisionAt = elapsed
                        + Float.random(
                            in: decisionMin...decisionMax)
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
                // facing the way she walks. Never reset
                // sign.orientation here: the loaded root
                // carries the USD up-axis conversion, and
                // identity wiped it, laying the board flat
                // like a tray on Allen phone. The asset is
                // now Y-up aligned (board vertical, front
                // text facing +Z, poles at x +-0.30), so
                // the loaded orientation is already right.
                sign.position = Self.signGripOffset
            }
            npcBrains[npc.id] = brain
        }
    }

    /// LED tile cadence: Medium 2 Hz, Low 1 Hz, Safe
    /// static. High and Ultra keep the authored beat.
    private static func tileUpdateInterval() -> Float {
        switch DeviceProfile.detectedTier {
        case .ultra, .high:
            return 0.28
        case .medium:
            return 0.5
        case .low:
            return 1.0
        case .safe:
            return 60
        }
    }

    /// Animated dance floor, moving heads, lasers, pulsing
    /// lights. Tile colours step a few times a second, spot
    /// targets and laser sweeps move every frame,
    /// intensities pulse on the beat. Cheap: 35 tiles,
    /// 4 real spots, 16 emissive laser transforms,
    /// 4 point lights, no per-frame material writes.
    private func updateEffects() {
        // Tiles, beams and club light pulse are club only.
        // Their entities are hidden outside the club too.
        guard currentVenue == .club else { return }
        if elapsed >= nextTileChangeAt {
            nextTileChangeAt = elapsed + Self.tileUpdateInterval()
            fxStep += 1
            let palette = ClubScene.tilePalette
            // Procedural tiles, fallback room only
            for (index, tile) in tiles.enumerated() where tile.isEnabled {
                tile.model?.materials = [
                    sharedTileMaterials[
                        (index + fxStep) % palette.count]]
            }
            // Club USDZ dance tiles keep their glossy PBR,
            // darkened once at load in collectClubGroups.
            // Recolouring them unlit every beat flattened
            // the floor and killed the LED reflections.
            // CO2 fog jets pulse on the beat, not constant
        }
        // Moving heads: aim each spotlight at a lissajous
        // target on the dance floor. The light itself
        // sweeps the tiles and crowd, nothing is drawn
        // on the floor under it.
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
        }
        // Lasers: sweep each target point around its rig
        // position, re-aim the emitter pivot and stretch
        // the thin beam to reach. Transform only, thickness
        // breathes a little on the beat. Green dominant,
        // magenta and cyan accents, three depth layers
        // crossing the whole room. No new lights.
        for (index, pivot) in laserPivots.enumerated()
        where pivot.isEnabled
            && index < ClubScene.laserActiveRig.count
            && index < laserHolders.count {
            let spec = ClubScene.laserActiveRig[index]
            let wave = elapsed * spec.speed + spec.phase
            let target = spec.target + SIMD3<Float>(
                sin(wave) * spec.sweep.x,
                sin(wave * 0.73 + 1.7) * spec.sweep.y,
                cos(wave * 0.89) * spec.sweep.z)
            let direction = simd_normalize(
                target - pivot.position)
            let forward = SIMD3<Float>(0, 0, -1)
            let axis = simd_cross(forward, direction)
            let axisLength = simd_length(axis)
            if axisLength > 0.0001 {
                let angle = acos(max(-1, min(1,
                    simd_dot(forward, direction))))
                pivot.orientation = simd_quatf(
                    angle: angle, axis: axis / axisLength)
            }
            let breathe = 1 + sin(elapsed * 2.4
                + spec.phase * 3) * 0.18
            let thickness = spec.thickness * breathe
            laserHolders[index].scale = SIMD3<Float>(
                thickness, thickness,
                simd_length(target - pivot.position))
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
        nextLayerColourAt = elapsed + 0.5
        let backColour = layerColour(offset: 0)
        let haloColour = dimmedColour(backColour, by: 0.55)
        if lastHaloColour != haloColour {
            lastHaloColour = haloColour
            let haloMaterial = UnlitMaterial(color: haloColour)
            for halo in ledHalos {
                halo.model?.materials = [haloMaterial]
            }
        }
        for (index, streak) in reflections.enumerated() {
            let shimmer = 0.22 + 0.10 * sin(
                elapsed * 1.7 + Float(index) * 1.3)
            let colour = dimmedColour(
                layerColour(offset: Float(index) * 0.5),
                by: CGFloat(shimmer))
            if lastReflectionColours[index] != colour {
                lastReflectionColours[index] = colour
                streak.model?.materials = [UnlitMaterial(color: colour)]
            }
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
            panel.model?.materials = [
                strobeOn ? sharedStrobeOn : sharedStrobeOff]
        }
        let blinderPhase = (elapsed + 1.8)
            .truncatingRemainder(dividingBy: 7.2)
        let blinderOn = blinderPhase < 0.16
        for panel in blinders {
            panel.model?.materials = [
                blinderOn ? sharedBlinderOn
                    : sharedBlinderOff]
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
            // per head so the light breathes, not blinks.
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

    /// Third person camera: GTA over-the-shoulder boom,
    /// orbit behind the player, pulled in along the 3D
    /// boom when a wall is in the way. Never lifts into
    /// a bird's-eye shot and never clips building backs.
    private func updateCamera() {
        guard let camera else { return }
        let layout = currentLayout
        let dt = lastCameraDt
        if isDriving {
            let desiredYaw = -playerCar.heading - .pi / 2
            cameraYaw = CityCamera.dampAngle(
                current: cameraYaw, target: desiredYaw,
                dt: dt, rate: 3.2)
            cameraPitch = CityCamera.dampAngle(
                current: cameraPitch,
                target: 0.22, dt: dt, rate: 3.0)
        } else if currentVenue == .street, isPlayerMoving,
                  orbitIdleSeconds > 1.1, !previewMode {
            let followYaw = playerYaw + .pi
            cameraYaw = CityCamera.dampAngle(
                current: cameraYaw, target: followYaw,
                dt: dt, rate: 1.6)
        }
        let distance = isDriving ? CityCamera.driveDistance
            : (currentVenue == .street
               ? CityCamera.streetDistance
               : layout.cameraDistance
                   * CityCamera.indoorDistanceScale)
        // The drag pitch the player set, not a fixed
        // default: ignoring it made the framing jump
        // back close after every orbit.
        let pitch = cameraPitch
        let streetGroundY: Float = currentVenue == .street
            ? CityMap.bridgeHeight(x: playerPosition.x, z: playerPosition.z)
            : 0
        let targetY: Float = streetGroundY + Float(VelvetPackStore.number(
            "camera.targetY",
            currentVenue == .street ? 1.15 : 1.25))
        var lookAhead = SIMD3<Float>.zero
        if isDriving {
            lookAhead = playerCar.forward * 2.4
        } else if currentVenue == .street {
            lookAhead = SIMD3<Float>(
                -sin(cameraYaw), 0, -cos(cameraYaw)) * 0.45
        }
        let pose = CityCamera.desiredPose(
            player: playerPosition,
            yaw: cameraYaw,
            pitch: pitch,
            distance: distance,
            lookAhead: lookAhead,
            targetY: targetY)
        var position = pose.position
        var target = pose.target
        let minCamY = streetGroundY + layout.cameraMinY
        position.x = min(max(position.x, layout.cameraMinX),
                         layout.cameraMaxX)
        position.z = min(max(position.z, layout.cameraMinZ),
                         layout.cameraMaxZ)
        position.y = min(max(position.y, minCamY),
                         layout.cameraMaxY)
        // Boom swings sideways/lifts at full length
        // instead of pulling in close, indoors and out.
        // Street blockers include every placed tree,
        // lamp, bench and building near the player.
        position = CityCamera.resolveBoom(
            target: target,
            desired: position,
            colliders: currentVenue == .street
                ? VenueLayout.streetCameraBlockers
                    + CityColliderRegistry.near(playerPosition)
                : layout.colliders)
        position.x = min(max(position.x, layout.cameraMinX),
                         layout.cameraMaxX)
        position.z = min(max(position.z, layout.cameraMinZ),
                         layout.cameraMaxZ)
        position.y = min(
            max(position.y, minCamY),
            min(layout.cameraMaxY,
                targetY + Float(VelvetPackStore.number(
                    "camera.maxHeightAboveTarget", 4.6))))
        if cameraSnapNext {
            cameraSmoothedPosition = position
            cameraSmoothedTarget = target
            cameraSnapNext = false
        } else {
            cameraSmoothedPosition = CityCamera.damp(
                current: cameraSmoothedPosition,
                target: position, dt: dt, rate: 14)
            cameraSmoothedTarget = CityCamera.damp(
                current: cameraSmoothedTarget,
                target: target, dt: dt, rate: 16)
        }
        position = cameraSmoothedPosition
        target = cameraSmoothedTarget
        if !position.x.isFinite || !position.y.isFinite
            || !position.z.isFinite
            || !target.x.isFinite || !target.y.isFinite
            || !target.z.isFinite {
            return
        }
        camera.position = position
        camera.look(at: target, from: position, relativeTo: nil)
        if var component = camera.components[
            PerspectiveCameraComponent.self],
           abs(component.fieldOfViewInDegrees
               - CityCamera.fovDegrees) > 0.01 {
            component.fieldOfViewInDegrees =
                CityCamera.fovDegrees
            camera.components.set(component)
        }
        let axes = CityCamera.horizontalAxes(
            cameraPosition: position,
            lookTarget: target,
            fallbackYaw: cameraYaw)
        cameraLiveForward = axes.forward
        cameraLiveRight = axes.right
        cameraMapYaw = cameraYaw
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
        guard let npc = nearestNPC() else {
            if hasCloseNPC { hasCloseNPC = false }
            return
        }
        let npcPos: SIMD3<Float>
        if currentVenue == .club {
            npcPos = npcBrains[npc.id]?.position ?? npc.homePosition
        } else {
            npcPos = venueNPCBrains[npc.id]?.position ?? npc.homePosition
        }
        let dist = simd_distance(npcPos, playerPosition)
        let close = dist < Float(configNumber(
            "npc.interactDistance", 3.8))
        if hasCloseNPC != close {
            hasCloseNPC = close
        }
        if nearestNPCName != npc.name {
            nearestNPCName = npc.name
        }
        let stage = relationshipState(for: npc.id).stage.rawValue
        if nearestStage != stage {
            nearestStage = stage
        }
        if dist < Float(configNumber(
                "npc.greetDistance", 4.2)),
           !isLoadingAssets, !isDriving, !showChat,
           configFlag("npc.greetingsEnabled", true),
           elapsed > Float(configNumber(
               "npc.greetStartDelaySeconds", 2.5)),
           elapsed >= (npcGreetCooldown[npc.id] ?? 0),
           !npc.replies.isEmpty {
            npcGreetCooldown[npc.id] = elapsed + Float(
                configNumber("npc.greetCooldownSeconds", 28))
            let idx = npcGreetLineIndex[npc.id] ?? 0
            npcGreetLineIndex[npc.id] = (idx + 1) % npc.replies.count
            let line = npc.replies[idx % npc.replies.count]
            presentNPCSpeech(npc: npc, stage: stage, line: line)
        }
    }

    private func updateFrameCounter(now: CFTimeInterval) {
        frameCounter += 1
        let window = now - fpsWindowStart
        if window >= 0.5 {
            framesPerSecond = Int((Double(frameCounter) / window).rounded())
            frameTimeMs = window / Double(max(frameCounter, 1)) * 1000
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

    /// Loads the destination venue USDZ, procedural
    /// fallback room if the file is missing, then
    /// teleports the player to the door spawn.
    /// STREET-EXIT FIX loading order: entering the
    /// street first sheds club cast, room and lights
    /// holders, loads only the street venue file
    /// behind the HUD, then makes the street visible
    /// and playable. Traffic, parked cars, the owned
    /// car and showroom cars stream in afterwards,
    /// one file at a time, first wave capped at six
    /// moving cars. Returning to the club rebuilds
    /// the procedural shell at once and streams the
    /// club room and cast back behind gameplay.
    func switchVenue(to venue: Venue,
                     spawn: SIMD3<Float>, spawnYaw: Float) {
        guard !isSwitchingVenue, !previewMode,
              !isLoadingAssets,
              let root = sceneRoot else { return }
        if isDriving {
            Haptics.warning()
            showJobBanner("Park and get out of the car first.")
            return
        }
        cityAudio.playSFX(.door, volume: 0.72)
        Haptics.heavy()
        activeSpeechBubble = nil
        if venue == currentVenue {
            // Menu tap on the current venue: back to its
            // door spawn, no reload.
            if isSeated {
                isSeated = false
                seatedSeat = nil
            }
            isSwitchingVenue = true
            Task { @MainActor in
                await fadePlaceOut(label: venue.displayName)
                teleportPlayer(to: spawn, yaw: spawnYaw)
                await fadePlaceIn()
                isSwitchingVenue = false
            }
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
            await fadePlaceOut(label: venue.displayName)
            var note = ""
            let clubWasUnloaded = clubResidencyUnloaded
            persistVenueBreadcrumb(
                "Venue switch: \(venue.displayName)")
            if currentVenue == .club && venue != .club {
                // Free club residency before the next
                // venue parses, so the club never sits
                // in memory beside street, rooftop or
                // interiors. Player rig stays resident.
                launchStreamGeneration += 1
                unloadClubResidencyForStreet()
                try? await Task.sleep(
                    nanoseconds: 50_000_000)
            }
            if venue != .street {
                // Leaving (or never entering) the street
                // cancels any deferred car streaming and
                // frees whatever already landed.
                streetLoadGeneration += 1
                traffic.unload()
                playerCar.unload()
                streetCrowd.unload()
                cityChunks.unload()
                google3DTiles.unload()
                realMiamiStreet.unload()
                google3DTilesAttribution = ""
                let avail = availableMemoryMB()
                if avail > 0 && avail < Double(MemoryBudget.availableFloorMB + 180) {
                    AssetLoader.purgeCarCache()
                }
            }
            venueNPCLoadGeneration += 1
            // Free the venue being left before loading the
            // next one. Only one venue mesh lives in
            // memory at a time. Every venue reloads from
            // its bundle file on entry, so no content is
            // deleted.
            for (heldVenue, holder) in Array(venueHolders) {
                if heldVenue != venue {
                    holder.removeFromParent()
                    venueHolders[heldVenue] = nil
                }
            }
            cityEnvironment.invalidateVenueCache()
            RooftopFire.uninstall()
            if venue != .club && venueHolders[venue] == nil {
                let layout = VenueLayout.layout(for: venue)
                // Pack interior override for this venue, keyed
                // by venue raw value in pack config (hotel,
                // cinema, ...). No override means the shipped
                // venue file; an override that fails to load
                // falls back to it below.
                let interiorAsset = VelvetPackStore.config
                    .interiorAssets[venue.rawValue] ?? venue.assetName
                persistVenueBreadcrumb(
                    "Venue file: \(interiorAsset).usdz")
                if venue == .street {
                    // Chunks own the open-world dressing.
                    // The old street USDZ is the cramped
                    // boulevard from the phone recording,
                    // so it stays unloaded and hidden.
                    let holder = Entity()
                    holder.name = "streetChunkAnchor"
                    holder.isEnabled = false
                    root.addChild(holder)
                    venueHolders[venue] = holder
                    note = "Velvet City open world"
                } else if let loadedModel = await loadVenueModel(
                    interiorAsset: interiorAsset, venue: venue) {
                    // Switch may have been superseded; the
                    // guard at the top already serialises
                    // switches, but a memory warning can
                    // still land mid-parse.
                    let loaded = AssetLoader.makeVenueHolder(
                        from: loadedModel.model, venue: venue,
                        assetName: loadedModel.assetName)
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
                    note = "\(interiorAsset) missing, fallback room"
                }
            }

            if venue == .club && clubWasUnloaded {
                // Procedural shell and light holders back
                // at once; USDZ room and cast stream in
                // behind gameplay after the switch.
                rebuildClubShell()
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
            applyServerScene(root: root)
            syncApartmentDecorVisibility(for: venue)
            teleportPlayer(to: spawn, yaw: spawnYaw)
            loadVenueNPCVisuals(for: venue)
            if !note.isEmpty {
                assetStatus = note
            }
            venueLoadingText = ""
            updateNearestNPC()
            advanceQuests(event: "venueEnter")
            applyRuleActions(trigger: "venueEnter")
            await fadePlaceIn()
            isSwitchingVenue = false
            // Street is visible and playable from here.
            // Cars stream in behind gameplay, never
            // behind the loading HUD again.
            if venue == .street {
                persistVenueBreadcrumb(
                    "Street playable: traffic deferred")
                if let root = sceneRoot {
                    google3DTiles.attach(to: root)
                    realMiamiStreet.attach(to: root)
                    if !Google3DTilesConfig.isActive {
                        cityChunks.attach(to: root)
                        cityChunks.applyAtmosphere(
                            cityEnvironment.atmosphere, force: true)
                    } else {
                        google3DTiles.restart()
                        google3DTilesStatus = google3DTiles.statusMessage
                    }
                    cityEnvironment.bindSceneRoot(root)
                    applyDuskIBL(to: root)
                }
                startDeferredStreetLoad()
            } else if venue == .club && clubWasUnloaded {
                startClubReloadAfterStreet()
            } else {
                clearVenueBreadcrumb()
            }
        }
    }

    // MARK: - Street-exit fix: breadcrumb, club
    // residency shed/reload, deferred car streaming.
    // Kept in one separated block inside the venue
    // switching section so lighting/sign work
    // elsewhere in this file never overlaps it.

    /// Persisted crash breadcrumb for venue stages.
    /// Written before the next file loads and forced
    /// to disk, so a jetsam kill names the exact
    /// stage and car file next launch through
    /// previousCrashStage. Cleared when the switch
    /// and its deferred streaming finish cleanly.
    private func persistVenueBreadcrumb(_ stage: String) {
        persistBreadcrumb(stage, progress: 0)
        let defaults = UserDefaults.standard
        defaults.set(true, forKey: "vc.loading.incomplete")
        defaults.synchronize()
    }

    private func clearVenueBreadcrumb() {
        let defaults = UserDefaults.standard
        defaults.set(false, forKey: "vc.loading.incomplete")
        defaults.synchronize()
    }

    /// Sheds club cast clips, sign boards, table
    /// props, the club USDZ holder, the procedural
    /// room and every club light/effects holder, and
    /// clears the arrays that retained them, so the
    /// memory is actually freed before the street
    /// loads. Capsule rigs and the player stay, so
    /// the player is the only resident character.
    /// Everything reloads from bundle files on club
    /// return; no content is deleted. Idempotent, so
    /// the deferred street load can re-shed anything
    /// that landed late from an in-flight clip load.
    private func unloadClubResidencyForStreet() {
        clubReloadGeneration += 1
        persistVenueBreadcrumb(
            "Street exit: unload club cast")
        for brain in npcBrains.values {
            brain.rig.unloadClips()
        }
        for sign in signEntities.values {
            sign.removeFromParent()
        }
        signEntities = [:]
        for prop in clubPropEntities {
            prop.removeFromParent()
        }
        clubPropEntities = []
        persistVenueBreadcrumb(
            "Street exit: unload club room and lights")
        blenderClub?.removeFromParent()
        blenderClub = nil
        clubUSDZLoaded = false
        clubTileGroups = []
        clubBeamGroups = []
        proceduralClub?.removeFromParent()
        proceduralClub = nil
        for tile in tiles { tile.removeFromParent() }
        tiles = []
        for head in movingHeads { head.removeFromParent() }
        movingHeads = []
        for light in clubLights { light.removeFromParent() }
        clubLights = []
        for up in stageUps { up.removeFromParent() }
        stageUps = []
        for glow in platformGlows { glow.removeFromParent() }
        platformGlows = []
        for halo in ledHalos { halo.removeFromParent() }
        ledHalos = []
        for streak in reflections { streak.removeFromParent() }
        reflections = []
        for panel in strobes { panel.removeFromParent() }
        strobes = []
        for panel in blinders { panel.removeFromParent() }
        blinders = []
        for pivot in laserPivots { pivot.removeFromParent() }
        laserPivots = []
        for holder in laserHolders { holder.removeFromParent() }
        laserHolders = []
        mirrorBall?.removeFromParent()
        mirrorBall = nil
        clubEffectsInstalled = false
        clubResidencyUnloaded = true
    }

    /// Rebuilds the procedural club shell and light
    /// holders synchronously on club return, so the
    /// room is never blank while the USDZ room and
    /// cast stream back in.
    private func rebuildClubShell() {
        guard let root = sceneRoot else { return }
        persistVenueBreadcrumb(
            "Club return: rebuild shell and lights")
        let rebuilt = ClubScene.build()
        for child in Array(rebuilt.children) {
            root.addChild(child)
        }
        proceduralClub = root.findEntity(
            named: "proceduralClub")
        collectEffects(in: root)
        clubResidencyUnloaded = false
    }

    /// Deferred street car streaming, started only
    /// after the street is visible and playable and
    /// the player can move. Order: six moving cars,
    /// owned car, remaining moving cars staggered,
    /// parked cars staggered, showroom cars
    /// staggered. One file at a time, breadcrumb
    /// before each file, cancelled by leaving.
    private func startDeferredStreetLoad() {
        streetLoadGeneration += 1
        let generation = streetLoadGeneration
        let breadcrumb: @MainActor (String) -> Void = { [weak self] in
            self?.persistVenueBreadcrumb($0)
        }
        let shouldContinue: @MainActor () -> Bool = { [weak self] in
            guard let self else { return false }
            return self.streetLoadGeneration == generation
                && self.currentVenue == .street
        }
        Task { @MainActor in
            // Let the street render and the player move
            // before the first car file parses.
            try? await Task.sleep(
                nanoseconds: 600_000_000)
            guard shouldContinue() else { return }
            // Re-shed any club clip or holder that
            // landed after the exit unload.
            if clubResidencyUnloaded {
                unloadClubResidencyForStreet()
            }
            let movingCap = DeviceProfile.budget.maxMovingTrafficCars
            persistVenueBreadcrumb(
                "Street traffic: first wave of \(min(6, movingCap))")
            await traffic.loadMovingWave(
                limit: min(6, movingCap), staggerMs: 120,
                breadcrumb: breadcrumb,
                shouldContinue: shouldContinue)
            guard shouldContinue() else { return }
            await playerCar.loadOwnedCar(
                breadcrumb: breadcrumb,
                shouldContinue: shouldContinue)
            guard shouldContinue() else { return }
            persistVenueBreadcrumb(
                "Street traffic: remaining cars")
            if !memoryPressureActive,
               hasMemoryHeadroom(for: .streetTraffic) {
                await traffic.loadMovingWave(
                    limit: DeviceProfile.budget.maxMovingTrafficCars,
                    staggerMs: 350,
                    breadcrumb: breadcrumb,
                    shouldContinue: shouldContinue)
            }
            guard shouldContinue() else { return }
            if !memoryPressureActive,
               hasMemoryHeadroom(for: .streetTraffic) {
                await traffic.loadParkedCars(
                    staggerMs: 300,
                    breadcrumb: breadcrumb,
                    shouldContinue: shouldContinue)
            }
            guard shouldContinue() else { return }
            if !memoryPressureActive,
               hasMemoryHeadroom(for: .streetTraffic) {
                await playerCar.loadShowroom(
                    staggerMs: 300,
                    breadcrumb: breadcrumb,
                    shouldContinue: shouldContinue)
            }
            guard shouldContinue() else { return }
            if !memoryPressureActive,
               hasMemoryHeadroom(for: .castIdle) {
                persistVenueBreadcrumb(
                    "Street crowd: Miami district walkers")
                await streetCrowd.loadWave(
                    staggerMs: 140,
                    hasHeadroom: { [weak self] in
                        guard let self else { return false }
                        return !self.memoryPressureActive
                            && self.hasMemoryHeadroom(for: .castIdle)
                    },
                    shouldContinue: shouldContinue)
            }
            guard shouldContinue() else { return }
            persistVenueBreadcrumb(
                "Street traffic: complete")
            clearVenueBreadcrumb()
            assetStatus = "Velvet Street, traffic "
                + "resident, \(Int(physFootprintMB())) MB footprint, "
                + "\(Int(availableMemoryMB())) MB headroom"
        }
    }

    /// Streams the club USDZ room, cast idle then
    /// walk/signWalk, sign boards and table props
    /// back after a street visit, one file at a
    /// time behind gameplay. Capsules and the
    /// procedural shell cover the wait. Cancelled
    /// by leaving the club again; every install
    /// rechecks the generation after its file load,
    /// so a late file never re-residents the club
    /// while the player is back on the street.
    private func startClubReloadAfterStreet() {
        clubReloadGeneration += 1
        let generation = clubReloadGeneration
        func stillClub() -> Bool {
            generation == clubReloadGeneration
                && currentVenue == .club
        }
        Task { @MainActor in
            try? await Task.sleep(
                nanoseconds: 400_000_000)
            guard stillClub(), let root = sceneRoot
            else { return }
            persistVenueBreadcrumb(
                "Club return: \(AssetLoader.clubName).usdz")
            if blenderClub == nil,
               let club = await AssetLoader.loadVenueClone(
                   named: AssetLoader.clubName),
               stillClub() {
                let loaded = AssetLoader.makeClubHolder(
                    from: club)
                root.addChild(loaded.holder)
                blenderClub = loaded.holder
                clubUSDZLoaded = true
                proceduralClub?.removeFromParent()
                proceduralClub = nil
                for tile in tiles { tile.isEnabled = false }
                mirrorBall?.isEnabled = false
                collectClubGroups(in: loaded.holder,
                                  materialPolish: false)
                applyVenueVisibility()
            }
            let heightScales: [Float] = [
                1.0, 1.0, 0.98, 1.02, 0.94, 1.05]
            func heightScale(for npc: NPC) -> Float {
                let index = NPCData.all.firstIndex {
                    $0.id == npc.id
                } ?? 0
                return heightScales[
                    index % heightScales.count]
            }
            let heroCap = DeviceProfile.budget.maxHeroNPCs
            for npc in NPCData.all.prefix(heroCap) {
                guard stillClub() else { return }
                persistVenueBreadcrumb(
                    "Club return cast idle: "
                    + "npc-\(npc.model.rawValue)-idle.usdz")
                if hasMemoryHeadroom(for: .castIdle),
                   let entity = await AssetLoader.loadRigClone(
                    named: "npc-\(npc.model.rawValue)-idle"),
                   stillClub(),
                   let brain = npcBrains[npc.id] {
                    brain.rig.installIdle(
                        entity,
                        heightScale: heightScale(for: npc),
                        polish: false,
                        startAnimation: false)
                    try? await Task.sleep(
                        nanoseconds: 200_000_000)
                    brain.rig.show(.idle)
                }
                try? await Task.sleep(
                    nanoseconds: 100_000_000)
            }
            for npc in NPCData.all.prefix(heroCap) {
                guard stillClub() else { return }
                let stem = npc.carriesSign
                    ? "signwalk" : "walk"
                persistVenueBreadcrumb(
                    "Club return cast \(stem): "
                    + "npc-\(npc.model.rawValue)-\(stem).usdz")
                if hasMemoryHeadroom(for: .secondaryAnimation),
                   let clip = await AssetLoader.loadClipClone(
                    named: "npc-\(npc.model.rawValue)-\(stem)"),
                   stillClub(),
                   let brain = npcBrains[npc.id] {
                    brain.rig.installClip(
                        npc.carriesSign ? .signWalk : .walk,
                        entity: clip,
                        polish: false,
                        startAnimation: false)
                }
                try? await Task.sleep(
                    nanoseconds: 100_000_000)
            }
            guard stillClub() else { return }
            await installClubEffectsStaggered(into: root)
            guard stillClub() else { return }
            persistVenueBreadcrumb(
                "Club return: sign-board.usdz")
            await loadSignBoards()
            guard stillClub() else { return }
            persistVenueBreadcrumb(
                "Club return: bottle-bucket.usdz")
            await loadTableProps(into: root)
            guard stillClub() else { return }
            applyVenueVisibility()
            persistVenueBreadcrumb("Club return: complete")
            clearVenueBreadcrumb()
            assetStatus = "Velvet Club, cast resident, "
                + "\(Int(physFootprintMB())) MB footprint, "
                + "\(Int(availableMemoryMB())) MB headroom"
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
        cameraPitch = CityCamera.defaultPitch
        cameraSnapNext = true
        playerRig.setAvatarVisible(true)
        stickVector = .zero
        let spawnGroundY = currentLayout.groundHeight(at: playerPosition)
        playerRig.root.position = SIMD3<Float>(
            playerPosition.x, spawnGroundY, playerPosition.z)
        playerRig.root.orientation = simd_quatf(
            angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        updateCamera()
    }

    // MARK: - Map waypoint

    func setMapWaypoint(name: String, position: SIMD3<Float>) {
        mapWaypoint = MapWaypoint(name: name, position: position)
        refreshMapRoute(force: true)
        showCityToast("Waypoint set: \(name)")
    }

    func clearMapWaypoint() {
        mapWaypoint = nil
        mapRoutePoints = []
        mapRouteDistance = 0
    }

    /// Arrival check and throttled route refresh, called
    /// every frame from the main update. Arrival only
    /// counts on the street, where positions are city
    /// coordinates; indoors the route starts at the
    /// venue's street door.
    private func updateMapWaypoint() {
        guard let waypoint = mapWaypoint else { return }
        if currentVenue == .street {
            let dx = playerPosition.x - waypoint.position.x
            let dz = playerPosition.z - waypoint.position.z
            let distance = sqrt(dx * dx + dz * dz)
            let arrivalRadius = Float(VelvetPackStore.number(
                "map.arrivalRadius", 12))
            if distance <= arrivalRadius {
                let name = waypoint.name
                clearMapWaypoint()
                showCityToast("Arrived: \(name)")
                return
            }
        }
        refreshMapRoute(force: false)
    }

    private func refreshMapRoute(force: Bool) {
        guard let waypoint = mapWaypoint else { return }
        let origin = mapRouteStartPoint()
        let moved = simd_distance(origin, mapRouteOrigin)
        let stale = elapsed - mapRouteRefreshedAt > 2
        let refreshMetres = Float(VelvetPackStore.number(
            "map.routeRefreshMetres", 25))
        guard force || moved > refreshMetres || stale else { return }
        let target = SIMD2<Float>(
            waypoint.position.x, waypoint.position.z)
        let result = CityRouter.route(from: origin, to: target)
        mapRoutePoints = result.points
        mapRouteDistance = result.distance
        mapRouteOrigin = origin
        mapRouteRefreshedAt = elapsed
    }

    private func mapRouteStartPoint() -> SIMD2<Float> {
        if currentVenue == .street {
            return SIMD2<Float>(playerPosition.x, playerPosition.z)
        }
        let doors = VenueLayout.layout(for: .street).doors
        for door in doors where door.destination == currentVenue {
            return SIMD2<Float>(door.position.x, door.position.z)
        }
        return SIMD2<Float>(playerPosition.x, playerPosition.z)
    }

    /// Instant GPS jump to any Miami district from the expanded City Map.
    /// Brings the player's car along when driving and streams the target chunk immediately.
    func fastTravelOnStreet(
        to destination: SIMD3<Float>,
        yaw: Float = 0,
        label: String
    ) {
        guard currentVenue == .street else {
            showCityToast("Step outside to Velvet Street to travel Miami")
            return
        }
        showCityMap = false
        if isDriving {
            playerCar.teleport(to: destination, heading: yaw)
            playerPosition = destination
            playerYaw = yaw
            cameraYaw = yaw + .pi
            cameraPitch = CityCamera.defaultPitch
            cameraSnapNext = true
            updateCamera()
        } else {
            teleportPlayer(to: destination, yaw: yaw)
        }
        if !Google3DTilesConfig.isActive {
            cityChunks.update(
                playerPosition: playerPosition,
                venue: currentVenue,
                footprintMB: physFootprintMB(),
                dt: 0,
                hybridNearOnly: false)
        } else {
            google3DTiles.update(
                playerPosition: playerPosition,
                venue: currentVenue,
                footprintMB: physFootprintMB(),
                dt: 1.0)
            if Google3DTilesConfig.isHybridActive {
                realMiamiStreet.update(
                    playerPosition: playerPosition,
                    venue: currentVenue)
            }
        }
        streetCrowd.markForRelocation()
        refreshStreetNPCVisualsIfNeeded(force: true)
        showCityToast("Arrived: \(label)")
    }

    func toggleDebugHUD() {
        showDebugHUD.toggle()
        UserDefaults.standard.set(
            showDebugHUD, forKey: "velvetclub.debugHUD")
    }

    /// Saves a Google Maps Map Tiles API key on-device and starts streaming
    /// live Real-World Miami 3D photogrammetry immediately.
    func setGoogle3DTilesAPIKey(_ key: String) {
        let cleaned = key.trimmingCharacters(in: .whitespacesAndNewlines)
        Google3DTilesConfig.storedAPIKey = cleaned
        google3DTilesAPIKey = cleaned
        if !cleaned.isEmpty {
            Google3DTilesConfig.isEnabled = true
            realWorldMiamiEnabled = true
        }
        syncRealWorldMiamiMode()
        showCityToast(cleaned.isEmpty
            ? "Google 3D API key cleared"
            : "Google 3D Miami key saved")
    }

    /// Toggles between Real-World Miami 3D (Google Photorealistic 3D Tiles)
    /// and the local Miami city without restarting the app.
    func toggleRealWorldMiami() {
        if !realWorldMiamiEnabled && Google3DTilesConfig.resolvedAPIKey.isEmpty {
            showCityToast("Enter a Google key or Cesium token first")
            return
        }
        realWorldMiamiEnabled.toggle()
        Google3DTilesConfig.isEnabled = realWorldMiamiEnabled
        syncRealWorldMiamiMode()
    }

    /// Toggles Architecture 1 (Real Google 3D Miami + surgically clipped crisp
    /// GPS roads/sidewalks/palms) vs raw unclipped Google 3D Tiles.
    func toggleRealWorldMiamiHybrid() {
        realWorldMiamiHybrid.toggle()
        Google3DTilesConfig.hybridModeEnabled = realWorldMiamiHybrid
        if let root = sceneRoot {
            realMiamiStreet.attach(to: root)
        }
        if !realWorldMiamiHybrid {
            realMiamiStreet.unload()
        }
        google3DTiles.restart()
        google3DTilesStatus = google3DTiles.statusMessage
        applyVenueVisibility()
        showCityToast(realWorldMiamiHybrid
            ? "Real Miami 3D + Clipped Crisp Roads"
            : "Raw Google 3D Tiles")
    }

    /// Fine-tunes the vertical elevation offset of streamed Google 3D Tiles
    /// and the real-GPS street layer in lockstep.
    func nudgeGoogle3DTilesHeight(_ delta: Float) {
        let next = min(40.0, max(-40.0, google3DTilesHeightOffset + delta))
        google3DTilesHeightOffset = next
        google3DTiles.applyHeightOffset(next)
    }

    private func syncRealWorldMiamiMode() {
        let active = Google3DTilesConfig.isActive
        let hybrid = Google3DTilesConfig.isHybridActive
        if active {
            if let root = sceneRoot {
                google3DTiles.attach(to: root)
                realMiamiStreet.attach(to: root)
            }
            if !hybrid {
                realMiamiStreet.unload()
            }
            google3DTiles.restart()
            google3DTilesStatus = google3DTiles.statusMessage
        } else {
            google3DTiles.unload()
            realMiamiStreet.unload()
            google3DTilesStatus = Google3DTilesConfig.resolvedAPIKey.isEmpty
                ? "Enter Google key or Cesium token" : "Off"
            google3DTilesAttribution = ""
            if currentVenue == .street, let root = sceneRoot {
                cityChunks.attach(to: root)
                cityChunks.applyAtmosphere(cityEnvironment.atmosphere, force: true)
            }
        }
        applyVenueVisibility()
    }

    /// Fade the 3D view to black before a place change.
    /// The overlay is fully opaque so neon door frames
    /// cannot bleed through the loading state.
    private func fadePlaceOut(label: String) async {
        placeFadeLabel = "Loading \(label)"
        placeFadeOpacity = 1
        let nanos = UInt64(placeFadeDuration * 1_000_000_000)
        try? await Task.sleep(nanoseconds: nanos)
    }

    /// Hold black until spawn and camera have settled,
    /// then fade the destination in.
    private func fadePlaceIn() async {
        updateCamera()
        try? await Task.sleep(nanoseconds: 50_000_000)
        placeFadeOpacity = 0
        let nanos = UInt64(placeFadeDuration * 1_000_000_000)
        try? await Task.sleep(nanoseconds: nanos)
        placeFadeLabel = ""
    }

    /// One visibility rule for every venue switch and for
    /// assets that finish loading after a switch. Club
    /// tiles, moving heads, signs, props, club lights and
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
        let laserCap = PerformanceGovernor.shared.effectiveLasers
        for (index, pivot) in laserPivots.enumerated() {
            pivot.isEnabled = inClub && index < laserCap
        }
        mirrorBall?.isEnabled = inClub && !clubUSDZLoaded
        for light in clubLights { light.isEnabled = inClub }
        for up in stageUps { up.isEnabled = inClub }
        for glow in platformGlows { glow.isEnabled = inClub }
        for halo in ledHalos { halo.isEnabled = inClub }
        for streak in reflections { streak.isEnabled = inClub }
        for panel in strobes { panel.isEnabled = inClub }
        for panel in blinders { panel.isEnabled = inClub }
        for entity in clubPropEntities { entity.isEnabled = inClub }
        for sign in signEntities.values { sign.isEnabled = inClub }
        for brain in npcBrains.values {
            brain.rig.root.isEnabled = inClub
        }
        checkpointMarker?.isEnabled = inClub && bottleRouteActive
        venueLights?.isEnabled = !inClub
            && currentVenue != .street
            && currentVenue != .rooftop
        let onStreet = currentVenue == .street
        let real3DActive = onStreet && Google3DTilesConfig.isActive
        let hybridActive = real3DActive && Google3DTilesConfig.hybridModeEnabled
        let real3DReady = real3DActive && google3DTiles.visibleTileCount > 0
        traffic.root.isEnabled = onStreet
        playerCar.root.isEnabled = onStreet
        google3DTiles.root.isEnabled = real3DActive
        realMiamiStreet.root.isEnabled = hybridActive
        cityChunks.root.isEnabled = onStreet && !real3DReady
        for (venue, holder) in venueHolders {
            // Street USDZ is the old cramped boulevard.
            // Chunks now own the open-world dressing, so
            // the baked street stays hidden outdoors.
            if venue == .street {
                holder.isEnabled = false
            } else {
                holder.isEnabled = venue == currentVenue
            }
        }
        for (npcID, brain) in venueNPCBrains {
            brain.rig.root.isEnabled =
                venueNPCVenue[npcID] == currentVenue
        }
    }

    /// Loads idle and walk clips for a venue cast on first
    /// entry. Capsules show until files land. On the extended
    /// Miami street, prioritizes the nearest heroCap locals
    /// around the player and streams new districts as you move.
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
        let heroCap = DeviceProfile.budget.maxHeroNPCs
        let orderedPlacements: [VenueLayout.NPCPlacement]
        if venue == .street {
            orderedPlacements = layout.npcPlacements.sorted { a, b in
                let aPos = venueNPCBrains[a.npc.id]?.position ?? a.npc.homePosition
                let bPos = venueNPCBrains[b.npc.id]?.position ?? b.npc.homePosition
                let da = hypot(aPos.x - playerPosition.x, aPos.z - playerPosition.z)
                let db = hypot(bPos.x - playerPosition.x, bPos.z - playerPosition.z)
                return da < db
            }
            for placement in orderedPlacements {
                let npc = placement.npc
                let pos = venueNPCBrains[npc.id]?.position ?? npc.homePosition
                let dist = hypot(pos.x - playerPosition.x, pos.z - playerPosition.z)
                if dist > 360, loadedVenueNPCIDs.contains(npc.id),
                   let brain = venueNPCBrains[npc.id] {
                    brain.rig.unloadClips()
                    loadedVenueNPCIDs.remove(npc.id)
                }
            }
        } else {
            orderedPlacements = layout.npcPlacements
        }

        let candidates: [VenueLayout.NPCPlacement]
        if venue == .street {
            candidates = Array(orderedPlacements.filter { placement in
                let pos = venueNPCBrains[placement.npc.id]?.position ?? placement.npc.homePosition
                return hypot(pos.x - playerPosition.x, pos.z - playerPosition.z) <= 280
            }.prefix(heroCap))
        } else {
            candidates = Array(orderedPlacements.prefix(heroCap))
        }

        let generation = venueNPCLoadGeneration
        Task { @MainActor in
            for placement in candidates {
                let npc = placement.npc
                guard generation == venueNPCLoadGeneration,
                      currentVenue == venue,
                      !loadedVenueNPCIDs.contains(npc.id),
                      !loadingVenueNPCIDs.contains(npc.id),
                      let brain = venueNPCBrains[npc.id]
                else { continue }
                loadingVenueNPCIDs.insert(npc.id)
                if hasMemoryHeadroom(for: .castIdle),
                   let entity = await AssetLoader.loadRigClone(
                    named: "npc-\(npc.model.rawValue)-idle") {
                    if generation == venueNPCLoadGeneration,
                       currentVenue == venue {
                        brain.rig.installIdle(entity,
                                              heightScale: placement.scale)
                        brain.rig.show(.idle)
                        loadedVenueNPCIDs.insert(npc.id)
                    }
                }
                loadingVenueNPCIDs.remove(npc.id)
                try? await Task.sleep(nanoseconds: 150_000_000)
            }
            try? await Task.sleep(nanoseconds: 300_000_000)
            for placement in candidates {
                let npc = placement.npc
                guard generation == venueNPCLoadGeneration,
                      currentVenue == venue,
                      let brain = venueNPCBrains[npc.id],
                      !brain.rig.hasClip(.walk)
                else { continue }
                if memoryPressureActive { continue }
                if !hasMemoryHeadroom(for: .secondaryAnimation) {
                    continue
                }
                if let clip = await AssetLoader.loadClipClone(
                    named: "npc-\(npc.model.rawValue)-walk") {
                    guard generation == venueNPCLoadGeneration,
                          currentVenue == venue else { continue }
                    brain.rig.installClip(
                        .walk, entity: clip,
                        heightScale: placement.scale)
                }
                try? await Task.sleep(nanoseconds: 150_000_000)
                // Dance is on demand here too, loaded by
                // startDance and freed on venue exit.
            }
        }
    }

    /// Periodically refreshes which Miami district named NPCs hold
    /// resident USDZ rigs as the player drives across the 3.6 km map.
    private func refreshStreetNPCVisualsIfNeeded(force: Bool) {
        guard currentVenue == .street, !memoryPressureActive else { return }
        if !force && elapsed < nextStreetNPCStreamCheckAt { return }
        nextStreetNPCStreamCheckAt = elapsed + 1.5

        let layout = VenueLayout.layout(for: .street)
        var needsLoad = false
        for placement in layout.npcPlacements {
            let npc = placement.npc
            guard let brain = venueNPCBrains[npc.id] else { continue }
            let dist = hypot(
                brain.position.x - playerPosition.x,
                brain.position.z - playerPosition.z)
            if dist > 360 && loadedVenueNPCIDs.contains(npc.id) {
                brain.rig.unloadClips()
                loadedVenueNPCIDs.remove(npc.id)
            } else if dist <= 260
                        && (!loadedVenueNPCIDs.contains(npc.id) || !brain.rig.hasClip(.walk))
                        && !loadingVenueNPCIDs.contains(npc.id) {
                needsLoad = true
            }
        }
        if needsLoad {
            loadVenueNPCVisuals(for: .street)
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
        let isStreet = currentVenue == .street
        for placement in layout.npcPlacements {
            let npc = placement.npc
            guard var brain = venueNPCBrains[npc.id] else { continue }
            let inChat = showChat && chatNPC.id == npc.id

            if isStreet && !inChat {
                let distToPlayer = hypot(
                    brain.position.x - playerPosition.x,
                    brain.position.z - playerPosition.z)
                if distToPlayer > 220 {
                    if brain.rig.root.isEnabled {
                        brain.rig.root.isEnabled = false
                    }
                    continue
                } else if !brain.rig.root.isEnabled {
                    brain.rig.root.isEnabled = true
                }
            }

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
                        let pauseMin = Float(max(0,
                            configNumber(
                                "npc.venuePauseMinSeconds", 2)))
                        let pauseMax = max(pauseMin, Float(
                            configNumber(
                                "npc.venuePauseMaxSeconds", 6)))
                        brain.pauseUntil = elapsed
                            + Float.random(
                                in: pauseMin...pauseMax)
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
                        let npcSpeed = Float(npc.walkSpeed
                            ?? max(0, configNumber(
                                "npc.venueWalkSpeed", 1.2)))
                        brain.position = layout.move(
                            from: brain.position,
                            delta: direction * npcSpeed * dt,
                            people: people,
                            extraColliders:
                                isStreet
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
        playerRig.root.scale = appearance.bodyScale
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
        cityAudio.playSFX(.coin, volume: 0.70)
        Haptics.success()
    }

    /// Spends coins when the balance covers it. Returns
    /// false and changes nothing when it does not.
    @discardableResult
    func spendCoins(_ amount: Int, label: String) -> Bool {
        guard amount >= 0, coins >= amount else {
            Haptics.warning()
            return false
        }
        coins -= amount
        recordTransaction(label: label, amount: -amount)
        cityAudio.playSFX(.purchase, volume: 0.72)
        Haptics.medium()
        return true
    }

    func recordTransaction(label: String, amount: Int) {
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
        guard configFlag("feature.shop", true) else {
            return configText("shop.closedNotice",
                              "The boutique is closed tonight.")
        }
        if item.gemsPrice > 0, gems < item.gemsPrice {
            return "Not enough gems. \(item.name) costs \(item.gemsPrice) gems, you have \(gems)."
        }
        guard spendCoins(item.price, label: "Bought \(item.name)") else {
            return "Not enough coins. \(item.name) costs \(item.price), you have \(coins)."
        }
        if item.gemsPrice > 0 {
            gems -= item.gemsPrice
            persistPackEconomy()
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
        guard configFlag("feature.jobs", true),
              currentVenue.rawValue == kind.venueID,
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
        let gemReward = max(0, configInt(
            "job.\(kind.rawValue).gemReward", 0))
        let xpReward = max(0, configInt(
            "job.\(kind.rawValue).xpReward", 0))
        if gemReward > 0 || xpReward > 0 {
            gems += gemReward
            xp += xpReward
            persistPackEconomy()
        }
        advanceQuests(event: "jobCompleted")
        applyRuleActions(
            trigger: "jobCompleted",
            extra: ["job.reward": Double(reward),
                    "job.score": Double(score),
                    "job.completions":
                        Double(record.completions)])
        applyRuleActions(
            trigger: "job.\(kind.rawValue).completed",
            extra: ["job.reward": Double(reward),
                    "job.score": Double(score)])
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
        guard configFlag("feature.jobs", true),
              currentVenue.rawValue
                == JobKind.bottleService.venueID,
              !bottleRouteActive,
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
        showJobBanner(configText(
            "job.bottleService.startBanner",
            "Bottle service started. Follow the gold ring."))
        return true
    }

    func cancelBottleRoute() {
        guard bottleRouteActive else { return }
        endBottleRoute()
        showJobBanner(configText(
            "job.bottleService.cancelBanner",
            "Bottle service cancelled. No pay."))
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
        guard distance < Float(max(0.1, configNumber(
            "job.bottleService.checkpointRadius", 1.7)))
        else { return }
        bottleCheckpointIndex += 1
        if bottleCheckpointIndex < route.count {
            showCheckpoint()
            showJobBanner(
                "Checkpoint \(bottleCheckpointIndex) of \(route.count). Next: \(bottleCheckpointLabel).")
            return
        }
        let seconds = elapsed - bottleRouteStartedAt
        let bonusWindow = Float(max(1, configNumber(
            "job.bottleService.bonusWindowSeconds", 60)))
        let bonusFraction = min(max(
            (Float(JobKind.bottleService.durationSeconds)
                - seconds) / bonusWindow, 0), 1)
        let score = Int((bonusFraction * 100).rounded())
        endBottleRoute()
        let reward = completeJob(.bottleService, score: score,
                                 maxScore: 100)
        showJobBanner(
            "Bottle service done in \(Int(seconds.rounded())) seconds. Earned \(reward) coins.")
    }

    private func showJobBanner(_ text: String) {
        jobBanner = text
        jobBannerEndsAt = elapsed + Float(max(0.1,
            configNumber("ui.jobBannerSeconds", 6)))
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
        let carPrice = VelvetPackStore.price(
            "car.\(kind.rawValue)", kind.price)
        guard spendCoins(carPrice,
                         label: "Bought \(kind.title)") else {
            let jobFloor = JobKind.allCases
                .map { $0.baseReward }.min() ?? 50
            let jobCeiling = JobKind.allCases
                .map { $0.baseReward + $0.bonusReward }
                .max() ?? 240
            return "Not enough coins. \(kind.title) costs "
                + "\(carPrice), you have \(coins). "
                + "Club jobs pay \(jobFloor) to \(jobCeiling) a shift."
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

    func enterCar(bypassDistanceCheck: Bool = false) {
        guard currentVenue == .street, !isDriving,
              playerCar.activeKind != nil,
              bypassDistanceCheck || playerCar.isNearOwnedCar(playerPosition)
        else { return }
        if isSeated { standUp() }
        isDriving = true
        cityAudio.playSFX(.carDoor, volume: 0.80)
        Haptics.heavy()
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
        cameraPitch = 0.22
        cameraSnapNext = true
        playerRig.setAvatarVisible(true)
        showJobBanner(
            "Driving \(ownedCarName). Gas, brake and "
            + "steering on screen, horn and lights too.")
    }

    /// One-tap summon & drive: spawns the player's supercar right at their
    /// street position and puts them straight behind the wheel.
    func summonAndDriveCar() {
        guard currentVenue == .street, !isDriving, !isSwitchingVenue else { return }
        let heading = Float.pi * 0.5 - playerYaw
        let pos = playerPosition
        Task { @MainActor [weak self] in
            guard let self, self.currentVenue == .street, !self.isDriving else { return }
            await self.playerCar.summonNear(pos, heading: heading)
            self.ownedCarName = self.playerCar.activeKind?.title ?? "Velvet Supercar"
            self.enterCar(bypassDistanceCheck: true)
        }
    }

    /// Park and get out. Only at a standstill, lands
    /// beside the driver door on open floor.
    func exitCar() {
        guard isDriving else { return }
        guard abs(playerCar.speed) < Float(configNumber(
            "vehicle.exitMaxSpeed", 0.5)) else {
            Haptics.warning()
            showJobBanner("Stop the car before getting out.")
            return
        }
        playerCar.park()
        isDriving = false
        cityAudio.playSFX(.carDoor, volume: 0.72)
        Haptics.medium()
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
        playerRig.setAvatarVisible(true)
        playerMarker?.isEnabled = false
        cameraYaw = playerYaw + .pi
        cameraPitch = CityCamera.defaultPitch
        cameraSnapNext = true
        updateCamera()
        showJobBanner(
            "Parked. \(ownedCarName) stays here, gold ring "
            + "under it.")
    }

    func honkCar() {
        guard isDriving else { return }
        cityAudio.honk(volume: 1, urgent: true)
    }

    func toggleAudioMute() {
        audioMuted = cityAudio.toggleMuted()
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
        playerMarker?.isEnabled = false
        // Hidden while driving: seated rig head poked
        // through low roofs (Cybertruck). Exit restores.
        playerRig.setAvatarVisible(false)
        // Persist the parked spot as we go, cheap and
        // only while the car actually moves.
        if abs(playerCar.speed) > 0.2 {
            if elapsed >= nextCarSaveAt {
                nextCarSaveAt = elapsed + 2
                playerCar.save()
            }
        }
    }

    // MARK: - Open world venues, bag, delivery, cheer

    private func applyDuskIBL(to root: Entity) {
        guard !duskIBLApplied else { return }
        duskIBLApplied = true
        Task { @MainActor in
            await RenderPolish.applyImageBasedLighting(to: root)
            cityEnvironment.bindSceneRoot(root)
        }
    }

    /// Publishes the HUD clock when the displayed
    /// minute changes, so SwiftUI is not rewritten
    /// every frame.
    private func publishCityClock(force: Bool) {
        let clock = cityEnvironment.clock
        let stamp = clock.hour24 * 60 + clock.minute
        guard force || stamp != lastPublishedClockMinute else { return }
        lastPublishedClockMinute = stamp
        cityClockTime = clock.formattedTime
        cityClockPhase = clock.phase.label
        cityClockSymbol = clock.phase.symbolName
        cityClockDetail = clock.phase.blurb
    }

    func toggleCityClockInfo() {
        showCityClockInfo.toggle()
    }

    private func updateOpenWorldPrompts() {
        guard currentVenue == .street, !isDriving,
              !isSeated, !isSwitchingVenue else {
            nearbyVenue = nil
            nearbyVenueLabel = ""
            nearbyVenuePrompt = ""
            nearbyCheerLabel = ""
            nearbyDeliveryLabel = ""
            return
        }
        nearbyVenue = CityMap.nearestVenue(to: playerPosition)
        nearbyVenueLabel = nearbyVenue?.name ?? ""
        nearbyVenuePrompt = nearbyVenue?.prompt ?? ""
        let cheerDistance = simd_distance(
            SIMD2<Float>(playerPosition.x, playerPosition.z),
            SIMD2<Float>(CityMap.arenaCheerSpot.x,
                         CityMap.arenaCheerSpot.z))
        nearbyCheerLabel = cheerDistance <= CityMap.arenaCheerRadius
            ? "Cheer" : ""
        // An informational delivery label never
        // shadows the venue Order prompt: at a venue,
        // only an actionable delivery step (start,
        // pick up, drop off in range) keeps the button.
        let deliveryState = deliveryPrompt()
        nearbyDeliveryLabel = nearbyVenue != nil
            && !deliveryState.actionable
            ? "" : deliveryState.label
    }

    private func deliveryPrompt()
        -> (label: String, actionable: Bool) {
        let here = SIMD2<Float>(playerPosition.x, playerPosition.z)
        if !delivery.active {
            let pickup = CityMap.deliveryPickup
            if simd_distance(here, SIMD2<Float>(pickup.x, pickup.z)) < Float(configNumber("delivery.pickupRadius", 4)) {
                return ("Start Delivery", true)
            }
            return ("", false)
        }
        if !delivery.carrying {
            let pickup = CityMap.deliveryPickup
            if simd_distance(here, SIMD2<Float>(pickup.x, pickup.z)) < Float(configNumber("delivery.pickupRadius", 4)) {
                return ("Pick Up Order", true)
            }
            return ("Pickup on Dining Row", false)
        }
        let drop = delivery.dropoffPosition
        if simd_distance(here, SIMD2<Float>(drop.x, drop.z)) < Float(configNumber("delivery.dropoffRadius", 4.5)) {
            return ("Drop Off", true)
        }
        return ("Deliver to \(delivery.dropoffName)", false)
    }

    func openNearbyVenue() {
        guard nearbyVenue != nil else { return }
    }

    func buyCityItem(_ item: CityMenuItem) {
        // Charge exactly what the order sheet shows.
        let itemPrice = CityVenueCatalog.price(for: item)
        guard spendCoins(itemPrice, label: "Bought \(item.name)") else {
            showCityToast("Need \(itemPrice) coins for \(item.name).")
            return
        }
        addToBag(item.id)
        showCityToast("Bought \(item.name). Open Bag to use it.")
    }

    func consumeBagItem(_ item: CityMenuItem) {
        guard item.kind == .food || item.kind == .drink else { return }
        guard removeFromBag(item.id) else { return }
        let cap = SimsNeedsStore.maxNeed
        energy = min(cap, energy + item.energyBoost)
        mood = min(cap, mood + item.moodBoost)
        let hungerGain = item.kind == .food
            ? configInt("needs.foodHungerGain", 26)
            : configInt("needs.drinkHungerGain", 10)
        hungerNeed = min(cap, hungerNeed + hungerGain)
        cityAudio.playSFX(.eatDrink, volume: 0.72)
        Haptics.success()
        if item.energyBoost >= configInt(
            "needs.energizedEnergyBoostThreshold", 10) {
            energizedUntil = elapsed + Float(max(0,
                configNumber("mood.energizedDurationSeconds",
                             75)))
            presentEmotionBanner(.energized)
        }
        CityOpenWorldStore.saveVitals(energy: energy, mood: mood)
        SimsNeedsStore.save(social: socialNeed, hunger: hungerNeed)
        refreshSimsMoodState()
        showCityToast(
            "\(item.name): +\(item.energyBoost) Energy, +\(hungerGain) Hunger")
    }

    func equipBagItem(_ item: CityMenuItem) {
        guard item.kind == .merch || item.kind == .pass else { return }
        guard bag.contains(where: { $0.id == item.id && $0.count > 0 })
        else { return }
        equippedMerchID = item.id
        CityOpenWorldStore.saveEquipped(item.id)
        mood = min(SimsNeedsStore.maxNeed,
                   mood + max(item.moodBoost, configInt(
                       "mood.equipMoodBoostFloor", 4)))
        CityOpenWorldStore.saveVitals(energy: energy, mood: mood)
        refreshSimsMoodState()
        showCityToast("Equipped \(item.name).")
    }

    func handleDeliveryAction() {
        guard currentVenue == .street else { return }
        if !delivery.active {
            startDeliveryRun()
            return
        }
        let here = SIMD2<Float>(playerPosition.x, playerPosition.z)
        if !delivery.carrying {
            let pickup = CityMap.deliveryPickup
            if simd_distance(here, SIMD2<Float>(pickup.x, pickup.z)) < Float(configNumber("delivery.pickupRadius", 4)) {
                delivery.carrying = true
                showCityToast(
                    "Order picked up. Deliver to \(delivery.dropoffName).")
            }
            return
        }
        let drop = delivery.dropoffPosition
        if simd_distance(here, SIMD2<Float>(drop.x, drop.z)) < Float(configNumber("delivery.dropoffRadius", 4.5)) {
            let baseReward = VelvetPackStore.reward(
                "delivery.\(delivery.dropoffID)",
                delivery.reward)
            let reward = Int((Double(baseReward) * simsMoodState.jobPayMultiplier).rounded())
            earnCoins(reward,
                      label: "Delivery to \(delivery.dropoffName)")
            energy = max(0, energy - configInt(
                "delivery.energyCost", 5))
            mood = min(SimsNeedsStore.maxNeed,
                       mood + configInt("delivery.moodGain", 6))
            CityOpenWorldStore.saveVitals(energy: energy, mood: mood)
            refreshSimsMoodState()
            showCityToast("Delivered. +\(reward) coins.")
            delivery = DeliveryRun()
            applyRuleActions(
                trigger: "deliveryCompleted",
                extra: ["delivery.reward": Double(reward)])
        }
    }

    func cheerAtArena() {
        guard currentVenue == .street else { return }
        guard elapsed >= arenaCheerCooldownUntil else {
            showCityToast("Crowd needs a moment.")
            return
        }
        let distance = simd_distance(
            SIMD2<Float>(playerPosition.x, playerPosition.z),
            SIMD2<Float>(CityMap.arenaCheerSpot.x,
                         CityMap.arenaCheerSpot.z))
        guard distance <= CityMap.arenaCheerRadius else { return }
        arenaCheerCooldownUntil = elapsed + Float(max(0,
            configNumber("arena.cheerCooldownSeconds", 18)))
        let cheerReward = VelvetPackStore.reward(
            "arena.cheer", 15)
        earnCoins(cheerReward, label: "Arena cheer bonus")
        mood = min(SimsNeedsStore.maxNeed,
                   mood + configInt("arena.cheerMoodGain", 6))
        socialNeed = min(SimsNeedsStore.maxNeed,
                         socialNeed + configInt(
                             "arena.cheerSocialGain", 6))
        CityOpenWorldStore.saveVitals(energy: energy, mood: mood)
        SimsNeedsStore.save(social: socialNeed, hunger: hungerNeed)
        refreshSimsMoodState()
        showCityToast("The stands roar. +\(cheerReward) coins.")
        startEmote()
    }

    private func startDeliveryRun() {
        let options = CityMap.deliveryDropoffs
        let pick = options[Int(elapsed) % options.count]
        delivery = DeliveryRun(
            active: true, carrying: false,
            dropoffID: pick.id, dropoffName: pick.name,
            dropoffX: pick.position.x, dropoffZ: pick.position.z,
            reward: pick.reward)
        showCityToast(
            "Quick Delivery: pick up on Dining Row, drop at \(pick.name).")
    }

    private func awardPlazaDanceTips() {
        guard currentVenue == .street else { return }
        let distance = simd_distance(
            SIMD2<Float>(playerPosition.x, playerPosition.z),
            SIMD2<Float>(CityMap.plazaDanceCentre.x,
                         CityMap.plazaDanceCentre.z))
        guard distance <= CityMap.plazaDanceRadius else { return }
        guard elapsed >= plazaTipCooldownUntil else { return }
        plazaTipCooldownUntil = elapsed + Float(max(0,
            configNumber("plaza.tipCooldownSeconds", 12)))
        let tipVariance = max(1, configInt(
            "plaza.danceTipVariance", 5))
        let tip = VelvetPackStore.reward(
            "plaza.danceTipsBase", 8)
            + Int(elapsed) % tipVariance
        earnCoins(tip, label: "Plaza dance tips")
        mood = min(SimsNeedsStore.maxNeed,
                   mood + configInt("plaza.danceMoodGain", 3))
        socialNeed = min(SimsNeedsStore.maxNeed,
                         socialNeed + configInt(
                             "plaza.danceSocialGain", 5))
        CityOpenWorldStore.saveVitals(energy: energy, mood: mood)
        SimsNeedsStore.save(social: socialNeed, hunger: hungerNeed)
        refreshSimsMoodState()
        showCityToast("Plaza tips: +\(tip) coins.")
    }

    private func addToBag(_ id: String) {
        if let index = bag.firstIndex(where: { $0.id == id }) {
            bag[index].count += 1
        } else {
            bag.append(BagStack(id: id, count: 1))
        }
        CityOpenWorldStore.saveBag(bag)
    }

    private func removeFromBag(_ id: String) -> Bool {
        guard let index = bag.firstIndex(where: { $0.id == id }),
              bag[index].count > 0 else { return false }
        bag[index].count -= 1
        if bag[index].count == 0 {
            bag.remove(at: index)
        }
        CityOpenWorldStore.saveBag(bag)
        return true
    }

    func showCityToast(_ text: String) {
        cityToast = text
        cityToastEndsAt = elapsed + Float(max(0.1,
            configNumber("ui.toastSeconds", 3.2)))
        showJobBanner(text)
    }

    // MARK: - Sims Life-Sim Systems

    func playUITap() {
        cityAudio.playSFX(.uiTap, volume: 0.55)
        Haptics.tap()
    }

    /// Pop for a newly appeared Enter prompt: louder UI
    /// pop plus a firmer haptic so the prompt is felt
    /// as well as seen and heard.
    func playUIPop() {
        cityAudio.playSFX(.uiTap, volume: 0.72)
        Haptics.medium()
    }

    func playUIClose() {
        cityAudio.playSFX(.uiClose, volume: 0.50)
        Haptics.selection()
    }

    var cacheSummary: String {
        DeviceCache.shared.formattedSummary(
            inMemoryPrototypes: AssetLoader.cachedPrototypeCount)
    }

    func clearDeviceCache() {
        DeviceCache.shared.clearAll()
        cityAudio.playSFX(.uiClose, volume: 0.60)
        Haptics.medium()
        showCityToast("Device cache cleared.")
    }

    func presentEmotionBanner(_ mood: SimsMoodState,
                              headline: String? = nil,
                              subtitle: String? = nil) {
        guard !isLoadingAssets else { return }
        activeEmotionBanner = SimsEmotionBanner(
            mood: mood,
            headline: headline ?? mood.bannerHeadline,
            subtitle: subtitle ?? mood.perkSummary)
        emotionBannerEndsAt = elapsed + Float(max(0.1,
            configNumber("ui.emotionBannerSeconds", 3.2)))
        cityAudio.playSFX(mood.sfx, volume: 0.72)
        switch mood {
        case .tired, .hungry, .lonely:
            Haptics.warning()
        default:
            Haptics.success()
        }
    }

    func presentNPCSpeech(npc: NPC, stage: String, line: String) {
        activeSpeechBubble = NPCSpeechBubble(
            npcID: npc.id,
            npcName: npc.name,
            stage: stage,
            line: line)
        speechBubbleEndsAt = elapsed + Float(max(0.1,
            configNumber("ui.speechBubbleSeconds", 4.8)))
        cityAudio.playSFX(.npcGreet, volume: 0.62)
        Haptics.tap()
    }

    private func updateSimsNeeds(dt: Float) {
        if activeEmotionBanner != nil, elapsed >= emotionBannerEndsAt {
            activeEmotionBanner = nil
        }
        if activeSpeechBubble != nil, elapsed >= speechBubbleEndsAt {
            activeSpeechBubble = nil
        }
        simsNeedsAccum += dt
        let tickSeconds = Float(max(0.5, configNumber(
            "needs.tickIntervalSeconds", 6)))
        guard simsNeedsAccum >= tickSeconds else { return }
        simsNeedsAccum = 0

        // Rates are per minute; the bundled tick is 6 s,
        // so 10 a minute lands as the old 1 a tick.
        func perTick(_ key: String, _ perMinute: Double) -> Int {
            let rate = max(0, configNumber(key, perMinute))
            return Int((rate * Double(tickSeconds) / 60)
                .rounded())
        }
        let cap = SimsNeedsStore.maxNeed
        var changed = false
        if isSeated {
            let gain = (seatedSeat?.label.contains("bed") == true)
                ? perTick("needs.bedEnergyRegenPerMinute", 80)
                : perTick("needs.seatedEnergyRegenPerMinute", 40)
            let nextEnergy = min(cap, energy + gain)
            if nextEnergy != energy {
                energy = nextEnergy
                changed = true
            }
        } else if isPlayerMoving || elapsed < danceEndsAt {
            let nextEnergy = max(0, energy - perTick(
                "needs.energyDecayPerMinute", 10))
            if nextEnergy != energy {
                energy = nextEnergy
                changed = true
            }
        }

        if hasCloseNPC {
            let nextSocial = min(cap, socialNeed + perTick(
                "needs.socialRegenPerMinute", 10))
            if nextSocial != socialNeed {
                socialNeed = nextSocial
                changed = true
            }
        } else {
            let nextSocial = max(0, socialNeed - perTick(
                "needs.socialDecayPerMinute", 10))
            if nextSocial != socialNeed {
                socialNeed = nextSocial
                changed = true
            }
        }

        let nextHunger = max(0, hungerNeed - perTick(
            "needs.hungerDecayPerMinute", 10))
        if nextHunger != hungerNeed {
            hungerNeed = nextHunger
            changed = true
        }

        if changed {
            CityOpenWorldStore.saveVitals(energy: energy, mood: mood)
            SimsNeedsStore.save(social: socialNeed, hunger: hungerNeed)
        }
        refreshSimsMoodState()
    }

    private func refreshSimsMoodState() {
        let next: SimsMoodState
        if energy < configInt("needs.energyLowThreshold", 25) {
            next = .tired
        } else if hungerNeed < configInt(
            "needs.hungerLowThreshold", 25) {
            next = .hungry
        } else if socialNeed < configInt(
            "needs.socialLowThreshold", 25) {
            next = .lonely
        } else if elapsed < flirtyUntil {
            next = .flirty
        } else if elapsed < inspiredUntil {
            next = .inspired
        } else if elapsed < energizedUntil
            || (energy >= configInt(
                    "mood.energizedEnergyThreshold", 85)
                && elapsed < danceEndsAt) {
            next = .energized
        } else if energy >= configInt("mood.happyEnergyThreshold", 65)
            && mood >= configInt("mood.happyMoodThreshold", 65)
            && socialNeed >= configInt("mood.happySocialThreshold", 60)
            && hungerNeed >= configInt("mood.happyHungerThreshold", 60) {
            next = .happy
        } else {
            next = .fine
        }
        if simsMoodState != next {
            simsMoodState = next
            if elapsed > Float(configNumber(
                    "mood.bannerStartDelaySeconds", 3)),
               next != .fine {
                presentEmotionBanner(next)
            }
        }
    }

    func performQuickSocial(_ action: SimsQuickSocialAction) {
        guard !isDriving, let npc = nearestNPC(),
              configFlag("feature.quickSocial", true) else { return }
        if action.coinCost > 0 {
            guard spendCoins(action.coinCost, label: "Gift for \(npc.name)") else {
                showCityToast("Need \(action.coinCost) coins to gift \(npc.name).")
                return
            }
        }

        var state = relationshipState(for: npc.id)
        let today = RelationshipEngine.todayString()
        state.registerVisit(today: today)
        let cap = SimsNeedsStore.maxNeed
        func socialGain(_ bundled: Int) -> Int {
            configInt("social.\(action.rawValue).socialGain",
                      bundled)
        }
        func moodGain(_ bundled: Int) -> Int {
            configInt("social.\(action.rawValue).moodGain",
                      bundled)
        }
        let rawPoints: Int
        switch action {
        case .compliment:
            rawPoints = configInt("social.compliment.points", 2)
            socialNeed = min(cap, socialNeed + socialGain(10))
            mood = min(cap, mood + moodGain(6))
            startEmote()
            presentEmotionBanner(.happy, headline: "You're feeling Happy!", subtitle: "Good vibes with \(npc.name)")
            triggerSocialClip(playerClip: .wave, npc: npc, npcClip: .laugh)
        case .flirt:
            rawPoints = configInt("social.flirt.points", 3)
                + simsMoodState.socialBonusPoints
            socialNeed = min(cap, socialNeed + socialGain(12))
            mood = min(cap, mood + moodGain(8))
            flirtyUntil = elapsed + Float(max(0, configNumber(
                "mood.flirtyDurationSeconds", 75)))
            emoteEndsAt = elapsed + emoteDuration
            emoteVisible = true
            presentEmotionBanner(.flirty)
            triggerSocialClip(playerClip: .flirt, npc: npc, npcClip: .flirt)
        case .dance:
            rawPoints = configInt("social.dance.points", 3)
            state.dancesTogether += 1
            socialNeed = min(cap, socialNeed + socialGain(14))
            mood = min(cap, mood + moodGain(10))
            energizedUntil = elapsed + Float(max(0, configNumber(
                "social.dance.energizedSeconds", 60)))
            startDance()
            presentEmotionBanner(.energized)
        case .gift:
            rawPoints = configInt("social.gift.points", 5)
                + simsMoodState.socialBonusPoints
            state.giftsGiven += 1
            socialNeed = min(cap, socialNeed + socialGain(14))
            mood = min(cap, mood + moodGain(10))
            emoteEndsAt = elapsed + emoteDuration
            emoteVisible = true
            cityAudio.playSFX(.gift, volume: 0.78)
            Haptics.success()
            presentEmotionBanner(.happy, headline: "Generous Mood!", subtitle: "\(npc.name) loved your gift")
            triggerSocialClip(playerClip: .wave, npc: npc, npcClip: .laugh)
        }
        let basePoints = Int((Double(rawPoints)
            * npc.friendshipGain).rounded())

        let gained = state.addPoints(basePoints, today: today)
        let promoted = RelationshipEngine.autoPromote(&state)
        relationshipStates[npc.id] = state
        persistSocial()
        CityOpenWorldStore.saveVitals(energy: energy, mood: mood)
        SimsNeedsStore.save(social: socialNeed, hunger: hungerNeed)
        refreshSimsMoodState()
        updateNearestNPC()

        if let promoted {
            cityAudio.playSFX(.bondUp, volume: 0.85)
            Haptics.success()
            presentEmotionBanner(
                .flirty,
                headline: "\(npc.name): \(promoted.rawValue)!",
                subtitle: "Relationship level up!")
        }

        advanceQuests(event: "quickSocial", npcID: npc.id)
        applyRuleActions(
            trigger: "quickSocial",
            extra: ["social.points": Double(gained),
                    "relationship.score": Double(state.score)])
        let cleanQuote = action.reactionLine(for: npc, stage: state.stage)
            .replacingOccurrences(of: "\(npc.name): \"", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        let bondNote = gained > 0 ? " (+\(gained) Bond)" : ""
        presentNPCSpeech(npc: npc, stage: state.stage.rawValue, line: cleanQuote + bondNote)
    }

    /// Loads and plays one expressive social clip on the
    /// player and target NPC on demand, then unloads the
    /// temporary clips once finished to keep RAM flat.
    private func triggerSocialClip(
        playerClip: AssetLoader.ClipState,
        npc: NPC,
        npcClip: AssetLoader.ClipState,
        duration: Float = 3.6
    ) {
        guard !memoryPressureActive,
              hasMemoryHeadroom(for: .secondaryAnimation) else { return }
        if let previous = playerSocialClip, previous != playerClip {
            playerRig.unloadClip(previous)
        }
        playerSocialClip = playerClip
        playerSocialEndsAt = elapsed + duration
        let gender = playerGender
        let playerAsset = "player-\(gender.rawValue)-\(playerClip.fileStem)"
        Task { @MainActor in
            if !self.playerRig.hasClip(playerClip),
               self.hasMemoryHeadroom(for: .secondaryAnimation),
               let entity = await AssetLoader.loadClipClone(named: playerAsset),
               self.playerInstalledGender == gender,
               self.playerSocialClip == playerClip {
                self.playerRig.installClip(
                    playerClip, entity: entity, heightScale: 1.0,
                    polish: false, startAnimation: false)
                self.applyAppearanceTint()
            }
            if self.playerSocialClip == playerClip,
               self.elapsed < self.playerSocialEndsAt,
               !self.isPlayerMoving {
                self.playerRig.show(playerClip)
            }
        }

        let npcID = npc.id
        let npcAsset = "npc-\(npc.model.rawValue)-\(npcClip.fileStem)"
        let venueAtStart = currentVenue
        Task { @MainActor in
            guard self.hasMemoryHeadroom(for: .secondaryAnimation),
                  let entity = await AssetLoader.loadClipClone(named: npcAsset),
                  self.currentVenue == venueAtStart else { return }
            let rig = venueAtStart == .club
                ? self.npcBrains[npcID]?.rig
                : self.venueNPCBrains[npcID]?.rig
            guard let rig else { return }
            rig.installClip(npcClip, entity: entity, polish: false, startAnimation: true)
            rig.show(npcClip)
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            rig.unloadClip(npcClip)
        }
    }

    func buyAndPlaceApartmentDecor(_ item: ApartmentDecorItem) {
        guard !ownedDecorIDs.contains(item.id) else {
            toggleApartmentDecor(item)
            return
        }
        guard spendCoins(item.price, label: "Decor: \(item.name)") else {
            showCityToast("Need \(item.price) coins for \(item.name).")
            return
        }
        ownedDecorIDs.insert(item.id)
        placedDecorIDs.insert(item.id)
        ApartmentDecorStore.save(owned: ownedDecorIDs, placed: placedDecorIDs)
        mood = min(SimsNeedsStore.maxNeed,
                   mood + configInt("decor.moodGain", 10))
        inspiredUntil = elapsed + Float(max(0, configNumber(
            "decor.inspiredSeconds", 90)))
        CityOpenWorldStore.saveVitals(energy: energy, mood: mood)
        refreshSimsMoodState()
        syncApartmentDecorVisibility(for: currentVenue)
        let inspiredPercent = Int(((SimsMoodState.inspired
            .jobPayMultiplier - 1) * 100).rounded())
        showCityToast("Placed \(item.name)! Inspired +\(inspiredPercent)% job pay.")
    }

    func toggleApartmentDecor(_ item: ApartmentDecorItem) {
        guard ownedDecorIDs.contains(item.id) else { return }
        if placedDecorIDs.contains(item.id) {
            placedDecorIDs.remove(item.id)
            showCityToast("Stored \(item.name).")
        } else {
            placedDecorIDs.insert(item.id)
            inspiredUntil = elapsed + Float(max(0,
                configNumber("decor.toggleInspiredSeconds",
                             60)))
            refreshSimsMoodState()
            showCityToast("Placed \(item.name).")
        }
        ApartmentDecorStore.save(owned: ownedDecorIDs, placed: placedDecorIDs)
        syncApartmentDecorVisibility(for: currentVenue)
    }

    private func syncApartmentDecorVisibility(for venue: Venue) {
        apartmentDecorHolder?.removeFromParent()
        apartmentDecorHolder = nil
        guard venue == .apartment, let root = sceneRoot else { return }
        let itemsToPlace = ApartmentDecorCatalog.all.filter {
            placedDecorIDs.contains($0.id)
        }
        guard !itemsToPlace.isEmpty else { return }
        let group = Entity()
        group.name = "apartmentDecorGroup"
        root.addChild(group)
        apartmentDecorHolder = group
        Task { @MainActor in
            for item in itemsToPlace {
                guard self.currentVenue == .apartment,
                      self.apartmentDecorHolder === group else { return }
                let entity = await ApartmentDecorBuilder.buildEntity(for: item)
                guard self.currentVenue == .apartment,
                      self.apartmentDecorHolder === group else { return }
                group.addChild(entity)
            }
        }
    }
}
