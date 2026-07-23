import SwiftUI
import UIKit
import RealityKit
import ARKit
import Combine
import GroupActivities
import MultipeerConnectivity
import QuartzCore

enum EXModelCatalog {
    static let assetNames: [String] = [
        "catmove.usdz"
    ]

    static var models: [String: String] {
        assetNames.reduce(into: [:]) { result, name in
            let id = URL(fileURLWithPath: name).deletingPathExtension().lastPathComponent
            result[id] = name
        }
    }

    static var defaultModelName: String {
        modelNames.first ?? ""
    }

    static var modelNames: [String] {
        assetNames.reduce(into: []) { names, name in
            if !names.contains(name) {
                names.append(name)
            }
        }
    }
}

// MARK: - 星萌伴宠 Display Framework

@MainActor
@Observable
final class AppModel {
    struct XYZ: Codable, Equatable {
        var x: Float
        var y: Float
        var z: Float
    }

    struct Euler: Codable, Equatable {
        var pitch: Float
        var yaw: Float
        var roll: Float
    }

    struct Transform: Codable, Equatable {
        var position: XYZ
        var rotation: Euler
        var scale: XYZ
    }

    enum Axis: String, Codable, CaseIterable, Identifiable {
        case x
        case y
        case z
        var id: String { rawValue }
    }

    enum MoveStyle: String, Codable, CaseIterable, Identifiable {
        case none
        case pingPong
        case circle
        var id: String { rawValue }
    }

    struct MoveAnimation: Codable, Equatable {
        var style: MoveStyle = .none
        var axis: Axis = .x
        var amplitude: Float = 0
        var radius: Float = 0
        var speed: Float = 0
    }

    struct RotateAnimation: Codable, Equatable {
        var enabled: Bool = false
        var axis: Axis = .y
        var degreesPerSecond: Float = 0
    }

    struct ScaleAnimation: Codable, Equatable {
        var enabled: Bool = false
        var minScale: Float = 0
        var maxScale: Float = 0
        var speed: Float = 0
    }

    enum AnimationTrigger: String, Codable, CaseIterable, Identifiable {
        case onAppear
        case onTap
        case onSelect
        case onAnchorDetected
        var id: String { rawValue }
    }

    enum TriggerAction: String, Codable, CaseIterable, Identifiable {
        case playOnce
        case restart
        case toggle
        case stopOthers
        var id: String { rawValue }
    }

    struct AnimationConfig: Codable, Equatable {
        var autoplay: Bool = false
        var trigger: AnimationTrigger = .onAppear
        var triggerAction: TriggerAction = .restart
        var move: MoveAnimation = .init()
        var rotate: RotateAnimation = .init()
        var scale: ScaleAnimation = .init()
    }

    struct IntroConfig: Codable, Equatable {
        var enabled: Bool = false
        var trigger: AnimationTrigger = .onTap
        var title: String = ""
        var body: String = ""
        var displaySeconds: Float = 0
        var horizontalOffset: Float = 0.0
        var verticalOffset: Float = 0
        var distance: Float = 0

        var hasVisibleContent: Bool {
            !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
            !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    struct InteractionConfig: Codable, Equatable {
        var modelSwitchEnabled: Bool = false
        var modelSwitchTrigger: AnimationTrigger = .onTap
        var modelVariants: [String] = []
        var embeddedAnimationEnabled: Bool = false
        var embeddedAnimationTrigger: AnimationTrigger = .onTap
        var draggable: Bool = false
    }

    var modelTransforms: [String: Transform] = AppModel.defaultTransforms
    var modelAnimations: [String: AnimationConfig] = AppModel.defaultAnimations
    var modelIntros: [String: IntroConfig] = AppModel.defaultIntros
    var modelInteractions: [String: InteractionConfig] = AppModel.defaultInteractions

    func transform(for id: String) -> Transform? { modelTransforms[id] }
    func animation(for id: String) -> AnimationConfig? { modelAnimations[id] }
    func intro(for id: String) -> IntroConfig? { modelIntros[id] }
    func interaction(for id: String) -> InteractionConfig? { modelInteractions[id] }

    func applyPresentationDefaults(
        transforms: [String: Transform],
        animations: [String: AnimationConfig],
        intros: [String: IntroConfig],
        interactions: [String: InteractionConfig]
    ) {
        modelTransforms = transforms
        modelAnimations = animations
        modelIntros = intros
        modelInteractions = interactions
    }

    // MARK: - Presentation defaults
    // Replace this block with exported defaults from the 星萌伴宠编辑器 creator mode.
}

extension AppModel {
    static var defaultTransforms: [String: AppModel.Transform] {
        Dictionary(uniqueKeysWithValues: EXModelCatalog.modelNames.map { name in
            (
                name,
                .init(
                position: .init(x: 0, y: 0, z: 0),
                rotation: .init(pitch: 0, yaw: 0, roll: 0),
                scale: .init(x: 1, y: 1, z: 1)
                )
            )
        })
    }

    static var defaultAnimations: [String: AppModel.AnimationConfig] {
        Dictionary(uniqueKeysWithValues: EXModelCatalog.modelNames.map { name in
            (
                name,
                .init(
                autoplay: false,
                trigger: .onAppear,
                triggerAction: .restart,
                move: .init(),
                rotate: .init(),
                scale: .init()
                )
            )
        })
    }

    static var defaultIntros: [String: AppModel.IntroConfig] {
        Dictionary(uniqueKeysWithValues: EXModelCatalog.modelNames.map { name in
            (
                name,
                .init(
                enabled: false,
                trigger: .onTap,
                title: "星萌伴宠",
                body: "",
                displaySeconds: 0,
                horizontalOffset: 0,
                verticalOffset: 0,
                distance: 0
                )
            )
        })
    }

    static var defaultInteractions: [String: AppModel.InteractionConfig] {
        Dictionary(uniqueKeysWithValues: EXModelCatalog.modelNames.map { name in
            (
                name,
                .init(
                    embeddedAnimationEnabled: true,
                    embeddedAnimationTrigger: .onTap,
                    draggable: true
                )
            )
        })
    }

    func applyExportedPresentationDefaults() {
        self.applyPresentationDefaults(
            transforms: Self.defaultTransforms,
            animations: Self.defaultAnimations,
            intros: Self.defaultIntros,
            interactions: Self.defaultInteractions
        )
    }
}

