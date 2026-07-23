import ARKit
import QuartzCore
import RealityKit
import SwiftUI

/// Create one mount per interactive entity. Attachments added to these mounts
/// follow the entity, but their orientation can be locked to the initial viewer.
@MainActor
func addHUDMount(below entity: Entity, name: String) -> Entity {
    let mount = Entity()
    mount.name = "\(name)HUDMount"
    mount.position = [0, -0.245, 0.075]
    entity.addChild(mount)
    return mount
}

/// Call once after tracking becomes available. Do not run this every frame when
/// the panel should keep its initial facing direction.
@MainActor
func lockHUDOrientation(
    mounts: [Entity],
    towardInitialViewerFrom worldTracking: WorldTrackingProvider
) -> Bool {
    guard let device = worldTracking.queryDeviceAnchor(atTimestamp: CACurrentMediaTime()) else {
        return false
    }
    let transform = device.originFromAnchorTransform
    let viewer = SIMD3<Float>(
        transform.columns.3.x,
        transform.columns.3.y,
        transform.columns.3.z
    )

    for mount in mounts {
        mount.look(
            at: viewer,
            from: mount.position(relativeTo: nil),
            relativeTo: nil,
            forward: .positiveZ
        )
    }
    return true
}

/// RealityView usage:
///
/// Attachment(id: "face-description") { FaceDescriptionView() }
///
/// if let panel = attachments.entity(for: "face-description"),
///    panel.parent == nil {
///     faceHUDMount.addChild(panel)
/// }
///
/// Keep only a lightweight crosshair on `AnchorEntity(.head)`. Put text,
/// sliders, and other controls on model-bound mounts to avoid blocking vision.
