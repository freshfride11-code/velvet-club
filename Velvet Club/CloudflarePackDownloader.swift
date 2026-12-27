//
//  CloudflarePackDownloader.swift
//  Velvet City
//
//  Launch download, Fortnite/Sims style: apply cached
//  packs immediately (offline-safe), fetch the
//  Cloudflare Worker manifest, download every pack
//  that is missing or changed into Application
//  Support/Packs, report real byte progress, then hand
//  VelvetPackStore the active list so removed packs
//  are disabled and pruned.
//
//  Manifest format (extra fields ignored, malformed
//  entries skipped):
//    {"packs": [
//      {"key": "packs/city-v3.zip",
//       "url": "https://.../packs/city-v3.zip",
//       "size": 12345678,
//       "etag": "\"abc123\"",
//       "sha256": "<64 hex, optional>",
//       "id": "city", "version": 3,
//       "schema": 3, "minBuild": 120}
//    ]}
//  A bare top-level array of packs is also accepted.
//
//  Cache rules:
//  - A pack is re-downloaded only when the local zip
//    is missing, its size differs, the manifest etag
//    differs from the etag recorded in the active
//    list, or a manifest sha256 does not match.
//  - Downloads stream to "<zip>.part" through a
//    URLSession data delegate, so progress is real
//    bytes. An existing .part resumes with a Range
//    request (If-Range etag when known); a server
//    that ignores Range restarts the file cleanly.
//  - A .part is promoted over the live zip only after
//    size and sha256 (when present) verify. A failed
//    or corrupt download never touches the live zip
//    or its extraction.
//  - Manifest or download failure keeps the cached
//    packs and the previous active list untouched:
//    nothing is disabled or pruned offline. Pruning
//    happens only after a successful manifest, via
//    VelvetPackStore.setActivePacks +
//    pruneInactivePacks.
//  - Packs needing a newer schema or build than this
//    app are skipped, and any older cached copy stays
//    active instead of being pruned.
//
//  API: startOnLaunch(), retry(), cancel(),
//  phase / progress / statusLine / isVisible,
//  downloadedBytes / totalBytes / currentPackKey,
//  localURL(forKey:), partURL(forKey:).
//  PackDownloadOverlay is the launch UI.
//

import Foundation
import SwiftUI

@MainActor
final class CloudflarePackDownloader: ObservableObject {
    static let manifestURL = URL(
        string: "https://velvet-packs-manifest.himforson.workers.dev/manifest.json")!

    enum Phase: Equatable {
        case idle, checking, downloading, done, failed(String)
    }

    @Published var phase: Phase = .idle
    @Published var progress: Double = 0
    @Published var statusLine = ""
    @Published var isVisible = false
    @Published var downloadedBytes: Int64 = 0
    @Published var totalBytes: Int64 = 0
    @Published var currentPackKey: String?

    private struct ManifestPack {
        var record: VelvetPackStore.PackRecord
        var url: URL
    }

    private enum DownloadError: Error, LocalizedError {
        case badManifest(String)
        case http(Int, String)
        case hashMismatch(String)
        case incomplete(String)

        var errorDescription: String? {
            switch self {
            case .badManifest(let m): return "Bad pack manifest: \(m)"
            case .http(let code, let what):
                return "\(what) failed with HTTP \(code)"
            case .hashMismatch(let key):
                return "\(key) failed its sha256 check"
            case .incomplete(let key):
                return "\(key) downloaded incompletely"
            }
        }
    }

    private var runTask: Task<Void, Never>?
    private var currentSession: URLSession?

    private var packsDirectory: URL {
        VelvetPackStore.packsDirectory
    }

    func localURL(forKey key: String) -> URL {
        packsDirectory.appendingPathComponent(
            key.replacingOccurrences(of: "/", with: "_"))
    }

    func partURL(forKey key: String) -> URL {
        localURL(forKey: key).appendingPathExtension("part")
    }

    func startOnLaunch() {
        guard phase == .idle || isFailed else { return }
        isVisible = true
        // Offline first: cached packs go live before any
        // network work, and stay live if it fails.
        VelvetPackStore.refreshFromDownloads()
        statusLine = VelvetPackStore.activePacks.isEmpty
            ? "Checking for game downloads"
            : "Using downloaded content"
        runTask = Task { await run() }
    }

    func retry() {
        guard phase != .checking, phase != .downloading else { return }
        phase = .idle
        startOnLaunch()
    }

    /// Stop the current run. Cached packs stay active
    /// and any .part file is kept for resume.
    func cancel() {
        currentSession?.invalidateAndCancel()
        runTask?.cancel()
    }

    private var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    // MARK: - Run

    private func run() async {
        phase = .checking
        progress = 0
        downloadedBytes = 0
        totalBytes = 0
        currentPackKey = nil
        if VelvetPackStore.activePacks.isEmpty {
            statusLine = "Checking for game downloads"
        }
        do {
            let packs = try await fetchManifest()
            let compatible = packs.filter { isCompatible($0.record) }
            let incompatible = packs.filter { !isCompatible($0.record) }
            var pending: [ManifestPack] = []
            for pack in compatible {
                if await needsDownload(pack) { pending.append(pack) }
            }
            totalBytes = pending.reduce(Int64(0)) { $0 + $1.record.size }
            if pending.isEmpty {
                statusLine = "Applying downloaded content"
            } else {
                phase = .downloading
            }
            var completed: Int64 = 0
            for (index, pack) in pending.enumerated() {
                currentPackKey = pack.record.key
                statusLine = "Downloading \(pack.record.id) "
                    + "(\(index + 1) of \(pending.count))"
                do {
                    completed += try await downloadPack(
                        pack, base: completed, total: totalBytes)
                } catch {
                    // Apply whatever finished, keep the old
                    // active list, prune nothing.
                    VelvetPackStore.refreshFromDownloads()
                    throw error
                }
                downloadedBytes = completed
                if totalBytes > 0 {
                    progress = min(1, Double(completed) / Double(totalBytes))
                }
            }
            currentPackKey = nil
            // Only a successful manifest may change the
            // active list. Incompatible packs keep their
            // previously cached record so the older copy
            // is neither disabled nor pruned.
            var records = compatible.map { $0.record }
            for pack in incompatible {
                if let previous = VelvetPackStore.activeRecords.first(
                    where: { !$0.aliases.isDisjoint(
                        with: pack.record.aliases) }),
                   !records.contains(where: {
                       !$0.aliases.isDisjoint(with: previous.aliases)
                   }) {
                    records.append(previous)
                }
            }
            VelvetPackStore.setActivePacks(records)
            VelvetPackStore.refreshFromDownloads()
            let removed = VelvetPackStore.pruneInactivePacks()
            if let error = VelvetPackStore.lastError {
                phase = .failed(error)
                statusLine = "Pack problem: \(error) "
                    + "Downloaded content still works."
                progress = totalBytes > 0 ? progress : 1
                return
            }
            progress = 1
            downloadedBytes = totalBytes
            if pending.isEmpty {
                statusLine = removed > 0
                    ? "Game content up to date (\(removed) removed)"
                    : "Game content up to date"
            } else {
                statusLine = "Download complete"
            }
            phase = .done
            dismissSoon()
        } catch is CancellationError {
            phase = .idle
            isVisible = false
            statusLine = "Download cancelled. Using downloaded content."
            VelvetPackStore.refreshFromDownloads()
        } catch let error as URLError where error.code == .cancelled {
            phase = .idle
            isVisible = false
            statusLine = "Download cancelled. Using downloaded content."
            VelvetPackStore.refreshFromDownloads()
        } catch {
            // Manifest or download failure: cache and the
            // previous active list stay exactly as they
            // were. Nothing is pruned offline.
            VelvetPackStore.refreshFromDownloads()
            phase = .failed(error.localizedDescription)
            statusLine = VelvetPackStore.activePacks.isEmpty
                ? "Download failed. Check your connection and retry."
                : "Download failed. Using downloaded content."
        }
    }

    private func isCompatible(
        _ record: VelvetPackStore.PackRecord
    ) -> Bool {
        if record.schema > VelvetPackStore.supportedSchema {
            return false
        }
        let build = VelvetPackStore.currentBuild
        if record.minBuild > 0, build > 0, record.minBuild > build {
            return false
        }
        return true
    }

    private func needsDownload(_ pack: ManifestPack) async -> Bool {
        let local = localURL(forKey: pack.record.key)
        let attrs = try? FileManager.default
            .attributesOfItem(atPath: local.path)
        guard let have = (attrs?[.size] as? NSNumber)?.int64Value
        else { return true }
        if have != pack.record.size { return true }
        let previous = VelvetPackStore.activeRecords.first {
            !$0.aliases.isDisjoint(with: pack.record.aliases)
        }
        if let etag = pack.record.etag,
           let previousEtag = previous?.etag,
           Self.normalizedETag(etag) != Self.normalizedETag(previousEtag) {
            return true
        }
        if let sha = pack.record.sha256,
           previous?.sha256 != sha {
            // No trusted record of this hash yet: verify
            // the cached zip once, off the main actor.
            let actual = await Task.detached(priority: .utility) {
                VelvetPackStore.sha256Hex(ofFileAt: local)
            }.value
            if actual != sha { return true }
        }
        return false
    }

    nonisolated static func normalizedETag(_ etag: String) -> String {
        var value = etag.trimmingCharacters(in: .whitespaces)
        if value.hasPrefix("W/") { value = String(value.dropFirst(2)) }
        return value.trimmingCharacters(
            in: CharacterSet(charactersIn: "\""))
    }

    // MARK: - Manifest

    private func fetchManifest() async throws -> [ManifestPack] {
        var request = URLRequest(url: Self.manifestURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse,
           http.statusCode != 200 {
            throw DownloadError.http(http.statusCode, "Manifest")
        }
        guard data.count <= 5 << 20 else {
            throw DownloadError.badManifest("manifest too large")
        }
        return try Self.parseManifest(data)
    }

    private nonisolated static func parseManifest(
        _ data: Data
    ) throws -> [ManifestPack] {
        guard let object = try? JSONSerialization.jsonObject(with: data)
        else {
            throw DownloadError.badManifest("not JSON")
        }
        let entries: [Any]
        if let array = object as? [Any] {
            entries = array
        } else if let dict = object as? [String: Any],
                  let packs = dict["packs"] as? [Any] {
            entries = packs
        } else {
            throw DownloadError.badManifest("no packs array")
        }
        var packs: [ManifestPack] = []
        var seen: Set<String> = []
        for entry in entries {
            guard let dict = entry as? [String: Any],
                  let key = stringField(dict, "key"),
                  !key.isEmpty, !key.hasSuffix("/"),
                  let size = intField(dict, "size"), size > 0,
                  let urlString = stringField(dict, "url"),
                  let url = URL(string: urlString),
                  url.scheme == "https"
                    || (url.scheme == "http"
                        && (url.host == "localhost"
                            || url.host == "127.0.0.1"))
            else { continue }
            let id = stringField(dict, "id")
                ?? VelvetPackStore.packID(forKey: key)
            guard seen.insert(id).inserted,
                  seen.insert(key).inserted
            else { continue }
            var sha = stringField(dict, "sha256")
                ?? stringField(dict, "hash")
            if let value = sha {
                let hex = value.lowercased()
                sha = hex.count == 64
                    && hex.allSatisfy({ $0.isHexDigit }) ? hex : nil
            }
            let record = VelvetPackStore.PackRecord(
                id: id,
                key: key,
                version: Int(intField(dict, "version") ?? 0),
                schema: Int(intField(dict, "schema")
                    ?? Int64(VelvetPackStore.supportedSchema)),
                minBuild: Int(intField(dict, "minBuild") ?? 0),
                size: size,
                etag: stringField(dict, "etag"),
                sha256: sha)
            packs.append(ManifestPack(record: record, url: url))
        }
        return packs
    }

    private nonisolated static func stringField(
        _ dict: [String: Any], _ key: String
    ) -> String? {
        let value = dict[key] as? String
        return value?.isEmpty == true ? nil : value
    }

    private nonisolated static func intField(
        _ dict: [String: Any], _ key: String
    ) -> Int64? {
        if let number = dict[key] as? NSNumber {
            return number.int64Value
        }
        if let string = dict[key] as? String {
            return Int64(string)
        }
        return nil
    }

    // MARK: - Pack download (.part + delegate progress)

    private func downloadPack(
        _ pack: ManifestPack, base: Int64, total: Int64
    ) async throws -> Int64 {
        let fm = FileManager.default
        let destination = localURL(forKey: pack.record.key)
        let part = partURL(forKey: pack.record.key)
        var lastError: Error = DownloadError.incomplete(pack.record.key)
        for attempt in 0..<2 {
            var partSize = fileSize(part) ?? 0
            if partSize > pack.record.size {
                try? fm.removeItem(at: part)
                partSize = 0
            }
            if partSize == pack.record.size, partSize > 0 {
                if await verify(part: part, pack: pack) {
                    try promote(part: part, to: destination)
                    return pack.record.size
                }
                try? fm.removeItem(at: part)
                if attempt == 1 {
                    throw DownloadError.hashMismatch(pack.record.key)
                }
                continue
            }
            var request = URLRequest(url: pack.url)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.timeoutInterval = 60
            if partSize > 0 {
                request.setValue("bytes=\(partSize)-",
                                 forHTTPHeaderField: "Range")
                if let etag = pack.record.etag {
                    request.setValue(etag, forHTTPHeaderField: "If-Range")
                }
            }
            let packID = pack.record.id
            let packSize = pack.record.size
            let handler: @Sendable (Int64) -> Void = { [weak self] written in
                Task { @MainActor in
                    self?.applyProgress(
                        base: base, total: total, packID: packID,
                        written: min(written, packSize))
                }
            }
            let delegate = PackPartDownloadDelegate(
                partURL: part, expectedSize: pack.record.size,
                resumeOffset: partSize, onProgress: handler)
            let configuration = URLSessionConfiguration.default
            configuration.timeoutIntervalForRequest = 60
            configuration.timeoutIntervalForResource = 3600
            configuration.waitsForConnectivity = false
            let queue = OperationQueue()
            queue.maxConcurrentOperationCount = 1
            let session = URLSession(
                configuration: configuration,
                delegate: delegate, delegateQueue: queue)
            currentSession = session
            session.dataTask(with: request).resume()
            do {
                try await delegate.wait()
            } catch let error as PackPartDownloadDelegate.DelegateError
                where error == .restartRequired && attempt == 0 {
                session.invalidateAndCancel()
                currentSession = nil
                try? fm.removeItem(at: part)
                lastError = error
                continue
            } catch {
                session.invalidateAndCancel()
                currentSession = nil
                throw error
            }
            session.finishTasksAndInvalidate()
            currentSession = nil
            let downloaded = fileSize(part) ?? 0
            guard downloaded == pack.record.size else {
                if downloaded > pack.record.size {
                    try? fm.removeItem(at: part)
                }
                throw DownloadError.incomplete(pack.record.key)
            }
            guard await verify(part: part, pack: pack) else {
                try? fm.removeItem(at: part)
                throw DownloadError.hashMismatch(pack.record.key)
            }
            try promote(part: part, to: destination)
            return pack.record.size
        }
        throw lastError
    }

    private func verify(part: URL, pack: ManifestPack) async -> Bool {
        guard fileSize(part) == pack.record.size else { return false }
        guard let sha = pack.record.sha256 else { return true }
        let actual = await Task.detached(priority: .utility) {
            VelvetPackStore.sha256Hex(ofFileAt: part)
        }.value
        return actual == sha
    }

    private func promote(part: URL, to destination: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            _ = try fm.replaceItemAt(destination, withItemAt: part)
        } else {
            try fm.moveItem(at: part, to: destination)
        }
    }

    private func fileSize(_ url: URL) -> Int64? {
        let attrs = try? FileManager.default
            .attributesOfItem(atPath: url.path)
        return (attrs?[.size] as? NSNumber)?.int64Value
    }

    private func applyProgress(
        base: Int64, total: Int64, packID: String, written: Int64
    ) {
        downloadedBytes = base + written
        if total > 0 {
            progress = min(1, Double(downloadedBytes) / Double(total))
        }
        statusLine = "Downloading \(packID): "
            + "\(Self.megabytes(written)) downloaded"
    }

    nonisolated static func megabytes(_ bytes: Int64) -> String {
        String(format: "%.1f MB", Double(bytes) / 1_048_576)
    }

    private func dismissSoon() {
        Task {
            try? await Task.sleep(nanoseconds: 900_000_000)
            if phase == .done { isVisible = false }
        }
    }
}

/// Streams one pack download into its .part file and
/// reports real bytes written. Handles Range resume:
/// 206 appends at the verified offset, 200 restarts
/// the file, a mismatched Content-Range asks the
/// caller to restart from zero. State is lock-guarded;
/// delegate callbacks arrive on a serial queue.
private final class PackPartDownloadDelegate: NSObject,
    URLSessionDataDelegate, @unchecked Sendable {

    enum DelegateError: Error, Equatable, LocalizedError {
        case restartRequired
        case http(Int)

        var errorDescription: String? {
            switch self {
            case .restartRequired:
                return "Server would not resume the download"
            case .http(let code):
                return "Pack download failed with HTTP \(code)"
            }
        }
    }

    private let partURL: URL
    private let expectedSize: Int64
    private let resumeOffset: Int64
    private let onProgress: @Sendable (Int64) -> Void

    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var result: Result<Void, Error>?
    private var pendingError: Error?
    private var handle: FileHandle?
    private var written: Int64 = 0
    private var lastProgressBytes: Int64 = -1
    private var lastProgressAt = Date.distantPast

    init(partURL: URL, expectedSize: Int64, resumeOffset: Int64,
         onProgress: @escaping @Sendable (Int64) -> Void) {
        self.partURL = partURL
        self.expectedSize = expectedSize
        self.resumeOffset = resumeOffset
        self.onProgress = onProgress
        super.init()
    }

    func wait() async throws {
        try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            if let result {
                lock.unlock()
                continuation.resume(with: result)
            } else {
                self.continuation = continuation
                lock.unlock()
            }
        }
    }

    private func finish(_ outcome: Result<Void, Error>) {
        lock.lock()
        guard result == nil else {
            lock.unlock()
            return
        }
        result = outcome
        let waiting = continuation
        continuation = nil
        let openHandle = handle
        handle = nil
        lock.unlock()
        try? openHandle?.close()
        waiting?.resume(with: outcome)
    }

    private func reportProgress(force: Bool = false) {
        lock.lock()
        let bytes = written
        let now = Date()
        let shouldReport = force
            || bytes - lastProgressBytes >= 65_536
            || now.timeIntervalSince(lastProgressAt) >= 0.1
        if shouldReport {
            lastProgressBytes = bytes
            lastProgressAt = now
        }
        lock.unlock()
        if shouldReport { onProgress(bytes) }
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse else {
            pendingError = DelegateError.http(-1)
            completionHandler(.cancel)
            return
        }
        var append = false
        switch http.statusCode {
        case 200:
            written = 0
        case 206:
            guard resumeOffset > 0,
                  Self.contentRangeStart(http) == resumeOffset
            else {
                pendingError = DelegateError.restartRequired
                completionHandler(.cancel)
                return
            }
            written = resumeOffset
            append = true
        case 416 where resumeOffset > 0 && resumeOffset == expectedSize:
            // The .part is already the whole file.
            written = resumeOffset
            reportProgress(force: true)
            finish(.success(()))
            completionHandler(.cancel)
            return
        default:
            pendingError = DelegateError.http(http.statusCode)
            completionHandler(.cancel)
            return
        }
        let fm = FileManager.default
        if !fm.fileExists(atPath: partURL.path) {
            _ = fm.createFile(atPath: partURL.path, contents: nil)
        }
        do {
            let fileHandle = try FileHandle(forWritingTo: partURL)
            if append {
                try fileHandle.seekToEnd()
            } else {
                try fileHandle.truncate(atOffset: 0)
            }
            lock.lock()
            handle = fileHandle
            lock.unlock()
        } catch {
            pendingError = error
            completionHandler(.cancel)
            return
        }
        reportProgress(force: true)
        completionHandler(.allow)
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask,
        didReceive data: Data
    ) {
        lock.lock()
        let fileHandle = handle
        lock.unlock()
        guard let fileHandle else { return }
        do {
            try fileHandle.write(contentsOf: data)
        } catch {
            pendingError = error
            dataTask.cancel()
            return
        }
        lock.lock()
        written += Int64(data.count)
        lock.unlock()
        reportProgress()
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        reportProgress(force: true)
        if let pendingError {
            finish(.failure(pendingError))
        } else if let error {
            finish(.failure(error))
        } else {
            finish(.success(()))
        }
    }

    private static func contentRangeStart(
        _ http: HTTPURLResponse
    ) -> Int64? {
        // "bytes 12345-67890/99999"
        guard let value = http.value(
            forHTTPHeaderField: "Content-Range"),
              value.hasPrefix("bytes ")
        else { return nil }
        let range = value.dropFirst(6)
            .split(separator: "/").first ?? ""
        let start = range.split(separator: "-").first ?? ""
        return Int64(start)
    }
}

struct PackDownloadOverlay: View {
    @ObservedObject var downloader: CloudflarePackDownloader

    var body: some View {
        if downloader.isVisible {
            VStack(spacing: 12) {
                Text("Velvet City")
                    .font(.headline)
                Text(downloader.statusLine)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                ProgressView(value: downloader.progress)
                    .progressViewStyle(.linear)
                    .tint(.pink)
                Text("\(Int(downloader.progress * 100))%")
                    .font(.caption.monospacedDigit())
                if downloader.totalBytes > 0 {
                    Text("\(CloudflarePackDownloader.megabytes(downloader.downloadedBytes))"
                        + " of "
                        + "\(CloudflarePackDownloader.megabytes(downloader.totalBytes))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if case .failed = downloader.phase {
                    HStack {
                        Button("Retry") { downloader.retry() }
                        Button("Play offline") {
                            downloader.isVisible = false
                        }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(20)
            .background(.ultraThinMaterial,
                        in: RoundedRectangle(cornerRadius: 20))
            .padding(32)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black.opacity(0.35))
            .ignoresSafeArea()
        }
    }
}
