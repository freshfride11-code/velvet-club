//
//  CityAssetCatalog.swift
//  Velvet City
//
//  Fast, single-pass auto-discovery index of all bundled USDZ assets
//  (700+ landmarks, shops, skyscrapers, buildings, villas, parks,
//  beachfront, harbor, airport, campus, transit, street props,
//  interiors, traffic vehicles, sea vessels, and sky craft).
//  Provides O(1) existence checks and deterministic per-lot selection
//  so every block in Velvet City looks distinct without hardcoding.
//

import Foundation

@MainActor
final class CityAssetCatalog {

    static let shared = CityAssetCatalog()

    private(set) var allNames: Set<String> = []
    private(set) var buildings: [String] = []
    private(set) var skyscrapers: [String] = []
    private(set) var miamiSkyscrapers: [String] = []
    private(set) var miamiArtDeco: [String] = []
    private(set) var miamiVillas: [String] = []
    private(set) var miamiSouthBeachShops: [String] = []
    private(set) var miamiWynwoodShops: [String] = []
    private(set) var miamiBrickellRetail: [String] = []
    private(set) var shops: [String] = []
    private(set) var landmarks: [String] = []
    private(set) var villas: [String] = []
    private(set) var parks: [String] = []
    private(set) var parkTrees: [String] = []
    private(set) var parkPalms: [String] = []
    private(set) var beaches: [String] = []
    private(set) var harbors: [String] = []
    private(set) var airports: [String] = []
    private(set) var campuses: [String] = []
    private(set) var transits: [String] = []
    private(set) var props: [String] = []
    private(set) var interiors: [String] = []
    private(set) var trafficCars: [String] = []
    private(set) var seaVessels: [String] = []
    private(set) var skyCraft: [String] = []
    /// Pack config district pools, refreshed with the rest.
    private(set) var districtAssets: [String: [String]] = [:]
    /// Pack config venue raw value to interior asset name.
    private(set) var interiorAssets: [String: String] = [:]

    private init() {
        refresh()
    }

    /// Rebuilds every pool from bundle USDZ plus the
    /// downloaded pack: pack asset names, district pool
    /// members and interior overrides all join the index,
    /// so pack-only buildings, props and interiors stream
    /// like bundled ones. Call on pack apply; pools are
    /// read fresh by each chunk/venue build, so live
    /// chunks keep their picks until they restream.
    func refresh() {
        var found = Set<String>()
        let rootURLs = Bundle.main.urls(forResourcesWithExtension: "usdz", subdirectory: nil) ?? []
        let subURLs = Bundle.main.urls(forResourcesWithExtension: "usdz", subdirectory: "Assets3D") ?? []
        for url in rootURLs + subURLs {
            found.insert(url.deletingPathExtension().lastPathComponent)
        }
        found.formUnion(VelvetPackStore.assetNames)
        districtAssets = VelvetPackStore.config.districtAssets
        interiorAssets = VelvetPackStore.config.interiorAssets
        for pool in districtAssets.values {
            found.formUnion(pool)
        }
        found.formUnion(interiorAssets.values)
        // Pack definition tables name assets too: car,
        // venue and spawn assets join the index so a
        // pack-only model is discoverable before any
        // other refresh path sees it. Banned cars and
        // pack-excluded names never join.
        for def in VelvetPackStore.config.carDefs.values {
            if let asset = def.asset, !asset.isEmpty {
                found.insert(asset)
            }
        }
        for def in VelvetPackStore.config.venueDefs.values {
            if let asset = def.asset, !asset.isEmpty {
                found.insert(asset)
            }
        }
        for entries in VelvetPackStore.config.spawnTables.values {
            for entry in entries {
                if let asset = entry.asset, !asset.isEmpty {
                    found.insert(asset)
                } else if let kind = entry.kind, !kind.isEmpty {
                    found.insert("traffic-\(kind)")
                }
            }
        }
        found.subtract(VelvetPackStore.list(
            "catalog.excludedAssets", []))
        found = found.filter {
            !$0.contains("coupe")
                && !VelvetPackStore.isBannedCar($0)
        }
        allNames = found

        let sorted = found.sorted()

        let excludedBuildings = Set(VelvetPackStore.list(
            "catalog.excludedBuildings",
            ["city-building-a", "city-building-b",
             "city-building-c"]))
        let photorealBuildings = sorted.filter {
            $0.hasPrefix(VelvetPackStore.text(
                "catalog.buildingPrefix", "city-building-"))
                && !excludedBuildings.contains($0)
        }
        buildings = photorealBuildings.isEmpty
            ? sorted.filter { $0.hasPrefix("city-building-") }
            : photorealBuildings

        skyscrapers = sorted.filter { $0.hasPrefix(VelvetPackStore.text("catalog.skyscrapersPrefix", "city-skyscraper-")) }

        // Bright white, aqua-glass, silver-glass, and limestone Brickell & Downtown towers
        let curatedSkyscrapers: [String] = VelvetPackStore.list(
            "catalog.miamiSkyscrapers", [
            "city-skyscraper-grab-artdeco", "city-skyscraper-grab-office",
            "city-skyscraper-grab-highrise", "city-skyscraper-grab-hotel",
            "city-skyscraper-aj", "city-skyscraper-an", "city-skyscraper-ad",
            "city-skyscraper-n", "city-skyscraper-at", "city-skyscraper-c",
            "city-skyscraper-bc", "city-skyscraper-as", "city-skyscraper-k",
            "city-skyscraper-al", "city-skyscraper-o", "city-skyscraper-ao",
            "city-skyscraper-ab", "city-skyscraper-ap", "city-skyscraper-bb",
            "city-skyscraper-aa", "city-skyscraper-ae", "city-skyscraper-af",
            "city-skyscraper-ag", "city-skyscraper-ah", "city-skyscraper-ak",
            "city-skyscraper-am", "city-skyscraper-aq", "city-skyscraper-ar",
            "city-skyscraper-au", "city-skyscraper-av", "city-skyscraper-aw",
            "city-skyscraper-ax"
        ]).filter { found.contains($0) }
        miamiSkyscrapers = curatedSkyscrapers.isEmpty ? skyscrapers : curatedSkyscrapers

        // Bright crisp white, cream, seafoam-mint, peach, and coral Ocean Drive Art Deco blocks
        let curatedArtDeco: [String] = VelvetPackStore.list(
            "catalog.miamiArtDeco", [
            "city-building-grab-mixed", "city-building-grab-theater",
            "city-building-grab-deptstore", "city-building-grab-mall",
            "city-building-bh", "city-building-an", "city-building-bb",
            "city-building-as", "city-building-bk", "city-building-bd",
            "city-building-ar", "city-building-ax", "city-building-bm",
            "city-building-au", "city-building-aj", "city-building-ap",
            "city-building-aq", "city-building-ak", "city-building-am",
            "city-building-bl", "city-building-ac", "city-building-ad",
            "city-building-ae", "city-building-af", "city-building-ag",
            "city-building-ah", "city-building-ai", "city-building-al",
            "city-building-ao", "city-building-at"
        ]).filter { found.contains($0) }
        miamiArtDeco = curatedArtDeco.isEmpty ? buildings : curatedArtDeco

        shops = sorted.filter { $0.hasPrefix(VelvetPackStore.text("catalog.shopsPrefix", "shop-")) }
        miamiSouthBeachShops = [
            "shop-surf-shop", "shop-gelateria", "shop-juicebar",
            "shop-cocktail-bar", "shop-bistro", "shop-icecream",
            "shop-boutique", "shop-lounge", "shop-rooftop-shisha",
            "shop-mediterranean", "shop-sushi", "shop-eyewear",
            "shop-perfume", "shop-bike-shop"
        ].filter { found.contains($0) }
        miamiWynwoodShops = [
            "shop-artgallery", "shop-vinyl-lounge", "shop-print-studio",
            "shop-vintage-thrift", "shop-tattoo", "shop-skate-shop",
            "shop-sneakers", "shop-cafe", "shop-boba-tea",
            "shop-tacos", "shop-ramen-alley", "shop-comedy-club",
            "shop-jazz-club", "shop-music"
        ].filter { found.contains($0) }
        miamiBrickellRetail = [
            "shop-jewelry", "shop-watches", "shop-handbags",
            "shop-steakhouse", "shop-winebar", "shop-speakeasy",
            "shop-bank", "shop-realestate", "shop-coworking",
            "shop-salon", "shop-tailor", "shop-cosmetics", "shop-cafe"
        ].filter { found.contains($0) }

        landmarks = sorted.filter { $0.hasPrefix(VelvetPackStore.text("catalog.landmarksPrefix", "landmark-")) }
        villas = sorted.filter { $0.hasPrefix(VelvetPackStore.text("catalog.villasPrefix", "villa-")) }
        let curatedVillas: [String] = VelvetPackStore.list(
            "catalog.miamiVillas", [
            "villa-modern-glass", "villa-artdeco-mansion", "villa-mediterranean",
            "villa-tropical-resort", "villa-beach-bungalow", "villa-penthouse-duplex",
            "villa-minimalist-concrete", "villa-midcentury", "villa-courtyard-hacienda",
            "villa-french-chateau"
        ]).filter { found.contains($0) }
        miamiVillas = curatedVillas.isEmpty ? villas : curatedVillas

        parks = sorted.filter { $0.hasPrefix(VelvetPackStore.text("catalog.parksPrefix", "park-")) }
        parkTrees = sorted.filter { $0.hasPrefix("park-tree-") || $0 == "city-tree-street" }
        let slenderPalms = ["city-palm-tall", "park-palm-queen", "park-palm-coconut-lean"]
            .filter { found.contains($0) }
        parkPalms = slenderPalms.isEmpty
            ? sorted.filter { $0.hasPrefix("park-palm-") || $0 == "city-palm-tall" }
            : slenderPalms
        beaches = sorted.filter { $0.hasPrefix(VelvetPackStore.text("catalog.beachesPrefix", "beach-")) }
        harbors = sorted.filter { $0.hasPrefix(VelvetPackStore.text("catalog.harborsPrefix", "harbor-")) }
        airports = sorted.filter { $0.hasPrefix(VelvetPackStore.text("catalog.airportsPrefix", "airport-")) }
        campuses = sorted.filter { $0.hasPrefix(VelvetPackStore.text("catalog.campusesPrefix", "campus-")) }
        transits = sorted.filter { $0.hasPrefix(VelvetPackStore.text("catalog.transitsPrefix", "transit-")) }
        props = sorted.filter { $0.hasPrefix(VelvetPackStore.text("catalog.propsPrefix", "prop-")) }
        interiors = sorted.filter { $0.hasPrefix(VelvetPackStore.text("catalog.interiorsPrefix", "interior-")) }
        trafficCars = sorted.filter { $0.hasPrefix(VelvetPackStore.text("catalog.trafficCarsPrefix", "traffic-")) && !$0.contains("coupe") }
        seaVessels = sorted.filter { $0.hasPrefix(VelvetPackStore.text("catalog.seaVesselsPrefix", "sea-")) }
        skyCraft = sorted.filter { $0.hasPrefix(VelvetPackStore.text("catalog.skyCraftPrefix", "sky-")) }
    }

    /// Pack-aware even before refresh() runs: a pack asset
    /// counts as present the moment the store sees it.
    func exists(_ name: String) -> Bool {
        allNames.contains(name)
            || VelvetPackStore.assetNames.contains(name)
    }

    /// Deterministic hash pick so the same world lot always gets
    /// the same building/prop without repeating neighbors.
    func pick(from pool: [String], seed: Int) -> String? {
        guard !pool.isEmpty else { return nil }
        var h = UInt64(bitPattern: Int64(seed))
        h = (h ^ (h >> 30)) &* 0xbf58476d1ce4e5b9
        h = (h ^ (h >> 27)) &* 0x94d049bb133111eb
        h = h ^ (h >> 31)
        return pool[Int(h % UInt64(pool.count))]
    }
}
