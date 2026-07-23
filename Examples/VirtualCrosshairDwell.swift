import ARKit
import QuartzCore
import RealityKit
import simd

struct CrosshairDwellState {
    var targetName: String?
    var startedAt: TimeInterval?
    var progress: Float = 0

    @MainActor
    mutating func update(
        worldTracking: WorldTrackingProvider,
        targets: [Entity],
        dwellSeconds: TimeInterval = 3,
        alignmentThreshold: Float = 0.982
    ) -> Entity? {
        guard let device = worldTracking.queryDeviceAnchor(atTimestamp: CACurrentMediaTime()) else {
            return nil
        }

        let transform = device.originFromAnchorTransform
        let origin = SIMD3<Float>(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)
        let forward = simd_normalize(
            -SIMD3<Float>(transform.columns.2.x, transform.columns.2.y, transform.columns.2.z)
        )

        let candidate = targets
            .compactMap { target -> (Entity, Float)? in
                let offset = target.position(relativeTo: nil) - origin
                let distance = simd_length(offset)
                guard distance > 0.25, distance < 5 else { return nil }
                let alignment = simd_dot(forward, simd_normalize(offset))
                return alignment > alignmentThreshold ? (target, alignment) : nil
            }
            .max { $0.1 < $1.1 }?.0

        guard let candidate else {
            targetName = nil
            startedAt = nil
            progress = 0
            return nil
        }

        if targetName != candidate.name {
            targetName = candidate.name
            startedAt = CACurrentMediaTime()
        }

        let elapsed = CACurrentMediaTime() - (startedAt ?? CACurrentMediaTime())
        progress = min(Float(elapsed / dwellSeconds), 1)
        return elapsed >= dwellSeconds ? candidate : nil
    }
}
