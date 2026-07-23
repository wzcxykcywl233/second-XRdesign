import ARKit
import RealityKit
import simd

/// Places a Y-up RealityKit scene above a reference image lying flat on a table.
/// The image anchor's local Y axis is the image-plane normal on visionOS.
@MainActor
func placeScene(
    _ scene: Entity,
    aboveReferenceImage imageWorldTransform: simd_float4x4,
    height: Float = 0.18
) {
    var localOffset = matrix_identity_float4x4
    localOffset.columns.3.y = height
    scene.setTransformMatrix(imageWorldTransform * localOffset, relativeTo: nil)
}

/// Correct Asset Catalog structure:
///
/// Assets.xcassets/
///   Reference Images.arresourcegroup/
///     HeartAbyssReference.arreferenceimage/
///       Contents.json
///       HeartAbyssReference.jpg
///
/// Do not put the JPG directly inside `.arresourcegroup`.
func loadReferenceImageProvider() -> ImageTrackingProvider? {
    let references = ReferenceImage.loadReferenceImages(inGroupNamed: "Reference Images")
    guard !references.isEmpty else { return nil }
    return ImageTrackingProvider(referenceImages: references)
}

/// Use the complete bundled filename and explicit bundle when loading standalone USDZ files.
@MainActor
func loadBundledUSDZ(named filename: String) async throws -> Entity {
    try await Entity(named: filename, in: Bundle.main)
}
