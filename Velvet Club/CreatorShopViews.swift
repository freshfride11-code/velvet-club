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
                    if VelvetPackStore.flag("creator.showCharacterPicker", true) {
                        characterPicker
                    }
                    if VelvetPackStore.flag("creator.showBodySection", true) {
                        bodySection
                    }
                    if VelvetPackStore.flag("creator.showDressSection", true) {
                        dressSection
                    }
                    if VelvetPackStore.flag("creator.showSkinTones", true) {
                    swatchSection(
                        title: VelvetPackStore.text("text.creator.skinTone", "Skin tone"),
                        options: AppearanceCatalog.remoteSkinTones,
                        selectedID: draft.skinToneID,
                        lockedID: { _ in nil }
                    ) { draft.skinToneID = $0 }
                    }
                    if VelvetPackStore.flag("creator.showHairColours", true) {
                    swatchSection(
                        title: VelvetPackStore.text("text.creator.hairColour", "Hair colour"),
                        options: AppearanceCatalog.remoteHairColours,
                        selectedID: draft.hairColourID,
                        lockedID: { _ in nil }
                    ) { draft.hairColourID = $0 }
                    }
                    if VelvetPackStore.flag("creator.showHairstyles", true) {
                        hairstylePicker
                    }
                    if VelvetPackStore.flag("creator.showOutfitColourways", true) {
                    swatchSection(
                        title: VelvetPackStore.text("text.creator.outfitColourway", "Outfit colourway"),
                        options: AppearanceCatalog.outfitColourways,
                        selectedID: draft.outfitColourwayID,
                        lockedID: { option in
                            viewModel.isColourwayOwned(
                                kind: .outfit, colourwayID: option.id)
                                ? nil
                                : ShopCatalog.item(
                                    id: "outfit-\(option.id)").map {
                                        AppearanceCatalog.outfitPrice(
                                            id: option.id, bundled: $0.price)
                                    }
                        }
                    ) { draft.outfitColourwayID = $0 }
                    }
                    if VelvetPackStore.flag("creator.showShoeColours", true) {
                    swatchSection(
                        title: VelvetPackStore.text("text.creator.shoeColour", "Shoe colour"),
                        options: AppearanceCatalog.remoteShoeColours,
                        selectedID: draft.shoeColourID,
                        lockedID: { option in
                            viewModel.isColourwayOwned(
                                kind: .shoes, colourwayID: option.id)
                                ? nil
                                : ShopCatalog.item(
                                    id: "shoes-\(option.id)").map {
                                        AppearanceCatalog.shoePrice(
                                            id: option.id, bundled: $0.price)
                                    }
                        }
                    ) { draft.shoeColourID = $0 }
                    }
                    if !lockedMessage.isEmpty {
                        Text(lockedMessage)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Text(VelvetPackStore.text("text.creator.hairstyleNote", "One base hairstyle per character. Length and volume adjust the same hair."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle(VelvetPackStore.text("text.creator.title", "Creator"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(VelvetPackStore.text("text.common.close", "Close")) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(VelvetPackStore.text("text.creator.apply", "Apply")) {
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

    @MainActor private var bodySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(VelvetPackStore.text("text.creator.body", "Body")).font(.headline)
            HStack(spacing: 8) {
                Button(VelvetPackStore.text("text.creator.preset.hourglass", "Hourglass")) {
                    draft.hips = VelvetPackStore.number("creator.preset.hourglass.hips", 1.22); draft.waist = VelvetPackStore.number("creator.preset.hourglass.waist", 0.82)
                    draft.bust = VelvetPackStore.number("creator.preset.hourglass.bust", 1.12); draft.shoulders = VelvetPackStore.number("creator.preset.hourglass.shoulders", 0.96)
                    draft.muscle = VelvetPackStore.number("creator.preset.hourglass.muscle", 1.0)
                }
                Button(VelvetPackStore.text("text.creator.preset.athletic", "Athletic")) {
                    draft.hips = VelvetPackStore.number("creator.preset.athletic.hips", 0.98); draft.waist = VelvetPackStore.number("creator.preset.athletic.waist", 0.92)
                    draft.bust = VelvetPackStore.number("creator.preset.athletic.bust", 0.98); draft.shoulders = VelvetPackStore.number("creator.preset.athletic.shoulders", 1.12)
                    draft.muscle = VelvetPackStore.number("creator.preset.athletic.muscle", 1.10)
                }
                Button(VelvetPackStore.text("text.creator.preset.slender", "Slender")) {
                    draft.hips = VelvetPackStore.number("creator.preset.slender.hips", 0.90); draft.waist = VelvetPackStore.number("creator.preset.slender.waist", 0.88)
                    draft.bust = VelvetPackStore.number("creator.preset.slender.bust", 0.90); draft.shoulders = VelvetPackStore.number("creator.preset.slender.shoulders", 0.92)
                    draft.muscle = VelvetPackStore.number("creator.preset.slender.muscle", 0.95)
                }
                Button(VelvetPackStore.text("text.creator.preset.reset", "Reset")) {
                    draft.hips = VelvetPackStore.number("creator.preset.reset.hips", 1); draft.waist = VelvetPackStore.number("creator.preset.reset.waist", 1); draft.bust = VelvetPackStore.number("creator.preset.reset.bust", 1)
                    draft.shoulders = VelvetPackStore.number("creator.preset.reset.shoulders", 1); draft.muscle = VelvetPackStore.number("creator.preset.reset.muscle", 1)
                    draft.height = VelvetPackStore.number("creator.preset.reset.height", 1)
                }
            }
            .buttonStyle(.bordered)
            bodySlider(VelvetPackStore.text("text.creator.hips", "Hips"), $draft.hips)
            bodySlider(VelvetPackStore.text("text.creator.waist", "Waist"), $draft.waist)
            bodySlider(draft.gender == .female
                        ? VelvetPackStore.text("text.creator.bust", "Bust")
                        : VelvetPackStore.text("text.creator.chest", "Chest"),
                       $draft.bust)
            bodySlider(VelvetPackStore.text("text.creator.shoulders", "Shoulders"), $draft.shoulders)
            bodySlider(VelvetPackStore.text("text.creator.muscle", "Muscle"), $draft.muscle)
            bodySlider(VelvetPackStore.text("text.creator.height", "Height"), $draft.height)
        }
    }

    @MainActor
    private func bodySlider(
        _ title: String, _ value: Binding<Double>
    ) -> some View {
        HStack {
            Text(title).frame(width: 86, alignment: .leading)
            Slider(value: value, in: VelvetPackStore.number("creator.bodySliderMin", 0.82)...VelvetPackStore.number("creator.bodySliderMax", 1.30))
            Text(String(format: "%.2f", value.wrappedValue))
                .font(.caption.monospacedDigit())
                .frame(width: 38)
        }
    }

    @MainActor private var dressSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(draft.gender == .female
                 ? VelvetPackStore.text("text.creator.shortBlackDress", "Short black dress")
                 : VelvetPackStore.text("text.creator.outfitStyle", "Outfit style"))
                .font(.headline)
            Picker(VelvetPackStore.text("text.creator.dressStyle", "Dress style"), selection: $draft.dressStyleID) {
                ForEach(AppearanceCatalog.remoteDressStyles.indices,
                        id: \.self) { index in
                    let style = AppearanceCatalog.remoteDressStyles[index]
                    Text(style.label).tag(style.id)
                }
            }
            .pickerStyle(.menu)
            if draft.gender == .female {
                Text(VelvetPackStore.text("text.creator.dressNote", "Wearing a short black dress. Pick a silhouette, then an outfit colourway below to change the colour."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @MainActor private var characterPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(VelvetPackStore.text("text.creator.character", "Character"))
                .font(.headline)
            Picker(VelvetPackStore.text("text.creator.character", "Character"), selection: $draft.gender) {
                Text(VelvetPackStore.text("text.creator.female", "Female")).tag(PlayerGender.female)
                Text(VelvetPackStore.text("text.creator.male", "Male")).tag(PlayerGender.male)
            }
            .pickerStyle(.segmented)
        }
    }

    @MainActor private var hairstylePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(VelvetPackStore.text("text.creator.hairstyle", "Hairstyle"))
                .font(.headline)
            Picker(VelvetPackStore.text("text.creator.hairstyle", "Hairstyle"), selection: $draft.hairstyleID) {
                ForEach(AppearanceCatalog.remoteHairstyles) { style in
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
    @MainActor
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
                                    "\(option.label) \(VelvetPackStore.text("text.creator.lockedSuffix", "is locked. Buy it in the Shop for")) \(price) \(VelvetPackStore.text("text.hud.coins", "coins"))."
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

    @MainActor
    private func swatch(option: ColourOption, selected: Bool,
                        price: Int?,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack {
                    Circle()
                        .fill(option.swiftUIColor)
                        .frame(width: CGFloat(VelvetPackStore.number("creator.swatchSize", 44)), height: CGFloat(VelvetPackStore.number("creator.swatchSize", 44)))
                        .overlay(
                            Circle().stroke(
                                selected ? Color.primary
                                    : Color.secondary.opacity(0.4),
                                lineWidth: selected ? 3 : 1))
                    if price != nil {
                        Image(systemName: VelvetPackStore.text("text.creator.icon.locked", "lock.fill"))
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
            .frame(width: CGFloat(VelvetPackStore.number("creator.swatchCellWidth", 56)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            price.map { "\(option.label), \(VelvetPackStore.text("text.creator.locked", "locked")), \($0) \(VelvetPackStore.text("text.hud.coins", "coins"))" }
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
                        Text(VelvetPackStore.text("text.hud.wallet", "Wallet"))
                        Spacer()
                        Text("\(viewModel.coins) \(VelvetPackStore.text("text.hud.coins", "coins"))")
                            .fontWeight(.semibold)
                    }
                    if !message.isEmpty {
                        Text(message)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                ForEach(VelvetPackStore.list(
                    "shop.sections", ["outfit", "shoes", "rings"]),
                    id: \.self) { section in
                    switch section {
                    case "outfit":
                        if VelvetPackStore.flag("shop.showOutfitSection", true) {
                            shopSection(title: VelvetPackStore.text("text.shop.outfitSection", "Outfit colourways"), kind: .outfit)
                        }
                    case "shoes":
                        if VelvetPackStore.flag("shop.showShoesSection", true) {
                            shopSection(title: VelvetPackStore.text("text.shop.shoesSection", "Shoes"), kind: .shoes)
                        }
                    case "rings":
                        if VelvetPackStore.flag("shop.showRingsSection", true) {
                            shopSection(title: VelvetPackStore.text("text.shop.ringsSection", "Rings"), kind: .ring)
                        }
                    default:
                        EmptyView()
                    }
                }
            }
            .navigationTitle(VelvetPackStore.text("text.shop.title", "Boutique"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(VelvetPackStore.text("text.common.done", "Done")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @MainActor
    private func shopSection(title: String,
                             kind: ShopItemKind) -> some View {
        Section(title) {
            ForEach(ShopCatalog.items(ofKind: kind).filter {
                VelvetPackStore.flag("shop.\($0.id).visible", true)
            }) { item in
                shopRow(item)
            }
            // Pack-only shop items for this section, shown
            // with their remote label and price. Buying
            // still needs a bundled catalogue entry, so
            // these render as display rows until then.
            ForEach(VelvetPackStore.config.shopItems.filter { def in
                def.id.hasPrefix(kind.rawValue + "-")
                    && ShopCatalog.item(id: def.id) == nil
                    && VelvetPackStore.flag("shop.\(def.id).visible", true)
            }) { def in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(def.label.isEmpty ? def.id : def.label)
                        if def.gemsPrice > 0 {
                            Text("\(def.gemsPrice) \(VelvetPackStore.text("text.shop.gems", "gems"))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Text("\(def.price)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @MainActor
    private func shopRow(_ item: ShopItem) -> some View {
        let remoteDef = VelvetPackStore.config.shopItems
            .first { $0.id == item.id }
        let itemPrice = VelvetPackStore.price(
            "shop.\(item.id).price",
            VelvetPackStore.price(item.id, item.price))
        let defLabel = remoteDef.flatMap {
            $0.label.isEmpty ? nil : $0.label
        }
        let itemName = VelvetPackStore.text(
            "text.shop.\(item.id).name", defLabel ?? item.name)
        return HStack(spacing: 12) {
            swatchDot(for: item)
            VStack(alignment: .leading, spacing: 2) {
                Text(itemName)
                Text(VelvetPackStore.text("text.shop.\(item.id).detail", item.detail))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if viewModel.isEquipped(item) {
                Text(VelvetPackStore.text("text.shop.equipped", "Equipped"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            } else if viewModel.isOwned(item.id) {
                Button(VelvetPackStore.text("text.shop.equip", "Equip")) {
                    if viewModel.equipItem(item) {
                        message = "\(VelvetPackStore.text("text.shop.equipped", "Equipped")) \(itemName)."
                    }
                }
                .buttonStyle(.bordered)
            } else {
                Button("\(VelvetPackStore.text("text.shop.buy", "Buy")) \(itemPrice)") {
                    message = viewModel.buyItem(item)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    /// Colour dot for outfit and shoe items, ring icon
    /// for rings.
    @MainActor
    @ViewBuilder
    private func swatchDot(for item: ShopItem) -> some View {
        if item.kind == .ring {
            Image(systemName: VelvetPackStore.text("text.shop.icon.ring", "circle.circle"))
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

    @MainActor
    private func colourOption(kind: ShopItemKind,
                              id: String) -> ColourOption? {
        switch kind {
        case .outfit:
            return AppearanceCatalog.outfitColourways
                .first { $0.id == id }
        case .shoes:
            return AppearanceCatalog.remoteShoeColours.first { $0.id == id }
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
                        Text(VelvetPackStore.text("text.wallet.balance", "Balance"))
                        Spacer()
                        Text("\(viewModel.coins) \(VelvetPackStore.text("text.hud.coins", "coins"))")
                            .font(.title3.weight(.bold))
                    }
                    Text(VelvetPackStore.text("text.wallet.intro", "Earn coins from jobs at the DJ stage, the bar and the VIP tables. Spend them in the Boutique."))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Section(VelvetPackStore.text("text.wallet.recentActivity", "Recent activity")) {
                    if viewModel.transactions.isEmpty {
                        Text(VelvetPackStore.text("text.wallet.noActivity", "No activity yet."))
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
                Section(VelvetPackStore.text("text.wallet.jobs", "Jobs")) {
                    ForEach(JobKind.allCases) { kind in
                        let record = viewModel.progress(for: kind)
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(kind.title)
                                Text("\(kind.zoneLabel). \(record.completions) \(VelvetPackStore.text("text.wallet.done", "done")), \(record.totalEarned) \(VelvetPackStore.text("text.wallet.coinsEarned", "coins earned")).")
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
            .navigationTitle(VelvetPackStore.text("text.hud.wallet", "Wallet"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(VelvetPackStore.text("text.common.done", "Done")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @MainActor
    private func cooldownText(for kind: JobKind) -> String {
        let remaining = viewModel.jobCooldownRemaining(kind)
        if remaining <= 0 {
            return VelvetPackStore.text("text.wallet.ready", "Ready")
        }
        return "\(VelvetPackStore.text("text.wallet.wait", "Wait")) \(Int(remaining.rounded()))s"
    }
}
