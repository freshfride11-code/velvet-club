//
//  CreatorShopViews.swift
//  Velvet Club
//
//  Creator, boutique shop and wallet sheets.
//
//  Creator edits a draft look. Changes preview live on
//  the player, who turns on the spot above the sheet.
//  Apply saves. Close, or swiping the sheet away, puts
//  the saved look back. Outfit and shoe colourways the
//  player does not own show a lock and price; they are
//  bought in the shop, then worn from here or equipped
//  in the shop.
//
//  Shop buys with wallet coins and equips on purchase.
//  Rings are inventory for a later proposal; equipping
//  one records which ring is carried.
//

import SwiftUI

// MARK: - Creator

struct CreatorSheetView: View {
    @ObservedObject var viewModel: GameViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft: PlayerAppearance
    @State private var saved: PlayerAppearance
    @State private var applied = false
    @State private var lockedMessage = ""
    var onApply: (() -> Void)? = nil

    init(viewModel: GameViewModel,
         onApply: (() -> Void)? = nil) {
        self.viewModel = viewModel
        self.onApply = onApply
        _draft = State(initialValue: viewModel.appearance)
        _saved = State(initialValue: viewModel.appearance)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    characterPicker
                    bodyPresetSection
                    shortBlackDressSection
                    if draft.blackDressID != "none" {
                        swatchSection(
                            title: "Black dress shade",
                            options: AppearanceCatalog.blackShades,
                            selectedID: draft.blackShadeID,
                            lockedID: { _ in nil }
                        ) { draft.blackShadeID = $0 }
                    }
                    swatchSection(
                        title: "Skin tone",
                        options: AppearanceCatalog.skinTones,
                        selectedID: draft.skinToneID,
                        lockedID: { _ in nil }
                    ) { draft.skinToneID = $0 }
                    swatchSection(
                        title: "Hair colour",
                        options: AppearanceCatalog.hairColours,
                        selectedID: draft.hairColourID,
                        lockedID: { _ in nil }
                    ) { draft.hairColourID = $0 }
                    hairstylePicker
                    swatchSection(
                        title: "Outfit colourway",
                        options: AppearanceCatalog.outfitColourways,
                        selectedID: draft.outfitColourwayID,
                        lockedID: { option in
                            viewModel.isColourwayOwned(
                                kind: .outfit, colourwayID: option.id)
                                ? nil
                                : ShopCatalog.item(
                                    id: "outfit-\(option.id)")?.price
                        }
                    ) {
                        draft.blackDressID = "none"
                        draft.outfitColourwayID = $0
                    }
                    swatchSection(
                        title: "Shoe colour",
                        options: AppearanceCatalog.shoeColours,
                        selectedID: draft.shoeColourID,
                        lockedID: { option in
                            viewModel.isColourwayOwned(
                                kind: .shoes, colourwayID: option.id)
                                ? nil
                                : ShopCatalog.item(
                                    id: "shoes-\(option.id)")?.price
                        }
                    ) { draft.shoeColourID = $0 }
                    if !lockedMessage.isEmpty {
                        Text(lockedMessage)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Text("Adult proportions & short black dresses apply live PBR fabric finishes.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle("Creator")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Apply") {
                        applied = true
                        viewModel.applyAppearance(draft)
                        saved = draft
                        onApply?()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { viewModel.setPreviewMode(true) }
        .onDisappear {
            viewModel.setPreviewMode(false)
            if !applied {
                viewModel.revertAppearance(to: saved)
            }
        }
        .onChange(of: draft) { _, newDraft in
            lockedMessage = ""
            viewModel.previewAppearance(newDraft)
        }
    }

    private var bodySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Body").font(.headline)
            HStack(spacing: 8) {
                Button("Hourglass") {
                    draft.hips = 1.22; draft.waist = 0.82
                    draft.bust = 1.12; draft.shoulders = 0.96
                    draft.muscle = 1.0
                }
                Button("Athletic") {
                    draft.hips = 0.98; draft.waist = 0.92
                    draft.bust = 0.98; draft.shoulders = 1.12
                    draft.muscle = 1.10
                }
                Button("Slender") {
                    draft.hips = 0.90; draft.waist = 0.88
                    draft.bust = 0.90; draft.shoulders = 0.92
                    draft.muscle = 0.95
                }
                Button("Reset") {
                    draft.hips = 1; draft.waist = 1; draft.bust = 1
                    draft.shoulders = 1; draft.muscle = 1
                    draft.height = 1
                }
            }
            .buttonStyle(.bordered)
            bodySlider("Hips", $draft.hips)
            bodySlider("Waist", $draft.waist)
            bodySlider(draft.gender == .female ? "Bust" : "Chest",
                       $draft.bust)
            bodySlider("Shoulders", $draft.shoulders)
            bodySlider("Muscle", $draft.muscle)
            bodySlider("Height", $draft.height)
        }
    }

    private func bodySlider(
        _ title: String, _ value: Binding<Double>
    ) -> some View {
        HStack {
            Text(title).frame(width: 86, alignment: .leading)
            Slider(value: value, in: 0.82...1.30)
            Text(String(format: "%.2f", value.wrappedValue))
                .font(.caption.monospacedDigit())
                .frame(width: 38)
        }
    }

    private var dressSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(draft.gender == .female
                 ? "Short black dress" : "Outfit style")
                .font(.headline)
            Picker("Dress style", selection: $draft.dressStyleID) {
                ForEach(AppearanceCatalog.dressStyles.indices,
                        id: \.self) { index in
                    let style = AppearanceCatalog.dressStyles[index]
                    Text(style.label).tag(style.id)
                }
            }
            .pickerStyle(.menu)
            if draft.gender == .female {
                Text("Wearing a short black dress. Pick a silhouette, then an outfit colourway below to change the colour.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var characterPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Character")
                .font(.headline)
            Picker("Character", selection: $draft.gender) {
                Text("Female").tag(PlayerGender.female)
                Text("Male").tag(PlayerGender.male)
            }
            .pickerStyle(.segmented)
        }
    }

    private var bodyPresetSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Body & Proportions")
                    .font(.headline)
                Spacer()
                Text(draft.bodyPreset.label)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(AppearanceCatalog.bodyPresets) { preset in
                        let active = draft.bodyPresetID == preset.id
                        Button {
                            draft.bodyPresetID = preset.id
                            draft.hipWidth = preset.hipWidth
                            draft.waistWidth = preset.waistWidth
                            draft.heightScale = preset.heightScale
                        } label: {
                            Text(preset.label)
                                .font(.caption.weight(active ? .bold : .medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(active ? Color.pink.opacity(0.25) : Color.secondary.opacity(0.14))
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(active ? Color.pink : Color.clear, lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            VStack(spacing: 6) {
                HStack {
                    Text("Hips").font(.caption).frame(width: 50, alignment: .leading)
                    Slider(value: $draft.hipWidth, in: 0.85...1.30)
                    Text(String(format: "%.0f%%", draft.hipWidth * 100)).font(.caption2).frame(width: 38)
                }
                HStack {
                    Text("Waist").font(.caption).frame(width: 50, alignment: .leading)
                    Slider(value: $draft.waistWidth, in: 0.72...1.18)
                    Text(String(format: "%.0f%%", draft.waistWidth * 100)).font(.caption2).frame(width: 38)
                }
                HStack {
                    Text("Height").font(.caption).frame(width: 50, alignment: .leading)
                    Slider(value: $draft.heightScale, in: 0.90...1.12)
                    Text(String(format: "%.0f%%", draft.heightScale * 100)).font(.caption2).frame(width: 38)
                }
            }
        }
    }

    private var shortBlackDressSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Short Black Dresses")
                    .font(.headline)
                Spacer()
                Text(draft.blackDress?.label ?? "Off")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    let noneActive = draft.blackDressID == "none"
                    Button {
                        draft.blackDressID = "none"
                    } label: {
                        Text("Standard")
                            .font(.caption.weight(noneActive ? .bold : .medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(noneActive ? Color.primary.opacity(0.18) : Color.secondary.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)

                    ForEach(AppearanceCatalog.shortBlackDresses) { dress in
                        let active = draft.blackDressID == dress.id
                        Button {
                            draft.blackDressID = dress.id
                            draft.blackShadeID = dress.defaultShadeID
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(dress.label)
                                    .font(.caption.weight(active ? .bold : .semibold))
                                Text(dress.silhouette)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(active ? Color.black.opacity(0.85) : Color.secondary.opacity(0.14))
                            .foregroundStyle(active ? Color.white : Color.primary)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(active ? Color.pink : Color.clear, lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var hairstylePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Hairstyle")
                .font(.headline)
            Picker("Hairstyle", selection: $draft.hairstyleID) {
                ForEach(AppearanceCatalog.hairstyles) { style in
                    Text(style.label).tag(style.id)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    /// Row of colour swatches with labels under the
    /// selected one. Locked options show a lock and the
    /// shop price, and tapping one explains instead of
    /// applying it.
    private func swatchSection(
        title: String,
        options: [ColourOption],
        selectedID: String,
        lockedID: @escaping (ColourOption) -> Int?,
        pick: @escaping (String) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.headline)
                Spacer()
                Text(options.first { $0.id == selectedID }?.label ?? "")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(options) { option in
                        swatch(option: option,
                               selected: option.id == selectedID,
                               price: lockedID(option)) {
                            if let price = lockedID(option) {
                                lockedMessage =
                                    "\(option.label) is locked. Buy it in the Shop for \(price) coins."
                            } else {
                                pick(option.id)
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func swatch(option: ColourOption, selected: Bool,
                        price: Int?,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack {
                    Circle()
                        .fill(option.swiftUIColor)
                        .frame(width: 44, height: 44)
                        .overlay(
                            Circle().stroke(
                                selected ? Color.primary
                                    : Color.secondary.opacity(0.4),
                                lineWidth: selected ? 3 : 1))
                    if price != nil {
                        Image(systemName: "lock.fill")
                            .font(.caption)
                            .foregroundStyle(.white)
                            .shadow(radius: 2)
                    }
                }
                Text(price.map { "\($0)" } ?? option.label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(width: 56)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            price.map { "\(option.label), locked, \($0) coins" }
                ?? option.label)
    }
}

// MARK: - Shop

struct ShopSheetView: View {
    @ObservedObject var viewModel: GameViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var message = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Text("Wallet")
                        Spacer()
                        Text("\(viewModel.coins) coins")
                            .fontWeight(.semibold)
                    }
                    if !message.isEmpty {
                        Text(message)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                shopSection(title: "Outfit colourways", kind: .outfit)
                shopSection(title: "Shoes", kind: .shoes)
                shopSection(title: "Rings", kind: .ring)
            }
            .navigationTitle("Boutique")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func shopSection(title: String,
                             kind: ShopItemKind) -> some View {
        Section(title) {
            ForEach(ShopCatalog.items(ofKind: kind)) { item in
                shopRow(item)
            }
        }
    }

    private func shopRow(_ item: ShopItem) -> some View {
        HStack(spacing: 12) {
            swatchDot(for: item)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                Text(item.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if viewModel.isEquipped(item) {
                Text("Equipped")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            } else if viewModel.isOwned(item.id) {
                Button("Equip") {
                    if viewModel.equipItem(item) {
                        message = "Equipped \(item.name)."
                    }
                }
                .buttonStyle(.bordered)
            } else {
                Button("Buy \(item.price)") {
                    message = viewModel.buyItem(item)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    /// Colour dot for outfit and shoe items, ring icon
    /// for rings.
    @ViewBuilder
    private func swatchDot(for item: ShopItem) -> some View {
        if item.kind == .ring {
            Image(systemName: "circle.circle")
                .font(.title3)
                .frame(width: 30, height: 30)
        } else if let colourwayID = item.colourwayID,
                  let option = colourOption(kind: item.kind,
                                            id: colourwayID) {
            Circle()
                .fill(option.swiftUIColor)
                .frame(width: 30, height: 30)
                .overlay(Circle().stroke(
                    Color.secondary.opacity(0.4), lineWidth: 1))
        }
    }

    private func colourOption(kind: ShopItemKind,
                              id: String) -> ColourOption? {
        switch kind {
        case .outfit:
            return AppearanceCatalog.outfitColourways
                .first { $0.id == id }
        case .shoes:
            return AppearanceCatalog.shoeColours.first { $0.id == id }
        case .ring:
            return nil
        }
    }
}

// MARK: - Wallet

struct WalletSheetView: View {
    @ObservedObject var viewModel: GameViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        Text("Balance")
                        Spacer()
                        Text("\(viewModel.coins) coins")
                            .font(.title3.weight(.bold))
                    }
                    Text("Earn coins from jobs at the DJ stage, the bar and the VIP tables. Spend them in the Boutique.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Section("Recent activity") {
                    if viewModel.transactions.isEmpty {
                        Text("No activity yet.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(viewModel.transactions) { transaction in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(transaction.label)
                                Text(transaction.date.formatted(
                                    date: .abbreviated,
                                    time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(transaction.amount >= 0
                                 ? "+\(transaction.amount)"
                                 : "\(transaction.amount)")
                                .fontWeight(.semibold)
                                .foregroundStyle(
                                    transaction.amount >= 0
                                        ? Color.green : Color.primary)
                        }
                    }
                }
                Section("Jobs") {
                    ForEach(JobKind.allCases) { kind in
                        let record = viewModel.progress(for: kind)
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kind.title)
                                Text("\(kind.zoneLabel). \(record.completions) done, \(record.totalEarned) coins earned.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(cooldownText(for: kind))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .navigationTitle("Wallet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func cooldownText(for kind: JobKind) -> String {
        let remaining = viewModel.jobCooldownRemaining(kind)
        if remaining <= 0 { return "Ready" }
        return "Wait \(Int(remaining.rounded()))s"
    }
}
