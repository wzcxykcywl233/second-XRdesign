import SwiftUI

struct LauncherView: View {
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top, spacing: 18) {
                Image(systemName: "gearshape.2.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(.orange, .cyan)

                VStack(alignment: .leading, spacing: 5) {
                    Text("废品乐园")
                        .font(.largeTitle.bold())
                    Text("复古铁皮机器人的快乐自留地")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
            }

            Text("一座由报废滑板、老旧铁皮和散落零件拼成的浮空小岛。破旧废件在暖黄夕阳里重新获得快乐。")
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 12) {
                Label("拖动场景旋转观看", systemImage: "rotate.3d")
                Label("点击机器人播放内嵌动画", systemImage: "hand.tap")
            }
            .font(.callout)
            .foregroundStyle(.secondary)

            Toggle("在场景中显示创意说明", isOn: $appState.showStoryCard)
                .toggleStyle(.switch)

            HStack {
                Button {
                    Task { await toggleImmersiveSpace() }
                } label: {
                    Label(
                        appState.isImmersiveOpen ? "退出乐园" : "进入乐园",
                        systemImage: appState.isImmersiveOpen ? "xmark.circle.fill" : "sparkles"
                    )
                    .frame(minWidth: 160)
                }
                .buttonStyle(.borderedProminent)
                .tint(appState.isImmersiveOpen ? .red : .orange)
                .disabled(appState.isOpening)

                Text(appState.status)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(34)
        .glassBackgroundEffect()
    }

    private func toggleImmersiveSpace() async {
        guard !appState.isOpening else { return }
        appState.isOpening = true
        defer { appState.isOpening = false }

        if appState.isImmersiveOpen {
            await dismissImmersiveSpace()
            appState.isImmersiveOpen = false
            appState.status = "已退出废品乐园"
        } else {
            appState.status = "正在组装废品小岛..."
            let result = await openImmersiveSpace(id: AppState.immersiveSpaceID)
            appState.isImmersiveOpen = result == .opened
            appState.status = result == .opened ? "废品乐园展示中" : "无法打开沉浸空间"
        }
    }
}
