import SwiftUI
import UIKit
import RealityKit
import ARKit
import GroupActivities
import Photos

enum EXModelCatalog {
    static let assetNames: [String] = [
        "catmove.usdz"
    ]

    static var defaultModelName: String {
        assetNames.first ?? ""
    }
}

struct PetShareActivity: GroupActivity {
    static let activityIdentifier = "com.xrspace.StarPet.PetShareActivity"

    var metadata: GroupActivityMetadata {
        var metadata = GroupActivityMetadata()
        metadata.title = "星萌伴宠共享演示"
        metadata.type = .generic
        return metadata
    }
}

struct SharedPetCommand: Codable {
    enum Kind: String, Codable {
        case tap
        case select
        case moveForward
        case moveBackward
        case spin
        case moveToFloor
        case moveToTable
        case moveToFront
    }

    var kind: Kind
    var entityName: String
    var sentAt: TimeInterval
}

struct SharedMatrix4x4: Codable {
    var values: [Float]

    init(_ matrix: simd_float4x4) {
        values = [
            matrix.columns.0.x, matrix.columns.0.y, matrix.columns.0.z, matrix.columns.0.w,
            matrix.columns.1.x, matrix.columns.1.y, matrix.columns.1.z, matrix.columns.1.w,
            matrix.columns.2.x, matrix.columns.2.y, matrix.columns.2.z, matrix.columns.2.w,
            matrix.columns.3.x, matrix.columns.3.y, matrix.columns.3.z, matrix.columns.3.w
        ]
    }

    var matrix: simd_float4x4 {
        guard values.count == 16 else { return matrix_identity_float4x4 }
        return simd_float4x4(
            SIMD4<Float>(values[0], values[1], values[2], values[3]),
            SIMD4<Float>(values[4], values[5], values[6], values[7]),
            SIMD4<Float>(values[8], values[9], values[10], values[11]),
            SIMD4<Float>(values[12], values[13], values[14], values[15])
        )
    }
}

struct SharedPetState: Codable {
    var calibrationAnchorName: String
    var entityName: String
    var transformFromCalibrationAnchor: SharedMatrix4x4
    var modelLocalTransform: SharedMatrix4x4? = nil
    var sentAt: TimeInterval
}
