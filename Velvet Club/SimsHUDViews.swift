//
//  SimsHUDViews.swift
//  Velvet Club
//
//  Sims-style HUD widgets and Build/Buy sheet:
//  - Collapsible Mood Gem + 4-bar Needs readout (Energy, Mood, Social, Hunger)
//  - Proximity NPC Quick-Interact bar (Chat, Compliment, Flirt, Dance, Gift)
//  - Apartment Build/Buy catalog sheet for The Residence
//

import SwiftUI

/// Collapsible Sims-style Mood Gem + Needs panel tucked
/// cleanly under the top-left status bar.
struct SimsNeedsWidget: View {
    @ObservedObject var viewModel: GameViewModel
    @State private var expanded = false

    var body: some View {
        if VelvetPackStore.flag("hud.showNeedsWidget", true) {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeOut(duration: VelvetPackStore.number("hud.needsAnimationDuration", 0.16))) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: VelvetPackStore.text("text.hud.icon.moodGem", "diamond.fill"))
                        .font(.system(size: CGFloat(VelvetPackStore.number("hud.needsIconSize", 11)), weight: .bold))
                        .foregroundStyle(viewModel.simsMoodState.color)
                    Text(viewModel.simsMoodState.rawValue.uppercased())
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .tracking(0.7)
                        .foregroundStyle(.white)
                    Image(systemName: expanded ? VelvetPackStore.text("text.hud.icon.collapse", "chevron.up") : VelvetPackStore.text("text.hud.icon.expand", "chevron.down"))
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.6))
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(HUDTheme.panelFill)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(viewModel.simsMoodState.color.opacity(0.5), lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.45), radius: 4, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(VelvetPackStore.text("text.hud.mood", "Mood")) \(viewModel.simsMoodState.rawValue)")

            if expanded {
                VStack(alignment: .leading, spacing: 7) {
                    if VelvetPackStore.flag("hud.needs.energy", true) {
                        needRow(VelvetPackStore.text("text.hud.need.energy", "Energy"), value: viewModel.energy, icon: VelvetPackStore.text("text.hud.icon.need.energy", "bolt.fill"))
                    }
                    if VelvetPackStore.flag("hud.needs.mood", true) {
                        needRow(VelvetPackStore.text("text.hud.need.mood", "Mood"), value: viewModel.mood, icon: VelvetPackStore.text("text.hud.icon.need.mood", "face.smiling.fill"))
                    }
                    if VelvetPackStore.flag("hud.needs.social", true) {
                        needRow(VelvetPackStore.text("text.hud.need.social", "Social"), value: viewModel.socialNeed, icon: VelvetPackStore.text("text.hud.icon.need.social", "person.2.fill"))
                    }
                    if VelvetPackStore.flag("hud.needs.hunger", true) {
                        needRow(VelvetPackStore.text("text.hud.need.hunger", "Hunger"), value: viewModel.hungerNeed, icon: VelvetPackStore.text("text.hud.icon.need.hunger", "fork.knife"))
                    }

                    Divider()
                        .background(Color.white.opacity(0.12))

                    Text(viewModel.simsMoodState.perkSummary)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(viewModel.simsMoodState.color)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(width: CGFloat(VelvetPackStore.number("hud.needsPanelWidth", 192)))
                .background(HUDTheme.panelFill)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(HUDTheme.borderGold, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.55), radius: 8, y: 3)
            }
        }
        }
    }

    @MainActor
    private func needRow(_ label: String, value: Int, icon: String) -> some View {
        let clamped = min(100, max(0, value))
        let barColor: Color = Double(clamped) >= VelvetPackStore.number("hud.needsGoodThreshold", 60)
            ? HUDTheme.uiColor("hud.needsGood", [0.30, 0.84, 0.50])
            : Double(clamped) >= VelvetPackStore.number("hud.needsWarnThreshold", 30)
                ? HUDTheme.gold
                : HUDTheme.uiColor("hud.needsLow", [0.94, 0.32, 0.36])

        return HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(barColor)
                .frame(width: 14)
            Text(label)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(0.88))
                .frame(width: 44, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(Color.white.opacity(0.12))
                    RoundedRectangle(cornerRadius: 3)
                        .fill(barColor)
                        .frame(width: geo.size.width * CGFloat(clamped) / 100.0)
                }
            }
            .frame(height: CGFloat(VelvetPackStore.number("hud.needsBarHeight", 6)))
            Text("\(clamped)")
                .font(.system(size: 10, weight: .bold, design: .rounded)
                    .monospacedDigit())
                .foregroundStyle(.white.opacity(0.75))
                .frame(width: 24, alignment: .trailing)
        }
    }
}

/// Sims-style quick social bar shown when close to an NPC.
struct SimsNPCQuickBar: View {
    @ObservedObject var viewModel: GameViewModel
    @Binding var expanded: Bool
    var onOpenChat: () -> Void

    var body: some View {
        if VelvetPackStore.flag("hud.showQuickBar", true),
           viewModel.hasCloseNPC && !viewModel.isDriving {
            VStack(alignment: .trailing, spacing: 6) {
                if expanded {
                    HStack(spacing: 6) {
                        if VelvetPackStore.flag("hud.quick.chat", true) {
                        quickButton(title: VelvetPackStore.text("text.hud.quick.chat", "Chat"), symbol: VelvetPackStore.text("text.hud.icon.quick.chat", "bubble.left.fill"), accent: HUDTheme.gold) {
                            expanded = false
                            onOpenChat()
                        }
                        }
                        ForEach(SimsQuickSocialAction.allCases.filter {
                            VelvetPackStore.flag("hud.quick.\($0.rawValue)", true)
                        }) { action in
                            quickButton(
                                title: VelvetPackStore.text("text.hud.quick.\(action.rawValue)", action.title),
                                symbol: VelvetPackStore.text("text.hud.icon.quick.\(action.rawValue)", action.symbol),
                                accent: action == .flirt ? HUDTheme.rose : HUDTheme.gold
                            ) {
                                viewModel.performQuickSocial(action)
                                expanded = false
                            }
                        }
                    }
                    .padding(6)
                    .background(HUDTheme.panelFill)
                    .clipShape(RoundedRectangle(cornerRadius: 11))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11)
                            .stroke(HUDTheme.borderGold, lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.6), radius: 8, y: 3)
                }

                Button {
                    withAnimation(.easeOut(duration: VelvetPackStore.number("hud.quickAnimationDuration", 0.16))) {
                        expanded.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(HUDTheme.rose)
                            .frame(width: 7, height: 7)
                        Text(expanded
                             ? "\(VelvetPackStore.text("text.hud.quick.close", "Close")) \(viewModel.nearestNPCName)"
                             : "\(VelvetPackStore.text("text.hud.quick.interact", "Interact")): \(viewModel.nearestNPCName)")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: CGFloat(VelvetPackStore.number("hud.quickButtonHeight", 36)))
                    .background(HUDTheme.panelFill)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9)
                            .stroke(HUDTheme.rose.opacity(0.75), lineWidth: 1.25)
                    )
                    .shadow(color: .black.opacity(0.55), radius: 6, y: 2)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @MainActor
    private func quickButton(
        title: String,
        symbol: String,
        accent: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(accent)
                Text(title)
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .frame(minWidth: CGFloat(VelvetPackStore.number("hud.quickActionMinWidth", 52)), minHeight: CGFloat(VelvetPackStore.number("hud.quickActionMinHeight", 42)))
            .padding(.horizontal, 4)
            .background(HUDTheme.surfaceFill)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }
}

/// Apartment Build/Buy sheet for The Residence.
struct ApartmentDecorSheet: View {
    @ObservedObject var viewModel: GameViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(VelvetPackStore.text("text.decor.eyebrow", "THE RESIDENCE"))
                                .font(.system(size: 11, weight: .heavy, design: .rounded))
                                .tracking(1.2)
                                .foregroundStyle(HUDTheme.gold)
                            Text(VelvetPackStore.text("text.decor.title", "Build & Buy Studio"))
                                .font(.title2.weight(.bold))
                                .foregroundStyle(.white)
                        }
                        Spacer()
                        HStack(spacing: 5) {
                            Image(systemName: VelvetPackStore.text("text.hud.icon.coins", "dollarsign.circle.fill"))
                                .foregroundStyle(HUDTheme.gold)
                            Text("\(viewModel.coins)")
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(HUDTheme.surfaceFill)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    }

                    Text(VelvetPackStore.text("text.decor.intro", "Buy and place luxury furniture directly into your apartment. Items stay saved across visits."))
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.72))

                    ForEach(ApartmentDecorCatalog.all.filter {
                        VelvetPackStore.flag("decor.\($0.id).visible", true)
                    }) { item in
                        let owned = viewModel.ownedDecorIDs.contains(item.id)
                        let placed = viewModel.placedDecorIDs.contains(item.id)
                        let itemPrice = VelvetPackStore.price(
                            "decor.\(item.id).price",
                            VelvetPackStore.price(item.id, item.price))

                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(VelvetPackStore.text("text.decor.\(item.id).name", item.name))
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.white)
                                    Text(VelvetPackStore.text("text.decor.\(item.id).category", item.category).uppercased())
                                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                                        .foregroundStyle(HUDTheme.gold)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(HUDTheme.gold.opacity(0.14))
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                }
                                Text(VelvetPackStore.text("text.decor.\(item.id).detail", item.detail))
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(VelvetPackStore.number("decor.detailOpacity", 0.7)))
                            }
                            Spacer()
                            if owned {
                                Button(placed ? VelvetPackStore.text("text.decor.store", "Store") : VelvetPackStore.text("text.decor.place", "Place")) {
                                    viewModel.toggleApartmentDecor(item)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(placed ? Color.gray : HUDTheme.gold)
                            } else {
                                Button("\(VelvetPackStore.text("text.decor.buy", "Buy")) \(itemPrice)") {
                                    viewModel.buyAndPlaceApartmentDecor(item)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(HUDTheme.rose)
                                .disabled(viewModel.coins < itemPrice)
                            }
                        }
                        .padding(12)
                        .background(HUDTheme.surfaceFill)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(placed ? HUDTheme.borderGold : HUDTheme.border, lineWidth: 1)
                        )
                    }
                }
                .padding(18)
            }
            .background(
                LinearGradient(
                    colors: [HUDTheme.uiColor("decor.sheetGradientTop", [0.05, 0.04, 0.09]),
                             HUDTheme.uiColor("decor.sheetGradientBottom", [0.12, 0.05, 0.14])],
                    startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(VelvetPackStore.text("text.common.done", "Done")) { dismiss() }
                        .foregroundStyle(HUDTheme.gold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Spring-animated iOS emotion popup with bouncy emoji
/// burst and active gameplay perk line.
struct SimsEmotionPopupView: View {
    let banner: SimsEmotionBanner
    @State private var appeared = false

    var body: some View {
        ZStack {
            // Subtle floating accent emojis bursting outward.
            ForEach(0..<max(0, Int(VelvetPackStore.number("hud.emotionBurstCount", 4))), id: \.self) { index in
                let angle = Double(index) * 90.0 + 45.0
                let rad = angle * .pi / 180.0
                Text(banner.mood.emoji)
                    .font(.system(size: 16))
                    .offset(
                        x: appeared ? CGFloat(cos(rad) * 56) : 0,
                        y: appeared ? CGFloat(sin(rad) * 28 - 18) : 0
                    )
                    .opacity(appeared ? 0 : 0.95)
                    .scaleEffect(appeared ? 1.25 : 0.4)
                    .animation(.easeOut(duration: VelvetPackStore.number("hud.emotionBurstDuration", 0.9)), value: appeared)
            }

            HStack(spacing: 12) {
                Text(banner.mood.emoji)
                    .font(.system(size: CGFloat(VelvetPackStore.number("hud.emotionEmojiSize", 32))))
                    .scaleEffect(appeared ? 1.0 : 0.35)
                    .animation(
                        .spring(response: 0.38, dampingFraction: 0.52),
                        value: appeared)

                VStack(alignment: .leading, spacing: 2) {
                    Text(banner.headline)
                        .font(.system(size: 14, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                    Text(banner.subtitle)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(banner.mood.color)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(HUDTheme.panelFill)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(banner.mood.color.opacity(0.85), lineWidth: 1.5)
            )
            .shadow(color: banner.mood.color.opacity(0.35), radius: 14, y: 4)
            .scaleEffect(appeared ? 1.0 : 0.82)
            .opacity(appeared ? 1.0 : 0.0)
            .animation(
                .spring(response: 0.34, dampingFraction: 0.68),
                value: appeared)
        }
        .onAppear {
            appeared = true
        }
        .allowsHitTesting(false)
    }
}

/// Live NPC speech bubble shown when walking up to an NPC
/// or after a quick social interaction. Tapping opens Chat.
struct NPCSpeechBubbleView: View {
    let bubble: NPCSpeechBubble
    var onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(HUDTheme.rose)
                        .frame(width: 7, height: 7)
                    Text(bubble.npcName.uppercased())
                        .font(.system(size: 11, weight: .heavy, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(HUDTheme.gold)
                    Text(bubble.stage)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.65))
                    Spacer(minLength: 8)
                    Text(VelvetPackStore.text("text.hud.tapToChat", "TAP TO CHAT"))
                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.5))
                }
                Text("\"\(bubble.line)\"")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: CGFloat(VelvetPackStore.number("hud.speechBubbleMaxWidth", 360)), alignment: .leading)
            .background(HUDTheme.panelFill)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(HUDTheme.borderGold, lineWidth: 1.25)
            )
            .shadow(color: .black.opacity(0.6), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
    }
}
