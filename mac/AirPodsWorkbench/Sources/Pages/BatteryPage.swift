import SwiftUI

struct BatteryPage: View {
    @ObservedObject var store: WorkbenchStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ProbeTheme.s5) {
                Text("电量监控")
                    .font(ProbeTheme.title(26))
                    .foregroundStyle(ProbeTheme.text)

                HStack {
                    Button {
                        Task { await store.probeBattery() }
                    } label: {
                        Label(store.isProbingBattery ? "读取中…" : "重新读取系统蓝牙信息",
                              systemImage: "arrow.triangle.2.circlepath")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ProbeTheme.accent)
                    .disabled(store.isProbingBattery)

                    if let t = store.battery.lastUpdate {
                        Text("更新于 \(Self.timeText(t))")
                            .font(ProbeTheme.caption())
                            .foregroundStyle(ProbeTheme.textTertiary)
                    }
                    Spacer()
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: ProbeTheme.s4) {
                    BatteryGauge(title: "左耳", state: .unavailable(reason: "无公开 API"), source: .unavailable)
                    BatteryGauge(title: "右耳", state: .unavailable(reason: "无公开 API"), source: .unavailable)
                    BatteryGauge(title: "充电盒", state: .unavailable(reason: "无公开 API"), source: .unavailable)
                }

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s3) {
                        SectionTitle("system_profiler 探测结果",
                                     trailing: store.battery.rawAvailable ? "\(store.battery.rawHits.count) 个候选字段" : "无候选字段")

                        if store.isProbingBattery {
                            LoadingView("正在读取系统蓝牙信息…")
                        } else if store.battery.lastUpdate == nil {
                            EmptyStateView(icon: "battery.50", title: "尚未探测",
                                           message: "点击「重新读取系统蓝牙信息」开始。原始输出会保留，便于人工核对字段。",
                                           source: .experimental)
                        } else if store.battery.rawAvailable {
                            ForEach(store.battery.rawHits.prefix(20), id: \.path) { hit in
                                HStack(alignment: .top) {
                                    Text(hit.path).font(ProbeTheme.mono(11)).foregroundStyle(ProbeTheme.textSecondary)
                                    Spacer()
                                    Text(hit.value).font(ProbeTheme.mono(11)).foregroundStyle(ProbeTheme.text)
                                        .lineLimit(1)
                                }
                                .padding(.vertical, 4)
                            }
                        } else {
                            ErrorBanner(store.battery.errorMessage ?? "未找到电量字段")
                        }
                    }
                }

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s3) {
                        SectionTitle("数据说明")
                        Text("macOS 各版本的 system_profiler 字段结构差异很大，找到的字段仅作为实验线索，不等于经过验证的电量百分比。原始 JSON 已写入日志目录，可人工核对。")
                            .font(ProbeTheme.body())
                            .foregroundStyle(ProbeTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        SourceTag(source: .experimental)
                    }
                }
            }
            .padding(ProbeTheme.s6)
        }
        .background(ProbeTheme.canvas)
    }

    private static func timeText(_ date: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f.string(from: date)
    }
}
