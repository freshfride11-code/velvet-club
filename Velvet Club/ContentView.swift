//
//  ContentView.swift
//  Velvet Club
//
//  The venue screen: RealityKit scene, HUD with the current
//  venue name, venue menu for testing, door Enter prompt,
//  thumbstick, camera drag and the Dance / Emote / Chat
//  buttons. Every control does something real. No
//  decorative buttons.
//

import RealityKit
import SwiftUI
import UIKit

struct ContentView: View {
    @StateObject private var viewModel = GameViewModel()
    @State private var lastDragLocation: CGPoint?
    @State private var activeSheet: ActiveSheet?
    @State private var cityMapExpanded = false
    @State private var showCityMenu = false
    @State private var socialDockExpanded = false
    @State private var npcQuickExpanded = false
    @AppStorage("vc.creator.done") private var creatorDone = false

    /// One sheet slot for chat, creator, shop, wallet,
    /// decor and jobs, so sheets never fight over presentation.
    enum ActiveSheet: Identifiable {
        case chat, creator, shop, wallet, dealership, bag, decor, graphics
        case job(JobKind)
        case venue(String)

        var id: String {
            switch self {
            case .chat: return "chat"
            case .creator: return "creator"
            case .shop: return "shop"
            case .wallet: return "wallet"
            case .dealership: return "dealership"
            case .bag: return "bag"
            case .decor: return "decor"
            case .graphics: return "graphics"
            case .job(let kind): return "job-\(kind.rawValue)"
            case .venue(let id): return "venue-\(id)"
            }
        }
    }

    var body: some View {
        ZStack {
            scene
            clubVignette
            cameraDragLayer
            hud
            if viewModel.isDriving && viewModel.graphicsQuality.motionBlurApprox && viewModel.drivingSpeedKmh > 35 {
                SpeedBlurOverlay(speedKmh: viewModel.drivingSpeedKmh)
            }
            if viewModel.showDebugHUD && !viewModel.isLoadingAssets {
                fpsBenchmarkOverlay
            }
            jobBanner
            cityToastBanner
            controls
            npcSpeechOverlay
            emotionBannerOverlay
            emoteOverlay
            if showCityMenu {
                cityMenuOverlay
            }
            loadingOverlay
            PlaceFadeOverlay(
                opacity: viewModel.placeFadeOpacity,
                label: viewModel.placeFadeLabel)
                .animation(.easeInOut(duration: viewModel.placeFadeDuration),
                           value: viewModel.placeFadeOpacity)
            if cityMapExpanded {
                CityMapOverlay(viewModel: viewModel) {
                    cityMapExpanded = false
                }
            }
            if viewModel.showCityClockInfo {
                CityClockInfoCard(viewModel: viewModel) {
                    viewModel.showCityClockInfo = false
                }
            }
        }
        .background(Color(red: 0.42, green: 0.70, blue: 0.94))
        .sheet(item: $activeSheet, onDismiss: {
            viewModel.showChat = false
        }) { sheet in
            switch sheet {
            case .chat:
                return AnyView(ChatSheetView(viewModel: viewModel))
            case .creator:
                return AnyView(CreatorSheetView(
                    viewModel: viewModel,
                    onApply: { creatorDone = true }))
            case .shop:
                return AnyView(ShopSheetView(viewModel: viewModel))
            case .wallet:
                return AnyView(WalletSheetView(viewModel: viewModel))
            case .dealership:
                return AnyView(CarDealershipView(viewModel: viewModel))
            case .bag:
                return AnyView(BagSheetView(viewModel: viewModel))
            case .decor:
                return AnyView(ApartmentDecorSheet(viewModel: viewModel))
            case .graphics:
                return AnyView(GraphicsSettingsView(viewModel: viewModel))
            case .job(let kind):
                return AnyView(JobSheetView(
                    viewModel: viewModel, kind: kind))
            case .venue:
                if let venue = viewModel.activeVenueSpot {
                    return AnyView(VenueOrderSheet(
                        viewModel: viewModel, venue: venue))
                }
                return AnyView(BagSheetView(viewModel: viewModel))
            }
        }
        .task {
            // Pre-game creator: first launch opens the
            // creator before free play. Apply marks it done.
            guard !creatorDone else { return }
            try? await Task.sleep(nanoseconds: 600_000_000)
            if !creatorDone && activeSheet == nil {
                activeSheet = .creator
            }
        }
        .onChange(of: viewModel.showChat) { _, showing in
            if showing {
                activeSheet = .chat
            }
        }
    }

    // MARK: - 3D scene

    private var scene: some View {
        // RealityView exposes no frame rate setting.
        // The 30 FPS cap lives on the CADisplayLink and
        // software gate in GameViewModel.startLoop/step.
        RealityView { content in
            // Built synchronously, so the club is there on frame one.
            content.add(viewModel.buildScene())
        }
        .ignoresSafeArea()
        .onAppear {
            RenderScale.applyToVisibleMetalLayers()
        }
    }

    /// Club depth vignette: dark corners and distance
    /// falloff like the reference photos, centre stays
    /// clear. Stands in for haze depth and exposure
    /// contrast, transparent planes rendered solid on
    /// device before so they are not used.
    private var clubVignette: some View {
        Group {
            if viewModel.currentVenue == .club {
                RadialGradient(
                    colors: [Color.clear,
                             Color.black.opacity(0.18),
                             Color.black.opacity(0.62)],
                    center: .center,
                    startRadius: 180, endRadius: 620)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
    }

    /// Full-screen drag that orbits the camera. Sits under the HUD
    /// and controls, so buttons and the thumbstick keep priority.
    private var cameraDragLayer: some View {
        Color.clear
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        if let last = lastDragLocation {
                            viewModel.orbitCamera(
                                deltaX: Float(value.location.x - last.x),
                                deltaY: Float(value.location.y - last.y))
                        }
                        lastDragLocation = value.location
                    }
                    .onEnded { _ in
                        lastDragLocation = nil
                    }
            )
    }

    // MARK: - HUD

    private var hud: some View {
        EagleHUD(viewModel: viewModel,
            onWallet: { activeSheet = .wallet },
            onMenu: { showCityMenu.toggle() },
            onChat: { viewModel.openChat() },
            onCreator: { activeSheet = .creator },
            onMap: { cityMapExpanded = true },
            onShop: { activeSheet = .shop })
    }

    private var emotionBannerOverlay: some View {
        VStack {
            if let banner = viewModel.activeEmotionBanner {
                SimsEmotionPopupView(banner: banner)
                    .id(banner.id)
                    .padding(.top, 54)
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            }
            Spacer()
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.72), value: viewModel.activeEmotionBanner?.id)
        .allowsHitTesting(false)
    }

    private var npcSpeechOverlay: some View {
        VStack {
            Spacer()
            if let bubble = viewModel.activeSpeechBubble {
                NPCSpeechBubbleView(bubble: bubble) {
                    viewModel.playUITap()
                    viewModel.activeSpeechBubble = nil
                    viewModel.openChat()
                }
                .id(bubble.id)
                .padding(.horizontal, 24)
                .padding(.bottom, 92)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.78), value: viewModel.activeSpeechBubble?.id)
    }

    private var debugReadout: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text("\(viewModel.framesPerSecond)/\(viewModel.frameRateCap) fps cap")
            Text(viewModel.deviceTierLabel)
            Text(viewModel.assetStatus)
                .font(.caption2)
                .opacity(0.7)
        }
        .font(.caption.monospacedDigit())
        .foregroundStyle(.white.opacity(0.8))
        .allowsHitTesting(false)
    }

    /// Live Velvet City clock and mute bar, centred under
    /// the top edge so it stays clear of the status plate
    /// and the Menu button.
    private var cityClockCorner: some View {
        VStack {
            CityClockPill(viewModel: viewModel)
                .padding(.top, 10)
            Spacer()
        }
        .opacity(viewModel.isLoadingAssets ? 0 : 1)
        .allowsHitTesting(!viewModel.isLoadingAssets)
    }

    private var fpsBenchmarkOverlay: some View {
        VStack {
            HStack(spacing: 8) {
                Text("\(viewModel.framesPerSecond)/\(viewModel.frameRateCap) FPS")
                    .font(.system(size: 11, weight: .heavy, design: .rounded).monospacedDigit())
                    .foregroundStyle(
                        viewModel.framesPerSecond >= max(24, viewModel.frameRateCap - 6)
                            ? Color.green : HUDTheme.gold
                    )
                Text(String(format: "%.1f ms", viewModel.frameTimeMs))
                    .font(.system(size: 10.5, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.92))
                Text(viewModel.deviceTierLabel)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.76))
                Text("\(viewModel.graphicsQuality.enabledCount)/11 FX")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(viewModel.graphicsQuality.enabledCount > 0 ? HUDTheme.gold : .white.opacity(0.60))
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(HUDTheme.panelFill)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(HUDTheme.borderGold, lineWidth: 1))
            .padding(.top, 8)
            Spacer()
        }
        .allowsHitTesting(false)
    }

    private var cityMenuOverlay: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(0.32)
                .ignoresSafeArea()
                .onTapGesture { showCityMenu = false }
            CityMenuPanel(
                viewModel: viewModel,
                onCreator: {
                    showCityMenu = false
                    activeSheet = .creator
                },
                onShop: {
                    showCityMenu = false
                    activeSheet = .shop
                },
                onBag: {
                    showCityMenu = false
                    activeSheet = .bag
                },
                onWallet: {
                    showCityMenu = false
                    activeSheet = .wallet
                },
                onCars: {
                    showCityMenu = false
                    activeSheet = .dealership
                },
                onGraphics: {
                    showCityMenu = false
                    activeSheet = .graphics
                },
                onClose: { showCityMenu = false }
            )
            .padding(.top, 52)
            .padding(.bottom, 16)
            .padding(.trailing, 16)
        }
    }

    /// Job feedback and bottle route guidance, styled as a
    /// compact objective tracker under the top bar.
    private var jobBanner: some View {
        VStack(spacing: 6) {
            if viewModel.bottleRouteActive {
                objectivePlate(
                    icon: "flag.fill",
                    accent: HUDTheme.rose,
                    text: "Checkpoint \(viewModel.bottleCheckpointIndex + 1)/\(ClubLayout.bottleRoute.count): \(viewModel.bottleCheckpointLabel)",
                    badge: "\(viewModel.bottleCheckpointDistance) m")
            }
            if !viewModel.jobBanner.isEmpty {
                objectivePlate(
                    icon: "briefcase.fill",
                    accent: HUDTheme.gold,
                    text: viewModel.jobBanner,
                    badge: nil)
            }
            if viewModel.delivery.active {
                objectivePlate(
                    icon: "shippingbox.fill",
                    accent: HUDTheme.gold,
                    text: deliveryBannerText,
                    badge: nil)
            }
            Spacer()
        }
        .padding(.top, 52)
        .padding(.horizontal, 18)
        .allowsHitTesting(false)
    }

    private func objectivePlate(
        icon: String,
        accent: Color,
        text: String,
        badge: String?
    ) -> some View {
        HStack(spacing: 0) {
            Rectangle()
                .fill(accent)
                .frame(width: 3)
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(accent)
                Text(text)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                if let badge {
                    Text(badge)
                        .font(.system(size: 11, weight: .heavy, design: .rounded)
                            .monospacedDigit())
                        .foregroundStyle(HUDTheme.gold)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(HUDTheme.gold.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
        }
        .fixedSize(horizontal: true, vertical: true)
        .background(HUDTheme.panelFill)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(HUDTheme.border, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.55), radius: 6, y: 2)
    }

    private var deliveryBannerText: String {
        if viewModel.delivery.carrying {
            return "Deliver to \(viewModel.delivery.dropoffName)"
        }
        return "Pick up the order on Dining Row"
    }

    private var cityToastBanner: some View {
        VStack {
            Spacer()
            if !viewModel.cityToast.isEmpty {
                Text(viewModel.cityToast)
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(HUDTheme.panelFill)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(HUDTheme.borderGold, lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.55), radius: 8, y: 3)
                    .padding(.bottom, 118)
            }
        }
        .allowsHitTesting(false)
    }

    private var minimapCorner: some View {
        VStack {
            HStack {
                Spacer()
                CityMinimapView(
                    viewModel: viewModel, expanded: false) {
                    cityMapExpanded = true
                }
                .padding(.trailing, 16)
                .padding(.top, viewModel.showDebugHUD ? 118 : 54)
            }
            Spacer()
        }
        .opacity(viewModel.currentVenue == .street ? 1 : 0)
        .allowsHitTesting(viewModel.currentVenue == .street)
    }

    // MARK: - Controls

    private var controls: some View {
        VStack {
            Spacer()
            if viewModel.isDriving {
                drivingControls
            } else {
                walkingControls
            }
        }
    }

    private var walkingControls: some View {
        HStack(alignment: .bottom) {
            ThumbstickView { vector in
                if !viewModel.isSeated {
                    viewModel.stickVector = vector
                }
            }
            .opacity(viewModel.isSeated ? 0.35 : 1)
            .padding(.leading, 10)
            .padding(.bottom, 6)
            Spacer()
            VStack(alignment: .trailing, spacing: 10) {
                SimsNPCQuickBar(
                    viewModel: viewModel,
                    expanded: $npcQuickExpanded,
                    onOpenChat: { viewModel.openChat() })
                contextualActionButton
                CitySocialDock(
                    expanded: $socialDockExpanded,
                    onDance: { viewModel.startDance() },
                    onEmote: { viewModel.startEmote() },
                    onChat: { viewModel.openChat() })
            }
            .padding(.trailing, 20)
            .padding(.bottom, 16)
        }
    }

    /// One prominent nearby action. Door, delivery and
    /// venue prompts win over sit and jobs so the right
    /// edge never stacks a column of buttons.
    @ViewBuilder
    private var contextualActionButton: some View {
        if !viewModel.nearbyDoorLabel.isEmpty {
            actionButton(title: viewModel.nearbyDoorLabel,
                         symbol: "arrow.right.circle.fill",
                         width: 170) {
                viewModel.enterNearbyDoor()
            }
        } else if !viewModel.nearbyDeliveryLabel.isEmpty {
            actionButton(title: viewModel.nearbyDeliveryLabel,
                         symbol: "shippingbox.fill",
                         width: 180) {
                viewModel.handleDeliveryAction()
            }
        } else if !viewModel.nearbyVenuePrompt.isEmpty,
                  let venue = viewModel.activeVenueSpot {
            actionButton(title: viewModel.nearbyVenuePrompt,
                         symbol: "fork.knife",
                         width: 170) {
                activeSheet = .venue(venue.id)
            }
        } else if !viewModel.nearbyCarLabel.isEmpty {
            actionButton(title: viewModel.nearbyCarLabel,
                         symbol: "car.fill",
                         width: 170) {
                viewModel.enterCar()
            }
        } else if let kind = viewModel.nearbyShowroomKind {
            actionButton(
                title: "View \(kind.title) \(kind.price)",
                symbol: "car.side.fill",
                width: 210) {
                activeSheet = .dealership
            }
        } else if !viewModel.nearbyCheerLabel.isEmpty {
            actionButton(title: viewModel.nearbyCheerLabel,
                         symbol: "megaphone.fill",
                         width: 140) {
                viewModel.cheerAtArena()
            }
        } else if viewModel.bottleRouteActive {
            actionButton(title: "Cancel route",
                         symbol: "xmark.circle.fill",
                         width: 150) {
                viewModel.cancelBottleRoute()
            }
        } else if let job = viewModel.nearbyJob {
            actionButton(title: jobButtonTitle(job),
                         symbol: "briefcase.fill",
                         width: 150) {
                activeSheet = .job(job)
            }
        } else if viewModel.isSeated {
            actionButton(title: "Stand", symbol: "figure.stand") {
                viewModel.standUp()
            }
        } else if !viewModel.nearbySeatLabel.isEmpty {
            actionButton(title: "Sit", symbol: "chair.fill") {
                viewModel.sitDown()
            }
        } else if viewModel.currentVenue == .apartment {
            actionButton(title: "Decorate", symbol: "sofa.fill", width: 132) {
                activeSheet = .decor
            }
        }
    }

    /// Driving layout: thumbstick and steer buttons on
    /// the left, hold pedals on the right, speed and
    /// gear in the middle, horn, lights and exit above
    /// the pedals. Pedals are hold controls, release
    /// to lift off.
    private var drivingControls: some View {
        HStack(alignment: .bottom) {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    holdButton(title: "Left",
                               symbol: "arrow.left",
                               width: 76) { held in
                        viewModel.driveSteerButtons =
                            held ? -1 : 0
                    }
                    holdButton(title: "Right",
                               symbol: "arrow.right",
                               width: 76) { held in
                        viewModel.driveSteerButtons =
                            held ? 1 : 0
                    }
                }
                ThumbstickView { vector in
                    viewModel.stickVector = vector
                }
            }
            .padding(.leading, 22)
            .padding(.bottom, 18)
            Spacer()
            VStack(spacing: 2) {
                Text("\(viewModel.drivingSpeedKmh)")
                    .font(.system(size: 40, weight: .heavy,
                                  design: .rounded)
                        .monospacedDigit())
                    .foregroundStyle(.white)
                Text("KM/H  \(viewModel.drivingGear)")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .tracking(1)
                    .foregroundStyle(HUDTheme.gold)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .background(HUDTheme.panelFill)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(HUDTheme.borderGold, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.55), radius: 8, y: 3)
            .padding(.bottom, 18)
            Spacer()
            VStack(spacing: 10) {
                actionButton(title: "Exit Car",
                             symbol: "figure.walk",
                             width: 130) {
                    viewModel.exitCar()
                }
                HStack(spacing: 10) {
                    actionButton(title: "Horn",
                                 symbol: "speaker.wave.3.fill",
                                 width: 86) {
                        viewModel.honkCar()
                    }
                    actionButton(
                        title: viewModel.headlightsOn
                            ? "Lights On" : "Lights",
                        symbol: "lightbulb.fill",
                        width: 110) {
                        viewModel.toggleHeadlights()
                    }
                }
                HStack(alignment: .bottom, spacing: 10) {
                    holdButton(title: "Brake",
                               symbol: "octagon.fill",
                               width: 92, height: 92) { held in
                        viewModel.driveBrake = held ? 1 : 0
                    }
                    holdButton(title: "Gas",
                               symbol: "arrow.up.circle.fill",
                               width: 92, height: 128) { held in
                        viewModel.driveThrottle = held ? 1 : 0
                    }
                }
            }
            .padding(.trailing, 22)
            .padding(.bottom, 18)
        }
    }

    /// Press and hold control for pedals and steering.
    private func holdButton(title: String, symbol: String,
                            width: CGFloat,
                            height: CGFloat = 54,
                            onHeld: @escaping (Bool) -> Void)
        -> some View {
        HoldButton(title: title, symbol: symbol,
                   width: width, height: height,
                   onHeld: onHeld)
    }

    private func jobButtonTitle(_ job: JobKind) -> String {
        switch job {
        case .dj: return "Job: DJ set"
        case .bartender: return "Job: Bartender"
        case .bottleService: return "Job: Bottle service"
        }
    }

    private func actionButton(title: String, symbol: String,
                              width: CGFloat = 108,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(HUDTheme.gold)
                Text(title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .frame(minWidth: width, minHeight: 42, maxHeight: 42)
            .background(HUDTheme.panelFill)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(HUDTheme.borderGold, lineWidth: 1.25)
            )
            .shadow(color: .black.opacity(0.55), radius: 6, y: 2)
        }
        .buttonStyle(.plain)
    }

    /// Velvet City loading screen. Covers the scene
    /// from the first frame and blocks all input until
    /// the club, player and club cast rigs are resident,
    /// checked against the memory watermark. Progress is
    /// real milestones from the loader, never a fake timer.
    private var loadingOverlay: some View {
        Group {
            if viewModel.isLoadingAssets {
                ZStack {
                    LinearGradient(
                        colors: [Color(red: 0.04, green: 0.02,
                                       blue: 0.10),
                                 Color(red: 0.10, green: 0.02,
                                       blue: 0.16),
                                 Color.black],
                        startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea()
                    VStack(spacing: 18) {
                        Spacer()
                        Text("VELVET CITY")
                            .font(.system(size: 44, weight: .heavy,
                                          design: .rounded))
                            .foregroundStyle(.white)
                            .tracking(6)
                        Text("Preparing the club and cast")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(HUDTheme.gold)
                        Spacer()
                        VStack(spacing: 10) {
                            ProgressView(
                                value: viewModel.loadingProgress)
                                .progressViewStyle(.linear)
                                .tint(HUDTheme.rose)
                                .scaleEffect(x: 1, y: 2.2,
                                             anchor: .center)
                            HStack {
                                Text(viewModel.loadingStage)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.white)
                                Spacer()
                                Text("\(Int(viewModel.loadingProgress * 100))%")
                                    .font(.subheadline.monospacedDigit()
                                        .weight(.bold))
                                    .foregroundStyle(HUDTheme.gold)
                            }
                            if !viewModel.previousCrashStage.isEmpty {
                                Text(viewModel.previousCrashStage)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color(
                                        red: 1.0, green: 0.75,
                                        blue: 0.35))
                                    .multilineTextAlignment(.center)
                            }
                            Text("Loading characters before the doors open so everyone is ready on arrival.")
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.65))
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: 520)
                        .padding(.horizontal, 28)
                        .padding(.bottom, 36)
                    }
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { _ in })
            }
        }
    }

    // MARK: - Emote indicator

    private var emoteOverlay: some View {
        VStack {
            if viewModel.emoteVisible {
                Image(systemName: "heart.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.pink)
                    .padding(.top, 90)
                    .transition(.scale.combined(with: .opacity))
            }
            Spacer()
        }
        .animation(.spring(duration: 0.35), value: viewModel.emoteVisible)
        .allowsHitTesting(false)
    }
}

/// Hold-to-activate button. DragGesture with zero
/// minimum distance reports press and release, which
/// Button does not. Used for gas, brake and steering.
private struct HoldButton: View {
    let title: String
    let symbol: String
    let width: CGFloat
    let height: CGFloat
    let onHeld: (Bool) -> Void
    @State private var held = false

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.title3.weight(.bold))
                .foregroundStyle(held ? Color.black : HUDTheme.gold)
            Text(title.uppercased())
                .font(.system(size: 11, weight: .heavy, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(held ? Color.black : Color.white)
        }
        .frame(width: width, height: height)
        .background(held ? HUDTheme.gold : HUDTheme.panelFill)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(held ? HUDTheme.gold : HUDTheme.borderGold, lineWidth: 1.25)
        )
        .shadow(color: .black.opacity(0.55), radius: 6, y: 2)
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .highPriorityGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    if !held {
                        held = true
                        onHeld(true)
                    }
                }
                .onEnded { _ in
                    held = false
                    onHeld(false)
                }
        )
    }
}

/// Subtle peripheral radial motion streaks at high driving speed (#11).
/// Keeps the center car completely sharp because RealityView exposes no
/// per-object velocity buffer.
private struct SpeedBlurOverlay: View {
    let speedKmh: Int

    var body: some View {
        let strength = min(max(Double(speedKmh - 35) / 70.0, 0.0), 1.0)
        Canvas { context, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let outerR = hypot(size.width, size.height) * 0.52
            let innerR = min(size.width, size.height) * 0.44
            let count = 20
            for idx in 0..<count {
                let angle = (Double(idx) / Double(count)) * .pi * 2.0
                let lenFactor = 0.72 + 0.28 * abs(sin(Double(idx) * 2.3))
                let rStart = innerR + (outerR - innerR) * (1.0 - lenFactor * 0.65)
                let start = CGPoint(
                    x: center.x + CGFloat(cos(angle) * rStart),
                    y: center.y + CGFloat(sin(angle) * rStart)
                )
                let end = CGPoint(
                    x: center.x + CGFloat(cos(angle) * outerR),
                    y: center.y + CGFloat(sin(angle) * outerR)
                )
                var path = Path()
                path.move(to: start)
                path.addLine(to: end)
                context.stroke(
                    path,
                    with: .color(Color.white.opacity(0.08 + 0.14 * strength)),
                    lineWidth: CGFloat(1.0 + 1.2 * strength)
                )
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}
