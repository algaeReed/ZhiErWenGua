# 第三方技术来源与许可证说明

本项目的实现没有复制第三方项目的代码，只参考了公开的技术事实与协议线索。来源如实记录如下。

## 参考的开源项目

| 项目 | 许可证 | 参考内容 | 代码是否复用 |
|---|---|---|---|
| [LibrePods](https://github.com/librepods-org/librepods) | GPL-3.0 | AAP opcode、电池状态字段定义 | 否，独立实现解析器 |
| [Auricle](https://github.com/freaktopus/auricle) | 见其仓库 | 运动数据字段、离耳后可能无数据的观察 | 否 |
| [BatteryBar](https://github.com/l351i3/BatteryBar) | 见其仓库 | 用 macOS 系统信息读取电量的思路 | 否 |
| [airpods-ctl](https://github.com/BorgoGustavo/airpods-ctl) | 见其仓库 | macOS IOBluetooth L2CAP 可行性调研 | 否 |

## 3D 模型与动画素材

出卦揭晓动画使用的 AirPods Pro 3D 模型来自 Sketchfab，按 CC BY 4.0 授权使用（已署名、链接原作、标明改动）：

| 素材 | 作者 | 许可证 | 用途与改动 |
|---|---|---|---|
| [AirPods Pro with MagSafe Charging Case (iOS15)](https://sketchfab.com/3d-models/airpods-pro-with-magsafe-charging-case-ios15-52e5f28b37f94f05b6c0768773137689) | Polyman_3D | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) | 拆成盒体 / 盒盖 / 左右耳四个可动节点并导出 USDZ，随 App 打包用于开盖动画 |

授权全文：https://creativecommons.org/licenses/by/4.0/

Apple 官方素材不打包、不随本仓库分发。

## Apple 官方 API

- `CMHeadphoneMotionManager`（CoreMotion）
- `AVAudioSession` / `AVAudioEngine`（AVFoundation）
- `system_profiler` 命令行工具

使用这些 API 需遵守 Apple SDK 许可协议与 App Store 审核规则。

## 本项目自身

MIT License，见 [LICENSE](LICENSE)。
