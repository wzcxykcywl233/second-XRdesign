import ARKit

func runTrackingPipeline(session: ARKitSession) async throws {
    let world = WorldTrackingProvider()
    let planes = PlaneDetectionProvider(alignments: [.horizontal])
    let references = ReferenceImage.loadReferenceImages(inGroupNamed: "Reference Images")

    var providers: [any DataProvider] = [world, planes]
    if !references.isEmpty {
        providers.append(ImageTrackingProvider(referenceImages: references))
    }
    try await session.run(providers)
}

