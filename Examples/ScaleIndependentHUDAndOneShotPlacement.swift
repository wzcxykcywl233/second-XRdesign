import ARKit
import QuartzCore
import RealityKit

/// Use siblings when a HUD should follow a scaled model's position without
/// inheriting the model's scale.
@MainActor
func addScaleIndependentHUDMount(
    above model: Entity,
    in placementRoot: Entity,
    name: String,
    verticalGap: Float = 0.12
) -> Entity {
    let bounds = model.visualBounds(relativeTo: placementRoot)
    let mount = Entity()
    mount.name = "\(name)HUDMount"
    mount.position = [
        bounds.center.x,
        bounds.center.y + bounds.extents.y * 0.5 + verticalGap,
        bounds.center.z
    ]
    placementRoot.addChild(mount)
    return mount
}

/// Locks a placement transform once, then orients model HUDs toward the
/// visitor once. HUDs registered before placement are held until it is locked.
@MainActor
final class OneShotPlacementHUDCoordinator {
    private let worldTracking: WorldTrackingProvider
    private var pendingHUDMounts: [Entity] = []
    private(set) var isPlacementLocked = false

    init(worldTracking: WorldTrackingProvider) {
        self.worldTracking = worldTracking
    }

    @discardableResult
    func lockPlacement(_ transform: simd_float4x4, for placementRoot: Entity) -> Bool {
        guard !isPlacementLocked else { return false }
        placementRoot.setTransformMatrix(transform, relativeTo: nil)
        isPlacementLocked = true
        orientPendingHUDsIfPossible()
        return true
    }

    func orientTowardVisitorAfterPlacement(_ mount: Entity) {
        if isPlacementLocked, orientTowardCurrentVisitor(mount) {
            return
        }
        guard !pendingHUDMounts.contains(where: { $0 === mount }) else { return }
        pendingHUDMounts.append(mount)
    }

    /// Retry after tracking becomes available. Successfully oriented mounts
    /// are removed, so each mount is oriented at most once.
    func orientPendingHUDsIfPossible() {
        pendingHUDMounts.removeAll(where: orientTowardCurrentVisitor)
    }

    private func orientTowardCurrentVisitor(_ mount: Entity) -> Bool {
        guard let device = worldTracking.queryDeviceAnchor(
            atTimestamp: CACurrentMediaTime()
        ), device.isTracked else {
            return false
        }
        let transform = device.originFromAnchorTransform
        let visitor = SIMD3<Float>(
            transform.columns.3.x,
            transform.columns.3.y,
            transform.columns.3.z
        )
        mount.look(
            at: visitor,
            from: mount.position(relativeTo: nil),
            relativeTo: nil,
            forward: .positiveZ
        )
        return true
    }
}

/// RealityView usage:
///
/// let placementRoot = Entity()
/// let model = try await ModelEntity(named: "Model.usdz", in: .main)
/// model.scale = SIMD3<Float>(repeating: 0.01)
/// placementRoot.addChild(model)
///
/// let hudMount = addScaleIndependentHUDMount(
///     above: model,
///     in: placementRoot,
///     name: "model"
/// )
/// hudMount.addChild(attachment)
/// coordinator.orientTowardVisitorAfterPlacement(hudMount)
///
/// // Call once after selecting a stable floor transform, then stop the
/// // placement polling task.
/// if coordinator.lockPlacement(floorTransform, for: placementRoot) {
///     placementPollingTask?.cancel()
///     placementPollingTask = nil
/// }
