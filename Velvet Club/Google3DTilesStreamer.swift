//
//  Google3DTilesStreamer.swift
//  Velvet Club
//
//  Native Swift 6 + RealityKit OGC 3D Tiles 1.0 streaming engine for
//  Google Photorealistic 3D Tiles (tile.googleapis.com/v1/3dtiles/root.json).
//
//  Streams real-life Miami 3D photogrammetry around the player/camera
//  in 64-bit Double ECEF precision, with hierarchical SSE LOD selection,
//  replacement refinement, LRU tile memory budgeting, session reuse,
//  and required Google Maps Platform data attribution aggregation.
//

import Foundation
import RealityKit
import UIKit
import simd

/// Persistent configuration for Real-World Miami 3D (Google Photorealistic 3D Tiles).
enum Google3DTilesConfig {
    private static let apiKeyDefaultsKey = "velvetclub.google3DTilesAPIKey"
    private static let enabledDefaultsKey = "velvetclub.google3DTilesEnabledV2"
    private static let hybridDefaultsKey = "velvetclub.google3DTilesHybridV1"
    private static let heightOffsetDefaultsKey = "velvetclub.google3DTilesHeightOffset"

    /// Radius around the player (in metres) owned by crisp local 3D USDZ street
    /// blocks in 2-Zone Hybrid mode. Google 3D Tiles stream cleanly beyond this
    /// ring so you see real Miami skyscrapers towering behind dense local streets.
    static let hybridNearRadiusMeters: Float = 260.0

    static var storedAPIKey: String {
        get {
            UserDefaults.standard.string(forKey: apiKeyDefaultsKey)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            UserDefaults.standard.set(trimmed, forKey: apiKeyDefaultsKey)
            if !trimmed.isEmpty && UserDefaults.standard.object(forKey: enabledDefaultsKey) == nil {
                UserDefaults.standard.set(true, forKey: enabledDefaultsKey)
            }
        }
    }

    /// Resolved API key: on-device Settings key -> pack config -> Info.plist.
    static var resolvedAPIKey: String {
        let local = storedAPIKey
        if !local.isEmpty { return local }
        let packKey = VelvetPackStore.text("google.mapsApiKey", "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !packKey.isEmpty { return packKey }
        if let plistKey = Bundle.main.object(forInfoDictionaryKey: "GOOGLE_MAPS_API_KEY") as? String {
            let trimmed = plistKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !trimmed.hasPrefix("$(") {
                return trimmed
            }
        }
        return ""
    }

    static var isEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: enabledDefaultsKey) == nil {
                return !resolvedAPIKey.isEmpty
            }
            return UserDefaults.standard.bool(forKey: enabledDefaultsKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: enabledDefaultsKey)
        }
    }

    /// True by default: crisp PBR near-street zone (0..180 m) + real Google
    /// Photorealistic 3D Tiles skyline beyond 180 m.
    static var hybridModeEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: hybridDefaultsKey) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: hybridDefaultsKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: hybridDefaultsKey)
        }
    }

    static var isActive: Bool {
        isEnabled && !resolvedAPIKey.isEmpty
    }

    static var isHybridActive: Bool {
        isActive && hybridModeEnabled
    }

    static var heightOffsetMeters: Float {
        get { UserDefaults.standard.float(forKey: heightOffsetDefaultsKey) }
        set {
            let clamped = min(40.0, max(-40.0, newValue))
            UserDefaults.standard.set(clamped, forKey: heightOffsetDefaultsKey)
        }
    }
}

@MainActor
final class Google3DTilesStreamer {

    struct TileBounds: Sendable {
        let center: SIMD3<Double>
        let axisX: SIMD3<Double>
        let axisY: SIMD3<Double>
        let axisZ: SIMD3<Double>
        let sphereRadius: Double
        let isBox: Bool

        /// Exact minimum distance in metres from an ECEF point to this OBB/sphere.
        func distance(to point: SIMD3<Double>) -> Double {
            let d = point - center
            if !isBox {
                return max(0.0, simd_length(d) - sphereRadius)
            }
            func excessAlong(_ axis: SIMD3<Double>) -> Double {
                let len = simd_length(axis)
                guard len > 1e-6 else { return 0.0 }
                let proj = abs(simd_dot(d, axis / len))
                return max(0.0, proj - len)
            }
            let ex = excessAlong(axisX)
            let ey = excessAlong(axisY)
            let ez = excessAlong(axisZ)
            return sqrt(ex * ex + ey * ey + ez * ez)
        }

        static func parse(_ dict: [String: Any], transform: simd_double4x4) -> TileBounds? {
            if let box = dict["box"] as? [NSNumber], box.count >= 12 {
                let c = SIMD4<Double>(box[0].doubleValue, box[1].doubleValue, box[2].doubleValue, 1.0)
                let ax = SIMD4<Double>(box[3].doubleValue, box[4].doubleValue, box[5].doubleValue, 0.0)
                let ay = SIMD4<Double>(box[6].doubleValue, box[7].doubleValue, box[8].doubleValue, 0.0)
                let az = SIMD4<Double>(box[9].doubleValue, box[10].doubleValue, box[11].doubleValue, 0.0)
                let tc = simd_mul(transform, c)
                let tax = simd_mul(transform, ax)
                let tay = simd_mul(transform, ay)
                let taz = simd_mul(transform, az)
                let vx = SIMD3<Double>(tax.x, tax.y, tax.z)
                let vy = SIMD3<Double>(tay.x, tay.y, tay.z)
                let vz = SIMD3<Double>(taz.x, taz.y, taz.z)
                let r = simd_length(vx) + simd_length(vy) + simd_length(vz)
                return TileBounds(
                    center: SIMD3<Double>(tc.x, tc.y, tc.z),
                    axisX: vx, axisY: vy, axisZ: vz,
                    sphereRadius: r, isBox: true)
            }
            if let sp = dict["sphere"] as? [NSNumber], sp.count >= 4 {
                let c = SIMD4<Double>(sp[0].doubleValue, sp[1].doubleValue, sp[2].doubleValue, 1.0)
                let tc = simd_mul(transform, c)
                return TileBounds(
                    center: SIMD3<Double>(tc.x, tc.y, tc.z),
                    axisX: .zero, axisY: .zero, axisZ: .zero,
                    sphereRadius: sp[3].doubleValue, isBox: false)
            }
            return nil
        }
    }

    private enum LoadState {
        case unloaded
        case loading
        case loaded
        case failed
    }

    private final class TileNode {
        let id: String
        let uri: String?
        let isExternalTileset: Bool
        let bounds: TileBounds
        let geometricError: Double
        let refine: String
        let worldTransform: simd_double4x4
        var children: [TileNode] = []
        var state: LoadState = .unloaded
        var entity: Entity?
        var copyright: String?
        var lastTouchedTick: Int = 0
        var lastDistance: Double = .greatestFiniteMagnitude

        init(id: String,
             uri: String?,
             isExternalTileset: Bool,
             bounds: TileBounds,
             geometricError: Double,
             refine: String,
             worldTransform: simd_double4x4) {
            self.id = id
            self.uri = uri
            self.isExternalTileset = isExternalTileset
            self.bounds = bounds
            self.geometricError = geometricError
            self.refine = refine
            self.worldTransform = worldTransform
        }
    }

    let root = Entity()
    private let origin = MiamiGeoOrigin.downtownMiami
    private let urlSession: URLSession

    private var attached = false
    private var rootNode: TileNode?
    private var sessionToken: String?
    private var sessionStartedAt: Date?
    private var activeAPIKey: String = ""
    /// Key sent on tile requests. Equals the entered Google key, or the
    /// key Cesium ion embeds in its endpoint root URL.
    private var tileKey: String = ""
    private var cesiumRefreshInFlight = false
    private var lastCesiumRefreshAt: Date?
    private var streamGeneration = 0

    private var activeDownloads = 0
    private var loadedGLBNodes: [TileNode] = []
    private var tickCounter = 0
    private var traversalTimer: Float = 0
    private var lastTraversalPos = SIMD3<Float>(repeating: 99_999)
    private var currentTintColor: UIColor = .white
    private var lastAtmosphereBucket = -1

    private(set) var statusMessage: String = "Off"
    private(set) var attributionText: String = ""
    private(set) var visibleTileCount: Int = 0
    private(set) var loadedTileCount: Int = 0

    private static let rootTilesetURL = "https://tile.googleapis.com/v1/3dtiles/root.json"
    private static let baseHost = "https://tile.googleapis.com"
    private static let sessionRefreshSeconds: TimeInterval = 2.5 * 3600
    /// Cesium ion asset: Google Photorealistic 3D Tiles.
    private static let cesiumEndpointURL =
        "https://api.cesium.com/v1/assets/2275207/endpoint"

    init() {
        root.name = "google3DTilesRoot"
        root.isEnabled = false
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 18
        cfg.timeoutIntervalForResource = 35
        cfg.httpMaximumConnectionsPerHost = 10
        cfg.urlCache = URLCache(memoryCapacity: 24 * 1024 * 1024, diskCapacity: 0)
        self.urlSession = URLSession(configuration: cfg)
    }

    private var maxResidentGLBTiles: Int {
        let hybrid = Google3DTilesConfig.isHybridActive
        let thermal = PerformanceGovernor.shared.appliedThermal
        let base: Int
        switch DeviceProfile.detectedTier {
        case .ultra: base = 140
        case .high: base = 110
        case .medium: base = hybrid ? 78 : 56
        case .low: base = hybrid ? 36 : 28
        case .safe: base = hybrid ? 18 : 14
        }
        if thermal == .critical { return max(14, base / 2) }
        if thermal == .serious { return max(20, (base * 3) / 4) }
        return base
    }

    private var maxConcurrentDownloads: Int {
        let thermal = PerformanceGovernor.shared.appliedThermal
        if thermal == .critical || thermal == .serious {
            return 2
        }
        switch DeviceProfile.detectedTier {
        case .ultra: return 10
        case .high: return 8
        case .medium: return 6
        case .low, .safe: return 3
        }
    }

    func attach(to parent: Entity) {
        if root.parent == nil {
            parent.addChild(root)
        }
        attached = true
        root.position.y = Google3DTilesConfig.heightOffsetMeters
    }

    func applyHeightOffset(_ meters: Float) {
        Google3DTilesConfig.heightOffsetMeters = meters
        root.position.y = Google3DTilesConfig.heightOffsetMeters
    }

    /// Resets session and reloads root tileset (called after saving a new API key or toggling on).
    func restart() {
        unload()
        if Google3DTilesConfig.isActive {
            statusMessage = "Connecting to Google 3D Tiles..."
            startRootSession()
        } else {
            statusMessage = Google3DTilesConfig.resolvedAPIKey.isEmpty
                ? "Enter Google key or Cesium token"
                : "Off"
        }
    }

    func unload() {
        streamGeneration += 1
        rootNode = nil
        sessionToken = nil
        sessionStartedAt = nil
        tileKey = ""
        activeDownloads = 0
        for node in loadedGLBNodes {
            node.entity?.removeFromParent()
            node.entity = nil
            node.state = .unloaded
        }
        loadedGLBNodes.removeAll()
        for child in Array(root.children) {
            child.removeFromParent()
        }
        visibleTileCount = 0
        loadedTileCount = 0
        attributionText = ""
        root.isEnabled = false
        lastTraversalPos = SIMD3<Float>(repeating: 99_999)
    }

    /// Evicts oldest half of resident GLB tiles if iOS sends a memory warning.
    func shedForMemoryWarning() {
        let target = max(6, loadedGLBNodes.count / 2)
        evictOldestTiles(keepCount: target)
    }

    /// Gently blends real-life photogrammetry brightness/warmth with
    /// Velvet Club's day/sunset/night sky clock.
    func applyAtmosphere(_ sample: CityAtmosphereSample) {
        let day = max(0.0, min(1.0, sample.daylight))
        let sunset = max(0.0, min(1.0, max(sample.duskFactor, sample.dawnFactor)))
        let bucket = Int(day * 10.0) * 16 + Int(sunset * 10.0)
        guard bucket != lastAtmosphereBucket else { return }
        lastAtmosphereBucket = bucket
        // Photogrammetry textures carry baked daytime light; subtly tint
        // warm at sunset/dawn and cool/dimmer at night so they harmonize with sky.
        let r = CGFloat(min(1.0, 0.56 + 0.44 * day + 0.14 * sunset))
        let g = CGFloat(min(1.0, 0.58 + 0.42 * day + 0.02 * sunset))
        let b = CGFloat(min(1.0, 0.68 + 0.32 * day - 0.12 * sunset))
        currentTintColor = UIColor(red: r, green: g, blue: b, alpha: 1.0)
        // Smoothly re-tint already-loaded skyline tiles so real Miami
        // skyscrapers shift seamlessly from sunny day into orange sunset
        // and cool twilight alongside the crisp near-street blocks.
        for node in loadedGLBNodes {
            guard let holder = node.entity else { continue }
            for child in holder.children {
                guard let model = child as? ModelEntity,
                      var mats = model.model?.materials,
                      !mats.isEmpty else { continue }
                var changed = false
                for idx in mats.indices {
                    if var unlit = mats[idx] as? UnlitMaterial {
                        unlit.color.tint = currentTintColor
                        mats[idx] = unlit
                        changed = true
                    }
                }
                if changed {
                    model.model?.materials = mats
                }
            }
        }
    }

    /// Call once per frame on the street. Drives session init, hierarchical
    /// SSE tile selection, async tile fetches, and attribution aggregation.
    func update(playerPosition: SIMD3<Float>,
                venue: Venue,
                footprintMB: Double,
                dt: Float) {
        let shouldRun = venue == .street && attached && Google3DTilesConfig.isActive
        root.isEnabled = shouldRun
        guard shouldRun else { return }

        let key = Google3DTilesConfig.resolvedAPIKey
        if key != activeAPIKey {
            restart()
            return
        }

        // Renew Google 3D Tiles session after 2.5 hours
        if let started = sessionStartedAt,
           Date().timeIntervalSince(started) > Self.sessionRefreshSeconds {
            restart()
            return
        }

        if rootNode == nil {
            if activeDownloads == 0 && !statusMessage.hasPrefix("Error") {
                startRootSession()
            }
            return
        }

        traversalTimer += dt
        let moved = hypot(
            playerPosition.x - lastTraversalPos.x,
            playerPosition.z - lastTraversalPos.z)
        let thermal = PerformanceGovernor.shared.appliedThermal
        let minInterval: Float = (thermal == .serious || thermal == .critical) ? 0.55 : 0.28
        guard traversalTimer >= minInterval || moved >= 8.0 else { return }
        traversalTimer = 0
        lastTraversalPos = playerPosition

        tickCounter += 1
        traverseAndStream(
            playerPosition: playerPosition,
            footprintMB: footprintMB)
    }

    // MARK: - Root & Child Fetching

    private func startRootSession() {
        let key = Google3DTilesConfig.resolvedAPIKey
        guard !key.isEmpty else {
            statusMessage = "Enter Google key or Cesium token"
            return
        }
        activeAPIKey = key
        let gen = streamGeneration
        activeDownloads += 1
        statusMessage = "Loading Google 3D Miami..."

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.activeDownloads = max(0, self.activeDownloads - 1) }
            do {
                // Cesium ion token (JWT) or direct Google key (AIza...).
                let url: URL
                if key.hasPrefix("eyJ") {
                    guard let resolved = await self.resolveCesiumRootURL(token: key),
                          gen == self.streamGeneration else {
                        if gen == self.streamGeneration {
                            self.statusMessage =
                                "Error: Cesium token rejected or asset not added"
                        }
                        return
                    }
                    url = resolved
                } else {
                    self.tileKey = key
                    guard let direct = URL(
                        string: "\(Self.rootTilesetURL)?key=\(key)") else {
                        self.statusMessage = "Error: invalid API key characters"
                        return
                    }
                    url = direct
                }
                let (data, response) = try await self.urlSession.data(from: url)
                guard gen == self.streamGeneration else { return }
                if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                    self.statusMessage = self.friendlyHTTPError(http.statusCode)
                    return
                }
                guard let parsed = self.parseTilesetJSON(data: data, parentTransform: matrix_identity_double4x4) else {
                    self.statusMessage = "Error: unexpected tileset JSON"
                    return
                }
                self.rootNode = parsed
                self.sessionStartedAt = Date()
                self.statusMessage = "Streaming Real Miami 3D..."
                self.lastTraversalPos = SIMD3<Float>(repeating: 99_999)
            } catch {
                guard gen == self.streamGeneration else { return }
                self.statusMessage = "Error: network unreachable"
            }
        }
    }

    /// Exchanges a Cesium ion token for the Google root tileset URL.
    /// External-asset response nests the URL under options.url and the
    /// URL already carries key=..., which tile requests must repeat
    /// alongside their session=... parameter.
    private func resolveCesiumRootURL(token: String) async -> URL? {
        guard let endpoint = URL(string: Self.cesiumEndpointURL) else {
            return nil
        }
        var request = URLRequest(url: endpoint)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (data, response) = try? await urlSession.data(for: request),
              let http = response as? HTTPURLResponse,
              http.statusCode == 200,
              let obj = (try? JSONSerialization.jsonObject(with: data))
                  as? [String: Any] else { return nil }
        let options = obj["options"] as? [String: Any]
        let urlString = (options?["url"] as? String) ?? (obj["url"] as? String)
        guard let urlString, let url = URL(string: urlString) else {
            return nil
        }
        if let embedded = URLComponents(string: urlString)?
            .queryItems?.first(where: { $0.name == "key" })?.value,
           !embedded.isEmpty {
            tileKey = embedded
        }
        return url
    }

    /// Cesium-issued Google key/session expired: re-resolve once.
    private func refreshCesiumSessionIfNeeded(statusCode: Int) {
        guard statusCode == 401 || statusCode == 403,
              activeAPIKey.hasPrefix("eyJ"),
              !cesiumRefreshInFlight,
              lastCesiumRefreshAt.map({
                  Date().timeIntervalSince($0) > 600
              }) ?? true else { return }
        cesiumRefreshInFlight = true
        lastCesiumRefreshAt = Date()
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.cesiumRefreshInFlight = false }
            self.restart()
        }
    }

    private func friendlyHTTPError(_ code: Int) -> String {
        switch code {
        case 400: return "Error 400: Check API key"
        case 403: return "Error 403: Enable Map Tiles API & Billing"
        case 429: return "Error 429: Quota limit reached"
        default: return "Error HTTP \(code)"
        }
    }

    private func buildTileURL(for uri: String) -> URL? {
        let baseString: String
        if uri.hasPrefix("http://") || uri.hasPrefix("https://") {
            baseString = uri
        } else if uri.hasPrefix("/") {
            baseString = Self.baseHost + uri
        } else {
            baseString = Self.baseHost + "/v1/3dtiles/" + uri
        }
        guard var components = URLComponents(string: baseString) else { return nil }
        var items = components.queryItems ?? []
        if let token = sessionToken, !items.contains(where: { $0.name == "session" }) {
            items.append(URLQueryItem(name: "session", value: token))
        }
        if !items.contains(where: { $0.name == "key" }) {
            items.append(URLQueryItem(
                name: "key",
                value: tileKey.isEmpty ? activeAPIKey : tileKey))
        }
        components.queryItems = items
        return components.url
    }

    private func captureSessionToken(from uri: String) {
        guard sessionToken == nil,
              let components = URLComponents(string: uri.hasPrefix("http") ? uri : Self.baseHost + uri),
              let token = components.queryItems?.first(where: { $0.name == "session" })?.value,
              !token.isEmpty else { return }
        sessionToken = token
    }

    private func parseTilesetJSON(
        data: Data,
        parentTransform: simd_double4x4
    ) -> TileNode? {
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let rootDict = obj["root"] as? [String: Any] else { return nil }
        return parseTileNode(rootDict, parentTransform: parentTransform, inheritedRefine: "REPLACE", path: "r")
    }

    private func parseTileNode(
        _ dict: [String: Any],
        parentTransform: simd_double4x4,
        inheritedRefine: String,
        path: String
    ) -> TileNode? {
        let localTransform = GLBDecoder.parseColumnMajorMatrix(dict["transform"] as? [NSNumber])
        let worldTransform = simd_mul(parentTransform, localTransform)
        guard let bv = dict["boundingVolume"] as? [String: Any],
              let bounds = TileBounds.parse(bv, transform: worldTransform) else { return nil }

        let geoError = (dict["geometricError"] as? NSNumber)?.doubleValue ?? 0.0
        let refine = (dict["refine"] as? String)?.uppercased() ?? inheritedRefine
        var uri: String?
        if let content = dict["content"] as? [String: Any] {
            uri = (content["uri"] as? String) ?? (content["url"] as? String)
        }
        if let uri {
            captureSessionToken(from: uri)
        }
        let cleanPath = uri?.components(separatedBy: "?").first?.lowercased() ?? ""
        let isJSON = cleanPath.hasSuffix(".json")

        let node = TileNode(
            id: uri ?? path,
            uri: uri,
            isExternalTileset: isJSON,
            bounds: bounds,
            geometricError: geoError,
            refine: refine,
            worldTransform: worldTransform)

        if let childDicts = dict["children"] as? [[String: Any]] {
            var parsedChildren: [TileNode] = []
            parsedChildren.reserveCapacity(childDicts.count)
            for (i, cDict) in childDicts.enumerated() {
                if let child = parseTileNode(
                    cDict,
                    parentTransform: worldTransform,
                    inheritedRefine: refine,
                    path: "\(path)_\(i)") {
                    parsedChildren.append(child)
                }
            }
            node.children = parsedChildren
        }
        return node
    }

    // MARK: - Hierarchical SSE Traversal

    /// Forces an immediate SSE/visibility pass (e.g. after toggling Hybrid mode).
    func forceRetraverse() {
        lastTraversalPos = SIMD3<Float>(repeating: 99_999)
        traversalTimer = 1.0
    }

    private func traverseAndStream(playerPosition: SIMD3<Float>, footprintMB: Double) {
        guard let rootNode else { return }
        let viewerWorld = SIMD3<Float>(playerPosition.x, playerPosition.y + 4.0, playerPosition.z)
        let viewerECEF = origin.worldToECEF(viewerWorld)
        let hybridMode = Google3DTilesConfig.isHybridActive
        let nearExclusion = Double(Google3DTilesConfig.hybridNearRadiusMeters)

        let maxRenderDist: Double = 3200.0
        // Proper SSE: geometricError * screenHeightPx /
        // (2 * dist * tan(verticalFOV/2)). Old fixed 720
        // understated error ~30% on this phone (1290px short
        // side, 64 degree vertical FOV gives ~1032), so near
        // tiles stopped refining one level too early.
        let screenHeightPx = Double(min(
            UIScreen.main.nativeBounds.width,
            UIScreen.main.nativeBounds.height))
        let halfFOV = Double(CityCamera.fovDegrees) * .pi / 360.0
        let sseNumerator = screenHeightPx / (2.0 * tan(halfFOV))

        var desiredVisible: Set<ObjectIdentifier> = []
        var fetchQueue: [(node: TileNode, priority: Double)] = []

        func targetSSE(forDistance dist: Double) -> Double {
            if hybridMode {
                if dist < 650.0 { return 9.0 }
                if dist < 1300.0 { return 15.0 }
                return 26.0
            }
            if dist < 300.0 { return 8.0 }
            if dist < 900.0 { return 16.0 }
            return 32.0
        }

        /// Returns true if this subtree has visible content ready to display
        /// (or was cleanly excluded inside the near Hybrid street ring).
        @discardableResult
        func visit(_ node: TileNode) -> Bool {
            let dist = node.bounds.distance(to: viewerECEF)
            node.lastDistance = dist
            if dist > maxRenderDist {
                return true
            }

            // Snapshot MainActor-isolated values before compound
            // booleans to satisfy Swift 6 strict concurrency.
            let nodeGeometricError = node.geometricError
            let nodeBounds = node.bounds
            let nodeIsExternal = node.isExternalTileset
            let nodeState = node.state
            let nodeURI = node.uri
            let hasChildren = !node.children.isEmpty

            // 2-Zone Hybrid near-zone exclusion: dense 3D USDZ blocks own
            // 0..260 m around the player. Skip only tiles wholly inside
            // the near ring; for far tiles, always keep parent fallback
            // active until all far children finish loading so the skyline
            // never shows missing puzzle pieces or hollow frames.
            var centerDistXZ: Double = .greatestFiniteMagnitude
            var straddlesNearZone = false
            if hybridMode {
                let centerWorld = origin.ecefToWorld(nodeBounds.center)
                centerDistXZ = Double(hypot(
                    centerWorld.x - playerPosition.x,
                    centerWorld.z - playerPosition.z))
                let outerEdge = centerDistXZ + nodeBounds.sphereRadius
                if outerEdge <= nearExclusion {
                    return true
                }
                let innerEdge = max(0.0, centerDistXZ - nodeBounds.sphereRadius)
                straddlesNearZone = innerEdge < nearExclusion
            }

            let sse = (nodeGeometricError * sseNumerator) / max(dist, 4.0)
            let nearForceRefine = !hybridMode && dist < 160.0 && nodeGeometricError > 0.6
            let hybridStraddleRefine = hybridMode && straddlesNearZone
                && (hasChildren || nodeIsExternal)
            let wantsRefine = nearForceRefine
                || hybridStraddleRefine
                || sse > targetSSE(forDistance: dist)

            // External tileset JSON node: fetch subtree first
            if nodeIsExternal {
                if nodeState == .unloaded {
                    fetchQueue.append((node, dist - 1000.0))
                    return false
                }
                if nodeState == .loading || nodeState == .failed {
                    return false
                }
            }

            if wantsRefine && hasChildren {
                var allRelevantChildrenReady = true
                var anyChildInRange = false
                var childVisibleIDs: [ObjectIdentifier] = []

                for child in node.children {
                    let cDist = child.bounds.distance(to: viewerECEF)
                    if cDist > maxRenderDist { continue }
                    anyChildInRange = true
                    let beforeCount = desiredVisible.count
                    let ready = visit(child)
                    if !ready {
                        allRelevantChildrenReady = false
                    } else if desiredVisible.count > beforeCount {
                        childVisibleIDs.append(ObjectIdentifier(child))
                    }
                }

                // Near player in raw mode, drop the coarse parent as soon as
                // any refined child is visible.
                let nearChildVisible = !hybridMode && dist < 160.0 && !childVisibleIDs.isEmpty
                // In Hybrid mode, only suppress a coarse parent if it actually
                // overlaps the near street ring (never drop far skyline parents
                // before all their children are ready).
                let suppressOverlappingParent = hybridMode && straddlesNearZone
                if anyChildInRange && (allRelevantChildrenReady || nearChildVisible
                    || suppressOverlappingParent || nodeURI == nil || nodeIsExternal) {
                    if !suppressOverlappingParent,
                       node.refine == "ADD", let _ = node.entity {
                        node.lastTouchedTick = tickCounter
                        desiredVisible.insert(ObjectIdentifier(node))
                    }
                    return allRelevantChildrenReady || !childVisibleIDs.isEmpty
                }
                // Fall back to parent GLB while far children are still streaming
            }

            // Leaf or fallback GLB tile
            if let _ = nodeURI, !nodeIsExternal {
                if hybridMode && centerDistXZ < nearExclusion * 0.92 {
                    return true
                }
                node.lastTouchedTick = tickCounter
                if nodeState == .loaded, node.entity != nil {
                    desiredVisible.insert(ObjectIdentifier(node))
                    return true
                }
                if nodeState == .unloaded {
                    fetchQueue.append((node, dist - min(nodeGeometricError, 40.0)))
                }
                return false
            }

            return false
        }

        visit(rootNode)

        // Toggle visibility & aggregate mandatory Google attributions
        var visibleCount = 0
        var creditCounts: [String: Int] = [:]
        for node in loadedGLBNodes {
            let show = desiredVisible.contains(ObjectIdentifier(node))
            if let ent = node.entity, ent.isEnabled != show {
                ent.isEnabled = show
            }
            if show {
                visibleCount += 1
                if let raw = node.copyright, !raw.isEmpty {
                    for part in raw.split(separator: ";") {
                        let cleaned = part.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cleaned.isEmpty {
                            creditCounts[cleaned, default: 0] += 1
                        }
                    }
                }
            }
        }
        visibleTileCount = visibleCount
        loadedTileCount = loadedGLBNodes.count
        if visibleCount > 0 {
            statusMessage = hybridMode
                ? "Hybrid · \(visibleCount) Miami skyline tiles"
                : "Live · \(visibleCount) Miami 3D tiles"
        }
        let sortedCredits = creditCounts
            .filter { $0.key.lowercased() != "google" }
            .sorted { $0.value > $1.value }
            .prefix(4)
            .map(\.key)
            .joined(separator: "; ")
        attributionText = sortedCredits.isEmpty
            ? "Google"
            : "Google · \(sortedCredits)"

        // Enforce RAM tile cap via LRU eviction
        let cap = maxResidentGLBTiles
        if loadedGLBNodes.count > cap {
            evictOldestTiles(keepCount: cap, protected: desiredVisible)
        }

        // Dispatch highest-priority fetches within concurrency & memory budgets
        let nearestQueued = fetchQueue.map(\.priority).min() ?? .infinity
        guard MemoryBudget.allows(.cityChunks, footprintMB: footprintMB)
                || loadedGLBNodes.count < 8
                || nearestQueued < 300.0 else { return }

        fetchQueue.sort { $0.priority < $1.priority }
        for item in fetchQueue {
            guard activeDownloads < maxConcurrentDownloads else { break }
            if item.node.isExternalTileset {
                fetchExternalTileset(item.node)
            } else {
                fetchGLBTile(item.node)
            }
        }
    }

    private func fetchExternalTileset(_ node: TileNode) {
        guard node.state == .unloaded, let uri = node.uri,
              let url = buildTileURL(for: uri) else { return }
        node.state = .loading
        activeDownloads += 1
        let gen = streamGeneration
        let parentXform = node.worldTransform

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.activeDownloads = max(0, self.activeDownloads - 1) }
            do {
                let (data, response) = try await self.urlSession.data(from: url)
                guard gen == self.streamGeneration else { return }
                if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                    node.state = .failed
                    self.refreshCesiumSessionIfNeeded(
                        statusCode: http.statusCode)
                    return
                }
                if let subRoot = self.parseTilesetJSON(data: data, parentTransform: parentXform) {
                    node.children = [subRoot]
                    node.state = .loaded
                    self.lastTraversalPos = SIMD3<Float>(repeating: 99_999)
                } else {
                    node.state = .failed
                }
            } catch {
                guard gen == self.streamGeneration else { return }
                node.state = .failed
            }
        }
    }

    private func fetchGLBTile(_ node: TileNode) {
        guard node.state == .unloaded, let uri = node.uri,
              let url = buildTileURL(for: uri) else { return }
        node.state = .loading
        activeDownloads += 1
        let gen = streamGeneration
        let xform = node.worldTransform
        let geoOrigin = self.origin

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.activeDownloads = max(0, self.activeDownloads - 1) }
            do {
                let (data, response) = try await self.urlSession.data(from: url)
                guard gen == self.streamGeneration else { return }
                if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                    node.state = .failed
                    self.refreshCesiumSessionIfNeeded(
                        statusCode: http.statusCode)
                    return
                }
                // Decode binary GLB + Double-precision ECEF projection off MainActor
                let decoded: DecodedGLBTile? = await Task.detached(priority: .utility) {
                    GLBDecoder.decode(
                        glbData: data,
                        tileTransform: xform,
                        origin: geoOrigin,
                        applyYUpToZUp: true)
                }.value
                guard gen == self.streamGeneration else { return }
                guard let decoded else {
                    node.state = .failed
                    return
                }
                let entity = GLBDecoder.buildEntity(
                    from: decoded,
                    name: "g3dt_\(self.loadedGLBNodes.count)",
                    tintColor: self.currentTintColor)
                entity.isEnabled = false
                self.root.addChild(entity)
                node.entity = entity
                node.copyright = decoded.copyright
                node.state = .loaded
                node.lastTouchedTick = self.tickCounter
                self.loadedGLBNodes.append(node)
                self.lastTraversalPos = SIMD3<Float>(repeating: 99_999)
            } catch {
                guard gen == self.streamGeneration else { return }
                node.state = .failed
            }
        }
    }

    private func evictOldestTiles(
        keepCount: Int,
        protected: Set<ObjectIdentifier> = []
    ) {
        guard loadedGLBNodes.count > keepCount else { return }
        let sorted = loadedGLBNodes.sorted {
            if $0.lastDistance != $1.lastDistance {
                return $0.lastDistance > $1.lastDistance
            }
            return $0.lastTouchedTick < $1.lastTouchedTick
        }
        var evicted: Set<ObjectIdentifier> = []
        var remaining = loadedGLBNodes.count
        for node in sorted {
            guard remaining > keepCount else { break }
            let oid = ObjectIdentifier(node)
            if protected.contains(oid) { continue }
            node.entity?.removeFromParent()
            node.entity = nil
            node.state = .unloaded
            evicted.insert(oid)
            remaining -= 1
        }
        if !evicted.isEmpty {
            loadedGLBNodes.removeAll { evicted.contains(ObjectIdentifier($0)) }
        }
    }
}
