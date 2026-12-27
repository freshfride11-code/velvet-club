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

    // Wide third-person framing (27 Dec fix): the old
    // 6.2 m boom at 58 degrees vertical filled the
    // screen with the character and the ground. Street
    // boom is now 9.6 m, drive 11.5 m, lens 64 degrees
    // vertical, so the space around the player reads.
    static var streetDistance: Float { Float(VelvetPackStore.number("camera.distance", 9.6)) }
    static var streetHeight: Float { Float(VelvetPackStore.number("camera.height", 2.9)) }
    static var driveDistance: Float { Float(VelvetPackStore.number("camera.driveDistance", 11.5)) }
    static var previewDistance: Float { Float(VelvetPackStore.number("camera.previewDistance", 9.6)) }
    static var minPitch: Float { Float(VelvetPackStore.number("camera.minPitch", 0.04)) }
    static var maxPitch: Float { Float(VelvetPackStore.number("camera.maxPitch", 0.40)) }
    static var defaultPitch: Float { Float(VelvetPackStore.number("camera.defaultPitch", 0.20)) }
    static var clearance: Float { Float(VelvetPackStore.number("camera.clearance", 0.55)) }
    static var minBoom: Float { Float(VelvetPackStore.number("camera.minBoom", 8.0)) }
    /// Vertical field of view in degrees, pack-driven
    /// so framing can widen from the server.
    static var fovDegrees: Float {
        min(80, max(45, Float(VelvetPackStore.number(
            "camera.fovDegrees", 64))))
    }
    /// Indoor layout distances scale up by this so
    /// venues frame as wide as the street.
    static var indoorDistanceScale: Float {
        Float(VelvetPackStore.number(
            "camera.indoorDistanceScale", 1.25))
    }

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
        // Floor on camera height so a low pitch drag
        // never drops the lens to ground level and
        // crops the view to the character's back.
        position.y = max(position.y, streetHeight)
        return Pose(position: position, target: target)
    }

    /// Keeps the camera out of walls WITHOUT the old
    /// close-up switch: pulling straight in along the
    /// boom (down to 5.4 m) is what snapped the shot
    /// onto the character whenever anything stood
    /// behind them. Now the boom first swings sideways
    /// and lifts at full length, and only shortens as
    /// a last resort, never below minBoom or 84% of
    /// the desired length, whichever is larger.
    static func resolveBoom(
        target: SIMD3<Float>,
        desired: SIMD3<Float>,
        colliders: [Collider],
        extra: [Collider] = []
    ) -> SIMD3<Float> {
        if !segmentBlocked(from: target, to: desired,
                           colliders: colliders, extra: extra) {
            return desired
        }
        let boom = desired - target
        let length = simd_length(boom)
        guard length > 0.001 else { return desired }
        // Swing around the player at full length, then
        // lift, then swing-and-lift. First clear shot
        // wins, so the framing distance never changes.
        let swings: [Float] = [0.20, -0.20, 0.42, -0.42,
                               0.68, -0.68, 1.0, -1.0]
        let lifts: [Float] = [0, 0.9, 1.8]
        for lift in lifts {
            for swing in swings {
                let c = cos(swing)
                let sn = sin(swing)
                let rotated = SIMD3<Float>(
                    boom.x * c + boom.z * sn,
                    boom.y + lift,
                    -boom.x * sn + boom.z * c)
                let sample = target + rotated
                if !segmentBlocked(from: target, to: sample,
                                   colliders: colliders,
                                   extra: extra) {
                    return sample
                }
            }
        }
        // Last resort: shorten, but stay wide.
        let floorLength = max(
            length * Float(VelvetPackStore.number(
                "camera.minBoomFraction", 0.84)),
            min(minBoom, length * 0.92))
        let minT = min(1, floorLength / length)
        let steps = max(1, Int(VelvetPackStore.number("camera.boomSteps", 12)))
        for step in 1...steps {
            let t = 1 - Float(step) / Float(steps) * (1 - minT)
            let sample = target + boom * t
            if !hits(sample, colliders: colliders, extra: extra) {
                return target + boom * max(minT, t)
            }
        }
        return target + boom * minT
    }

    /// True when the camera endpoint sits in an
    /// obstacle or the boom segment crosses one, so a
    /// tree or wall between lens and player also
    /// triggers the swing instead of blocking the view.
    static func segmentBlocked(
        from target: SIMD3<Float>,
        to desired: SIMD3<Float>,
        colliders: [Collider],
        extra: [Collider]
    ) -> Bool {
        if hits(desired, colliders: colliders, extra: extra) {
            return true
        }
        let steps = max(2, Int(VelvetPackStore.number(
            "camera.boomSegmentSteps", 8)))
        for step in 1..<steps {
            let t = Float(step) / Float(steps)
            // Ignore the first stretch near the player:
            // the player may stand beside a tree or car
            // without the camera needing to swing.
            if t < 0.30 { continue }
            let sample = target + (desired - target) * t
            if hits(sample, colliders: colliders, extra: extra) {
                return true
            }
        }
        return false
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
