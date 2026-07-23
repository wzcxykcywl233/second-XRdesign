#if os(visionOS)
import ARKit
import Combine
import QuartzCore
import RealityKit
import UIKit

@MainActor
final class GroundPlacementController: ObservableObject {
    @Published private(set) var status = "正在请求世界感知权限…"

    private let session = ARKitSession()
    private var worldProvider: WorldTrackingProvider?
    private var planeTask: Task<Void, Never>?
    private var placementTask: Task<Void, Never>?
    private var floorTransforms: [UUID: simd_float4x4] = [:]
    private var debugAnchors: [UUID: AnchorEntity] = [:]
    private var pendingHUDMounts: [Entity] = []
    private var hasLockedPlacement = false
    private weak var root: Entity?
    private weak var stage: Entity?

    func start(root: Entity, stage: Entity) {
        guard worldProvider == nil else { return }
        self.root = root
        self.stage = stage
        hasLockedPlacement = false
        pendingHUDMounts.removeAll()

        let world = WorldTrackingProvider()
        let planes = PlaneDetectionProvider(alignments: [.horizontal])
        worldProvider = world

        planeTask = Task { @MainActor in
            let authorization = await session.requestAuthorization(for: [.worldSensing])
            guard authorization[.worldSensing] == .allowed else {
                status = "未获得世界感知权限，无法识别地面"
                return
            }
            do {
                try await session.run([world, planes])
                status = "请观察前方地面，彩色平面表示已识别区域"
                await consumePlaneUpdates(planes)
            } catch {
                status = "地面追踪启动失败：\(error.localizedDescription)"
            }
        }

        placementTask = Task { @MainActor in
            while !Task.isCancelled {
                updateStagePlacement()
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    func stop() {
        planeTask?.cancel()
        placementTask?.cancel()
        planeTask = nil
        placementTask = nil
        session.stop()
        worldProvider = nil
        floorTransforms.removeAll()
        pendingHUDMounts.removeAll()
        hasLockedPlacement = false
        debugAnchors.values.forEach { $0.removeFromParent() }
        debugAnchors.removeAll()
    }

    func orientHUDTowardVisitor(_ mount: Entity) {
        if hasLockedPlacement, orientTowardCurrentVisitor(mount) {
            return
        }
        guard !pendingHUDMounts.contains(where: { $0 === mount }) else { return }
        pendingHUDMounts.append(mount)
    }

    private func consumePlaneUpdates(_ provider: PlaneDetectionProvider) async {
        for await update in provider.anchorUpdates {
            guard !Task.isCancelled else { return }
            let anchor = update.anchor
            switch update.event {
            case .added, .updated:
                showDebugPlane(for: anchor)
                if isFloor(anchor) {
                    floorTransforms[anchor.id] = anchor.originFromAnchorTransform
                } else {
                    floorTransforms.removeValue(forKey: anchor.id)
                }
            case .removed:
                floorTransforms.removeValue(forKey: anchor.id)
                debugAnchors[anchor.id]?.removeFromParent()
                debugAnchors.removeValue(forKey: anchor.id)
            }
        }
    }

    private func isFloor(_ anchor: PlaneAnchor) -> Bool {
        if anchor.classification == .floor { return true }
        guard let head = currentHeadTransform() else { return false }
        return head.columns.3.y - anchor.originFromAnchorTransform.columns.3.y > 0.9
    }

    private func updateStagePlacement() {
        guard !hasLockedPlacement,
              let stage,
              let head = currentHeadTransform(),
              !floorTransforms.isEmpty else { return }
        let headPosition = position(of: head)
        var forward = -SIMD3<Float>(head.columns.2.x, 0, head.columns.2.z)
        forward = simd_length(forward) > 0.001 ? simd_normalize(forward) : SIMD3<Float>(0, 0, -1)
        let desiredPosition = headPosition + forward * 1.5

        guard let floor = floorTransforms.values.min(by: {
            horizontalDistance(position(of: $0), desiredPosition) < horizontalDistance(position(of: $1), desiredPosition)
        }) else { return }

        let floorPosition = position(of: floor)
        let towardVisitor = SIMD3<Float>(headPosition.x - floorPosition.x, 0, headPosition.z - floorPosition.z)
        let zAxis = simd_length(towardVisitor) > 0.001 ? simd_normalize(towardVisitor) : SIMD3<Float>(0, 0, 1)
        let yAxis = SIMD3<Float>(0, 1, 0)
        let xAxis = simd_normalize(simd_cross(yAxis, zAxis))
        let placement = simd_float4x4(
            SIMD4<Float>(xAxis.x, xAxis.y, xAxis.z, 0),
            SIMD4<Float>(yAxis.x, yAxis.y, yAxis.z, 0),
            SIMD4<Float>(zAxis.x, zAxis.y, zAxis.z, 0),
            SIMD4<Float>(floorPosition.x, floorPosition.y + 0.006, floorPosition.z, 1)
        )
        stage.setTransformMatrix(placement, relativeTo: nil)
        hasLockedPlacement = true
        pendingHUDMounts.forEach { _ = orientTowardCurrentVisitor($0) }
        pendingHUDMounts.removeAll()
        placementTask?.cancel()
        placementTask = nil
        status = "展示台已锁定，不再刷新位置"
    }

    private func orientTowardCurrentVisitor(_ mount: Entity) -> Bool {
        guard let head = currentHeadTransform() else { return false }
        mount.look(
            at: position(of: head),
            from: mount.position(relativeTo: nil),
            relativeTo: nil,
            forward: .positiveZ
        )
        return true
    }

    private func showDebugPlane(for plane: PlaneAnchor) {
        let anchor: AnchorEntity
        if let existing = debugAnchors[plane.id] {
            anchor = existing
        } else {
            let colors: [UIColor] = [.systemGreen, .systemBlue, .systemYellow, .systemPink, .systemCyan]
            let color = colors[debugAnchors.count % colors.count].withAlphaComponent(0.42)
            let material = SimpleMaterial(color: color, roughness: 0.8, isMetallic: false)
            let visual = ModelEntity(mesh: .generatePlane(width: 0.55, depth: 0.55), materials: [material])
            visual.position.y = 0.004
            anchor = AnchorEntity()
            anchor.addChild(visual)
            root?.addChild(anchor)
            debugAnchors[plane.id] = anchor
        }
        anchor.setTransformMatrix(plane.originFromAnchorTransform, relativeTo: nil)
    }

    private func currentHeadTransform() -> simd_float4x4? {
        guard let anchor = worldProvider?.queryDeviceAnchor(atTimestamp: CACurrentMediaTime()), anchor.isTracked else { return nil }
        return anchor.originFromAnchorTransform
    }

    private func position(of transform: simd_float4x4) -> SIMD3<Float> {
        SIMD3<Float>(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)
    }

    private func horizontalDistance(_ lhs: SIMD3<Float>, _ rhs: SIMD3<Float>) -> Float {
        simd_distance(SIMD2<Float>(lhs.x, lhs.z), SIMD2<Float>(rhs.x, rhs.z))
    }
}
#endif
