//
//  NPCData.swift
//  Velvet Club
//
//  The six club regulars plus the Phase 2 venue cast.
//  Chat replies here are local placeholder lines only.
//  There is no backend, no network call and no AI model yet.
//

import Foundation
import UIKit

struct NPC: Identifiable {
    let id: String
    let name: String
    let role: String
    let bodyColor: UIColor
    let skinColor: UIColor
    let hairColor: UIColor
    let homePosition: SIMD3<Float>
    let facingYaw: Float
    let model: NPCModel
    let dancesOnFloor: Bool
    let carriesSign: Bool
    let replies: [String]
    /// Bond points multiplier from a pack override, 1
    /// when the pack says nothing.
    var friendshipGain: Double = 1
    /// Pack walk speed in m/s, nil keeps the venue pace.
    var walkSpeed: Double? = nil
    /// Pack venue id, recorded only. Placement still
    /// comes from the venue layout, so this never moves
    /// an NPC on its own.
    var venueID: String? = nil
}

/// Rocketbox NPC models. Raw values are the asset file stems:
/// npc-f1-idle.usdz, npc-f1-dance.usdz and so on. Lena reuses
/// f1 and Marcus reuses m1 at a different scale.
enum NPCModel: String, CaseIterable {
    case f1, f2, m1, m2
}

enum NPCData {
    private static let baseAll: [NPC] = [
        NPC(id: "maya", name: "Maya", role: "Regular on the dance floor",
            bodyColor: UIColor(red: 0.85, green: 0.20, blue: 0.45, alpha: 1),
            skinColor: UIColor(red: 0.55, green: 0.36, blue: 0.24, alpha: 1),
            hairColor: UIColor(red: 0.08, green: 0.05, blue: 0.05, alpha: 1),
            homePosition: SIMD3<Float>(-2.6, 0, -2.5), facingYaw: 0.4, model: .f1, dancesOnFloor: true, carriesSign: false,
            replies: [
                "You picked a good night. The DJ has been building to this set for an hour.",
                "I come here every Friday. This floor is my reset button.",
                "Dance first, talk after. That is the rule here.",
                "Okay, you have good energy. Stick around."
            ]),
        NPC(id: "jordan", name: "Jordan", role: "Regular on the dance floor",
            bodyColor: UIColor(red: 0.15, green: 0.45, blue: 0.85, alpha: 1),
            skinColor: UIColor(red: 0.85, green: 0.62, blue: 0.45, alpha: 1),
            hairColor: UIColor(red: 0.25, green: 0.15, blue: 0.08, alpha: 1),
            homePosition: SIMD3<Float>(2.4, 0, -1.4), facingYaw: -0.5, model: .m1, dancesOnFloor: true, carriesSign: false,
            replies: [
                "First time here? You can tell by how people watch the lights.",
                "The rooftop is quieter if you want an actual conversation later.",
                "I requested this track three weeks ago. Worth the wait.",
                "You are settling in fast. Most people take a night."
            ]),
        NPC(id: "sofia", name: "Sofia", role: "At the bar",
            bodyColor: UIColor(red: 0.55, green: 0.25, blue: 0.85, alpha: 1),
            skinColor: UIColor(red: 0.92, green: 0.72, blue: 0.55, alpha: 1),
            hairColor: UIColor(red: 0.45, green: 0.25, blue: 0.10, alpha: 1),
            homePosition: SIMD3<Float>(10.8, 0, 3), facingYaw: -1.2, model: .f2, dancesOnFloor: false, carriesSign: true,
            replies: [
                "The bartender remembers everyone's order. Test him.",
                "I am deciding between one more song and calling it a night. One more song is winning.",
                "You have a good eye. This outfit took planning.",
                "Sit with us next time. The bar crowd is the real club."
            ]),
        NPC(id: "andre", name: "Andre", role: "At the bar",
            bodyColor: UIColor(red: 0.10, green: 0.65, blue: 0.45, alpha: 1),
            skinColor: UIColor(red: 0.40, green: 0.26, blue: 0.17, alpha: 1),
            hairColor: UIColor(red: 0.05, green: 0.05, blue: 0.05, alpha: 1),
            homePosition: SIMD3<Float>(-14.6, 0, 2.8), facingYaw: -1.4, model: .m2, dancesOnFloor: false, carriesSign: false,
            replies: [
                "I used to DJ nights like this. Now I just judge the transitions quietly.",
                "That drop was clean. Whoever is on tonight knows the room.",
                "New face. Welcome to the Velvet Club.",
                "You keep showing up, people start saving you a seat. That is how it works."
            ]),
        NPC(id: "lena", name: "Lena", role: "VIP table",
            bodyColor: UIColor(red: 0.95, green: 0.55, blue: 0.15, alpha: 1),
            skinColor: UIColor(red: 0.96, green: 0.78, blue: 0.62, alpha: 1),
            hairColor: UIColor(red: 0.85, green: 0.70, blue: 0.35, alpha: 1),
            homePosition: SIMD3<Float>(-12.8, 0, -7.6), facingYaw: 1.1, model: .f1, dancesOnFloor: false, carriesSign: true,
            replies: [
                "We booked this table for a birthday. Half the group is still on the floor.",
                "The view from here is the whole point. You see everyone arrive.",
                "Careful, keep talking to me and my friends will adopt you.",
                "You are officially part of the table now. No take backs."
            ]),
        NPC(id: "marcus", name: "Marcus", role: "Near the DJ booth",
            bodyColor: UIColor(red: 0.90, green: 0.80, blue: 0.20, alpha: 1),
            skinColor: UIColor(red: 0.62, green: 0.42, blue: 0.28, alpha: 1),
            hairColor: UIColor(red: 0.10, green: 0.08, blue: 0.06, alpha: 1),
            homePosition: SIMD3<Float>(5.4, 0, -7.8), facingYaw: 2.8, model: .m1, dancesOnFloor: false, carriesSign: false,
            replies: [
                "Stand here long enough and you feel the bass in your ribs. Best spot in the room.",
                "I am learning to DJ. Watching a real set up close is the whole education.",
                "You feel that build? Here it comes.",
                "Next week I am bringing my own demo. You should hear it first."
            ])
    ]

    /// Club cast with pack overrides applied. Cached by
    /// pack generation because the frame loop reads this
    /// every step.
    static var all: [NPC] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        if cachedGeneration == VelvetPackStore.generation,
           let cachedAll {
            return cachedAll
        }
        let resolved = baseAll.map(applyingOverride)
        cachedGeneration = VelvetPackStore.generation
        cachedAll = resolved
        return resolved
    }

    private static let cacheLock = NSLock()
    private nonisolated(unsafe) static var cachedGeneration = -1
    private nonisolated(unsafe) static var cachedAll: [NPC]?

    /// One NPC with its pack override and dotted keys
    /// applied: npc.<id>.name, .role, .lines,
    /// .friendshipGain, .walkSpeed, .venueID. Colours,
    /// model, home position and sign or dance behaviour
    /// stay bundled; a pack cannot move or recast anyone.
    static func applyingOverride(_ npc: NPC) -> NPC {
        let override = VelvetPackStore.config
            .npcOverrides[npc.id]
        let lines = override.flatMap {
            $0.lines.isEmpty ? nil : $0.lines
        }
        let walkKey = VelvetPackStore.number(
            "npc.\(npc.id).walkSpeed", -1)
        let venueText = VelvetPackStore.text(
            "npc.\(npc.id).venueID", override?.venueID ?? "")
        return NPC(
            id: npc.id,
            name: VelvetPackStore.text(
                "npc.\(npc.id).name", override?.name ?? npc.name),
            role: VelvetPackStore.text(
                "npc.\(npc.id).role", override?.role ?? npc.role),
            bodyColor: colour(override?.bodyColor,
                              fallback: npc.bodyColor),
            skinColor: colour(override?.skinColor,
                              fallback: npc.skinColor),
            hairColor: colour(override?.hairColor,
                              fallback: npc.hairColor),
            homePosition: position(override?.homePosition,
                                   fallback: npc.homePosition),
            facingYaw: override?.facingYawDeg.map {
                $0 * Float.pi / 180
            } ?? npc.facingYaw,
            model: npc.model,
            dancesOnFloor: override?.dancesOnFloor
                ?? npc.dancesOnFloor,
            carriesSign: override?.carriesSign
                ?? npc.carriesSign,
            replies: VelvetPackStore.list(
                "npc.\(npc.id).lines", lines ?? npc.replies),
            friendshipGain: max(0, VelvetPackStore.number(
                "npc.\(npc.id).friendshipGain",
                override?.friendshipGain ?? 1)),
            walkSpeed: walkKey >= 0
                ? walkKey : override?.walkSpeed,
            venueID: venueText.isEmpty ? nil : venueText)
    }

    private static func colour(
        _ rgb: [Float]?, fallback: UIColor) -> UIColor {
        guard let rgb, rgb.count >= 3 else { return fallback }
        return UIColor(
            red: CGFloat(min(1, max(0, rgb[0]))),
            green: CGFloat(min(1, max(0, rgb[1]))),
            blue: CGFloat(min(1, max(0, rgb[2]))),
            alpha: 1)
    }

    private static func position(
        _ values: [Float]?,
        fallback: SIMD3<Float>) -> SIMD3<Float> {
        guard let values else { return fallback }
        return SIMD3<Float>(
            values.count > 0 ? values[0] : fallback.x,
            values.count > 1 ? values[1] : fallback.y,
            values.count > 2 ? values[2] : fallback.z)
    }

    static func stageLabel(forScore score: Int) -> String {
        let threshold = Int(VelvetPackStore.number(
            "relationship.friendThreshold", 30))
        return score >= threshold
            ? VelvetPackStore.text(
                "relationship.stage.friend", "Friend")
            : VelvetPackStore.text(
                "relationship.stage.stranger", "Stranger")
    }

    // MARK: - Phase 2 venue cast
    //
    // Same Rocketbox models and idle / walk clips as the
    // club cast, different people per venue. Placement,
    // behaviour and waypoints live in VenueLayout. These
    // NPCs never enter the club and the club six never
    // leave it, so club brains are untouched.

    private static let baseStreetWalkerA = NPC(
        id: "mina", name: "Mina", role: "Walking Velvet Street",
        bodyColor: UIColor(red: 0.90, green: 0.30, blue: 0.25, alpha: 1),
        skinColor: UIColor(red: 0.62, green: 0.42, blue: 0.28, alpha: 1),
        hairColor: UIColor(red: 0.10, green: 0.06, blue: 0.05, alpha: 1),
        homePosition: SIMD3<Float>(-34, 0, 0.2), facingYaw: Float.pi / 2,
        model: .f2, dancesOnFloor: false, carriesSign: false,
        replies: [
            "This street wakes up after dark. Every door is a different night.",
            "I am heading to the rooftop. The lift lobby is past the club.",
            "You look new here. Start with the club, end wherever the night takes you."
        ])

    private static let baseStreetWalkerB = NPC(
        id: "theo", name: "Theo", role: "Walking Velvet Street",
        bodyColor: UIColor(red: 0.20, green: 0.35, blue: 0.70, alpha: 1),
        skinColor: UIColor(red: 0.85, green: 0.62, blue: 0.45, alpha: 1),
        hairColor: UIColor(red: 0.30, green: 0.18, blue: 0.08, alpha: 1),
        homePosition: SIMD3<Float>(8, 0, 0.4), facingYaw: -Float.pi / 2,
        model: .m2, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Boutique first, club after. That is the order on this street.",
            "Mind the cars. Supercars love cruising Velvet Strip at sunset.",
            "The chapel at the end of the block is quieter than you would think."
        ])

    private static let baseStreetWalkerC = NPC(
        id: "camille", name: "Camille", role: "Bayfront Park Amphitheater",
        bodyColor: UIColor(red: 0.85, green: 0.65, blue: 0.25, alpha: 1),
        skinColor: UIColor(red: 0.56, green: 0.36, blue: 0.22, alpha: 1),
        hairColor: UIColor(red: 0.08, green: 0.06, blue: 0.05, alpha: 1),
        homePosition: SIMD3<Float>(152, 0, 128), facingYaw: Float.pi / 2,
        model: .f1, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Bayfront Park catches the best breeze off Biscayne Bay after sunset.",
            "Soundcheck at the amphitheater starts soon. Stick around by the seawall.",
            "You can see the cruise ships gliding under MacArthur I-395 from here."
        ])

    private static let baseStreetWalkerD = NPC(
        id: "devon", name: "Devon", role: "Brickell Financial District",
        bodyColor: UIColor(red: 0.16, green: 0.18, blue: 0.24, alpha: 1),
        skinColor: UIColor(red: 0.44, green: 0.28, blue: 0.18, alpha: 1),
        hairColor: UIColor(red: 0.06, green: 0.05, blue: 0.05, alpha: 1),
        homePosition: SIMD3<Float>(-129.5, 0, 560), facingYaw: 0,
        model: .m1, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Welcome to Brickell. Every glass tower down this avenue lights up after dark.",
            "Supercars love rolling south across the Miami River bridge on Friday nights.",
            "If you want rooftop views over Biscayne Bay, Brickell never misses."
        ])

    private static let baseStreetWalkerE = NPC(
        id: "chloe", name: "Chloe", role: "Ocean Drive Art Deco",
        bodyColor: UIColor(red: 0.78, green: 0.28, blue: 0.52, alpha: 1),
        skinColor: UIColor(red: 0.90, green: 0.74, blue: 0.62, alpha: 1),
        hairColor: UIColor(red: 0.42, green: 0.24, blue: 0.12, alpha: 1),
        homePosition: SIMD3<Float>(2100.5, 0, -75), facingYaw: 0,
        model: .f2, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Ocean Drive at dusk hits different when all the Art Deco hotel neon comes on.",
            "Cross Lummus Park right here and your feet are in the Atlantic sand.",
            "That drive over MacArthur Causeway never gets old."
        ])

    private static let baseStreetWalkerF = NPC(
        id: "darius", name: "Darius", role: "Wynwood Walls Arts District",
        bodyColor: UIColor(red: 0.22, green: 0.48, blue: 0.44, alpha: 1),
        skinColor: UIColor(red: 0.68, green: 0.48, blue: 0.34, alpha: 1),
        hairColor: UIColor(red: 0.10, green: 0.08, blue: 0.07, alpha: 1),
        homePosition: SIMD3<Float>(-700, 0, -565), facingYaw: Float.pi / 2,
        model: .m2, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Fresh murals go up in Wynwood every season. Check the plaza walls behind me.",
            "Start with street art in Wynwood, then cruise straight down to Velvet Club.",
            "NW 2nd Ave turns into one big block party once the galleries open."
        ])

    private static let baseStreetSouthBeach = NPC(
        id: "mateo", name: "Mateo", role: "South Beach & Lummus Park",
        bodyColor: UIColor(red: 0.15, green: 0.70, blue: 0.75, alpha: 1),
        skinColor: UIColor(red: 0.76, green: 0.54, blue: 0.38, alpha: 1),
        hairColor: UIColor(red: 0.14, green: 0.10, blue: 0.07, alpha: 1),
        homePosition: SIMD3<Float>(2128, 0, -35), facingYaw: 0,
        model: .m2, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Warm water, pink sky, palms leaning into the breeze. Classic South Beach.",
            "Take a jog down Lummus Park to South Pointe if you want the best ocean view.",
            "Half the crowd from the beach ends up at Velvet Club past midnight."
        ])

    private static let baseStreetWynwood = NPC(
        id: "elena", name: "Elena", role: "Wynwood Muralist",
        bodyColor: UIColor(red: 0.92, green: 0.44, blue: 0.18, alpha: 1),
        skinColor: UIColor(red: 0.84, green: 0.64, blue: 0.50, alpha: 1),
        hairColor: UIColor(red: 0.12, green: 0.08, blue: 0.12, alpha: 1),
        homePosition: SIMD3<Float>(-685, 0, -575), facingYaw: Float.pi,
        model: .f1, dancesOnFloor: false, carriesSign: false,
        replies: [
            "I still have spray paint on my cuffs from the Flamingo Pop mural.",
            "Every block in Wynwood tells a different story if you slow down and look.",
            "Catch me at the rooftop lounge after I finish this wall."
        ])

    private static let baseStreetStarIsland = NPC(
        id: "valentina", name: "Valentina", role: "Star Island Waterfront",
        bodyColor: UIColor(red: 0.94, green: 0.86, blue: 0.76, alpha: 1),
        skinColor: UIColor(red: 0.80, green: 0.58, blue: 0.44, alpha: 1),
        hairColor: UIColor(red: 0.22, green: 0.14, blue: 0.08, alpha: 1),
        homePosition: SIMD3<Float>(1049.5, 0, -58), facingYaw: 0,
        model: .f2, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Star Island is quiet compared to Ocean Drive, just yachts and bay reflections.",
            "Look west across Biscayne Bay. The whole Downtown and Brickell skyline glows.",
            "Venetian Causeway north of here is the best scenic drive in Miami."
        ])

    private static let baseStreetCollins = NPC(
        id: "rafi", name: "Rafi", role: "Collins Ave Nightlife",
        bodyColor: UIColor(red: 0.28, green: 0.22, blue: 0.46, alpha: 1),
        skinColor: UIColor(red: 0.66, green: 0.46, blue: 0.34, alpha: 1),
        hairColor: UIColor(red: 0.07, green: 0.06, blue: 0.06, alpha: 1),
        homePosition: SIMD3<Float>(1931, 0, -85), facingYaw: 0,
        model: .m1, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Collins Ave is where the beach clubs and luxury hotels stay awake all night.",
            "One block east is Ocean Drive, one bridge west is Velvet Club.",
            "Keep your ride clean if you are cruising Miami Beach tonight."
        ])

    private static let baseRooftopLoungerA = NPC(
        id: "nova", name: "Nova", role: "Skyline Rooftop DJ",
        bodyColor: UIColor(red: 0.15, green: 0.70, blue: 0.55, alpha: 1),
        skinColor: UIColor(red: 0.92, green: 0.72, blue: 0.55, alpha: 1),
        hairColor: UIColor(red: 0.55, green: 0.30, blue: 0.12, alpha: 1),
        homePosition: SIMD3<Float>(3.5, 0, -10.65), facingYaw: 0,
        model: .f1, dancesOnFloor: false, carriesSign: false,
        replies: [
            "You found the roof. Good.",
            "Sunset set. Nothing else sounds like this.",
            "Stay for the last track. The skyline does the rest."
        ])

    private static let baseRooftopLoungerB = NPC(
        id: "kai", name: "Kai", role: "Near the rooftop cabanas",
        bodyColor: UIColor(red: 0.95, green: 0.60, blue: 0.15, alpha: 1),
        skinColor: UIColor(red: 0.45, green: 0.30, blue: 0.20, alpha: 1),
        hairColor: UIColor(red: 0.06, green: 0.05, blue: 0.05, alpha: 1),
        homePosition: SIMD3<Float>(11.6, 0, 0), facingYaw: -0.8,
        model: .m1, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Cabana side is calmer. Bar side is where the stories start.",
            "I come up here between sets. Best air in the building.",
            "Grab a daybed before someone else claims it."
        ])

    private static let baseBoutiqueShopper = NPC(
        id: "priya", name: "Priya", role: "Shopping at Drip District",
        bodyColor: UIColor(red: 0.85, green: 0.65, blue: 0.10, alpha: 1),
        skinColor: UIColor(red: 0.58, green: 0.38, blue: 0.25, alpha: 1),
        hairColor: UIColor(red: 0.08, green: 0.05, blue: 0.05, alpha: 1),
        homePosition: SIMD3<Float>(-9.9, 0, 0), facingYaw: -Float.pi / 2,
        model: .f2, dancesOnFloor: false, carriesSign: false,
        replies: [
            "The mannequins in the middle change every week. I check every week.",
            "Fitting rooms are at the back. The mirror there tells the truth.",
            "If you are going to the club after, dress like you mean it."
        ])

    private static let baseBoutiqueStaff = NPC(
        id: "zara", name: "Zara", role: "Drip District stylist",
        bodyColor: UIColor(red: 0.25, green: 0.25, blue: 0.30, alpha: 1),
        skinColor: UIColor(red: 0.96, green: 0.78, blue: 0.62, alpha: 1),
        hairColor: UIColor(red: 0.70, green: 0.55, blue: 0.30, alpha: 1),
        homePosition: SIMD3<Float>(-7.2, 0, -7.55), facingYaw: 0,
        model: .m1, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Let me look at you. Okay, we can work with this.",
            "Shoe wall is worth a look before you decide.",
            "Checkout is right here when you are ready."
        ])

    private static let baseApartmentResident = NPC(
        id: "ren", name: "Ren", role: "Lives at The Residence",
        bodyColor: UIColor(red: 0.45, green: 0.55, blue: 0.85, alpha: 1),
        skinColor: UIColor(red: 0.88, green: 0.66, blue: 0.50, alpha: 1),
        hairColor: UIColor(red: 0.12, green: 0.08, blue: 0.06, alpha: 1),
        homePosition: SIMD3<Float>(-4, 0, 0), facingYaw: 0.9,
        model: .f1, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Living above the street is loud and worth it.",
            "Kitchen stools get more use than the sofa. That is apartment life.",
            "The window view at night is the whole reason I took this place."
        ])

    private static let baseChapelPartnerA = NPC(
        id: "amara", name: "Amara", role: "At the chapel altar",
        bodyColor: UIColor(red: 0.95, green: 0.92, blue: 0.88, alpha: 1),
        skinColor: UIColor(red: 0.50, green: 0.33, blue: 0.22, alpha: 1),
        hairColor: UIColor(red: 0.07, green: 0.05, blue: 0.05, alpha: 1),
        homePosition: SIMD3<Float>(-0.45, 0, 3.4), facingYaw: Float.pi,
        model: .f2, dancesOnFloor: false, carriesSign: false,
        replies: [
            "We picked this chapel because the street outside is where we met.",
            "I am nervous and happy at the same time. Mostly happy.",
            "Take a seat in a pew if you are staying."
        ])

    private static let baseChapelPartnerB = NPC(
        id: "elias", name: "Elias", role: "At the chapel altar",
        bodyColor: UIColor(red: 0.12, green: 0.14, blue: 0.25, alpha: 1),
        skinColor: UIColor(red: 0.78, green: 0.56, blue: 0.40, alpha: 1),
        hairColor: UIColor(red: 0.15, green: 0.10, blue: 0.07, alpha: 1),
        homePosition: SIMD3<Float>(0.45, 0, 3.4), facingYaw: Float.pi,
        model: .m2, dancesOnFloor: false, carriesSign: false,
        replies: [
            "I rehearsed my lines all week. I will still forget one.",
            "She said yes on this street. Full circle.",
            "Thanks for being here. It means a lot."
        ])

    private static let baseChapelOfficiant = NPC(
        id: "pastor_eli", name: "Pastor Eli", role: "Chapel officiant",
        bodyColor: UIColor(red: 0.30, green: 0.20, blue: 0.45, alpha: 1),
        skinColor: UIColor(red: 0.65, green: 0.45, blue: 0.32, alpha: 1),
        hairColor: UIColor(red: 0.40, green: 0.40, blue: 0.42, alpha: 1),
        homePosition: SIMD3<Float>(0.9, 0, -12.35), facingYaw: 0,
        model: .m1, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Welcome in. Love brought you, or curiosity?",
            "The stained glass does half my job for me.",
            "Sit anywhere. The aisle seats go first."
        ])

    // Dining cashiers, idle behind the interior
    // counters (CityMap.diningGeometry counter points,
    // cashier 1.7 m behind, facing the door).
    private static let baseCafeCashier = NPC(
        id: "rosa_cafe", name: "Rosa", role: "Velvet Cafe cashier",
        bodyColor: UIColor(red: 0.12, green: 0.45, blue: 0.38, alpha: 1),
        skinColor: UIColor(red: 0.62, green: 0.42, blue: 0.28, alpha: 1),
        hairColor: UIColor(red: 0.08, green: 0.05, blue: 0.05, alpha: 1),
        homePosition: SIMD3<Float>(-258, 0, -410.2), facingYaw: 0,
        model: .f2, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Welcome in. Order at the counter and I will sort the rest.",
            "The cafe tables by the front get the plaza breeze.",
            "Coffee first, then the city. That is the order."
        ])

    private static let baseBistroCashier = NPC(
        id: "marco_bistro", name: "Marco", role: "Velvet Bistro cashier",
        bodyColor: UIColor(red: 0.55, green: 0.16, blue: 0.22, alpha: 1),
        skinColor: UIColor(red: 0.85, green: 0.62, blue: 0.45, alpha: 1),
        hairColor: UIColor(red: 0.10, green: 0.06, blue: 0.05, alpha: 1),
        homePosition: SIMD3<Float>(-215, 0, -413.0), facingYaw: 0,
        model: .m2, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Good evening. The bistro menu is on the counter.",
            "Take a table inside, the plaza is loud tonight.",
            "Order here and I will bring it to the pass."
        ])

    private static let baseBurgerCashier = NPC(
        id: "jade_burger", name: "Jade", role: "Velvet Burger cashier",
        bodyColor: UIColor(red: 0.92, green: 0.55, blue: 0.12, alpha: 1),
        skinColor: UIColor(red: 0.56, green: 0.36, blue: 0.22, alpha: 1),
        hairColor: UIColor(red: 0.08, green: 0.06, blue: 0.05, alpha: 1),
        homePosition: SIMD3<Float>(-172, 0, -409.0), facingYaw: 0,
        model: .f1, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Hey. Burgers, fries, shakes, all at this counter.",
            "Grab a chair inside if the plaza benches are full.",
            "Order now, eat hot. Simple."
        ])

    private static let baseMarlinsStaff = NPC(
        id: "marlinsStaff", name: "Dre", role: "loanDepot Park tickets",
        bodyColor: UIColor(red: 0.20, green: 0.42, blue: 0.55, alpha: 1),
        skinColor: UIColor(red: 0.66, green: 0.46, blue: 0.34, alpha: 1),
        hairColor: UIColor(red: 0.10, green: 0.07, blue: 0.06, alpha: 1),
        homePosition: SIMD3<Float>(-1720, 0, -10.5), facingYaw: 0,
        model: .m1, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Tickets here. First pitch soon, grab a seat.",
            "The roof opens when the breeze is right."
        ])

    private static let baseMiaStaff = NPC(
        id: "miaStaff", name: "Sofia", role: "MIA check-in",
        bodyColor: UIColor(red: 0.20, green: 0.42, blue: 0.55, alpha: 1),
        skinColor: UIColor(red: 0.66, green: 0.46, blue: 0.34, alpha: 1),
        hairColor: UIColor(red: 0.10, green: 0.07, blue: 0.06, alpha: 1),
        homePosition: SIMD3<Float>(-3070, 0, -490.5), facingYaw: 0,
        model: .f1, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Check in here. Boarding pass and cafecito, in that order.",
            "Gate closes fast in Miami. Do not wander."
        ])

    private static let baseSchoolStaff = NPC(
        id: "schoolStaff", name: "Ms. Carter", role: "Civic Center School office",
        bodyColor: UIColor(red: 0.20, green: 0.42, blue: 0.55, alpha: 1),
        skinColor: UIColor(red: 0.66, green: 0.46, blue: 0.34, alpha: 1),
        hairColor: UIColor(red: 0.10, green: 0.07, blue: 0.06, alpha: 1),
        homePosition: SIMD3<Float>(-1250, 0, 93.5), facingYaw: 0,
        model: .f2, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Enrolment and lunch trays at this desk.",
            "Classes start on time here."
        ])

    private static let baseUniversityStaff = NPC(
        id: "universityStaff", name: "Professor Leon", role: "Allapattah University registrar",
        bodyColor: UIColor(red: 0.20, green: 0.42, blue: 0.55, alpha: 1),
        skinColor: UIColor(red: 0.66, green: 0.46, blue: 0.34, alpha: 1),
        hairColor: UIColor(red: 0.10, green: 0.07, blue: 0.06, alpha: 1),
        homePosition: SIMD3<Float>(-1680, 0, -1488.5), facingYaw: 0,
        model: .m2, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Course enrolment is open. Pick something hard.",
            "The library coffee carries finals week."
        ])

    private static let baseVizcayaStaff = NPC(
        id: "vizcayaStaff", name: "Elena", role: "Vizcaya Museum tickets",
        bodyColor: UIColor(red: 0.20, green: 0.42, blue: 0.55, alpha: 1),
        skinColor: UIColor(red: 0.66, green: 0.46, blue: 0.34, alpha: 1),
        hairColor: UIColor(red: 0.10, green: 0.07, blue: 0.06, alpha: 1),
        homePosition: SIMD3<Float>(-120, 0, 1455.5), facingYaw: 0,
        model: .f1, dancesOnFloor: false, carriesSign: false,
        replies: [
            "House and gardens, one ticket. The stone barge is worth it.",
            "Go slow in the gardens. Everyone rushes."
        ])

    private static let baseMuseumStaff = NPC(
        id: "museumStaff", name: "Noah", role: "Design District Museum desk",
        bodyColor: UIColor(red: 0.20, green: 0.42, blue: 0.55, alpha: 1),
        skinColor: UIColor(red: 0.66, green: 0.46, blue: 0.34, alpha: 1),
        hairColor: UIColor(red: 0.10, green: 0.07, blue: 0.06, alpha: 1),
        homePosition: SIMD3<Float>(-215, 0, -1598.5), facingYaw: 0,
        model: .m1, dancesOnFloor: false, carriesSign: false,
        replies: [
            "All galleries open. Start upstairs.",
            "The new exhibition print is nearly gone."
        ])

    private static let baseLibraryStaff = NPC(
        id: "libraryStaff", name: "Manouchka", role: "Little Haiti Library desk",
        bodyColor: UIColor(red: 0.20, green: 0.42, blue: 0.55, alpha: 1),
        skinColor: UIColor(red: 0.66, green: 0.46, blue: 0.34, alpha: 1),
        hairColor: UIColor(red: 0.10, green: 0.07, blue: 0.06, alpha: 1),
        homePosition: SIMD3<Float>(-700, 0, -2130.5), facingYaw: 0,
        model: .f2, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Library cards and books, right here.",
            "Try the Creole cookbook. Trust me."
        ])

    private static let baseCocoWalkStaff = NPC(
        id: "cocoWalkStaff", name: "Valentina", role: "CocoWalk concierge",
        bodyColor: UIColor(red: 0.20, green: 0.42, blue: 0.55, alpha: 1),
        skinColor: UIColor(red: 0.66, green: 0.46, blue: 0.34, alpha: 1),
        hairColor: UIColor(red: 0.10, green: 0.07, blue: 0.06, alpha: 1),
        homePosition: SIMD3<Float>(-625, 0, 1649.5), facingYaw: 0,
        model: .f1, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Shops, smoothies, cinema. CocoWalk has the afternoon sorted.",
            "Main Highway at golden hour is the move."
        ])

    private static let baseLighthouseStaff = NPC(
        id: "lighthouseStaff", name: "Ranger Tom", role: "Cape Florida Lighthouse ranger",
        bodyColor: UIColor(red: 0.20, green: 0.42, blue: 0.55, alpha: 1),
        skinColor: UIColor(red: 0.66, green: 0.46, blue: 0.34, alpha: 1),
        hairColor: UIColor(red: 0.10, green: 0.07, blue: 0.06, alpha: 1),
        homePosition: SIMD3<Float>(1600, 0, 3275.5), facingYaw: 0,
        model: .m2, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Climb tickets here. 109 steps to the best bay view.",
            "Wind picks up at the top. Hold the rail."
        ])

    private static let baseVersaillesCashier = NPC(
        id: "versaillesCashier", name: "Yamila", role: "Versailles cashier",
        bodyColor: UIColor(red: 0.20, green: 0.42, blue: 0.55, alpha: 1),
        skinColor: UIColor(red: 0.66, green: 0.46, blue: 0.34, alpha: 1),
        hairColor: UIColor(red: 0.10, green: 0.07, blue: 0.06, alpha: 1),
        homePosition: SIMD3<Float>(-2350, 0, 420.3), facingYaw: 0,
        model: .f2, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Cubano and cafecito? Order here, sit inside.",
            "The ventana line moves fast, do not worry."
        ])

    private static let baseFlagamiCashier = NPC(
        id: "flagamiCashier", name: "Orlando", role: "Flagami Cafe cashier",
        bodyColor: UIColor(red: 0.20, green: 0.42, blue: 0.55, alpha: 1),
        skinColor: UIColor(red: 0.66, green: 0.46, blue: 0.34, alpha: 1),
        hairColor: UIColor(red: 0.10, green: 0.07, blue: 0.06, alpha: 1),
        homePosition: SIMD3<Float>(-2820, 0, 421.8), facingYaw: 0,
        model: .m1, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Tostada and cafe con leche, coming up.",
            "Guava pastelitos just came out."
        ])

    private static let baseNoNameCashier = NPC(
        id: "noNameCashier", name: "Captain Rosa", role: "No Name Harbor counter",
        bodyColor: UIColor(red: 0.20, green: 0.42, blue: 0.55, alpha: 1),
        skinColor: UIColor(red: 0.66, green: 0.46, blue: 0.34, alpha: 1),
        hairColor: UIColor(red: 0.10, green: 0.07, blue: 0.06, alpha: 1),
        homePosition: SIMD3<Float>(1445, 0, 3112.3), facingYaw: 0,
        model: .f1, dancesOnFloor: false, carriesSign: false,
        replies: [
            "Grilled catch today. Order here, watch the harbor.",
            "Calm water tonight. Good mooring."
        ])

    // Venue cast with pack overrides applied, same
    // names and types the layouts already read.
    static var streetWalkerA: NPC {
        applyingOverride(baseStreetWalkerA)
    }

    static var streetWalkerB: NPC {
        applyingOverride(baseStreetWalkerB)
    }

    static var streetWalkerC: NPC {
        applyingOverride(baseStreetWalkerC)
    }

    static var streetWalkerD: NPC {
        applyingOverride(baseStreetWalkerD)
    }

    static var streetWalkerE: NPC {
        applyingOverride(baseStreetWalkerE)
    }

    static var streetWalkerF: NPC {
        applyingOverride(baseStreetWalkerF)
    }

    static var streetSouthBeach: NPC {
        applyingOverride(baseStreetSouthBeach)
    }

    static var streetWynwood: NPC {
        applyingOverride(baseStreetWynwood)
    }

    static var streetStarIsland: NPC {
        applyingOverride(baseStreetStarIsland)
    }

    static var streetCollins: NPC {
        applyingOverride(baseStreetCollins)
    }

    static var rooftopLoungerA: NPC {
        applyingOverride(baseRooftopLoungerA)
    }

    static var rooftopLoungerB: NPC {
        applyingOverride(baseRooftopLoungerB)
    }

    static var boutiqueShopper: NPC {
        applyingOverride(baseBoutiqueShopper)
    }

    static var boutiqueStaff: NPC {
        applyingOverride(baseBoutiqueStaff)
    }

    static var apartmentResident: NPC {
        applyingOverride(baseApartmentResident)
    }

    static var chapelPartnerA: NPC {
        applyingOverride(baseChapelPartnerA)
    }

    static var chapelPartnerB: NPC {
        applyingOverride(baseChapelPartnerB)
    }

    static var chapelOfficiant: NPC {
        applyingOverride(baseChapelOfficiant)
    }

    static var cafeCashier: NPC {
        applyingOverride(baseCafeCashier)
    }

    static var bistroCashier: NPC {
        applyingOverride(baseBistroCashier)
    }

    static var burgerCashier: NPC {
        applyingOverride(baseBurgerCashier)
    }
    static var marlinsStaff: NPC {
        applyingOverride(baseMarlinsStaff)
    }
    static var miaStaff: NPC {
        applyingOverride(baseMiaStaff)
    }
    static var schoolStaff: NPC {
        applyingOverride(baseSchoolStaff)
    }
    static var universityStaff: NPC {
        applyingOverride(baseUniversityStaff)
    }
    static var vizcayaStaff: NPC {
        applyingOverride(baseVizcayaStaff)
    }
    static var museumStaff: NPC {
        applyingOverride(baseMuseumStaff)
    }
    static var libraryStaff: NPC {
        applyingOverride(baseLibraryStaff)
    }
    static var cocoWalkStaff: NPC {
        applyingOverride(baseCocoWalkStaff)
    }
    static var lighthouseStaff: NPC {
        applyingOverride(baseLighthouseStaff)
    }
    static var versaillesCashier: NPC {
        applyingOverride(baseVersaillesCashier)
    }
    static var flagamiCashier: NPC {
        applyingOverride(baseFlagamiCashier)
    }
    static var noNameCashier: NPC {
        applyingOverride(baseNoNameCashier)
    }

    /// Every venue NPC, for relationship score loading.
    static var venueAll: [NPC] {
        [
            streetWalkerA, streetWalkerB, streetWalkerC,
            streetWalkerD, streetWalkerE, streetWalkerF,
            streetSouthBeach, streetWynwood,
            streetStarIsland, streetCollins,
            rooftopLoungerA, rooftopLoungerB,
            boutiqueShopper, boutiqueStaff,
            apartmentResident,
            chapelPartnerA, chapelPartnerB, chapelOfficiant,
            cafeCashier, bistroCashier, burgerCashier,
            marlinsStaff, miaStaff, schoolStaff, universityStaff, vizcayaStaff, museumStaff, libraryStaff, cocoWalkStaff, lighthouseStaff, versaillesCashier, flagamiCashier, noNameCashier
        ]
    }
}

struct ChatMessage: Identifiable {
    let id = UUID()
    let fromPlayer: Bool
    let text: String
}

/// Relationship scores, persisted locally in UserDefaults.
/// Local only. A real backend replaces this later.
enum RelationshipStore {
    private static func key(for npcID: String) -> String {
        "relationship.\(npcID)"
    }

    static func loadAll() -> [String: Int] {
        var scores: [String: Int] = [:]
        for npc in NPCData.all + NPCData.venueAll {
            scores[npc.id] = UserDefaults.standard.integer(forKey: key(for: npc.id))
        }
        return scores
    }

    static func save(score: Int, for npcID: String) {
        UserDefaults.standard.set(score, forKey: key(for: npcID))
    }
}
