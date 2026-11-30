import SwiftUI

struct SensorsPage: View {
    @ObservedObject var store: WorkbenchStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ProbeTheme.s5) {
                Text("传感器监控")
                    .font(ProbeTheme.title(26))
                    .foregroundStyle(ProbeTheme.text)

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s3) {
                        SectionTitle("可用能力", trailing: "公开 API")
                        SensorValueRow(label: "耳机运动服务", state: .value(store.motionAvailable ? "可用" : "不可用"), source: .real)
                        SensorValueRow(label: "采样状态", state: .value(store.motionActive ? "采集中" : "已停止"), source: .real)
                        SensorValueRow(label: "累计样本", state: .value("\(store.motionSamples)"), unit: "条", source: .real)
                        SensorValueRow(label: "估算采样率", state: .value(String(format: "%.0f", store.motionRate)), unit: "/s", source: .real)
                        SensorValueRow(label: "手机加速度", state: .unavailable(reason: "macOS 不提供 CMMotionManager"), source: .unavailable)
                        SensorValueRow(label: "佩戴状态", state: .unavailable(reason: "需私有协议"), source: .unavailable)
                    }
                }

                SensorChartCard(title: "耳机运动 · 实时状态", source: .real) {
                    if store.motionActive {
                        VStack(spacing: ProbeTheme.s2) {
                            HStack {
                                Text(store.motionSummary)
                                    .font(ProbeTheme.mono(12))
                                    .foregroundStyle(ProbeTheme.text)
                                Spacer()
                            }
                            ProgressView(value: min(Double(store.motionSamples % 200), 200), total: 200)
                                .tint(ProbeTheme.accent)
                            Text("原始角速度/加速度采样已写入 JSONL，可在事件日志页导出后绘制完整曲线。")
                                .font(ProbeTheme.caption(10))
                                .foregroundStyle(ProbeTheme.textTertiary)
                        }
                    } else {
                        EmptyStateView(icon: "waveform", title: "无实时数据",
                                       message: "点击下方「开始运动采集」后，这里显示采样状态；完整曲线在导出的 JSONL 中。",
                                       source: .real)
                    }
                }

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s3) {
                        SectionTitle("连接事件")
                        if store.connectionEvents.isEmpty {
                            EmptyStateView(icon: "link", title: "暂无连接事件",
                                           message: "佩戴 AirPods Pro 2 并启动采集后，连接/断开事件会显示在这里。",
                                           source: .real)
                        } else {
                            ForEach(store.connectionEvents.suffix(8), id: \.self) { event in
                                HStack {
                                    Circle().fill(ProbeTheme.accent).frame(width: 5, height: 5)
                                    Text(event).font(ProbeTheme.mono(11)).foregroundStyle(ProbeTheme.textSecondary)
                                    Spacer()
                                }
                            }
                        }
                    }
                }

                HStack(spacing: ProbeTheme.s3) {
                    Button {
                        if store.motionActive { store.stopMotion() } else { store.startMotion() }
                    } label: {
                        Label(store.motionActive ? "停止采集" : "开始运动采集",
                              systemImage: store.motionActive ? "stop.fill" : "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ProbeTheme.accent)

                    Button("标记当前动作") { store.markEvent("manual_mark") }
                        .buttonStyle(.bordered)
                        .disabled(!store.motionActive)
                }
            }
            .padding(ProbeTheme.s6)
        }
        .background(ProbeTheme.canvas)
    }
}
