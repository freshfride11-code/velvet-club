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
    /// Gem cost from a pack shop item, 0 for bundled items.
    var gemsPrice: Int = 0
    /// Pack asset stem for pack-added items, when given.
    var asset: String? = nil
}

enum ShopCatalog {
    private static let baseItems: [ShopItem] = [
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

    /// Live catalog. Bundled items keep their kind and
    /// colourway; a pack can rename, reprice (coins or
    /// gems) and add outfit, shoe or ring items whose id
    /// starts with that kind prefix. Pack items of any
    /// other kind cannot be equipped, so they are skipped.
    @MainActor
    static var items: [ShopItem] {
        let defs = VelvetPackStore.config.shopItems
        var merged = baseItems.map { base -> ShopItem in
            let def = defs.first { $0.id == base.id }
            let label = def.flatMap {
                $0.label.isEmpty || $0.label == $0.id
                    ? nil : $0.label
            }
            return ShopItem(
                id: base.id,
                name: VelvetPackStore.text(
                    "shop.\(base.id).name", label ?? base.name),
                kind: base.kind,
                price: VelvetPackStore.price(base.id, base.price),
                detail: VelvetPackStore.text(
                    "shop.\(base.id).detail", base.detail),
                colourwayID: base.colourwayID,
                gemsPrice: max(0, Int(VelvetPackStore.number(
                    "shop.\(base.id).gemsPrice",
                    Double(def?.gemsPrice ?? 0)))),
                asset: def?.asset)
        }
        for def in defs
        where !baseItems.contains(where: { $0.id == def.id }) {
            let kind: ShopItemKind
            let colourway: String
            if def.id.hasPrefix("outfit-") {
                kind = .outfit
                colourway = def.asset
                    ?? String(def.id.dropFirst("outfit-".count))
            } else if def.id.hasPrefix("shoes-") {
                kind = .shoes
                colourway = def.asset
                    ?? String(def.id.dropFirst("shoes-".count))
            } else if def.id.hasPrefix("ring-") {
                kind = .ring
                colourway = def.asset ?? ""
            } else {
                continue
            }
            merged.append(ShopItem(
                id: def.id,
                name: VelvetPackStore.text(
                    "shop.\(def.id).name",
                    def.label.isEmpty ? def.id : def.label),
                kind: kind,
                price: VelvetPackStore.price(def.id, def.price),
                detail: VelvetPackStore.text(
                    "shop.\(def.id).detail", ""),
                colourwayID: kind == .ring ? nil : colourway,
                gemsPrice: max(0, Int(VelvetPackStore.number(
                    "shop.\(def.id).gemsPrice",
                    Double(def.gemsPrice)))),
                asset: def.asset))
        }
        return merged
    }

    @MainActor
    static func item(id: String) -> ShopItem? {
        items.first { $0.id == id }
    }

    @MainActor
    static func items(ofKind kind: ShopItemKind) -> [ShopItem] {
        items.filter { $0.kind == kind }
    }

    /// Items every new player owns.
    @MainActor
    static var starterOwnedIDs: Set<String> {
        Set(VelvetPackStore.list(
            "economy.starterOwnedIDs",
            ["outfit-midnight", "shoes-black"]))
    }
}

/// The three club jobs. Reward is base plus a bonus scaled
/// by score over max score. Cooldown runs from completion.
enum JobKind: String, CaseIterable, Identifiable {
    case dj
    case bartender
    case bottleService

    var id: String { rawValue }

    /// Pack job definition with this kind's id, if any.
    @MainActor
    var packDef: VelvetPackStore.Config.JobDef? {
        VelvetPackStore.config.jobs.first { $0.id == rawValue }
    }

    @MainActor
    var title: String {
        let bundled: String
        switch self {
        case .dj: bundled = "DJ set"
        case .bartender: bundled = "Bartender shift"
        case .bottleService: bundled = "Bottle service"
        }
        let packTitle = packDef.flatMap {
            $0.title.isEmpty || $0.title == $0.id
                ? nil : $0.title
        }
        return VelvetPackStore.text(
            "job.\(rawValue).title", packTitle ?? bundled)
    }

    @MainActor
    var zoneLabel: String {
        let bundled: String
        switch self {
        case .dj: bundled = "DJ stage, north"
        case .bartender: bundled = "Bar, west"
        case .bottleService: bundled = "VIP tables, east"
        }
        return VelvetPackStore.text(
            "job.\(rawValue).zoneLabel", bundled)
    }

    @MainActor
    var summary: String {
        let bundled: String
        switch self {
        case .dj:
            let beats = max(1, Int(VelvetPackStore.number(
                "job.dj.beats", 8)))
            bundled = "Tap on the beat for \(beats) beats."
        case .bartender:
            let orders = max(1, Int(VelvetPackStore.number(
                "job.bartender.orders", 4)))
            bundled = "Serve \(orders) orders in the right sequence."
        case .bottleService:
            bundled = "Carry the sign through 5 checkpoints."
        }
        return VelvetPackStore.text(
            "job.\(rawValue).summary", bundled)
    }

    /// Base pay. A pack job def pay above zero replaces
    /// the bundled base; rewards.job.<id>.baseReward in
    /// the rewards table wins over both.
    @MainActor
    var baseReward: Int {
        let bundled: Int
        switch self {
        case .dj: bundled = 60
        case .bartender: bundled = 50
        case .bottleService: bundled = 160
        }
        let packPay = packDef.flatMap { $0.pay > 0 ? $0.pay : nil }
        return VelvetPackStore.reward(
            "job.\(rawValue).baseReward", packPay ?? bundled)
    }

    @MainActor
    var bonusReward: Int {
        let bundled: Int
        switch self {
        case .dj: bundled = 80
        case .bartender: bundled = 100
        case .bottleService: bundled = 80
        }
        return VelvetPackStore.reward(
            "job.\(rawValue).bonusReward", bundled)
    }

    @MainActor
    var cooldownSeconds: TimeInterval {
        let bundled: TimeInterval
        switch self {
        case .dj, .bartender: bundled = 90
        case .bottleService: bundled = 180
        }
        return max(0, VelvetPackStore.number(
            "job.\(rawValue).cooldownSeconds", bundled))
    }

    /// Task length the mini game is tuned around: DJ set
    /// length, bottle route full-bonus window end. A pack
    /// job def durationSeconds replaces the bundled value.
    @MainActor
    var durationSeconds: TimeInterval {
        let bundled: TimeInterval
        switch self {
        case .dj: bundled = 6.8
        case .bartender: bundled = 60
        case .bottleService: bundled = 105
        }
        return max(0.1, VelvetPackStore.number(
            "job.\(rawValue).durationSeconds",
            packDef?.durationSeconds ?? bundled))
    }

    /// Venue the job pays in. Job zones are club
    /// coordinates, so moving a job also needs zones in
    /// that venue; the pack value alone only gates pay.
    @MainActor
    var venueID: String {
        VelvetPackStore.text(
            "job.\(rawValue).venueID",
            packDef?.venueID ?? "club")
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

    @MainActor
    static var startingCoins: Int {
        max(0, Int(VelvetPackStore.number(
            "economy.startCoins", 500)))
    }

    @MainActor
    static var transactionLogLimit: Int {
        max(1, Int(VelvetPackStore.number(
            "economy.transactionLogLimit", 20)))
    }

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
    @MainActor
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

    @MainActor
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
