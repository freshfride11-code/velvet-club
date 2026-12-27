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
    // Remote controls tuning; defaults are the shipped feel.
    @MainActor private var touchDiameter: CGFloat {
        CGFloat(VelvetPackStore.number("controls.joystickTouchDiameter", 148))
    }
    @MainActor private var baseDiameter: CGFloat {
        CGFloat(VelvetPackStore.number("controls.joystickBaseDiameter", 116))
    }
    @MainActor private var knobDiameter: CGFloat {
        CGFloat(VelvetPackStore.number("controls.joystickKnobDiameter", 46))
    }
    @MainActor private var travel: CGFloat {
        CGFloat(VelvetPackStore.number("controls.joystickTravel", 36))
    }
    @MainActor private var deadzone: CGFloat {
        CGFloat(VelvetPackStore.number("controls.joystickDeadzone", 0.08))
    }
    @MainActor private var sensitivity: CGFloat {
        CGFloat(VelvetPackStore.number("controls.joystickSensitivity", 1))
    }
    @MainActor private var accentGold: Color {
        HUDTheme.uiColor("controls.joystickAccent", [0.96, 0.78, 0.36])
    }
    @MainActor private var baseDark: Color {
        HUDTheme.uiColor("controls.joystickBase", [0.07, 0.06, 0.11])
    }
    @MainActor private var knobLight: Color {
        HUDTheme.uiColor("controls.joystickKnobLight", [0.28, 0.25, 0.36])
    }
    @MainActor private var knobDark: Color {
        HUDTheme.uiColor("controls.joystickKnobDark", [0.13, 0.11, 0.18])
    }

    var body: some View {
        // Captured for the drag closure, which is not
        // main-actor isolated in every SDK.
        let travelValue = travel
        let deadzoneValue = deadzone
        let sensitivityValue = sensitivity
        return ZStack {
            // Generous invisible touch target so thumbs never slip onto camera orbit.
            Circle()
                .fill(Color.clear)
                .frame(width: touchDiameter, height: touchDiameter)

            // Outer sculpted ring.
            Circle()
                .fill(baseDark.opacity(isActive ? VelvetPackStore.number("controls.joystickActiveOpacity", 0.52) : VelvetPackStore.number("controls.joystickIdleOpacity", 0.34)))
                .frame(width: baseDiameter, height: baseDiameter)
                .overlay(
                    Circle()
                        .stroke(
                            isActive
                                ? accentGold.opacity(VelvetPackStore.number("controls.joystickRingActiveOpacity", 0.75))
                                : Color.white.opacity(VelvetPackStore.number("controls.joystickRingIdleOpacity", 0.24)),
                            lineWidth: isActive ? CGFloat(VelvetPackStore.number("controls.joystickRingActiveWidth", 2)) : CGFloat(VelvetPackStore.number("controls.joystickRingIdleWidth", 1.25))
                        )
                )

            // Subtle directional ticks (N/S/E/W).
            if VelvetPackStore.flag("controls.joystickShowTicks", true) {
            ForEach(0..<4, id: \.self) { index in
                RoundedRectangle(cornerRadius: 1)
                    .fill(
                        isActive
                            ? accentGold.opacity(0.65)
                            : Color.white.opacity(0.28)
                    )
                    .frame(width: 2.5, height: 7)
                    .offset(y: -(baseDiameter / 2 - CGFloat(VelvetPackStore.number("controls.joystickTickInset", 10))))
                    .rotationEffect(.degrees(Double(index) * 90))
            }
            }

            // Inner thumb cap.
            Circle()
                .fill(
                    RadialGradient(
                        colors: [knobLight, knobDark],
                        center: .topLeading,
                        startRadius: CGFloat(VelvetPackStore.number("controls.joystickKnobGradientStart", 4)),
                        endRadius: knobDiameter * CGFloat(VelvetPackStore.number("controls.joystickKnobGradientScale", 0.7))
                    )
                )
                .frame(width: knobDiameter, height: knobDiameter)
                .overlay(
                    Circle()
                        .stroke(
                            isActive ? accentGold : Color.white.opacity(VelvetPackStore.number("controls.joystickKnobRingOpacity", 0.55)),
                            lineWidth: isActive ? CGFloat(VelvetPackStore.number("controls.joystickKnobRingActiveWidth", 2)) : CGFloat(VelvetPackStore.number("controls.joystickKnobRingIdleWidth", 1.5))
                        )
                )
                .shadow(color: .black.opacity(VelvetPackStore.number("controls.joystickShadowOpacity", 0.55)), radius: CGFloat(VelvetPackStore.number("controls.joystickShadowRadius", 6)), y: 2)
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
                    if rawLength > travelValue {
                        dx *= travelValue / rawLength
                        dy *= travelValue / rawLength
                    }
                    knobOffset = CGSize(width: dx, height: dy)

                    let normMag = min(rawLength / travelValue, 1.0)
                    guard normMag > deadzoneValue, rawLength > 0.001 else {
                        onChange(.zero)
                        return
                    }
                    let remapped = min((normMag - deadzoneValue) / max(1.0 - deadzoneValue, 0.001) * sensitivityValue, 1.0)
                    let ux = Float(dx / max(min(rawLength, travelValue), 0.001))
                    let uy = Float(dy / max(min(rawLength, travelValue), 0.001))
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
