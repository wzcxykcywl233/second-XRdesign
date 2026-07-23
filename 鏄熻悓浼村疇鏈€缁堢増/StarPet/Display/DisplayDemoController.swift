import Combine
import Foundation
import GroupActivities
import RealityKit
import SwiftUI

@MainActor
final class DisplayDemoController: ObservableObject {
    struct ActiveIntroCard: Equatable {
        var title: String
        var body: String
        var anchorPosition: SIMD3<Float>
        var horizontalOffset: Float
        var verticalOffset: Float
        var distance: Float
    }

    let rootAnchor = AnchorEntity(world: .zero)
    let playback = DisplayPlaybackController()

    weak var appModel: AppModel?
    @Published var selectedEntity: Entity?
    @Published var activeIntroCard: ActiveIntroCard?
    @Published var isOpeningTrackingSpace = false
    @Published var isTrackingSpaceOpen = false
    @Published var isSharePlayActive = false
    @Published var isSharePlayHost = false
    @Published var sharePlayStatusText = "未共享"
    @Published var isLANHost = false
    @Published var isLANConnected = false
    @Published var lanStatusText = "局域网未连接"
    @Published var captureGuidanceText = ""
    @Published var isFeedingModeEnabled = false
    @Published var feedingToggleRequestID = UUID()
    var activeIntroSourceEntity: Entity?
    var controlCommandHandler: ((SharedPetCommand.Kind) -> Void)?
    var sharedStateHandler: ((SharedPetState) -> Void)?
    var feedingStateHandler: ((SharedFeedingState) -> Void)?
    var localInteractionAudioHandler: (() -> Void)?

    private var introDismissTask: Task<Void, Never>?
    private var variantIndices: [String: Int] = [:]
    private var configuredEmbeddedAnimationRoots: Set<ObjectIdentifier> = []
    private var embeddedEarAnimationEnabled: [ObjectIdentifier: Bool] = [:]
    private var embeddedAnimationBaseTransforms: [ObjectIdentifier: Transform] = [:]
    private var sharedSession: GroupSession<PetShareActivity>?
    private var messenger: GroupSessionMessenger?
    private var sessionTasks: [Task<Void, Never>] = []
    private var sharedEntities: [String: Entity] = [:]
    private var isObservingSharePlaySessions = false
    let localParticipantID = UUID().uuidString
    private var feedingParticipantOrder: [String] = []
    private lazy var lanPeer = StarPetLANPeer(
        displayName: Self.localPeerDisplayName,
        onStatus: { [weak self] status, isHost, isConnected in
            self?.lanStatusText = status
            self?.isLANHost = isHost
            self?.isLANConnected = isConnected
            if isHost || isConnected {
                self?.canPublishSharedAnchor = true
            }
            if isConnected {
                self?.announceFeedingPresence()
            }
        },
        onData: { [weak self] data in
            self?.handleLANData(data)
        }
    )
    var canPublishSharedAnchor = false
    var isLANClient: Bool {
        isLANConnected && !isLANHost
    }

    var isRemoteFollower: Bool {
        isLANClient || (isSharePlayActive && !isSharePlayHost)
    }

    private static var localPeerDisplayName: String {
        let hostName = ProcessInfo.processInfo.hostName
        return hostName.isEmpty ? "StarPet Vision Pro" : hostName
    }

    func feedingPriority(for participantID: String) -> Int {
        feedingParticipantOrder.firstIndex(of: participantID) ?? Int.max
    }

    func select(entity: Entity?) {
        selectedEntity = entity
    }

    func startObservingSharePlaySessions() {
        guard !isObservingSharePlaySessions else { return }
        isObservingSharePlaySessions = true
        let task = Task { [weak self] in
            for await session in PetShareActivity.sessions() {
                self?.configureSharePlaySession(session)
            }
        }
        sessionTasks.append(task)
    }

    func activateSharePlay() {
        feedingParticipantOrder.removeAll()
        isSharePlayHost = true
        canPublishSharedAnchor = true
        sharePlayStatusText = "正在启动共享"
        Task {
            do {
                _ = try await PetShareActivity().activate()
            } catch {
                await MainActor.run {
                    isSharePlayHost = false
                    canPublishSharedAnchor = false
                    sharePlayStatusText = "共享启动失败"
                }
                print("failed to activate SharePlay: \(error)")
            }
        }
    }

    func startLANHosting() {
        feedingParticipantOrder.removeAll()
        canPublishSharedAnchor = true
        lanPeer.startHosting()
    }

    func joinLANHost() {
        lanPeer.joinHost()
    }

    func stopLAN() {
        lanPeer.stop()
        feedingParticipantOrder.removeAll()
        isLANHost = false
        isLANConnected = false
        lanStatusText = "局域网未连接"
        if !isSharePlayActive {
            canPublishSharedAnchor = false
        }
    }

    func registerSharedEntity(_ entity: Entity) {
        guard !entity.name.isEmpty else { return }
        sharedEntities[entity.name] = entity
    }

    func sharedInteractionEntity(for entity: Entity) -> Entity {
        var candidate: Entity? = entity
        while let current = candidate {
            if sharedEntities.values.contains(where: { $0 === current }) {
                return current
            }
            candidate = current.parent
        }
        return entity
    }

    func broadcastTap(on entity: Entity) {
        Task {
            await sendSharedCommand(.init(
                kind: .tap,
                entityName: entity.name,
                sentAt: Date().timeIntervalSince1970
            ))
        }
    }

    func broadcastSelect(on entity: Entity) {
        Task {
            await sendSharedCommand(.init(
                kind: .select,
                entityName: entity.name,
                sentAt: Date().timeIntervalSince1970
            ))
        }
    }

    func sendControlCommand(_ kind: SharedPetCommand.Kind) {
        localInteractionAudioHandler?()
        let command = SharedPetCommand(
            kind: kind,
            entityName: EXModelCatalog.defaultModelName,
            sentAt: Date().timeIntervalSince1970
        )
        if !isRemoteFollower {
            handleSharedCommand(command)
        }
        Task {
            await sendSharedCommand(command)
        }
    }

    func requestFeedingModeToggle() {
        guard isTrackingSpaceOpen else { return }
        feedingToggleRequestID = UUID()
    }

    func broadcastFeedingState(isPinching: Bool, transformFromCalibrationAnchor: simd_float4x4?) {
        let state = SharedFeedingState(
            participantID: localParticipantID,
            isPinching: isPinching,
            transformFromCalibrationAnchor: transformFromCalibrationAnchor.map(SharedMatrix4x4.init),
            sentAt: Date().timeIntervalSince1970
        )
        if !isRemoteFollower {
            feedingStateHandler?(state)
        }
        Task { await sendSharedFeedingState(state) }
    }

    func announceFeedingPresence() {
        broadcastFeedingState(isPinching: false, transformFromCalibrationAnchor: nil)
    }

    func broadcastPetState(
        entityName: String,
        calibrationAnchorName: String,
        transformFromCalibrationAnchor: simd_float4x4,
        modelLocalTransform: simd_float4x4
    ) {
        Task {
            await sendSharedPetState(.init(
                calibrationAnchorName: calibrationAnchorName,
                entityName: entityName,
                transformFromCalibrationAnchor: SharedMatrix4x4(transformFromCalibrationAnchor),
                modelLocalTransform: SharedMatrix4x4(modelLocalTransform),
                sentAt: Date().timeIntervalSince1970
            ))
        }
    }

    func applyStoredTransformIfAvailable(to entity: Entity) {
        guard let appModel, let t = appModel.transform(for: entity.name) else { return }
        entity.position = SIMD3<Float>(t.position.x, t.position.y, t.position.z)
        entity.scale = SIMD3<Float>(t.scale.x, t.scale.y, t.scale.z)
        entity.orientation = eulerDegreesToQuaternion(pitch: t.rotation.pitch, yaw: t.rotation.yaw, roll: t.rotation.roll)
    }

    func applyStoredAnimationIfAvailable(to entity: Entity) {
        guard let appModel, let config = appModel.animation(for: entity.name) else { return }
        if config.autoplay && config.trigger == .onAppear {
            playback.play(for: entity, config: config)
        }
    }

    func triggerAnimationIfNeeded(for entity: Entity, trigger: AppModel.AnimationTrigger) {
        guard let appModel,
              !entity.name.isEmpty,
              let config = appModel.animation(for: entity.name),
              config.autoplay,
              config.trigger == trigger else { return }
        performTriggerAction(for: entity, config: config)
    }

    func triggerIntroIfNeeded(for entity: Entity, trigger: AppModel.AnimationTrigger) {
        guard let appModel,
              !entity.name.isEmpty,
              let config = appModel.intro(for: entity.name),
              config.enabled,
              config.trigger == trigger,
              config.hasVisibleContent else { return }
        showIntroCard(config, sourceEntity: entity)
    }

    func triggerInteractionIfNeeded(for entity: Entity, trigger: AppModel.AnimationTrigger) {
        guard let appModel,
              !entity.name.isEmpty,
              let config = appModel.interaction(for: entity.name) else { return }

        if config.modelSwitchEnabled, config.modelSwitchTrigger == trigger {
            cycleModelVariant(for: entity, variants: config.modelVariants)
        }
        if config.embeddedAnimationEnabled, config.embeddedAnimationTrigger == trigger {
            diagnoseAndPlayEmbeddedAnimations(on: entity)
        }
    }

    func canDrag(_ entity: Entity) -> Bool {
        guard !isRemoteFollower else { return false }
        let interactionEntity = sharedInteractionEntity(for: entity)
        guard let appModel,
              !interactionEntity.name.isEmpty,
              let config = appModel.interaction(for: interactionEntity.name) else { return false }
        return config.draggable
    }

    func moveEntityToPosition(_ entity: Entity, position: SIMD3<Float>) {
        playback.stop(for: entity, restoreBase: true)
        entity.position = position
        entity.transform = entity.transform
        select(entity: entity)
    }

    func stopIntroCard() {
        introDismissTask?.cancel()
        introDismissTask = nil
        activeIntroCard = nil
        activeIntroSourceEntity = nil
    }

    private func configureSharePlaySession(_ session: GroupSession<PetShareActivity>) {
        sharedSession = session
        let messenger = GroupSessionMessenger(session: session)
        self.messenger = messenger
        isSharePlayActive = true
        sharePlayStatusText = "共享中"

        let messageTask = Task { [weak self, messenger] in
            for await (command, _) in messenger.messages(of: SharedPetCommand.self) {
                self?.handleSharedCommand(command)
            }
        }
        sessionTasks.append(messageTask)

        let stateTask = Task { [weak self, messenger] in
            for await (state, _) in messenger.messages(of: SharedPetState.self) {
                self?.handleSharedPetState(state)
            }
        }
        sessionTasks.append(stateTask)

        let feedingTask = Task { [weak self, messenger] in
            for await (state, _) in messenger.messages(of: SharedFeedingState.self) {
                self?.handleSharedFeedingState(state)
            }
        }
        sessionTasks.append(feedingTask)

        let sessionStateTask = Task { [weak self, session] in
            for await state in session.$state.values {
                if case .invalidated = state {
                    await MainActor.run {
                        self?.isSharePlayActive = false
                        self?.isSharePlayHost = false
                        self?.feedingParticipantOrder.removeAll()
                        self?.sharePlayStatusText = "共享已结束"
                        self?.canPublishSharedAnchor = false
                        self?.sharedSession = nil
                        self?.messenger = nil
                    }
                }
            }
        }
        sessionTasks.append(sessionStateTask)

        session.join()
        announceFeedingPresence()
    }

    private func sendSharedCommand(_ command: SharedPetCommand) async {
        if let messenger {
            do {
                try await messenger.send(command)
            } catch {
                print("failed to send shared pet command: \(error)")
            }
        }
        sendLANEnvelope(.command(command))
    }

    private func sendSharedFeedingState(_ state: SharedFeedingState) async {
        if let messenger {
            do {
                try await messenger.send(state)
            } catch {
                print("failed to send shared feeding state: \(error)")
            }
        }
        sendLANEnvelope(.feeding(state))
    }

    private func sendSharedPetState(_ state: SharedPetState) async {
        if let messenger {
            do {
                try await messenger.send(state)
            } catch {
                print("failed to send shared pet state: \(error)")
            }
        }
        sendLANEnvelope(.state(state))
    }

    private func sendLANEnvelope(_ envelope: LANPetEnvelope) {
        do {
            let data = try JSONEncoder().encode(envelope)
            lanPeer.send(data, reliably: envelope.kind == .command)
        } catch {
            print("failed to encode LAN envelope: \(error)")
        }
    }

    private func handleLANData(_ data: Data) {
        do {
            let envelope = try JSONDecoder().decode(LANPetEnvelope.self, from: data)
            switch envelope.kind {
            case .command:
                if let command = envelope.command {
                    if isLANHost {
                        handleSharedCommand(command)
                    }
                }
            case .state:
                if let state = envelope.state {
                    if isLANClient {
                        handleSharedPetState(state)
                    }
                }
            case .feeding:
                if let feeding = envelope.feeding {
                    handleSharedFeedingState(feeding)
                }
            }
        } catch {
            print("failed to decode LAN envelope: \(error)")
        }
    }

    private func handleSharedCommand(_ command: SharedPetCommand) {
        switch command.kind {
        case .moveForward, .moveBackward, .spin, .moveToFloor, .moveToTable, .moveToFront:
            guard !isRemoteFollower else { return }
            controlCommandHandler?(command.kind)
        case .tap:
            guard let entity = sharedEntities[command.entityName] else { return }
            triggerAnimationIfNeeded(for: entity, trigger: .onTap)
            triggerIntroIfNeeded(for: entity, trigger: .onTap)
            triggerInteractionIfNeeded(for: entity, trigger: .onTap)
        case .select:
            guard let entity = sharedEntities[command.entityName] else { return }
            select(entity: entity)
            triggerAnimationIfNeeded(for: entity, trigger: .onSelect)
            triggerIntroIfNeeded(for: entity, trigger: .onSelect)
            triggerInteractionIfNeeded(for: entity, trigger: .onSelect)
        }
    }

    private func handleSharedPetState(_ state: SharedPetState) {
        guard isRemoteFollower else { return }
        sharedStateHandler?(state)
    }

    private func handleSharedFeedingState(_ state: SharedFeedingState) {
        guard state.participantID != localParticipantID else { return }
        if !feedingParticipantOrder.contains(state.participantID) {
            feedingParticipantOrder.append(state.participantID)
        }
        feedingStateHandler?(state)
    }

    private func performTriggerAction(for entity: Entity, config: AppModel.AnimationConfig) {
        switch config.triggerAction {
        case .playOnce:
            if !playback.isPlaying(entity) { playback.play(for: entity, config: config) }
        case .restart:
            playback.play(for: entity, config: config)
        case .toggle:
            if playback.isPlaying(entity) {
                playback.stop(for: entity)
            } else {
                playback.play(for: entity, config: config)
            }
        case .stopOthers:
            playback.stopAll(except: entity)
            playback.play(for: entity, config: config)
        }
    }

    private func showIntroCard(_ config: AppModel.IntroConfig, sourceEntity: Entity) {
        introDismissTask?.cancel()
        activeIntroSourceEntity = sourceEntity
        activeIntroCard = .init(
            title: config.title.isEmpty ? "模型介绍" : config.title,
            body: config.body,
            anchorPosition: introAnchorPosition(for: sourceEntity),
            horizontalOffset: config.horizontalOffset,
            verticalOffset: config.verticalOffset,
            distance: max(0, config.distance)
        )

        introDismissTask = Task { [weak self] in
            let duration = config.displaySeconds > 0 ? max(0.5, config.displaySeconds) : 6
            try? await Task.sleep(for: .milliseconds(Int(duration * 1000)))
            await MainActor.run {
                self?.activeIntroCard = nil
                self?.activeIntroSourceEntity = nil
                self?.introDismissTask = nil
            }
        }
    }

    private func introAnchorPosition(for sourceEntity: Entity) -> SIMD3<Float> {
        let localBounds = sourceEntity.visualBounds(relativeTo: sourceEntity)
        let fallbackBounds = sourceEntity.parent.map { sourceEntity.visualBounds(relativeTo: $0) }

        guard let appModel,
              let transform = appModel.transform(for: sourceEntity.name) else {
            return fallbackBounds.map { bounds in
                SIMD3<Float>(
                    bounds.center.x,
                    bounds.center.y + bounds.extents.y * 0.5 + 0.08,
                    bounds.center.z
                )
            } ?? sourceEntity.position
        }

        let scale = SIMD3<Float>(transform.scale.x, transform.scale.y, transform.scale.z)
        let localTopCenter = SIMD3<Float>(
            localBounds.center.x * scale.x,
            localBounds.center.y * scale.y + abs(localBounds.extents.y * scale.y) * 0.5 + 0.08,
            localBounds.center.z * scale.z
        )

        return SIMD3<Float>(
            transform.position.x + localTopCenter.x,
            transform.position.y + localTopCenter.y,
            transform.position.z + localTopCenter.z
        )
    }

    private func cycleModelVariant(for entity: Entity, variants: [String]) {
        let cleaned = variants
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !cleaned.isEmpty else { return }

        let currentAsset = entity.components[DisplayModelAssetStateComponent.self]?.assetName ?? entity.name
        let currentIndex = cleaned.firstIndex(of: currentAsset) ?? variantIndices[entity.name, default: -1]
        let nextIndex = (currentIndex + 1 + cleaned.count) % cleaned.count
        variantIndices[entity.name] = nextIndex
        replaceEntityAsset(entity, assetName: cleaned[nextIndex])
    }

    private func replaceEntityAsset(_ entity: Entity, assetName: String) {
        let logicalName = entity.name
        let preservedTransform = playback.staticTransform(for: entity)
        let parent = entity.parent
        let wasSelected = selectedEntity === entity
        playback.stop(for: entity, restoreBase: true)

        Task { @MainActor in
            guard let model = try? await Entity(named: assetName) else { return }
            model.name = logicalName
            model.transform = preservedTransform
            model.generateCollisionShapes(recursive: true)
            for target in allEntities(from: model) {
                target.components.set(InputTargetComponent())
            }
            let bounds = model.visualBounds(relativeTo: model)
            let proxy = Entity()
            proxy.name = "interactionCollisionProxy"
            proxy.position = bounds.center
            proxy.components.set(CollisionComponent(shapes: [.generateBox(size: SIMD3<Float>(
                max(bounds.extents.x, 0.03),
                max(bounds.extents.y, 0.03),
                max(bounds.extents.z, 0.03)
            ))]))
            proxy.components.set(InputTargetComponent())
            model.addChild(proxy)
            model.components.set(DisplayModelAssetStateComponent(assetName: assetName))
            applyStoredAnimationIfAvailable(to: model)

            if let parent {
                parent.addChild(model)
                entity.removeFromParent()
            }

            if wasSelected {
                select(entity: model)
            }
        }
    }

    func diagnoseAndPlayEmbeddedAnimations(on entity: Entity) {
        let animatedEntities = allEntities(from: entity).filter { !$0.availableAnimations.isEmpty }
        let animationCount = animatedEntities.reduce(into: 0) { count, target in
            count += target.availableAnimations.count
        }

        if animationCount == 0 {
            captureGuidanceText = "未检测到 RealityKit 可播放的内置动画"
            print("embedded animation diagnostic: 0 available animations in \(entity.name)")
            return
        }

        let rootID = ObjectIdentifier(entity)
        guard configuredEmbeddedAnimationRoots.insert(rootID).inserted else { return }

        let groups = embeddedAnimationGroups(in: entity, animatedEntities: animatedEntities)
        for target in animatedEntities {
            embeddedAnimationBaseTransforms[ObjectIdentifier(target)] = target.transform
        }
        embeddedEarAnimationEnabled[rootID] = false
        playEmbeddedAnimations(on: groups.feet)

        captureGuidanceText = "检测到脚部动画 \(groups.feet.count) 组、耳部动画 \(groups.ears.count) 组"
        print(
            "embedded animation diagnostic: feet=\(groups.feet.map(\.name)), "
                + "ears=\(groups.ears.map(\.name)) in \(entity.name)"
        )
    }

    func setEmbeddedEarAnimations(on entity: Entity, enabled: Bool) {
        let rootID = ObjectIdentifier(entity)
        guard embeddedEarAnimationEnabled[rootID] != enabled else { return }
        embeddedEarAnimationEnabled[rootID] = enabled

        let animatedEntities = allEntities(from: entity).filter { !$0.availableAnimations.isEmpty }
        let ears = embeddedAnimationGroups(in: entity, animatedEntities: animatedEntities).ears
        for target in ears {
            target.stopAllAnimations(recursive: false)
            if enabled {
                playEmbeddedAnimations(on: [target])
            } else if let baseTransform = embeddedAnimationBaseTransforms[ObjectIdentifier(target)] {
                target.transform = baseTransform
            }
        }
    }

    private func playEmbeddedAnimations(on entities: [Entity]) {
        for target in entities {
            for animation in target.availableAnimations {
                target.playAnimation(animation.repeat(), transitionDuration: 0.1)
            }
        }
    }

    private func embeddedAnimationGroups(
        in root: Entity,
        animatedEntities: [Entity]
    ) -> (feet: [Entity], ears: [Entity]) {
        guard animatedEntities.count > 1 else { return (animatedEntities, []) }

        let sorted = animatedEntities.sorted {
            $0.position(relativeTo: root).y < $1.position(relativeTo: root).y
        }
        var splitIndex = max(1, sorted.count / 2)
        var largestGap: Float = -.infinity

        for index in 1..<sorted.count {
            let gap = sorted[index].position(relativeTo: root).y
                - sorted[index - 1].position(relativeTo: root).y
            if gap > largestGap {
                largestGap = gap
                splitIndex = index
            }
        }

        return (Array(sorted[..<splitIndex]), Array(sorted[splitIndex...]))
    }

    private func allEntities(from root: Entity) -> [Entity] {
        var result: [Entity] = [root]
        for child in root.children {
            result.append(contentsOf: allEntities(from: child))
        }
        return result
    }

    private func eulerDegreesToQuaternion(pitch: Float, yaw: Float, roll: Float) -> simd_quatf {
        let rad = { (d: Float) -> Float in d * .pi / 180 }
        let qx = simd_quatf(angle: rad(pitch), axis: SIMD3<Float>(1, 0, 0))
        let qy = simd_quatf(angle: rad(yaw), axis: SIMD3<Float>(0, 1, 0))
        let qz = simd_quatf(angle: rad(roll), axis: SIMD3<Float>(0, 0, 1))
        return qz * qy * qx
    }
}
