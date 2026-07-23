import RealityKit

func configureInteraction(for root: Entity) {
    root.generateCollisionShapes(recursive: true)
    addInputTargets(to: root)

    let bounds = root.visualBounds(relativeTo: root)
    let size = SIMD3<Float>(
        max(bounds.extents.x, 0.03),
        max(bounds.extents.y, 0.03),
        max(bounds.extents.z, 0.03)
    )
    let proxy = Entity()
    proxy.name = "interactionCollisionProxy"
    proxy.position = bounds.center
    proxy.components.set(CollisionComponent(shapes: [.generateBox(size: size)]))
    proxy.components.set(InputTargetComponent())
    root.addChild(proxy)
}

private func addInputTargets(to entity: Entity) {
    entity.components.set(InputTargetComponent())
    for child in entity.children {
        addInputTargets(to: child)
    }
}

func playEmbeddedAnimations(on root: Entity) {
    for entity in allEntities(from: root) {
        for animation in entity.availableAnimations {
            entity.playAnimation(animation.repeat(), transitionDuration: 0.1)
        }
    }
}

private func allEntities(from root: Entity) -> [Entity] {
    [root] + root.children.flatMap(allEntities)
}

