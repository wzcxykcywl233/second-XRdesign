import RealityKit
import SwiftUI

struct ImmersiveView: View {
    @EnvironmentObject private var experience: ExperienceController

    var body: some View {
        RealityView { content, attachments in
            content.add(experience.root)
            if let crosshair = attachments.entity(for: "crosshairHUD") {
                crosshair.position = [0, 0, -1.1]
                experience.headAnchor.addChild(crosshair)
                content.add(experience.headAnchor)
            }
            if let panel = attachments.entity(for: "centralControls") {
                experience.spatialHUDMount.addChild(panel)
            }
            attachFaceHUDs(attachments)
        } update: { _, attachments in
            if let crosshair = attachments.entity(for: "crosshairHUD"),
               crosshair.parent == nil {
                experience.headAnchor.addChild(crosshair)
            }
            if let panel = attachments.entity(for: "centralControls"),
               panel.parent == nil {
                experience.spatialHUDMount.addChild(panel)
            }
            attachFaceHUDs(attachments)
        } attachments: {
            Attachment(id: "crosshairHUD") {
                CrosshairHUD()
                    .environmentObject(experience)
            }
            Attachment(id: "centralControls") {
                CentralControlsHUD()
                    .environmentObject(experience)
            }
            ForEach(experience.faceThemesForHUD) { theme in
                Attachment(id: faceHUDID(theme.name)) {
                    FacePhilosophyHUD(theme: theme)
                        .environmentObject(experience)
                }
            }
        }
        .gesture(
            TapGesture()
                .targetedToAnyEntity()
                .onEnded { value in
                    experience.activate(entity: value.entity, expanded: false)
                }
        )
        .gesture(
            TapGesture(count: 2)
                .targetedToAnyEntity()
                .onEnded { value in
                    experience.activate(entity: value.entity, expanded: true)
                }
        )
        .task {
            await experience.start()
        }
        .onDisappear {
            experience.stop()
        }
    }

    private func attachFaceHUDs(_ attachments: RealityViewAttachments) {
        for theme in experience.faceThemesForHUD {
            guard let panel = attachments.entity(for: faceHUDID(theme.name)),
                  let mount = experience.faceHUDMount(for: theme.name),
                  panel.parent == nil else { continue }
            mount.addChild(panel)
        }
    }

    private func faceHUDID(_ name: String) -> String {
        "faceHUD-\(name)"
    }
}

private struct CrosshairHUD: View {
    @EnvironmentObject private var experience: ExperienceController

    var body: some View {
        ZStack {
            Circle()
                .stroke(.white.opacity(0.45), lineWidth: 2)
                .frame(width: 34, height: 34)
            Circle()
                .trim(from: 0, to: experience.dwellProgress)
                .stroke(experience.hasAimTarget ? .cyan : .white, style: .init(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .frame(width: 42, height: 42)
            Circle()
                .fill(experience.hasAimTarget ? .cyan : .white)
                .frame(width: 5, height: 5)
        }
    }
}

private struct FacePhilosophyHUD: View {
    let theme: ExperienceController.FaceTheme
    @EnvironmentObject private var experience: ExperienceController

    var body: some View {
        Group {
            if experience.activeFaceName == theme.name {
                VStack(spacing: 8) {
                    Text(theme.name)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                    Text(theme.philosophy)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.92))
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                    Divider()
                        .overlay(.white.opacity(0.45))
                    Text(theme.interpretation)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.white.opacity(0.96))
                        .multilineTextAlignment(.leading)
                        .lineSpacing(4)
                }
                .frame(width: 300)
                .padding(.horizontal, 18)
                .padding(.vertical, 15)
                .background(
                    Color.black.opacity(0.82),
                    in: RoundedRectangle(cornerRadius: 16)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(.white.opacity(0.24), lineWidth: 1)
                }
            } else {
                Color.clear
                    .frame(width: 1, height: 1)
            }
        }
    }
}

private struct CentralControlsHUD: View {
    @EnvironmentObject private var experience: ExperienceController

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(experience.anchorStatusText)
                Spacer()
                Text(experience.modelStatusText)
                    .foregroundStyle(experience.modelStatusText.contains("失败") ? .red : .secondary)
            }
            .font(.caption2.weight(.medium))

            HStack(spacing: 12) {
                Image(systemName: "moon.stars.fill")
                Slider(value: $experience.atmosphere, in: 0...1)
                    .frame(width: 180)
                Image(systemName: "sun.max.fill")
            }
        }
        .frame(width: 330, alignment: .leading)
        .padding(16)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }
}
