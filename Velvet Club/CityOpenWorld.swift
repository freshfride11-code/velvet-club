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
    private static let authoredItems: [CityMenuItem] = [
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
                     detail: "Skybox night"),
        // Stage 4 district venues: ticket, check-in,
        // enrol, borrow, shop and walk-in order menus
        // on the same order sheet as cafe/arena.
        CityMenuItem(id: "marlins-ticket", venueID: "marlinsPark",
                     name: "Marlins Game Ticket", price: 45, kind: .pass,
                     energyBoost: 0, moodBoost: 14,
                     detail: "loanDepot Park seat"),
        CityMenuItem(id: "marlins-cap", venueID: "marlinsPark",
                     name: "Marlins Cap", price: 35, kind: .merch,
                     energyBoost: 0, moodBoost: 8,
                     detail: "Home colours"),
        CityMenuItem(id: "marlins-hotdog", venueID: "marlinsPark",
                     name: "Ballpark Hot Dog", price: 11, kind: .food,
                     energyBoost: 20, moodBoost: 8,
                     detail: "Mustard, no debate"),
        CityMenuItem(id: "marlins-lemonade", venueID: "marlinsPark",
                     name: "Frozen Lemonade", price: 9, kind: .drink,
                     energyBoost: 10, moodBoost: 10,
                     detail: "Miami heat fix"),
        CityMenuItem(id: "mia-boarding", venueID: "miaTerminal",
                     name: "Boarding Pass", price: 120, kind: .pass,
                     energyBoost: 0, moodBoost: 12,
                     detail: "Gate closes soon"),
        CityMenuItem(id: "mia-coffee", venueID: "miaTerminal",
                     name: "Cafecito", price: 7, kind: .drink,
                     energyBoost: 16, moodBoost: 6,
                     detail: "Little Havana strength"),
        CityMenuItem(id: "mia-sandwich", venueID: "miaTerminal",
                     name: "Cuban Sandwich", price: 16, kind: .food,
                     energyBoost: 26, moodBoost: 10,
                     detail: "Pressed flat"),
        CityMenuItem(id: "mia-souvenir", venueID: "miaTerminal",
                     name: "Miami Snow Globe", price: 28, kind: .merch,
                     energyBoost: 0, moodBoost: 8,
                     detail: "Palm trees inside"),
        CityMenuItem(id: "school-lunch", venueID: "civicSchool",
                     name: "School Lunch Tray", price: 8, kind: .food,
                     energyBoost: 22, moodBoost: 6,
                     detail: "Today: rice and beans"),
        CityMenuItem(id: "school-notebook", venueID: "civicSchool",
                     name: "Notebook", price: 6, kind: .merch,
                     energyBoost: 0, moodBoost: 5,
                     detail: "Fresh pages"),
        CityMenuItem(id: "school-pass", venueID: "civicSchool",
                     name: "Hall Pass", price: 15, kind: .pass,
                     energyBoost: 0, moodBoost: 6,
                     detail: "Officially excused"),
        CityMenuItem(id: "uni-course", venueID: "allapattahUniversity",
                     name: "Course Enrolment", price: 90, kind: .pass,
                     energyBoost: 0, moodBoost: 14,
                     detail: "One term, full load"),
        CityMenuItem(id: "uni-coffee", venueID: "allapattahUniversity",
                     name: "Library Coffee", price: 8, kind: .drink,
                     energyBoost: 14, moodBoost: 6,
                     detail: "Finals fuel"),
        CityMenuItem(id: "uni-hoodie", venueID: "allapattahUniversity",
                     name: "University Hoodie", price: 55, kind: .merch,
                     energyBoost: 0, moodBoost: 10,
                     detail: "Campus colours"),
        CityMenuItem(id: "vizcaya-ticket", venueID: "vizcaya",
                     name: "Vizcaya Entry", price: 25, kind: .pass,
                     energyBoost: 0, moodBoost: 16,
                     detail: "House and gardens"),
        CityMenuItem(id: "vizcaya-guide", venueID: "vizcaya",
                     name: "Garden Guidebook", price: 18, kind: .merch,
                     energyBoost: 0, moodBoost: 8,
                     detail: "Stone barge included"),
        CityMenuItem(id: "vizcaya-tea", venueID: "vizcaya",
                     name: "Garden Iced Tea", price: 10, kind: .drink,
                     energyBoost: 10, moodBoost: 12,
                     detail: "By the bay"),
        CityMenuItem(id: "museum-ticket", venueID: "designMuseum",
                     name: "Museum Entry", price: 20, kind: .pass,
                     energyBoost: 0, moodBoost: 14,
                     detail: "All galleries"),
        CityMenuItem(id: "museum-print", venueID: "designMuseum",
                     name: "Exhibition Print", price: 40, kind: .merch,
                     energyBoost: 0, moodBoost: 10,
                     detail: "Limited run"),
        CityMenuItem(id: "museum-espresso", venueID: "designMuseum",
                     name: "Gallery Espresso", price: 7, kind: .drink,
                     energyBoost: 12, moodBoost: 6,
                     detail: "Short and bright"),
        CityMenuItem(id: "library-card", venueID: "littleHaitiLibrary",
                     name: "Library Card", price: 5, kind: .pass,
                     energyBoost: 0, moodBoost: 10,
                     detail: "Borrow anything"),
        CityMenuItem(id: "library-book", venueID: "littleHaitiLibrary",
                     name: "Creole Cookbook", price: 22, kind: .merch,
                     energyBoost: 0, moodBoost: 9,
                     detail: "Recipes from home"),
        CityMenuItem(id: "library-juice", venueID: "littleHaitiLibrary",
                     name: "Mango Juice", price: 8, kind: .drink,
                     energyBoost: 12, moodBoost: 9,
                     detail: "Cold and sweet"),
        CityMenuItem(id: "cocowalk-shirt", venueID: "cocoWalk",
                     name: "Grove Linen Shirt", price: 65, kind: .merch,
                     energyBoost: 0, moodBoost: 12,
                     detail: "Breezy fit"),
        CityMenuItem(id: "cocowalk-smoothie", venueID: "cocoWalk",
                     name: "Mango Smoothie", price: 13, kind: .drink,
                     energyBoost: 16, moodBoost: 10,
                     detail: "Main Highway blend"),
        CityMenuItem(id: "cocowalk-tacos", venueID: "cocoWalk",
                     name: "Fish Tacos", price: 18, kind: .food,
                     energyBoost: 24, moodBoost: 10,
                     detail: "Lime and slaw"),
        CityMenuItem(id: "cocowalk-pass", venueID: "cocoWalk",
                     name: "Cinema Pass", price: 22, kind: .pass,
                     energyBoost: 0, moodBoost: 12,
                     detail: "Tonight screening"),
        CityMenuItem(id: "lighthouse-ticket", venueID: "lighthouse",
                     name: "Lighthouse Climb", price: 15, kind: .pass,
                     energyBoost: 6, moodBoost: 16,
                     detail: "109 steps, bay view"),
        CityMenuItem(id: "lighthouse-postcard", venueID: "lighthouse",
                     name: "Cape Florida Postcard", price: 6, kind: .merch,
                     energyBoost: 0, moodBoost: 7,
                     detail: "Send it home"),
        CityMenuItem(id: "lighthouse-water", venueID: "lighthouse",
                     name: "Coconut Water", price: 8, kind: .drink,
                     energyBoost: 14, moodBoost: 8,
                     detail: "Straight from the shell"),
        CityMenuItem(id: "versailles-cubano", venueID: "versailles",
                     name: "Cubano Sandwich", price: 17, kind: .food,
                     energyBoost: 28, moodBoost: 12,
                     detail: "The Calle Ocho classic"),
        CityMenuItem(id: "versailles-cafecito", venueID: "versailles",
                     name: "Cafecito", price: 6, kind: .drink,
                     energyBoost: 16, moodBoost: 8,
                     detail: "Ventana style"),
        CityMenuItem(id: "versailles-croquetas", venueID: "versailles",
                     name: "Croquetas", price: 12, kind: .food,
                     energyBoost: 20, moodBoost: 10,
                     detail: "Ham, crisp shell"),
        CityMenuItem(id: "versailles-flan", venueID: "versailles",
                     name: "Flan", price: 10, kind: .food,
                     energyBoost: 12, moodBoost: 14,
                     detail: "Caramel top"),
        CityMenuItem(id: "flagami-tostada", venueID: "flagamiCafe",
                     name: "Tostada", price: 7, kind: .food,
                     energyBoost: 16, moodBoost: 7,
                     detail: "Buttered, pressed"),
        CityMenuItem(id: "flagami-cafe", venueID: "flagamiCafe",
                     name: "Cafe con Leche", price: 8, kind: .drink,
                     energyBoost: 14, moodBoost: 8,
                     detail: "Morning ritual"),
        CityMenuItem(id: "flagami-pastelito", venueID: "flagamiCafe",
                     name: "Guava Pastelito", price: 6, kind: .food,
                     energyBoost: 14, moodBoost: 10,
                     detail: "Flaky and warm"),
        CityMenuItem(id: "noname-fish", venueID: "noNameHarbor",
                     name: "Grilled Catch", price: 26, kind: .food,
                     energyBoost: 30, moodBoost: 12,
                     detail: "Off the boat today"),
        CityMenuItem(id: "noname-lemonade", venueID: "noNameHarbor",
                     name: "Key Lime Lemonade", price: 9, kind: .drink,
                     energyBoost: 12, moodBoost: 10,
                     detail: "Tart finish"),
        CityMenuItem(id: "noname-pass", venueID: "noNameHarbor",
                     name: "Harbor Mooring Pass", price: 30, kind: .pass,
                     energyBoost: 0, moodBoost: 10,
                     detail: "One calm night")
    ]

    /// Pack-tuned menu: per-item price/name overrides,
    /// a global price scale, and an optional id list
    /// (venue.menuItemIds) that filters and reorders.
    /// Authored prices/boosts are the exact defaults.
    static var items: [CityMenuItem] {
        let priceScale = VelvetPackStore.number(
            "venue.priceScale", 1)
        let tuned = authoredItems.map { item in
            CityMenuItem(
                id: item.id, venueID: item.venueID,
                name: VelvetPackStore.text(
                    "venue.item.\(item.id).name", item.name),
                price: Int(VelvetPackStore.number(
                    "venue.item.\(item.id).price",
                    Double(item.price) * priceScale).rounded()),
                kind: item.kind,
                energyBoost: Int(VelvetPackStore.number(
                    "venue.item.\(item.id).energyBoost",
                    Double(item.energyBoost)).rounded()),
                moodBoost: Int(VelvetPackStore.number(
                    "venue.item.\(item.id).moodBoost",
                    Double(item.moodBoost)).rounded()),
                detail: VelvetPackStore.text(
                    "venue.item.\(item.id).detail", item.detail))
        }
        let order = VelvetPackStore.list("venue.menuItemIds", [])
        guard !order.isEmpty else { return tuned }
        return order.compactMap { id in
            tuned.first { $0.id == id }
        }
    }

    /// The one price both the order sheet displays
    /// and buyCityItem charges. Pack layers, outermost
    /// first: venue.<id>.price, then <id>, then the
    /// tuned menu price on the item itself.
    static func price(for item: CityMenuItem) -> Int {
        VelvetPackStore.price(
            "venue.\(item.id).price",
            VelvetPackStore.price(item.id, item.price))
    }

    static func items(for venueID: String) -> [CityMenuItem] {
        guard VelvetPackStore.flag("venue.menuEnabled", true)
        else { return [] }
        return items.filter { $0.venueID == venueID }
    }

    // MARK: - Venue definitions (pack venueDefs)
    // A def field only overrides when it carries a
    // usable value (non-empty label/asset, positive
    // capacity/fee, a real open<close window), so a
    // def that only sets one field keeps every other
    // authored default. Callers pass their authored
    // default; there was no single capacity/fee/hours
    // table in this file to preserve.

    static func venueLabel(_ venueID: String,
                           default fallback: String) -> String {
        if let label = VelvetPackStore.config
            .venueDefs[venueID]?.label, !label.isEmpty {
            return label
        }
        return VelvetPackStore.text(
            "venue.\(venueID).label", fallback)
    }

    static func venueAsset(_ venueID: String,
                           default fallback: String) -> String {
        if let asset = VelvetPackStore.config
            .venueDefs[venueID]?.asset, !asset.isEmpty {
            return asset
        }
        return VelvetPackStore.text(
            "venue.\(venueID).asset", fallback)
    }

    static func venueCapacity(_ venueID: String,
                              default fallback: Int) -> Int {
        if let def = VelvetPackStore.config.venueDefs[venueID],
           Int(def.capacity ?? 0) > 0 {
            return Int(def.capacity ?? 0)
        }
        return Int(VelvetPackStore.number(
            "venue.\(venueID).capacity", Double(fallback)))
    }

    static func venueEntryFee(_ venueID: String,
                              default fallback: Int) -> Int {
        if let def = VelvetPackStore.config.venueDefs[venueID],
           Int(def.entryFee ?? 0) > 0 {
            return Int(def.entryFee ?? 0)
        }
        return Int(VelvetPackStore.number(
            "venue.\(venueID).entryFee", Double(fallback)))
    }

    static func venueOpenHour(_ venueID: String,
                              default fallback: Float) -> Float {
        if let def = VelvetPackStore.config.venueDefs[venueID],
           Float(def.openHour ?? 0) > 0
            || Float(def.closeHour ?? 0) > 0 {
            return Float(def.openHour ?? 0)
        }
        return Float(VelvetPackStore.number(
            "venue.\(venueID).openHour", Double(fallback)))
    }

    static func venueCloseHour(_ venueID: String,
                               default fallback: Float) -> Float {
        if let def = VelvetPackStore.config.venueDefs[venueID],
           Float(def.openHour ?? 0) > 0
            || Float(def.closeHour ?? 0) > 0 {
            return Float(def.closeHour ?? 0)
        }
        return Float(VelvetPackStore.number(
            "venue.\(venueID).closeHour", Double(fallback)))
    }

    /// Open check honouring venueDefs hours, including
    /// past-midnight closes (close <= open wraps).
    static func isVenueOpen(_ venueID: String, atHours hours: Float,
                            defaultOpen: Float,
                            defaultClose: Float) -> Bool {
        if !VelvetPackStore.flag("venue.\(venueID).enabled", true) {
            return false
        }
        let open = venueOpenHour(venueID, default: defaultOpen)
        let close = venueCloseHour(venueID, default: defaultClose)
        let wrapped = CityClock.wrapHours(hours)
        if close > open {
            return wrapped >= open && wrapped < close
        }
        return wrapped >= open || wrapped < close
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
        if defaults.object(forKey: energyKey) == nil { return Int(VelvetPackStore.number("venue.startingEnergy", 80)) }
        return min(Int(VelvetPackStore.number("venue.maxEnergy", 100)), max(0, defaults.integer(forKey: energyKey)))
    }

    static func loadMood() -> Int {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: moodKey) == nil { return Int(VelvetPackStore.number("venue.startingMood", 80)) }
        return min(Int(VelvetPackStore.number("venue.maxMood", 100)), max(0, defaults.integer(forKey: moodKey)))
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
