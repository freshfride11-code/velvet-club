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

    let allNames: Set<String>
    let buildings: [String]
    let skyscrapers: [String]
    let shops: [String]
    let landmarks: [String]
    let villas: [String]
    let parks: [String]
    let parkTrees: [String]
    let parkPalms: [String]
    let beaches: [String]
    let harbors: [String]
    let airports: [String]
    let campuses: [String]
    let transits: [String]
    let props: [String]
    let interiors: [String]
    let trafficCars: [String]
    let seaVessels: [String]
    let skyCraft: [String]

    private init() {
        var found = Set<String>()
        let rootURLs = Bundle.main.urls(forResourcesWithExtension: "usdz", subdirectory: nil) ?? []
        let subURLs = Bundle.main.urls(forResourcesWithExtension: "usdz", subdirectory: "Assets3D") ?? []
        for url in rootURLs + subURLs {
            found.insert(url.deletingPathExtension().lastPathComponent)
        }
        allNames = found

        let sorted = found.sorted()

        let photorealBuildings = sorted.filter {
            $0.hasPrefix("city-building-")
                && $0 != "city-building-a"
                && $0 != "city-building-b"
                && $0 != "city-building-c"
        }
        buildings = photorealBuildings.isEmpty
            ? sorted.filter { $0.hasPrefix("city-building-") }
            : photorealBuildings

        skyscrapers = sorted.filter { $0.hasPrefix("city-skyscraper-") }
        shops = sorted.filter { $0.hasPrefix("shop-") }
        landmarks = sorted.filter { $0.hasPrefix("landmark-") }
        villas = sorted.filter { $0.hasPrefix("villa-") }
        parks = sorted.filter { $0.hasPrefix("park-") }
        parkTrees = sorted.filter { $0.hasPrefix("park-tree-") || $0 == "city-tree-street" }
        parkPalms = sorted.filter { $0.hasPrefix("park-palm-") || $0 == "city-palm-tall" }
        beaches = sorted.filter { $0.hasPrefix("beach-") }
        harbors = sorted.filter { $0.hasPrefix("harbor-") }
        airports = sorted.filter { $0.hasPrefix("airport-") }
        campuses = sorted.filter { $0.hasPrefix("campus-") }
        transits = sorted.filter { $0.hasPrefix("transit-") }
        props = sorted.filter { $0.hasPrefix("prop-") }
        interiors = sorted.filter { $0.hasPrefix("interior-") }
        trafficCars = sorted.filter { $0.hasPrefix("traffic-") }
        seaVessels = sorted.filter { $0.hasPrefix("sea-") }
        skyCraft = sorted.filter { $0.hasPrefix("sky-") }
    }

    func exists(_ name: String) -> Bool {
        allNames.contains(name)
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
