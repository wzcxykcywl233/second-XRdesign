import Foundation
import simd

struct SharedMatrix4x4: Codable {
    let values: [Float]

    init(_ matrix: simd_float4x4) {
        values = (0..<4).flatMap { column in
            let value = matrix[column]
            return [value.x, value.y, value.z, value.w]
        }
    }

    var matrix: simd_float4x4 {
        guard values.count == 16 else { return matrix_identity_float4x4 }
        return simd_float4x4(
            SIMD4(values[0], values[1], values[2], values[3]),
            SIMD4(values[4], values[5], values[6], values[7]),
            SIMD4(values[8], values[9], values[10], values[11]),
            SIMD4(values[12], values[13], values[14], values[15])
        )
    }
}

struct SharedPetState: Codable {
    let calibrationAnchorName: String
    let entityName: String
    let transformFromCalibrationAnchor: SharedMatrix4x4
    let modelLocalTransform: SharedMatrix4x4?
    let sentAt: TimeInterval
}

