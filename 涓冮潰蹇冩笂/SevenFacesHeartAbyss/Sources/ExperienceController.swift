import ARKit
import Combine
import QuartzCore
import RealityKit
import SwiftUI
import UIKit

@MainActor
final class ExperienceController: ObservableObject {
    struct FaceTheme: Identifiable {
        let name: String
        let philosophy: String
        let interpretation: String
        let color: UIColor
        let textureName: String

        var id: String { name }
    }

    let root = Entity()
    let headAnchor = AnchorEntity(.head)
    let spatialHUDMount = Entity()

    @Published var isImmersiveOpen = false
    @Published var dwellProgress: CGFloat = 0
    @Published var hasAimTarget = false
    @Published var statusText = "将准星移向一张面具"
    @Published var detailText = ""
    @Published var anchorStatusText = "正在寻找参考图"
    @Published var modelStatusText = "正在准备 HeartAbyss 3D 模型"
    @Published private(set) var isHighDetailCoreLoading = false
    @Published private(set) var isHighDetailCoreLoaded = false
    @Published var reportSummary = "尚未触发任何情感主题。"
    @Published var lanStatusText = "局域网未连接"
    @Published var isLANHost = false
    @Published var isLANConnected = false
    @Published var atmosphere: Double = 0.58 {
        didSet {
            updateAtmosphere()
            guard !isApplyingRemoteState else { return }
            if isLANClient {
                sendCommand(.init(
                    kind: .setAtmosphere,
                    faceName: nil,
                    expanded: nil,
                    atmosphere: atmosphere,
                    sentAt: Date().timeIntervalSince1970
                ), reliably: false)
            } else if isLANHost {
                publishState()
            }
        }
    }

    private let session = ARKitSession()
    private let worldTracking = WorldTrackingProvider()
    private var trackingTask: Task<Void, Never>?
    private var imageTrackingTask: Task<Void, Never>?
    private var spatialHUDOrientationTask: Task<Void, Never>?
    private var imageProvider: ImageTrackingProvider?
    private var imageAnchorLocks: [String: StableImageAnchorLock] = [:]
    private var hasLockedReferenceImage = false
    private var calibrationWorldTransform: simd_float4x4?
    private var pendingLANState: AbyssLANState?
    private var isApplyingRemoteState = false
    @Published private(set) var activeFaceName: String?
    @Published private(set) var activeFaceExpanded = false
    private var lastAppliedLANStateAt: TimeInterval = 0
    private var faceEntities: [Entity] = []
    private(set) var faceHUDMounts: [String: Entity] = [:]
    private var faceThemes: [String: FaceTheme] = [:]
    private var visits: [String: Int] = [:]
    private var currentAimName: String?
    private var aimStartedAt: TimeInterval?
    private var lastTriggeredAim: String?
    private var sun: ModelEntity?
    private var moon: ModelEntity?
    private let core = Entity()
    private var highDetailCoreTask: Task<Void, Never>?
    private var sceneBuilt = false
    private let sceneHeightAboveImage: Float = 0.18
    private var hasLockedSpatialHUDOrientation = false
    private lazy var lanPeer = HeartAbyssLANPeer(
        displayName: ProcessInfo.processInfo.hostName.isEmpty ? "Heart Abyss Vision Pro" : ProcessInfo.processInfo.hostName,
        onStatus: { [weak self] status, isHost, isConnected in
            guard let self else { return }
            self.lanStatusText = status
            self.isLANHost = isHost
            self.isLANConnected = isConnected
            if isHost, isConnected {
                self.publishState()
            }
        },
        onData: { [weak self] data in
            self?.handleLANData(data)
        }
    )

    private var isLANClient: Bool {
        isLANConnected && !isLANHost
    }

    private let themes: [FaceTheme] = [
        .init(name: "傲慢", philosophy: "苏格拉底 · 认识你自己", interpretation: "傲慢把自我塑成高墙，也遮住墙外真实的风景。真正的强大并非永远正确，而是敢于看见自己的边界，在谦逊中保留继续成长的力量。", color: .systemPurple, textureName: "FacePride"),
        .init(name: "嫉妒", philosophy: "庄子 · 齐物", interpretation: "嫉妒让我们借他人的光衡量自己的阴影，却忘了每一种生命都有独特时序。当比较停止，目光才会回到自身，并发现未曾被珍惜的丰盛。", color: .systemGreen, textureName: "FaceEnvy"),
        .init(name: "愤怒", philosophy: "斯多葛 · 控制二分", interpretation: "愤怒是受伤的力量发出的回声。辨认可控与不可控，并非压抑火焰，而是为它选择方向，让冲动成为守护边界与推动改变的清醒行动。", color: .systemRed, textureName: "FaceWrath"),
        .init(name: "懒惰", philosophy: "萨特 · 自由即责任", interpretation: "懒惰有时不是缺少能力，而是害怕选择之后必须承担结果。不行动同样塑造人生；从一个微小动作开始，便是在重新承认自己的自由。", color: .systemBlue, textureName: "FaceSloth"),
        .init(name: "贪婪", philosophy: "老子 · 知足", interpretation: "贪婪不断承诺下一次拥有会带来圆满，却让当下永远显得不足。知足并非停止追求，而是分辨需要与欲望，让拥有重新服务于生命。", color: .systemYellow, textureName: "FaceGreed"),
        .init(name: "暴食", philosophy: "亚里士多德 · 中道", interpretation: "暴食试图用更多感官刺激填补无法命名的空缺。节制不是拒绝快乐，而是在欲望与满足之间留出觉察，使每一次享受都不再反过来吞噬自己。", color: .systemOrange, textureName: "FaceGluttony"),
        .init(name: "色欲", philosophy: "柏拉图 · 爱欲阶梯", interpretation: "色欲从对表象的迷恋开始，也可能成为理解美的入口。当占有的冲动转为尊重与凝视，爱便能越过外形，抵达另一个完整而自由的灵魂。", color: .systemPink, textureName: "FaceLust")
    ]

    var faceThemesForHUD: [FaceTheme] {
        themes
    }

    func faceHUDMount(for name: String) -> Entity? {
        faceHUDMounts[name]
    }

    func start() async {
        isImmersiveOpen = true
        if !sceneBuilt {
            await buildScene()
            sceneBuilt = true
        }
        let references = ReferenceImage.loadReferenceImages(inGroupNamed: "Reference Images")
        var providers: [any DataProvider] = [worldTracking]
        if !references.isEmpty {
            let imageProvider = ImageTrackingProvider(referenceImages: references)
            self.imageProvider = imageProvider
            providers.append(imageProvider)
        } else {
            anchorStatusText = "未找到参考图资源，使用面前预览"
        }
        do {
            try await session.run(providers)
            startAimTracking()
            scheduleSpatialHUDOrientationLock()
            if let imageProvider {
                startImageTracking(imageProvider)
            }
        } catch {
            statusText = "世界追踪启动失败"
            detailText = error.localizedDescription
        }
    }

    func stop() {
        highDetailCoreTask?.cancel()
        highDetailCoreTask = nil
        isHighDetailCoreLoading = false
        trackingTask?.cancel()
        trackingTask = nil
        imageTrackingTask?.cancel()
        imageTrackingTask = nil
        spatialHUDOrientationTask?.cancel()
        spatialHUDOrientationTask = nil
        session.stop()
        isImmersiveOpen = false
        currentAimName = nil
        dwellProgress = 0
    }

    func loadHighDetailCore() {
        guard sceneBuilt, !isHighDetailCoreLoading, !isHighDetailCoreLoaded else { return }
        isHighDetailCoreLoading = true
        modelStatusText = "正在加载高精度 HeartAbyss，设备可能短暂卡顿"
        highDetailCoreTask = Task { [weak self] in
            await self?.loadHighDetailCoreEntity()
        }
    }

    func activate(entity: Entity, expanded: Bool) {
        guard let face = faceRoot(from: entity),
              let theme = faceThemes[face.name] else { return }
        activate(theme: theme, entity: face, expanded: expanded)
    }

    func resetReport() {
        if isLANClient {
            visits.removeAll()
            reportSummary = "尚未触发任何情感主题。"
            sendCommand(.init(
                kind: .resetReport,
                faceName: nil,
                expanded: nil,
                atmosphere: nil,
                sentAt: Date().timeIntervalSince1970
            ))
            return
        }
        visits.removeAll()
        reportSummary = "尚未触发任何情感主题。"
        if isLANHost {
            publishState()
        }
    }

    func startLANHosting() {
        lanPeer.startHosting()
    }

    func joinLANHost() {
        lanPeer.joinHost()
    }

    func stopLAN() {
        lanPeer.stop()
        isLANHost = false
        isLANConnected = false
        lanStatusText = "局域网未连接"
    }

    private func buildScene() async {
        root.name = "HeartAbyssRoot"
        root.position = [0, 0, -2.0]
        spatialHUDMount.name = "SpatialHUDMount"
        spatialHUDMount.position = [0, 0.38, 0.82]
        root.addChild(spatialHUDMount)

        core.name = "心渊核心"
        let fallback = ModelEntity(
            mesh: .generateCylinder(height: 0.035, radius: 0.72),
            materials: [UnlitMaterial(color: .init(white: 0.08, alpha: 0.82))]
        )
        fallback.name = "轻量心渊核心"
        core.addChild(fallback)
        modelStatusText = "轻量核心已加载，高精度模型可手动加载"
        root.addChild(core)

        addCelestialLayer()
        await addFaceLayer()
    }

    private func loadHighDetailCoreEntity() async {
        defer {
            isHighDetailCoreLoading = false
            highDetailCoreTask = nil
        }

        do {
            let supplied = try await Entity(named: "HeartAbyss.usdz", in: Bundle.main)
            let bounds = supplied.visualBounds(relativeTo: supplied)
            let largest = max(bounds.extents.x, bounds.extents.y, bounds.extents.z)
            let scale = largest > 0 ? 1.25 / largest : 0.01
            supplied.scale = .init(repeating: scale)
            supplied.position.y = -bounds.center.y * scale + 0.25
            for child in core.children {
                child.removeFromParent()
            }
            core.addChild(supplied)
            isHighDetailCoreLoaded = true
            modelStatusText = "HeartAbyss 高精度模型已加载"
        } catch {
            modelStatusText = "高精度模型加载失败，继续使用轻量核心"
            print("failed to load bundled HeartAbyss.usdz: \(error)")
        }
    }

    private func addCelestialLayer() {
        let sunEntity = ModelEntity(
            mesh: .generateSphere(radius: 0.34),
            materials: [SimpleMaterial(color: .systemOrange, isMetallic: true)]
        )
        sunEntity.position = [-0.34, 1.9, 0]
        sunEntity.name = "太阳"
        root.addChild(sunEntity)
        sun = sunEntity

        let moonEntity = ModelEntity(
            mesh: .generateSphere(radius: 0.23),
            materials: [SimpleMaterial(color: .systemIndigo, isMetallic: true)]
        )
        moonEntity.position = [0.38, 1.78, 0.02]
        moonEntity.name = "月亮"
        root.addChild(moonEntity)
        moon = moonEntity
        updateAtmosphere()
    }

    private func addFaceLayer() async {
        for (index, theme) in themes.enumerated() {
            let normalized = Float(index) / Float(themes.count - 1)
            let x = (normalized - 0.5) * 1.72
            let curve = 1 - pow(abs(normalized - 0.5) * 2, 2)
            let z = 0.64 - curve * 0.24
            let face = ModelEntity(
                mesh: .generateBox(size: [0.23, 0.33, 0.026], cornerRadius: 0.045),
                materials: [UnlitMaterial(color: theme.color)]
            )
            face.name = theme.name
            face.position = [x, 0.86 + curve * 0.05, z]
            let directionToViewer = SIMD3<Float>(-x, 0, 2 - z)
            let yaw = atan2(directionToViewer.x, directionToViewer.z)
            face.orientation = simd_quatf(angle: yaw, axis: [0, 1, 0])
            await addFaceTexture(to: face, theme: theme)
            let hudMount = Entity()
            hudMount.name = "\(theme.name)HUDMount"
            hudMount.position = [0, -0.22, 0.04]
            face.addChild(hudMount)
            face.generateCollisionShapes(recursive: true)
            face.components.set(InputTargetComponent())
            root.addChild(face)
            faceEntities.append(face)
            faceHUDMounts[theme.name] = hudMount
            faceThemes[theme.name] = theme
        }
    }

    private func addFaceTexture(to face: Entity, theme: FaceTheme) async {
        guard let texture = try? await TextureResource(named: theme.textureName, in: Bundle.main) else {
            print("failed to load face texture: \(theme.textureName)")
            return
        }

        var material = UnlitMaterial()
        material.color = .init(tint: .white, texture: .init(texture))
        let texturePanel = ModelEntity(
            mesh: .generateBox(size: [0.22, 0.32, 0.003], cornerRadius: 0.04),
            materials: [material]
        )
        texturePanel.name = "\(theme.name)贴图"
        texturePanel.position = [0, 0, 0.0145]
        face.addChild(texturePanel)
    }

    private func startAimTracking() {
        trackingTask?.cancel()
        trackingTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.updateAim()
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }

    private func updateAim() {
        guard let device = worldTracking.queryDeviceAnchor(atTimestamp: CACurrentMediaTime()) else {
            return
        }
        let transform = device.originFromAnchorTransform
        let origin = SIMD3<Float>(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)
        let forward = simd_normalize(-SIMD3<Float>(transform.columns.2.x, transform.columns.2.y, transform.columns.2.z))

        let candidate = faceEntities
            .compactMap { face -> (Entity, Float)? in
                let offset = face.position(relativeTo: nil) - origin
                let distance = simd_length(offset)
                guard distance > 0.25, distance < 5 else { return nil }
                let alignment = simd_dot(forward, simd_normalize(offset))
                return alignment > 0.982 ? (face, alignment) : nil
            }
            .max { $0.1 < $1.1 }?.0

        guard let candidate else {
            currentAimName = nil
            aimStartedAt = nil
            lastTriggeredAim = nil
            hasAimTarget = false
            dwellProgress = 0
            restoreActivePhilosophyOrPrompt()
            return
        }

        hasAimTarget = true
        if lastTriggeredAim != candidate.name {
            statusText = "正在聆听：\(candidate.name)"
        }
        if currentAimName != candidate.name {
            currentAimName = candidate.name
            aimStartedAt = CACurrentMediaTime()
            lastTriggeredAim = nil
        }
        let elapsed = CACurrentMediaTime() - (aimStartedAt ?? CACurrentMediaTime())
        dwellProgress = min(CGFloat(elapsed / 3.0), 1)
        if elapsed >= 3, lastTriggeredAim != candidate.name,
           let theme = faceThemes[candidate.name] {
            lastTriggeredAim = candidate.name
            activate(theme: theme, entity: candidate, expanded: false)
        }
    }

    private func startImageTracking(_ provider: ImageTrackingProvider) {
        imageTrackingTask?.cancel()
        imageTrackingTask = Task { [weak self] in
            for await update in provider.anchorUpdates {
                guard let self else { return }
                let anchor = update.anchor
                let key = anchor.referenceImage.name ?? anchor.id.uuidString
                switch update.event {
                case .added, .updated:
                    guard !hasLockedReferenceImage else { continue }
                    var lock = imageAnchorLocks[key, default: StableImageAnchorLock()]
                    if let stableTransform = lock.record(anchor.originFromAnchorTransform) {
                        lockScene(to: stableTransform)
                    }
                    imageAnchorLocks[key] = lock
                case .removed:
                    imageAnchorLocks.removeValue(forKey: key)
                }
            }
        }
    }

    private func lockScene(to imageTransform: simd_float4x4) {
        guard !hasLockedReferenceImage else { return }
        hasLockedReferenceImage = true
        calibrationWorldTransform = imageTransform
        root.setTransformMatrix(imageTransform * transformAboveReferenceImage(), relativeTo: nil)
        hasLockedSpatialHUDOrientation = false
        scheduleSpatialHUDOrientationLock()
        anchorStatusText = "参考图已识别，心渊已稳定锚定"
        if isLANClient, let pendingLANState {
            applyLANState(pendingLANState)
            self.pendingLANState = nil
        } else if isLANHost {
            publishState()
        }
    }

    private func activate(theme: FaceTheme, entity: Entity, expanded: Bool) {
        if isLANClient {
            sendCommand(.init(
                kind: .activateFace,
                faceName: theme.name,
                expanded: expanded,
                atmosphere: nil,
                sentAt: Date().timeIntervalSince1970
            ))
            statusText = "已向主机发送：\(theme.name)"
            return
        }
        trigger(theme: theme, entity: entity, expanded: expanded)
        if isLANHost {
            publishState()
        }
    }

    private func trigger(theme: FaceTheme, entity: Entity, expanded: Bool, countVisit: Bool = true) {
        activeFaceName = theme.name
        activeFaceExpanded = expanded
        if countVisit {
            visits[theme.name, default: 0] += 1
        }
        statusText = "\(theme.name) · \(theme.philosophy)"
        detailText = theme.interpretation
        updateReport()

        let baseScale = entity.scale
        entity.scale = baseScale * 1.18
        Task {
            try? await Task.sleep(for: .milliseconds(420))
            entity.scale = baseScale
        }
    }

    private func sendCommand(_ command: AbyssLANCommand, reliably: Bool = true) {
        sendEnvelope(.command(command), reliably: reliably)
    }

    private func publishState() {
        guard isLANHost,
              isLANConnected,
              let calibrationWorldTransform else { return }
        let relativeTransform = calibrationWorldTransform.inverse * root.transformMatrix(relativeTo: nil)
        let state = AbyssLANState(
            transformFromCalibrationAnchor: SharedMatrix4x4(relativeTransform),
            atmosphere: atmosphere,
            activeFaceName: activeFaceName,
            expanded: activeFaceExpanded,
            sentAt: Date().timeIntervalSince1970
        )
        sendEnvelope(.state(state), reliably: false)
    }

    private func sendEnvelope(_ envelope: AbyssLANEnvelope, reliably: Bool) {
        do {
            lanPeer.send(try JSONEncoder().encode(envelope), reliably: reliably)
        } catch {
            print("failed to encode LAN envelope: \(error)")
        }
    }

    private func handleLANData(_ data: Data) {
        do {
            let envelope = try JSONDecoder().decode(AbyssLANEnvelope.self, from: data)
            switch envelope.kind {
            case .command:
                if isLANHost, let command = envelope.command {
                    handleLANCommand(command)
                }
            case .state:
                if isLANClient, let state = envelope.state {
                    applyLANState(state)
                }
            }
        } catch {
            print("failed to decode LAN envelope: \(error)")
        }
    }

    private func handleLANCommand(_ command: AbyssLANCommand) {
        switch command.kind {
        case .activateFace:
            guard let name = command.faceName,
                  let theme = faceThemes[name],
                  let entity = faceEntities.first(where: { $0.name == name }) else { return }
            trigger(theme: theme, entity: entity, expanded: command.expanded ?? false)
        case .setAtmosphere:
            if let atmosphere = command.atmosphere {
                self.atmosphere = atmosphere
            }
        case .resetReport:
            visits.removeAll()
            reportSummary = "尚未触发任何情感主题。"
        }
        publishState()
    }

    private func applyLANState(_ state: AbyssLANState) {
        guard let calibrationWorldTransform else {
            pendingLANState = state
            anchorStatusText = "已收到主机状态，等待本机识别参考图"
            return
        }
        guard state.sentAt > lastAppliedLANStateAt else { return }
        lastAppliedLANStateAt = state.sentAt

        isApplyingRemoteState = true
        root.setTransformMatrix(
            calibrationWorldTransform * state.transformFromCalibrationAnchor.matrix,
            relativeTo: nil
        )
        atmosphere = state.atmosphere
        isApplyingRemoteState = false

        let shouldRefreshFace = state.activeFaceName != activeFaceName || state.expanded != activeFaceExpanded
        guard shouldRefreshFace,
              let name = state.activeFaceName,
              let theme = faceThemes[name],
              let entity = faceEntities.first(where: { $0.name == name }) else { return }
        trigger(theme: theme, entity: entity, expanded: state.expanded, countVisit: false)
    }

    private func restoreActivePhilosophyOrPrompt() {
        guard let activeFaceName,
              let theme = faceThemes[activeFaceName] else {
            statusText = "将准星移向一张面具"
            return
        }
        statusText = "\(theme.name) · \(theme.philosophy)"
    }

    private func transformAboveReferenceImage() -> simd_float4x4 {
        var transform = matrix_identity_float4x4
        transform.columns.3.y = sceneHeightAboveImage
        return transform
    }

    private func orientSpatialHUDToInitialViewer() {
        guard !hasLockedSpatialHUDOrientation,
              let device = worldTracking.queryDeviceAnchor(atTimestamp: CACurrentMediaTime()) else { return }
        let transform = device.originFromAnchorTransform
        let viewerPosition = SIMD3<Float>(
            transform.columns.3.x,
            transform.columns.3.y,
            transform.columns.3.z
        )
        let panelPosition = spatialHUDMount.position(relativeTo: nil)
        spatialHUDMount.look(
            at: viewerPosition,
            from: panelPosition,
            relativeTo: nil,
            forward: .positiveZ
        )
        for mount in faceHUDMounts.values {
            mount.look(
                at: viewerPosition,
                from: mount.position(relativeTo: nil),
                relativeTo: nil,
                forward: .positiveZ
            )
        }
        hasLockedSpatialHUDOrientation = true
    }

    private func scheduleSpatialHUDOrientationLock() {
        spatialHUDOrientationTask?.cancel()
        spatialHUDOrientationTask = Task { [weak self] in
            for _ in 0..<30 {
                guard let self, !Task.isCancelled else { return }
                self.orientSpatialHUDToInitialViewer()
                if self.hasLockedSpatialHUDOrientation {
                    self.spatialHUDOrientationTask = nil
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
            self?.spatialHUDOrientationTask = nil
        }
    }

    private func updateReport() {
        guard let leading = visits.max(by: { $0.value < $1.value }) else {
            reportSummary = "尚未触发任何情感主题。"
            return
        }
        let total = visits.values.reduce(0, +)
        reportSummary = "已完成 \(total) 次共鸣；当前最常停留的主题是「\(leading.key)」。"
    }

    private func updateAtmosphere() {
        let value = Float(atmosphere)
        sun?.scale = .init(repeating: 0.65 + value * 0.7)
        moon?.scale = .init(repeating: 1.35 - value * 0.7)
        sun?.position.y = 1.68 + value * 0.38
        moon?.position.y = 2.02 - value * 0.38
    }

    private func faceRoot(from entity: Entity) -> Entity? {
        var candidate: Entity? = entity
        while let current = candidate {
            if faceThemes[current.name] != nil {
                return current
            }
            candidate = current.parent
        }
        return nil
    }
}

private struct StableImageAnchorLock {
    private var lastTransform: simd_float4x4?
    private var stableSamples = 0

    mutating func record(_ transform: simd_float4x4) -> simd_float4x4? {
        defer { lastTransform = transform }
        guard let lastTransform else {
            stableSamples = 1
            return nil
        }

        let positionDelta = simd_distance(position(transform), position(lastTransform))
        let rotationDot = min(
            1,
            abs(simd_dot(simd_quatf(transform).vector, simd_quatf(lastTransform).vector))
        )
        let rotationDelta = 2 * acos(rotationDot)
        stableSamples = positionDelta <= 0.02 && rotationDelta <= 8 * .pi / 180
            ? stableSamples + 1
            : 1
        return stableSamples >= 6 ? transform : nil
    }

    private func position(_ matrix: simd_float4x4) -> SIMD3<Float> {
        SIMD3(matrix.columns.3.x, matrix.columns.3.y, matrix.columns.3.z)
    }
}
