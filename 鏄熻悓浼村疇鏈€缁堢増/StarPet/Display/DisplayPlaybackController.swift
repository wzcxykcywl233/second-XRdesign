import Foundation
import RealityKit

@MainActor
final class DisplayPlaybackController {
    private var tasks: [ObjectIdentifier: Task<Void, Never>] = [:]
    private var isPlaying: Set<ObjectIdentifier> = []
    private var baseTransforms: [ObjectIdentifier: Transform] = [:]
    private var activeEntities: [ObjectIdentifier: Entity] = [:]

    func play(for entity: Entity, config: AppModel.AnimationConfig) {
        stop(for: entity, restoreBase: true)

        let id = ObjectIdentifier(entity)
        let baseTransform = entity.transform
        baseTransforms[id] = baseTransform
        activeEntities[id] = entity
        isPlaying.insert(id)

        tasks[id] = Task { [weak entity] in
            var elapsed: Float = 0
            while !Task.isCancelled {
                guard let entity else { break }
                elapsed += 1.0 / 60.0
                entity.transform = Self.transform(from: baseTransform, config: config, elapsed: elapsed)
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    func stop(for entity: Entity, restoreBase: Bool = true) {
        let id = ObjectIdentifier(entity)
        tasks[id]?.cancel()
        tasks.removeValue(forKey: id)
        isPlaying.remove(id)
        if restoreBase, let baseTransform = baseTransforms[id] {
            entity.transform = baseTransform
        }
        baseTransforms.removeValue(forKey: id)
        activeEntities.removeValue(forKey: id)
    }

    func stopAll() {
        for id in tasks.keys { tasks[id]?.cancel() }
        for (id, baseTransform) in baseTransforms {
            if let entity = activeEntities[id] {
                entity.transform = baseTransform
            }
        }
        tasks.removeAll()
        isPlaying.removeAll()
        baseTransforms.removeAll()
        activeEntities.removeAll()
    }

    func stopAll(except entity: Entity) {
        let keep = ObjectIdentifier(entity)
        for (id, task) in tasks where id != keep {
            task.cancel()
            if let baseTransform = baseTransforms[id],
               let entity = activeEntities[id] {
                entity.transform = baseTransform
            }
        }
        tasks = tasks.filter { $0.key == keep }
        isPlaying = isPlaying.filter { $0 == keep }
        baseTransforms = baseTransforms.filter { $0.key == keep }
        activeEntities = activeEntities.filter { $0.key == keep }
    }

    func isPlaying(_ entity: Entity) -> Bool {
        isPlaying.contains(ObjectIdentifier(entity))
    }

    func staticTransform(for entity: Entity) -> Transform {
        baseTransforms[ObjectIdentifier(entity)] ?? entity.transform
    }

    private static func transform(
        from base: Transform,
        config: AppModel.AnimationConfig,
        elapsed: Float
    ) -> Transform {
        var next = base

        switch config.move.style {
        case .none:
            break
        case .pingPong:
            let offset = sin(elapsed * config.move.speed * 2 * .pi) * config.move.amplitude
            next.translation += axisVector(config.move.axis) * offset
        case .circle:
            let angle = elapsed * config.move.speed * 2 * .pi
            let x = cos(angle) * config.move.radius
            let y = sin(angle) * config.move.radius
            switch config.move.axis {
            case .x: next.translation += SIMD3<Float>(0, x, y)
            case .y: next.translation += SIMD3<Float>(x, 0, y)
            case .z: next.translation += SIMD3<Float>(x, y, 0)
            }
        }

        if config.rotate.enabled {
            let radians = elapsed * config.rotate.degreesPerSecond * .pi / 180
            next.rotation = base.rotation * simd_quatf(angle: radians, axis: axisVector(config.rotate.axis))
        }

        if config.scale.enabled {
            let midpoint = (config.scale.minScale + config.scale.maxScale) / 2
            let swing = (config.scale.maxScale - config.scale.minScale) / 2
            let factor = midpoint + sin(elapsed * config.scale.speed * 2 * .pi) * swing
            next.scale = base.scale * SIMD3<Float>(repeating: factor)
        }

        return next
    }

    private static func axisVector(_ axis: AppModel.Axis) -> SIMD3<Float> {
        switch axis {
        case .x: return SIMD3<Float>(1, 0, 0)
        case .y: return SIMD3<Float>(0, 1, 0)
        case .z: return SIMD3<Float>(0, 0, 1)
        }
    }
}
