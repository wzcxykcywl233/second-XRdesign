import ARKit
import GroupActivities
import Photos
import RealityKit
import SwiftUI
import UIKit

@MainActor
final class CompanionController: ObservableObject {
    @Published var cameraMode: CompanionCameraMode = .world
    @Published var shareStatus = "未连接共享演示"
    @Published var trackingStatus = "等待参考图"
    @Published var photoStatus = ""

    weak var arView: ARView?
    var runningCameraMode: CompanionCameraMode?

    private var messenger: GroupSessionMessenger?
    private var sessionTasks: [Task<Void, Never>] = []
    private var isObservingSessions = false
    private var calibrationAnchors: [String: simd_float4x4] = [:]
    private var pendingStates: [String: SharedPetState] = [:]
    private var petEntities: [String: ModelEntity] = [:]
    private var petAnchors: [String: AnchorEntity] = [:]

    func observeSharePlaySessions() {
        guard !isObservingSessions else { return }
        isObservingSessions = true

        let task = Task { [weak self] in
            for await session in PetShareActivity.sessions() {
                self?.configure(session)
            }
        }
        sessionTasks.append(task)
    }

    func activateSharePlay() {
        shareStatus = "正在连接共享演示"
        Task {
            do {
                _ = try await PetShareActivity().activate()
            } catch {
                await MainActor.run {
                    shareStatus = "共享连接失败"
                }
                print("failed to activate SharePlay: \(error)")
            }
        }
    }

    func updateCalibrationAnchor(name: String, transform: simd_float4x4) {
        calibrationAnchors[name] = transform
        trackingStatus = "已识别参考图: \(name)"
        if name == "selfie" {
            for state in pendingStates.values {
                let neutralizer = simd_inverse(state.transformFromCalibrationAnchor.matrix)
                apply(state, calibrationOverride: selfiePetTransform(from: transform) * neutralizer)
            }
        } else if let state = pendingStates[name] {
            apply(state)
        }
    }

    func handleTap(on entityName: String) {
        guard let entity = petEntities[entityName] else { return }
        entity.move(
            to: Transform(scale: entity.scale * 1.08, rotation: entity.orientation, translation: entity.position + SIMD3<Float>(0, 0.03, 0)),
            relativeTo: entity.parent,
            duration: 0.18,
            timingFunction: .easeInOut
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            entity.move(
                to: Transform(scale: SIMD3<Float>(repeating: 1), rotation: entity.orientation, translation: entity.position - SIMD3<Float>(0, 0.03, 0)),
                relativeTo: entity.parent,
                duration: 0.18,
                timingFunction: .easeInOut
            )
        }
    }

    func capturePhoto() {
        guard let arView else {
            photoStatus = "模拟器不支持 AR 拍照"
            return
        }
        arView.snapshot(saveToHDR: false) { [weak self] image in
            guard let image else { return }
            PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                guard status == .authorized || status == .limited else {
                    Task { @MainActor in self?.photoStatus = "没有相册写入权限" }
                    return
                }
                UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                Task { @MainActor in self?.photoStatus = "已保存合影" }
            }
        }
    }

    private func configure(_ session: GroupSession<PetShareActivity>) {
        let messenger = GroupSessionMessenger(session: session)
        self.messenger = messenger
        shareStatus = "共享演示已连接"

        let stateTask = Task { [weak self, messenger] in
            for await (state, _) in messenger.messages(of: SharedPetState.self) {
                self?.receive(state)
            }
        }
        sessionTasks.append(stateTask)

        let commandTask = Task { [weak self, messenger] in
            for await (command, _) in messenger.messages(of: SharedPetCommand.self) {
                self?.receive(command)
            }
        }
        sessionTasks.append(commandTask)

        session.join()
    }

    private func receive(_ state: SharedPetState) {
        pendingStates[state.calibrationAnchorName] = state
        apply(state)
    }

    private func receive(_ command: SharedPetCommand) {
        if command.kind == .tap || command.kind == .select {
            handleTap(on: command.entityName)
        }
    }

    private func apply(_ state: SharedPetState, calibrationOverride: simd_float4x4? = nil) {
        guard let arView,
              let calibrationTransform = calibrationOverride ?? calibrationAnchors[state.calibrationAnchorName] else { return }

        let worldTransform = calibrationTransform * state.transformFromCalibrationAnchor.matrix
        let anchor = petAnchors[state.entityName] ?? AnchorEntity(world: worldTransform)
        anchor.transform = Transform(matrix: worldTransform)

        if anchor.parent == nil {
            arView.scene.addAnchor(anchor)
        }
        petAnchors[state.entityName] = anchor

        Task { @MainActor in
            let entity = await loadPetEntity(named: state.entityName)
            if entity.parent == nil {
                anchor.addChild(entity)
            }
            petEntities[state.entityName] = entity
        }
    }

    private func loadPetEntity(named name: String) async -> ModelEntity {
        if let entity = petEntities[name] {
            return entity
        }
        do {
            let loaded = try await ModelEntity(named: name)
            loaded.name = name
            loaded.generateCollisionShapes(recursive: true)
            return loaded
        } catch {
            let fallback = ModelEntity(mesh: .generateBox(size: 0.12), materials: [SimpleMaterial(color: .systemPink, isMetallic: false)])
            fallback.name = name
            fallback.generateCollisionShapes(recursive: true)
            return fallback
        }
    }

    private func selfiePetTransform(from faceTransform: simd_float4x4) -> simd_float4x4 {
        var offset = matrix_identity_float4x4
        offset.columns.3 = SIMD4<Float>(0.22, -0.08, 0.28, 1)
        return faceTransform * offset
    }
}
