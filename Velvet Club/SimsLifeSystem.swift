//
//  SimsLifeSystem.swift
//  Velvet Club
//
//  Sims-inspired life simulation systems:
//  1. Four live Needs (Energy, Mood, Social, Hunger) + dynamic Emotion/Moodlet state
//     with real gameplay perks (walk speed, job pay bonus, romance bonus).
//  2. Quick proximity NPC social actions (Compliment, Flirt, Dance Together, Give Gift)
//     with instant in-world reaction lines.
//  3. Apartment Build/Buy decorating catalog & RealityKit spawner for The Residence,
//     automatically preferring custom USDZ files (decor-*.usdz) when present and
//     rendering clean procedural luxury furniture otherwise.
//

import Foundation
import RealityKit
import SwiftUI
import UIKit
import simd

// MARK: - Emotion / Moodlet Engine

enum SimsMoodState: String, Sendable {
    case energized = "Energized"
    case flirty = "Flirty"
    case inspired = "Inspired"
    case happy = "Happy"
    case fine = "Fine"
    case tired = "Tired"
    case hungry = "Hungry"
    case lonely = "Lonely"

    var color: Color {
        switch self {
        case .energized: return Color(red: 0.25, green: 0.88, blue: 0.62)
        case .flirty: return Color(red: 0.96, green: 0.34, blue: 0.64)
        case .inspired: return Color(red: 0.36, green: 0.78, blue: 1.0)
        case .happy: return Color(red: 0.44, green: 0.88, blue: 0.42)
        case .fine: return Color(red: 0.96, green: 0.78, blue: 0.36)
        case .tired: return Color(red: 0.68, green: 0.56, blue: 0.96)
        case .hungry: return Color(red: 0.98, green: 0.58, blue: 0.24)
        case .lonely: return Color(red: 0.88, green: 0.42, blue: 0.42)
        }
    }

    var perkSummary: String {
        switch self {
        case .energized: return "+15% walk speed, +20% job tips"
        case .flirty: return "+2 bonus bond on social actions"
        case .inspired: return "+20% job pay & decor bonus"
        case .happy: return "+10% bonus coins on jobs"
        case .fine: return "Balanced vibe"
        case .tired: return "Low energy: sit down or grab coffee"
        case .hungry: return "Low hunger: grab food on Dining Row"
        case .lonely: return "Low social: chat or dance nearby"
        }
    }

    var walkSpeedMultiplier: Float {
        switch self {
        case .energized: return 1.15
        case .tired: return 0.84
        default: return 1.0
        }
    }

    var jobPayMultiplier: Double {
        switch self {
        case .energized, .inspired: return 1.20
        case .happy: return 1.10
        default: return 1.0
        }
    }

    var socialBonusPoints: Int {
        switch self {
        case .flirty: return 2
        case .happy, .energized: return 1
        default: return 0
        }
    }

    var emoji: String {
        switch self {
        case .energized: return "⚡"
        case .flirty: return "😍"
        case .inspired: return "✨"
        case .happy: return "😊"
        case .fine: return "😌"
        case .tired: return "😴"
        case .hungry: return "🍽️"
        case .lonely: return "💭"
        }
    }

    var bannerHeadline: String {
        switch self {
        case .energized: return "You're feeling Energized!"
        case .flirty: return "You're feeling Flirtatious!"
        case .inspired: return "You're feeling Inspired!"
        case .happy: return "You're feeling Happy!"
        case .fine: return "Feeling Balanced"
        case .tired: return "You're feeling Tired..."
        case .hungry: return "You're getting Hungry..."
        case .lonely: return "You're feeling Lonely..."
        }
    }

    var sfx: CityAudio.GameSFX {
        switch self {
        case .flirty: return .emoteFlirt
        case .inspired: return .emoteInspired
        case .energized, .happy, .fine: return .emoteHappy
        case .tired, .hungry, .lonely: return .moodLow
        }
    }
}

/// Native iOS tactile feedback engine for every meaningful game event.
@MainActor
enum Haptics {
    private static let lightGen = UIImpactFeedbackGenerator(style: .light)
    private static let mediumGen = UIImpactFeedbackGenerator(style: .medium)
    private static let heavyGen = UIImpactFeedbackGenerator(style: .heavy)
    private static let selectGen = UISelectionFeedbackGenerator()
    private static let notifyGen = UINotificationFeedbackGenerator()

    static func tap() {
        lightGen.impactOccurred(intensity: 0.75)
    }

    static func medium() {
        mediumGen.impactOccurred(intensity: 0.85)
    }

    static func heavy() {
        heavyGen.impactOccurred(intensity: 0.95)
    }

    static func selection() {
        selectGen.selectionChanged()
    }

    static func success() {
        notifyGen.notificationOccurred(.success)
    }

    static func warning() {
        notifyGen.notificationOccurred(.warning)
    }
}

struct SimsEmotionBanner: Equatable, Identifiable, Sendable {
    let id = UUID()
    let mood: SimsMoodState
    let headline: String
    let subtitle: String
}

struct NPCSpeechBubble: Equatable, Identifiable, Sendable {
    let id = UUID()
    let npcID: String
    let npcName: String
    let stage: String
    let line: String
}

enum SimsNeedsStore {
    private static let socialKey = "vc.sims.social"
    private static let hungerKey = "vc.sims.hunger"

    static func loadSocial() -> Int {
        if UserDefaults.standard.object(forKey: socialKey) == nil {
            return 82
        }
        return min(100, max(0, UserDefaults.standard.integer(forKey: socialKey)))
    }

    static func loadHunger() -> Int {
        if UserDefaults.standard.object(forKey: hungerKey) == nil {
            return 85
        }
        return min(100, max(0, UserDefaults.standard.integer(forKey: hungerKey)))
    }

    static func save(social: Int, hunger: Int) {
        UserDefaults.standard.set(min(100, max(0, social)), forKey: socialKey)
        UserDefaults.standard.set(min(100, max(0, hunger)), forKey: hungerKey)
    }
}

// MARK: - Quick NPC Social Actions

enum SimsQuickSocialAction: String, CaseIterable, Identifiable, Sendable {
    case compliment
    case flirt
    case dance
    case gift

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compliment: return "Compliment"
        case .flirt: return "Flirt"
        case .dance: return "Dance"
        case .gift: return "Gift (25)"
        }
    }

    var symbol: String {
        switch self {
        case .compliment: return "sparkles"
        case .flirt: return "heart.fill"
        case .dance: return "music.note"
        case .gift: return "gift.fill"
        }
    }

    var coinCost: Int {
        self == .gift ? 25 : 0
    }

    func reactionLine(for npc: NPC, stage: RelationshipStage) -> String {
        switch self {
        case .compliment:
            return "\(npc.name): \"Appreciate that. You have a good eye.\""
        case .flirt:
            if stage == .stranger {
                return "\(npc.name): \"Smooth. Let's see if you can keep up.\""
            }
            return "\(npc.name): \"You always know how to get my attention.\""
        case .dance:
            return "\(npc.name): \"Now this is my track. Don't stop.\""
        case .gift:
            return "\(npc.name): \"Wait, for me? You just made my night.\""
        }
    }
}

// MARK: - Apartment Build / Buy Decorating System

struct ApartmentDecorItem: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let category: String
    let price: Int
    let detail: String
    /// Optional drop-in USDZ stem in Velvet Club/Assets3D (e.g. "decor-neon-sign").
    let usdzName: String
    /// Verified open slot inside The Residence apartment (22 x 16 m).
    let slotPosition: SIMD3<Float>
    let slotYaw: Float
    let accentColor: SIMD3<Float>
}

enum ApartmentDecorCatalog {
    static let all: [ApartmentDecorItem] = [
        ApartmentDecorItem(
            id: "decor-lamp",
            name: "Gold Arc Lamp",
            category: "Lighting",
            price: 90,
            detail: "Warm brass floor lamp for the lounge corner",
            usdzName: "decor-floor-lamp",
            slotPosition: SIMD3<Float>(-3.6, 0, -2.6),
            slotYaw: 0.4,
            accentColor: SIMD3<Float>(0.96, 0.80, 0.42)),
        ApartmentDecorItem(
            id: "decor-plant",
            name: "Monstera Planter",
            category: "Plants",
            price: 75,
            detail: "Sculpted ceramic pot with lush greenery",
            usdzName: "decor-monstera-planter",
            slotPosition: SIMD3<Float>(2.2, 0, -5.8),
            slotYaw: 0,
            accentColor: SIMD3<Float>(0.22, 0.62, 0.34)),
        ApartmentDecorItem(
            id: "decor-neon",
            name: "Velvet Wall Glow",
            category: "Art",
            price: 120,
            detail: "Rose-gold neon accent panel",
            usdzName: "decor-neon-sign",
            slotPosition: SIMD3<Float>(-1.2, 1.85, -7.25),
            slotYaw: 0,
            accentColor: SIMD3<Float>(0.95, 0.25, 0.58)),
        ApartmentDecorItem(
            id: "decor-ottoman",
            name: "Velvet Pouf",
            category: "Seating",
            price: 110,
            detail: "Plush royal-plum lounge ottoman",
            usdzName: "decor-velvet-ottoman",
            slotPosition: SIMD3<Float>(-3.8, 0, 1.4),
            slotYaw: 0.2,
            accentColor: SIMD3<Float>(0.52, 0.16, 0.44)),
        ApartmentDecorItem(
            id: "decor-vinyl",
            name: "Vinyl Console",
            category: "Audio",
            price: 130,
            detail: "Walnut turntable stand with warm deck light",
            usdzName: "decor-vinyl-console",
            slotPosition: SIMD3<Float>(1.4, 0, -1.6),
            slotYaw: -Float.pi / 2,
            accentColor: SIMD3<Float>(0.88, 0.64, 0.30)),
        ApartmentDecorItem(
            id: "decor-barcart",
            name: "Champagne Cart",
            category: "Lounge",
            price: 180,
            detail: "Brushed-gold rolling cart with crystal bottles",
            usdzName: "decor-bar-cart",
            slotPosition: SIMD3<Float>(2.5, 0, 0.2),
            slotYaw: -0.4,
            accentColor: SIMD3<Float>(0.96, 0.78, 0.36)),
        ApartmentDecorItem(
            id: "decor-djdeck",
            name: "Home DJ Deck",
            category: "Audio",
            price: 220,
            detail: "Compact dual-platter practice setup",
            usdzName: "decor-dj-deck",
            slotPosition: SIMD3<Float>(-1.8, 0, 0.4),
            slotYaw: Float.pi,
            accentColor: SIMD3<Float>(0.24, 0.76, 0.96)),
        ApartmentDecorItem(
            id: "decor-canvas",
            name: "Gilded Gallery Frame",
            category: "Art",
            price: 140,
            detail: "Framed gold-leaf statement artwork",
            usdzName: "decor-gallery-frame",
            slotPosition: SIMD3<Float>(2.4, 1.85, -7.25),
            slotYaw: 0,
            accentColor: SIMD3<Float>(0.92, 0.72, 0.32))
    ]

    static func item(id: String) -> ApartmentDecorItem? {
        all.first { $0.id == id }
    }
}

enum ApartmentDecorStore {
    private static let ownedKey = "vc.apartment.decor.owned"
    private static let placedKey = "vc.apartment.decor.placed"

    static func loadOwned() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: ownedKey) ?? [])
    }

    static func loadPlaced() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: placedKey) ?? [])
    }

    static func save(owned: Set<String>, placed: Set<String>) {
        UserDefaults.standard.set(Array(owned).sorted(), forKey: ownedKey)
        UserDefaults.standard.set(Array(placed).sorted(), forKey: placedKey)
    }
}

@MainActor
enum ApartmentDecorBuilder {

    /// Builds one placed apartment item. If a matching custom
    /// USDZ exists in Assets3D, loads it; otherwise builds a
    /// clean multi-part procedural RealityKit prop.
    static func buildEntity(for item: ApartmentDecorItem) async -> Entity {
        let holder = Entity()
        holder.name = "apartment-decor-\(item.id)"
        holder.position = item.slotPosition
        holder.orientation = simd_quatf(
            angle: item.slotYaw, axis: SIMD3<Float>(0, 1, 0))

        if let loaded = await AssetLoader.loadRigidClone(named: item.usdzName) {
            let bounds = loaded.visualBounds(relativeTo: nil)
            if bounds.min.y.isFinite && item.slotPosition.y == 0 {
                loaded.position.y -= bounds.min.y
            }
            holder.addChild(loaded)
            return holder
        }

        let accent = UIColor(
            red: CGFloat(item.accentColor.x),
            green: CGFloat(item.accentColor.y),
            blue: CGFloat(item.accentColor.z),
            alpha: 1)
        let goldMat = SimpleMaterial(
            color: UIColor(red: 0.90, green: 0.72, blue: 0.34, alpha: 1),
            roughness: 0.28, isMetallic: true)
        let darkWood = SimpleMaterial(
            color: UIColor(red: 0.16, green: 0.11, blue: 0.09, alpha: 1),
            roughness: 0.55, isMetallic: false)
        let accentMat = SimpleMaterial(
            color: accent, roughness: 0.45, isMetallic: false)
        let glowMat = UnlitMaterial(color: accent)

        switch item.id {
        case "decor-lamp":
            let base = ModelEntity(
                mesh: .generateCylinder(height: 0.05, radius: 0.22),
                materials: [goldMat])
            base.position.y = 0.025
            let pole = ModelEntity(
                mesh: .generateCylinder(height: 1.65, radius: 0.025),
                materials: [goldMat])
            pole.position.y = 0.85
            let shade = ModelEntity(
                mesh: .generateCylinder(height: 0.26, radius: 0.20),
                materials: [glowMat])
            shade.position.y = 1.68
            holder.addChild(base)
            holder.addChild(pole)
            holder.addChild(shade)

        case "decor-plant":
            let pot = ModelEntity(
                mesh: .generateCylinder(height: 0.42, radius: 0.22),
                materials: [SimpleMaterial(
                    color: UIColor(white: 0.90, alpha: 1),
                    roughness: 0.35, isMetallic: false)])
            pot.position.y = 0.21
            holder.addChild(pot)
            for i in 0..<5 {
                let angle = Float(i) * (2 * .pi / 5)
                let leaf = ModelEntity(
                    mesh: .generateSphere(radius: 0.22),
                    materials: [accentMat])
                leaf.scale = SIMD3<Float>(0.9, 1.35, 0.5)
                leaf.position = SIMD3<Float>(
                    cos(angle) * 0.14, 0.62 + Float(i % 2) * 0.14, sin(angle) * 0.14)
                holder.addChild(leaf)
            }

        case "decor-neon":
            let frame = ModelEntity(
                mesh: .generateBox(width: 1.45, height: 0.52, depth: 0.06, cornerRadius: 0.02),
                materials: [darkWood])
            let tube = ModelEntity(
                mesh: .generateBox(width: 1.28, height: 0.34, depth: 0.03, cornerRadius: 0.015),
                materials: [glowMat])
            tube.position.z = 0.035
            holder.addChild(frame)
            holder.addChild(tube)

        case "decor-ottoman":
            let base = ModelEntity(
                mesh: .generateCylinder(height: 0.06, radius: 0.34),
                materials: [goldMat])
            base.position.y = 0.03
            let cushion = ModelEntity(
                mesh: .generateCylinder(height: 0.34, radius: 0.38),
                materials: [accentMat])
            cushion.position.y = 0.23
            holder.addChild(base)
            holder.addChild(cushion)

        case "decor-vinyl":
            let body = ModelEntity(
                mesh: .generateBox(width: 1.1, height: 0.72, depth: 0.45, cornerRadius: 0.02),
                materials: [darkWood])
            body.position.y = 0.36
            let platter = ModelEntity(
                mesh: .generateCylinder(height: 0.04, radius: 0.16),
                materials: [goldMat])
            platter.position = SIMD3<Float>(-0.2, 0.74, 0)
            let strip = ModelEntity(
                mesh: .generateBox(width: 0.96, height: 0.04, depth: 0.02),
                materials: [glowMat])
            strip.position = SIMD3<Float>(0, 0.64, 0.23)
            holder.addChild(body)
            holder.addChild(platter)
            holder.addChild(strip)

        case "decor-barcart":
            let top = ModelEntity(
                mesh: .generateBox(width: 0.86, height: 0.04, depth: 0.46),
                materials: [goldMat])
            top.position.y = 0.78
            let shelf = ModelEntity(
                mesh: .generateBox(width: 0.82, height: 0.04, depth: 0.42),
                materials: [darkWood])
            shelf.position.y = 0.34
            holder.addChild(top)
            holder.addChild(shelf)
            for bx in [-0.22, 0.0, 0.20] as [Float] {
                let bottle = ModelEntity(
                    mesh: .generateCylinder(height: 0.26, radius: 0.045),
                    materials: [bx == 0 ? glowMat : accentMat])
                bottle.position = SIMD3<Float>(bx, 0.93, 0)
                holder.addChild(bottle)
            }

        case "decor-djdeck":
            let stand = ModelEntity(
                mesh: .generateBox(width: 1.25, height: 0.88, depth: 0.55, cornerRadius: 0.02),
                materials: [darkWood])
            stand.position.y = 0.44
            for dx in [-0.34, 0.34] as [Float] {
                let jog = ModelEntity(
                    mesh: .generateCylinder(height: 0.04, radius: 0.16),
                    materials: [goldMat])
                jog.position = SIMD3<Float>(dx, 0.90, 0)
                holder.addChild(jog)
            }
            let led = ModelEntity(
                mesh: .generateBox(width: 1.15, height: 0.05, depth: 0.02),
                materials: [glowMat])
            led.position = SIMD3<Float>(0, 0.82, 0.28)
            holder.addChild(stand)
            holder.addChild(led)

        default:
            let frame = ModelEntity(
                mesh: .generateBox(width: 1.3, height: 0.85, depth: 0.05),
                materials: [goldMat])
            let art = ModelEntity(
                mesh: .generateBox(width: 1.14, height: 0.69, depth: 0.03),
                materials: [accentMat])
            art.position.z = 0.025
            holder.addChild(frame)
            holder.addChild(art)
        }

        return holder
    }
}
