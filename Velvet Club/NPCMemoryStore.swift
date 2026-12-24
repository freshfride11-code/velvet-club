//
//  NPCMemoryStore.swift
//  Velvet Club
//
//  Phase 4: what each NPC remembers about the player.
//  Local JSON persistence for the prototype. The same shape maps
//  to the server npc_memories table later, so memory survives
//  the move to backend without a redesign.
//

import Foundation

struct NPCMemory: Codable {
    var npcID: String
    /// Short facts, newest last, capped. Example: likes afrobeats.
    var facts: [String] = []
    /// Rolling summary written by the reply engine now, by the
    /// server summariser later.
    var summary: String = ""
    var lastTopics: [String] = []
    var milestones: [String] = []
    var mood: String = "good"
    var chatHistory: [StoredChatMessage] = []
    var replyIndexByIntent: [String: Int] = [:]

    static let maxFacts = 24
    static let maxHistory = 60

    mutating func remember(_ fact: String) {
        let clean = fact.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !facts.contains(clean) else { return }
        facts.append(clean)
        if facts.count > Self.maxFacts {
            facts.removeFirst(facts.count - Self.maxFacts)
        }
    }

    mutating func noteTopic(_ topic: String) {
        lastTopics.removeAll { $0 == topic }
        lastTopics.append(topic)
        if lastTopics.count > 6 {
            lastTopics.removeFirst(lastTopics.count - 6)
        }
    }

    mutating func addMilestone(_ milestone: String) {
        guard !milestones.contains(milestone) else { return }
        milestones.append(milestone)
    }

    mutating func appendChat(fromPlayer: Bool, text: String) {
        chatHistory.append(StoredChatMessage(
            fromPlayer: fromPlayer, text: text,
            at: ISO8601DateFormatter().string(from: Date())))
        if chatHistory.count > Self.maxHistory {
            chatHistory.removeFirst(chatHistory.count - Self.maxHistory)
        }
    }

    /// One line the UI can show so the player feels remembered.
    var memoryHint: String? {
        if let fact = facts.last {
            return "Remembers: \(fact)"
        }
        if let milestone = milestones.last {
            return milestone
        }
        return nil
    }
}

struct StoredChatMessage: Codable {
    var fromPlayer: Bool
    var text: String
    var at: String
}

enum NPCMemoryStore {
    private static let key = "npcMemories.v1"

    static func loadAll() -> [String: NPCMemory] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode(
                [String: NPCMemory].self, from: data) else {
            return [:]
        }
        return decoded
    }

    static func saveAll(_ memories: [String: NPCMemory]) {
        if let data = try? JSONEncoder().encode(memories) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

/// Safety state kept on device for the prototype: blocked NPCs,
/// reports waiting to sync, age gate answer. Server owns the
/// real records later. Nothing here leaves the phone yet.
enum SafetyStore {
    private static let blockedKey = "safety.blockedNPCs"
    private static let reportsKey = "safety.pendingReports"
    private static let ageKey = "safety.ageVerified18"

    static var blockedNPCs: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: blockedKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: blockedKey) }
    }

    static func block(_ npcID: String) {
        var blocked = blockedNPCs
        blocked.insert(npcID)
        blockedNPCs = blocked
    }

    static func unblock(_ npcID: String) {
        var blocked = blockedNPCs
        blocked.remove(npcID)
        blockedNPCs = blocked
    }

    static func fileReport(npcID: String, reason: String) {
        var reports = UserDefaults.standard.stringArray(forKey: reportsKey) ?? []
        let stamp = ISO8601DateFormatter().string(from: Date())
        reports.append("\(stamp)|\(npcID)|\(reason)")
        UserDefaults.standard.set(reports, forKey: reportsKey)
    }

    /// Dating features need an 18 plus account. The prototype
    /// asks once and stores the answer. Live version verifies
    /// date of birth server side at account creation.
    static var ageVerified18: Bool {
        get { UserDefaults.standard.bool(forKey: ageKey) }
        set { UserDefaults.standard.set(newValue, forKey: ageKey) }
    }
}
