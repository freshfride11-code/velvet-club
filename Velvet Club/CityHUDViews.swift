//
//  CityHUDViews.swift
//  Velvet City
//
//  Glassmorphic venue order sheet, bag sheet, compact
//  corner minimap and the expanded city map overlay.
//

import SwiftUI
import UIKit
import simd


/// Generic server HUD override: any element with an id
/// can be hidden, faded, scaled or moved from a pack
/// uiOverrides entry, with no build. Text, icon and
/// colour already flow through texts and uiColors.
extension View {
    @ViewBuilder
    func serverUI(_ id: String) -> some View {
        if let override = VelvetPackStore.uiOverride(id) {
            if override.visible == false {
                EmptyView()
            } else {
                self
                    .opacity(override.opacity ?? 1)
                    .scaleEffect(override.scale ?? 1)
                    .offset(x: override.offsetX ?? 0,
                            y: override.offsetY ?? 0)
            }
        } else {
            self
        }
    }
}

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
                    Text("\(VelvetPackStore.text("text.hud.wallet", "Wallet")): \(viewModel.coins) \(VelvetPackStore.text("text.hud.coins", "coins"))")
                        .font(.subheadline.weight(.semibold))
                    ForEach(CityVenueCatalog.items(for: venue.id)) { item in
                        let itemPrice = CityVenueCatalog.price(for: item)
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(VelvetPackStore.text("text.venueItem.\(item.id).name", item.name))
                                    .font(.headline)
                                Text(VelvetPackStore.text("text.venueItem.\(item.id).detail", item.detail))
                                    .font(.caption)
                                    .opacity(0.75)
                            }
                            Spacer()
                            Button("\(itemPrice)") {
                                viewModel.buyCityItem(item)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(HUDTheme.uiColor("hud.venueBuyTint", [0.85, 0.22, 0.52]))
                        }
                        .padding(CGFloat(VelvetPackStore.number("hud.venueRowPadding", 12)))
                        .background(.ultraThinMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: CGFloat(VelvetPackStore.number("hud.venueRowCornerRadius", 14))))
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
                    colors: [Color.black.opacity(VelvetPackStore.number("hud.sheetScrimOpacity", 0.92)),
                             HUDTheme.uiColor("hud.sheetGradient", [0.16, 0.05, 0.14])],
                    startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(VelvetPackStore.text("text.common.close", "Close")) { dismiss() }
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
                Section(VelvetPackStore.text("text.bag.vitals", "Vitals")) {
                    Text("\(VelvetPackStore.text("text.bag.energy", "Energy")) \(viewModel.energy)   \(VelvetPackStore.text("text.bag.mood", "Mood")) \(viewModel.mood)")
                }
                Section(VelvetPackStore.text("text.bag.title", "Bag")) {
                    if viewModel.bag.isEmpty {
                        Text(VelvetPackStore.text("text.bag.empty", "Nothing packed yet. Order on Dining Row or at the Arena."))
                    }
                    ForEach(viewModel.bag) { stack in
                        if let item = CityVenueCatalog.item(id: stack.id) {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(VelvetPackStore.text("text.venueItem.\(item.id).name", item.name))
                                    Text("x\(stack.count)")
                                        .font(.caption)
                                        .opacity(0.7)
                                }
                                Spacer()
                                if item.kind == .food || item.kind == .drink {
                                    Button(VelvetPackStore.text("text.bag.use", "Use")) {
                                        viewModel.consumeBagItem(item)
                                    }
                                } else {
                                    Button(viewModel.equippedMerchID == item.id
                                           ? VelvetPackStore.text("text.bag.equipped", "Equipped")
                                           : VelvetPackStore.text("text.bag.equip", "Equip")) {
                                        viewModel.equipBagItem(item)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(VelvetPackStore.text("text.bag.title", "Bag"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(VelvetPackStore.text("text.common.close", "Close")) { dismiss() }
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
    /// uiColors lookup with a bundled default. A fourth
    /// component, when present, is the alpha; otherwise
    /// the caller's opacity applies.
    static func uiColor(_ key: String, _ def: [Double],
                        opacity: Double = 1) -> Color {
        let rgb = VelvetPackStore.config.uiColors[key] ?? []
        guard rgb.count >= 3 else {
            return Color(red: def[0], green: def[1], blue: def[2])
                .opacity(opacity)
        }
        return Color(red: Double(rgb[0]), green: Double(rgb[1]),
                     blue: Double(rgb[2]))
            .opacity(rgb.count > 3 ? Double(rgb[3]) : opacity)
    }

    /// Same lookup, keeping an exact named SwiftUI
    /// colour as the bundled default.
    static func uiColor(_ key: String, fallback: Color) -> Color {
        let rgb = VelvetPackStore.config.uiColors[key] ?? []
        guard rgb.count >= 3 else { return fallback }
        return Color(red: Double(rgb[0]), green: Double(rgb[1]),
                     blue: Double(rgb[2]))
            .opacity(rgb.count > 3 ? Double(rgb[3]) : 1)
    }

    static var panelFill: Color {
        uiColor("hud.panel", [0.06, 0.05, 0.10],
                opacity: VelvetPackStore.number("hud.panelOpacity", 0.88))
    }
    static var surfaceFill: Color {
        uiColor("hud.surface", [0.12, 0.10, 0.18],
                opacity: VelvetPackStore.number("hud.surfaceOpacity", 0.95))
    }
    static var gold: Color {
        uiColor("hud.gold", [0.96, 0.78, 0.36],
                opacity: VelvetPackStore.number("hud.goldOpacity", 1))
    }
    static var rose: Color {
        uiColor("hud.rose", [0.92, 0.24, 0.56],
                opacity: VelvetPackStore.number("hud.roseOpacity", 1))
    }
    static var border: Color {
        uiColor("hud.border", [1, 1, 1],
                opacity: VelvetPackStore.number("hud.borderOpacity", 0.15))
    }
    static var borderGold: Color {
        uiColor("hud.borderGold", [0.96, 0.78, 0.36],
                opacity: VelvetPackStore.number("hud.borderGoldOpacity", 0.42))
    }
}

struct CityMinimapView: View {
    @ObservedObject var viewModel: GameViewModel
    var expanded: Bool
    var compactSide: CGFloat = 112
    var onTap: () -> Void

    var body: some View {
        let side: CGFloat = expanded ? CGFloat(VelvetPackStore.number("map.expandedSize", 280)) : CGFloat(VelvetPackStore.number("hud.minimapSize", Double(compactSide)))
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: expanded ? CGFloat(VelvetPackStore.number("map.expandedCornerRadius", 14)) : CGFloat(VelvetPackStore.number("hud.minimapCornerRadius", 10)))
                .fill(expanded ? HUDTheme.panelFill : Color.black.opacity(VelvetPackStore.number("hud.minimapScrimOpacity", 0.18)))
            Canvas { context, size in
                drawMap(context: context, size: size)
            }
            .clipShape(expanded ? AnyShape(RoundedRectangle(cornerRadius: CGFloat(VelvetPackStore.number("map.expandedClipRadius", 10)))) : AnyShape(Circle()))
            .padding(6)
            RoundedRectangle(cornerRadius: expanded ? CGFloat(VelvetPackStore.number("map.expandedCornerRadius", 14)) : CGFloat(VelvetPackStore.number("hud.minimapCornerRadius", 10)))
                .stroke(expanded ? HUDTheme.borderGold : Color.white.opacity(VelvetPackStore.number("hud.minimapBorderOpacity", 0.35)), lineWidth: CGFloat(VelvetPackStore.number("map.borderWidth", 1.25)))
            if VelvetPackStore.flag("map.showNorthLabel", true) {
            Text(VelvetPackStore.text("text.map.north", "N"))
                .font(.system(size: CGFloat(VelvetPackStore.number("map.northFontSize", 9)), weight: .heavy, design: .rounded))
                .foregroundStyle(HUDTheme.gold)
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(HUDTheme.panelFill)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .offset(y: -5)
            }
        }
        .frame(width: side, height: side)
        .shadow(color: .black.opacity(VelvetPackStore.number("map.shadowOpacity", 0.55)), radius: CGFloat(VelvetPackStore.number("map.shadowRadius", 8)), y: 3)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .accessibilityLabel(expanded ? VelvetPackStore.text("text.map.cityMap", "City map") : VelvetPackStore.text("text.map.minimap", "Minimap"))
    }

    @MainActor
    private func drawMap(context: GraphicsContext, size: CGSize) {
        // Water base across Biscayne Bay and Atlantic Ocean, then dry land/islands on top
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .color(HUDTheme.uiColor("map.ocean", [0.10, 0.48, 0.66])))
        for area in CityMap.landAreas {
            fillWorldRect(
                CityRect(minX: area.minX, maxX: area.maxX,
                         minZ: area.minZ, maxZ: area.maxZ),
                context: context, size: size,
                color: HUDTheme.uiColor("map.land", [0.18, 0.21, 0.19]))
        }
        for water in CityMap.waterRects {
            fillWorldRect(water, context: context, size: size,
                          color: HUDTheme.uiColor("map.canal", [0.12, 0.56, 0.72]))
        }
        // Polygon shoreline/river and diagonal roads.
        for poly in CityMap.landPolygons {
            var path = Path()
            for (i, point) in poly.points.enumerated() {
                let screen = mapPoint(
                    SIMD3<Float>(point.x, 0, point.y),
                    size: size)
                if i == 0 { path.move(to: screen) }
                else { path.addLine(to: screen) }
            }
            path.closeSubpath()
            context.fill(
                path,
                with: .color(HUDTheme.uiColor(
                    "map.land", [0.18, 0.21, 0.19])))
        }
        // Re-fill islands and causeways above water so Biscayne Bay islands & I-395 stand out clearly
        for area in CityMap.manifest.landAreas
        where area.kind == "island" || area.kind == "causeway" || area.kind == "bridge" {
            let color = area.kind == "island"
                ? HUDTheme.uiColor("map.land", [0.22, 0.26, 0.22])
                : HUDTheme.uiColor("map.roadEastWest", [0.46, 0.46, 0.48])
            fillWorldRect(
                CityRect(minX: area.minX, maxX: area.maxX,
                         minZ: area.minZ, maxZ: area.maxZ),
                context: context, size: size,
                color: color)
        }
        for beach in CityMap.beaches {
            fillWorldRect(beach, context: context, size: size,
                          color: HUDTheme.uiColor("map.beach", [0.88, 0.80, 0.54]))
        }
        for park in CityMap.parks {
            fillWorldRect(park, context: context, size: size,
                          color: HUDTheme.uiColor("map.park", [0.24, 0.58, 0.30]))
        }
        fillWorldRect(CityMap.diningCourt, context: context, size: size,
                      color: HUDTheme.uiColor("map.diningCourt", [0.42, 0.36, 0.30]))
        for road in CityMap.eastWestRoads {
            fillWorldRect(road, context: context, size: size,
                          color: HUDTheme.uiColor("map.roadEastWest", [0.42, 0.42, 0.45]))
        }
        for road in CityMap.northSouthRoads {
            fillWorldRect(road.rect, context: context, size: size,
                          color: HUDTheme.uiColor("map.roadNorthSouth", [0.40, 0.40, 0.43]))
        }
        // Water polygon cuts, then diagonal roads.
        for poly in CityMap.waterPolygons {
            var path = Path()
            for (i, point) in poly.points.enumerated() {
                let screen = mapPoint(
                    SIMD3<Float>(point.x, 0, point.y),
                    size: size)
                if i == 0 { path.move(to: screen) }
                else { path.addLine(to: screen) }
            }
            path.closeSubpath()
            context.fill(
                path,
                with: .color(HUDTheme.uiColor(
                    "map.canal", [0.12, 0.56, 0.72])))
        }
        for poly in CityMap.roadPolylines {
            var line = Path()
            for (i, point) in poly.points.enumerated() {
                let screen = mapPoint(
                    SIMD3<Float>(point.x, 0, point.y),
                    size: size)
                if i == 0 { line.move(to: screen) }
                else { line.addLine(to: screen) }
            }
            context.stroke(
                line,
                with: .color(HUDTheme.uiColor(
                    "map.roadNorthSouth",
                    [0.40, 0.40, 0.43])),
                style: StrokeStyle(
                    lineWidth: 2, lineCap: .round,
                    lineJoin: .round))
        }
        for lot in CityMap.lots {
            fillWorldRect(
                CityRect(minX: lot.minX, maxX: lot.maxX,
                         minZ: lot.minZ, maxZ: lot.maxZ),
                context: context, size: size,
                color: HUDTheme.uiColor("map.lot", [0.55, 0.48, 0.52]))
        }
        let pinDiameter = CGFloat(VelvetPackStore.number(
            expanded ? "map.expandedPinSize" : "map.pinSize", 7))
        for pin in CityMap.visiblePins {
            let point = mapPoint(pin.position, size: size)
            guard point.x >= -12 && point.x <= size.width + 12
                    && point.y >= -12 && point.y <= size.height + 12 else { continue }
            let rect = CGRect(x: point.x - pinDiameter / 2,
                              y: point.y - pinDiameter / 2,
                              width: pinDiameter, height: pinDiameter)
            context.fill(Path(ellipseIn: rect),
                         with: .color(pinColor(pin.kind)))
            if expanded {
                context.draw(
                    Text(CityMap.pinLabel(pin))
                        .font(.system(size: CGFloat(VelvetPackStore.number("map.pinLabelFontSize", 8)), weight: .bold))
                        .foregroundColor(.white),
                    at: CGPoint(x: point.x,
                                y: point.y - pinDiameter))
            }
        }
        // Waypoint route and marker. The marker clamps to
        // the radar edge when the target is off-window.
        if viewModel.mapRoutePoints.count >= 2 {
            var routeLine = Path()
            for (index, point) in viewModel.mapRoutePoints.enumerated() {
                let screen = mapPoint(
                    SIMD3<Float>(point.x, 0, point.y), size: size)
                if index == 0 {
                    routeLine.move(to: screen)
                } else {
                    routeLine.addLine(to: screen)
                }
            }
            context.stroke(
                routeLine,
                with: .color(Color(
                    red: 0.62, green: 0.25, blue: 0.95)),
                style: StrokeStyle(lineWidth: 3, lineCap: .round,
                                   lineJoin: .round))
        }
        if let waypoint = viewModel.mapWaypoint {
            let raw = mapPoint(waypoint.position, size: size)
            let clamped = CGPoint(
                x: min(max(raw.x, 9), size.width - 9),
                y: min(max(raw.y, 9), size.height - 9))
            var diamond = Path()
            diamond.move(to: CGPoint(x: clamped.x, y: clamped.y - 7))
            diamond.addLine(to: CGPoint(x: clamped.x + 5.5, y: clamped.y))
            diamond.addLine(to: CGPoint(x: clamped.x, y: clamped.y + 7))
            diamond.addLine(to: CGPoint(x: clamped.x - 5.5, y: clamped.y))
            diamond.closeSubpath()
            context.fill(
                diamond,
                with: .color(Color(
                    red: 0.62, green: 0.25, blue: 0.95)))
            context.stroke(diamond, with: .color(.white),
                           lineWidth: 1.2)
        }
        if viewModel.delivery.active {
            let target = viewModel.delivery.carrying
                ? viewModel.delivery.dropoffPosition
                : CityMap.deliveryPickup
            let point = mapPoint(target, size: size)
            let marker = CGFloat(VelvetPackStore.number("map.deliveryMarkerSize", 8))
            let rect = CGRect(x: point.x - marker / 2, y: point.y - marker / 2,
                              width: marker, height: marker)
            context.stroke(Path(ellipseIn: rect),
                           with: .color(HUDTheme.uiColor("map.deliveryMarker", fallback: .yellow)),
                           lineWidth: CGFloat(VelvetPackStore.number("map.deliveryMarkerWidth", 1.5)))
        }
        if !expanded && viewModel.currentVenue == .street {
            let win = mapWindow()
            let dotSize: CGFloat = 4.2
            let dotColor = HUDTheme.uiColor("map.localNPCDot", [0.35, 0.95, 0.85], opacity: 0.9)
            for pos in viewModel.streetLocalMapPositions {
                guard pos.x >= win.minX && pos.x <= win.maxX
                        && pos.z >= win.minZ && pos.z <= win.maxZ else { continue }
                let pt = mapPoint(pos, size: size)
                let rect = CGRect(
                    x: pt.x - dotSize / 2,
                    y: pt.y - dotSize / 2,
                    width: dotSize,
                    height: dotSize)
                context.fill(Path(ellipseIn: rect), with: .color(dotColor))
            }
        }
        let player = mapPoint(viewModel.playerMapPosition, size: size)
        let yaw = viewModel.cameraMapYaw
        var cone = Path()
        cone.move(to: player)
        cone.addLine(to: CGPoint(
            x: player.x + CGFloat(sin(yaw - Float(VelvetPackStore.number("map.viewConeHalfAngle", 0.45)))) * CGFloat(VelvetPackStore.number("map.viewConeLength", 16)),
            y: player.y + CGFloat(cos(yaw - Float(VelvetPackStore.number("map.viewConeHalfAngle", 0.45)))) * CGFloat(VelvetPackStore.number("map.viewConeLength", 16))))
        cone.addLine(to: CGPoint(
            x: player.x + CGFloat(sin(yaw + Float(VelvetPackStore.number("map.viewConeHalfAngle", 0.45)))) * CGFloat(VelvetPackStore.number("map.viewConeLength", 16)),
            y: player.y + CGFloat(cos(yaw + Float(VelvetPackStore.number("map.viewConeHalfAngle", 0.45)))) * CGFloat(VelvetPackStore.number("map.viewConeLength", 16))))
        cone.closeSubpath()
        if VelvetPackStore.flag("map.showViewCone", true) {
            context.fill(cone, with: .color(HUDTheme.uiColor("map.viewCone", [1, 1, 1], opacity: VelvetPackStore.number("map.viewConeOpacity", 0.22))))
        }
        var arrow = Path()
        let tip = CGPoint(
            x: player.x + CGFloat(sin(viewModel.playerMapYaw)) * 8,
            y: player.y + CGFloat(cos(viewModel.playerMapYaw)) * CGFloat(VelvetPackStore.number("map.playerArrowLength", 8)))
        let left = CGPoint(
            x: player.x + CGFloat(sin(viewModel.playerMapYaw + 2.5)) * 5,
            y: player.y + CGFloat(cos(viewModel.playerMapYaw + 2.5)) * CGFloat(VelvetPackStore.number("map.playerArrowWing", 5)))
        let right = CGPoint(
            x: player.x + CGFloat(sin(viewModel.playerMapYaw - 2.5)) * 5,
            y: player.y + CGFloat(cos(viewModel.playerMapYaw - 2.5)) * CGFloat(VelvetPackStore.number("map.playerArrowWing", 5)))
        arrow.move(to: tip)
        arrow.addLine(to: left)
        arrow.addLine(to: right)
        arrow.closeSubpath()
        context.fill(arrow, with: .color(HUDTheme.uiColor("map.playerArrow", [1, 1, 1])))
    }

    @MainActor
    private func mapWindow() -> (minX: Float, maxX: Float, minZ: Float, maxZ: Float) {
        if expanded {
            return (CityMap.minX, CityMap.maxX, CityMap.minZ, CityMap.maxZ)
        }
        // GTA-style zoomed local radar centered on the player (640 m window)
        let halfSpan: Float = Float(VelvetPackStore.number("map.radarHalfSpan", 320))
        let p = viewModel.playerMapPosition
        return (p.x - halfSpan, p.x + halfSpan, p.z - halfSpan, p.z + halfSpan)
    }

    @MainActor
    private func fillWorldRect(
        _ rect: CityRect,
        context: GraphicsContext,
        size: CGSize,
        color: Color
    ) {
        let win = mapWindow()
        guard rect.maxX >= win.minX && rect.minX <= win.maxX
                && rect.maxZ >= win.minZ && rect.minZ <= win.maxZ else { return }
        let a = mapPoint(SIMD3<Float>(rect.minX, 0, rect.minZ), size: size)
        let b = mapPoint(SIMD3<Float>(rect.maxX, 0, rect.maxZ), size: size)
        let box = CGRect(
            x: min(a.x, b.x),
            y: min(a.y, b.y),
            width: max(1.0, abs(b.x - a.x)),
            height: max(1.0, abs(b.y - a.y)))
        context.fill(Path(box), with: .color(color))
    }

    @MainActor
    private func mapPoint(_ position: SIMD3<Float>, size: CGSize) -> CGPoint {
        let win = mapWindow()
        let spanX = max(1, win.maxX - win.minX)
        let spanZ = max(1, win.maxZ - win.minZ)
        let nx = (position.x - win.minX) / spanX
        let nz = (position.z - win.minZ) / spanZ
        return CGPoint(
            x: CGFloat(nx) * size.width,
            y: CGFloat(nz) * size.height)
    }

    @MainActor
    private func pinColor(_ kind: CityPinKind) -> Color {
        // Named SwiftUI colours stay the defaults; a pack
        // can recolour each pin kind through uiColors.
        switch kind {
        case .club: return HUDTheme.uiColor("map.pin.club", fallback: .pink)
        case .stadium: return HUDTheme.uiColor("map.pin.stadium", fallback: .orange)
        case .cafe: return HUDTheme.uiColor("map.pin.cafe", fallback: .yellow)
        case .restaurant: return HUDTheme.uiColor("map.pin.restaurant", fallback: .red)
        case .fastFood: return HUDTheme.uiColor("map.pin.fastFood", fallback: .mint)
        case .plaza: return HUDTheme.uiColor("map.pin.plaza", fallback: .cyan)
        case .beach: return HUDTheme.uiColor("map.pin.beach", [0.95, 0.82, 0.42])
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
                            Image(systemName: VelvetPackStore.text("text.hud.icon.coins", "dollarsign.circle.fill"))
                                .font(.system(size: CGFloat(VelvetPackStore.number("hud.statusFontSize", 13)), weight: .bold))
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
                    .accessibilityLabel("\(VelvetPackStore.text("text.hud.wallet", "Wallet")) \(viewModel.coins) \(VelvetPackStore.text("text.hud.coins", "coins"))")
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

            if VelvetPackStore.flag("hud.showNearestNPC", true),
               !viewModel.nearestNPCName.isEmpty {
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
                Image(systemName: VelvetPackStore.text("text.hud.icon.menu", "line.3.horizontal"))
                    .font(.system(size: CGFloat(VelvetPackStore.number("hud.menuIconSize", 13)), weight: .bold))
                    .foregroundStyle(HUDTheme.gold)
                Text(VelvetPackStore.text("text.hud.menu", "MENU"))
                    .font(.system(size: CGFloat(VelvetPackStore.number("hud.menuFontSize", 12)), weight: .heavy, design: .rounded))
                    .tracking(0.8)
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 12)
            .frame(height: CGFloat(VelvetPackStore.number("hud.menuButtonHeight", 34)))
            .background(HUDTheme.panelFill)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(HUDTheme.border, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.55), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(VelvetPackStore.text("text.hud.menuAccessibility", "Menu"))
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
    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(VelvetPackStore.text("text.hud.menu", "MENU"))
                    .font(.system(size: CGFloat(VelvetPackStore.number("hud.menuTitleFontSize", 14)), weight: .heavy, design: .rounded))
                    .tracking(1.2)
                    .foregroundStyle(HUDTheme.gold)
                Spacer()
                Button(action: onClose) {
                    Image(systemName: VelvetPackStore.text("text.hud.icon.close", "xmark"))
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(width: 28, height: 28)
                        .background(HUDTheme.surfaceFill)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(VelvetPackStore.text("text.hud.closeMenu", "Close menu"))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)

            Divider()
                .background(Color.white.opacity(0.12))

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    if VelvetPackStore.flag("menu.showPlayerSection", true) {
                    menuSection(VelvetPackStore.text("text.menu.playerSection", "PLAYER & STYLE")) {
                        if VelvetPackStore.flag("menu.showCreator", true) {
                            menuRow(VelvetPackStore.text("text.menu.creator", "Creator"), VelvetPackStore.text("text.menu.icon.creator", "person.fill"), onCreator)
                        }
                        if VelvetPackStore.flag("menu.showShop", true) {
                            menuRow(VelvetPackStore.text("text.menu.shop", "Shop"), VelvetPackStore.text("text.menu.icon.shop", "bag.fill"), onShop)
                        }
                        if VelvetPackStore.flag("menu.showBag", true) {
                            menuRow(VelvetPackStore.text("text.menu.bag", "Bag"), VelvetPackStore.text("text.menu.icon.bag", "backpack.fill"), onBag)
                        }
                        if VelvetPackStore.flag("menu.showWallet", true) {
                            menuRow(VelvetPackStore.text("text.menu.wallet", "Wallet"), VelvetPackStore.text("text.menu.icon.wallet", "creditcard.fill"), onWallet)
                        }
                    }
                    }
                    if VelvetPackStore.flag("menu.showCitySection", true) {
                    menuSection(VelvetPackStore.text("text.menu.citySection", "CITY & TRAVEL")) {
                        if VelvetPackStore.flag("menu.showCars", true) {
                            menuRow(VelvetPackStore.text("text.menu.cars", "Cars"), VelvetPackStore.text("text.menu.icon.cars", "car.fill"), onCars)
                        }
                        Menu {
                            ForEach(Venue.allCases) { venue in
                                Button {
                                    viewModel.switchVenueFromMenu(venue)
                                    onClose()
                                } label: {
                                    if venue == viewModel.currentVenue {
                                        Label(venue.displayName,
                                              systemImage: VelvetPackStore.text("text.menu.icon.currentVenue", "checkmark"))
                                    } else {
                                        Text(venue.displayName)
                                    }
                                }
                            }
                        } label: {
                            menuLabel(
                                viewModel.currentVenue == .club
                                    ? VelvetPackStore.text("text.menu.switchToStreet", "Switch to Street")
                                    : VelvetPackStore.text("text.menu.switchVenue", "Switch Venue"),
                                VelvetPackStore.text("text.menu.icon.switchVenue", "mappin.and.ellipse"),
                                trailing: viewModel.currentVenue.displayName)
                        }
                    }
                    }
                    if VelvetPackStore.flag("menu.showDisplaySection", true) {
                    menuSection(VelvetPackStore.text("text.menu.displaySection", "DISPLAY & AUDIO")) {
                        Button {
                            viewModel.toggleAudioMute()
                        } label: {
                            menuLabel(
                                viewModel.audioMuted ? VelvetPackStore.text("text.menu.muted", "Muted") : VelvetPackStore.text("text.menu.sound", "Sound"),
                                viewModel.audioMuted
                                    ? VelvetPackStore.text("text.menu.icon.muted", "speaker.slash.fill")
                                    : VelvetPackStore.text("text.menu.icon.sound", "speaker.wave.2.fill"),
                                trailing: viewModel.audioMuted ? VelvetPackStore.text("text.common.off", "OFF") : VelvetPackStore.text("text.common.on", "ON"),
                                trailingActive: !viewModel.audioMuted)
                        }
                        .buttonStyle(.plain)

                        Button {
                            viewModel.toggleDebugHUD()
                        } label: {
                            menuLabel(
                                VelvetPackStore.text("text.menu.fpsReadout", "FPS Readout"),
                                VelvetPackStore.text("text.menu.icon.fps", "speedometer"),
                                trailing: viewModel.showDebugHUD ? VelvetPackStore.text("text.common.on", "ON") : VelvetPackStore.text("text.common.off", "OFF"),
                                trailingActive: viewModel.showDebugHUD)
                        }
                        .buttonStyle(.plain)

                        Button {
                            viewModel.clearDeviceCache()
                        } label: {
                            menuLabel(
                                VelvetPackStore.text("text.menu.clearCache", "Clear Cache"),
                                VelvetPackStore.text("text.menu.icon.clearCache", "internaldrive.fill"),
                                trailing: viewModel.cacheSummary)
                        }
                        .buttonStyle(.plain)
                    }
                    }

                    menuSection("REAL-WORLD MIAMI 3D") {
                        Google3DTilesMenuSection(viewModel: viewModel)
                    }
                }
                .padding(CGFloat(VelvetPackStore.number("hud.menuPanelPadding", 14)))
            }
        }
        .frame(width: CGFloat(VelvetPackStore.number("hud.menuPanelWidth", 268)))
        .background(HUDTheme.panelFill)
        .foregroundStyle(.white)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(HUDTheme.borderGold, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.65), radius: 14, y: 6)
    }

    @MainActor
    private func menuSection<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: CGFloat(VelvetPackStore.number("hud.menuSectionFontSize", 10)), weight: .heavy, design: .rounded))
                .tracking(CGFloat(VelvetPackStore.number("hud.menuSectionTracking", 1.0)))
                .foregroundStyle(HUDTheme.gold.opacity(0.85))
            content()
        }
    }

    @MainActor
    private func menuRow(_ title: String, _ symbol: String,
                         _ action: @escaping () -> Void)
        -> some View {
        Button(action: action) {
            menuLabel(title, symbol)
        }
        .buttonStyle(.plain)
    }

    @MainActor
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
                Image(systemName: VelvetPackStore.text("text.menu.icon.chevron", "chevron.right"))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.35))
            }
        }
        .padding(.horizontal, 10)
        .frame(height: CGFloat(VelvetPackStore.number("hud.menuRowHeight", 38)))
        .background(HUDTheme.surfaceFill)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }
}

/// Settings controls for live Google Photorealistic 3D Tiles inside Menu.
struct Google3DTilesMenuSection: View {
    @ObservedObject var viewModel: GameViewModel
    @State private var draftKey: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                viewModel.toggleRealWorldMiami()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "globe.americas.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(HUDTheme.gold)
                        .frame(width: 22)
                    Text("Google 3D Miami")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Text(viewModel.realWorldMiamiEnabled ? "ON" : "OFF")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .foregroundStyle(viewModel.realWorldMiamiEnabled ? .black : .white.opacity(0.85))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(viewModel.realWorldMiamiEnabled ? HUDTheme.gold : Color.white.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                }
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background(HUDTheme.surfaceFill)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.08), lineWidth: 1))
            }
            .buttonStyle(.plain)

            if viewModel.realWorldMiamiEnabled {
                Button {
                    viewModel.toggleRealWorldMiamiHybrid()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "square.stack.3d.up.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(HUDTheme.gold)
                            .frame(width: 22)
                        Text("2-Zone Hybrid Street")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        Text(viewModel.realWorldMiamiHybrid ? "ON" : "RAW")
                            .font(.system(size: 10, weight: .heavy, design: .rounded))
                            .foregroundStyle(viewModel.realWorldMiamiHybrid ? .black : .white.opacity(0.85))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(viewModel.realWorldMiamiHybrid ? HUDTheme.gold : Color.white.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 34)
                    .background(HUDTheme.surfaceFill)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.white.opacity(0.08), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                SecureField("Google Key or Cesium Token", text: $draftKey)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(.white)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 8)
                    .frame(height: 32)
                    .background(Color.black.opacity(0.35))
                    .clipShape(RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.white.opacity(0.14), lineWidth: 1))

                Button {
                    if let pasted = UIPasteboard.general.string {
                        draftKey = pasted.trimmingCharacters(in: .whitespacesAndNewlines)
                        viewModel.setGoogle3DTilesAPIKey(draftKey)
                    }
                } label: {
                    Text("Paste")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .frame(height: 32)
                        .background(Color.white.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)

                Button {
                    viewModel.setGoogle3DTilesAPIKey(draftKey)
                } label: {
                    Text("Save")
                        .font(.system(size: 10, weight: .heavy, design: .rounded))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 8)
                        .frame(height: 32)
                        .background(HUDTheme.gold)
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                Circle()
                    .fill((viewModel.google3DTilesStatus.hasPrefix("Live")
                           || viewModel.google3DTilesStatus.hasPrefix("Hybrid"))
                          ? Color.green
                          : (viewModel.google3DTilesStatus.hasPrefix("Error") ? Color.red : HUDTheme.gold))
                    .frame(width: 6, height: 6)
                Text(viewModel.google3DTilesStatus)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(.white.opacity(0.78))
                    .lineLimit(2)
            }
            .padding(.horizontal, 4)

            if viewModel.realWorldMiamiEnabled {
                HStack(spacing: 6) {
                    Text(viewModel.realWorldMiamiHybrid ? "Skyline Height" : "Ground Height")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.72))
                    Spacer()
                    Button {
                        viewModel.nudgeGoogle3DTilesHeight(-0.5)
                    } label: {
                        Text("-0.5m")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)

                    Text(String(format: "%+.1fm", viewModel.google3DTilesHeightOffset))
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                        .foregroundStyle(HUDTheme.gold)
                        .frame(minWidth: 42)

                    Button {
                        viewModel.nudgeGoogle3DTilesHeight(0.5)
                    } label: {
                        Text("+0.5m")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.14))
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
                .background(HUDTheme.surfaceFill)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .onAppear {
            if draftKey.isEmpty {
                draftKey = viewModel.google3DTilesAPIKey
            }
        }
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
            if opacity > VelvetPackStore.number("hud.placeFadeLabelThreshold", 0.82), !label.isEmpty {
                VStack(spacing: 10) {
                    Text(VelvetPackStore.text("text.hud.gameTitle", "VELVET CITY"))
                        .font(.system(size: CGFloat(VelvetPackStore.number("hud.placeFadeTitleSize", 18)), weight: .heavy, design: .rounded))
                        .tracking(CGFloat(VelvetPackStore.number("hud.placeFadeTitleTracking", 3)))
                        .foregroundStyle(HUDTheme.gold)
                    ProgressView()
                        .tint(.white)
                    Text(label)
                        .font(.subheadline.weight(.semibold))
                }
                .foregroundStyle(.white)
            }
        }
        .allowsHitTesting(opacity > VelvetPackStore.number("hud.placeFadeHitThreshold", 0.04))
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
                "\(VelvetPackStore.text("text.hud.clockAccessibility", "Velvet City time")) \(viewModel.cityClockTime), \(viewModel.cityClockPhase)")

            Rectangle()
                .fill(Color.white.opacity(0.16))
                .frame(width: 1, height: 16)

            Button {
                viewModel.toggleAudioMute()
            } label: {
                Image(systemName: viewModel.audioMuted
                      ? VelvetPackStore.text("text.menu.icon.muted", "speaker.slash.fill")
                      : VelvetPackStore.text("text.menu.icon.sound", "speaker.wave.2.fill"))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(
                        viewModel.audioMuted
                            ? Color.white.opacity(0.45)
                            : Color.white)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(viewModel.audioMuted ? VelvetPackStore.text("text.menu.muted", "Muted") : VelvetPackStore.text("text.menu.sound", "Sound"))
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
                    Button(VelvetPackStore.text("text.common.close", "Close"), action: onClose)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(HUDTheme.gold)
                }
                Text(viewModel.cityClockDetail)
                    .font(.caption)
                    .opacity(0.9)
                Text(VelvetPackStore.text("text.hud.clockDetail", "Velvet City runs at 1 minute per second. A full day lasts 24 minutes."))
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
        CityFullMapView(viewModel: viewModel, onClose: onClose)
    }
}

// Eagle reference HUD: transparent, no dark plates.
// Every section, dock item, label, icon and size is
// remote-configurable. The minimap is NOT on the HUD
// by default (Allen): hud.showMinimap defaults false
// and the map opens only from the Map dock button.
struct EagleHUD: View {
    @ObservedObject var viewModel: GameViewModel
    var onWallet: () -> Void
    var onMenu: () -> Void
    var onChat: () -> Void
    var onCreator: () -> Void
    var onMap: () -> Void
    var onShop: () -> Void

    @MainActor private var name: String {
        viewModel.appearance.gender == .female
            ? VelvetPackStore.text("text.hud.playerNameFemale", "Ava Monroe")
            : VelvetPackStore.text("text.hud.playerNameMale", "Leon Hart")
    }
    private var level: Int {
        max(1, viewModel.jobProgress.values.reduce(0) { $0 + $1.completions } + 1)
    }

    var body: some View {
        ZStack {
            VStack {
                HStack(alignment: .top, spacing: 12) {
                    leftColumn.serverUI("hud.left")
                    Spacer()
                    rightColumn.serverUI("hud.right")
                }
                Spacer()
                if VelvetPackStore.flag("hud.showDock", true) {
                    HStack(alignment: .bottom) {
                        Spacer()
                        dockRow.serverUI("hud.dock")
                        Spacer()
                    }
                }
            }
            .padding(.horizontal, CGFloat(VelvetPackStore.number("hud.paddingHorizontal", 14)))
            .padding(.top, CGFloat(VelvetPackStore.number("hud.paddingTop", 8)))
            .padding(.bottom, CGFloat(VelvetPackStore.number("hud.paddingBottom", 8)))
            .shadow(color: .black.opacity(VelvetPackStore.number("hud.shadowOpacity", 0.75)),
                    radius: CGFloat(VelvetPackStore.number("hud.shadowRadius", 3)), y: 1)

            if viewModel.mapWaypoint != nil {
                VStack {
                    WaypointHUDChip(viewModel: viewModel, onTap: onMap)
                    Spacer()
                }
                .padding(.top, 52)
            }

            // Off by default; see hud.showMinimap note above.
            if VelvetPackStore.flag("hud.showMinimap", false) {
                VStack {
                    HStack {
                        Spacer()
                        CityMinimapView(
                            viewModel: viewModel, expanded: false,
                            compactSide: CGFloat(VelvetPackStore.number("hud.minimapSize", 112)),
                            onTap: onMap)
                    }
                    Spacer()
                }
                .padding(.top, CGFloat(VelvetPackStore.number("hud.minimapTopPadding", 92)))
                .padding(.trailing, CGFloat(VelvetPackStore.number("hud.minimapTrailingPadding", 14)))
            }
        }
    }

    @MainActor private var leftColumn: some View {
        VStack(alignment: .leading, spacing: 5) {
            if VelvetPackStore.flag("hud.showProfile", true) {
                HStack(spacing: 8) {
                    ZStack {
                        Circle().fill(LinearGradient(
                            colors: [HUDTheme.rose,
                                     HUDTheme.uiColor("hud.avatarGradientEnd", fallback: .purple)],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                        Image(systemName: VelvetPackStore.text("text.hud.icon.avatar", "person.fill"))
                            .foregroundStyle(.white)
                    }
                    .frame(width: CGFloat(VelvetPackStore.number("hud.avatarSize", 42)),
                           height: CGFloat(VelvetPackStore.number("hud.avatarSize", 42)))
                    .overlay(Circle().stroke(
                        HUDTheme.rose,
                        lineWidth: CGFloat(VelvetPackStore.number("hud.avatarRingWidth", 2))))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name)
                            .font(.system(size: CGFloat(VelvetPackStore.number("hud.playerNameFontSize", 15)), weight: .bold))
                            .foregroundStyle(.white)
                        Text("\(VelvetPackStore.text("text.hud.levelPrefix", "Lv.")) \(level)")
                            .font(.system(size: CGFloat(VelvetPackStore.number("hud.levelFontSize", 11)), weight: .semibold))
                            .foregroundStyle(.white.opacity(VelvetPackStore.number("hud.secondaryTextOpacity", 0.85)))
                        Capsule().fill(.white.opacity(VelvetPackStore.number("hud.moodBarTrackOpacity", 0.25)))
                            .frame(width: CGFloat(VelvetPackStore.number("hud.moodBarWidth", 82)),
                                   height: CGFloat(VelvetPackStore.number("hud.moodBarHeight", 4)))
                            .overlay(alignment: .leading) {
                                Capsule().fill(HUDTheme.rose)
                                    .frame(width: CGFloat(VelvetPackStore.number("hud.moodBarWidth", 82)) * CGFloat(min(100, max(0, viewModel.mood))) / 100,
                                           height: CGFloat(VelvetPackStore.number("hud.moodBarHeight", 4)))
                            }
                    }
                }
            }
            if VelvetPackStore.flag("hud.showQuest", true) {
                Text(VelvetPackStore.text("text.hud.mainQuest", "Main Quest"))
                    .font(.system(size: CGFloat(VelvetPackStore.number("hud.questTitleFontSize", 13)), weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.top, 4)
                Label(viewModel.jobBanner.isEmpty
                        ? VelvetPackStore.text("text.hud.defaultQuest", "Meet Mia at Velvet Club")
                        : viewModel.jobBanner,
                      systemImage: VelvetPackStore.text("text.hud.icon.quest", "diamond.fill"))
                    .font(.system(size: CGFloat(VelvetPackStore.number("hud.questFontSize", 11)), weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                Text(VelvetPackStore.text("text.hud.questProgress", "0 / 1"))
                    .font(.system(size: CGFloat(VelvetPackStore.number("hud.questFontSize", 11))))
                    .foregroundStyle(.white.opacity(VelvetPackStore.number("hud.secondaryTextOpacity", 0.85)))
            }
            if VelvetPackStore.flag("hud.showSocial", true) {
                Label(VelvetPackStore.text("text.hud.social", "Social"),
                      systemImage: VelvetPackStore.text("text.hud.icon.social", "heart.fill"))
                    .font(.system(size: CGFloat(VelvetPackStore.number("hud.socialTitleFontSize", 12)), weight: .bold))
                    .foregroundStyle(.white)
                Text(viewModel.nearestNPCName.isEmpty
                        ? VelvetPackStore.text("text.hud.reputation", "Reputation: Rising")
                        : "\(viewModel.nearestNPCName) · \(viewModel.nearestStage)")
                    .font(.system(size: CGFloat(VelvetPackStore.number("hud.socialFontSize", 11))))
                    .foregroundStyle(.white.opacity(VelvetPackStore.number("hud.socialTextOpacity", 0.9)))
            }
        }
    }

    @MainActor private var rightColumn: some View {
        VStack(alignment: .trailing, spacing: 5) {
            if VelvetPackStore.flag("hud.showCurrency", true) {
                HStack(spacing: CGFloat(VelvetPackStore.number("hud.currencySpacing", 14))) {
                    Button(action: onWallet) {
                        HStack(spacing: 4) {
                            Image(systemName: VelvetPackStore.text("text.hud.icon.coins", "dollarsign.circle.fill"))
                                .foregroundStyle(HUDTheme.uiColor("hud.coinIcon", fallback: .yellow))
                            Text("\(viewModel.coins) +").bold()
                        }
                    }
                    HStack(spacing: 4) {
                        Image(systemName: VelvetPackStore.text("text.hud.icon.gems", "diamond.fill"))
                            .foregroundStyle(HUDTheme.uiColor("hud.gemIcon", fallback: .pink))
                        Text("\(viewModel.mood) +").bold()
                    }
                    if VelvetPackStore.flag("hud.showChatIcon", true) {
                        Button(action: onChat) {
                            Image(systemName: VelvetPackStore.text("text.hud.icon.chat", "envelope.fill"))
                                .foregroundStyle(HUDTheme.uiColor("hud.chatIcon", fallback: .pink))
                        }
                    }
                    if VelvetPackStore.flag("hud.showBellIcon", true) {
                        Button(action: onMenu) {
                            Image(systemName: VelvetPackStore.text("text.hud.icon.bell", "bell.fill"))
                                .foregroundStyle(HUDTheme.uiColor("hud.bellIcon", fallback: .yellow))
                        }
                    }
                    if VelvetPackStore.flag("hud.showSettingsIcon", true) {
                        Button(action: onMenu) {
                            Image(systemName: VelvetPackStore.text("text.hud.icon.settings", "gearshape.fill"))
                                .foregroundStyle(.white)
                        }
                    }
                }
                .font(.system(size: CGFloat(VelvetPackStore.number("hud.currencyFontSize", 14))))
                .foregroundStyle(.white)
                .buttonStyle(.plain)
            }
            if VelvetPackStore.flag("hud.showClock", true) {
                Text(viewModel.cityClockTime)
                    .font(.system(size: CGFloat(VelvetPackStore.number("hud.clockFontSize", 14)), weight: .bold))
                    .foregroundStyle(.white)
                Text(viewModel.cityClockPhase)
                    .font(.system(size: CGFloat(VelvetPackStore.number("hud.clockPhaseFontSize", 11))))
                    .foregroundStyle(.white.opacity(VelvetPackStore.number("hud.socialTextOpacity", 0.9)))
            }
            if VelvetPackStore.flag("hud.showLocation", true) {
                Text(viewModel.hudLocationName)
                    .font(.system(size: CGFloat(VelvetPackStore.number("hud.locationFontSize", 11))))
                    .foregroundStyle(.white.opacity(VelvetPackStore.number("hud.socialTextOpacity", 0.9)))
            }
        }
    }

    @MainActor private var dockRow: some View {
        HStack(spacing: CGFloat(VelvetPackStore.number("hud.dockSpacing", 18))) {
            if VelvetPackStore.flag("hud.dock.phone", true) {
                dock(VelvetPackStore.text("text.hud.phone", "Phone"),
                     VelvetPackStore.text("text.hud.icon.phone", "iphone"),
                     HUDTheme.uiColor("hud.dock.phone", fallback: .cyan), onMenu)
            }
            if VelvetPackStore.flag("hud.dock.camera", true) {
                dock(VelvetPackStore.text("text.hud.camera", "Camera"),
                     VelvetPackStore.text("text.hud.icon.camera", "camera.fill"),
                     HUDTheme.uiColor("hud.dock.camera", fallback: .cyan), onMap)
            }
            if VelvetPackStore.flag("hud.dock.social", true) {
                dock(VelvetPackStore.text("text.hud.social", "Social"),
                     VelvetPackStore.text("text.hud.icon.dockSocial", "person.2.fill"),
                     HUDTheme.uiColor("hud.dock.social", fallback: .orange), onChat)
            }
            if VelvetPackStore.flag("hud.dock.outfit", true) {
                dock(VelvetPackStore.text("text.hud.outfit", "Outfit"),
                     VelvetPackStore.text("text.hud.icon.outfit", "tshirt.fill"),
                     HUDTheme.uiColor("hud.dock.outfit", fallback: .pink), onCreator)
            }
            if VelvetPackStore.flag("hud.dock.map", true) {
                dock(VelvetPackStore.text("text.hud.map", "Map"),
                     VelvetPackStore.text("text.hud.icon.map", "mappin.circle.fill"),
                     HUDTheme.uiColor("hud.dock.map", fallback: .green), onMap)
            }
            if VelvetPackStore.flag("hud.dock.shop", true) {
                dock(VelvetPackStore.text("text.hud.shop", "Shop"),
                     VelvetPackStore.text("text.hud.icon.shop", "star.fill"),
                     HUDTheme.uiColor("hud.dock.shop", fallback: .yellow), onShop)
            }
        }
        .padding(.bottom, CGFloat(VelvetPackStore.number("hud.dockBottomPadding", 4)))
    }

    @MainActor
    private func dock(_ t: String, _ s: String, _ c: Color,
                      _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            VStack(spacing: 2) {
                Image(systemName: s)
                    .font(.system(size: CGFloat(VelvetPackStore.number("hud.dockIconSize", 20)), weight: .bold))
                    .foregroundStyle(c)
                Text(t)
                    .font(.system(size: CGFloat(VelvetPackStore.number("hud.dockLabelFontSize", 9)), weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(t)
    }
}
