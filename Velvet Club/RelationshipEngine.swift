//
//  RelationshipEngine.swift
//  Velvet Club
//
//  Phase 4: relationship stages and progression rules.
//  Stranger, Friend, Dating, Engaged, Married. Score alone never
//  unlocks a stage. Gates also need visits, conversations and
//  shared moments, so nobody grinds to marriage in one night.
//  The server enforces the same rules later. Client rules here
//  are for the local prototype and honest UI.
//
//  Deliberately nonisolated: every pack read goes
//  through VelvetPackStore's lock-guarded nonisolated
//  accessors, and NPCReplyEngine calls canPropose from
//  a nonisolated context. Do not re-add @MainActor here.
//

import Foundation

enum RelationshipStage: String, Codable, CaseIterable {
    case stranger = "Stranger"
    case friend = "Friend"
    case dating = "Dating"
    case engaged = "Engaged"
    case married = "Married"

    var next: RelationshipStage? {
        switch self {
        case .stranger: return .friend
        case .friend: return .dating
        case .dating: return .engaged
        case .engaged: return .married
        case .married: return nil
        }
    }
}

/// Everything tracked about one player and NPC pair.
/// Codable so local save and later server sync share one shape.
struct RelationshipState: Codable {
    var npcID: String
    var score: Int = 0
    var stage: RelationshipStage = .stranger
    var conversations: Int = 0
    var visits: Int = 0
    var lastVisitDay: String = ""
    var dancesTogether: Int = 0
    var datesCompleted: Int = 0
    var giftsGiven: Int = 0
    var proposalsMade: Int = 0
    var pointsToday: Int = 0
    var pointsDay: String = ""
    var blocked: Bool = false
    var marriedAt: String? = nil

    /// Anti grind cap. One night can only move things so far.
    static var dailyPointCap: Int {
        max(0, Int(VelvetPackStore.number(
            "relationship.dailyPointCap", 12)))
    }

    mutating func addPoints(_ points: Int, today: String) -> Int {
        if pointsDay != today {
            pointsDay = today
            pointsToday = 0
        }
        let allowed = max(0, min(points, Self.dailyPointCap - pointsToday))
        pointsToday += allowed
        let maxScore = max(1, Int(VelvetPackStore.number(
            "relationship.maxScore", 100)))
        score = min(maxScore, max(0, score + allowed))
        return allowed
    }

    mutating func registerVisit(today: String) {
        if lastVisitDay != today {
            lastVisitDay = today
            visits += 1
        }
    }
}

enum RelationshipEngine {
    /// Stage gates. Score, conversations, visits and moments.
    struct Gate {
        let score: Int
        let conversations: Int
        let visits: Int
        let dates: Int
    }

    /// Score thresholds read relationship.<stage>Threshold
    /// (relationship.datingThreshold for Dating); the
    /// other counts read relationship.<stage>.conversations
    /// and so on. Defaults are the bundled gates.
    static func gate(to stage: RelationshipStage) -> Gate? {
        let bundled: Gate
        switch stage {
        case .stranger: return nil
        case .friend:
            bundled = Gate(score: 30, conversations: 4,
                           visits: 2, dates: 0)
        case .dating:
            bundled = Gate(score: 55, conversations: 10,
                           visits: 4, dates: 1)
        case .engaged:
            bundled = Gate(score: 80, conversations: 20,
                           visits: 8, dates: 3)
        case .married:
            bundled = Gate(score: 90, conversations: 25,
                           visits: 10, dates: 4)
        }
        let name = stage.rawValue.lowercased()
        func count(_ key: String, _ fallback: Int) -> Int {
            max(0, Int(VelvetPackStore.number(
                "relationship.\(name).\(key)",
                Double(fallback))))
        }
        return Gate(
            score: max(0, Int(VelvetPackStore.number(
                "relationship.\(name)Threshold",
                Double(bundled.score)))),
            conversations: count("conversations",
                                 bundled.conversations),
            visits: count("visits", bundled.visits),
            dates: count("dates", bundled.dates))
    }

    /// Highest stage the state qualifies for, ignoring proposal
    /// and wedding events. Engaged and Married also need those
    /// events, checked in canPropose and canMarry.
    static func qualifiedStage(for state: RelationshipState) -> RelationshipStage {
        var result: RelationshipStage = .stranger
        for stage in RelationshipStage.allCases {
            guard let gate = gate(to: stage) else { continue }
            if state.score >= gate.score,
               state.conversations >= gate.conversations,
               state.visits >= gate.visits,
               state.datesCompleted >= gate.dates {
                result = stage
            }
        }
        return result
    }

    /// Automatic promotion only up to Dating. Engaged needs an
    /// accepted proposal. Married needs the chapel wedding.
    static func autoPromote(_ state: inout RelationshipState) -> RelationshipStage? {
        let qualified = qualifiedStage(for: state)
        let order = RelationshipStage.allCases
        guard let currentIndex = order.firstIndex(of: state.stage),
              let qualifiedIndex = order.firstIndex(of: qualified),
              qualifiedIndex > currentIndex else { return nil }
        let autoCap = min(max(Int(VelvetPackStore.number(
            "relationship.autoPromoteMaxStageIndex", 2)), 0),
            order.count - 1)
        let target = order[min(qualifiedIndex, autoCap)]
        guard target != state.stage else { return nil }
        state.stage = target
        return target
    }

    static func canPropose(_ state: RelationshipState) -> Bool {
        guard let gate = gate(to: .engaged) else { return false }
        return state.stage == .dating
            && state.score >= gate.score
            && state.datesCompleted >= gate.dates
            && state.visits >= gate.visits
            && !state.blocked
    }

    /// Proposal acceptance is earned, never random cruelty.
    /// Full gates plus a ring means yes. Near miss gets a kind
    /// not yet with the reason named in UI.
    static func proposalAccepted(_ state: RelationshipState,
                                 hasRing: Bool) -> Bool {
        canPropose(state) && hasRing
    }

    static func proposalBlocker(_ state: RelationshipState,
                                hasRing: Bool) -> String? {
        let gate = gate(to: .engaged)
        if state.stage != .dating {
            return VelvetPackStore.text(
                "relationship.proposalBlocker.notDating",
                "You need to be dating first.")
        }
        if !hasRing {
            return VelvetPackStore.text(
                "relationship.proposalBlocker.noRing",
                "You need a ring from the Drip District boutique.")
        }
        if let gate, state.score < gate.score {
            return "Build the bond more. Score \(state.score) of \(gate.score)."
        }
        if let gate, state.datesCompleted < gate.dates {
            return VelvetPackStore.text(
                "relationship.proposalBlocker.dates",
                "Go on more dates together first.")
        }
        if let gate, state.visits < gate.visits {
            return VelvetPackStore.text(
                "relationship.proposalBlocker.visits",
                "Show up more nights. Consistency matters.")
        }
        return nil
    }

    static func canMarry(_ state: RelationshipState) -> Bool {
        let threshold = gate(to: .married)?.score ?? 90
        return state.stage == .engaged
            && state.score >= threshold && !state.blocked
    }

    /// Progress 0 to 1 toward the next stage gate, for UI meter.
    static func progressToNext(_ state: RelationshipState) -> Double {
        guard let next = state.stage.next,
              let gate = gate(to: next) else { return 1 }
        let parts = [
            gate.score == 0 ? 1
                : Double(state.score) / Double(gate.score),
            gate.conversations == 0 ? 1
                : Double(state.conversations)
                    / Double(gate.conversations),
            gate.visits == 0 ? 1
                : Double(state.visits) / Double(gate.visits),
            gate.dates == 0 ? 1 : Double(state.datesCompleted) / Double(gate.dates)
        ]
        return min(1, parts.reduce(0, +) / Double(parts.count))
    }

    static func nextGateText(_ state: RelationshipState) -> String {
        guard let next = state.stage.next,
              let gate = gate(to: next) else {
            return VelvetPackStore.text(
                "relationship.nextGate.married",
                "Married. The chapel did its work.")
        }
        var needs: [String] = []
        if state.score < gate.score { needs.append("score \(gate.score)") }
        if state.conversations < gate.conversations {
            needs.append("\(gate.conversations) conversations")
        }
        if state.visits < gate.visits { needs.append("\(gate.visits) visits") }
        if state.datesCompleted < gate.dates {
            needs.append("\(gate.dates) dates")
        }
        if needs.isEmpty {
            switch next {
            case .engaged:
                return VelvetPackStore.text(
                    "relationship.nextGate.readyEngaged",
                    "Ready. Propose with a ring.")
            case .married:
                return VelvetPackStore.text(
                    "relationship.nextGate.readyMarried",
                    "Ready. Book the chapel wedding.")
            default: return "Ready for \(next.rawValue)."
            }
        }
        return "To \(next.rawValue): " + needs.joined(separator: ", ")
    }

    static func todayString() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = TimeZone.current
        return formatter.string(from: Date())
    }
}

/// Local persistence for relationship states. JSON in UserDefaults
/// for the prototype. Server sync replaces this in Phase 4 live.
enum RelationshipStateStore {
    private static let key = "relationshipStates.v1"

    static func loadAll() -> [String: RelationshipState] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode(
                [String: RelationshipState].self, from: data) else {
            return [:]
        }
        return decoded
    }

    static func saveAll(_ states: [String: RelationshipState]) {
        if let data = try? JSONEncoder().encode(states) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    static func state(for npcID: String,
                      in states: [String: RelationshipState]) -> RelationshipState {
        if let existing = states[npcID] { return existing }
        var fresh = RelationshipState(npcID: npcID)
        fresh.score = UserDefaults.standard.integer(
            forKey: "relationship.\(npcID)")
        return fresh
    }
}
