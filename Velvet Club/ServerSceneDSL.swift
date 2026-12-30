//
//  ServerSceneDSL.swift
//  Velvet City
//
//  Generic server scene interpreter, schema 5. This is
//  the last-build contract: once this file ships, a
//  downloaded pack edits the city itself with data ops,
//  so placement, removal, colour, lighting, collision,
//  camera, traffic, NPC, venue, HUD and gameplay changes
//  never need another app build. Only a genuinely new
//  engine feature (a new shader pass, a new physics
//  type, executable code) still needs a build, because
//  packs cannot ship Swift or shader code.
//
//  Op vocabulary, all fields optional per op:
//    spawn          asset USDZ or shape box, sphere,
//                   cylinder, cone, plane, capsule,
//                   disc, ring, tree, palm, building,
//                   sign, text, light; count with
//                   layout row, grid, circle, scatter;
//                   children nest under the spawn
//    remove, hide, show
//                   target name exact, or match
//                   contains, prefix, suffix; applies
//                   to streamed chunks as they build,
//                   so removed things stay removed
//    transform, move, scale, rotate
//                   position, offset, rotationDeg,
//                   yawDeg, scale, scaleXYZ on target
//                   Asset and target scaleXYZ is
//                   collapsed to one uniform factor
//                   (geometric mean) so a pack can
//                   never squash a model; only bare
//                   shapes may stretch, and shapes
//                   already carry size.
//    material       color, emissive, emissiveIntensity,
//                   opacity, roughness, metallic,
//                   clearcoat, texture, normalTexture,
//                   materialName filter, unlit
//    light          point, spot, directional on target
//                   or spawned at position
//    colliderAdd, colliderRemove
//                   circle or box footprint, or drop
//                   footprints near a point
//    setNumber, setFlag, setText, camera, traffic,
//    npc, venue, weather, hour, ui
//                   write any dotted config key live
//    animation      on spawn: spin, bob, sway, pulse,
//                   orbit, pingpong, flicker
//
//  Safety caps come from pack numbers scene.maxOps,
//  scene.maxSpawned, scene.maxLights so a bad pack can
//  be throttled from the server too. The banned coupe
//  can never spawn: AssetLoader refuses it.
//

import Foundation
import RealityKit
import UIKit
import simd

@MainActor
enum ServerSceneDSL {

    static let rootName = "serverSceneRoot"
    private static let colliderOwnerPrefix = "serverScene:"

    private struct Animated {
        weak var entity: Entity?
        var basePosition: SIMD3<Float>
        var baseScale: SIMD3<Float>
        var baseOrientation: simd_quatf
        var animation: VelvetPackStore.Config.SceneAnimation
    }

    private static var animated: [Animated] = []
    private static var elapsed: Float = 0
    private static var appliedGeneration = -1
    private static var appliedVenue = ""
    private static var spawnTask: Task<Void, Never>?

    /// Ops that apply in a venue. Venue absent or "all"
    /// applies everywhere.
    static func ops(forVenue venue: String)
        -> [VelvetPackStore.Config.SceneOp] {
        guard VelvetPackStore.flag("scene.dslEnabled", true)
        else { return [] }
        // Legacy pre-v2 packs authored thousands of sceneOps inside the old
        // 535 x 440 m diorama (including double-scaled v29-taxi props and
        // stacked signs). Keep indoor venues, sky, audio, and car textures
        // active, and only run street sceneOps from packs built for Miami v2.
        if venue == "street", !VelvetPackStore.isMiamiV2Pack {
            // Ops authored for the Miami v2 world carry the
            // v2city- id prefix and run even while legacy
            // packs stay quarantined. Legacy diorama ops
            // never carry that prefix, so they stay blocked.
            let cap = max(0, Int(VelvetPackStore.number(
                "scene.maxOps", 600)))
            return Array(VelvetPackStore.config.sceneOps
                .filter { op in
                    op.enabled
                        && op.id.hasPrefix("v2city-")
                        && (op.venue == nil
                            || op.venue == "street"
                            || op.venue == "all")
                }
                .prefix(cap))
        }
        let cap = max(0, Int(VelvetPackStore.number(
            "scene.maxOps", 600)))
        return Array(VelvetPackStore.config.allSceneOps
            .filter { op in
                guard op.enabled else { return false }
                guard let v = op.venue, !v.isEmpty,
                      v != "all" else { return true }
                return v == venue
            }
            .prefix(cap))
    }

    /// Rebuild the server scene under root for a venue.
    /// Idempotent: previous server entities, animations
    /// and colliders are dropped first, so applying a
    /// new pack fully replaces the old server scene.
    /// Returns ops that GameViewModel must own (toast,
    /// quest, coins, gems, xp, sound, venue travel).
    @discardableResult
    static func apply(root: Entity, venue: String)
        -> [VelvetPackStore.Config.SceneOp] {
        spawnTask?.cancel()
        animated.removeAll()
        CityColliderRegistry.clear(prefix: colliderOwnerPrefix)
        root.findEntity(named: rootName)?.removeFromParent()
        VelvetPackStore.clearRuntimeOverrides()

        let holder = Entity()
        holder.name = rootName
        root.addChild(holder)

        var deferred: [VelvetPackStore.Config.SceneOp] = []
        var lightBudget = max(0, Int(VelvetPackStore.number(
            "scene.maxLights", 24)))
        var spawnBudget = max(0, Int(VelvetPackStore.number(
            "scene.maxSpawned", 800)))
        let allOps = ops(forVenue: venue)
        // Config writes first so spawn, camera, traffic
        // and HUD ops in the same pack read new values.
        for op in allOps where isConfigOp(op.op) {
            applyConfigOp(op)
        }
        for op in allOps where !isConfigOp(op.op) {
            switch op.op {
            case "spawn", "light":
                spawn(op, into: holder,
                      lightBudget: &lightBudget,
                      spawnBudget: &spawnBudget)
            case "remove", "hide", "show", "transform",
                 "move", "scale", "rotate", "material":
                applyToTargets(op, in: root)
            case "colliderAdd":
                registerCollider(op, at: vec(op.position))
            case "colliderRemove":
                if let target = op.target, !target.isEmpty {
                    CityColliderRegistry.clear(
                        owner: colliderOwnerPrefix + target)
                }
                if let position = op.position {
                    CityColliderRegistry.removeNear(
                        vec(position),
                        radius: op.radius ?? 1.5)
                }
            case "toast", "quest", "coins", "gems", "xp",
                 "sound", "venueTravel", "travel":
                deferred.append(op)
            default:
                break
            }
        }
        appliedGeneration = VelvetPackStore.generation
        appliedVenue = venue
        return deferred
    }

    /// True when the scene needs rebuilding for this
    /// venue, e.g. a pack landed mid-session.
    static func needsApply(venue: String) -> Bool {
        appliedGeneration != VelvetPackStore.generation
            || appliedVenue != venue
    }

    /// Apply remove, hide, show, transform and material
    /// ops to a freshly built streamed chunk or venue
    /// holder, so server removals and recolours survive
    /// restreaming instead of coming back. Spawn ops are
    /// not repeated per chunk.
    static func applyOverrides(to holder: Entity,
                               venue: String) {
        for op in ops(forVenue: venue)
        where ["remove", "hide", "show", "transform",
               "move", "scale", "rotate", "material"]
            .contains(op.op) {
            applyToTargets(op, in: holder)
        }
    }

    /// Per-frame server animation. Called from the game
    /// step; dt is already clamped by the caller.
    static func tick(dt: Float) {
        guard !animated.isEmpty else { return }
        elapsed += dt
        animated.removeAll { $0.entity == nil }
        for item in animated {
            guard let entity = item.entity,
                  entity.isEnabled else { continue }
            let a = item.animation
            let speed = a.speed ?? 1
            let amplitude = a.amplitude ?? 0.25
            let phase = a.phase ?? 0
            let t = elapsed * speed + phase
            switch a.type {
            case "spin":
                let axis = normalized(vec(a.axis,
                    fallback: SIMD3<Float>(0, 1, 0)))
                entity.orientation = simd_quatf(
                    angle: t, axis: axis)
                    * item.baseOrientation
            case "bob":
                entity.position = item.basePosition
                    + SIMD3<Float>(0, sin(t) * amplitude, 0)
            case "sway":
                entity.orientation = simd_quatf(
                    angle: sin(t) * amplitude,
                    axis: SIMD3<Float>(0, 0, 1))
                    * item.baseOrientation
            case "pulse":
                let s = 1 + sin(t) * amplitude
                entity.scale = item.baseScale * s
            case "orbit":
                entity.position = item.basePosition
                    + SIMD3<Float>(cos(t) * amplitude, 0,
                                   sin(t) * amplitude)
            case "pingpong":
                let target = vec(a.target,
                    fallback: item.basePosition)
                let k = (sin(t) + 1) * 0.5
                entity.position = item.basePosition
                    + (target - item.basePosition) * k
            case "flicker":
                let on = sin(t * 13.7) + sin(t * 7.3) > -0.6
                entity.isEnabled = on
            default:
                break
            }
        }
    }

    // MARK: - Config ops

    private static func isConfigOp(_ op: String) -> Bool {
        ["setNumber", "setFlag", "setText", "camera",
         "traffic", "npc", "venue", "weather", "hour",
         "ui"].contains(op)
    }

    /// camera, traffic, npc, venue, weather and hour
    /// ops are config writes with a fixed prefix, so a
    /// pack retunes those systems by key without the
    /// interpreter knowing each system's internals.
    private static func applyConfigOp(
        _ op: VelvetPackStore.Config.SceneOp) {
        let prefix: String?
        switch op.op {
        case "camera": prefix = "camera."
        case "traffic": prefix = "traffic."
        case "npc": prefix = "npc."
        case "venue": prefix = "venue."
        case "weather": prefix = "weather."
        case "hour": prefix = nil
        default: prefix = nil
        }
        if op.op == "hour", let value = op.value {
            VelvetPackStore.setRuntimeNumber(
                "sky.preferredHour", value)
            VelvetPackStore.setRuntimeNumber(
                "clock.hourOverride", value)
            return
        }
        guard let rawKey = op.key ?? op.target,
              !rawKey.isEmpty else { return }
        let key: String
        if let prefix, !rawKey.hasPrefix(prefix) {
            key = prefix + rawKey
        } else {
            key = rawKey
        }
        if let value = op.value {
            VelvetPackStore.setRuntimeNumber(key, value)
        }
        if let flag = op.flagValue {
            VelvetPackStore.setRuntimeFlag(key, flag)
        }
        if let text = op.text {
            VelvetPackStore.setRuntimeText(key, text)
        }
        if op.op == "ui", let visible = op.visible {
            VelvetPackStore.setRuntimeFlag(
                "hud.show.\(rawKey)", visible)
        }
    }

    // MARK: - Spawn

    private static func spawn(
        _ op: VelvetPackStore.Config.SceneOp,
        into holder: Entity,
        lightBudget: inout Int,
        spawnBudget: inout Int) {
        let count = min(max(1, op.count ?? 1),
                        max(0, spawnBudget))
        guard count > 0 else { return }
        spawnBudget -= count
        let positions = layoutPositions(op, count: count)
        for (index, position) in positions.enumerated() {
            let entity = makeEntity(op, index: index,
                                    lightBudget: &lightBudget)
            entity.name = op.id.isEmpty
                ? "serverScene_\(index)"
                : (count > 1 ? "\(op.id)_\(index)" : op.id)
            entity.position = position
            entity.orientation = orientation(of: op)
            entity.scale = scaleVector(of: op)
            if let visible = op.visible {
                entity.isEnabled = visible
            }
            holder.addChild(entity)
            for child in op.children where child.enabled {
                var childBudget = spawnBudget
                var childLights = lightBudget
                spawn(child, into: entity,
                      lightBudget: &childLights,
                      spawnBudget: &childBudget)
                spawnBudget = childBudget
                lightBudget = childLights
            }
            if let collider = op.collider, collider.enabled {
                registerCollider(op, at: position)
            } else if op.collider == nil,
                      op.op == "spawn",
                      VelvetPackStore.flag(
                        "scene.autoCollider", true),
                      let size = op.size {
                // Visible spawned geometry blocks by
                // default. A pack opts out per op with
                // collider enabled false. Nothing here
                // creates a blocker without a mesh.
                var auto = op
                auto.collider = .init()
                auto.collider?.type =
                    max(size.count > 0 ? size[0] : 1,
                        size.count > 2 ? size[2] : 1) > 2.4
                    ? "box" : "circle"
                registerCollider(auto, at: position)
            }
            if let animation = op.animation {
                animated.append(Animated(
                    entity: entity,
                    basePosition: position,
                    baseScale: entity.scale,
                    baseOrientation: entity.orientation,
                    animation: animation))
            }
        }
    }

    private static func makeEntity(
        _ op: VelvetPackStore.Config.SceneOp,
        index: Int,
        lightBudget: inout Int) -> Entity {
        let holder = Entity()
        if op.op == "light" || op.shape == "light" {
            if lightBudget > 0 {
                lightBudget -= 1
                attachLight(op.light ?? .init(), to: holder,
                            fallbackColor: op.rgb)
            }
            return holder
        }
        if let asset = op.asset, !asset.isEmpty {
            // Placeholder keeps the spot and collider
            // honest while the USDZ parses; it is swapped
            // out, never left as a grey box. If the asset
            // is missing or banned the placeholder is
            // removed instead of faking the prop.
            let placeholder = shapeEntity(
                shape: "box",
                size: vec(op.size,
                          fallback: SIMD3<Float>(1, 1, 1)),
                op: op)
            placeholder.name = "serverScenePlaceholder"
            holder.addChild(placeholder)
            let generation = VelvetPackStore.generation
            let previous = spawnTask
            spawnTask = Task { @MainActor in
                await previous?.value
                guard !Task.isCancelled,
                      generation == VelvetPackStore.generation
                else { return }
                let loaded = await AssetLoader
                    .loadRigidClone(named: asset)
                guard !Task.isCancelled,
                      holder.parent != nil else { return }
                placeholder.removeFromParent()
                if let loaded {
                    loaded.name = asset
                    holder.addChild(loaded)
                    normalizeSpawnedVehicleIfNeeded(
                        loaded, holder: holder,
                        asset: asset, op: op)
                    if hasMaterialOverride(op) {
                        applyMaterial(op, to: loaded)
                    }
                }
            }
        } else {
            let shape = shapeEntity(
                shape: op.shape ?? "box",
                size: vec(op.size,
                          fallback: SIMD3<Float>(1, 1, 1)),
                op: op)
            holder.addChild(shape)
        }
        if let light = op.light, light.enabled,
           lightBudget > 0 {
            lightBudget -= 1
            let lightEntity = Entity()
            lightEntity.name = "serverSceneLight"
            lightEntity.position = SIMD3<Float>(
                0, op.height ?? 3, 0)
            attachLight(light, to: lightEntity,
                        fallbackColor: op.rgb)
            holder.addChild(lightEntity)
        }
        return holder
    }

    /// Procedural shapes a pack can compose into props,
    /// buildings, trees, signs and set dressing without
    /// shipping a model. Colour, emissive and texture
    /// all come from the op.
    private static func shapeEntity(
        shape: String,
        size: SIMD3<Float>,
        op: VelvetPackStore.Config.SceneOp) -> Entity {
        let material = makeMaterial(op)
        func model(_ mesh: MeshResource,
                   at position: SIMD3<Float> = .zero,
                   mat: RealityKit.Material? = nil)
            -> ModelEntity {
            let entity = ModelEntity(
                mesh: mesh, materials: [mat ?? material])
            entity.position = position
            return entity
        }
        let holder = Entity()
        switch shape {
        case "sphere", "ball":
            holder.addChild(model(.generateSphere(
                radius: max(0.01, op.radius ?? size.x * 0.5))))
        case "cylinder", "pole", "column":
            holder.addChild(model(.generateCylinder(
                height: max(0.01, op.height ?? size.y),
                radius: max(0.01, op.radius ?? size.x * 0.5)),
                at: SIMD3<Float>(0, (op.height ?? size.y) * 0.5, 0)))
        case "cone":
            // No cone mesh in the shipped RealityKit
            // surface used here; a tapered stack reads
            // as a cone and stays server-shaped.
            let height = max(0.01, op.height ?? size.y)
            let radius = max(0.01, op.radius ?? size.x * 0.5)
            let steps = 6
            for step in 0..<steps {
                let k = Float(step) / Float(steps)
                let sliceHeight = height / Float(steps)
                holder.addChild(model(.generateCylinder(
                    height: sliceHeight,
                    radius: max(0.01, radius * (1 - k * 0.92))),
                    at: SIMD3<Float>(
                        0, sliceHeight * (Float(step) + 0.5), 0)))
            }
        case "plane", "floor", "wall":
            holder.addChild(model(.generatePlane(
                width: max(0.01, size.x),
                depth: max(0.01, size.z))))
        case "disc", "puddle":
            holder.addChild(model(.generateCylinder(
                height: max(0.005, size.y),
                radius: max(0.01, op.radius ?? size.x * 0.5)),
                at: SIMD3<Float>(0, size.y * 0.5, 0)))
        case "capsule":
            let radius = max(0.01, op.radius ?? size.x * 0.5)
            let height = max(radius * 2, op.height ?? size.y)
            holder.addChild(model(.generateCylinder(
                height: height - radius * 2, radius: radius),
                at: SIMD3<Float>(0, height * 0.5, 0)))
            holder.addChild(model(.generateSphere(radius: radius),
                at: SIMD3<Float>(0, radius, 0)))
            holder.addChild(model(.generateSphere(radius: radius),
                at: SIMD3<Float>(0, height - radius, 0)))
        case "tree", "palm":
            let height = op.height ?? size.y
            var trunkOp = op
            trunkOp.color = [0.32, 0.22, 0.14]
            trunkOp.emissive = nil
            trunkOp.emissiveIntensity = nil
            holder.addChild(model(.generateCylinder(
                height: height * 0.72,
                radius: max(0.06, size.x * 0.06)),
                at: SIMD3<Float>(0, height * 0.36, 0),
                mat: makeMaterial(trunkOp)))
            var leafOp = op
            if leafOp.color == nil && leafOp.colour == nil {
                leafOp.color = [0.10, 0.42, 0.16]
            }
            let leafMaterial = makeMaterial(leafOp)
            if shape == "palm" {
                for frond in 0..<7 {
                    let angle = Float(frond) / 7 * Float.pi * 2
                    let leaf = model(.generateBox(size:
                        SIMD3<Float>(size.x * 0.55, 0.04, 0.34)),
                        mat: leafMaterial)
                    leaf.position = SIMD3<Float>(
                        cos(angle) * size.x * 0.26,
                        height * 0.78,
                        sin(angle) * size.x * 0.26)
                    leaf.orientation = simd_quatf(
                        angle: -angle, axis: SIMD3<Float>(0, 1, 0))
                        * simd_quatf(angle: 0.5,
                                     axis: SIMD3<Float>(0, 0, 1))
                    holder.addChild(leaf)
                }
            } else {
                for (offset, scale) in [
                    (SIMD3<Float>(0, height * 0.82, 0), Float(1)),
                    (SIMD3<Float>(size.x * 0.22, height * 0.68, 0), Float(0.7)),
                    (SIMD3<Float>(-size.x * 0.22, height * 0.70, size.z * 0.12), Float(0.66))
                ] {
                    holder.addChild(model(.generateSphere(
                        radius: size.x * 0.34 * scale),
                        at: offset, mat: leafMaterial))
                }
            }
        case "building", "tower":
            let body = model(.generateBox(size: size),
                             at: SIMD3<Float>(0, size.y * 0.5, 0))
            holder.addChild(body)
            // Lit window grid on the street face. Count
            // is capped; a pack recolours or removes the
            // whole building with one op either way.
            var windowOp = op
            windowOp.color = [0.10, 0.14, 0.20]
            windowOp.emissive = op.emissive ?? [1, 0.72, 0.38]
            windowOp.emissiveIntensity =
                op.emissiveIntensity ?? 1.6
            let windowMaterial = makeMaterial(windowOp)
            let floors = min(24, max(1, Int(size.y / 3)))
            let columns = min(16, max(1, Int(size.x / 2.2)))
            for floor in 0..<floors {
                for column in 0..<columns {
                    let lit = (floor * 31 + column * 17
                        + (op.seed ?? 7)) % 3 != 0
                    guard lit else { continue }
                    let x = -size.x * 0.5
                        + (Float(column) + 0.5)
                        * size.x / Float(columns)
                    let y = (Float(floor) + 0.55)
                        * size.y / Float(floors)
                    holder.addChild(model(.generateBox(size:
                        SIMD3<Float>(1.1, 1.5, 0.06)),
                        at: SIMD3<Float>(
                            x, y, size.z * 0.5 + 0.04),
                        mat: windowMaterial))
                }
            }
            var roofOp = op
            roofOp.emissive = nil
            roofOp.emissiveIntensity = nil
            holder.addChild(model(.generateBox(size:
                SIMD3<Float>(size.x + 0.5, 0.35, size.z + 0.5)),
                at: SIMD3<Float>(0, size.y + 0.17, 0),
                mat: makeMaterial(roofOp)))
        case "sign", "text":
            let text = op.text ?? op.id
            let fontSize = CGFloat(max(0.1,
                op.height ?? 0.8))
            let mesh = MeshResource.generateText(
                text,
                extrusionDepth: 0.06,
                font: .systemFont(ofSize: fontSize,
                                  weight: .heavy),
                containerFrame: .zero,
                alignment: .center,
                lineBreakMode: .byClipping)
            let bounds = mesh.bounds
            let entity = ModelEntity(mesh: mesh,
                                     materials: [material])
            entity.position = SIMD3<Float>(
                -bounds.center.x, -bounds.center.y, 0)
            holder.addChild(entity)
            if shape == "sign" {
                var boardOp = op
                boardOp.color = [0.05, 0.05, 0.09]
                boardOp.emissive = nil
                boardOp.emissiveIntensity = nil
                let board = model(.generateBox(size:
                    SIMD3<Float>(bounds.extents.x + 0.7,
                                 bounds.extents.y + 0.5,
                                 0.12)),
                    at: SIMD3<Float>(0, 0, -0.10),
                    mat: makeMaterial(boardOp))
                holder.addChild(board)
            }
        default:
            holder.addChild(model(.generateBox(size: size),
                at: SIMD3<Float>(0, size.y * 0.5, 0)))
        }
        return holder
    }

    // MARK: - Target ops

    private static func applyToTargets(
        _ op: VelvetPackStore.Config.SceneOp,
        in root: Entity) {
        let targets = findTargets(op, in: root)
        for target in targets {
            switch op.op {
            case "remove":
                // Removing a visible thing also drops
                // footprints at its position, so no
                // invisible wall is left behind.
                let world = target.position(relativeTo: nil)
                target.removeFromParent()
                if op.collider?.enabled != false {
                    CityColliderRegistry.removeNear(
                        world, radius: op.radius ?? 1.2)
                }
            case "hide":
                target.isEnabled = false
            case "show":
                target.isEnabled = true
            case "transform", "move", "scale", "rotate":
                if let position = op.position {
                    target.position = vec(position)
                }
                if let offset = op.offset {
                    target.position += vec(offset)
                }
                if op.rotationDeg != nil || op.yawDeg != nil {
                    target.orientation = orientation(of: op)
                }
                if op.scale != nil || op.scaleXYZ != nil {
                    target.scale = scaleVector(of: op)
                }
                if let visible = op.visible {
                    target.isEnabled = visible
                }
            case "material":
                applyMaterial(op, to: target)
                if let visible = op.visible {
                    target.isEnabled = visible
                }
            default:
                break
            }
        }
    }

    private static func findTargets(
        _ op: VelvetPackStore.Config.SceneOp,
        in root: Entity) -> [Entity] {
        guard let target = op.target, !target.isEmpty
        else { return [] }
        var found: [Entity] = []
        func walk(_ entity: Entity) {
            if entity.name != rootName,
               matches(entity.name, target: target,
                       match: op.match) {
                found.append(entity)
                // A matched parent takes its children
                // with it; do not also match inside.
                return
            }
            for child in entity.children {
                if child.name == rootName,
                   op.op != "material" {
                    continue
                }
                walk(child)
            }
        }
        walk(root)
        return found
    }

    private static func matches(_ name: String,
                                target: String,
                                match: String?) -> Bool {
        switch match {
        case "contains":
            return name.localizedCaseInsensitiveContains(target)
        case "prefix":
            return name.lowercased()
                .hasPrefix(target.lowercased())
        case "suffix":
            return name.lowercased()
                .hasSuffix(target.lowercased())
        default:
            return name == target
        }
    }

    // MARK: - Materials and lights

    private static func hasMaterialOverride(
        _ op: VelvetPackStore.Config.SceneOp) -> Bool {
        op.rgb != nil || op.emissive != nil
            || op.emissiveIntensity != nil
            || op.opacity != nil || op.roughness != nil
            || op.metallic != nil || op.clearcoat != nil
            || op.texture != nil || op.unlit == true
    }

    private static func applyMaterial(
        _ op: VelvetPackStore.Config.SceneOp,
        to entity: Entity) {
        func walk(_ current: Entity) {
            if var model = current.components[
                ModelComponent.self] {
                model.materials = model.materials.map {
                    material in
                    if let filter = op.materialName,
                       !filter.isEmpty,
                       !materialName(material)
                        .localizedCaseInsensitiveContains(filter) {
                        return material
                    }
                    return override(material, with: op)
                }
                current.components.set(model)
            }
            for child in current.children { walk(child) }
        }
        walk(entity)
    }

    private static func materialName(
        _ material: RealityKit.Material) -> String {
        for child in Mirror(reflecting: material).children
        where child.label == "name" {
            if let name = child.value as? String {
                return name
            }
        }
        return ""
    }

    private static func override(
        _ material: RealityKit.Material,
        with op: VelvetPackStore.Config.SceneOp)
        -> RealityKit.Material {
        if op.unlit == true {
            var unlit = UnlitMaterial(
                color: uiColor(op.rgb ?? op.emissive
                    ?? [1, 1, 1],
                    alpha: op.opacity ?? 1))
            if let texture = loadTexture(op.texture,
                                         semantic: .color) {
                unlit.color = .init(
                    tint: unlit.color.tint,
                    texture: .init(texture))
            }
            return unlit
        }
        var pbr = (material as? PhysicallyBasedMaterial)
            ?? PhysicallyBasedMaterial()
        if let rgb = op.rgb {
            let texture = loadTexture(op.texture,
                                      semantic: .color)
            pbr.baseColor = .init(
                tint: uiColor(rgb),
                texture: texture.map {
                    .init($0)
                })
        } else if let texture = loadTexture(
            op.texture, semantic: .color) {
            pbr.baseColor = .init(
                tint: pbr.baseColor.tint,
                texture: .init(texture))
        }
        if let normal = loadTexture(op.normalTexture,
                                    semantic: .normal) {
            pbr.normal = .init(texture: .init(normal))
        }
        if let emissive = op.emissive {
            pbr.emissiveColor = .init(color: uiColor(emissive))
        }
        if let intensity = op.emissiveIntensity {
            pbr.emissiveIntensity = max(0, intensity)
            if op.emissive == nil,
               pbr.emissiveIntensity > 0 {
                // Glow in its own colour when the pack
                // only raises intensity.
                let tint = pbr.baseColor.tint
                pbr.emissiveColor = .init(color: tint)
            }
        }
        if let roughness = op.roughness {
            pbr.roughness = .init(
                floatLiteral: clamp01(roughness))
        }
        if let metallic = op.metallic {
            pbr.metallic = .init(
                floatLiteral: clamp01(metallic))
        }
        if let clearcoat = op.clearcoat {
            pbr.clearcoat = .init(
                floatLiteral: clamp01(clearcoat))
        }
        if let clearcoatRoughness = op.clearcoatRoughness {
            pbr.clearcoatRoughness = .init(
                floatLiteral: clamp01(clearcoatRoughness))
        }
        if let opacity = op.opacity {
            pbr.blending = opacity >= 0.999
                ? .opaque
                : .transparent(opacity: .init(
                    scale: clamp01(opacity)))
        }
        return pbr
    }

    private static func makeMaterial(
        _ op: VelvetPackStore.Config.SceneOp)
        -> RealityKit.Material {
        override(PhysicallyBasedMaterial(), with: op)
    }

    private static var textureCache:
        [String: TextureResource?] = [:]
    private static var textureGeneration = -1

    private static func loadTexture(
        _ name: String?,
        semantic: TextureResource.Semantic)
        -> TextureResource? {
        guard let name, !name.isEmpty else { return nil }
        if textureGeneration != VelvetPackStore.generation {
            textureCache.removeAll()
            textureGeneration = VelvetPackStore.generation
        }
        let key = "\(name)|\(semantic)"
        if let cached = textureCache[key] { return cached }
        var loaded: TextureResource?
        if let url = VelvetPackStore.textureURL(named: name) {
            loaded = try? TextureResource.load(
                contentsOf: url, withName: name,
                options: .init(semantic: semantic))
        }
        textureCache[key] = .some(loaded)
        return loaded
    }

    private static func attachLight(
        _ light: VelvetPackStore.Config.SceneLight,
        to entity: Entity,
        fallbackColor: [Float]?) {
        let color = uiColor(light.rgb ?? fallbackColor
            ?? [1, 0.82, 0.58])
        let intensity = max(0, light.intensity ?? 900)
        switch light.type {
        case "spot":
            entity.components.set(SpotLightComponent(
                color: color, intensity: intensity,
                innerAngleInDegrees: light.innerAngle ?? 24,
                outerAngleInDegrees: light.outerAngle ?? 42,
                attenuationRadius: light.radius ?? 20))
        case "directional", "sun":
            entity.components.set(DirectionalLightComponent(
                color: color, intensity: intensity,
                isRealWorldProxy: false))
        default:
            entity.components.set(PointLightComponent(
                color: color, intensity: intensity,
                attenuationRadius: light.radius ?? 18))
        }
    }

    // MARK: - Colliders

    private static func registerCollider(
        _ op: VelvetPackStore.Config.SceneOp,
        at position: SIMD3<Float>) {
        guard let collider = op.collider,
              collider.enabled else { return }
        let offset = vec(collider.offset)
        let centre = position + offset
        let owner = colliderOwnerPrefix
            + (op.id.isEmpty ? "op" : op.id)
        if collider.type == "obb" {
            let width = collider.width
                ?? (op.size?.first ?? 1)
            let depth = collider.depth
                ?? (op.size?.count ?? 0 > 2
                    ? op.size![2] : width)
            CityColliderRegistry.register(owner: owner,
                .obb(cx: centre.x, cz: centre.z,
                     halfW: width * 0.5,
                     halfD: depth * 0.5,
                     yaw: (op.yawDeg ?? 0) * .pi / 180))
        } else if collider.type == "box" {
            let width = collider.width
                ?? (op.size?.first ?? 1)
            let depth = collider.depth
                ?? (op.size?.count ?? 0 > 2
                    ? op.size![2] : width)
            CityColliderRegistry.register(owner: owner,
                .box(minX: centre.x - width * 0.5,
                     maxX: centre.x + width * 0.5,
                     minZ: centre.z - depth * 0.5,
                     maxZ: centre.z + depth * 0.5))
        } else if collider.type != "none" {
            let radius = collider.radius ?? op.radius
                ?? max(0.2, (op.size?.first ?? 1) * 0.5)
            CityColliderRegistry.register(owner: owner,
                .circle(x: centre.x, z: centre.z,
                        radius: max(0.05, radius)))
        }
    }

    // MARK: - Layout and vectors

    private static func layoutPositions(
        _ op: VelvetPackStore.Config.SceneOp,
        count: Int) -> [SIMD3<Float>] {
        let base = vec(op.position)
        guard count > 1 else { return [base] }
        let spacing = op.spacing ?? 4
        let spacingZ = op.spacingZ ?? spacing
        let rng = SeededRNG(seed: UInt64(
            bitPattern: Int64(op.seed ?? 12345)))
        return (0..<count).map { index in
            var position = base
            switch op.layout {
            case "grid":
                let columns = max(1, op.columns
                    ?? Int(ceil(sqrt(Double(count)))))
                position.x += Float(index % columns) * spacing
                position.z += Float(index / columns) * spacingZ
            case "circle", "ring":
                let angle = Float(index) / Float(count)
                    * Float.pi * 2
                let radius = op.areaRadius ?? spacing
                position.x += cos(angle) * radius
                position.z += sin(angle) * radius
            case "scatter":
                let radius = op.areaRadius ?? spacing * 4
                position.x += (rng.nextUnit() * 2 - 1) * radius
                position.z += (rng.nextUnit() * 2 - 1) * radius
            default:
                position.x += Float(index) * spacing
            }
            if let jitter = op.jitter, jitter > 0 {
                position.x += (rng.nextUnit() * 2 - 1) * jitter
                position.z += (rng.nextUnit() * 2 - 1) * jitter
            }
            return position
        }
    }

    private final class SeededRNG {
        init(seed: UInt64) { state = seed }
        var state: UInt64
        func nextUnit() -> Float {
            state = state &* 6364136223846793005
                &+ 1442695040888963407
            return Float(state >> 40) / Float(1 << 24)
        }
    }

    private static func vec(
        _ values: [Float]?,
        fallback: SIMD3<Float> = .zero) -> SIMD3<Float> {
        guard let values else { return fallback }
        return SIMD3<Float>(
            values.count > 0 && values[0].isFinite
                ? values[0] : fallback.x,
            values.count > 1 && values[1].isFinite
                ? values[1] : fallback.y,
            values.count > 2 && values[2].isFinite
                ? values[2] : fallback.z)
    }

    private static func orientation(
        of op: VelvetPackStore.Config.SceneOp)
        -> simd_quatf {
        if let degrees = op.rotationDeg {
            let r = vec(degrees) * Float.pi / 180
            return simd_quatf(angle: r.y,
                              axis: SIMD3<Float>(0, 1, 0))
                * simd_quatf(angle: r.x,
                             axis: SIMD3<Float>(1, 0, 0))
                * simd_quatf(angle: r.z,
                             axis: SIMD3<Float>(0, 0, 1))
        }
        return simd_quatf(
            angle: (op.yawDeg ?? 0) * Float.pi / 180,
            axis: SIMD3<Float>(0, 1, 0))
    }

    private static func scaleVector(
        of op: VelvetPackStore.Config.SceneOp)
        -> SIMD3<Float> {
        if let xyz = op.scaleXYZ {
            let v = vec(xyz, fallback: SIMD3<Float>(1, 1, 1))
            let clamped = SIMD3<Float>(
                max(0.001, v.x),
                max(0.001, v.y),
                max(0.001, v.z))
            // Uniform guard: asset spawns and targeted
            // transforms keep authored proportions. A
            // non-uniform scaleXYZ collapses to its
            // geometric mean, preserving volume. Bare
            // shapes keep stretch; size encodes their
            // dimensions already.
            let isAsset = !(op.asset ?? "").isEmpty
            let isTarget = !(op.target ?? "").isEmpty
            if isAsset || isTarget {
                let uniform = Float(pow(
                    Double(clamped.x * clamped.y * clamped.z),
                    1.0 / 3.0))
                return SIMD3<Float>(repeating: uniform)
            }
            return clamped
        }
        let s = max(0.001, op.scale ?? 1)
        return SIMD3<Float>(s, s, s)
    }

    private static func normalized(
        _ v: SIMD3<Float>) -> SIMD3<Float> {
        let length = simd_length(v)
        return length > 0.0001
            ? v / length : SIMD3<Float>(0, 1, 0)
    }

    private static func clamp01(_ value: Float) -> Float {
        value.isFinite ? min(1, max(0, value)) : 0
    }

    private static func uiColor(_ rgb: [Float],
                                alpha: Float = 1) -> UIColor {
        UIColor(
            red: CGFloat(clamp01(rgb.count > 0 ? rgb[0] : 1)),
            green: CGFloat(clamp01(rgb.count > 1 ? rgb[1] : 1)),
            blue: CGFloat(clamp01(rgb.count > 2 ? rgb[2] : 1)),
            alpha: CGFloat(clamp01(alpha)))
    }

    /// Prevents stale pack scaleXYZ multipliers (like v29-taxi's 2.725x on an
    /// already 5.3 m car USDZ) from spawning monster-sized cars or taxis.
    private static func normalizeSpawnedVehicleIfNeeded(
        _ loaded: Entity,
        holder: Entity,
        asset: String,
        op: VelvetPackStore.Config.SceneOp
    ) {
        let lower = asset.lowercased()
        let excluded = lower.contains("carousel")
            || lower.contains("cart")
            || lower.contains("carpet")
            || lower.contains("card")
            || lower.contains("cargo")
            || lower.contains("dealership")
            || lower.contains("bus")
            || lower.contains("truck")
            || lower.contains("boat")
            || lower.contains("ship")
            || lower.contains("yacht")
        guard !excluded else { return }
        let isCar = lower.contains("taxi")
            || lower.contains("sports-car")
            || lower.contains("supercar")
            || lower.contains("police")
            || lower.contains("sedan")
            || lower.contains("suv")
            || lower.contains("tesla")
            || lower.contains("traffic-")
        guard isCar else { return }
        let localBounds = loaded.visualBounds(relativeTo: holder)
        let localLength = max(localBounds.extents.x, localBounds.extents.z)
        guard localLength.isFinite, localLength > 0.2 else { return }
        let holderScale = max(holder.scale.x, holder.scale.z)
        let worldLength = localLength * holderScale
        let targetLength: Float
        if let col = op.collider, let w = col.width, w >= 3.2 && w <= 6.2 {
            targetLength = w
        } else {
            targetLength = 5.0
        }
        if worldLength > targetLength * 1.18 || worldLength < targetLength * 0.65 {
            let uniform = targetLength / localLength
            holder.scale = SIMD3<Float>(repeating: uniform)
        }
        let grounded = loaded.visualBounds(relativeTo: holder)
        if grounded.min.y.isFinite && abs(grounded.min.y) > 0.01 {
            loaded.position.y -= grounded.min.y
        }
    }
}
