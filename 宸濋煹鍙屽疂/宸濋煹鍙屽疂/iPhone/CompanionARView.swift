#if os(iOS)
import ARKit
import Combine
import Photos
import RealityKit
import SwiftUI
import UIKit

@MainActor
final class CompanionCameraController: ObservableObject {
    @Published var status = "移动手机寻找平面，然后点击重新放置"
    @Published var layout: ShowcaseLayout = .portrait
    weak var arView: ARView?
    private var roots: [String: Entity] = [:]
    private var anchor: AnchorEntity?

    func prepare(in arView: ARView) {
        self.arView = arView
        let configuration = ARWorldTrackingConfiguration()
        configuration.planeDetection = [.horizontal]
        configuration.environmentTexturing = .automatic
        arView.session.run(configuration)

        Task {
            await loadModels()
            placeModelsInFront()
        }
    }

    func placeModelsInFront() {
        guard let arView, let frame = arView.session.currentFrame else {
            status = "正在等待相机追踪"
            return
        }

        anchor?.removeFromParent()
        var cameraOffset = matrix_identity_float4x4
        cameraOffset.columns.3 = SIMD4<Float>(0, -1.05, layout.distance, 1)
        let newAnchor = AnchorEntity(world: frame.camera.transform * cameraOffset)
        arView.scene.addAnchor(newAnchor)
        anchor = newAnchor

        for root in roots.values where root.parent == nil {
            newAnchor.addChild(root)
        }
        applyLayout()
        status = "双宝已放在镜头前，可邀请参观者站到中间"
    }

    func applyLayout() {
        roots["bronze"]?.position = SIMD3<Float>(-layout.horizontalSpacing, 0, 0)
        roots["opera"]?.position = SIMD3<Float>(layout.horizontalSpacing, 0, 0)
    }

    func capturePhoto() {
        guard let arView else { return }
        arView.snapshot(saveToHDR: false) { [weak self] image in
            guard let image else { return }
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { authorization in
                guard authorization == .authorized || authorization == .limited else {
                    Task { @MainActor in self?.status = "请允许写入照片后再次拍摄" }
                    return
                }
                UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                Task { @MainActor in self?.status = "合影已保存到照片" }
            }
        }
    }

    private func loadModels() async {
        guard roots.isEmpty else { return }
        status = "正在载入双宝模型…"
        for item in ShowcaseItem.all {
            do {
                let root = Entity()
                root.name = "\(item.id)-root"
                root.addChild(try await ModelLoader.loadFixedScale(item))
                roots[item.id] = root
            } catch {
                status = "\(item.title)载入失败：\(error.localizedDescription)"
                return
            }
        }
    }
}

struct CompanionARView: UIViewRepresentable {
    @ObservedObject var controller: CompanionCameraController

    func makeUIView(context: Context) -> ARView {
        let view = ARView(frame: .zero)
        controller.prepare(in: view)
        return view
    }

    func updateUIView(_ uiView: ARView, context: Context) {}
}
#endif
