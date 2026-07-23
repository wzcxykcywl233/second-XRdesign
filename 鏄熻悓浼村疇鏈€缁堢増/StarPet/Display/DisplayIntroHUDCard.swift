import SwiftUI

struct DisplayIntroHUDCard: View {
    let card: DisplayDemoController.ActiveIntroCard?

    var body: some View {
        if let card {
            VStack(alignment: .leading, spacing: 8) {
                Text(card.title)
                    .font(.title3)
                    .bold()
                Text(card.body)
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 360, alignment: .leading)
            }
            .padding(18)
            .background(.ultraThinMaterial)
            .cornerRadius(20)
        } else {
            Color.clear.frame(width: 1, height: 1).opacity(0.001)
        }
    }
}
