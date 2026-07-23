import SwiftUI

@main
struct ChuanYunShuangBaoApp: App {
    @StateObject private var peer = NearbyShowcasePeer()

    var body: some Scene {
#if os(visionOS)
        WindowGroup {
            VisionHomeView(peer: peer)
        }
        .windowStyle(.plain)

        ImmersiveSpace(id: "showcase") {
            ShowcaseImmersiveView(peer: peer)
        }
        .immersionStyle(selection: .constant(.mixed), in: .mixed)
#else
        WindowGroup {
            CompanionView(peer: peer)
        }
#endif
    }
}
