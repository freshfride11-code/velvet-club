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

    static var streetDistance: Float { Float(VelvetPackStore.number("camera.distance", 6.2)) }
    static var streetHeight: Float { Float(VelvetPackStore.number("camera.height", 2.05)) }
    static var driveDistance: Float { Float(VelvetPackStore.number("camera.driveDistance", 8.4)) }
    static var previewDistance: Float { Float(VelvetPackStore.number("camera.previewDistance", 6.2)) }
    static var minPitch: Float { Float(VelvetPackStore.number("camera.minPitch", 0.08)) }
    static var maxPitch: Float { Float(VelvetPackStore.number("camera.maxPitch", 0.22)) }
    static var defaultPitch: Float { Float(VelvetPackStore.number("camera.defaultPitch", 0.12)) }
    static var clearance: Float { Float(VelvetPackStore.number("camera.clearance", 0.55)) }
    static var minBoom: Float { Float(VelvetPackStore.number("camera.minBoom", 5.4)) }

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
        let wantedY = targetY + (streetHeight - Float(VelvetPackStore.number("camera.targetHeightOffset", 1.45)))
        if distance >= streetDistance - Float(VelvetPackStore.number("camera.heightBand", 0.2)) {
            position.y = max(position.y, wantedY * Float(VelvetPackStore.number("camera.minHeightFactor", 0.92)))
        }
        return Pose(position: position, target: target)
    }

    /// Gently pulls the camera along the 3D boom if a wall
    /// is behind it, but NEVER closer than minBoom so it
    /// cannot zoom into the player's chest or face.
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
        let minT = min(1, minBoom / length)
        let steps = max(1, Int(VelvetPackStore.number("camera.boomSteps", 12)))
        for step in 1...steps {
            let t = 1 - Float(step) / Float(steps) * (1 - minT)
            let sample = target + boom * t
            if !hits(sample, colliders: colliders, extra: extra) {
                let finalT = max(minT, t)
                return target + boom * finalT
            }
        }
        return target + boom * minT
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
        let blend = 1 - exp(-rate * Float(VelvetPackStore.number("camera.smoothingScale", 1)) * max(dt, 0))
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
        let blend = 1 - exp(-rate * Float(VelvetPackStore.number("camera.angleSmoothingScale", 1)) * max(dt, 0))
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
        if length < Float(VelvetPackStore.number("camera.minForwardLength", 0.05)) {
            forward = SIMD3<Float>(
                -sin(fallbackYaw), 0, -cos(fallbackYaw))
        } else {
            forward /= length
        }
        let right = SIMD3<Float>(-forward.z, 0, forward.x)
        return (forward, right)
    }
}
