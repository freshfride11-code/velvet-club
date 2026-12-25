//
//  CityOpenWorld.swift
//  Velvet City
//
//  Walk-up venue menus, bag items, delivery run and
//  plaza / arena coin loops. Catalog prices sit in
//  the ranges the city brief named. Persistence is
//  local UserDefaults, same pattern as the wallet.
//

import Foundation

enum CityItemKind: String, Codable, Sendable {
    case food
    case drink
    case merch
    case pass
}

struct CityMenuItem: Identifiable, Equatable, Sendable {
    let id: String
    let venueID: String
    let name: String
    let price: Int
    let kind: CityItemKind
    let energyBoost: Int
    let moodBoost: Int
    let detail: String
}

struct BagStack: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var count: Int
}

enum CityVenueCatalog {
    static let items: [CityMenuItem] = [
        CityMenuItem(id: "cafe-espresso", venueID: "cafe",
                     name: "Espresso", price: 6, kind: .drink,
                     energyBoost: 12, moodBoost: 4,
                     detail: "Short and bright"),
        CityMenuItem(id: "cafe-matcha", venueID: "cafe",
                     name: "Iced Matcha", price: 12, kind: .drink,
                     energyBoost: 10, moodBoost: 8,
                     detail: "Cold velvet green"),
        CityMenuItem(id: "cafe-croissant", venueID: "cafe",
                     name: "Butter Croissant", price: 8, kind: .food,
                     energyBoost: 14, moodBoost: 6,
                     detail: "Warm from the case"),
        CityMenuItem(id: "cafe-coldbrew", venueID: "cafe",
                     name: "Cold Brew", price: 18, kind: .drink,
                     energyBoost: 16, moodBoost: 5,
                     detail: "Slow steeped"),
        CityMenuItem(id: "bistro-pasta", venueID: "bistro",
                     name: "Truffle Pasta", price: 45, kind: .food,
                     energyBoost: 28, moodBoost: 12,
                     detail: "Dining Row special"),
        CityMenuItem(id: "bistro-steak", venueID: "bistro",
                     name: "Wagyu Steak", price: 65, kind: .food,
                     energyBoost: 34, moodBoost: 14,
                     detail: "Chef cut"),
        CityMenuItem(id: "bistro-flight", venueID: "bistro",
                     name: "Mocktail Flight", price: 25, kind: .drink,
                     energyBoost: 8, moodBoost: 16,
                     detail: "Three small glasses"),
        CityMenuItem(id: "bistro-tiramisu", venueID: "bistro",
                     name: "Tiramisu", price: 28, kind: .food,
                     energyBoost: 12, moodBoost: 18,
                     detail: "Cocoa finish"),
        CityMenuItem(id: "burger-smash", venueID: "burger",
                     name: "Velvet Smash Burger", price: 12,
                     kind: .food, energyBoost: 22, moodBoost: 8,
                     detail: "Late window classic"),
        CityMenuItem(id: "burger-fries", venueID: "burger",
                     name: "Loaded Fries", price: 8, kind: .food,
                     energyBoost: 16, moodBoost: 6,
                     detail: "Cheese and velvet sauce"),
        CityMenuItem(id: "burger-shake", venueID: "burger",
                     name: "Late-Night Shake", price: 9, kind: .drink,
                     energyBoost: 10, moodBoost: 12,
                     detail: "Thick and cold"),
        CityMenuItem(id: "burger-wings", venueID: "burger",
                     name: "Crispy Wings", price: 15, kind: .food,
                     energyBoost: 20, moodBoost: 7,
                     detail: "Six piece"),
        CityMenuItem(id: "arena-ticket", venueID: "arena",
                     name: "Match Ticket", price: 40, kind: .pass,
                     energyBoost: 0, moodBoost: 10,
                     detail: "Concourse entry"),
        CityMenuItem(id: "arena-jersey", venueID: "arena",
                     name: "Arena Jersey", price: 85, kind: .merch,
                     energyBoost: 0, moodBoost: 8,
                     detail: "Home colours"),
        CityMenuItem(id: "arena-finger", venueID: "arena",
                     name: "Stadium Foam Finger", price: 55,
                     kind: .merch, energyBoost: 0, moodBoost: 12,
                     detail: "Cheer louder"),
        CityMenuItem(id: "arena-vip", venueID: "arena",
                     name: "VIP Skybox Pass", price: 150, kind: .pass,
                     energyBoost: 0, moodBoost: 20,
                     detail: "Skybox night")
    ]

    static func items(for venueID: String) -> [CityMenuItem] {
        items.filter { $0.venueID == venueID }
    }

    static func item(id: String) -> CityMenuItem? {
        items.first { $0.id == id }
    }
}

enum CityOpenWorldStore {
    private static let bagKey = "velvetcity.bag"
    private static let equippedKey = "velvetcity.equippedMerch"
    private static let energyKey = "velvetcity.energy"
    private static let moodKey = "velvetcity.mood"

    static func loadBag() -> [BagStack] {
        guard let data = UserDefaults.standard.data(forKey: bagKey),
              let saved = try? JSONDecoder().decode(
                [BagStack].self, from: data) else {
            return []
        }
        return saved
    }

    static func saveBag(_ bag: [BagStack]) {
        if let data = try? JSONEncoder().encode(bag) {
            UserDefaults.standard.set(data, forKey: bagKey)
        }
    }

    static func loadEquipped() -> String? {
        UserDefaults.standard.string(forKey: equippedKey)
    }

    static func saveEquipped(_ id: String?) {
        if let id {
            UserDefaults.standard.set(id, forKey: equippedKey)
        } else {
            UserDefaults.standard.removeObject(forKey: equippedKey)
        }
    }

    static func loadEnergy() -> Int {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: energyKey) == nil { return 80 }
        return min(100, max(0, defaults.integer(forKey: energyKey)))
    }

    static func loadMood() -> Int {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: moodKey) == nil { return 80 }
        return min(100, max(0, defaults.integer(forKey: moodKey)))
    }

    static func saveVitals(energy: Int, mood: Int) {
        UserDefaults.standard.set(energy, forKey: energyKey)
        UserDefaults.standard.set(mood, forKey: moodKey)
    }
}

struct DeliveryRun: Equatable, Sendable {
    var active: Bool = false
    var carrying: Bool = false
    var dropoffID: String = ""
    var dropoffName: String = ""
    var dropoffX: Float = 0
    var dropoffZ: Float = 0
    var reward: Int = 0

    var dropoffPosition: SIMD3<Float> {
        SIMD3<Float>(dropoffX, 0, dropoffZ)
    }
}
