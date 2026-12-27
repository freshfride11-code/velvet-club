//
//  CityHUDViews.swift
//  Velvet City
//
//  Glassmorphic venue order sheet, bag sheet, compact
//  corner minimap and the expanded city map overlay.
//

import SwiftUI
import simd

struct VenueOrderSheet: View {
    @ObservedObject var viewModel: GameViewModel
    let venue: CityVenueSpot
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(venue.name)
                        .font(.title2.weight(.bold))
                    Text("Wallet: \(viewModel.coins) coins")
                        .font(.subheadline.weight(.semibold))
                    ForEach(CityVenueCatalog.items(for: venue.id)) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.headline)
                                Text(item.detail)
                                    .font(.caption)
                                    .opacity(0.75)
                            }
                            Spacer()
                            Button("\(item.price)") {
                                viewModel.buyCityItem(item)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Color(red: 0.85, green: 0.22, blue: 0.52))
                        }
                        .padding(12)
                        .background(.ultraThinMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    if !viewModel.cityToast.isEmpty {
                        Text(viewModel.cityToast)
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .padding(18)
            }
            .background(
                LinearGradient(
                    colors: [Color.black.opacity(0.92),
                             Color(red: 0.16, green: 0.05, blue: 0.14)],
                    startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct BagSheetView: View {
    @ObservedObject var viewModel: GameViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Vitals") {
                    Text("Energy \(viewModel.energy)   Mood \(viewModel.mood)")
                }
                Section("Bag") {
                    if viewModel.bag.isEmpty {
                        Text("Nothing packed yet. Order on Dining Row or at the Arena.")
                    }
                    ForEach(viewModel.bag) { stack in
                        if let item = CityVenueCatalog.item(id: stack.id) {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(item.name)
                                    Text("x\(stack.count)")
                                        .font(.caption)
                                        .opacity(0.7)
                                }
                                Spacer()
                                if item.kind == .food || item.kind == .drink {
                                    Button("Use") {
                                        viewModel.consumeBagItem(item)
                                    }
                                } else {
                                    Button(viewModel.equippedMerchID == item.id
                                           ? "Equipped" : "Equip") {
                                        viewModel.equipBagItem(item)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Bag")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// Shared visual language for the Velvet City mobile HUD:
/// deep obsidian plates, champagne-gold and velvet-rose
/// accents, crisp borders and shadows. No foggy glass pills.
enum HUDTheme {
    static let panelFill = Color(red: 0.06, green: 0.05, blue: 0.10).opacity(0.88)
    static let surfaceFill = Color(red: 0.12, green: 0.10, blue: 0.18).opacity(0.95)
    static let gold = Color(red: 0.96, green: 0.78, blue: 0.36)
    static let rose = Color(red: 0.92, green: 0.24, blue: 0.56)
    static let border = Color.white.opacity(0.15)
    static let borderGold = Color(red: 0.96, green: 0.78, blue: 0.36).opacity(0.42)
}

struct CityMinimapView: View {
    @ObservedObject var viewModel: GameViewModel
    var expanded: Bool
    var onTap: () -> Void

    var body: some View {
        let side: CGFloat = expanded ? 280 : 112
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: expanded ? 14 : 10)
                .fill(expanded ? HUDTheme.panelFill : Color.black.opacity(0.18))
            Canvas { context, size in
                drawMap(context: context, size: size)
            }
            .clipShape(expanded ? AnyShape(RoundedRectangle(cornerRadius: 10)) : AnyShape(Circle()))
            .padding(6)
            RoundedRectangle(cornerRadius: expanded ? 14 : 10)
                .stroke(expanded ? HUDTheme.borderGold : Color.white.opacity(0.35), lineWidth: 1.25)
            Text("N")
                .font(.system(size: 9, weight: .heavy, design: .rounded))
                .foregroundStyle(HUDTheme.gold)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(HUDTheme.panelFill)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .offset(y: -5)
        }
        .frame(width: side, height: side)
        .shadow(color: .black.opacity(0.55), radius: 8, y: 3)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .accessibilityLabel(expanded ? "City map" : "Minimap")
    }

    private func drawMap(context: GraphicsContext, size: CGSize) {
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .color(Color(red: 0.18, green: 0.20, blue: 0.18)))
        fillWorldRect(CityMap.ocean, context: context, size: size,
                      color: Color(red: 0.12, green: 0.48, blue: 0.64))
        fillWorldRect(CityMap.canal, context: context, size: size,
                      color: Color(red: 0.14, green: 0.66, blue: 0.72))
        fillWorldRect(CityMap.beach, context: context, size: size,
                      color: Color(red: 0.86, green: 0.78, blue: 0.54))
        fillWorldRect(CityMap.park, context: context, size: size,
                      color: Color(red: 0.24, green: 0.56, blue: 0.28))
        fillWorldRect(CityMap.diningCourt, context: context, size: size,
                      color: Color(red: 0.42, green: 0.36, blue: 0.30))
        for road in CityMap.eastWestRoads {
            fillWorldRect(road, context: context, size: size,
                          color: Color(red: 0.38, green: 0.38, blue: 0.40))
        }
        for centre in CityMap.northSouthCentres {
            fillWorldRect(
                CityRect(
                    minX: centre - CityMap.northSouthHalfWidth,
                    maxX: centre + CityMap.northSouthHalfWidth,
                    minZ: -176, maxZ: 168),
                context: context, size: size,
                color: Color(red: 0.36, green: 0.36, blue: 0.38))
        }
        for lot in CityMap.lots {
            fillWorldRect(
                CityRect(minX: lot.minX, maxX: lot.maxX,
                         minZ: lot.minZ, maxZ: lot.maxZ),
                context: context, size: size,
                color: Color(red: 0.55, green: 0.48, blue: 0.50))
        }
        for pin in CityMap.pins {
            let point = mapPoint(pin.position, size: size)
            let rect = CGRect(x: point.x - 3.5, y: point.y - 3.5,
                              width: 7, height: 7)
            context.fill(Path(ellipseIn: rect),
                         with: .color(pinColor(pin.kind)))
        }
        if viewModel.delivery.active {
            let target = viewModel.delivery.carrying
                ? viewModel.delivery.dropoffPosition
                : CityMap.deliveryPickup
            let point = mapPoint(target, size: size)
            let rect = CGRect(x: point.x - 4, y: point.y - 4,
                              width: 8, height: 8)
            context.stroke(Path(ellipseIn: rect),
                           with: .color(.yellow), lineWidth: 1.5)
        }
        let player = mapPoint(viewModel.playerMapPosition, size: size)
        let yaw = viewModel.cameraMapYaw
        var cone = Path()
        cone.move(to: player)
        cone.addLine(to: CGPoint(
            x: player.x + CGFloat(sin(yaw - 0.45)) * 16,
            y: player.y + CGFloat(cos(yaw - 0.45)) * 16))
        cone.addLine(to: CGPoint(
            x: player.x + CGFloat(sin(yaw + 0.45)) * 16,
            y: player.y + CGFloat(cos(yaw + 0.45)) * 16))
        cone.closeSubpath()
        context.fill(cone, with: .color(.white.opacity(0.22)))
        var arrow = Path()
        let tip = CGPoint(
            x: player.x + CGFloat(sin(viewModel.playerMapYaw)) * 8,
            y: player.y + CGFloat(cos(viewModel.playerMapYaw)) * 8)
        let left = CGPoint(
            x: player.x + CGFloat(sin(viewModel.playerMapYaw + 2.5)) * 5,
            y: player.y + CGFloat(cos(viewModel.playerMapYaw + 2.5)) * 5)
        let right = CGPoint(
            x: player.x + CGFloat(sin(viewModel.playerMapYaw - 2.5)) * 5,
            y: player.y + CGFloat(cos(viewModel.playerMapYaw - 2.5)) * 5)
        arrow.move(to: tip)
        arrow.addLine(to: left)
        arrow.addLine(to: right)
        arrow.closeSubpath()
        context.fill(arrow, with: .color(.white))
    }

    private func fillWorldRect(
        _ rect: CityRect,
        context: GraphicsContext,
        size: CGSize,
        color: Color
    ) {
        let a = CityMap.normalised(
            SIMD3<Float>(rect.minX, 0, rect.minZ))
        let b = CityMap.normalised(
            SIMD3<Float>(rect.maxX, 0, rect.maxZ))
        let box = CGRect(
            x: CGFloat(min(a.x, b.x)) * size.width,
            y: CGFloat(min(a.y, b.y)) * size.height,
            width: CGFloat(abs(b.x - a.x)) * size.width,
            height: CGFloat(abs(b.y - a.y)) * size.height)
        context.fill(Path(box), with: .color(color))
    }

    private func mapPoint(_ position: SIMD3<Float>, size: CGSize) -> CGPoint {
        let n = CityMap.normalised(position)
        return CGPoint(
            x: CGFloat(n.x) * size.width,
            y: CGFloat(n.y) * size.height)
    }

    private func pinColor(_ kind: CityPinKind) -> Color {
        switch kind {
        case .club: return .pink
        case .stadium: return .orange
        case .cafe: return .yellow
        case .restaurant: return .red
        case .fastFood: return .mint
        case .plaza: return .cyan
        case .beach: return Color(red: 0.95, green: 0.82, blue: 0.42)
        }
    }
}

/// Top-left game status bar: venue plate with gold accent
/// bar and crisp coin counter. Nearest NPC sits quietly
/// underneath only while someone is in range.
struct CityStatusPill: View {
    @ObservedObject var viewModel: GameViewModel
    var onWallet: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 0) {
                Rectangle()
                    .fill(HUDTheme.gold)
                    .frame(width: 3)

                HStack(spacing: 10) {
                    Text(viewModel.hudLocationName.uppercased())
                        .font(.system(size: 12, weight: .heavy, design: .rounded))
                        .tracking(0.8)
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    Rectangle()
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 1, height: 16)

                    Button(action: onWallet) {
                        HStack(spacing: 5) {
                            Image(systemName: "dollarsign.circle.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(HUDTheme.gold)
                            Text("\(viewModel.coins)")
                                .font(.system(size: 13, weight: .bold, design: .rounded)
                                    .monospacedDigit())
                                .foregroundStyle(.white)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(HUDTheme.gold.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Wallet \(viewModel.coins) coins")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
            }
            .fixedSize(horizontal: true, vertical: true)
            .background(HUDTheme.panelFill)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(HUDTheme.border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.55), radius: 6, y: 2)

            if !viewModel.nearestNPCName.isEmpty {
                HStack(spacing: 5) {
                    Circle()
                        .fill(HUDTheme.rose)
                        .frame(width: 6, height: 6)
                    Text(viewModel.nearestNPCName)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                    Text(viewModel.nearestStage)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.75))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.black.opacity(0.62))
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
            }
        }
    }
}

/// Top-right Menu button matching the obsidian game HUD.
struct CityMenuButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(HUDTheme.gold)
                Text("MENU")
                    .font(.system(size: 12, weight: .heavy, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(HUDTheme.panelFill)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(HUDTheme.border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.55), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Menu")
    }
}

/// Scrollable game menu drawer. Header stays pinned at the
/// top while all sections scroll smoothly inside landscape
/// phone heights.
struct CityMenuPanel: View {
    @ObservedObject var viewModel: GameViewModel
    var onCreator: () -> Void
    var onShop: () -> Void
    var onBag: () -> Void
    var onWallet: () -> Void
    var onCars: () -> Void
    var onGraphics: () -> Void = {}
    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("MENU")
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(HUDTheme.gold)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 28, height: 28)
                        .background(HUDTheme.surfaceFill)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close menu")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Divider()
                .background(Color.white.opacity(0.12))

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    menuSection("PLAYER & STYLE") {
                        menuRow("Creator", "person.fill", onCreator)
                        menuRow("Shop", "bag.fill", onShop)
                        menuRow("Bag", "backpack.fill", onBag)
                        menuRow("Wallet", "creditcard.fill", onWallet)
                    }
                    menuSection("CITY & TRAVEL") {
                        menuRow("Cars", "car.fill", onCars)
                        Menu {
                            ForEach(Venue.allCases) { venue in
                                Button {
                                    viewModel.switchVenueFromMenu(venue)
                                    onClose()
                                } label: {
                                    if venue == viewModel.currentVenue {
                                        Label(venue.displayName,
                                              systemImage: "checkmark")
                                    } else {
                                        Text(venue.displayName)
                                    }
                                }
                            }
                        } label: {
                            menuLabel(
                                viewModel.currentVenue == .club
                                    ? "Switch to Street"
                                    : "Switch Venue",
                                "mappin.and.ellipse",
                                trailing: viewModel.currentVenue.displayName)
                        }
                    }
                    menuSection("DISPLAY & AUDIO") {
                        menuRow("Graphics", "sparkles.rectangle.stack.fill", onGraphics)

                        Button {
                            viewModel.toggleAudioMute()
                        } label: {
                            menuLabel(
                                viewModel.audioMuted ? "Muted" : "Sound",
                                viewModel.audioMuted
                                    ? "speaker.slash.fill"
                                    : "speaker.wave.2.fill",
                                trailing: viewModel.audioMuted ? "OFF" : "ON",
                                trailingActive: !viewModel.audioMuted)
                        }
                        .buttonStyle(.plain)

                        Button {
                            viewModel.toggleDebugHUD()
                        } label: {
                            menuLabel(
                                "FPS Readout",
                                "speedometer",
                                trailing: viewModel.showDebugHUD ? "ON" : "OFF",
                                trailingActive: viewModel.showDebugHUD)
                        }
                        .buttonStyle(.plain)

                        Button {
                            viewModel.clearDeviceCache()
                        } label: {
                            menuLabel(
                                "Clear Cache",
                                "internaldrive.fill",
                                trailing: viewModel.cacheSummary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(14)
            }
        }
        .frame(width: 268)
        .background(HUDTheme.panelFill)
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(HUDTheme.borderGold, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.65), radius: 14, y: 6)
    }

    private func menuSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 10, weight: .heavy, design: .rounded))
                .tracking(1.0)
                .foregroundStyle(HUDTheme.gold.opacity(0.85))
            content()
        }
    }

    private func menuRow(_ title: String, _ symbol: String,
                         _ action: @escaping () -> Void)
        -> some View {
        Button(action: action) {
            menuLabel(title, symbol)
        }
        .buttonStyle(.plain)
    }

    private func menuLabel(
        _ title: String,
        _ symbol: String,
        trailing: String? = nil,
        trailingActive: Bool = false
    ) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(HUDTheme.gold)
                .frame(width: 18)
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(
                        trailingActive ? Color.black : Color.white.opacity(0.75))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        trailingActive
                            ? HUDTheme.gold
                            : Color.white.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 5))
            } else {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.35))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 38)
        .background(HUDTheme.surfaceFill)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
}

/// Compact Dance / Emote / Chat dock styled as crisp
/// mobile game action tiles rather than pale circles.
struct CitySocialDock: View {
    @Binding var expanded: Bool
    var onDance: () -> Void
    var onEmote: () -> Void
    var onChat: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if expanded {
                socialTile("Dance", "music.note", onDance)
                socialTile("Emote", "heart.fill", onEmote)
                socialTile("Chat", "bubble.left.fill", onChat)
            }
            Button {
                withAnimation(.easeOut(duration: 0.16)) {
                    expanded.toggle()
                }
            } label: {
                VStack(spacing: 2) {
                    Image(systemName: expanded ? "xmark" : "person.2.fill")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(expanded ? Color.white : HUDTheme.gold)
                    if !expanded {
                        Text("SOCIAL")
                            .font(.system(size: 8, weight: .heavy, design: .rounded))
                            .tracking(0.4)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .frame(width: 48, height: 48)
                .background(HUDTheme.panelFill)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(
                            expanded ? HUDTheme.rose : HUDTheme.borderGold,
                            lineWidth: 1.25)
                )
                .shadow(color: .black.opacity(0.55), radius: 6, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(expanded ? "Close social" : "Social")
        }
    }

    private func socialTile(_ title: String, _ symbol: String,
                            _ action: @escaping () -> Void)
        -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                Text(title.uppercased())
                    .font(.system(size: 8, weight: .heavy, design: .rounded))
                    .tracking(0.3)
                    .foregroundStyle(Color.white.opacity(0.82))
            }
            .frame(width: 48, height: 48)
            .background(HUDTheme.surfaceFill)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(HUDTheme.border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.55), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

/// Full-screen place fade. Opacity is driven by the
/// view model so neon frames never show through.
struct PlaceFadeOverlay: View {
    var opacity: Double
    var label: String

    var body: some View {
        ZStack {
            Color.black
                .opacity(opacity)
                .ignoresSafeArea()
            if opacity > 0.82, !label.isEmpty {
                VStack(spacing: 10) {
                    Text("VELVET CITY")
                        .font(.system(size: 18, weight: .heavy, design: .rounded))
                        .tracking(3)
                        .foregroundStyle(HUDTheme.gold)
                    ProgressView()
                        .tint(.white)
                    Text(label)
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(.white)
            }
        }
        .allowsHitTesting(opacity > 0.04)
    }
}

/// Top-center Velvet City clock and mute bar.
struct CityClockPill: View {
    @ObservedObject var viewModel: GameViewModel

    var body: some View {
        HStack(spacing: 0) {
            Button {
                viewModel.toggleCityClockInfo()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: viewModel.cityClockSymbol)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(HUDTheme.gold)
                    Text(viewModel.cityClockTime)
                        .font(.system(size: 12, weight: .bold, design: .rounded)
                            .monospacedDigit())
                        .foregroundStyle(.white)
                    Text(viewModel.cityClockPhase.uppercased())
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .tracking(0.5)
                        .foregroundStyle(Color.white.opacity(0.68))
                }
                .padding(.horizontal, 10)
                .frame(height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(
                "Velvet City time \(viewModel.cityClockTime), \(viewModel.cityClockPhase)")

            Rectangle()
                .fill(Color.white.opacity(0.16))
                .frame(width: 1, height: 16)

            Button {
                viewModel.toggleAudioMute()
            } label: {
                Image(systemName: viewModel.audioMuted
                      ? "speaker.slash.fill"
                      : "speaker.wave.2.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(
                        viewModel.audioMuted
                            ? Color.white.opacity(0.45)
                            : Color.white)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(viewModel.audioMuted ? "Muted" : "Sound")
        }
        .background(HUDTheme.panelFill)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(HUDTheme.border, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.55), radius: 6, y: 2)
    }
}

struct CityClockInfoCard: View {
    @ObservedObject var viewModel: GameViewModel
    var onClose: () -> Void

    var body: some View {
        VStack {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: viewModel.cityClockSymbol)
                        .foregroundStyle(HUDTheme.gold)
                    Text(viewModel.cityClockTime)
                        .font(.headline.monospacedDigit())
                    Text(viewModel.cityClockPhase)
                        .font(.subheadline.weight(.semibold))
                        .opacity(0.85)
                    Spacer()
                    Button("Close", action: onClose)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(HUDTheme.gold)
                }
                Text(viewModel.cityClockDetail)
                    .font(.caption)
                    .opacity(0.9)
                Text("Velvet City runs at 1 minute per second. A full day lasts 24 minutes.")
                    .font(.caption2)
                    .opacity(0.7)
            }
            .foregroundStyle(.white)
            .padding(14)
            .background(HUDTheme.panelFill)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(HUDTheme.borderGold, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.6), radius: 10, y: 4)
            .padding(.top, 52)
            .padding(.horizontal, 28)
            Spacer()
        }
    }
}

struct CityMapOverlay: View {
    @ObservedObject var viewModel: GameViewModel
    var onClose: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)
            VStack(spacing: 12) {
                Text("Velvet City")
                    .font(.headline)
                    .foregroundStyle(.white)
                CityMinimapView(
                    viewModel: viewModel, expanded: true,
                    onTap: onClose)
                Text("Club, Arena, Dining Plaza, Park, Beach")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
                Button("Close", action: onClose)
                    .foregroundStyle(.white)
            }
            .padding(20)
        }
    }
}

// Eagle reference HUD: transparent, no dark plates.
struct EagleHUD: View {
 @ObservedObject var viewModel: GameViewModel
 var onWallet:()->Void; var onMenu:()->Void; var onChat:()->Void
 var onCreator:()->Void; var onMap:()->Void; var onShop:()->Void
 private var name:String{viewModel.appearance.gender == .female ? "Ava Monroe" : "Leon Hart"}
 private var level:Int{max(1,viewModel.jobProgress.values.reduce(0){$0+$1.completions}+1)}
 var body:some View{
  ZStack{
   VStack{
    HStack(alignment:.top,spacing:12){
     VStack(alignment:.leading,spacing:5){
      HStack(spacing:8){
       ZStack{Circle().fill(LinearGradient(colors:[HUDTheme.rose,.purple],startPoint:.topLeading,endPoint:.bottomTrailing));Image(systemName:"person.fill").foregroundStyle(.white)}
        .frame(width:42,height:42).overlay(Circle().stroke(HUDTheme.rose,lineWidth:2))
       VStack(alignment:.leading,spacing:1){
        Text(name).font(.system(size:15,weight:.bold)).foregroundStyle(.white)
        Text("Lv. \(level)").font(.system(size:11,weight:.semibold)).foregroundStyle(.white.opacity(0.85))
        Capsule().fill(.white.opacity(0.25)).frame(width:82,height:4)
         .overlay(alignment:.leading){Capsule().fill(HUDTheme.rose).frame(width:82*CGFloat(min(100,max(0,viewModel.mood)))/100,height:4)}
       }
      }
      Text("Main Quest").font(.system(size:13,weight:.bold)).foregroundStyle(.white).padding(.top,4)
      Label(viewModel.jobBanner.isEmpty ? "Meet Mia at Velvet Club" : viewModel.jobBanner,systemImage:"diamond.fill")
       .font(.system(size:11,weight:.semibold)).foregroundStyle(.white).lineLimit(2)
      Text("0 / 1").font(.system(size:11)).foregroundStyle(.white.opacity(0.85))
      Label("Social",systemImage:"heart.fill").font(.system(size:12,weight:.bold)).foregroundStyle(.white)
      Text(viewModel.nearestNPCName.isEmpty ? "Reputation: Rising" : "\(viewModel.nearestNPCName) · \(viewModel.nearestStage)")
       .font(.system(size:11)).foregroundStyle(.white.opacity(0.9))
     }
     Spacer()
     VStack(alignment:.trailing,spacing:5){
      HStack(spacing:14){
       Button(action:onWallet){HStack(spacing:4){Image(systemName:"dollarsign.circle.fill").foregroundStyle(.yellow);Text("\(viewModel.coins) +").bold()}}
       HStack(spacing:4){Image(systemName:"diamond.fill").foregroundStyle(.pink);Text("\(viewModel.mood) +").bold()}
       Button(action:onChat){Image(systemName:"envelope.fill").foregroundStyle(.pink)}
       Button(action:onMenu){Image(systemName:"bell.fill").foregroundStyle(.yellow)}
       Button(action:onMenu){Image(systemName:"gearshape.fill").foregroundStyle(.white)}
      }.font(.system(size:14)).foregroundStyle(.white).buttonStyle(.plain)
      Text(viewModel.cityClockTime).font(.system(size:14,weight:.bold)).foregroundStyle(.white)
      Text(viewModel.cityClockPhase).font(.system(size:11)).foregroundStyle(.white.opacity(0.9))
      Text(viewModel.hudLocationName).font(.system(size:11)).foregroundStyle(.white.opacity(0.9))
     }
    }
    Spacer()
    HStack(alignment:.bottom){
     VStack(alignment:.leading,spacing:3){
      CityMinimapView(viewModel:viewModel,expanded:false,onTap:onMap)
      Text(viewModel.hudLocationName).font(.system(size:12,weight:.bold)).foregroundStyle(.white)
      Text("Downtown").font(.system(size:10)).foregroundStyle(.white.opacity(0.85))
     }
     Spacer()
     HStack(spacing:18){
      dock("Phone","iphone",.cyan,onMenu);dock("Camera","camera.fill",.cyan,onMap)
      dock("Social","person.2.fill",.orange,onChat);dock("Outfit","tshirt.fill",.pink,onCreator)
      dock("Map","mappin.circle.fill",.green,onMap);dock("Shop","star.fill",.yellow,onShop)
     }.padding(.bottom,4)
     Spacer().frame(width:90)
    }
   }.padding(.horizontal,14).padding(.top,8).padding(.bottom,8)
    .shadow(color:.black.opacity(0.75),radius:3,y:1)
  }
 }
 private func dock(_ t:String,_ s:String,_ c:Color,_ a:@escaping()->Void)->some View{
  Button(action:a){VStack(spacing:2){Image(systemName:s).font(.system(size:20,weight:.bold)).foregroundStyle(c);Text(t).font(.system(size:9,weight:.semibold)).foregroundStyle(.white)}}
  .buttonStyle(.plain).accessibilityLabel(t)
 }
}
