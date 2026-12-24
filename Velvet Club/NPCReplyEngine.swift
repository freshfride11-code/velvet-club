//
//  NPCReplyEngine.swift
//  Velvet Club
//
//  Phase 4: local reply engine. Intent detection, varied
//  personality replies, memory use, safety deflection and
//  relationship scoring. This is the offline fallback forever:
//  when the backend model is down, slow or capped, the game
//  still talks. No network, no API keys in the client.
//

import Foundation

enum ChatIntent: String {
    case greeting, music, compliment, personal, date, proposal
    case gift, dance, goodbye, unsafe, unknown
}

struct ReplyOutcome {
    let reply: String
    let intent: ChatIntent
    let points: Int
    let factToRemember: String?
    let milestone: String?
}

enum NPCReplyEngine {
    private static let unsafeWords = [
        "send pics", "nudes", "explicit", "underage", "minor",
        "kill yourself", "hate you", "stupid bitch"
    ]

    static func intent(for line: String) -> ChatIntent {
        let text = line.lowercased()
        if unsafeWords.contains(where: { text.contains($0) }) {
            return .unsafe
        }
        if containsAny(text, ["marry me", "propose", "be my wife",
                              "be my husband", "ring"]) {
            return .proposal
        }
        if containsAny(text, ["date", "dinner", "rooftop", "coffee",
                              "go out", "meet me", "number"]) {
            return .date
        }
        if containsAny(text, ["gift", "bought you", "for you",
                              "flowers", "drink for you"]) {
            return .gift
        }
        if containsAny(text, ["dance", "floor", "move"]) {
            return .dance
        }
        if containsAny(text, ["music", "song", "dj", "track",
                              "beat", "afrobeats", "set"]) {
            return .music
        }
        if containsAny(text, ["beautiful", "gorgeous", "outfit",
                              "look great", "handsome", "cute",
                              "amazing", "love your"]) {
            return .compliment
        }
        if containsAny(text, ["your life", "about you", "work",
                              "dream", "family", "where are you from",
                              "how are you", "your story"]) {
            return .personal
        }
        if containsAny(text, ["bye", "goodnight", "see you",
                              "leaving", "home"]) {
            return .goodbye
        }
        if containsAny(text, ["hey", "hi", "hello", "new here",
                              "yo", "evening"]) {
            return .greeting
        }
        return .unknown
    }

    private static func containsAny(_ text: String,
                                    _ needles: [String]) -> Bool {
        needles.contains { text.contains($0) }
    }

    /// Main entry. Memory is updated by the caller with the
    /// outcome so this stays a pure function, easy to test.
    static func reply(to line: String,
                      personality: NPCPersonality,
                      state: RelationshipState,
                      memory: NPCMemory) -> ReplyOutcome {
        let intent = intent(for: line)
        let stage = state.stage

        switch intent {
        case .unsafe:
            return ReplyOutcome(
                reply: "No. We keep it respectful here, or we do not talk.",
                intent: intent, points: -4,
                factToRemember: nil, milestone: nil)

        case .proposal:
            if stage == .engaged || stage == .married {
                return ReplyOutcome(
                    reply: "You already asked, and I already said yes. Chapel next.",
                    intent: intent, points: 2,
                    factToRemember: nil, milestone: nil)
            }
            if RelationshipEngine.canPropose(state) {
                return ReplyOutcome(
                    reply: "Ask me with a ring, properly, and watch what happens.",
                    intent: intent, points: 3,
                    factToRemember: "Talked about proposing",
                    milestone: nil)
            }
            return ReplyOutcome(
                reply: pick(personality.deflectLines, intent, memory),
                intent: intent, points: 0,
                factToRemember: nil, milestone: nil)

        case .date:
            if stage == .stranger {
                return ReplyOutcome(
                    reply: pick(personality.deflectLines, intent, memory),
                    intent: intent, points: 1,
                    factToRemember: nil, milestone: nil)
            }
            return ReplyOutcome(
                reply: pick(personality.dateLines, intent, memory),
                intent: intent, points: 4,
                factToRemember: "Asked \(personality.npcID) on a date",
                milestone: stage == .friend ? "First date asked" : nil)

        case .gift:
            return ReplyOutcome(
                reply: "For me? Okay, you are learning how this place works. Thank you.",
                intent: intent, points: 3,
                factToRemember: "Brought a gift",
                milestone: nil)

        case .dance:
            return ReplyOutcome(
                reply: "Now you are speaking my language. Floor. Go.",
                intent: intent, points: 3,
                factToRemember: "Loves dancing together",
                milestone: nil)

        case .music:
            return ReplyOutcome(
                reply: pick(personality.musicLines, intent, memory),
                intent: intent, points: 2,
                factToRemember: factFrom(line, topic: "music"),
                milestone: nil)

        case .compliment:
            return ReplyOutcome(
                reply: pick(personality.complimentLines, intent, memory),
                intent: intent, points: 2,
                factToRemember: nil, milestone: nil)

        case .personal:
            let base = pick(personality.personalLines, intent, memory)
            let reply = memory.facts.isEmpty
                ? base
                : base + " You remembered last time. That matters."
            return ReplyOutcome(
                reply: reply, intent: intent, points: 3,
                factToRemember: nil, milestone: nil)

        case .greeting:
            var reply = pick(personality.greetings, intent, memory)
            if state.visits > 1, let fact = memory.facts.last {
                reply += " Still thinking about it: \(fact.lowercased())."
            }
            return ReplyOutcome(
                reply: reply, intent: intent, points: 2,
                factToRemember: nil, milestone: nil)

        case .goodbye:
            return ReplyOutcome(
                reply: "Go safe. Same time next week, I will be here.",
                intent: intent, points: 1,
                factToRemember: nil, milestone: nil)

        case .unknown:
            let pool = personality.greetings + personality.musicLines
            return ReplyOutcome(
                reply: pick(pool, intent, memory),
                intent: intent, points: 1,
                factToRemember: factFrom(line, topic: "chat"),
                milestone: nil)
        }
    }

    /// Rotate through a pool without repeating back to back.
    private static func pick(_ pool: [String],
                             _ intent: ChatIntent,
                             _ memory: NPCMemory) -> String {
        guard !pool.isEmpty else { return "Tell me more." }
        let index = memory.replyIndexByIntent[intent.rawValue] ?? 0
        return pool[index % pool.count]
    }

    /// Simple fact extraction for memory. The server model does
    /// this properly later. Local version catches clear signals.
    private static func factFrom(_ line: String, topic: String) -> String? {
        let text = line.lowercased()
        if text.contains("afrobeats") { return "Loves afrobeats" }
        if text.contains("my name is") {
            let parts = line.components(separatedBy: " ")
            if let last = parts.last, last.count > 1 {
                return "Name is \(last)"
            }
        }
        if text.contains("i love") || text.contains("i like") {
            return "Shared a favourite in chat"
        }
        if text.contains("birthday") { return "Mentioned a birthday" }
        return nil
    }

    /// Suggested player lines that grow with the relationship.
    static func suggestedLines(stage: RelationshipStage,
                               personality: NPCPersonality) -> [String] {
        switch stage {
        case .stranger:
            return ["Hey, I am new here.",
                    "What do you think of the music tonight?",
                    "Your outfit is great."]
        case .friend:
            return ["Dance with me?",
                    "Tell me about your week.",
                    "Rooftop later for a proper chat?"]
        case .dating:
            return ["Dinner this week, you and me?",
                    "I brought you something.",
                    "You are my favourite part of this place."]
        case .engaged:
            return ["Chapel date soon?",
                    "I still cannot believe you said yes.",
                    "Dance with your fiance?"]
        case .married:
            return ["Home after this, love?",
                    "Best decision I ever made, you.",
                    "Dance with me, spouse."]
        }
    }
}
