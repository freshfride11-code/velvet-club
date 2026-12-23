//
//  ContentView.swift
//  Velvet Club
//
//  The club screen: RealityKit scene, HUD, thumbstick, camera drag
//  and the Dance / Emote / Chat buttons. Every control does
//  something real. No decorative buttons.
//

import RealityKit
import SwiftUI

struct ContentView: View {
    @StateObject private var viewModel = GameViewModel()
    @State private var lastDragLocation: CGPoint?

    var body: some View {
        ZStack {
            scene
            cameraDragLayer
            hud
            creatorToggle
            controls
            emoteOverlay
            loadingOverlay
        }
        .background(Color.black)
        .sheet(isPresented: $viewModel.showChat) {
            ChatSheetView(viewModel: viewModel)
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
                    Text("Velvet Club")
                        .font(.title3.weight(.bold))
                    Text(nearestText)
                        .font(.subheadline)
                        .opacity(0.85)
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

    /// Creator choice: Female or Male player base. The choice
    /// persists and swaps the player model and clips live.
    /// Sits below the HUD row, clear of the camera drag layer
    /// priority for buttons and the thumbstick.
    private var creatorToggle: some View {
        VStack {
            Picker("Your character", selection: Binding(
                get: { viewModel.playerGender },
                set: { viewModel.setPlayerGender($0) })) {
                Text("Female").tag(PlayerGender.female)
                Text("Male").tag(PlayerGender.male)
            }
            .pickerStyle(.segmented)
            .frame(width: 190)
            .padding(.top, 64)
            Spacer()
        }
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
                    viewModel.stickVector = vector
                }
                .padding(.leading, 22)
                .padding(.bottom, 18)
                Spacer()
                VStack(spacing: 10) {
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

    private func actionButton(title: String, symbol: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .frame(width: 104, height: 42)
                .background(Color.white.opacity(0.16))
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(Color.white.opacity(0.35), lineWidth: 1)
                )
        }
    }

    /// Shown while Blender assets load. The procedural club is
    /// already visible behind it, so this never covers a blank
    /// screen, and it clears whether loading succeeds or fails.
    private var loadingOverlay: some View {
        Group {
            if viewModel.isLoadingAssets {
                VStack(spacing: 10) {
                    ProgressView()
                        .tint(.white)
                    Text(viewModel.assetStatus)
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
