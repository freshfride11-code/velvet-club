//
//  CityCamera.swift
//  Velvet City
//
//  GTA-style over-the-shoulder boom. The camera sits
//  behind and slightly above the player, orbits with a
//  right-side drag, and pulls in along the exact 3D boom
//  when a wall is in the way. Horizontal distance is
//  never shortened while leaving Y high, so the shot
//  cannot snap into a bird's-eye view or clip into a
//  building interior.
//

import Foundation
import simd

enum CityCamera {

    static let streetDistance: Float = 5.2
    static let streetHeight: Float = 2.15
    static let driveDistance: Float = 8.4
    static let previewDistance: Float = 3.4
    static let minPitch: Float = 0.10
    static let maxPitch: Float = 0.40
    static let defaultPitch: Float = 0.20
    static let clearance: Float = 0.55
    static let minBoom: Float = 1.35

    struct Pose {
        var position: SIMD3<Float>
        var target: SIMD3<Float>
    }

    /// Desired boom from yaw, pitch and distance. Pitch
    /// stays in a gentle third-person band, never top-down.
    static func desiredPose(
        player: SIMD3<Float>,
        yaw: Float,
        pitch: Float,
        distance: Float,
        lookAhead: SIMD3<Float>,
        targetY: Float
    ) -> Pose {
        let clampedPitch = min(max(pitch, minPitch), maxPitch)
        let target = SIMD3<Float>(
            player.x + lookAhead.x, targetY,
            player.z + lookAhead.z)
        let offset = SIMD3<Float>(
            sin(yaw) * cos(clampedPitch),
            sin(clampedPitch),
            cos(yaw) * cos(clampedPitch)) * distance
        var position = target + offset
        // Keep the authored over-shoulder height even if
        // pitch is nudged, so the horizon stays readable.
        let wantedY = targetY + (streetHeight - 1.45)
        if distance >= streetDistance - 0.2 {
            position.y = max(position.y, wantedY * 0.92)
        }
        return Pose(position: position, target: target)
    }

    /// Pull the camera along the 3D boom toward the
    /// shoulder until it sits outside every collider.
    static func resolveBoom(
        target: SIMD3<Float>,
        desired: SIMD3<Float>,
        colliders: [Collider],
        extra: [Collider] = []
    ) -> SIMD3<Float> {
        if !hits(desired, colliders: colliders, extra: extra) {
            return desired
        }
        let boom = desired - target
        let length = simd_length(boom)
        guard length > 0.001 else { return desired }
        let steps = 18
        for step in 1...steps {
            let t = 1 - Float(step) / Float(steps)
            let sample = target + boom * t
            if !hits(sample, colliders: colliders, extra: extra) {
                let pulled = max(minBoom / length, t - clearance / length)
                var resolved = target + boom * min(t, pulled)
                resolved.y = target.y + boom.y * min(t, pulled)
                return resolved
            }
        }
        let fallbackT = min(1, minBoom / length)
        return target + boom * fallbackT
    }

    static func hits(
        _ position: SIMD3<Float>,
        colliders: [Collider],
        extra: [Collider]
    ) -> Bool {
        let point = SIMD2<Float>(position.x, position.z)
        if Collision.cameraBlocked(
            at: point, colliders: colliders, radius: clearance) {
            return true
        }
        if Collision.cameraBlocked(
            at: point, colliders: extra, radius: clearance) {
            return true
        }
        return false
    }

    /// Exponential damp, frame-rate independent.
    static func damp(
        current: SIMD3<Float>,
        target: SIMD3<Float>,
        dt: Float,
        rate: Float
    ) -> SIMD3<Float> {
        let blend = 1 - exp(-rate * max(dt, 0))
        return current + (target - current) * blend
    }

    static func dampAngle(
        current: Float,
        target: Float,
        dt: Float,
        rate: Float
    ) -> Float {
        var delta = target - current
        while delta > .pi { delta -= 2 * .pi }
        while delta < -.pi { delta += 2 * .pi }
        let blend = 1 - exp(-rate * max(dt, 0))
        return current + delta * blend
    }

    /// Live camera horizontal axes. Joystick UP always
    /// walks into the screen, even after a boom pull-in.
    static func horizontalAxes(
        cameraPosition: SIMD3<Float>,
        lookTarget: SIMD3<Float>,
        fallbackYaw: Float
    ) -> (forward: SIMD3<Float>, right: SIMD3<Float>) {
        var forward = SIMD3<Float>(
            lookTarget.x - cameraPosition.x,
            0,
            lookTarget.z - cameraPosition.z)
        let length = simd_length(forward)
        if length < 0.05 {
            forward = SIMD3<Float>(
                -sin(fallbackYaw), 0, -cos(fallbackYaw))
        } else {
            forward /= length
        }
        let right = SIMD3<Float>(forward.z, 0, -forward.x)
        return (forward, right)
    }
}
