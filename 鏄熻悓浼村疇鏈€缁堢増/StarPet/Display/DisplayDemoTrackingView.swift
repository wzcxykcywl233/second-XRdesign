import ARKit
import QuartzCore
import RealityKit
import SwiftUI
import UIKit

struct DisplayDemoTrackingView: View {
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace

    @State private var session = ARKitSession()
    @State private var imageProvider: ImageTrackingProvider?
    @State private var planeProvider: PlaneDetectionProvider?
    @State private var worldTrackingProvider: WorldTrackingProvider?
    @State private var handTrackingProvider: HandTrackingProvider?
    @State private var worldLocks: [String: AnchorEntity] = [:]
    @State private var pendingAnchorLocks: [String: StableSpatialAnchorLock] = [:]
    @State private var trackedAnchorKeys: [UUID: String] = [:]
    @State private var started = false
    @State private var dragStartPositions: [ObjectIdentifier: SIMD3<Float>] = [:]
    @State private var displayedModelEntity: Entity?
    @State private var displayedContainerEntity: Entity?
    @State private var isLoadingDisplayModel = false
    @State private var calibrationAnchorKey: String?
    @State private var calibrationWorldTransform: simd_float4x4?
    @State private var initialModelXOZNormal: SIMD3<Float>?
    @State private var modelTransformFromCalibrationAnchor = matrix_identity_float4x4
    @State private var pendingSharedState: SharedPetState?
    @State private var placementCandidates: [DisplayPlacementKind: DisplayPlacementCandidate] = [:]
    @State private var selectedPlacementKind: DisplayPlacementKind = .nearest
    @State private var debugPlaneAnchors: [String: AnchorEntity] = [:]
    @State private var frontAnchorUpdateTask: Task<Void, Never>?
    @State private var orientationUpdateTask: Task<Void, Never>?
    @State private var positionMoveTask: Task<Void, Never>?
    @State private var spinTask: Task<Void, Never>?
    @State private var isSpinAnimating = false
    @State private var lastAuthoritativeStateBroadcastAt: TimeInterval = 0
    @State private var isFeedingModeEnabled = false
    @State private var activePinchTransforms: [String: simd_float4x4] = [:]
    @State private var catfoodContainerEntity: Entity?
    @State private var isLoadingCatfood = false
    @State private var feedingTimeoutTask: Task<Void, Never>?
    @State private var feedingPursuitTask: Task<Void, Never>?
    @State private var remoteFeedingStates: [String: SharedFeedingState] = [:]
    @State private var remoteFeedingOrder: [String] = []
    @State private var remoteCatfoodEntities: [String: Entity] = [:]
    @State private var loadingRemoteCatfoodParticipants: Set<String> = []
    @State private var lastFeedingBroadcastAt: TimeInterval = 0
    @State private var wasLocalPinching = false
    @State private var feedingHandKey: String?
    @State private var lastRecognizedPinchAt: TimeInterval?
    @State private var latestHandPositions: [String: SIMD3<Float>] = [:]
    @State private var handContactStartedAt: TimeInterval?
    @State private var lastFeedingActivityAt = CACurrentMediaTime()
    @State private var lastStarveSoundAt: TimeInterval = 0

    private let petAudio = DisplayPetAudioController()

    @EnvironmentObject var controller: DisplayDemoController

    private let modelDisplayScale: Float = 0.2
    private let modelPlaneHover: Float = 0.06

    private let introFacingAnchor: AnchorEntity = {
        let anchor = AnchorEntity(.head)
        anchor.name = "displayIntroFacingHeadAnchor"
        return anchor
    }()

    var body: some View {
        RealityView { content, attachments in
            content.add(controller.rootAnchor)
            if introFacingAnchor.parent == nil {
                content.add(introFacingAnchor)
            }
            attachIntroPanelIfNeeded(card: controller.activeIntroCard, attachments: attachments)
            attachCaptureHUDIfNeeded(attachments: attachments)
        } update: { _, attachments in
            attachIntroPanelIfNeeded(card: controller.activeIntroCard, attachments: attachments)
            attachCaptureHUDIfNeeded(attachments: attachments)
        } attachments: {
            Attachment(id: "introPanel") {
                DisplayIntroHUDCard(card: controller.activeIntroCard)
            }
            Attachment(id: "captureHUD") {
                DisplayCaptureHUD(
                    statusText: controller.captureGuidanceText,
                    availablePlacements: availablePlacementKinds,
                    selectedPlacement: selectedPlacementKind,
                    isFeedingModeEnabled: isFeedingModeEnabled,
                    onSelectPlacement: { kind in
                        moveDisplayModel(to: kind)
                    },
                    onToggleFeeding: {
                        toggleFeedingMode()
                    },
                    onExit: {
                        Task {
                            await dismissImmersiveSpace()
                        }
                    }
                )
            }
        }
        .task {
            guard !started else { return }
            started = true
            controller.isTrackingSpaceOpen = true
            controller.isOpeningTrackingSpace = false
            controller.controlCommandHandler = { kind in
                handleControlCommand(kind)
            }
            controller.sharedStateHandler = { state in
                applySharedPetState(state)
            }
            controller.feedingStateHandler = { state in
                receiveFeedingState(state)
            }
            controller.localInteractionAudioHandler = {
                petAudio.playRandomMeow()
            }
            startFrontAnchorUpdates()
            startOrientationUpdates()
            startFeedingPursuitUpdates()
            await startPipeline()
        }
        .gesture(
            TapGesture()
                .targetedToAnyEntity()
                .onEnded { value in
                    let entity = controller.sharedInteractionEntity(for: value.entity)
                    petAudio.playRandomMeow()
                    controller.triggerAnimationIfNeeded(for: entity, trigger: .onTap)
                    controller.triggerIntroIfNeeded(for: entity, trigger: .onTap)
                    controller.triggerInteractionIfNeeded(for: entity, trigger: .onTap)
                    controller.broadcastTap(on: entity)
                    controller.select(entity: entity)
                    controller.triggerAnimationIfNeeded(for: entity, trigger: .onSelect)
                    controller.triggerIntroIfNeeded(for: entity, trigger: .onSelect)
                    controller.triggerInteractionIfNeeded(for: entity, trigger: .onSelect)
                    controller.broadcastSelect(on: entity)
                }
        )
        .gesture(
            DragGesture(minimumDistance: 0)
                .targetedToAnyEntity()
                .onChanged { value in
                    guard controller.canDrag(value.entity),
                          let displayedContainerEntity,
                          let parent = displayedContainerEntity.parent else { return }
                    positionMoveTask?.cancel()
                    positionMoveTask = nil
                    selectedPlacementKind = .image
                    let id = ObjectIdentifier(displayedContainerEntity)
                    if dragStartPositions[id] == nil {
                        dragStartPositions[id] = displayedContainerEntity.position
                        petAudio.playRandomMeow()
                    }
                    guard let start = dragStartPositions[id] else { return }
                    let translation = value.convert(value.gestureValue.translation3D, from: .local, to: parent)
                    let next = start + SIMD3<Float>(translation.x, translation.y, translation.z)
                    displayedContainerEntity.position = next
                    updateModelTransformFromDisplayedContainer()
                    publishCurrentModelStateIfNeeded()
                }
                .onEnded { value in
                    guard controller.canDrag(value.entity),
                          let displayedContainerEntity else { return }
                    dragStartPositions.removeValue(forKey: ObjectIdentifier(displayedContainerEntity))
                    updateModelTransformFromDisplayedContainer()
                    publishCurrentModelState()
                }
        )
        .onDisappear {
            Task {
                await stopPipeline()
                started = false
            }
            controller.isOpeningTrackingSpace = false
            controller.isTrackingSpaceOpen = false
            controller.stopIntroCard()
            controller.captureGuidanceText = ""
            controller.controlCommandHandler = nil
            controller.sharedStateHandler = nil
            controller.feedingStateHandler = nil
            controller.localInteractionAudioHandler = nil
            petAudio.stopAll()
        }
        .onChange(of: controller.feedingToggleRequestID) {
            toggleFeedingMode()
        }
    }

    private func startPipeline() async {
        let refs = ReferenceImage.loadReferenceImages(inGroupNamed: "Reference Images")

        let requestedAuthorization: [ARKitSession.AuthorizationType] = HandTrackingProvider.isSupported ? [.worldSensing, .handTracking] : [.worldSensing]
        let auth = await session.requestAuthorization(for: requestedAuthorization)
        print("Authorization status: \(auth)")

        let planeDetection = PlaneDetectionProvider(alignments: [.horizontal])
        planeProvider = planeDetection
        let worldTracking = WorldTrackingProvider()
        worldTrackingProvider = worldTracking

        var providers: [any DataProvider] = [worldTracking, planeDetection]
        if HandTrackingProvider.isSupported {
            let handTracking = HandTrackingProvider()
            handTrackingProvider = handTracking
            providers.append(handTracking)
        }
        if !refs.isEmpty {
            let trackingProvider = ImageTrackingProvider(referenceImages: refs)
            imageProvider = trackingProvider
            providers.append(trackingProvider)
        } else {
            print("No Reference Images found; running plane detection only")
        }

        do {
            try await session.run(providers)
        } catch {
            print("session.run failed: \(error)")
            return
        }

        Task { await consumePlaneAnchorUpdates(planeDetection) }
        if let handTrackingProvider {
            Task { await consumeHandAnchorUpdates(handTrackingProvider) }
        }
        if let imageProvider {
            Task { await consumeImageAnchorUpdates(imageProvider) }
        }
    }

    private func stopPipeline() async {
        session.stop()
        await MainActor.run {
            controller.rootAnchor.children.forEach { $0.removeFromParent() }
            controller.playback.stopAll()
            controller.stopIntroCard()
            worldLocks.removeAll()
            pendingAnchorLocks.removeAll()
            trackedAnchorKeys.removeAll()
            displayedModelEntity = nil
            displayedContainerEntity = nil
            isLoadingDisplayModel = false
            calibrationAnchorKey = nil
            calibrationWorldTransform = nil
            initialModelXOZNormal = nil
            worldTrackingProvider = nil
            handTrackingProvider = nil
            modelTransformFromCalibrationAnchor = matrix_identity_float4x4
            pendingSharedState = nil
            placementCandidates.removeAll()
            selectedPlacementKind = .nearest
            debugPlaneAnchors.removeAll()
            frontAnchorUpdateTask?.cancel()
            frontAnchorUpdateTask = nil
            orientationUpdateTask?.cancel()
            orientationUpdateTask = nil
            positionMoveTask?.cancel()
            positionMoveTask = nil
            spinTask?.cancel()
            spinTask = nil
            isSpinAnimating = false
            lastAuthoritativeStateBroadcastAt = 0
            feedingTimeoutTask?.cancel()
            feedingTimeoutTask = nil
            feedingPursuitTask?.cancel()
            feedingPursuitTask = nil
            catfoodContainerEntity = nil
            isLoadingCatfood = false
            activePinchTransforms.removeAll()
            feedingHandKey = nil
            lastRecognizedPinchAt = nil
            latestHandPositions.removeAll()
            handContactStartedAt = nil
            lastFeedingActivityAt = CACurrentMediaTime()
            lastStarveSoundAt = 0
            remoteFeedingStates.removeAll()
            remoteFeedingOrder.removeAll()
            remoteCatfoodEntities.removeAll()
            loadingRemoteCatfoodParticipants.removeAll()
            isFeedingModeEnabled = false
            controller.isFeedingModeEnabled = false
        }
    }

    @MainActor
    private func consumeImageAnchorUpdates(_ trackingProvider: ImageTrackingProvider) async {
        for await update in trackingProvider.anchorUpdates {
            let anchor = update.anchor
            let anchorKey = anchor.referenceImage.name ?? anchor.id.uuidString

            switch update.event {
            case .added:
                trackedAnchorKeys[anchor.id] = anchorKey
                if let lockedTransform = stableTransformIfReady(for: anchorKey, transform: anchor.originFromAnchorTransform) {
                    handleImageCalibration(anchorKey: anchorKey, transform: lockedTransform)
                }

            case .updated:
                if trackedAnchorKeys[anchor.id] == nil {
                    trackedAnchorKeys[anchor.id] = anchorKey
                }
                if let lockedTransform = stableTransformIfReady(for: anchorKey, transform: anchor.originFromAnchorTransform) {
                    handleImageCalibration(anchorKey: anchorKey, transform: lockedTransform)
                }

            case .removed:
                trackedAnchorKeys.removeValue(forKey: anchor.id)
                pendingAnchorLocks.removeValue(forKey: anchorKey)
            }
        }
    }

    @MainActor
    private func consumePlaneAnchorUpdates(_ trackingProvider: PlaneDetectionProvider) async {
        for await update in trackingProvider.anchorUpdates {
            let anchor = update.anchor
            guard let surface = PlacementSurface(
                classification: anchor.classification,
                transform: anchor.originFromAnchorTransform
            ) else { continue }
            let anchorKey = "plane_\(anchor.id.uuidString)"

            switch update.event {
            case .added, .updated:
                trackedAnchorKeys[anchor.id] = anchorKey
                if let lockedTransform = stableTransformIfReady(for: anchorKey, transform: anchor.originFromAnchorTransform) {
                    recordPlacementCandidate(surface: surface, transform: lockedTransform)
                    showDebugPlane(anchorKey: anchorKey, transform: lockedTransform)
                }

            case .removed:
                trackedAnchorKeys.removeValue(forKey: anchor.id)
                pendingAnchorLocks.removeValue(forKey: anchorKey)
                debugPlaneAnchors[anchorKey]?.removeFromParent()
                debugPlaneAnchors.removeValue(forKey: anchorKey)
            }
        }
    }

    @MainActor
    private func stableTransformIfReady(for anchorKey: String, transform: simd_float4x4) -> simd_float4x4? {
        guard worldLocks[anchorKey] == nil else { return nil }

        var lock = pendingAnchorLocks[anchorKey, default: StableSpatialAnchorLock()]
        let stableTransform = lock.record(transform)
        pendingAnchorLocks[anchorKey] = lock

        if let stableTransform {
            pendingAnchorLocks.removeValue(forKey: anchorKey)
            return stableTransform
        }
        return nil
    }

    @MainActor
    private func recordPlacementCandidate(surface: PlacementSurface, transform: simd_float4x4) {
        let distance = simd_length(SIMD3<Float>(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z))
        let displayTransform = modelDisplayTransform(for: transform)
        let planeCandidate = DisplayPlacementCandidate(
            transform: displayTransform,
            distance: distance,
            displayName: surface.displayName
        )

        if shouldReplaceCandidate(.nearest, with: planeCandidate) {
            placementCandidates[.nearest] = planeCandidate
        }
        if surface == .floor, shouldReplaceCandidate(.floor, with: planeCandidate) {
            placementCandidates[.floor] = planeCandidate
        }
        if surface == .table, shouldReplaceCandidate(.table, with: planeCandidate) {
            placementCandidates[.table] = planeCandidate
        }

        // Plane anchors are candidates only. Image calibration is the only display entry point.
    }

    private func shouldReplaceCandidate(
        _ kind: DisplayPlacementKind,
        with candidate: DisplayPlacementCandidate
    ) -> Bool {
        guard let existing = placementCandidates[kind] else { return true }
        return candidate.distance < existing.distance - 0.08
    }

    @MainActor
    private func createDisplayModel(
        at candidate: DisplayPlacementCandidate,
        selectedPlacement: DisplayPlacementKind
    ) {
        guard calibrationWorldTransform == nil else {
            let relativeTransform = simd_inverse(calibrationWorldTransform!) * candidate.transform
            applyModelRelativeTransform(relativeTransform, selectedPlacement: selectedPlacement, animated: false, shouldBroadcast: true)
            return
        }
        createDisplayModel(atWorldTransform: candidate.transform, selectedPlacement: selectedPlacement)
    }

    @MainActor
    private func createDisplayModel(
        relativeToCalibration relativeTransform: simd_float4x4,
        selectedPlacement: DisplayPlacementKind
    ) {
        guard let calibrationWorldTransform else { return }
        let constrainedWorldTransform = visitorFacingWorldTransform(
            calibrationWorldTransform * relativeTransform
        )
        modelTransformFromCalibrationAnchor = simd_inverse(calibrationWorldTransform) * constrainedWorldTransform
        createDisplayModel(
            atWorldTransform: constrainedWorldTransform,
            selectedPlacement: selectedPlacement
        )
    }

    @MainActor
    private func createDisplayModel(
        atWorldTransform worldTransform: simd_float4x4,
        selectedPlacement: DisplayPlacementKind
    ) {
        guard displayedContainerEntity == nil, !isLoadingDisplayModel else { return }
        isLoadingDisplayModel = true

        let container = Entity()
        container.name = "displayPlacementContainer"
        container.transform = Transform(matrix: worldTransform)
        controller.rootAnchor.addChild(container)
        displayedContainerEntity = container
        selectedPlacementKind = selectedPlacement

        Task { @MainActor in
            let name = EXModelCatalog.defaultModelName
            guard !name.isEmpty, !name.contains("TODO") else {
                isLoadingDisplayModel = false
                return
            }
            let model = await safeLoadUSDZ(name)
            guard displayedModelEntity == nil else {
                model.removeFromParent()
                isLoadingDisplayModel = false
                return
            }
            model.name = name
            model.components.set(DisplayModelAssetStateComponent(assetName: name))
            model.generateCollisionShapes(recursive: true)
            configureInteractionHierarchy(model)
            model.scale = SIMD3<Float>(repeating: modelDisplayScale)
            model.position = SIMD3<Float>(0, modelPlaneHover, 0)

            container.addChild(model)
            displayedModelEntity = model
            controller.registerSharedEntity(model)
            controller.applyStoredAnimationIfAvailable(to: model)
            controller.triggerIntroIfNeeded(for: model, trigger: .onAppear)
            controller.triggerAnimationIfNeeded(for: model, trigger: .onAnchorDetected)
            controller.triggerIntroIfNeeded(for: model, trigger: .onAnchorDetected)
            controller.triggerInteractionIfNeeded(for: model, trigger: .onAnchorDetected)
            controller.diagnoseAndPlayEmbeddedAnimations(on: model)
            isLoadingDisplayModel = false
            publishCurrentModelState()
        }

        print("display model initialized at \(selectedPlacement.displayName)")
    }

    @MainActor
    private func moveDisplayModel(to kind: DisplayPlacementKind) {
        displayedModelEntity?.position = SIMD3<Float>(0, modelPlaneHover, 0)
        let candidate: DisplayPlacementCandidate
        if kind == .front {
            candidate = frontPlacementCandidate()
            placementCandidates[.front] = candidate
        } else if let storedCandidate = placementCandidates[kind] {
            candidate = storedCandidate
        } else {
            return
        }

        if let calibrationWorldTransform {
            let relativeTransform = simd_inverse(calibrationWorldTransform) * candidate.transform
            applyModelRelativeTransform(relativeTransform, selectedPlacement: kind, animated: true, shouldBroadcast: true)
        } else if displayedContainerEntity == nil {
            controller.captureGuidanceText = "请先让设备看到参考图片，再展示或移动模型"
        } else {
            applyWorldPosition(
                SIMD3<Float>(
                    candidate.transform.columns.3.x,
                    candidate.transform.columns.3.y,
                    candidate.transform.columns.3.z
                ),
                selectedPlacement: kind,
                animated: true
            )
        }
        print("display model moved to \(candidate.displayName)")
    }

    @MainActor
    private func handleImageCalibration(anchorKey: String, transform: simd_float4x4) {
        calibrationAnchorKey = anchorKey
        calibrationWorldTransform = transform
        if initialModelXOZNormal == nil {
            initialModelXOZNormal = normalizeOrFallback(
                SIMD3<Float>(transform.columns.1.x, transform.columns.1.y, transform.columns.1.z),
                fallback: SIMD3<Float>(0, 1, 0)
            )
        }
        controller.canPublishSharedAnchor = true

        if let pendingSharedState {
            applySharedPetState(pendingSharedState)
            return
        }

        if controller.isRemoteFollower {
            controller.captureGuidanceText = "校准完成，正在等待主机同步展示位置"
            return
        }

        if displayedContainerEntity == nil {
            createDisplayModel(
                relativeToCalibration: modelTransformFromCalibrationAnchor,
                selectedPlacement: .image
            )
        } else {
            applyModelRelativeTransform(
                modelTransformFromCalibrationAnchor,
                selectedPlacement: selectedPlacementKind,
                animated: false,
                shouldBroadcast: false
            )
            publishCurrentModelState()
        }
        print("image calibration ready: \(anchorKey)")
    }

    @MainActor
    private func applySharedPetState(_ state: SharedPetState) {
        guard calibrationAnchorKey == state.calibrationAnchorName,
              calibrationWorldTransform != nil else {
            pendingSharedState = state
            controller.captureGuidanceText = "已收到联机状态，请先观看同一张参考图片完成校准"
            return
        }
        pendingSharedState = nil
        applyAuthoritativeSharedTransform(
            state.transformFromCalibrationAnchor.matrix,
            modelLocalTransform: state.modelLocalTransform?.matrix
        )
    }

    @MainActor
    private func applyAuthoritativeSharedTransform(
        _ relativeTransform: simd_float4x4,
        modelLocalTransform: simd_float4x4?
    ) {
        guard let calibrationWorldTransform else { return }
        let worldTransform = calibrationWorldTransform * relativeTransform
        modelTransformFromCalibrationAnchor = relativeTransform

        if displayedContainerEntity == nil {
            createDisplayModel(atWorldTransform: worldTransform, selectedPlacement: selectedPlacementKind)
            return
        }

        positionMoveTask?.cancel()
        positionMoveTask = nil
        if let displayedContainerEntity {
            let current = displayedContainerEntity.transformMatrix(relativeTo: nil)
            let currentPosition = SIMD3<Float>(current.columns.3.x, current.columns.3.y, current.columns.3.z)
            let targetPosition = SIMD3<Float>(worldTransform.columns.3.x, worldTransform.columns.3.y, worldTransform.columns.3.z)
            displayedContainerEntity.setPosition(simd_mix(currentPosition, targetPosition, SIMD3<Float>(repeating: 0.55)), relativeTo: nil)
            displayedContainerEntity.setOrientation(
                simd_slerp(simd_quatf(current), simd_quatf(worldTransform), 0.55),
                relativeTo: nil
            )
        }
        if let modelLocalTransform, let displayedModelEntity {
            let current = displayedModelEntity.transform
            let target = Transform(matrix: modelLocalTransform)
            displayedModelEntity.transform = Transform(
                scale: simd_mix(current.scale, target.scale, SIMD3<Float>(repeating: 0.55)),
                rotation: simd_slerp(current.rotation, target.rotation, 0.55),
                translation: simd_mix(current.translation, target.translation, SIMD3<Float>(repeating: 0.55))
            )
        }
    }

    @MainActor
    private func handleControlCommand(_ kind: SharedPetCommand.Kind) {
        switch kind {
        case .moveForward:
            translateModelRelative(distance: 0.15)
        case .moveBackward:
            translateModelRelative(distance: -0.15)
        case .spin:
            spinDisplayedModel()
        case .moveToFloor:
            moveDisplayModel(to: .floor)
        case .moveToTable:
            moveDisplayModel(to: .table)
        case .moveToFront:
            moveDisplayModel(to: .front)
        case .tap, .select:
            break
        }
    }

    @MainActor
    private func translateModelRelative(distance: Float) {
        guard let calibrationWorldTransform,
              let displayedContainerEntity else {
            controller.captureGuidanceText = "请先识别参考图片完成校准"
            return
        }
        let currentWorldTransform = displayedContainerEntity.transformMatrix(relativeTo: nil)
        let forward = normalizeOrFallback(
            SIMD3<Float>(
                currentWorldTransform.columns.2.x,
                currentWorldTransform.columns.2.y,
                currentWorldTransform.columns.2.z
            ),
            fallback: SIMD3<Float>(0, 0, 1)
        )
        let currentWorldPosition = SIMD3<Float>(
            currentWorldTransform.columns.3.x,
            currentWorldTransform.columns.3.y,
            currentWorldTransform.columns.3.z
        )
        let movedWorldPosition = currentWorldPosition + forward * distance
        let movedRelativePosition = simd_inverse(calibrationWorldTransform) *
            SIMD4<Float>(movedWorldPosition.x, movedWorldPosition.y, movedWorldPosition.z, 1)
        var next = modelTransformFromCalibrationAnchor
        next.columns.3 = movedRelativePosition
        applyModelRelativeTransform(next, selectedPlacement: .image, animated: true, shouldBroadcast: true)
    }

    @MainActor
    private func spinDisplayedModel() {
        guard let displayedModelEntity else { return }
        spinTask?.cancel()
        isSpinAnimating = true

        let base = displayedModelEntity.transform
        let randomTurns = Int.random(in: 1...5)
        let randomDegrees = Float(randomTurns * 360)
        let targetAngle = randomDegrees * .pi / 180
        let duration = Double(max(0.8, randomDegrees / 360 * 1.2))

        spinTask = Task { @MainActor in
            await animateSpinPhase(
                entity: displayedModelEntity,
                base: base,
                fromAngle: 0,
                toAngle: targetAngle,
                duration: duration
            )
            guard !Task.isCancelled else { return }
            let normalizedDegrees = Float((randomTurns * 360) % 360)
            let normalizedAngle = normalizedDegrees * .pi / 180
            var normalizedTransform = base
            normalizedTransform.rotation =
                base.rotation * simd_quatf(angle: normalizedAngle, axis: SIMD3<Float>(0, 0, 1))
            displayedModelEntity.transform = normalizedTransform
            isSpinAnimating = false
            spinTask = nil
            publishCurrentModelState()
        }
    }

    @MainActor
    private func animateSpinPhase(
        entity: Entity,
        base: Transform,
        fromAngle: Float,
        toAngle: Float,
        duration: Double
    ) async {
        let start = ContinuousClock.now
        while !Task.isCancelled {
            let elapsed = ContinuousClock.now - start
            let seconds = Double(elapsed.components.seconds) +
                Double(elapsed.components.attoseconds) / 1_000_000_000_000_000_000
            let progress = min(1, Float(seconds / duration))
            let eased = progress * progress * (3 - 2 * progress)
            let angle = fromAngle + (toAngle - fromAngle) * eased
            var transform = base
            transform.rotation = base.rotation * simd_quatf(angle: angle, axis: SIMD3<Float>(0, 0, 1))
            entity.transform = transform
            publishCurrentModelStateIfNeeded()
            if progress >= 1 { break }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    @MainActor
    private func applyModelRelativeTransform(
        _ relativeTransform: simd_float4x4,
        selectedPlacement: DisplayPlacementKind,
        animated: Bool,
        shouldBroadcast: Bool
    ) {
        guard let calibrationWorldTransform else { return }
        let relativePosition = SIMD4<Float>(
            relativeTransform.columns.3.x,
            relativeTransform.columns.3.y,
            relativeTransform.columns.3.z,
            1
        )
        let worldPosition4 = calibrationWorldTransform * relativePosition
        let worldPosition = SIMD3<Float>(worldPosition4.x, worldPosition4.y, worldPosition4.z)
        modelTransformFromCalibrationAnchor.columns.3 = relativePosition
        if displayedContainerEntity == nil {
            var initialWorldTransform = visitorFacingWorldTransform(calibrationWorldTransform)
            initialWorldTransform.columns.3 = SIMD4<Float>(worldPosition.x, worldPosition.y, worldPosition.z, 1)
            createDisplayModel(atWorldTransform: initialWorldTransform, selectedPlacement: selectedPlacement)
        } else {
            applyWorldPosition(worldPosition, selectedPlacement: selectedPlacement, animated: animated)
        }
        if shouldBroadcast && !animated {
            updateModelTransformFromDisplayedContainer()
            publishCurrentModelState()
        }
    }

    @MainActor
    private func applyWorldPosition(
        _ worldPosition: SIMD3<Float>,
        selectedPlacement: DisplayPlacementKind,
        animated: Bool
    ) {
        guard let displayedContainerEntity else { return }
        selectedPlacementKind = selectedPlacement
        positionMoveTask?.cancel()

        guard animated else {
            displayedContainerEntity.setPosition(worldPosition, relativeTo: nil)
            positionMoveTask = nil
            return
        }

        let startPosition = displayedContainerEntity.position(relativeTo: nil)
        let distance = simd_distance(startPosition, worldPosition)
        guard distance > 0.002 else {
            displayedContainerEntity.setPosition(worldPosition, relativeTo: nil)
            positionMoveTask = nil
            return
        }

        let duration = Double(min(max(distance / 0.7, 0.45), 1.8))
        positionMoveTask = Task { @MainActor in
            let start = ContinuousClock.now
            while !Task.isCancelled {
                let elapsed = ContinuousClock.now - start
                let seconds = Double(elapsed.components.seconds) +
                    Double(elapsed.components.attoseconds) / 1_000_000_000_000_000_000
                let progress = min(1, Float(seconds / duration))
                let eased = progress * progress * (3 - 2 * progress)
                let position = startPosition + (worldPosition - startPosition) * eased
                displayedContainerEntity.setPosition(position, relativeTo: nil)
                publishCurrentModelStateIfNeeded()
                if progress >= 1 { break }
                try? await Task.sleep(for: .milliseconds(16))
            }
            guard !Task.isCancelled else { return }
            displayedContainerEntity.setPosition(worldPosition, relativeTo: nil)
            positionMoveTask = nil
            updateModelTransformFromDisplayedContainer()
            publishCurrentModelState()
        }
    }

    @MainActor
    private func publishCurrentModelState() {
        guard !controller.isRemoteFollower else { return }
        guard controller.isSharePlayActive || controller.canPublishSharedAnchor else { return }
        guard let displayedModelEntity,
              let calibrationAnchorKey else { return }
        lastAuthoritativeStateBroadcastAt = CACurrentMediaTime()
        controller.broadcastPetState(
            entityName: displayedModelEntity.name,
            calibrationAnchorName: calibrationAnchorKey,
            transformFromCalibrationAnchor: modelTransformFromCalibrationAnchor,
            modelLocalTransform: displayedModelEntity.transform.matrix
        )
    }

    private func publishCurrentModelStateIfNeeded(minimumInterval: TimeInterval = 0.05) {
        let now = CACurrentMediaTime()
        guard now - lastAuthoritativeStateBroadcastAt >= minimumInterval else { return }
        updateModelTransformFromDisplayedContainer()
        publishCurrentModelState()
    }

    @MainActor
    private func updateModelTransformFromDisplayedContainer() {
        guard let calibrationWorldTransform,
              let displayedContainerEntity else { return }
        modelTransformFromCalibrationAnchor =
            simd_inverse(calibrationWorldTransform) * displayedContainerEntity.transformMatrix(relativeTo: nil)
    }

    private var availablePlacementKinds: [DisplayPlacementKind] {
        DisplayPlacementKind.allCases.filter { kind in
            kind == .front || (kind != .image && placementCandidates[kind] != nil)
        }
    }

    private func modelDisplayTransform(for planeTransform: simd_float4x4) -> simd_float4x4 {
        let planeNormal = normalizeOrFallback(
            SIMD3<Float>(planeTransform.columns.1.x, planeTransform.columns.1.y, planeTransform.columns.1.z),
            fallback: SIMD3<Float>(0, 1, 0)
        )
        let fallbackPlaneX = normalizeOrFallback(
            SIMD3<Float>(planeTransform.columns.0.x, planeTransform.columns.0.y, planeTransform.columns.0.z),
            fallback: SIMD3<Float>(1, 0, 0)
        )
        let position = planeTransform.columns.3
        let planePosition = SIMD3<Float>(position.x, position.y, position.z)
        let headTransform = currentVisitorWorldTransform()
        let headPosition = SIMD3<Float>(
            headTransform.columns.3.x,
            headTransform.columns.3.y,
            headTransform.columns.3.z
        )
        let projectedViewerDirection = headPosition - planePosition -
            simd_dot(headPosition - planePosition, planeNormal) * planeNormal
        let displayY = normalizeOrFallback(
            projectedViewerDirection,
            fallback: normalizeOrFallback(simd_cross(planeNormal, fallbackPlaneX), fallback: SIMD3<Float>(0, 1, 0))
        )
        let displayX = normalizeOrFallback(simd_cross(displayY, planeNormal), fallback: fallbackPlaneX)

        return simd_float4x4(
            SIMD4<Float>(displayX.x, displayX.y, displayX.z, 0),
            SIMD4<Float>(displayY.x, displayY.y, displayY.z, 0),
            SIMD4<Float>(planeNormal.x, planeNormal.y, planeNormal.z, 0),
            position
        )
    }

    private func frontPlacementCandidate() -> DisplayPlacementCandidate {
        let headTransform = currentVisitorWorldTransform()
        let headPosition = SIMD3<Float>(
            headTransform.columns.3.x,
            headTransform.columns.3.y,
            headTransform.columns.3.z
        )
        let forward = normalizeOrFallback(
            -SIMD3<Float>(headTransform.columns.2.x, headTransform.columns.2.y, headTransform.columns.2.z),
            fallback: SIMD3<Float>(0, 0, -1)
        )
        let right = normalizeOrFallback(
            SIMD3<Float>(headTransform.columns.0.x, headTransform.columns.0.y, headTransform.columns.0.z),
            fallback: SIMD3<Float>(1, 0, 0)
        )
        let up = SIMD3<Float>(0, 1, 0)
        let position = headPosition + forward * 1.0
        let displayTransform = simd_float4x4(
            SIMD4<Float>(right.x, right.y, right.z, 0),
            SIMD4<Float>(up.x, up.y, up.z, 0),
            SIMD4<Float>(forward.x, forward.y, forward.z, 0),
            SIMD4<Float>(position.x, position.y, position.z, 1)
        )
        return DisplayPlacementCandidate(
            transform: displayTransform,
            distance: 0,
            displayName: DisplayPlacementKind.front.displayName
        )
    }

    @MainActor
    private func startFrontAnchorUpdates() {
        guard frontAnchorUpdateTask == nil else { return }
        updateFrontAnchorCandidate()
        frontAnchorUpdateTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(7))
                guard !Task.isCancelled else { break }
                updateFrontAnchorCandidate()
            }
        }
    }

    @MainActor
    private func startOrientationUpdates() {
        guard orientationUpdateTask == nil else { return }
        orientationUpdateTask = Task { @MainActor in
            while !Task.isCancelled {
                refreshVisitorFacingOrientation()
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    @MainActor
    private func refreshVisitorFacingOrientation() {
        guard !controller.isRemoteFollower else { return }
        guard !isSpinAnimating else { return }
        guard authoritativeFoodWorldTransform() == nil else { return }
        guard let displayedContainerEntity,
              initialModelXOZNormal != nil else { return }
        let currentWorldTransform = displayedContainerEntity.transformMatrix(relativeTo: nil)
        let visitorFacingTransform = visitorFacingWorldTransform(currentWorldTransform)
        let current = displayedContainerEntity.orientation(relativeTo: nil)
        let targetRotation = simd_quatf(visitorFacingTransform)
        let blendedRotation = simd_slerp(current, targetRotation, 0.18)
        displayedContainerEntity.setOrientation(
            positiveZAlignedRotation(blendedRotation, target: targetRotation),
            relativeTo: nil
        )
        updateModelTransformFromDisplayedContainer()

        if controller.isSharePlayHost || (controller.isLANHost && controller.isLANConnected) {
            publishCurrentModelStateIfNeeded()
        }
    }

    @MainActor
    private func updateFrontAnchorCandidate() {
        guard !controller.isRemoteFollower else { return }
        let candidate = frontPlacementCandidate()
        placementCandidates[.front] = candidate
        guard let calibrationWorldTransform else { return }
        if selectedPlacementKind == .front {
            let relativeTransform = simd_inverse(calibrationWorldTransform) * candidate.transform
            applyModelRelativeTransform(
                relativeTransform,
                selectedPlacement: .front,
                animated: true,
                shouldBroadcast: false
            )
        }
    }

    private func visitorFacingWorldTransform(_ worldTransform: simd_float4x4) -> simd_float4x4 {
        guard let initialModelXOZNormal else { return worldTransform }

        let position = SIMD3<Float>(
            worldTransform.columns.3.x,
            worldTransform.columns.3.y,
            worldTransform.columns.3.z
        )
        let headTransform = currentVisitorWorldTransform()
        let headPosition = SIMD3<Float>(
            headTransform.columns.3.x,
            headTransform.columns.3.y,
            headTransform.columns.3.z
        )
        let towardVisitor = headPosition - position
        let projectedZ = towardVisitor - simd_dot(towardVisitor, initialModelXOZNormal) * initialModelXOZNormal
        let fallbackZ = SIMD3<Float>(
            worldTransform.columns.2.x,
            worldTransform.columns.2.y,
            worldTransform.columns.2.z
        )
        let zAxis = normalizeOrFallback(projectedZ, fallback: normalizeOrFallback(fallbackZ, fallback: SIMD3<Float>(0, 0, 1)))
        let xAxis = normalizeOrFallback(
            simd_cross(initialModelXOZNormal, zAxis),
            fallback: SIMD3<Float>(1, 0, 0)
        )
        let correctedZ = normalizeOrFallback(
            simd_cross(xAxis, initialModelXOZNormal),
            fallback: SIMD3<Float>(0, 0, 1)
        )

        return simd_float4x4(
            SIMD4<Float>(xAxis.x, xAxis.y, xAxis.z, 0),
            SIMD4<Float>(initialModelXOZNormal.x, initialModelXOZNormal.y, initialModelXOZNormal.z, 0),
            SIMD4<Float>(correctedZ.x, correctedZ.y, correctedZ.z, 0),
            SIMD4<Float>(position.x, position.y, position.z, 1)
        )
    }

    private func currentVisitorWorldTransform() -> simd_float4x4 {
        if let deviceAnchor = worldTrackingProvider?.queryDeviceAnchor(atTimestamp: CACurrentMediaTime()),
           deviceAnchor.isTracked {
            return deviceAnchor.originFromAnchorTransform
        }
        return introFacingAnchor.transformMatrix(relativeTo: nil)
    }

    @MainActor
    private func showDebugPlane(anchorKey: String, transform: simd_float4x4) {
        if debugPlaneAnchors[anchorKey] != nil { return }
        let colors: [UIColor] = [.red, .green, .blue, .yellow, .cyan, .magenta]
        let color = colors[debugPlaneAnchors.count % colors.count].withAlphaComponent(0.45)
        let material = SimpleMaterial(color: color, roughness: 0.8, isMetallic: false)
        let plane = ModelEntity(
            mesh: .generatePlane(width: 0.45, depth: 0.45),
            materials: [material]
        )
        plane.name = "debugHorizontalPlane"
        plane.position = SIMD3<Float>(0, 0.004, 0)

        let anchor = AnchorEntity(world: transform)
        anchor.name = "debugPlaneAnchor_\(anchorKey)"
        anchor.addChild(plane)
        controller.rootAnchor.addChild(anchor)
        debugPlaneAnchors[anchorKey] = anchor
    }

    private func normalizeOrFallback(_ value: SIMD3<Float>, fallback: SIMD3<Float>) -> SIMD3<Float> {
        let length = simd_length(value)
        guard length > 0.0001 else { return fallback }
        return value / length
    }

    private func configureInteractionHierarchy(_ entity: Entity) {
        configureInputTargetsRecursively(entity)

        let bounds = entity.visualBounds(relativeTo: entity)
        let size = SIMD3<Float>(
            max(bounds.extents.x, 0.03),
            max(bounds.extents.y, 0.03),
            max(bounds.extents.z, 0.03)
        )
        let proxy = Entity()
        proxy.name = "interactionCollisionProxy"
        proxy.position = bounds.center
        proxy.components.set(CollisionComponent(shapes: [.generateBox(size: size)]))
        proxy.components.set(InputTargetComponent())
        entity.addChild(proxy)
    }

    private func configureInputTargetsRecursively(_ entity: Entity) {
        entity.components.set(InputTargetComponent())
        for child in entity.children {
            configureInputTargetsRecursively(child)
        }
    }

    @MainActor
    private func safeLoadUSDZ(_ name: String) async -> Entity {
        do {
            return try await Entity(named: name)
        } catch {
            print("failed to load \(name): \(error)")
            return ModelEntity(mesh: .generateBox(size: 0.1), materials: [SimpleMaterial()])
        }
    }

    private func attachIntroPanelIfNeeded(
        card: DisplayDemoController.ActiveIntroCard?,
        attachments: RealityViewAttachments
    ) {
        guard let panel = attachments.entity(for: "introPanel") else { return }
        guard let card,
              let sourceEntity = controller.activeIntroSourceEntity,
              let placementParent = sourceEntity.parent else {
            panel.removeFromParent()
            return
        }
        if panel.parent !== placementParent {
            placementParent.addChild(panel)
        }
        let panelPosition = SIMD3<Float>(
            card.anchorPosition.x + card.horizontalOffset,
            card.anchorPosition.y + card.verticalOffset,
            card.anchorPosition.z + card.distance
        )
        panel.position = panelPosition
        panel.setOrientation(
            introFacingAnchor.orientation(relativeTo: placementParent),
            relativeTo: placementParent
        )
    }

    private func attachCaptureHUDIfNeeded(attachments: RealityViewAttachments) {
        guard let hud = attachments.entity(for: "captureHUD") else { return }
        if hud.parent !== introFacingAnchor {
            introFacingAnchor.addChild(hud)
        }
        hud.position = SIMD3<Float>(0, -0.18, -0.68)
        hud.orientation = simd_quatf(angle: .pi, axis: SIMD3<Float>(0, 1, 0))
    }
}



private extension DisplayDemoTrackingView {
    @MainActor
    func consumeHandAnchorUpdates(_ provider: HandTrackingProvider) async {
        for await update in provider.anchorUpdates {
            updatePinchState(for: update.anchor)
        }
    }

    @MainActor
    func updatePinchState(for anchor: HandAnchor) {
        let key = anchor.chirality == .right ? "right" : "left"
        guard anchor.isTracked,
              let thumb = anchor.handSkeleton?.joint(.thumbTip), thumb.isTracked,
              let index = anchor.handSkeleton?.joint(.indexFingerTip), index.isTracked else {
            latestHandPositions.removeValue(forKey: key)
            return
        }

        let thumbWorld = (anchor.originFromAnchorTransform * thumb.anchorFromJointTransform).columns.3
        let indexWorld = (anchor.originFromAnchorTransform * index.anchorFromJointTransform).columns.3
        let thumbPosition = SIMD3<Float>(thumbWorld.x, thumbWorld.y, thumbWorld.z)
        let indexPosition = SIMD3<Float>(indexWorld.x, indexWorld.y, indexWorld.z)
        let distance = simd_distance(thumbPosition, indexPosition)
        let threshold: Float = feedingHandKey == key ? 0.035 : 0.025
        var transform = anchor.originFromAnchorTransform
        let midpoint = (thumbPosition + indexPosition) * 0.5
        latestHandPositions[key] = midpoint
        transform.columns.3 = SIMD4<Float>(midpoint.x, midpoint.y, midpoint.z, 1)

        guard isFeedingModeEnabled else { return }
        if distance <= threshold {
            lastFeedingActivityAt = CACurrentMediaTime()
            feedingHandKey = key
            lastRecognizedPinchAt = CACurrentMediaTime()
            activePinchTransforms.removeAll()
            activePinchTransforms[key] = transform
            scheduleFeedingTimeout()
        } else if feedingHandKey == key {
            activePinchTransforms[key] = transform
        }
        refreshLocalCatfoodPresentation()
    }

    @MainActor
    func toggleFeedingMode() {
        if isFeedingModeEnabled {
            exitFeedingMode(message: "喂食模式已退出")
        } else {
            isFeedingModeEnabled = true
            controller.isFeedingModeEnabled = true
            controller.captureGuidanceText = "喂食模式：捏住手指即可拿起猫条"
            Task { @MainActor in
                await ensureCatfoodLoaded()
            }
        }
    }

    @MainActor
    func ensureCatfoodLoaded() async {
        guard catfoodContainerEntity == nil, !isLoadingCatfood else { return }
        isLoadingCatfood = true
        defer { isLoadingCatfood = false }

        let container = Entity()
        container.name = "localCatfoodContainer"
        do {
            let model = try await Entity(named: "catfood.usdz")
            model.name = "catfood.usdz"
            model.scale = SIMD3<Float>(repeating: 0.15)
            container.addChild(model)
        } catch {
            let fallback = ModelEntity(
                mesh: .generateBox(size: SIMD3<Float>(0.18, 0.035, 0.025)),
                materials: [SimpleMaterial(color: .systemOrange, isMetallic: false)]
            )
            container.addChild(fallback)
            print("failed to load catfood.usdz: \(error)")
        }
        container.isEnabled = false
        controller.rootAnchor.addChild(container)
        catfoodContainerEntity = container
        refreshLocalCatfoodPresentation()
    }

    @MainActor
    func refreshLocalCatfoodPresentation() {
        guard isFeedingModeEnabled else { return }
        let transform = activePinchTransforms["right"] ?? activePinchTransforms["left"]
        guard let transform else {
            catfoodContainerEntity?.isEnabled = false
            return
        }

        wasLocalPinching = true
        if catfoodContainerEntity == nil, !isLoadingCatfood {
            Task { @MainActor in await ensureCatfoodLoaded() }
        }
        catfoodContainerEntity?.isEnabled = true
        catfoodContainerEntity?.transform = Transform(matrix: transform)
        broadcastLocalFeedingState(isPinching: true, worldTransform: transform)
    }

    @MainActor
    func scheduleFeedingTimeout() {
        guard isFeedingModeEnabled else { return }
        feedingTimeoutTask?.cancel()
        feedingTimeoutTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled,
                  let lastRecognizedPinchAt,
                  CACurrentMediaTime() - lastRecognizedPinchAt >= 4.9 else { return }
            exitFeedingMode(message: "连续 5 秒未识别到捏合，喂食模式已退出")
        }
    }

    @MainActor
    func exitFeedingMode(message: String) {
        isFeedingModeEnabled = false
        controller.isFeedingModeEnabled = false
        wasLocalPinching = false
        activePinchTransforms.removeAll()
        feedingHandKey = nil
        lastRecognizedPinchAt = nil
        catfoodContainerEntity?.isEnabled = false
        feedingTimeoutTask?.cancel()
        feedingTimeoutTask = nil
        controller.broadcastFeedingState(isPinching: false, transformFromCalibrationAnchor: nil)
        controller.captureGuidanceText = message
    }

    @MainActor
    func broadcastLocalFeedingState(isPinching: Bool, worldTransform: simd_float4x4?) {
        let now = CACurrentMediaTime()
        if isPinching, now - lastFeedingBroadcastAt < 0.05 { return }
        lastFeedingBroadcastAt = now
        let relative = worldTransform.flatMap { world in
            calibrationWorldTransform.map { simd_inverse($0) * world }
        }
        controller.broadcastFeedingState(isPinching: isPinching, transformFromCalibrationAnchor: relative)
    }

    @MainActor
    func receiveFeedingState(_ state: SharedFeedingState) {
        guard state.participantID != controller.localParticipantID else { return }
        if !remoteFeedingOrder.contains(state.participantID) {
            remoteFeedingOrder.append(state.participantID)
            remoteFeedingOrder.sort { controller.feedingPriority(for: $0) < controller.feedingPriority(for: $1) }
        }
        remoteFeedingStates[state.participantID] = state
        updateRemoteCatfoodPresentations()
    }

    @MainActor
    func ensureRemoteCatfoodEntity(for participantID: String) async {
        guard remoteCatfoodEntities[participantID] == nil,
              !loadingRemoteCatfoodParticipants.contains(participantID) else { return }
        loadingRemoteCatfoodParticipants.insert(participantID)
        defer { loadingRemoteCatfoodParticipants.remove(participantID) }

        await ensureCatfoodLoaded()
        guard let source = catfoodContainerEntity,
              remoteCatfoodEntities[participantID] == nil else { return }
        let remote = source.clone(recursive: true)
        remote.name = "remoteCatfood-\(participantID)"
        remote.transform = .identity
        remote.isEnabled = false
        controller.rootAnchor.addChild(remote)
        remoteCatfoodEntities[participantID] = remote
        updateRemoteCatfoodPresentations()
    }

    @MainActor
    func updateRemoteCatfoodPresentations() {
        guard let calibrationWorldTransform else {
            remoteCatfoodEntities.values.forEach { $0.isEnabled = false }
            return
        }
        let now = Date().timeIntervalSince1970
        for (participantID, state) in remoteFeedingStates {
            guard state.isPinching, now - state.sentAt < 5.5,
                  let relative = state.transformFromCalibrationAnchor?.matrix else {
                remoteCatfoodEntities[participantID]?.isEnabled = false
                continue
            }
            guard let remote = remoteCatfoodEntities[participantID] else {
                Task { @MainActor in await ensureRemoteCatfoodEntity(for: participantID) }
                continue
            }
            remote.isEnabled = true
            remote.transform = Transform(matrix: calibrationWorldTransform * relative)
        }
    }

    @MainActor
    func startFeedingPursuitUpdates() {
        guard feedingPursuitTask == nil else { return }
        feedingPursuitTask = Task { @MainActor in
            while !Task.isCancelled {
                updateRemoteCatfoodPresentations()
                updateFeedingPursuit()
                updatePetAudioStates()
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    @MainActor
    func authoritativeFoodWorldTransform() -> simd_float4x4? {
        if isFeedingModeEnabled,
           let local = activePinchTransforms["right"] ?? activePinchTransforms["left"] {
            return local
        }
        guard !controller.isRemoteFollower, let calibrationWorldTransform else { return nil }
        let now = Date().timeIntervalSince1970
        for participantID in remoteFeedingOrder {
            guard let state = remoteFeedingStates[participantID],
                  state.isPinching,
                  now - state.sentAt < 5.5,
                  let relative = state.transformFromCalibrationAnchor?.matrix else { continue }
            return calibrationWorldTransform * relative
        }
        return nil
    }

    @MainActor
    func updateFeedingPursuit() {
        guard !controller.isRemoteFollower,
              let targetTransform = authoritativeFoodWorldTransform(),
              let displayedContainerEntity else { return }

        spinTask?.cancel()
        spinTask = nil
        isSpinAnimating = false
        positionMoveTask?.cancel()
        positionMoveTask = nil

        let currentTransform = displayedContainerEntity.transformMatrix(relativeTo: nil)
        let currentPosition = SIMD3<Float>(
            currentTransform.columns.3.x,
            currentTransform.columns.3.y,
            currentTransform.columns.3.z
        )
        let targetPosition = SIMD3<Float>(
            targetTransform.columns.3.x,
            targetTransform.columns.3.y,
            targetTransform.columns.3.z
        )
        let delta = targetPosition - currentPosition
        let distance = simd_length(delta)
        guard distance > 0.001 else { return }

        let direction = delta / distance
        let stopDistance: Float = 0.07
        let travel = min(0.03, max(0, distance - stopDistance))
        let nextPosition = currentPosition + direction * travel
        let targetOrientation = simd_quatf(foodFacingWorldTransform(position: nextPosition, zAxis: direction))
        let currentOrientation = displayedContainerEntity.orientation(relativeTo: nil)
        displayedContainerEntity.setPosition(nextPosition, relativeTo: nil)
        let blendedOrientation = simd_slerp(currentOrientation, targetOrientation, 0.24)
        displayedContainerEntity.setOrientation(
            positiveZAlignedRotation(blendedOrientation, target: targetOrientation),
            relativeTo: nil
        )
        updateModelTransformFromDisplayedContainer()
        publishCurrentModelStateIfNeeded()
    }

    func positiveZAlignedRotation(_ candidate: simd_quatf, target: simd_quatf) -> simd_quatf {
        let positiveZ = candidate.act(SIMD3<Float>(0, 0, 1))
        let targetPositiveZ = target.act(SIMD3<Float>(0, 0, 1))
        return simd_dot(positiveZ, targetPositiveZ) >= 0 ? candidate : target
    }

    @MainActor
    func updatePetAudioStates() {
        let now = CACurrentMediaTime()
        let foodTransform = audibleFoodWorldTransform()

        if let foodTransform, let displayedContainerEntity {
            lastFeedingActivityAt = now
            let catPosition = displayedContainerEntity.position(relativeTo: nil)
            let foodPosition = SIMD3<Float>(
                foodTransform.columns.3.x,
                foodTransform.columns.3.y,
                foodTransform.columns.3.z
            )
            petAudio.setFeedingSound(simd_distance(catPosition, foodPosition) <= 0.08 ? .eating : .chasing)
        } else {
            petAudio.setFeedingSound(.none)
        }

        let isFeeding = foodTransform != nil || isFeedingModeEnabled
        let handIsTouchingCat = !isFeeding && latestHandPositions.values.contains(where: isHandTouchingCat)
        if handIsTouchingCat {
            if handContactStartedAt == nil { handContactStartedAt = now }
        } else {
            handContactStartedAt = nil
        }
        let isPurring = handIsTouchingCat && now - (handContactStartedAt ?? now) >= 0.6
        petAudio.setPurring(isPurring)
        if let displayedModelEntity {
            controller.setEmbeddedEarAnimations(on: displayedModelEntity, enabled: isPurring)
        }

        if !isFeeding, now - lastFeedingActivityAt >= 60, now - lastStarveSoundAt >= 60 {
            lastStarveSoundAt = now
            petAudio.playStarving()
        }
    }

    @MainActor
    func audibleFoodWorldTransform() -> simd_float4x4? {
        if let local = activePinchTransforms["right"] ?? activePinchTransforms["left"] { return local }
        guard let calibrationWorldTransform else { return nil }
        let now = Date().timeIntervalSince1970
        for participantID in remoteFeedingOrder {
            guard let state = remoteFeedingStates[participantID], state.isPinching,
                  now - state.sentAt < 5.5,
                  let relative = state.transformFromCalibrationAnchor?.matrix else { continue }
            return calibrationWorldTransform * relative
        }
        return nil
    }

    @MainActor
    func isHandTouchingCat(_ handPosition: SIMD3<Float>) -> Bool {
        guard let displayedModelEntity else { return false }
        let bounds = displayedModelEntity.visualBounds(relativeTo: nil)
        let halfExtents = bounds.extents * 0.5 + SIMD3<Float>(repeating: 0.08)
        let delta = simd_abs(handPosition - bounds.center)
        return delta.x <= halfExtents.x && delta.y <= halfExtents.y && delta.z <= halfExtents.z
    }

    func foodFacingWorldTransform(position: SIMD3<Float>, zAxis: SIMD3<Float>) -> simd_float4x4 {
        let preferredUp = normalizeOrFallback(initialModelXOZNormal ?? SIMD3<Float>(0, 1, 0), fallback: SIMD3<Float>(0, 1, 0))
        let fallbackX = SIMD3<Float>(1, 0, 0)
        let xAxis = normalizeOrFallback(simd_cross(preferredUp, zAxis), fallback: fallbackX)
        let yAxis = normalizeOrFallback(simd_cross(zAxis, xAxis), fallback: preferredUp)
        return simd_float4x4(
            SIMD4<Float>(xAxis.x, xAxis.y, xAxis.z, 0),
            SIMD4<Float>(yAxis.x, yAxis.y, yAxis.z, 0),
            SIMD4<Float>(zAxis.x, zAxis.y, zAxis.z, 0),
            SIMD4<Float>(position.x, position.y, position.z, 1)
        )
    }
}
