#if os(visionOS)
import SwiftUI

struct VisionHomeView: View {
    @ObservedObject var peer: NearbyShowcasePeer
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @State private var immersiveOpen = false
    @State private var isTransitioning = false
    @State private var immersiveStatus = "尚未进入空间展示"

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("川蜀双宝")
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                    Text("天府摸鱼队 · 川蜀文化融合空间展示")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Label(peer.status, systemImage: peer.isConnected ? "iphone.and.arrow.forward" : "antenna.radiowaves.left.and.right")
                    .font(.callout)
            }

            Text("川剧凤冠与三星堆青铜纹样化作两只年轻、亲切的熊猫 IP。进入空间后，可在双宝中间留出合影站位，并查看模型旁的文化说明。")
                .font(.title3)
                .frame(maxWidth: 720, alignment: .leading)

            HStack(spacing: 16) {
                Button(immersiveOpen ? "退出空间展示" : "进入空间展示") {
                    Task {
                        guard !isTransitioning else { return }
                        isTransitioning = true
                        if immersiveOpen {
                            await dismissImmersiveSpace()
                            immersiveOpen = false
                            immersiveStatus = "已退出空间展示"
                        } else {
                            immersiveStatus = "正在打开空间展示…"
                            switch await openImmersiveSpace(id: "showcase") {
                            case .opened:
                                immersiveOpen = true
                                immersiveStatus = "空间展示已打开，模型正在逐个载入"
                            case .userCancelled:
                                immersiveStatus = "已取消进入空间展示"
                            case .error:
                                immersiveStatus = "空间展示打开失败，请查看 Xcode 控制台"
                            @unknown default:
                                immersiveStatus = "空间展示返回未知状态"
                            }
                        }
                        isTransitioning = false
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(isTransitioning)

                Button("开启 iPhone 合影联机") {
                    peer.host()
                }
                .buttonStyle(.bordered)

                Button("断开联机") {
                    peer.stop()
                }
                .buttonStyle(.bordered)
            }

            Label(immersiveStatus, systemImage: immersiveOpen ? "visionpro.fill" : "visionpro")
                .font(.callout)
                .foregroundStyle(immersiveOpen ? .primary : .secondary)

            Text("合影提示：Vision Pro 出于隐私设计不向应用开放透视相机画面保存。可让参观者用手机拍摄，也可在 iPhone 端打开本项目并加入附近联机后拍摄 AR 合影。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(30)
        .frame(width: 900)
    }
}
#endif
