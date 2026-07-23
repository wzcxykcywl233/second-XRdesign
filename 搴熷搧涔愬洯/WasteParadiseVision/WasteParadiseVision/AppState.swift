import Combine
import Foundation

@MainActor
final class AppState: ObservableObject {
    static let immersiveSpaceID = "WasteParadiseImmersiveSpace"

    @Published var isImmersiveOpen = false
    @Published var isOpening = false
    @Published var status = "准备进入废品乐园"
    @Published var showStoryCard = true
}
