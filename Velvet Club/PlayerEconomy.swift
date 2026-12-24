//
//  PlayerEconomy.swift
//  Velvet Club
//
//  Coins, shop catalog, job definitions and on-device
//  persistence for Phase 3. Everything is local
//  UserDefaults JSON. No backend, no real money, no
//  in-app purchase. Coins are earned from club jobs and
//  spent in the boutique.
//
//  Starting balance is 500 coins, granted once when no
//  wallet exists yet. The transaction log keeps the last
//  20 entries. Owned items and job progress persist by
//  item and job id, so catalog edits do not wipe saves.
//

import Foundation

/// One wallet movement. Amount is signed: positive is
/// earned, negative is spent.
struct WalletTransaction: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var date: Date = Date()
    var label: String
    var amount: Int
}

enum ShopItemKind: String {
    case outfit, shoes, ring
}

/// One boutique item. Outfit and shoe items point at a
/// colourway id in AppearanceCatalog. Ring items are
/// inventory for the later proposal flow; equipping a
/// ring only records which ring is carried.
struct ShopItem: Identifiable, Equatable {
    let id: String
    let name: String
    let kind: ShopItemKind
    let price: Int
    let detail: String
    let colourwayID: String?
}

enum ShopCatalog {
    static let items: [ShopItem] = [
        // Outfit colourways. Midnight is owned from the start.
        ShopItem(id: "outfit-midnight", name: "Midnight outfit",
                 kind: .outfit, price: 0,
                 detail: "Starter colourway", colourwayID: "midnight"),
        ShopItem(id: "outfit-scarlet", name: "Scarlet outfit",
                 kind: .outfit, price: 300,
                 detail: "Red colourway", colourwayID: "scarlet"),
        ShopItem(id: "outfit-rose", name: "Rose outfit",
                 kind: .outfit, price: 400,
                 detail: "Pink colourway", colourwayID: "rose"),
        ShopItem(id: "outfit-emerald", name: "Emerald outfit",
                 kind: .outfit, price: 450,
                 detail: "Green colourway", colourwayID: "emerald"),
        ShopItem(id: "outfit-violet", name: "Violet outfit",
                 kind: .outfit, price: 450,
                 detail: "Purple colourway", colourwayID: "violet"),
        ShopItem(id: "outfit-ivory", name: "Ivory outfit",
                 kind: .outfit, price: 550,
                 detail: "Off white colourway", colourwayID: "ivory"),
        ShopItem(id: "outfit-gold", name: "Gold outfit",
                 kind: .outfit, price: 650,
                 detail: "Gold colourway", colourwayID: "gold"),
        // Shoes. Black is owned from the start.
        ShopItem(id: "shoes-black", name: "Black shoes",
                 kind: .shoes, price: 0,
                 detail: "Starter shoes", colourwayID: "black"),
        ShopItem(id: "shoes-white", name: "White shoes",
                 kind: .shoes, price: 180,
                 detail: "White shoes", colourwayID: "white"),
        ShopItem(id: "shoes-red", name: "Red shoes",
                 kind: .shoes, price: 220,
                 detail: "Red shoes", colourwayID: "red"),
        ShopItem(id: "shoes-silver", name: "Silver shoes",
                 kind: .shoes, price: 350,
                 detail: "Silver shoes", colourwayID: "silver"),
        ShopItem(id: "shoes-gold", name: "Gold shoes",
                 kind: .shoes, price: 400,
                 detail: "Gold shoes", colourwayID: "gold"),
        // Rings, carried for a later proposal.
        ShopItem(id: "ring-silver", name: "Silver ring",
                 kind: .ring, price: 800,
                 detail: "For a proposal later", colourwayID: nil),
        ShopItem(id: "ring-gold", name: "Gold ring",
                 kind: .ring, price: 2000,
                 detail: "For a proposal later", colourwayID: nil),
        ShopItem(id: "ring-diamond", name: "Diamond ring",
                 kind: .ring, price: 5000,
                 detail: "For a proposal later", colourwayID: nil)
    ]

    static func item(id: String) -> ShopItem? {
        items.first { $0.id == id }
    }

    static func items(ofKind kind: ShopItemKind) -> [ShopItem] {
        items.filter { $0.kind == kind }
    }

    /// Items every new player owns.
    static let starterOwnedIDs: Set<String> = [
        "outfit-midnight", "shoes-black"
    ]
}

/// The three club jobs. Reward is base plus a bonus scaled
/// by score over max score. Cooldown runs from completion.
enum JobKind: String, CaseIterable, Identifiable {
    case dj
    case bartender
    case bottleService

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dj: return "DJ set"
        case .bartender: return "Bartender shift"
        case .bottleService: return "Bottle service"
        }
    }

    var zoneLabel: String {
        switch self {
        case .dj: return "DJ stage, north"
        case .bartender: return "Bar, west"
        case .bottleService: return "VIP tables, east"
        }
    }

    var summary: String {
        switch self {
        case .dj:
            return "Tap on the beat for 8 beats."
        case .bartender:
            return "Serve 4 orders in the right sequence."
        case .bottleService:
            return "Carry the sign through 5 checkpoints."
        }
    }

    var baseReward: Int {
        switch self {
        case .dj: return 60
        case .bartender: return 50
        case .bottleService: return 160
        }
    }

    var bonusReward: Int {
        switch self {
        case .dj: return 80
        case .bartender: return 100
        case .bottleService: return 80
        }
    }

    var cooldownSeconds: TimeInterval {
        switch self {
        case .dj, .bartender: return 90
        case .bottleService: return 180
        }
    }
}

/// Saved record for one job.
struct JobProgress: Codable, Equatable {
    var completions: Int = 0
    var totalEarned: Int = 0
    var bestScore: Int = 0
    var lastCompletedAt: Date?
}

/// UserDefaults persistence for appearance, wallet,
/// inventory and job progress. JSON blobs under phase3
/// keys. The old playerGender key is still written so an
/// older build keeps the character choice.
enum PlayerStore {
    private static let appearanceKey = "velvetclub.phase3.appearance"
    private static let walletKey = "velvetclub.phase3.wallet"
    private static let transactionsKey = "velvetclub.phase3.transactions"
    private static let ownedKey = "velvetclub.phase3.ownedItems"
    private static let ringKey = "velvetclub.phase3.equippedRing"
    private static let jobsKey = "velvetclub.phase3.jobProgress"

    static let startingCoins = 500
    static let transactionLogLimit = 20

    static func loadAppearance() -> PlayerAppearance {
        if let data = UserDefaults.standard.data(forKey: appearanceKey),
           let saved = try? JSONDecoder().decode(
               PlayerAppearance.self, from: data) {
            return saved
        }
        // First run after Phase 3: keep the gender picked
        // with the old creator toggle.
        var appearance = PlayerAppearance()
        if let raw = UserDefaults.standard.string(forKey: "playerGender"),
           let gender = PlayerGender(rawValue: raw) {
            appearance.gender = gender
        }
        return appearance
    }

    static func saveAppearance(_ appearance: PlayerAppearance) {
        if let data = try? JSONEncoder().encode(appearance) {
            UserDefaults.standard.set(data, forKey: appearanceKey)
        }
        UserDefaults.standard.set(appearance.gender.rawValue,
                                  forKey: "playerGender")
    }

    /// Coins and log. A missing wallet means a new player
    /// and the 500 coin starting balance.
    static func loadWallet() -> (coins: Int,
                                 transactions: [WalletTransaction]) {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: walletKey) != nil else {
            return (startingCoins, [])
        }
        let coins = defaults.integer(forKey: walletKey)
        var transactions: [WalletTransaction] = []
        if let data = defaults.data(forKey: transactionsKey),
           let saved = try? JSONDecoder().decode(
               [WalletTransaction].self, from: data) {
            transactions = saved
        }
        return (coins, transactions)
    }

    static func saveWallet(coins: Int,
                           transactions: [WalletTransaction]) {
        let defaults = UserDefaults.standard
        defaults.set(coins, forKey: walletKey)
        if let data = try? JSONEncoder().encode(transactions) {
            defaults.set(data, forKey: transactionsKey)
        }
    }

    static func loadOwnedItemIDs() -> Set<String> {
        guard let saved = UserDefaults.standard
            .stringArray(forKey: ownedKey) else {
            return ShopCatalog.starterOwnedIDs
        }
        return Set(saved).union(ShopCatalog.starterOwnedIDs)
    }

    static func saveOwnedItemIDs(_ ids: Set<String>) {
        UserDefaults.standard.set(Array(ids).sorted(), forKey: ownedKey)
    }

    static func loadEquippedRingID() -> String? {
        UserDefaults.standard.string(forKey: ringKey)
    }

    static func saveEquippedRingID(_ id: String?) {
        if let id {
            UserDefaults.standard.set(id, forKey: ringKey)
        } else {
            UserDefaults.standard.removeObject(forKey: ringKey)
        }
    }

    static func loadJobProgress() -> [String: JobProgress] {
        guard let data = UserDefaults.standard.data(forKey: jobsKey),
              let saved = try? JSONDecoder().decode(
                  [String: JobProgress].self, from: data) else {
            return [:]
        }
        return saved
    }

    static func saveJobProgress(_ progress: [String: JobProgress]) {
        if let data = try? JSONEncoder().encode(progress) {
            UserDefaults.standard.set(data, forKey: jobsKey)
        }
    }
}
