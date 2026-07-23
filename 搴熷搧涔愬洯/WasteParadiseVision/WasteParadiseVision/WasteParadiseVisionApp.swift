import SwiftUI

@main
struct WasteParadiseVisionApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            LauncherView()
                .environmentObject(appState)
        }
        .windowStyle(.plain)
        .defaultSize(width: 720, height: 560)

        ImmersiveSpace(id: AppState.immersiveSpaceID) {
            ImmersiveView()
                .environmentObject(appState)
        }
        .immersionStyle(selection: .constant(.mixed), in: .mixed)
    }
}
