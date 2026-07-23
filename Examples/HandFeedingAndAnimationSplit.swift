import RealityKit

struct PinchHysteresis {
    let beginDistance: Float = 0.025
    let keepDistance: Float = 0.035

    func isPinching(distance: Float, wasPinching: Bool) -> Bool {
        distance <= (wasPinching ? keepDistance : beginDistance)
    }
}

func splitAnimatedEntitiesByLocalHeight(
    root: Entity,
    animatedEntities: [Entity]
) -> (lower: [Entity], upper: [Entity]) {
    guard animatedEntities.count > 1 else { return (animatedEntities, []) }
    let sorted = animatedEntities.sorted {
        $0.position(relativeTo: root).y < $1.position(relativeTo: root).y
    }

    var splitIndex = max(1, sorted.count / 2)
    var largestGap: Float = -.infinity
    for index in 1..<sorted.count {
        let gap = sorted[index].position(relativeTo: root).y
            - sorted[index - 1].position(relativeTo: root).y
        if gap > largestGap {
            largestGap = gap
            splitIndex = index
        }
    }
    return (Array(sorted[..<splitIndex]), Array(sorted[splitIndex...]))
}

func preferredFoodParticipant(
    hostID: String,
    activeParticipantIDs: Set<String>,
    joinOrder: [String]
) -> String? {
    if activeParticipantIDs.contains(hostID) { return hostID }
    return joinOrder.first(where: activeParticipantIDs.contains)
}
