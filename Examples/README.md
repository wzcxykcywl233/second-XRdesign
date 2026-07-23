# 示例代码说明

这些文件是从当前实现提炼的最小示例，不是可直接运行的完整 App。

| 示例 | 用途 |
| --- | --- |
| `SharedProtocol.swift` | 共享矩阵与模型状态编码 |
| `StableAnchorLock.swift` | 图片/平面锚点稳定采样 |
| `RealityKitInteraction.swift` | 碰撞命中、输入组件与内置动画 |
| `VisionTrackingPipeline.swift` | visionOS ARKit Data Provider 启动 |
| `AuthoritativeFollower.swift` | 从机插值跟随主机状态 |
| `ReferenceImagePlacement.swift` | AR Reference Image 正确层级、平放参考图放置和 Bundle USDZ 加载 |
| `VirtualCrosshairDwell.swift` | 头部中心虚拟准星与驻留触发 |
| `ModelBoundAttachments.swift` | 模型绑定空间 Attachment 与初始朝向锁定 |
| `ScaleIndependentHUDAndOneShotPlacement.swift` | 缩放模型与独立尺寸 HUD 分层、一次性放置后定向 |
| `Swift6LANPeerCallbacks.swift` | Swift 6 下安全切换 MultipeerConnectivity 回调到 MainActor |
| `HandFeedingAndAnimationSplit.swift` | 捏合迟滞、防闪烁、联机喂食优先级与局部动画分组 |

接入时应优先复制 `ReferenceSource` 中对应完整实现，再参考这些示例做精简。
