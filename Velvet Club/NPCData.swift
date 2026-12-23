//
//  NPCData.swift
//  Velvet Club
//
//  The six club regulars. Chat replies here are local placeholder lines
//  only. There is no backend, no network call and no AI model yet.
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
}

/// Rocketbox NPC models. Raw values are the asset file stems:
/// npc-f1-idle.usdz, npc-f1-dance.usdz and so on. Lena reuses
/// f1 and Marcus reuses m1 at a different scale.
enum NPCModel: String, CaseIterable {
    case f1, f2, m1, m2
}

enum NPCData {
    static let all: [NPC] = [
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
            homePosition: SIMD3<Float>(-15.8, 0, -3.4), facingYaw: -1.2, model: .f2, dancesOnFloor: false, carriesSign: true,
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
            homePosition: SIMD3<Float>(-15.8, 0, 2.8), facingYaw: -1.4, model: .m2, dancesOnFloor: false, carriesSign: false,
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
            homePosition: SIMD3<Float>(13.8, 0, -3), facingYaw: 1.1, model: .f1, dancesOnFloor: false, carriesSign: true,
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
            homePosition: SIMD3<Float>(5.4, 0, -8.6), facingYaw: 2.8, model: .m1, dancesOnFloor: false, carriesSign: false,
            replies: [
                "Stand here long enough and you feel the bass in your ribs. Best spot in the room.",
                "I am learning to DJ. Watching a real set up close is the whole education.",
                "You feel that build? Here it comes.",
                "Next week I am bringing my own demo. You should hear it first."
            ])
    ]

    static func stageLabel(forScore score: Int) -> String {
        score >= 30 ? "Friend" : "Stranger"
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
        for npc in NPCData.all {
            scores[npc.id] = UserDefaults.standard.integer(forKey: key(for: npc.id))
        }
        return scores
    }

    static func save(score: Int, for npcID: String) {
        UserDefaults.standard.set(score, forKey: key(for: npcID))
    }
}
