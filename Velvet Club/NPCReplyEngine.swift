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
    /// Keyword pools read chat.keywords.<intent> lists.
    /// Order matters and stays bundled: unsafe first,
    /// then proposal down to greeting.
    @MainActor
    static func intent(for line: String) -> ChatIntent {
        let text = line.lowercased()
        func keywords(_ intent: String,
                      _ bundled: [String]) -> [String] {
            VelvetPackStore.list(
                "chat.keywords.\(intent)", bundled)
        }
        if keywords("unsafe", [
            "send pics", "nudes", "explicit", "underage",
            "minor", "kill yourself", "hate you",
            "stupid bitch"
        ]).contains(where: { text.contains($0) }) {
            return .unsafe
        }
        if containsAny(text, keywords("proposal", [
            "marry me", "propose", "be my wife",
            "be my husband", "ring"])) {
            return .proposal
        }
        if containsAny(text, keywords("date", [
            "date", "dinner", "rooftop", "coffee",
            "go out", "meet me", "number"])) {
            return .date
        }
        if containsAny(text, keywords("gift", [
            "gift", "bought you", "for you",
            "flowers", "drink for you"])) {
            return .gift
        }
        if containsAny(text, keywords("dance", [
            "dance", "floor", "move"])) {
            return .dance
        }
        if containsAny(text, keywords("music", [
            "music", "song", "dj", "track",
            "beat", "afrobeats", "set"])) {
            return .music
        }
        if containsAny(text, keywords("compliment", [
            "beautiful", "gorgeous", "outfit",
            "look great", "handsome", "cute",
            "amazing", "love your"])) {
            return .compliment
        }
        if containsAny(text, keywords("personal", [
            "your life", "about you", "work",
            "dream", "family", "where are you from",
            "how are you", "your story"])) {
            return .personal
        }
        if containsAny(text, keywords("goodbye", [
            "bye", "goodnight", "see you",
            "leaving", "home"])) {
            return .goodbye
        }
        if containsAny(text, keywords("greeting", [
            "hey", "hi", "hello", "new here",
            "yo", "evening"])) {
            return .greeting
        }
        return .unknown
    }

    /// Bond points for one outcome: chat.points.<key>
    /// over the bundled value, scaled by the NPC pack
    /// friendshipGain (npc.<id>.friendshipGain, default 1).
    @MainActor
    private static func points(_ key: String, _ bundled: Int,
                               npcID: String) -> Int {
        let base = VelvetPackStore.number(
            "chat.points.\(key)", Double(bundled))
        let gain = max(0, VelvetPackStore.number(
            "npc.\(npcID).friendshipGain",
            VelvetPackStore.config.npcOverrides[npcID]?
                .friendshipGain ?? 1))
        return Int((base * gain).rounded())
    }

    @MainActor
    private static func fixedLine(_ key: String,
                             _ bundled: String) -> String {
        VelvetPackStore.text("chat.reply.\(key)", bundled)
    }

    private static func containsAny(_ text: String,
                                    _ needles: [String]) -> Bool {
        needles.contains { text.contains($0) }
    }

    /// Main entry. Memory is updated by the caller with the
    /// outcome so this stays a pure function, easy to test.
    @MainActor
    static func reply(to line: String,
                      personality: NPCPersonality,
                      state: RelationshipState,
                      memory: NPCMemory) -> ReplyOutcome {
        let intent = intent(for: line)
        let stage = state.stage

        switch intent {
        case .unsafe:
            return ReplyOutcome(
                reply: fixedLine("unsafe",
                            "No. We keep it respectful here, or we do not talk."),
                intent: intent,
                points: points("unsafe", -4,
                               npcID: personality.npcID),
                factToRemember: nil, milestone: nil)

        case .proposal:
            if stage == .engaged || stage == .married {
                return ReplyOutcome(
                    reply: fixedLine("proposalEngaged",
                                "You already asked, and I already said yes. Chapel next."),
                    intent: intent,
                    points: points("proposalEngaged", 2,
                                   npcID: personality.npcID),
                    factToRemember: nil, milestone: nil)
            }
            if RelationshipEngine.canPropose(state) {
                return ReplyOutcome(
                    reply: fixedLine("proposalReady",
                                "Ask me with a ring, properly, and watch what happens."),
                    intent: intent,
                    points: points("proposalReady", 3,
                                   npcID: personality.npcID),
                    factToRemember: "Talked about proposing",
                    milestone: nil)
            }
            return ReplyOutcome(
                reply: pick(personality.deflectLines, intent, memory),
                intent: intent,
                points: points("proposalDeflect", 0,
                               npcID: personality.npcID),
                factToRemember: nil, milestone: nil)

        case .date:
            if stage == .stranger {
                return ReplyOutcome(
                    reply: pick(personality.deflectLines, intent, memory),
                    intent: intent,
                    points: points("dateStranger", 1,
                                   npcID: personality.npcID),
                    factToRemember: nil, milestone: nil)
            }
            return ReplyOutcome(
                reply: pick(personality.dateLines, intent, memory),
                intent: intent,
                points: points("date", 4,
                               npcID: personality.npcID),
                factToRemember: "Asked \(personality.npcID) on a date",
                milestone: stage == .friend ? "First date asked" : nil)

        case .gift:
            return ReplyOutcome(
                reply: fixedLine("gift",
                            "For me? Okay, you are learning how this place works. Thank you."),
                intent: intent,
                points: points("gift", 3,
                               npcID: personality.npcID),
                factToRemember: "Brought a gift",
                milestone: nil)

        case .dance:
            return ReplyOutcome(
                reply: fixedLine("dance",
                            "Now you are speaking my language. Floor. Go."),
                intent: intent,
                points: points("dance", 3,
                               npcID: personality.npcID),
                factToRemember: "Loves dancing together",
                milestone: nil)

        case .music:
            return ReplyOutcome(
                reply: pick(personality.musicLines, intent, memory),
                intent: intent,
                points: points("music", 2,
                               npcID: personality.npcID),
                factToRemember: factFrom(line, topic: "music"),
                milestone: nil)

        case .compliment:
            return ReplyOutcome(
                reply: pick(personality.complimentLines, intent, memory),
                intent: intent,
                points: points("compliment", 2,
                               npcID: personality.npcID),
                factToRemember: nil, milestone: nil)

        case .personal:
            let base = pick(personality.personalLines, intent, memory)
            let reply = memory.facts.isEmpty
                ? base
                : base + fixedLine("personalMemorySuffix",
                              " You remembered last time. That matters.")
            return ReplyOutcome(
                reply: reply, intent: intent,
                points: points("personal", 3,
                               npcID: personality.npcID),
                factToRemember: nil, milestone: nil)

        case .greeting:
            var reply = pick(personality.greetings, intent, memory)
            if state.visits > 1, let fact = memory.facts.last {
                reply += line(
                    "greetingMemorySuffix",
                    " Still thinking about it: {fact}.")
                    .replacingOccurrences(
                        of: "{fact}", with: fact.lowercased())
            }
            return ReplyOutcome(
                reply: reply, intent: intent,
                points: points("greeting", 2,
                               npcID: personality.npcID),
                factToRemember: nil, milestone: nil)

        case .goodbye:
            return ReplyOutcome(
                reply: fixedLine("goodbye",
                            "Go safe. Same time next week, I will be here."),
                intent: intent,
                points: points("goodbye", 1,
                               npcID: personality.npcID),
                factToRemember: nil, milestone: nil)

        case .unknown:
            let pool = personality.greetings + personality.musicLines
            return ReplyOutcome(
                reply: pick(pool, intent, memory),
                intent: intent,
                points: points("unknown", 1,
                               npcID: personality.npcID),
                factToRemember: factFrom(line, topic: "chat"),
                milestone: nil)
        }
    }

    /// Rotate through a pool without repeating back to back.
    @MainActor
    private static func pick(_ pool: [String],
                             _ intent: ChatIntent,
                             _ memory: NPCMemory) -> String {
        guard !pool.isEmpty else {
            return fixedLine("fallback", "Tell me more.")
        }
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
    @MainActor
    static func suggestedLines(stage: RelationshipStage,
                               personality: NPCPersonality) -> [String] {
        let bundled: [String]
        switch stage {
        case .stranger:
            bundled = ["Hey, I am new here.",
                    "What do you think of the music tonight?",
                    "Your outfit is great."]
        case .friend:
            bundled = ["Dance with me?",
                    "Tell me about your week.",
                    "Rooftop later for a proper chat?"]
        case .dating:
            bundled = ["Dinner this week, you and me?",
                    "I brought you something.",
                    "You are my favourite part of this place."]
        case .engaged:
            bundled = ["Chapel date soon?",
                    "I still cannot believe you said yes.",
                    "Dance with your fiance?"]
        case .married:
            bundled = ["Home after this, love?",
                    "Best decision I ever made, you.",
                    "Dance with me, spouse."]
        }
        return VelvetPackStore.list(
            "chat.suggestedLines.\(stage.rawValue.lowercased())",
            bundled)
    }
}
