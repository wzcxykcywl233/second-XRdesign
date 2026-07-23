import SwiftUI

@main
struct StarPetApp: App {
    @State private var appModel = AppModel()
    @StateObject private var controller = DisplayDemoController()

    var body: some SwiftUI.Scene {
        WindowGroup {
            DisplayDemoLauncherView()
                .environment(appModel)
                .environmentObject(controller)
                .onAppear {
                    controller.appModel = appModel
                    controller.startObservingSharePlaySessions()
                }
        }
        .windowStyle(.plain)
        .windowResizability(.contentSize)

        ImmersiveSpace(id: "DisplayTrackingSpace") {
            DisplayDemoTrackingView()
                .environmentObject(controller)
        }
        .immersionStyle(selection: .constant(.mixed), in: .mixed, .full)
    }
}
