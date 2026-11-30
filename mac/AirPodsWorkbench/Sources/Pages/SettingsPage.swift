import SwiftUI

struct SettingsPage: View {
    @ObservedObject var store: WorkbenchStore

    private var logDirectory: String {
        store.exportURL.deletingLastPathComponent().path
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ProbeTheme.s5) {
                Text("设置")
                    .font(ProbeTheme.title(26))
                    .foregroundStyle(ProbeTheme.text)

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s3) {
                        SectionTitle("数据保存位置")
                        HStack {
                            Text(logDirectory)
                                .font(ProbeTheme.mono(11))
                                .foregroundStyle(ProbeTheme.textSecondary)
                                .textSelection(.enabled)
                            Spacer()
                            Button("在 Finder 中显示") {
                                NSWorkspace.shared.activateFileViewerSelecting([store.exportURL])
                            }
                            .buttonStyle(.bordered)
                        }
                        Text("所有探针事件写入 workbench.jsonl，一行一条，不上传。")
                            .font(ProbeTheme.caption())
                            .foregroundStyle(ProbeTheme.textTertiary)
                    }
                }

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s3) {
                        SectionTitle("采集设置")
                        SensorValueRow(label: "耳机运动", state: .value(store.motionAvailable ? "可用" : "不可用"), source: .real)
                        SensorValueRow(label: "当前状态", state: .value(store.motionActive ? "采集中" : "已停止"), source: .real)
                        HStack {
                            Button("刷新状态") { store.reloadLogs() }
                                .buttonStyle(.bordered)
                            Spacer()
                        }
                    }
                }

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s3) {
                        SectionTitle("应用信息")
                        SensorValueRow(label: "名称", state: .value("AirPods Sensor Explorer"), source: .real)
                        SensorValueRow(label: "平台", state: .value("macOS 14+"), source: .real)
                        SensorValueRow(label: "协议", state: .unavailable(reason: "仅公开 API，不使用 AAP 私有协议"), source: .unavailable)
                        Text("结果用于硬件能力验证与自我反思，不构成决策依据。隐私说明见项目根目录 PRIVACY.md。")
                            .font(ProbeTheme.caption())
                            .foregroundStyle(ProbeTheme.textTertiary)
                    }
                }
            }
            .padding(ProbeTheme.s6)
        }
        .background(ProbeTheme.canvas)
    }
}
