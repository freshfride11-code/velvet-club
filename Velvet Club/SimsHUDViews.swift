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
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeOut(duration: 0.16)) {
                    expanded.toggle()
                }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "diamond.fill")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(viewModel.simsMoodState.color)
                    Text(viewModel.simsMoodState.rawValue.uppercased())
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .tracking(0.7)
                        .foregroundStyle(.white)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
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
            .accessibilityLabel("Mood \(viewModel.simsMoodState.rawValue)")

            if expanded {
                VStack(alignment: .leading, spacing: 7) {
                    needRow("Energy", value: viewModel.energy, icon: "bolt.fill")
                    needRow("Mood", value: viewModel.mood, icon: "face.smiling.fill")
                    needRow("Social", value: viewModel.socialNeed, icon: "person.2.fill")
                    needRow("Hunger", value: viewModel.hungerNeed, icon: "fork.knife")

                    Divider()
                        .background(Color.white.opacity(0.12))

                    Text(viewModel.simsMoodState.perkSummary)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(viewModel.simsMoodState.color)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(width: 192)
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

    private func needRow(_ label: String, value: Int, icon: String) -> some View {
        let clamped = min(100, max(0, value))
        let barColor: Color = clamped >= 60
            ? Color(red: 0.30, green: 0.84, blue: 0.50)
            : clamped >= 30
                ? HUDTheme.gold
                : Color(red: 0.94, green: 0.32, blue: 0.36)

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
            .frame(height: 6)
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
        if viewModel.hasCloseNPC && !viewModel.isDriving {
            VStack(alignment: .trailing, spacing: 6) {
                if expanded {
                    HStack(spacing: 6) {
                        quickButton(title: "Chat", symbol: "bubble.left.fill", accent: HUDTheme.gold) {
                            expanded = false
                            onOpenChat()
                        }
                        ForEach(SimsQuickSocialAction.allCases) { action in
                            quickButton(
                                title: action.title,
                                symbol: action.symbol,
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
                    withAnimation(.easeOut(duration: 0.16)) {
                        expanded.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(HUDTheme.rose)
                            .frame(width: 7, height: 7)
                        Text(expanded
                             ? "Close \(viewModel.nearestNPCName)"
                             : "Interact: \(viewModel.nearestNPCName)")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 36)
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
            .frame(minWidth: 52, minHeight: 42)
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
                            Text("THE RESIDENCE")
                                .font(.system(size: 11, weight: .heavy, design: .rounded))
                                .tracking(1.2)
                                .foregroundStyle(HUDTheme.gold)
                            Text("Build & Buy Studio")
                                .font(.title2.weight(.bold))
                                .foregroundStyle(.white)
                        }
                        Spacer()
                        HStack(spacing: 5) {
                            Image(systemName: "dollarsign.circle.fill")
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

                    Text("Buy and place luxury furniture directly into your apartment. Items stay saved across visits.")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.72))

                    ForEach(ApartmentDecorCatalog.all) { item in
                        let owned = viewModel.ownedDecorIDs.contains(item.id)
                        let placed = viewModel.placedDecorIDs.contains(item.id)

                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(item.name)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(.white)
                                    Text(item.category.uppercased())
                                        .font(.system(size: 9, weight: .heavy, design: .rounded))
                                        .foregroundStyle(HUDTheme.gold)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(HUDTheme.gold.opacity(0.14))
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                }
                                Text(item.detail)
                                    .font(.caption)
                                    .foregroundStyle(.white.opacity(0.7))
                            }
                            Spacer()
                            if owned {
                                Button(placed ? "Store" : "Place") {
                                    viewModel.toggleApartmentDecor(item)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(placed ? Color.gray : HUDTheme.gold)
                            } else {
                                Button("Buy \(item.price)") {
                                    viewModel.buyAndPlaceApartmentDecor(item)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(HUDTheme.rose)
                                .disabled(viewModel.coins < item.price)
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
                    colors: [Color(red: 0.05, green: 0.04, blue: 0.09),
                             Color(red: 0.12, green: 0.05, blue: 0.14)],
                    startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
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
            ForEach(0..<4, id: \.self) { index in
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
                    .animation(.easeOut(duration: 0.9), value: appeared)
            }

            HStack(spacing: 12) {
                Text(banner.mood.emoji)
                    .font(.system(size: 32))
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
                    Text("TAP TO CHAT")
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
            .frame(maxWidth: 360, alignment: .leading)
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
