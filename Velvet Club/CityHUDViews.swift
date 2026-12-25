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
        let boulevard = CGRect(
            x: 0, y: size.height * 0.46,
            width: size.width, height: size.height * 0.08)
        context.fill(Path(boulevard), with: .color(.white.opacity(0.18)))
        for pin in CityMap.pins {
            let n = CityMap.normalised(pin.position)
            let point = CGPoint(
                x: CGFloat(n.x) * size.width,
                y: CGFloat(n.y) * size.height)
            let rect = CGRect(x: point.x - 3.5, y: point.y - 3.5,
                              width: 7, height: 7)
            context.fill(Path(ellipseIn: rect),
                         with: .color(pinColor(pin.kind)))
        }
        if viewModel.delivery.active {
            let target = viewModel.delivery.carrying
                ? viewModel.delivery.dropoffPosition
                : CityMap.deliveryPickup
            let n = CityMap.normalised(target)
            let point = CGPoint(
                x: CGFloat(n.x) * size.width,
                y: CGFloat(n.y) * size.height)
            let rect = CGRect(x: point.x - 4, y: point.y - 4,
                              width: 8, height: 8)
            context.stroke(Path(ellipseIn: rect),
                           with: .color(.yellow), lineWidth: 1.5)
        }
        let player = CityMap.normalised(viewModel.playerMapPosition)
        let px = CGFloat(player.x) * size.width
        let py = CGFloat(player.y) * size.height
        var heading = Path()
        heading.move(to: CGPoint(x: px, y: py))
        let yaw = viewModel.playerMapYaw
        heading.addLine(to: CGPoint(
            x: px + CGFloat(sin(yaw)) * 10,
            y: py + CGFloat(cos(yaw)) * 10))
        context.stroke(heading, with: .color(.white), lineWidth: 2)
        let dot = CGRect(x: px - 3, y: py - 3, width: 6, height: 6)
        context.fill(Path(ellipseIn: dot), with: .color(.pink))
    }

    private func pinColor(_ kind: CityPinKind) -> Color {
        switch kind {
        case .club: return .pink
        case .stadium: return .orange
        case .cafe: return .yellow
        case .restaurant: return .red
        case .fastFood: return .mint
        case .plaza: return .cyan
        }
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
                Text("Club, Stadium, Cafe, Restaurant, Fast Food, Plaza")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.8))
                Button("Close", action: onClose)
                    .foregroundStyle(.white)
            }
            .padding(20)
        }
    }
}
