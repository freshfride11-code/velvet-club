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

struct CityMinimapView: View {
    @ObservedObject var viewModel: GameViewModel
    var expanded: Bool
    var onTap: () -> Void

    var body: some View {
        let side: CGFloat = expanded ? 280 : 108
        ZStack {
            RoundedRectangle(cornerRadius: expanded ? 18 : 14)
                .fill(Color.black.opacity(0.55))
            RoundedRectangle(cornerRadius: expanded ? 18 : 14)
                .stroke(Color.white.opacity(0.28), lineWidth: 1)
            Canvas { context, size in
                drawMap(context: context, size: size)
            }
            .padding(8)
        }
        .frame(width: side, height: side)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .accessibilityLabel(expanded ? "City map" : "Minimap")
    }

    private func drawMap(context: GraphicsContext, size: CGSize) {
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .color(Color(red: 0.18, green: 0.20, blue: 0.18)))
        fillWorldRect(CityMap.ocean, context: context, size: size,
                      color: Color(red: 0.12, green: 0.38, blue: 0.58))
        fillWorldRect(CityMap.beach, context: context, size: size,
                      color: Color(red: 0.82, green: 0.74, blue: 0.50))
        fillWorldRect(CityMap.park, context: context, size: size,
                      color: Color(red: 0.28, green: 0.50, blue: 0.28))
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

/// Compact top-left glass pill: place name plus coins.
/// Tapping the coin badge opens Wallet. Nearest NPC
/// stays a quiet caption only while someone is in range.
struct CityStatusPill: View {
    @ObservedObject var viewModel: GameViewModel
    var onWallet: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text(viewModel.hudLocationName)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
                Button(action: onWallet) {
                    HStack(spacing: 4) {
                        Image(systemName: "circle.fill")
                            .font(.system(size: 7))
                            .foregroundStyle(
                                Color(red: 1.0, green: 0.82,
                                      blue: 0.28))
                        Text("\(viewModel.coins)")
                            .font(.subheadline.weight(.semibold)
                                .monospacedDigit())
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.12))
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Wallet \(viewModel.coins) coins")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial)
            .foregroundStyle(.white)
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(Color.white.opacity(0.28), lineWidth: 1)
            )
            if !viewModel.nearestNPCName.isEmpty {
                Text("\(viewModel.nearestNPCName), \(viewModel.nearestStage)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.72))
                    .padding(.leading, 8)
            }
        }
    }
}

/// Top-right Menu pill and the categorised glass panel.
struct CityMenuButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Menu", systemImage: "line.3.horizontal")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .frame(height: 36)
                .background(.ultraThinMaterial)
                .foregroundStyle(.white)
                .clipShape(Capsule())
                .overlay(
                    Capsule()
                        .stroke(Color.white.opacity(0.28),
                                lineWidth: 1)
                )
        }
        .accessibilityLabel("Menu")
    }
}

struct CityMenuPanel: View {
    @ObservedObject var viewModel: GameViewModel
    var onCreator: () -> Void
    var onShop: () -> Void
    var onBag: () -> Void
    var onWallet: () -> Void
    var onCars: () -> Void
    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Menu")
                    .font(.headline)
                Spacer()
                Button("Close", action: onClose)
                    .font(.subheadline.weight(.semibold))
            }
            menuSection("Player & Style") {
                menuRow("Creator", "person.fill", onCreator)
                menuRow("Shop", "bag.fill", onShop)
                menuRow("Bag", "backpack.fill", onBag)
                menuRow("Wallet", "creditcard.fill", onWallet)
            }
            menuSection("City & Travel") {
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
                            : "Switch Club / Street",
                        "mappin.and.ellipse")
                }
            }
            menuSection("Display / Audio") {
                Button {
                    viewModel.toggleAudioMute()
                } label: {
                    HStack {
                        menuLabel(
                            viewModel.audioMuted ? "Muted" : "Sound",
                            viewModel.audioMuted
                                ? "speaker.slash.fill"
                                : "speaker.wave.2.fill")
                        Spacer()
                        Text(viewModel.audioMuted ? "Off" : "On")
                            .font(.caption.weight(.bold))
                            .opacity(0.7)
                    }
                }
                Button {
                    viewModel.toggleDebugHUD()
                } label: {
                    HStack {
                        menuLabel(
                            viewModel.showDebugHUD
                                ? "Hide FPS readout"
                                : "Show FPS readout",
                            "speedometer")
                        Spacer()
                        Text(viewModel.showDebugHUD ? "On" : "Off")
                            .font(.caption.weight(.bold))
                            .opacity(0.7)
                    }
                }
            }
        }
        .padding(16)
        .frame(width: 268)
        .background(.ultraThinMaterial)
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(Color.white.opacity(0.28), lineWidth: 1)
        )
    }

    private func menuSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.bold))
                .opacity(0.65)
            content()
        }
    }

    private func menuRow(_ title: String, _ symbol: String,
                         _ action: @escaping () -> Void)
        -> some View {
        Button(action: action) {
            menuLabel(title, symbol)
        }
    }

    private func menuLabel(_ title: String, _ symbol: String)
        -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .frame(width: 18)
            Text(title)
                .font(.subheadline.weight(.semibold))
            Spacer()
        }
        .padding(.horizontal, 10)
        .frame(height: 36)
        .background(Color.white.opacity(0.10))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

/// Compact Dance / Emote / Chat dock. Collapsed to one
/// Social pill; expands into three icon buttons.
struct CitySocialDock: View {
    @Binding var expanded: Bool
    var onDance: () -> Void
    var onEmote: () -> Void
    var onChat: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if expanded {
                socialIcon("Dance", "music.note", onDance)
                socialIcon("Emote", "heart.fill", onEmote)
                socialIcon("Chat", "bubble.left.fill", onChat)
            }
            Button {
                expanded.toggle()
            } label: {
                Image(systemName: expanded
                      ? "xmark" : "person.2.fill")
                    .font(.subheadline.weight(.bold))
                    .frame(width: 42, height: 42)
                    .background(.ultraThinMaterial)
                    .foregroundStyle(.white)
                    .clipShape(Circle())
                    .overlay(
                        Circle()
                            .stroke(Color.white.opacity(0.28),
                                    lineWidth: 1)
                    )
            }
            .accessibilityLabel(expanded ? "Close social" : "Social")
        }
    }

    private func socialIcon(_ title: String, _ symbol: String,
                            _ action: @escaping () -> Void)
        -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.bold))
                .frame(width: 42, height: 42)
                .background(Color.white.opacity(0.16))
                .foregroundStyle(.white)
                .clipShape(Circle())
                .overlay(
                    Circle()
                        .stroke(Color.white.opacity(0.28),
                                lineWidth: 1)
                )
        }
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
                    Text("Velvet City")
                        .font(.title3.weight(.bold))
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

/// Compact Velvet City clock. Shows live accelerated
/// time and the current phase. Tap opens a tiny blurb.
struct CityClockPill: View {
    @ObservedObject var viewModel: GameViewModel

    var body: some View {
        Button {
            viewModel.toggleCityClockInfo()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: viewModel.cityClockSymbol)
                    .font(.caption.weight(.bold))
                Text(viewModel.cityClockTime)
                    .font(.caption.monospacedDigit().weight(.semibold))
                Text(viewModel.cityClockPhase)
                    .font(.caption2.weight(.semibold))
                    .opacity(0.82)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.48))
            .clipShape(Capsule())
            .overlay(
                Capsule()
                    .stroke(Color.white.opacity(0.28), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            "Velvet City time \(viewModel.cityClockTime), \(viewModel.cityClockPhase)")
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
                    Text(viewModel.cityClockTime)
                        .font(.headline.monospacedDigit())
                    Text(viewModel.cityClockPhase)
                        .font(.subheadline.weight(.semibold))
                        .opacity(0.85)
                    Spacer()
                    Button("Close", action: onClose)
                        .font(.caption.weight(.semibold))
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
            .background(Color.black.opacity(0.72))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.white.opacity(0.22), lineWidth: 1)
            )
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
