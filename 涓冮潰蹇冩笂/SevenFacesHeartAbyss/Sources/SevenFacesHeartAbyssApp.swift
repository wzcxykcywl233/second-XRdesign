import SwiftUI

@main
struct SevenFacesHeartAbyssApp: App {
    @StateObject private var experience = ExperienceController()
    @State private var immersionStyle: ImmersionStyle = .mixed

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(experience)
        }

        ImmersiveSpace(id: "HeartAbyssSpace") {
            ImmersiveView()
                .environmentObject(experience)
        }
        .immersionStyle(selection: $immersionStyle, in: .mixed)
    }
}
