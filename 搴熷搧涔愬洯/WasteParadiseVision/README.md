# 废品乐园 Vision Pro 展示项目

## 展示内容

- 窗口启动页与 mixed ImmersiveSpace 沉浸展示
- 加载 `机器人1.usdz`，自动缩放并保留完整模型层级
- 递归播放模型可用的内嵌动画；没有动画时使用静态展示兜底
- 程序化生成报废滑板、铁皮浮空岛、漂浮齿轮、广告牌和垂落灯泡
- 暖黄主光与淡蓝补光，呼应创意文档配色
- 将创意目录中的漫反射、粗糙度、法线贴图尝试应用到铁皮岛材质
- 拖动场景旋转观看，点击模型重新触发内嵌动画

## 运行

1. 使用 Xcode 打开 `WasteParadiseVision.xcodeproj`。
2. 在 Signing & Capabilities 中选择开发团队。
3. 选择 Apple Vision Pro 真机或 visionOS Simulator 后运行。

项目使用显式 `Info.plist`，已包含标准 Bundle 字段以及世界感知、手部追踪用途说明。

## 素材说明

当前展示使用 `机器人1.usdz`。即使模型材质或动画部分不可用，程序化场景仍能提供完整静态展示。
