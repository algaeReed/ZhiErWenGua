# macOS App

macOS 端与 iOS 同源，是「掷耳问卦」用户端 App（起卦 / 采集中 / 结果三态），右下角悬浮按钮进入调试与设置。另有 `MacProbe` 命令行探针用于读取系统蓝牙信息。

## App（推荐）

打开 `../mac/AirPodsWorkbench/AirPodsWorkbench.xcodeproj` 运行，要求 macOS 14+。工程由 `AirPodsWorkbench/project.yml` 生成。

顶部品牌行只显示「系统蓝牙设备名 + 连接状态」：连接状态以 `CMHeadphoneMotionManager` 的实时回调为真值，`system_profiler SPBluetoothDataType -json` 每 30 秒轮询兜底。macOS 没有公开的系统级蓝牙连接事件回调，因此断连最多 30 秒才发现。

`system_profiler` 位于 `/usr/sbin/`，其 JSON 字段没有公开契约，仅作实验性探测；左右耳电量、佩戴状态没有公开 API，App 不显示估算值。

## 命令行探针

```bash
cd ../mac/MacProbe
swift run MacProbe battery   # 读系统蓝牙信息
```

`motion` 子命令在裸命令行下会主动跳过：Swift 命令行工具调用 CoreMotion 会触发 macOS TCC 崩溃，运动采集请用 App。

## 技术边界

`CMHeadphoneMotionManager` 从 macOS 14 起是公开 API，Mac 和 iPhone 用同一套接口读耳机运动数据。本项目没有引入 IOBluetooth，也没有碰 AAP 私有协议；私有协议只在需要左右耳单独电量 / 佩戴状态时才值得考虑，而占卜程序不需要这些。
