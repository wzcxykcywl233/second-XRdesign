import RealityKit
import simd

@MainActor
func followAuthoritativeState(
    container: Entity,
    model: Entity,
    calibrationWorldTransform: simd_float4x4,
    state: SharedPetState
) {
    let targetWorld = calibrationWorldTransform * state.transformFromCalibrationAnchor.matrix
    let currentWorld = container.transformMatrix(relativeTo: nil)

    let currentPosition = SIMD3<Float>(
        currentWorld.columns.3.x,
        currentWorld.columns.3.y,
        currentWorld.columns.3.z
    )
    let targetPosition = SIMD3<Float>(
        targetWorld.columns.3.x,
        targetWorld.columns.3.y,
        targetWorld.columns.3.z
    )

    container.setPosition(
        simd_mix(currentPosition, targetPosition, SIMD3(repeating: 0.55)),
        relativeTo: nil
    )
    container.setOrientation(
        simd_slerp(simd_quatf(currentWorld), simd_quatf(targetWorld), 0.55),
        relativeTo: nil
    )

    if let local = state.modelLocalTransform?.matrix {
        let target = Transform(matrix: local)
        model.orientation = simd_slerp(model.orientation, target.rotation, 0.55)
    }
}

