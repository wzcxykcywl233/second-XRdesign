import RealityKit
import SwiftUI

struct ImmersiveView: View {
    @EnvironmentObject private var appState: AppState
    @State private var sceneRoot: Entity?
    @State private var robot: Entity?
    @State private var dragStartYaw: Float?

    var body: some View {
        RealityView { content, attachments in
            do {
                let scene = try await SceneBuilder.build()
                content.add(scene.root)
                sceneRoot = scene.root
                robot = scene.robot
                appState.status = scene.animationCount > 0
                    ? "模型已加载，正在播放 \(scene.animationCount) 段内嵌动画"
                    : "模型已加载，当前使用静态场景展示"

                if let story = attachments.entity(for: "story-card") {
                    placeStoryCard(story, above: scene.robot, in: scene.root)
                }
            } catch {
                appState.status = "模型加载失败：\(error.localizedDescription)"
                let fallback = SceneBuilder.makeFallbackScene()
                content.add(fallback)
                sceneRoot = fallback
            }
        } update: { _, attachments in
            guard let sceneRoot else { return }
            if appState.showStoryCard {
                if let story = attachments.entity(for: "story-card"), story.parent == nil {
                    if let robot {
                        placeStoryCard(story, above: robot, in: sceneRoot)
                    }
                }
            } else {
                attachments.entity(for: "story-card")?.removeFromParent()
            }
        } attachments: {
            Attachment(id: "story-card") {
                StoryCard()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 2)
                .targetedToAnyEntity()
                .onChanged { value in
                    guard let sceneRoot else { return }
                    if dragStartYaw == nil {
                        dragStartYaw = sceneRoot.orientation.angle
                    }
                    let yaw = (dragStartYaw ?? 0) - Float(value.gestureValue.translation.width) * 0.006
                    sceneRoot.orientation = simd_quatf(angle: yaw, axis: [0, 1, 0])
                }
                .onEnded { _ in
                    dragStartYaw = nil
                }
        )
        .gesture(
            TapGesture()
                .targetedToAnyEntity()
                .onEnded { _ in
                    guard let robot else { return }
                    SceneBuilder.playEmbeddedAnimations(in: robot)
                }
        )
        .onDisappear {
            appState.isImmersiveOpen = false
            appState.status = "已退出废品乐园"
        }
    }

    private func placeStoryCard(_ story: Entity, above robot: Entity, in sceneRoot: Entity) {
        let bounds = robot.visualBounds(relativeTo: sceneRoot)
        story.position = [
            bounds.center.x,
            bounds.center.y + bounds.extents.y * 0.5 + 0.18,
            bounds.center.z
        ]
        sceneRoot.addChild(story)
    }
}

private struct StoryCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("废旧零件浮空小岛")
                .font(.title2.bold())
            Text("报废滑板与老旧铁皮托起机器人的快乐自留地。齿轮、弹簧、电线和微光灯泡，让破旧废件重新有了生命。")
                .font(.body)
                .foregroundStyle(.secondary)
                .lineSpacing(4)
                .frame(width: 420, alignment: .leading)
        }
        .padding(26)
        .glassBackgroundEffect()
    }
}
