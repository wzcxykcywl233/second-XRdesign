import simd

struct StableAnchorLock {
    private var lastTransform: simd_float4x4?
    private var stableSamples = 0

    mutating func record(_ transform: simd_float4x4) -> simd_float4x4? {
        defer { lastTransform = transform }
        guard let lastTransform else {
            stableSamples = 1
            return nil
        }

        let positionDelta = simd_distance(position(transform), position(lastTransform))
        let rotationDelta = angularDelta(transform, lastTransform)
        stableSamples = positionDelta <= 0.035 && rotationDelta <= 12 * .pi / 180
            ? stableSamples + 1
            : 1
        return stableSamples >= 4 ? transform : nil
    }

    private func position(_ matrix: simd_float4x4) -> SIMD3<Float> {
        SIMD3(matrix.columns.3.x, matrix.columns.3.y, matrix.columns.3.z)
    }

    private func angularDelta(_ lhs: simd_float4x4, _ rhs: simd_float4x4) -> Float {
        let dot = min(1, abs(simd_dot(simd_quatf(lhs).vector, simd_quatf(rhs).vector)))
        return 2 * acos(dot)
    }
}

