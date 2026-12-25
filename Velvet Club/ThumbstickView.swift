//
//  ThumbstickView.swift
//  Velvet Club
//
//  Left virtual thumbstick. Reports a vector in the range -1 to 1
//  on both axes, y down, matching screen space.
//

import SwiftUI

struct ThumbstickView: View {
    let onChange: (SIMD2<Float>) -> Void

    @State private var knobOffset: CGSize = .zero
    @State private var isActive = false
    private let touchDiameter: CGFloat = 148
    private let baseDiameter: CGFloat = 116
    private let knobDiameter: CGFloat = 46
    private let travel: CGFloat = 36
    private let deadzone: CGFloat = 0.08

    private let accentGold = Color(red: 0.96, green: 0.78, blue: 0.36)
    private let baseDark = Color(red: 0.07, green: 0.06, blue: 0.11)

    var body: some View {
        ZStack {
            // Generous invisible touch target so thumbs never slip onto camera orbit.
            Circle()
                .fill(Color.clear)
                .frame(width: touchDiameter, height: touchDiameter)

            // Outer sculpted ring.
            Circle()
                .fill(baseDark.opacity(isActive ? 0.52 : 0.34))
                .frame(width: baseDiameter, height: baseDiameter)
                .overlay(
                    Circle()
                        .stroke(
                            isActive
                                ? accentGold.opacity(0.75)
                                : Color.white.opacity(0.24),
                            lineWidth: isActive ? 2 : 1.25
                        )
                )

            // Subtle directional ticks (N/S/E/W).
            ForEach(0..<4, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1)
                    .fill(
                        isActive
                            ? accentGold.opacity(0.65)
                            : Color.white.opacity(0.28)
                    )
                    .frame(width: 2.5, height: 7)
                    .offset(y: -(baseDiameter / 2 - 10))
                    .rotationEffect(.degrees(Double(index) * 90))
            }

            // Inner thumb cap.
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            Color(red: 0.28, green: 0.25, blue: 0.36),
                            Color(red: 0.13, green: 0.11, blue: 0.18)
                        ],
                        center: .topLeading,
                        startRadius: 4,
                        endRadius: knobDiameter * 0.7
                    )
                )
                .frame(width: knobDiameter, height: knobDiameter)
                .overlay(
                    Circle()
                        .stroke(
                            isActive ? accentGold : Color.white.opacity(0.55),
                            lineWidth: isActive ? 2 : 1.5
                        )
                )
                .shadow(color: .black.opacity(0.55), radius: 6, y: 2)
                .offset(knobOffset)
        }
        .frame(width: touchDiameter, height: touchDiameter)
        .contentShape(Circle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    isActive = true
                    var dx = value.translation.width
                    var dy = value.translation.height
                    let rawLength = sqrt(dx * dx + dy * dy)
                    if rawLength > travel {
                        dx *= travel / rawLength
                        dy *= travel / rawLength
                    }
                    knobOffset = CGSize(width: dx, height: dy)

                    let normMag = min(rawLength / travel, 1.0)
                    guard normMag > deadzone, rawLength > 0.001 else {
                        onChange(.zero)
                        return
                    }
                    let remapped = min((normMag - deadzone) / (1.0 - deadzone), 1.0)
                    let ux = Float(dx / max(min(rawLength, travel), 0.001))
                    let uy = Float(dy / max(min(rawLength, travel), 0.001))
                    onChange(SIMD2<Float>(ux * Float(remapped), uy * Float(remapped)))
                }
                .onEnded { _ in
                    isActive = false
                    knobOffset = .zero
                    onChange(.zero)
                }
        )
    }
}
