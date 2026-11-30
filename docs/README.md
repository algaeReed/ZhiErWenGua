# 掷耳问卦 · AirPods Sensor Explorer

把耳机动作与落地声变成六爻卦象的双端应用（iOS + macOS）。AirPods Pro 2 是当前验证设备，不限定为该型号。

从耳机姿态识别起卦动作，用落地声压峰值参与掷下定爻；不录音、不上传，也不需要额外硬件。

## 三种起卦方式

| 模式 | 信号 | 操作 |
|---|---|---|
| 静心摇卦 | 头部角速度 | 双耳佩戴，按六步提示做 6 个动作 |
| 掷耳问卦 | 角速度突变 + 离耳断流 + 落地声压峰值 | 按六步提示做 6 次掷下 |
| 融合问卦 | 两者结合 | 3 个动作定上卦 + 3 次掷下定下卦 |

六步动作共九种：点头、侧倾、摇头、甩动、抬手、翻转、掷下、回盒、落定。每种动作都有独立敏感度（灵敏 / 标准 / 稳定），在右下角悬浮调试入口的设置里分别调节。结果页展示六爻、卦名、白话卦意、逐爻采集证据与回放曲线。

> 数据真实性：左右耳电量、佩戴状态不显示估算值；macOS 顶部只显示「系统蓝牙设备名 + 连接状态」。

## 界面预览

| iPhone | macOS |
|---|---|
| ![iPhone 首页](screenshots/01-ios-home.png) | ![macOS 首页](screenshots/02-macos-home.png) |

## 测试包

- [iOS 测试包（用 iPhone Safari 打开安装）](itms-services://?action=download-manifest&url=https://algaeReed.github.io/ZhiErWenGua/manifest.xml)
- [macOS App（zip）](https://github.com/algaeReed/ZhiErWenGua/releases/download/v1.0-dev/ZhiErWenGua-macOS.zip)

iOS 请用 Safari 打开安装链接；macOS 下载 zip 解压后打开。

## 快速开始

### iPhone（iOS 16+，需真机）

打开 `../ios/AirPodsSensorExplorer.xcodeproj`，在 Signing & Capabilities 里选自己的 Team，选真机运行。`project.yml` 里的 `DEVELOPMENT_TEAM` 是作者团队 ID，clone 后改成自己的。模拟器可以跑 UI，但拿不到耳机运动数据。详见 [iOS 说明](ios.md)。

首次启动允许「运动与健身」和「麦克风」权限；麦克风只在掷下阶段取声压峰值，不录音。

### macOS（macOS 14+）

打开 `../mac/AirPodsWorkbench/AirPodsWorkbench.xcodeproj` 运行。用户端与 iOS 同源：起卦 / 采集中 / 结果三态，右下角悬浮按钮进入调试与设置。详见 [macOS 说明](mac.md)。

macOS 没有公开的系统级蓝牙连接事件回调，顶部连接状态以运动管理器实时回调为真值、`system_profiler SPBluetoothDataType -json` 每 30 秒轮询兜底；断连最多 30 秒才发现，这是系统限制。

### Mac 命令行探针

```bash
cd ../mac/MacProbe
swift run MacProbe battery
```

## 目录结构

```text
ios/     iOS App 工程（含双端共用的探针源码与 DesignSystem）
mac/     macOS App 工程与命令行探针
docs/    本说明、隐私、贡献约定、许可证与平台说明
```

## 文档

- [隐私说明](PRIVACY.md)
- [贡献指南](CONTRIBUTING.md)
- [许可证](LICENSE) · [第三方来源与许可证](LICENSE-NOTICES.md)
- [iOS 说明](ios.md) · [macOS 说明](mac.md)
