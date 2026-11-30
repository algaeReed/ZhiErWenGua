# 贡献指南

## 开发环境

- macOS 14+，Xcode 15+
- iOS 真机 + AirPods Pro 2：模拟器只能跑 UI，拿不到耳机运动数据
- xcodegen：修改 `../ios/project.yml` 或 `../mac/AirPodsWorkbench/project.yml` 时才需要，`brew install xcodegen`

## 硬约束

公开 API 是主链路的硬约束：CoreMotion、AVAudioEngine、AVAudioSession、CoreBluetooth、`system_profiler` 可用；AAP / L2CAP 私有协议、IOBluetooth 私有框架、Continuity 广播密钥解密与越狱方案不进主链路。没有数据的能力如实标注不可用，不伪造数值。模拟数据必须显式标记为 `simulated = true`。

## 改动工程配置

改 `project.yml` 后运行：

```bash
cd ../ios && xcodegen generate
# 或
cd ../mac/AirPodsWorkbench && xcodegen generate
```

不要手改 `project.pbxproj`，它由 xcodegen 生成。macOS 资源必须用 `sources` 条目 + `buildPhase: resources` 声明；顶层 `resources:` 在 xcodegen 2.46 不生成资源构建阶段。iOS 的 `SUPPORTED_PLATFORMS` 必须同时包含 `iphoneos` 与 `iphonesimulator`。

## 代码约定

1. 原始数据优先保存，不提前转换单位或坐标
2. 每条记录带时间戳和数据来源
3. 调试页与主链路同主题：iOS `ProbeTheme` 派生 `DivTheme`，macOS `DebugTheme` 派生 `MacTheme`
4. 用户端主链路只展示占卜；调试入口固定为右下角悬浮按钮

## 许可证

MIT，见 [LICENSE](LICENSE)。第三方技术来源见 [LICENSE-NOTICES.md](LICENSE-NOTICES.md)。
