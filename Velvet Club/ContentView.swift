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
    @StateObject private var packDownloader = CloudflarePackDownloader()
    @State private var lastDragLocation: CGPoint?
    @State private var activeSheet: ActiveSheet?
    @State private var cityMapExpanded = false
    @State private var showCityMenu = false
    @State private var npcQuickExpanded = false
    @AppStorage("vc.creator.done") private var creatorDone = false

    /// One sheet slot for chat, creator, shop, wallet,
    /// decor and jobs, so sheets never fight over presentation.
    enum ActiveSheet: Identifiable {
        case chat, creator, shop, wallet, dealership, bag, decor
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
            case .job(let kind): return "job-\(kind.rawValue)"
            case .venue(let id): return "venue-\(id)"
            }
        }
    }

    var body: some View {
        ZStack {
            scene
            if VelvetPackStore.flag("hud.showClubVignette", true) {
                clubVignette
            }
            cameraDragLayer
            if VelvetPackStore.flag("hud.showHUD", true) {
                hud.serverUI("hud.root")
            }
            if VelvetPackStore.flag("hud.showJobBanner", true) {
                jobBanner.serverUI("hud.jobBanner")
            }
            if VelvetPackStore.flag("hud.showToast", true) {
                cityToastBanner.serverUI("hud.toast")
            }
            if VelvetPackStore.flag("controls.showControls", true) {
                controls.serverUI("controls.root")
            }
            if VelvetPackStore.flag("hud.showSpeechBubble", true) {
                npcSpeechOverlay
            }
            if VelvetPackStore.flag("hud.showEmotionBanner", true) {
                emotionBannerOverlay
            }
            if VelvetPackStore.flag("hud.showEmote", true) {
                emoteOverlay
            }
            if viewModel.currentVenue == .street && !viewModel.google3DTilesAttribution.isEmpty {
                VStack {
                    Spacer()
                    HStack {
                        // Required Google attribution, kept minimal:
                        // tiny plain text, no pill, clear of joystick.
                        Text(viewModel.google3DTilesAttribution)
                            .font(.system(size: 8, weight: .regular))
                            .foregroundStyle(.white.opacity(0.55))
                            .shadow(color: .black.opacity(0.6), radius: 1, y: 0.5)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer()
                    }
                    .padding(.leading, 6)
                    .padding(.bottom, 2)
                }
                .allowsHitTesting(false)
            }
            if showCityMenu {
                cityMenuOverlay
            }
            loadingOverlay
            PackDownloadOverlay(downloader: packDownloader)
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
        .background(HUDTheme.uiColor("hud.sceneBackground", [0.42, 0.70, 0.94]))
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
        .onChange(of: packDownloader.phase) { _, phase in
            if phase == .done {
                viewModel.applyDownloadedPack()
            }
        }
        .onAppear {
            packDownloader.startOnLaunch()
            // Pre-game creator: first launch opens the
            // creator before free play. Apply marks it done.
            if !creatorDone,
               VelvetPackStore.flag("creator.showOnFirstLaunch", true) {
                DispatchQueue.main.asyncAfter(
                    deadline: .now() + VelvetPackStore.number("creator.firstLaunchDelay", 0.6)) {
                    activeSheet = .creator
                }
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
    @MainActor private var clubVignette: some View {
        Group {
            if viewModel.currentVenue == .club {
                RadialGradient(
                    colors: [Color.clear,
                             Color.black.opacity(VelvetPackStore.number("hud.vignetteMidOpacity", 0.18)),
                             Color.black.opacity(VelvetPackStore.number("hud.vignetteEdgeOpacity", 0.62))],
                    center: .center,
                    startRadius: CGFloat(VelvetPackStore.number("hud.vignetteStartRadius", 180)),
                    endRadius: CGFloat(VelvetPackStore.number("hud.vignetteEndRadius", 620)))
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            }
        }
    }

    /// Full-screen drag that orbits the camera. Sits under the HUD
    /// and controls, so buttons and the thumbstick keep priority.
    @MainActor private var cameraDragLayer: some View {
        // Captured for the drag closure; see ThumbstickView.
        let sensitivity = Float(VelvetPackStore.number("controls.cameraSensitivity", 1))
        let sensitivityY = Float(VelvetPackStore.number("controls.cameraSensitivityY", 1))
        let minimumDistance = CGFloat(VelvetPackStore.number("controls.cameraDragMinimumDistance", 2))
        return Color.clear
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: minimumDistance)
                    .onChanged { value in
                        if let last = lastDragLocation {
                            viewModel.orbitCamera(
                                deltaX: Float(value.location.x - last.x) * sensitivity,
                                deltaY: Float(value.location.y - last.y) * sensitivityY)
                        }
                        lastDragLocation = value.location
                    }
                    .onEnded { _ in
                        lastDragLocation = nil
                    }
            )
    }

    // MARK: - HUD

    @MainActor private var hud: some View {
        EagleHUD(viewModel: viewModel,
            onWallet: { activeSheet = .wallet },
            onMenu: { showCityMenu.toggle() },
            onChat: { viewModel.openChat() },
            onCreator: { activeSheet = .creator },
            onMap: { cityMapExpanded = true },
            onShop: { activeSheet = .shop })
    }

    @MainActor private var emotionBannerOverlay: some View {
        VStack {
            if let banner = viewModel.activeEmotionBanner {
                SimsEmotionPopupView(banner: banner)
                    .id(banner.id)
                    .padding(.top, CGFloat(VelvetPackStore.number("hud.emotionBannerTopPadding", 54)))
                    .transition(.scale(scale: 0.85).combined(with: .opacity))
            }
            Spacer()
        }
        .animation(.spring(response: VelvetPackStore.number("hud.emotionBannerSpringResponse", 0.34), dampingFraction: VelvetPackStore.number("hud.emotionBannerSpringDamping", 0.72)), value: viewModel.activeEmotionBanner?.id)
        .allowsHitTesting(false)
    }

    @MainActor private var npcSpeechOverlay: some View {
        VStack {
            Spacer()
            if let bubble = viewModel.activeSpeechBubble {
                NPCSpeechBubbleView(bubble: bubble) {
                    viewModel.playUITap()
                    viewModel.activeSpeechBubble = nil
                    viewModel.openChat()
                }
                .id(bubble.id)
                .padding(.horizontal, CGFloat(VelvetPackStore.number("hud.speechBubbleHorizontalPadding", 24)))
                .padding(.bottom, CGFloat(VelvetPackStore.number("hud.speechBubbleBottomPadding", 92)))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: VelvetPackStore.number("hud.speechBubbleSpringResponse", 0.34), dampingFraction: VelvetPackStore.number("hud.speechBubbleSpringDamping", 0.78)), value: viewModel.activeSpeechBubble?.id)
    }

    @MainActor private var debugReadout: some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text("\(viewModel.framesPerSecond)/\(viewModel.frameRateCap) \(VelvetPackStore.text("text.hud.fpsCapSuffix", "fps cap"))")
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
    @MainActor private var cityClockCorner: some View {
        VStack {
            CityClockPill(viewModel: viewModel)
                .padding(.top, 10)
            Spacer()
        }
        .opacity(viewModel.isLoadingAssets ? 0 : 1)
        .allowsHitTesting(!viewModel.isLoadingAssets)
    }

    @MainActor private var cityMenuOverlay: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.opacity(VelvetPackStore.number("hud.menuScrimOpacity", 0.32))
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
                onClose: { showCityMenu = false }
            )
            .padding(.top, CGFloat(VelvetPackStore.number("hud.menuTopPadding", 52)))
            .padding(.bottom, CGFloat(VelvetPackStore.number("hud.menuBottomPadding", 16)))
            .padding(.trailing, CGFloat(VelvetPackStore.number("hud.menuTrailingPadding", 16)))
        }
    }

    /// Job feedback and bottle route guidance, styled as a
    /// compact objective tracker under the top bar.
    @MainActor private var jobBanner: some View {
        VStack(spacing: 6) {
            if viewModel.bottleRouteActive {
                objectivePlate(
                    icon: VelvetPackStore.text("text.hud.icon.checkpoint", "flag.fill"),
                    accent: HUDTheme.rose,
                    text: "\(VelvetPackStore.text("text.hud.checkpoint", "Checkpoint")) \(viewModel.bottleCheckpointIndex + 1)/\(ClubLayout.bottleRoute.count): \(viewModel.bottleCheckpointLabel)",
                    badge: "\(viewModel.bottleCheckpointDistance) \(VelvetPackStore.text("text.hud.metresSuffix", "m"))")
            }
            if !viewModel.jobBanner.isEmpty {
                objectivePlate(
                    icon: VelvetPackStore.text("text.hud.icon.job", "briefcase.fill"),
                    accent: HUDTheme.gold,
                    text: viewModel.jobBanner,
                    badge: nil)
            }
            if viewModel.delivery.active {
                objectivePlate(
                    icon: VelvetPackStore.text("text.hud.icon.delivery", "shippingbox.fill"),
                    accent: HUDTheme.gold,
                    text: deliveryBannerText,
                    badge: nil)
            }
            Spacer()
        }
        .padding(.top, CGFloat(VelvetPackStore.number("hud.jobBannerTopPadding", 52)))
        .padding(.horizontal, CGFloat(VelvetPackStore.number("hud.jobBannerHorizontalPadding", 18)))
        .allowsHitTesting(false)
    }

    @MainActor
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

    @MainActor private var deliveryBannerText: String {
        if viewModel.delivery.carrying {
            return "\(VelvetPackStore.text("text.hud.deliverTo", "Deliver to")) \(viewModel.delivery.dropoffName)"
        }
        return VelvetPackStore.text("text.hud.pickUpOrder", "Pick up the order on Dining Row")
    }

    @MainActor private var cityToastBanner: some View {
        VStack {
            Spacer()
            if !viewModel.cityToast.isEmpty {
                Text(viewModel.cityToast)
                    .font(.system(size: CGFloat(VelvetPackStore.number("hud.toastFontSize", 13)), weight: .semibold))
                    .padding(.horizontal, CGFloat(VelvetPackStore.number("hud.toastHorizontalPadding", 14)))
                    .padding(.vertical, 9)
                    .background(HUDTheme.panelFill)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(HUDTheme.borderGold, lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.55), radius: 8, y: 3)
                    .padding(.bottom, CGFloat(VelvetPackStore.number("hud.toastBottomPadding", 118)))
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - Controls

    @MainActor private var controls: some View {
        VStack {
            Spacer()
            if viewModel.isDriving {
                drivingControls
            } else {
                walkingControls
            }
        }
    }

    @MainActor private var walkingControls: some View {
        HStack(alignment: .bottom) {
            ThumbstickView { vector in
                if !viewModel.isSeated {
                    viewModel.stickVector = vector
                }
            }
            .opacity(viewModel.isSeated ? VelvetPackStore.number("controls.seatedJoystickOpacity", 0.35) : VelvetPackStore.number("controls.joystickOpacity", 1))
            .padding(.leading, CGFloat(VelvetPackStore.number("controls.joystickLeadingPadding", 10)))
            .padding(.bottom, CGFloat(VelvetPackStore.number("controls.joystickBottomPadding", 6)))
            Spacer()
            VStack(alignment: .trailing, spacing: 10) {
                SimsNPCQuickBar(
                    viewModel: viewModel,
                    expanded: $npcQuickExpanded,
                    onOpenChat: { viewModel.openChat() })
                contextualActionButton
            }
            .padding(.trailing, CGFloat(VelvetPackStore.number("controls.actionTrailingPadding", 20)))
            .padding(.bottom, CGFloat(VelvetPackStore.number("controls.actionBottomPadding", 16)))
        }
    }

    /// One prominent nearby action. Door, delivery and
    /// venue prompts win over sit and jobs so the right
    /// edge never stacks a column of buttons.
    @MainActor
    @ViewBuilder
    private var contextualActionButton: some View {
        if !viewModel.nearbyDoorLabel.isEmpty {
            enterButton(title: viewModel.nearbyDoorLabel,
                        symbol: VelvetPackStore.text("text.hud.icon.enter", "arrow.right.circle.fill")) {
                viewModel.enterNearbyDoor()
            }
        } else if !viewModel.nearbyDeliveryLabel.isEmpty {
            actionButton(title: viewModel.nearbyDeliveryLabel,
                         symbol: VelvetPackStore.text("text.hud.icon.delivery", "shippingbox.fill"),
                         width: CGFloat(VelvetPackStore.number("controls.deliveryButtonWidth", 180))) {
                viewModel.handleDeliveryAction()
            }
        } else if !viewModel.nearbyVenuePrompt.isEmpty,
                  let venue = viewModel.activeVenueSpot {
            enterButton(title: viewModel.nearbyVenuePrompt,
                        symbol: VelvetPackStore.text("text.hud.icon.venue", "fork.knife")) {
                activeSheet = .venue(venue.id)
            }
        } else if !viewModel.nearbyCarLabel.isEmpty {
            enterButton(title: viewModel.nearbyCarLabel,
                        symbol: VelvetPackStore.text("text.hud.icon.enterCar", "car.fill")) {
                viewModel.enterCar()
            }
        } else if let kind = viewModel.nearbyShowroomKind {
            actionButton(
                title: "\(VelvetPackStore.text("text.hud.viewCar", "View")) \(kind.title) \(kind.price)",
                symbol: VelvetPackStore.text("text.hud.icon.viewCar", "car.side.fill"),
                width: CGFloat(VelvetPackStore.number("controls.viewCarButtonWidth", 210))) {
                activeSheet = .dealership
            }
        } else if !viewModel.nearbyCheerLabel.isEmpty {
            actionButton(title: viewModel.nearbyCheerLabel,
                         symbol: VelvetPackStore.text("text.hud.icon.cheer", "megaphone.fill"),
                         width: CGFloat(VelvetPackStore.number("controls.cheerButtonWidth", 140))) {
                viewModel.cheerAtArena()
            }
        } else if viewModel.bottleRouteActive {
            actionButton(title: VelvetPackStore.text("text.hud.cancelRoute", "Cancel route"),
                         symbol: VelvetPackStore.text("text.hud.icon.cancelRoute", "xmark.circle.fill"),
                         width: CGFloat(VelvetPackStore.number("controls.cancelRouteButtonWidth", 150))) {
                viewModel.cancelBottleRoute()
            }
        } else if let job = viewModel.nearbyJob {
            actionButton(title: jobButtonTitle(job),
                         symbol: VelvetPackStore.text("text.hud.icon.job", "briefcase.fill"),
                         width: CGFloat(VelvetPackStore.number("controls.jobButtonWidth", 150))) {
                activeSheet = .job(job)
            }
        } else if viewModel.isSeated {
            actionButton(title: VelvetPackStore.text("text.hud.stand", "Stand"), symbol: VelvetPackStore.text("text.hud.icon.stand", "figure.stand")) {
                viewModel.standUp()
            }
        } else if !viewModel.nearbySeatLabel.isEmpty {
            actionButton(title: VelvetPackStore.text("text.hud.sit", "Sit"), symbol: VelvetPackStore.text("text.hud.icon.sit", "chair.fill")) {
                viewModel.sitDown()
            }
        } else if viewModel.currentVenue == .apartment {
            actionButton(title: VelvetPackStore.text("text.hud.decorate", "Decorate"), symbol: VelvetPackStore.text("text.hud.icon.decorate", "sofa.fill"), width: CGFloat(VelvetPackStore.number("controls.decorateButtonWidth", 132))) {
                activeSheet = .decor
            }
        } else if viewModel.currentVenue == .street && !viewModel.isDriving {
            enterButton(
                title: VelvetPackStore.text("text.hud.driveCar", "Drive Car"),
                symbol: VelvetPackStore.text("text.hud.icon.enterCar", "car.fill")) {
                viewModel.summonAndDriveCar()
            }
        }
    }

    /// Driving layout: thumbstick and steer buttons on
    /// the left, hold pedals on the right, speed and
    /// gear in the middle, horn, lights and exit above
    /// the pedals. Pedals are hold controls, release
    /// to lift off.
    @MainActor private var drivingControls: some View {
        HStack(alignment: .bottom) {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    holdButton(title: VelvetPackStore.text("text.controls.left", "Left"),
                               symbol: VelvetPackStore.text("text.controls.icon.left", "arrow.left"),
                               width: CGFloat(VelvetPackStore.number("controls.steerButtonWidth", 76))) { held in
                        viewModel.driveSteerButtons =
                            held ? -Float(VelvetPackStore.number("controls.steerButtonValue", 1)) : 0
                    }
                    holdButton(title: VelvetPackStore.text("text.controls.right", "Right"),
                               symbol: VelvetPackStore.text("text.controls.icon.right", "arrow.right"),
                               width: CGFloat(VelvetPackStore.number("controls.steerButtonWidth", 76))) { held in
                        viewModel.driveSteerButtons =
                            held ? Float(VelvetPackStore.number("controls.steerButtonValue", 1)) : 0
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
                    .font(.system(size: CGFloat(VelvetPackStore.number("controls.speedFontSize", 40)), weight: .heavy,
                                  design: .rounded)
                        .monospacedDigit())
                    .foregroundStyle(.white)
                Text("\(VelvetPackStore.text("text.controls.speedUnit", "KM/H"))  \(viewModel.drivingGear)")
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
            .padding(.bottom, 86)
            Spacer()
            VStack(spacing: 10) {
                actionButton(title: VelvetPackStore.text("text.controls.exitCar", "Exit Car"),
                             symbol: VelvetPackStore.text("text.controls.icon.exitCar", "figure.walk"),
                             width: CGFloat(VelvetPackStore.number("controls.exitCarButtonWidth", 130))) {
                    viewModel.exitCar()
                }
                HStack(spacing: 10) {
                    actionButton(title: VelvetPackStore.text("text.controls.horn", "Horn"),
                                 symbol: VelvetPackStore.text("text.controls.icon.horn", "speaker.wave.3.fill"),
                                 width: CGFloat(VelvetPackStore.number("controls.hornButtonWidth", 86))) {
                        viewModel.honkCar()
                    }
                    actionButton(
                        title: viewModel.headlightsOn
                            ? VelvetPackStore.text("text.controls.lightsOn", "Lights On")
                            : VelvetPackStore.text("text.controls.lights", "Lights"),
                        symbol: VelvetPackStore.text("text.controls.icon.lights", "lightbulb.fill"),
                        width: CGFloat(VelvetPackStore.number("controls.lightsButtonWidth", 110))) {
                        viewModel.toggleHeadlights()
                    }
                }
                HStack(alignment: .bottom, spacing: 10) {
                    holdButton(title: VelvetPackStore.text("text.controls.brake", "Brake"),
                               symbol: VelvetPackStore.text("text.controls.icon.brake", "octagon.fill"),
                               width: CGFloat(VelvetPackStore.number("controls.pedalWidth", 92)),
                               height: CGFloat(VelvetPackStore.number("controls.brakePedalHeight", 92))) { held in
                        viewModel.driveBrake = held ? Float(VelvetPackStore.number("controls.brakeValue", 1)) : 0
                    }
                    holdButton(title: VelvetPackStore.text("text.controls.gas", "Gas"),
                               symbol: VelvetPackStore.text("text.controls.icon.gas", "arrow.up.circle.fill"),
                               width: CGFloat(VelvetPackStore.number("controls.pedalWidth", 92)),
                               height: CGFloat(VelvetPackStore.number("controls.gasPedalHeight", 128))) { held in
                        viewModel.driveThrottle = held ? Float(VelvetPackStore.number("controls.throttleValue", 1)) : 0
                    }
                }
            }
            .padding(.trailing, 22)
            .padding(.bottom, 18)
        }
    }

    /// Press and hold control for pedals and steering.
    @MainActor
    private func holdButton(title: String, symbol: String,
                            width: CGFloat,
                            height: CGFloat = 54,
                            onHeld: @escaping (Bool) -> Void)
        -> some View {
        HoldButton(title: title, symbol: symbol,
                   width: width, height: height,
                   onHeld: onHeld)
    }

    @MainActor
    private func jobButtonTitle(_ job: JobKind) -> String {
        switch job {
        case .dj:
            return VelvetPackStore.text("text.hud.job.dj", "Job: DJ set")
        case .bartender:
            return VelvetPackStore.text("text.hud.job.bartender", "Job: Bartender")
        case .bottleService:
            return VelvetPackStore.text("text.hud.job.bottleService", "Job: Bottle service")
        }
    }

    /// Enter prompts pop in with the Velvet rose/gold
    /// theme, a pop sound and a haptic tap on appear.
    /// The title id retriggers the pop for each new venue.
    @MainActor
    private func enterButton(title: String, symbol: String,
                             action: @escaping () -> Void) -> some View {
        AnimatedEnterButton(title: title, symbol: symbol,
                            onAppear: { viewModel.playUIPop() },
                            action: action)
            .id(title)
    }

    @MainActor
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
            .frame(minWidth: width,
                   minHeight: CGFloat(VelvetPackStore.number("controls.actionButtonHeight", 42)),
                   maxHeight: CGFloat(VelvetPackStore.number("controls.actionButtonHeight", 42)))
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
    @MainActor private var loadingOverlay: some View {
        Group {
            if viewModel.isLoadingAssets,
               VelvetPackStore.flag("hud.showLoadingOverlay", true) {
                ZStack {
                    LinearGradient(
                        colors: [HUDTheme.uiColor("hud.loadingGradientTop", [0.04, 0.02, 0.10]),
                                 HUDTheme.uiColor("hud.loadingGradientMid", [0.10, 0.02, 0.16]),
                                 HUDTheme.uiColor("hud.loadingGradientBottom", fallback: .black)],
                        startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea()
                    VStack(spacing: 18) {
                        Spacer()
                        Text(VelvetPackStore.text("text.hud.gameTitle", "VELVET CITY"))
                            .font(.system(size: CGFloat(VelvetPackStore.number("hud.loadingTitleSize", 44)), weight: .heavy,
                                          design: .rounded))
                            .foregroundStyle(.white)
                            .tracking(CGFloat(VelvetPackStore.number("hud.loadingTitleTracking", 6)))
                        Text(VelvetPackStore.text("text.hud.loadingSubtitle", "Preparing the club and cast"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(HUDTheme.gold)
                        Spacer()
                        VStack(spacing: 10) {
                            ProgressView(
                                value: viewModel.loadingProgress)
                                .progressViewStyle(.linear)
                                .tint(HUDTheme.rose)
                                .scaleEffect(x: CGFloat(VelvetPackStore.number("hud.loadingBarScaleX", 1)), y: CGFloat(VelvetPackStore.number("hud.loadingBarScaleY", 2.2)),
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
                                    .foregroundStyle(HUDTheme.uiColor("hud.loadingWarning", [1.0, 0.75, 0.35]))
                                    .multilineTextAlignment(.center)
                            }
                            Text(VelvetPackStore.text("text.hud.loadingNote", "Loading characters before the doors open so everyone is ready on arrival."))
                                .font(.caption)
                                .foregroundStyle(.white.opacity(0.65))
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: CGFloat(VelvetPackStore.number("hud.loadingMaxWidth", 520)))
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

    @MainActor private var emoteOverlay: some View {
        VStack {
            if viewModel.emoteVisible {
                Image(systemName: VelvetPackStore.text("text.hud.icon.emote", "heart.fill"))
                    .font(.system(size: CGFloat(VelvetPackStore.number("hud.emoteSize", 44))))
                    .foregroundStyle(HUDTheme.uiColor("hud.emote", fallback: .pink))
                    .padding(.top, CGFloat(VelvetPackStore.number("hud.emoteTopPadding", 90)))
                    .transition(.scale.combined(with: .opacity))
            }
            Spacer()
        }
        .animation(.spring(duration: VelvetPackStore.number("hud.emoteSpringDuration", 0.35)), value: viewModel.emoteVisible)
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
                .font(.system(size: CGFloat(VelvetPackStore.number("controls.holdButtonFontSize", 11)), weight: .heavy, design: .rounded))
                .tracking(CGFloat(VelvetPackStore.number("controls.holdButtonTracking", 0.6)))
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

/// Theme-coloured Enter prompt. Springs in from a small
/// offset with a soft repeating glow pulse so a new door
/// prompt is impossible to miss, then settles still enough
/// to tap. Sound and haptic fire once on appear.
private struct AnimatedEnterButton: View {
    let title: String
    let symbol: String
    let onAppear: () -> Void
    let action: () -> Void
    @State private var appeared = false
    @State private var pulsing = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
                    .background(Color.white.opacity(0.22))
                    .clipShape(Circle())
                Text(title)
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Image(systemName: VelvetPackStore.text("text.hud.icon.enterChevron", "chevron.right"))
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .padding(.horizontal, 12)
            .frame(minWidth: CGFloat(VelvetPackStore.number("controls.enterButtonMinWidth", 178)),
                   minHeight: CGFloat(VelvetPackStore.number("controls.enterButtonHeight", 46)),
                   maxHeight: CGFloat(VelvetPackStore.number("controls.enterButtonHeight", 46)))
            .background(
                LinearGradient(
                    colors: [HUDTheme.rose,
                             HUDTheme.uiColor("hud.enterGradientMid", [0.62, 0.16, 0.72]),
                             HUDTheme.gold],
                    startPoint: .leading, endPoint: .trailing))
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(Color.white.opacity(0.55), lineWidth: 1.25))
            .shadow(color: HUDTheme.rose.opacity(pulsing ? VelvetPackStore.number("hud.enterGlowPulseOpacity", 0.75) : VelvetPackStore.number("hud.enterGlowOpacity", 0.35)),
                    radius: pulsing ? CGFloat(VelvetPackStore.number("hud.enterGlowPulseRadius", 14)) : CGFloat(VelvetPackStore.number("hud.enterGlowRadius", 7)), y: 3)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .scaleEffect(appeared ? (pulsing ? CGFloat(VelvetPackStore.number("hud.enterPulseScale", 1.03)) : 1.0) : CGFloat(VelvetPackStore.number("hud.enterStartScale", 0.72)))
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : CGFloat(VelvetPackStore.number("hud.enterStartOffsetY", 14)))
        .onAppear {
            onAppear()
            withAnimation(.spring(response: VelvetPackStore.number("hud.enterSpringResponse", 0.38),
                                  dampingFraction: VelvetPackStore.number("hud.enterSpringDamping", 0.62))) {
                appeared = true
            }
            withAnimation(.easeInOut(duration: VelvetPackStore.number("hud.enterPulseDuration", 0.85))
                .repeatForever(autoreverses: true)
                .delay(VelvetPackStore.number("hud.enterPulseDelay", 0.38))) {
                pulsing = true
            }
        }
    }
}
