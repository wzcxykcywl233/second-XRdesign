#if os(visionOS)
import RealityKit
import SwiftUI

struct ShowcaseImmersiveView: View {
    @ObservedObject var peer: NearbyShowcasePeer
    @State private var layout: ShowcaseLayout = .portrait
    @State private var modelRoots: [String: Entity] = [:]
    @State private var loadMessage = "正在载入双宝模型…"
    @State private var loadingTask: Task<Void, Never>?
    @StateObject private var groundPlacement = GroundPlacementController()

    var body: some View {
        RealityView { content, attachments in
            let worldRoot = Entity()
            worldRoot.name = "世界追踪根节点"
            content.add(worldRoot)

            let stage = Entity()
            stage.name = "川蜀双宝展示台"
            worldRoot.addChild(stage)
            groundPlacement.start(root: worldRoot, stage: stage)

            if let controls = attachments.entity(for: "controls") {
                controls.position = SIMD3<Float>(0, 0.05, 0)
                controls.scale = SIMD3<Float>(repeating: 0.08)
                stage.addChild(controls)
            }

            addLoadingPlaceholders(to: stage)
            startLoadingModels(into: stage, attachments: attachments)
        } update: { _, _ in
            applyLayout()
        } attachments: {
            ForEach(ShowcaseItem.all) { item in
                Attachment(id: item.id) {
                    IntroductionCard(item: item)
                }
            }

            Attachment(id: "controls") {
                ShowcaseControls(
                    message: "\(groundPlacement.status)\n\(loadMessage)",
                    selection: layout,
                    onSelect: { option in selectLayout(option) }
                )
            }
        }
        .onAppear {
            peer.onPacket = { packet in
                selectLayout(packet.layout, shouldBroadcast: false)
            }
        }
        .onDisappear {
            loadingTask?.cancel()
            loadingTask = nil
            groundPlacement.stop()
            peer.onPacket = nil
        }
    }

    private func applyLayout() {
        let spacing = layout.horizontalSpacing
        modelRoots["bronze"]?.position = SIMD3<Float>(-spacing, 0, 0)
        modelRoots["opera"]?.position = SIMD3<Float>(spacing, 0, 0)
    }

    private func selectLayout(_ newLayout: ShowcaseLayout, shouldBroadcast: Bool = true) {
        guard layout != newLayout else { return }
        layout = newLayout
        applyLayout()
        if shouldBroadcast {
            peer.send(layout: newLayout)
        }
    }

    private func addLoadingPlaceholders(to stage: Entity) {
        for (index, item) in ShowcaseItem.all.enumerated() {
            let material = SimpleMaterial(color: index == 0 ? .brown : .red, isMetallic: false)
            let placeholder = ModelEntity(mesh: .generateBox(size: SIMD3<Float>(0.08, 0.16, 0.06)), materials: [material])
            placeholder.name = "\(item.id)-placeholder"
            placeholder.position = SIMD3<Float>(index == 0 ? -layout.horizontalSpacing : layout.horizontalSpacing, 0.08, 0)
            stage.addChild(placeholder)
        }
    }

    private func startLoadingModels(into stage: Entity, attachments: RealityViewAttachments) {
        guard loadingTask == nil else { return }
        loadingTask = Task { @MainActor in
            for (index, item) in ShowcaseItem.all.enumerated() {
                guard !Task.isCancelled else { return }
                loadMessage = "正在载入\(item.title)…模型较大，请稍候"
                do {
                    let root = Entity()
                    root.name = "\(item.id)-root"
                    let model = try await ModelLoader.loadFixedScale(item)
                    root.addChild(model)
                    stage.findEntity(named: "\(item.id)-placeholder")?.removeFromParent()
                    stage.addChild(root)
                    modelRoots[item.id] = root

                    if let card = attachments.entity(for: item.id) {
                        let hudMount = makeHUDMount(for: model, item: item, relativeTo: root)
                        root.addChild(hudMount)
                        card.position = .zero
                        card.scale = SIMD3<Float>(repeating: 1)
                        hudMount.addChild(card)
                        groundPlacement.orientHUDTowardVisitor(hudMount)
                    }
                    applyLayout()
                    if index == ShowcaseItem.all.count - 1 {
                        loadMessage = "双宝已就位，站到中间合影吧"
                    }
                } catch {
                    loadMessage = "\(item.title)载入失败：\(error.localizedDescription)"
                }
            }
        }
    }

    private func makeHUDMount(for model: Entity, item: ShowcaseItem, relativeTo root: Entity) -> Entity {
        let bounds = model.visualBounds(relativeTo: root)
        let mount = Entity()
        mount.name = "\(item.id)-HUDMount"
        mount.position = SIMD3<Float>(
            bounds.center.x,
            bounds.center.y + bounds.extents.y * 0.5 + 0.12,
            bounds.center.z
        )
        return mount
    }

}

private struct ShowcaseControls: View {
    let message: String
    let selection: ShowcaseLayout
    let onSelect: (ShowcaseLayout) -> Void

    var body: some View {
        VStack(spacing: 10) {
            ProgressView()
                .opacity(message.contains("载入") ? 1 : 0)
            Text(message)
                .font(.callout)
            HStack(spacing: 10) {
                ForEach(ShowcaseLayout.allCases) { option in
                    if option == selection {
                        Button(option.rawValue) {
                            onSelect(option)
                        }
                        .buttonStyle(.borderedProminent)
                    } else {
                        Button(option.rawValue) {
                            onSelect(option)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
        .padding(18)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct IntroductionCard: View {
    let item: ShowcaseItem

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(item.title)
                .font(.title2.bold())
            Text(item.subtitle)
                .font(.headline)
                .foregroundStyle(.secondary)
            Text(item.introduction)
                .font(.body)
                .frame(width: 310, alignment: .leading)
        }
        .padding(18)
        .glassBackgroundEffect(in: RoundedRectangle(cornerRadius: 20))
    }
}
#endif
