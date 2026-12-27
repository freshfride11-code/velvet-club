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
                VStack(alignment: .leading, spacing: 16) {
                    benchmarkCard
                    presetRow
                    allEffectsSection
                }
                .padding(16)
            }
            .background(
                LinearGradient(
                    colors: [
                        Color(red: 0.04, green: 0.03, blue: 0.08),
                        Color(red: 0.09, green: 0.04, blue: 0.12)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
            )
            .navigationTitle("Graphics Quality")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        viewModel.playUIClose()
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
    }

    // MARK: - Live FPS benchmark card

    private var benchmarkCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("LIVE BENCHMARK")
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
                    label: "FPS",
                    value: "\(viewModel.framesPerSecond) / \(viewModel.frameRateCap)",
                    accent: viewModel.framesPerSecond >= max(24, viewModel.frameRateCap - 6)
                        ? Color.green : HUDTheme.gold
                )
                metricBox(
                    label: "FRAME TIME",
                    value: String(format: "%.1f ms", viewModel.frameTimeMs),
                    accent: .white
                )
                metricBox(
                    label: "ACTIVE",
                    value: "\(viewModel.graphicsQuality.enabledCount)/11 FX",
                    accent: HUDTheme.rose
                )
            }

            Toggle(isOn: Binding(
                get: { viewModel.showDebugHUD },
                set: { _ in viewModel.toggleDebugHUD() }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("On-Screen FPS Overlay")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Keep FPS, ms, tier, and active effect count visible while driving.")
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

    private var presetRow: some View {
        HStack(spacing: 8) {
            presetButton("All Off", config: .allOff)
            presetButton("All On", config: .readyOn)
            presetButton("Default", config: .deviceDefault())
        }
    }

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

    private var allEffectsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("GRAPHICS EFFECTS (11)")
                    .font(.system(size: 10, weight: .heavy, design: .rounded))
                    .tracking(1.1)
                    .foregroundStyle(HUDTheme.gold)
                Spacer()
                Text("Paint: \(CarPaintShader.statusLabel)")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.62))
            }

            ForEach(GraphicsEffect.allCases, id: \.self) { effect in
                let isOn = viewModel.graphicsQuality.isEnabled(effect)
                HStack(spacing: 12) {
                    Image(systemName: effect.symbol)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(isOn ? HUDTheme.gold : Color.white.opacity(0.5))
                        .frame(width: 28, height: 28)
                        .background(isOn ? HUDTheme.gold.opacity(0.14) : Color.white.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 7))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("#\(effect.indexNumber) \(effect.title)")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(.white)
                            supportBadge(effect.supportLevel)
                        }
                        Text(effect.subtitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.65))
                    }

                    Spacer()

                    Toggle(
                        effect.title,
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

    private func supportBadge(_ level: GraphicsSupportLevel) -> some View {
        let color: Color
        switch level {
        case .supported: color = Color.green
        case .partial: color = HUDTheme.gold
        case .approximation: color = Color.orange
        }
        return Text(level.label.uppercased())
            .font(.system(size: 8.5, weight: .heavy, design: .rounded))
            .tracking(0.4)
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.14))
            .clipShape(Capsule())
    }
}
