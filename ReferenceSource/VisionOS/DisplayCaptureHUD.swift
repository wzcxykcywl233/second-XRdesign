import SwiftUI

struct DisplayCaptureHUD: View {
    let statusText: String
    let availablePlacements: [DisplayPlacementKind]
    let selectedPlacement: DisplayPlacementKind
    let isFeedingModeEnabled: Bool
    let onSelectPlacement: (DisplayPlacementKind) -> Void
    let onToggleFeeding: () -> Void
    let onExit: () -> Void

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            HStack(spacing: 6) {
                ForEach(availablePlacements) { placement in
                    Button {
                        onSelectPlacement(placement)
                    } label: {
                        Label(placement.title, systemImage: placement.systemImage)
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(placement == selectedPlacement ? .accentColor : .gray)
                    .help(placement.title)
                }
            }

            Button(action: onToggleFeeding) {
                Label("喂食", systemImage: isFeedingModeEnabled ? "fork.knife.circle.fill" : "fork.knife.circle")
                    .font(.headline)
            }
            .buttonStyle(.borderedProminent)
            .tint(isFeedingModeEnabled ? .green : .gray)

            Button(role: .destructive, action: onExit) {
                Label("退出", systemImage: "xmark.circle.fill")
                    .font(.headline)
            }
            .buttonStyle(.bordered)

            if !statusText.isEmpty {
                Text(statusText)
                    .font(.footnote)
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: 300, alignment: .trailing)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.regularMaterial)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(12)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
