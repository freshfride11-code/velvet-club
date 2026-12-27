//
//  GraphicsSettingsView.swift
//  Velvet Club
//
//  In-game Graphics Quality Settings and live FPS benchmark sheet.
//  Provides individual On/Off toggles for all 11 mobile graphics techniques
//  and keeps the on-screen FPS pill accessible while driving on Velvet Street.
//

import SwiftUI

struct GraphicsSettingsView: View {
    @ObservedObject var viewModel: GameViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: CGFloat(VelvetPackStore.number("graphics.sectionSpacing", 16))) {
                    if VelvetPackStore.flag("graphics.showBenchmark", true) {
                        benchmarkCard
                    }
                    if VelvetPackStore.flag("graphics.showPresets", true) {
                        presetRow
                    }
                    if VelvetPackStore.flag("graphics.showEffects", true) {
                        allEffectsSection
                    }
                }
                .padding(CGFloat(VelvetPackStore.number("graphics.padding", 16)))
            }
            .background(
                LinearGradient(
                    colors: [
                        HUDTheme.uiColor("graphics.sheetGradientTop", [0.04, 0.03, 0.08]),
                        HUDTheme.uiColor("graphics.sheetGradientBottom", [0.09, 0.04, 0.12])
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            )
            .navigationTitle(VelvetPackStore.text("text.graphics.title", "Graphics Quality"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(VelvetPackStore.text("text.common.done", "Done")) {
                        viewModel.playUIClose()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents(VelvetPackStore.flag("graphics.largeDetentOnly", false) ? Set<PresentationDetent>([.large]) : Set<PresentationDetent>([.medium, .large]))
    }

    // MARK: - Live FPS benchmark card

    @MainActor private var benchmarkCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(VelvetPackStore.text("text.graphics.liveBenchmark", "LIVE BENCHMARK"))
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(1.1)
                    .foregroundStyle(HUDTheme.gold)
                Spacer()
                Text(viewModel.deviceTierLabel)
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.10))
                    .clipShape(Capsule())
            }

            HStack(spacing: 10) {
                metricBox(
                    label: VelvetPackStore.text("text.graphics.fps", "FPS"),
                    value: "\(viewModel.framesPerSecond) / \(viewModel.frameRateCap)",
                    accent: viewModel.framesPerSecond >= max(
                        Int(VelvetPackStore.number("graphics.fpsGoodMin", 24)),
                        viewModel.frameRateCap - Int(VelvetPackStore.number("graphics.fpsGoodMargin", 6)))
                        ? HUDTheme.uiColor("graphics.fpsGood", fallback: .green) : HUDTheme.gold
                )
                metricBox(
                    label: VelvetPackStore.text("text.graphics.frameTime", "FRAME TIME"),
                    value: String(format: "%.1f ms", viewModel.frameTimeMs),
                    accent: .white
                )
                metricBox(
                    label: VelvetPackStore.text("text.graphics.active", "ACTIVE"),
                    value: "\(viewModel.graphicsQuality.enabledCount)/\(Int(VelvetPackStore.number("graphics.effectCount", 11))) \(VelvetPackStore.text("text.graphics.fxSuffix", "FX"))",
                    accent: HUDTheme.rose
                )
            }

            Toggle(isOn: Binding(
                get: { viewModel.showDebugHUD },
                set: { _ in viewModel.toggleDebugHUD() }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(VelvetPackStore.text("text.graphics.fpsOverlay", "On-Screen FPS Overlay"))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Text(VelvetPackStore.text("text.graphics.fpsOverlayDetail", "Keep FPS, ms, tier, and active effect count visible while driving."))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.65))
                }
            }
            .tint(HUDTheme.gold)
        }
        .padding(14)
        .background(HUDTheme.panelFill)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(HUDTheme.borderGold, lineWidth: 1)
        )
    }

    @MainActor
    private func metricBox(label: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9, weight: .heavy, design: .rounded))
                .tracking(0.8)
                .foregroundStyle(.white.opacity(0.58))
            Text(value)
                .font(.system(size: 14, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(accent)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(HUDTheme.surfaceFill)
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(HUDTheme.border, lineWidth: 1)
        )
    }

    // MARK: - Presets

    @MainActor private var presetRow: some View {
        HStack(spacing: CGFloat(VelvetPackStore.number("graphics.presetSpacing", 8))) {
            if VelvetPackStore.flag("graphics.showAllOffPreset", true) {
                presetButton(VelvetPackStore.text("text.graphics.allOff", "All Off"), config: .allOff)
            }
            if VelvetPackStore.flag("graphics.showAllOnPreset", true) {
                presetButton(VelvetPackStore.text("text.graphics.allOn", "All On"), config: .readyOn)
            }
            if VelvetPackStore.flag("graphics.showDefaultPreset", true) {
                presetButton(VelvetPackStore.text("text.graphics.defaultPreset", "Default"),
                             config: remoteDefaultConfig)
            }
        }
    }

    /// The Default preset with per-effect remote
    /// defaults layered over the device default:
    /// graphics.effect.<id> flags decide each effect,
    /// defaulting to whatever the device preset chose.
    /// This is the graphics-defaults hook a pack uses;
    /// the launch default itself lives in GameViewModel.
    @MainActor private var remoteDefaultConfig: GraphicsQualityConfig {
        var config = GraphicsQualityConfig.deviceDefault()
        for effect in GraphicsEffect.allCases {
            config.setEnabled(
                VelvetPackStore.flag(
                    "graphics.effect.\(effect.id)",
                    config.isEnabled(effect)),
                for: effect)
        }
        return config
    }

    @MainActor
    private func presetButton(_ title: String, config: GraphicsQualityConfig) -> some View {
        let isActive = viewModel.graphicsQuality == config
        return Button {
            viewModel.applyGraphicsPreset(config)
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(isActive ? Color.black : Color.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(isActive ? HUDTheme.gold : HUDTheme.surfaceFill)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .overlay(
                    RoundedRectangle(cornerRadius: 9)
                        .stroke(isActive ? HUDTheme.gold : HUDTheme.border, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - All 11 effects

    @MainActor private var allEffectsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(VelvetPackStore.text("text.graphics.effects", "GRAPHICS EFFECTS")) (\(Int(VelvetPackStore.number("graphics.effectCount", 11))))")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(1.1)
                    .foregroundStyle(HUDTheme.gold)
                Spacer()
                Text("\(VelvetPackStore.text("text.graphics.paint", "Paint")): \(CarPaintShader.statusLabel)")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.62))
            }

            ForEach(GraphicsEffect.allCases.filter {
                VelvetPackStore.flag("graphics.effect.\($0.id).visible", true)
            }, id: \.id) { effect in
                let isOn = viewModel.graphicsQuality.isEnabled(effect)
                HStack(spacing: 12) {
                    Image(systemName: VelvetPackStore.text("text.graphics.effect.\(effect.id).symbol", effect.symbol))
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(isOn ? HUDTheme.gold : Color.white.opacity(0.5))
                        .frame(width: 28, height: 28)
                        .background(isOn ? HUDTheme.gold.opacity(0.14) : Color.white.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 7))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("#\(effect.indexNumber) \(VelvetPackStore.text("text.graphics.effect.\(effect.id).title", effect.title))")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(.white)
                            supportBadge(effect.supportLevel)
                        }
                        Text(VelvetPackStore.text("text.graphics.effect.\(effect.id).subtitle", effect.subtitle))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.65))
                    }

                    Spacer()

                    Toggle(
                        VelvetPackStore.text("text.graphics.effect.\(effect.id).title", effect.title),
                        isOn: Binding(
                            get: { isOn },
                            set: { on in viewModel.setGraphicsEffect(effect, enabled: on) }
                        )
                    )
                    .labelsHidden()
                    .tint(HUDTheme.rose)
                }
                .padding(11)
                .background(HUDTheme.panelFill)
                .clipShape(RoundedRectangle(cornerRadius: 11))
                .overlay(
                    RoundedRectangle(cornerRadius: 11)
                        .stroke(isOn ? HUDTheme.borderGold : HUDTheme.border, lineWidth: 1)
                )
            }
        }
    }

    @MainActor
    private func supportBadge(_ level: GraphicsSupportLevel) -> some View {
        let color: Color
        switch level {
        case .supported:
            color = HUDTheme.uiColor("graphics.supportSupported", fallback: .green)
        case .partial: color = HUDTheme.gold
        case .approximation:
            color = HUDTheme.uiColor("graphics.supportApproximation", fallback: .orange)
        }
        return Text(VelvetPackStore.text("text.graphics.support.\(level.label)", level.label).uppercased())
            .font(.system(size: 8.5, weight: .heavy, design: .rounded))
            .tracking(0.4)
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.14))
            .clipShape(Capsule())
    }
}
