#if os(iOS)
import SwiftUI

struct CompanionView: View {
    @ObservedObject var peer: NearbyShowcasePeer
    @StateObject private var camera = CompanionCameraController()

    var body: some View {
        ZStack(alignment: .bottom) {
            CompanionARView(controller: camera)
                .ignoresSafeArea()

            VStack(spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("川蜀双宝 AR 合影").font(.headline)
                        Text(peer.status).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(peer.isConnected ? "已连接" : "加入联机") {
                        peer.join()
                    }
                    .buttonStyle(.bordered)
                }

                Picker("布局", selection: $camera.layout) {
                    ForEach(ShowcaseLayout.allCases) { layout in
                        Text(layout.rawValue).tag(layout)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: camera.layout) { _, layout in
                    camera.applyLayout()
                }

                HStack(spacing: 14) {
                    Button("重新放置") {
                        camera.placeModelsInFront()
                    }
                    .buttonStyle(.bordered)

                    Button {
                        camera.capturePhoto()
                    } label: {
                        Label("拍摄合影", systemImage: "camera.fill")
                    }
                    .buttonStyle(.borderedProminent)
                }

                Text(camera.status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
            .padding()
        }
        .task {
            peer.onPacket = { packet in
                camera.layout = packet.layout
                camera.applyLayout()
            }
        }
    }
}
#endif
