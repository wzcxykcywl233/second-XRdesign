import ARKit

enum DisplayPlacementKind: String, CaseIterable, Identifiable {
    case image
    case nearest
    case floor
    case table
    case front

    var id: String { rawValue }

    var title: String {
        switch self {
        case .image: return "图片锚点"
        case .nearest: return "最近平面"
        case .floor: return "去地上"
        case .table: return "去桌面"
        case .front: return "到面前"
        }
    }

    var displayName: String {
        switch self {
        case .image: return "image anchor"
        case .nearest: return "nearest stable plane"
        case .floor: return "floor plane"
        case .table: return "table plane"
        case .front: return "visitor front anchor"
        }
    }

    var systemImage: String {
        switch self {
        case .image: return "photo"
        case .nearest: return "location.viewfinder"
        case .floor: return "square.grid.3x3.bottomleft.filled"
        case .table: return "tablecells"
        case .front: return "person.crop.square"
        }
    }
}

struct DisplayPlacementCandidate {
    let transform: simd_float4x4
    let distance: Float
    let displayName: String
}

enum PlacementSurface: String {
    case table
    case floor

    init?(classification: PlaneAnchor.Classification, transform: simd_float4x4) {
        switch classification {
        case .table:
            self = .table
        case .floor:
            self = .floor
        default:
            let height = transform.columns.3.y
            if height < 0.25 {
                self = .floor
            } else if height < 1.35 {
                self = .table
            } else {
                return nil
            }
        }
    }

    var displayName: String {
        switch self {
        case .table: return "table surface"
        case .floor: return "floor surface"
        }
    }

}

struct StableSpatialAnchorLock {
    private static let requiredStableSamples = 4
    private static let maxStoredSamples = 12
    private static let maxPositionDelta: Float = 0.035
    private static let maxAngularDelta: Float = 12 * .pi / 180

    private var samples: [simd_float4x4] = []
    private var stableSamples = 0
    private var lastTransform: simd_float4x4?

    mutating func record(_ transform: simd_float4x4) -> simd_float4x4? {
        if let lastTransform,
           Self.positionDelta(transform, lastTransform) <= Self.maxPositionDelta,
           Self.angularDelta(transform, lastTransform) <= Self.maxAngularDelta {
            stableSamples += 1
        } else {
            stableSamples = 1
            samples.removeAll(keepingCapacity: true)
        }

        samples.append(transform)
        if samples.count > Self.maxStoredSamples {
            samples.removeFirst(samples.count - Self.maxStoredSamples)
        }
        lastTransform = transform

        guard stableSamples >= Self.requiredStableSamples else { return nil }
        return averagedTransform()
    }

    private func averagedTransform() -> simd_float4x4? {
        guard let latest = samples.last else { return nil }
        let averagePosition = samples
            .map(Self.position)
            .reduce(SIMD3<Float>(repeating: 0), +) / Float(samples.count)

        var transform = simd_float4x4(simd_quatf(latest))
        transform.columns.3 = SIMD4<Float>(averagePosition.x, averagePosition.y, averagePosition.z, 1)
        return transform
    }

    private nonisolated static func position(_ transform: simd_float4x4) -> SIMD3<Float> {
        SIMD3<Float>(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)
    }

    private nonisolated static func positionDelta(_ lhs: simd_float4x4, _ rhs: simd_float4x4) -> Float {
        simd_distance(position(lhs), position(rhs))
    }

    private nonisolated static func angularDelta(_ lhs: simd_float4x4, _ rhs: simd_float4x4) -> Float {
        let lhsRotation = simd_quatf(lhs)
        let rhsRotation = simd_quatf(rhs)
        let dot = min(1, abs(simd_dot(lhsRotation.vector, rhsRotation.vector)))
        return 2 * acos(dot)
    }
}
