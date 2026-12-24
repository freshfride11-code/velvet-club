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

struct ContentView: View {
    @StateObject private var viewModel = GameViewModel()
    @State private var lastDragLocation: CGPoint?
    @State private var activeSheet: ActiveSheet?

    /// One sheet slot for chat, creator, shop, wallet and
    /// jobs, so sheets never fight over presentation.
    enum ActiveSheet: Identifiable {
        case chat, creator, shop, wallet
        case job(JobKind)

        var id: String {
            switch self {
            case .chat: return "chat"
            case .creator: return "creator"
            case .shop: return "shop"
            case .wallet: return "wallet"
            case .job(let kind): return "job-\(kind.rawValue)"
            }
        }
    }

    var body: some View {
        ZStack {
            scene
            cameraDragLayer
            hud
            topButtons
            jobBanner
            controls
            emoteOverlay
            loadingOverlay
        }
        .background(Color.black)
        .sheet(item: $activeSheet, onDismiss: {
            viewModel.showChat = false
        }) { sheet in
            switch sheet {
            case .chat:
                return AnyView(ChatSheetView(viewModel: viewModel))
            case .creator:
                return AnyView(CreatorSheetView(viewModel: viewModel))
            case .shop:
                return AnyView(ShopSheetView(viewModel: viewModel))
            case .wallet:
                return AnyView(WalletSheetView(viewModel: viewModel))
            case .job(let kind):
                return AnyView(JobSheetView(
                    viewModel: viewModel, kind: kind))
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
        RealityView { content in
            // Built synchronously, so the club is there on frame one.
            content.add(viewModel.buildScene())
        }
        .ignoresSafeArea()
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
        VStack {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Velvet City")
                        .font(.caption.weight(.bold))
                        .opacity(0.75)
                    Text(viewModel.venueDisplayName)
                        .font(.title3.weight(.bold))
                    Text(nearestText)
                        .font(.subheadline)
                        .opacity(0.85)
                    Text("Wallet: \(viewModel.coins) coins")
                        .font(.subheadline.weight(.semibold))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(viewModel.framesPerSecond) fps")
                    Text(viewModel.assetStatus)
                        .font(.caption2)
                        .opacity(0.7)
                }
                    .font(.caption.monospacedDigit())
                    .opacity(0.8)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.top, 10)
            Spacer()
        }
        .allowsHitTesting(false)
    }

    /// Creator, Shop, Wallet and venue menu below the HUD
    /// row. The old Female/Male toggle now lives in the
    /// Creator sheet with the rest of the look. Wallet
    /// shows the live coin balance. The venue menu is for
    /// testing Phase 2 venues without walking the street.
    /// Doors are the real route between venues.
    private var topButtons: some View {
        VStack {
            HStack(spacing: 10) {
                topButton(title: "Creator", symbol: "person.fill") {
                    activeSheet = .creator
                }
                topButton(title: "Shop", symbol: "bag.fill") {
                    activeSheet = .shop
                }
                topButton(title: "Wallet \(viewModel.coins)",
                          symbol: "creditcard.fill") {
                    activeSheet = .wallet
                }
                Menu {
                    ForEach(Venue.allCases) { venue in
                        Button {
                            viewModel.switchVenueFromMenu(venue)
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
                    Label(viewModel.currentVenue.shortName,
                          systemImage: "mappin.and.ellipse")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .background(Color.white.opacity(0.16))
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .stroke(Color.white.opacity(0.35),
                                        lineWidth: 1)
                        )
                }
            }
            .padding(.top, 78)
            Spacer()
        }
    }

    private func topButton(title: String, symbol: String,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(height: 38)
                .background(Color.white.opacity(0.16))
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.white.opacity(0.35), lineWidth: 1)
                )
        }
    }

    /// Job feedback and bottle route guidance, under the
    /// top buttons. Route line shows the next checkpoint
    /// and distance while a route runs.
    private var jobBanner: some View {
        VStack(spacing: 8) {
            if viewModel.bottleRouteActive {
                Text("Checkpoint \(viewModel.bottleCheckpointIndex + 1) of \(ClubLayout.bottleRoute.count): \(viewModel.bottleCheckpointLabel), \(viewModel.bottleCheckpointDistance) m")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.55))
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            if !viewModel.jobBanner.isEmpty {
                Text(viewModel.jobBanner)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color.black.opacity(0.55))
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            Spacer()
        }
        .padding(.top, 126)
        .padding(.horizontal, 18)
        .allowsHitTesting(false)
    }

    private var nearestText: String {
        if viewModel.nearestNPCName.isEmpty {
            return "Walk up to someone and say hello"
        }
        return "Nearest: \(viewModel.nearestNPCName), \(viewModel.nearestStage)"
    }

    // MARK: - Controls

    private var controls: some View {
        VStack {
            Spacer()
            HStack(alignment: .bottom) {
                ThumbstickView { vector in
                    if !viewModel.isSeated {
                        viewModel.stickVector = vector
                    }
                }
                .opacity(viewModel.isSeated ? 0.35 : 1)
                .padding(.leading, 22)
                .padding(.bottom, 18)
                Spacer()
                VStack(spacing: 10) {
                    if !viewModel.nearbyDoorLabel.isEmpty {
                        actionButton(title: viewModel.nearbyDoorLabel,
                                     symbol: "arrow.right.circle.fill",
                                     width: 170) {
                            viewModel.enterNearbyDoor()
                        }
                    }
                    if viewModel.bottleRouteActive {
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
                    }
                    if viewModel.isSeated {
                        actionButton(title: "Stand", symbol: "figure.stand") {
                            viewModel.standUp()
                        }
                    } else if !viewModel.nearbySeatLabel.isEmpty {
                        actionButton(title: "Sit", symbol: "chair.fill") {
                            viewModel.sitDown()
                        }
                    }
                    actionButton(title: "Dance", symbol: "music.note") {
                        viewModel.startDance()
                    }
                    actionButton(title: "Emote", symbol: "heart.fill") {
                        viewModel.startEmote()
                    }
                    actionButton(title: "Chat", symbol: "bubble.left.fill") {
                        viewModel.openChat()
                    }
                }
                .padding(.trailing, 22)
                .padding(.bottom, 18)
            }
        }
    }

    private func jobButtonTitle(_ job: JobKind) -> String {
        switch job {
        case .dj: return "Job: DJ set"
        case .bartender: return "Job: Bartender"
        case .bottleService: return "Job: Bottle service"
        }
    }

    private func actionButton(title: String, symbol: String,
                              width: CGFloat = 104,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .frame(width: width, height: 42)
                .background(Color.white.opacity(0.16))
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.white.opacity(0.35), lineWidth: 1)
                )
        }
    }

    /// Shown while Blender assets load and while a venue
    /// switch loads its USDZ. The current room is already
    /// visible behind it, so this never covers a blank
    /// screen, and it clears whether loading succeeds or
    /// fails. A missing venue file loads the fallback room.
    private var loadingOverlay: some View {
        Group {
            if viewModel.isLoadingAssets
                || !viewModel.venueLoadingText.isEmpty {
                VStack(spacing: 10) {
                    Text("Velvet City")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.white)
                    ProgressView()
                        .tint(.white)
                    Text(viewModel.venueLoadingText.isEmpty
                         ? viewModel.assetStatus
                         : viewModel.venueLoadingText)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .padding(20)
                .background(Color.black.opacity(0.55))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
        }
        .allowsHitTesting(false)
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
