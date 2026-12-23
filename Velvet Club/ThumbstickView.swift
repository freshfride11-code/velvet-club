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
    private let baseRadius: CGFloat = 62
    private let travel: CGFloat = 42

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.10))
                .overlay(Circle().stroke(Color.white.opacity(0.35), lineWidth: 1.5))
                .frame(width: baseRadius * 2, height: baseRadius * 2)
            Circle()
                .fill(Color.white.opacity(0.85))
                .frame(width: 54, height: 54)
                .offset(knobOffset)
        }
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    var dx = value.translation.width
                    var dy = value.translation.height
                    let length = sqrt(dx * dx + dy * dy)
                    if length > travel {
                        dx *= travel / length
                        dy *= travel / length
                    }
                    knobOffset = CGSize(width: dx, height: dy)
                    onChange(SIMD2<Float>(Float(dx / travel), Float(dy / travel)))
                }
                .onEnded { _ in
                    knobOffset = .zero
                    onChange(.zero)
                }
        )
    }
}
