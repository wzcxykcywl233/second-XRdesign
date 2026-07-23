import SwiftUI

struct DisplayDemoLauncherView: View {
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @EnvironmentObject var controller: DisplayDemoController

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
            Text("星萌伴宠")
                .font(.title2)
            if controller.isTrackingSpaceOpen {
                Button(role: .destructive) {
                    Task {
                        await dismissImmersiveSpace()
                        controller.isTrackingSpaceOpen = false
                        controller.isOpeningTrackingSpace = false
                    }
                } label: {
                    Label("退出展示", systemImage: "xmark.circle.fill")
                }
                .buttonStyle(.borderedProminent)
            } else {
                Button(controller.isOpeningTrackingSpace ? "正在打开..." : "打开展示") {
                    Task {
                        guard !controller.isOpeningTrackingSpace else { return }
                        controller.isOpeningTrackingSpace = true
                        let result = await openImmersiveSpace(id: "DisplayTrackingSpace")
                        controller.isTrackingSpaceOpen = result == .opened
                        controller.isOpeningTrackingSpace = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(controller.isOpeningTrackingSpace)
            }

            Button(controller.isSharePlayActive ? "共享演示已连接" : "开启共享演示") {
                controller.activateSharePlay()
            }
            .buttonStyle(.bordered)
            .disabled(controller.isSharePlayActive)

            Text(controller.sharePlayStatusText)
                .font(.footnote)
                .foregroundColor(.secondary)

            Divider()

            HStack(spacing: 10) {
                Button("创建局域网主机") {
                    controller.startLANHosting()
                }
                .buttonStyle(.borderedProminent)
                .disabled(controller.isLANHost)

                Button("加入局域网主机") {
                    controller.joinLANHost()
                }
                .buttonStyle(.bordered)
                .disabled(controller.isLANConnected && !controller.isLANHost)
            }

            Button("断开局域网") {
                controller.stopLAN()
            }
            .buttonStyle(.bordered)
            .disabled(!controller.isLANHost && !controller.isLANConnected)

            Text(controller.lanStatusText)
                .font(.footnote)
                .foregroundColor(.secondary)

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("展示控制")
                    .font(.headline)

                HStack(spacing: 10) {
                    Button("前进") {
                        controller.sendControlCommand(.moveForward)
                    }
                    .buttonStyle(.bordered)

                    Button("后退") {
                        controller.sendControlCommand(.moveBackward)
                    }
                    .buttonStyle(.bordered)

                    Button("转圈") {
                        controller.sendControlCommand(.spin)
                    }
                    .buttonStyle(.bordered)
                }

                HStack(spacing: 10) {
                    Button("去地上") {
                        controller.sendControlCommand(.moveToFloor)
                    }
                    .buttonStyle(.bordered)

                    Button("去桌上") {
                        controller.sendControlCommand(.moveToTable)
                    }
                    .buttonStyle(.bordered)

                    Button("来我面前") {
                        controller.sendControlCommand(.moveToFront)
                    }
                    .buttonStyle(.borderedProminent)
                }

                Button {
                    controller.requestFeedingModeToggle()
                } label: {
                    Label(
                        controller.isFeedingModeEnabled ? "退出喂食" : "喂食",
                        systemImage: controller.isFeedingModeEnabled ? "fork.knife.circle.fill" : "fork.knife.circle"
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(controller.isFeedingModeEnabled ? .green : .accentColor)
                .disabled(!controller.isTrackingSpaceOpen)
                .frame(minWidth: 190)
            }
            }
            .padding(24)
        }
        .frame(minWidth: 520, minHeight: 680)
    }

}
