// CloudflarePackDownloader.swift
// Velvet City
//
// Launch download, Fortnite/Sims style: fetch the
// Cloudflare Worker manifest, download every pack that
// is missing or changed into Application Support/Packs,
// report real byte progress. Cached packs are skipped,
// so later launches finish instantly. Failure never
// blocks the game: overlay shows the error and a retry.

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

    private struct Manifest: Decodable {
        struct Pack: Decodable {
            let key: String
            let size: Int64
            let etag: String
            let url: String
        }
        let packs: [Pack]
    }

    private var packsDirectory: URL {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Packs", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true)
        return dir
    }

    func localURL(forKey key: String) -> URL {
        packsDirectory.appendingPathComponent(
            key.replacingOccurrences(of: "/", with: "_"))
    }

    func startOnLaunch() {
        guard phase == .idle || isFailed else { return }
        isVisible = true
        Task { await run() }
    }

    private var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    private func run() async {
        phase = .checking
        statusLine = "Checking for game downloads"
        progress = 0
        do {
            let (data, _) = try await URLSession.shared.data(
                from: Self.manifestURL)
            let manifest = try JSONDecoder().decode(
                Manifest.self, from: data)
            let wanted = manifest.packs.filter {
                $0.size > 0 && !$0.key.hasSuffix("/")
            }
            var pending: [Manifest.Pack] = []
            for pack in wanted {
                let local = localURL(forKey: pack.key)
                let attrs = try? FileManager.default
                    .attributesOfItem(atPath: local.path)
                let have = (attrs?[.size] as? NSNumber)?.int64Value
                if have != pack.size { pending.append(pack) }
            }
            VelvetPackStore.refreshFromDownloads()
            if pending.isEmpty {
                statusLine = "Game content up to date"
                progress = 1
                phase = .done
                dismissSoon()
                return
            }
            phase = .downloading
            let total = pending.reduce(Int64(0)) { $0 + $1.size }
            var doneBytes: Int64 = 0
            for pack in pending {
                statusLine = "Downloading \(pack.key)"
                guard let url = URL(string: pack.url) else { continue }
                let bytes = try await download(
                    url: url, to: localURL(forKey: pack.key),
                    base: doneBytes, total: total)
                doneBytes += bytes
            }
            VelvetPackStore.refreshFromDownloads()
            progress = 1
            statusLine = "Download complete"
            phase = .done
            dismissSoon()
        } catch {
            phase = .failed(error.localizedDescription)
            statusLine = "Download failed. Game still works offline."
        }
    }

    private func download(
        url: URL, to destination: URL,
        base: Int64, total: Int64
    ) async throws -> Int64 {
        let (temp, response) = try await URLSession.shared
            .download(from: url)
        if let http = response as? HTTPURLResponse,
           http.statusCode != 200 {
            throw URLError(.badServerResponse)
        }
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temp, to: destination)
        let size = (try? FileManager.default
            .attributesOfItem(atPath: destination.path)[.size]
            as? NSNumber)??.int64Value ?? 0
        if total > 0 {
            progress = min(1, Double(base + size) / Double(total))
        }
        return size
    }

    private func dismissSoon() {
        Task {
            try? await Task.sleep(nanoseconds: 900_000_000)
            if phase == .done { isVisible = false }
        }
    }

    func retry() {
        phase = .idle
        startOnLaunch()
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
