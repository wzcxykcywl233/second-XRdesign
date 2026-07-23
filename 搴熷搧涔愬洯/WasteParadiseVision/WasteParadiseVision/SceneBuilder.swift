import RealityKit
import SwiftUI

enum SceneBuilder {
    // RealityView space: negative Z is in front of the visitor, positive Y is up.
    private static let presentationPosition = SIMD3<Float>(0, 0, -1.65)
    private static let skateboardTopY: Float = 0.075 + 0.055 * 0.5
    private static let robotFootClearance: Float = 0.012

    struct Result {
        let root: Entity
        let robot: Entity
        let animationCount: Int
    }

    @MainActor
    static func build() async throws -> Result {
        let root = Entity()
        root.name = "WasteParadiseRoot"
        root.position = presentationPosition
        root.components.set(InputTargetComponent())
        root.components.set(CollisionComponent(shapes: [.generateBox(size: [1.75, 1.25, 1.35])]))

        addLighting(to: root)
        let island = try await makeIsland()
        root.addChild(island)
        addScrapDetails(to: root)

        let robot = try await Entity(named: "机器人1.usdz", in: .main)
        robot.name = "RetroTinRobot"
        normalizeScale(robot, targetHeight: 0.62)
        island.addChild(robot)
        alignBottom(
            of: robot,
            toY: skateboardTopY + robotFootClearance,
            relativeTo: island
        )
        configureInteraction(for: robot)

        let animationCount = playEmbeddedAnimations(in: robot)
        return Result(root: root, robot: robot, animationCount: animationCount)
    }

    @MainActor
    static func makeFallbackScene() -> Entity {
        let root = Entity()
        root.position = [0, -0.35, -1.5]
        let material = SimpleMaterial(color: .orange, roughness: 0.7, isMetallic: true)
        let model = ModelEntity(mesh: .generateBox(size: [0.5, 0.35, 0.32], cornerRadius: 0.06), materials: [material])
        root.addChild(model)
        return root
    }

    @MainActor
    private static func makeIsland() async throws -> Entity {
        let island = Entity()
        island.name = "FloatingScrapIsland"

        var plateMaterial = PhysicallyBasedMaterial()
        plateMaterial.baseColor.tint = UIColor(red: 0.33, green: 0.42, blue: 0.42, alpha: 1)
        plateMaterial.roughness = 0.78
        plateMaterial.metallic = 0.72

        do {
            let diffuse = try await TextureResource(named: "Material_diffuseColor")
            let roughness = try await TextureResource(named: "Material_roughness")
            let normal = try await TextureResource(named: "Material_normal")
            plateMaterial.baseColor.texture = .init(diffuse)
            plateMaterial.roughness.texture = .init(roughness)
            plateMaterial.normal.texture = .init(normal)
        } catch {
            print("PBR texture set unavailable; using tinted metal fallback: \(error)")
        }

        let plate = ModelEntity(
            mesh: .generateCylinder(height: 0.10, radius: 0.58),
            materials: [plateMaterial]
        )
        plate.name = "WeatheredTinPlate"
        island.addChild(plate)

        let skateboardMaterial = SimpleMaterial(
            color: UIColor(red: 0.74, green: 0.29, blue: 0.12, alpha: 1),
            roughness: 0.76,
            isMetallic: false
        )
        let board = ModelEntity(
            mesh: .generateBox(size: [0.92, 0.055, 0.27], cornerRadius: 0.12),
            materials: [skateboardMaterial]
        )
        board.position = [0, 0.075, 0]
        board.orientation = simd_quatf(angle: -0.12, axis: [0, 1, 0])
        island.addChild(board)

        for x: Float in [-0.34, 0.34] {
            for z: Float in [-0.115, 0.115] {
                let wheel = ModelEntity(
                    mesh: .generateCylinder(height: 0.065, radius: 0.055),
                    materials: [SimpleMaterial(color: .darkGray, roughness: 0.8, isMetallic: false)]
                )
                wheel.position = [x, 0.035, z]
                wheel.orientation = simd_quatf(angle: .pi / 2, axis: [1, 0, 0])
                island.addChild(wheel)
            }
        }
        return island
    }

    @MainActor
    private static func addScrapDetails(to root: Entity) {
        let rust = SimpleMaterial(color: UIColor(red: 0.70, green: 0.28, blue: 0.10, alpha: 1), roughness: 0.82, isMetallic: true)
        let mint = SimpleMaterial(color: UIColor(red: 0.35, green: 0.72, blue: 0.70, alpha: 1), roughness: 0.65, isMetallic: true)
        let yellow = SimpleMaterial(color: UIColor(red: 1.0, green: 0.72, blue: 0.18, alpha: 1), roughness: 0.55, isMetallic: true)

        let placements: [(SIMD3<Float>, Float, SimpleMaterial)] = [
            ([-0.72, 0.16, -0.10], 0.11, rust),
            ([0.68, 0.28, 0.04], 0.14, mint),
            ([-0.48, 0.42, 0.28], 0.07, yellow),
            ([0.42, 0.52, -0.32], 0.09, rust),
            ([0.10, -0.18, 0.48], 0.08, mint),
            ([-0.30, -0.24, -0.40], 0.06, yellow)
        ]

        for (index, item) in placements.enumerated() {
            let gear = ModelEntity(
                mesh: .generateCylinder(height: 0.035, radius: item.1),
                materials: [item.2]
            )
            gear.name = "FloatingScrap\(index)"
            gear.position = item.0
            gear.orientation = simd_quatf(angle: Float(index) * 0.58, axis: [1, 0.3, 0.2])
            root.addChild(gear)
        }

        let sign = ModelEntity(
            mesh: .generateBox(size: [0.28, 0.20, 0.018], cornerRadius: 0.02),
            materials: [rust]
        )
        sign.position = [0.58, 0.29, 0.16]
        sign.orientation = simd_quatf(angle: -0.22, axis: [0, 1, 0])
        root.addChild(sign)

        for index in 0..<5 {
            let bulb = ModelEntity(
                mesh: .generateSphere(radius: 0.025),
                materials: [SimpleMaterial(color: index.isMultiple(of: 2) ? .yellow : .cyan, isMetallic: false)]
            )
            bulb.position = [-0.34 + Float(index) * 0.17, -0.28 - Float(index % 2) * 0.05, 0.04]
            root.addChild(bulb)
        }
    }

    @MainActor
    private static func addLighting(to root: Entity) {
        let warm = DirectionalLight()
        warm.light.color = .init(red: 1.0, green: 0.72, blue: 0.40, alpha: 1)
        warm.light.intensity = 4200
        warm.orientation = simd_quatf(angle: -0.7, axis: [1, 0.3, 0])
        root.addChild(warm)

        let cool = PointLight()
        cool.light.color = .init(red: 0.35, green: 0.62, blue: 1.0, alpha: 1)
        cool.light.intensity = 900
        cool.light.attenuationRadius = 2.2
        cool.position = [-0.8, 0.4, 0.2]
        root.addChild(cool)
    }

    @MainActor
    private static func normalizeScale(_ entity: Entity, targetHeight: Float) {
        let bounds = entity.visualBounds(relativeTo: entity)
        guard bounds.extents.y > 0.0001 else { return }
        let scale = targetHeight / bounds.extents.y
        entity.scale = .init(repeating: scale)
    }

    @MainActor
    private static func alignBottom(
        of entity: Entity,
        toY surfaceY: Float,
        relativeTo reference: Entity
    ) {
        let bounds = entity.visualBounds(relativeTo: reference)
        let currentBottomY = bounds.center.y - bounds.extents.y * 0.5
        entity.position.y += surfaceY - currentBottomY
    }

    @MainActor
    private static func configureInteraction(for root: Entity) {
        root.generateCollisionShapes(recursive: true)
        addInputTargets(to: root)

        let bounds = root.visualBounds(relativeTo: root)
        let proxy = Entity()
        proxy.name = "RobotInteractionProxy"
        proxy.position = bounds.center
        proxy.components.set(CollisionComponent(shapes: [.generateBox(size: bounds.extents)]))
        proxy.components.set(InputTargetComponent())
        root.addChild(proxy)
    }

    @MainActor
    private static func addInputTargets(to entity: Entity) {
        entity.components.set(InputTargetComponent())
        for child in entity.children {
            addInputTargets(to: child)
        }
    }

    @discardableResult
    @MainActor
    static func playEmbeddedAnimations(in root: Entity) -> Int {
        var count = 0
        for entity in allEntities(from: root) {
            for animation in entity.availableAnimations {
                entity.playAnimation(animation.repeat(), transitionDuration: 0.15)
                count += 1
            }
        }
        return count
    }

    private static func allEntities(from root: Entity) -> [Entity] {
        [root] + root.children.flatMap(allEntities)
    }
}
