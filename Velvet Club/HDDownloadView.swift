//
//  HDDownloadView.swift
//  Velvet Club
//
//  Fortnite / Sims Mobile style In-Game HD Resource Packs manager.
//  Lets the player choose Standard / HD / Ultra HD quality, download
//  or build all HD texture packs with live progress bars, inspect
//  storage used, and immediately apply HD fabrics, flake paint, and
//  wet asphalt maps to the live scene.
//

import SwiftUI

struct HDResourcePacksSheetView: View {
    @ObservedObject var viewModel: GameViewModel
    @ObservedObject private var packManager = HDAssetPackManager.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    headerCard
                    qualityPicker
                    downloadAllButton
                    packsList
                    if !packManager.statusBanner.isEmpty {
                        Text(packManager.statusBanner)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    architectureNote
                }
                .padding()
            }
            .navigationTitle("HD Resource Packs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var headerCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 32))
                .foregroundStyle(Color.pink)
            VStack(alignment: .leading, spacing: 3) {
                Text("Velvet Club HD Content")
                    .font(.headline)
                Text("Installed: \(packManager.installedCount)/\(HDPackID.allCases.count) packs · \(packManager.formattedTotalSize) cached")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(14)
        .background(Color.secondary.opacity(0.12))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var qualityPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Texture Quality Tier")
                .font(.headline)
            Picker("Quality", selection: $packManager.qualityTier) {
                ForEach(HDQualityTier.allCases) { tier in
                    Text(tier.label).tag(tier)
                }
            }
            .pickerStyle(.segmented)
            .disabled(packManager.isBusy)
        }
    }

    private var downloadAllButton: some View {
        let allInstalled = packManager.installedCount == HDPackID.allCases.count
        return Button {
            packManager.downloadAllPacks {
                viewModel.applyAppearanceTint()
            }
        } label: {
            HStack {
                Image(systemName: allInstalled ? "checkmark.seal.fill" : "icloud.and.arrow.down.fill")
                Text(allInstalled ? "All HD Packs Installed" : "Download All HD Packs")
                    .fontWeight(.semibold)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
        }
        .buttonStyle(.borderedProminent)
        .tint(allInstalled ? .green : Color(red: 0.85, green: 0.22, blue: 0.56))
        .disabled(packManager.isBusy || allInstalled)
    }

    private var packsList: some View {
        VStack(spacing: 12) {
            ForEach(HDPackID.allCases) { pack in
                packRow(pack)
            }
        }
    }

    private func packRow(_ pack: HDPackID) -> some View {
        let status = packManager.statuses[pack] ?? .notInstalled
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: pack.systemIcon)
                    .font(.title3)
                    .foregroundStyle(Color.pink)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(pack.title)
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(packManager.formattedPackSize(pack))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    Text(pack.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            switch status {
            case .notInstalled:
                Button {
                    packManager.downloadPack(pack) {
                        viewModel.applyAppearanceTint()
                    }
                } label: {
                    Label("Download Pack", systemImage: "arrow.down.circle")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.bordered)
                .disabled(packManager.isBusy)

            case .downloading(let progress):
                VStack(alignment: .leading, spacing: 4) {
                    ProgressView(value: progress)
                        .tint(.pink)
                    Text("Installing HD PBR maps… \(Int(progress * 100))%")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

            case .installed:
                HStack {
                    Label("Installed & Active", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                    Spacer()
                    Button("Remove", role: .destructive) {
                        packManager.removePack(pack) {
                            viewModel.applyAppearanceTint()
                        }
                    }
                    .font(.caption)
                    .disabled(packManager.isBusy)
                }

            case .failed(let msg):
                HStack {
                    Text(msg)
                        .font(.caption2)
                        .foregroundStyle(.red)
                    Spacer()
                    Button("Retry") {
                        packManager.downloadPack(pack) {
                            viewModel.applyAppearanceTint()
                        }
                    }
                    .font(.caption)
                }
            }
        }
        .padding(12)
        .background(Color.secondary.opacity(0.09))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var architectureNote: some View {
        Text("HD Packs bake & cache 1024px PBR normal and roughness maps directly on-device now, and automatically stream remote CDN / Apple On-Demand Resource bundles once hosted.")
            .font(.caption2)
            .foregroundStyle(.secondary)
    }
}
