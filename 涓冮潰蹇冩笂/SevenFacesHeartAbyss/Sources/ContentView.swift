import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var experience: ExperienceController
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace

    var body: some View {
        VStack(spacing: 22) {
            Text("七面·心渊")
                .font(.system(size: 42, weight: .semibold, design: .serif))
            Text("以虚拟准星瞄准任一面具并保持 3 秒，或直接空间点击。双击面具可展开哲思解读。")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 620)

            HStack(spacing: 14) {
                Button(experience.isImmersiveOpen ? "退出心渊" : "进入心渊") {
                    Task {
                        if experience.isImmersiveOpen {
                            await dismissImmersiveSpace()
                        } else {
                            await openImmersiveSpace(id: "HeartAbyssSpace")
                        }
                    }
                }
                .buttonStyle(.borderedProminent)

                Button("重置体验报告") {
                    experience.resetReport()
                }
                .buttonStyle(.bordered)
            }

            Button(experience.isHighDetailCoreLoading ? "正在加载高精度核心…" : "加载高精度 HeartAbyss 核心") {
                experience.loadHighDetailCore()
            }
            .buttonStyle(.bordered)
            .disabled(
                !experience.isImmersiveOpen
                    || experience.isHighDetailCoreLoading
                    || experience.isHighDetailCoreLoaded
            )

            Text("高精度核心几何数据约 160MB，部分设备可能因内存不足被系统终止；七面展示与交互无需加载它。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Text("局域网联机").font(.headline)
                Text(experience.lanStatusText)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("作为主机") {
                        experience.startLANHosting()
                    }
                    Button("加入主机") {
                        experience.joinLANHost()
                    }
                    Button("断开") {
                        experience.stopLAN()
                    }
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: 620, alignment: .leading)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("体验报告").font(.headline)
                Text(experience.reportSummary)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: 620, alignment: .leading)
        }
        .padding(36)
        .frame(minWidth: 720, minHeight: 460)
    }
}
