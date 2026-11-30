import SwiftUI

struct OverviewPage: View {
    @ObservedObject var store: WorkbenchStore

    private var connected: Bool { !store.connectionEvents.isEmpty && store.motionActive }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ProbeTheme.s5) {
                Text("设备总览")
                    .font(ProbeTheme.title(26))
                    .foregroundStyle(ProbeTheme.text)

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s2) {
                        SectionTitle("当前设备", trailing: "公开 API 可见范围")
                        DeviceStatusRow(
                            name: "AirPods Pro 2",
                            detail: "通过 CMHeadphoneMotionManager 观察连接状态",
                            connected: connected
                        )
                        HStack {
                            Text("最近更新").font(ProbeTheme.caption()).foregroundStyle(ProbeTheme.textTertiary)
                            Spacer()
                            Text(store.battery.lastUpdate.map { Self.timeText($0) } ?? "尚未探测")
                                .font(ProbeTheme.mono(11)).foregroundStyle(ProbeTheme.textSecondary)
                        }
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: ProbeTheme.s4) {
                    BatteryGauge(title: "左耳电量", state: .unavailable(reason: "iOS/macOS 公开 API 不提供单耳电量"), source: .unavailable)
                    BatteryGauge(title: "右耳电量", state: .unavailable(reason: "iOS/macOS 公开 API 不提供单耳电量"), source: .unavailable)
                    BatteryGauge(title: "充电盒电量", state: .unavailable(reason: "system_profiler 实测无此字段"), source: .unavailable)
                }

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s3) {
                        SectionTitle("佩戴状态", trailing: "无公开 API")
                        EmptyStateView(
                            icon: "ear",
                            title: "无法读取佩戴状态",
                            message: "AirPods 的入耳/离耳状态需私有 AAP 协议。本项目刻意不引入私有协议；离耳只能从运动数据断流间接推断。",
                            source: .unavailable
                        )
                    }
                }

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s3) {
                        SectionTitle("实时状态")
                        SensorValueRow(label: "耳机连接", state: .value(connected ? "已连接" : "未连接"), source: .real)
                        SensorValueRow(label: "运动样本", state: .value("\(store.motionSamples)"), unit: "条", source: .real)
                        SensorValueRow(label: "采样率", state: .value(String(format: "%.0f", store.motionRate)), unit: "/s", source: .real)
                        SensorValueRow(label: "蓝牙状态", state: .value("系统已启用"), source: .experimental)
                    }
                }

                HStack(spacing: ProbeTheme.s3) {
                    Button {
                        Task { await store.probeBattery() }
                    } label: {
                        Label("刷新设备", systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ProbeTheme.accent)
                    .disabled(store.isProbingBattery)

                    Button {
                        if store.motionActive { store.stopMotion() } else { store.startMotion() }
                    } label: {
                        Label(store.motionActive ? "停止采集" : "开始采集", systemImage: store.motionActive ? "stop.fill" : "play.fill")
                    }
                    .buttonStyle(.bordered)
                    .tint(ProbeTheme.accent)
                }
            }
            .padding(ProbeTheme.s6)
        }
        .background(ProbeTheme.canvas)
    }

    private static func timeText(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: date)
    }
}
