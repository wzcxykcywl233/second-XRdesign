import Foundation
import RealityKit

struct ShowcaseItem: Identifiable, Hashable {
    let id: String
    let assetName: String
    let title: String
    let subtitle: String
    let introduction: String
    let accent: String

    static let all: [ShowcaseItem] = [
        .init(
            id: "bronze",
            assetName: "1.usdz",
            title: "青铜熊猫",
            subtitle: "古蜀文明 · 三星堆纹样",
            introduction: "三星堆青铜面具以夸张眼形与神秘纹饰闻名。熊猫身着青铜马甲，让古蜀文明以亲切、鲜活的方式走近观众。",
            accent: "bronze"
        ),
        .init(
            id: "opera",
            assetName: "2.usdz",
            title: "川剧熊猫",
            subtitle: "川剧非遗 · 凤冠花旦",
            introduction: "川剧融汇唱、念、做、打，凤冠与花旦妆展现细腻灵动的舞台神韵。熊猫形象让传统非遗更年轻、更有趣。",
            accent: "opera"
        )
    ]
}

enum ShowcaseLayout: String, CaseIterable, Identifiable, Codable {
    case portrait = "合影站位"
    case close = "并肩展示"
    case wide = "宽阔展示"

    var id: String { rawValue }

    var horizontalSpacing: Float {
        switch self {
        case .portrait: 0.92
        case .close: 0.68
        case .wide: 1.25
        }
    }

    var distance: Float {
        switch self {
        case .portrait: -2.35
        case .close: -1.9
        case .wide: -2.7
        }
    }
}

struct ShowcasePacket: Codable {
    enum Kind: String, Codable {
        case layout
        case reset
    }

    let kind: Kind
    let layout: ShowcaseLayout
    let sentAt: TimeInterval
}

enum ModelLoader {
    static let fixedScale: Float = 0.01

    @MainActor
    static func loadFixedScale(_ item: ShowcaseItem) async throws -> ModelEntity {
        let model = try await ModelEntity(named: item.assetName, in: .main)
        model.name = item.id
        model.scale = SIMD3<Float>(repeating: fixedScale)
        return model
    }
}
