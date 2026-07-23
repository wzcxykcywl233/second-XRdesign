import ARKit
import RealityKit
import SwiftUI

struct CompanionARView: UIViewRepresentable {
    @ObservedObject var controller: CompanionController

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    func makeUIView(context: Context) -> ARView {
        let arView = ARView(frame: .zero)
        arView.session.delegate = context.coordinator
        controller.arView = arView
        runSession(on: arView)
        return arView
    }

    func updateUIView(_ arView: ARView, context: Context) {
        runSession(on: arView)
    }

    private func runSession(on arView: ARView) {
        guard controller.runningCameraMode != controller.cameraMode else { return }

        switch controller.cameraMode {
        case .world:
            guard ARWorldTrackingConfiguration.isSupported else {
                controller.trackingStatus = "当前设备不支持主摄 AR"
                controller.runningCameraMode = nil
                return
            }
            let config = ARWorldTrackingConfiguration()
            config.planeDetection = [.horizontal]
            if let images = ARReferenceImage.referenceImages(inGroupNamed: "Reference Images", bundle: nil) {
                config.detectionImages = images
                config.maximumNumberOfTrackedImages = 1
            }
            arView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
            controller.runningCameraMode = .world
            controller.trackingStatus = "主摄模式: 请对准共享参考图"

        case .selfie:
            guard ARFaceTrackingConfiguration.isSupported else {
                controller.trackingStatus = "当前设备不支持自拍 AR"
                controller.runningCameraMode = nil
                return
            }
            let config = ARFaceTrackingConfiguration()
            arView.session.run(config, options: [.resetTracking, .removeExistingAnchors])
            controller.runningCameraMode = .selfie
            controller.trackingStatus = "自拍模式: 萌宠使用本地贴贴位"
        }
    }

    final class Coordinator: NSObject, ARSessionDelegate {
        let controller: CompanionController

        init(controller: CompanionController) {
            self.controller = controller
        }

        func session(_ session: ARSession, didAdd anchors: [ARAnchor]) {
            handle(anchors)
        }

        func session(_ session: ARSession, didUpdate anchors: [ARAnchor]) {
            handle(anchors)
        }

        private func handle(_ anchors: [ARAnchor]) {
            for anchor in anchors {
                if let imageAnchor = anchor as? ARImageAnchor {
                    let name = imageAnchor.referenceImage.name ?? "Reference Image"
                    Task { @MainActor in
                        controller.updateCalibrationAnchor(name: name, transform: imageAnchor.transform)
                    }
                } else if anchor is ARFaceAnchor {
                    Task { @MainActor in
                        controller.updateCalibrationAnchor(name: "selfie", transform: anchor.transform)
                    }
                }
            }
        }
    }
}
