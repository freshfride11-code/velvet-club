import RealityKit
import Foundation
@MainActor final class RacingEffectsSystem {
    var showroomWheel: Entity?
    var ownedWheel: Entity?
    func attachShowroom(_ e: Entity?) { showroomWheel = e }
    func attachOwned(_ e: Entity?) { ownedWheel = e }
    func update(dt: Float, speed: Float, steer: Float) {
        let roll = speed * dt / 0.34
        for w in [showroomWheel, ownedWheel].compactMap({$0}) {
            w.orientation = simd_quatf(angle: roll, axis: [1,0,0]) * w.orientation
        }
    }
}
