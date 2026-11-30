import SwiftUI

struct ExperimentsPage: View {
    @ObservedObject var store: WorkbenchStore

    private var elapsed: String {
        guard let start = store.experimentStart else { return "—" }
        return "\(Int(Date().timeIntervalSince(start))) 秒"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ProbeTheme.s5) {
                Text("实验工作台")
                    .font(ProbeTheme.title(26))
                    .foregroundStyle(ProbeTheme.text)

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s4) {
                        SectionTitle("采集控制")
                        TextField("实验名称", text: $store.experimentName)
                            .textFieldStyle(.roundedBorder)
                            .disabled(store.experimentRunning)

                        HStack(spacing: ProbeTheme.s3) {
                            Button {
                                store.experimentRunning ? store.stopExperiment() : store.startExperiment()
                            } label: {
                                Label(store.experimentRunning ? "停止采集" : "开始采集",
                                      systemImage: store.experimentRunning ? "stop.fill" : "record.circle")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(store.experimentRunning ? ProbeTheme.error : ProbeTheme.accent)

                            if store.experimentRunning {
                                StatusBadge(text: "采集中 \(elapsed)", tone: .error)
                            } else {
                                StatusBadge(text: "空闲", tone: .neutral)
                            }
                            Spacer()
                        }

                        if store.experimentRunning {
                            LoadingView("正在记录运动样本…")
                        }
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: ProbeTheme.s4) {
                    ProbeCard {
                        VStack(alignment: .leading, spacing: ProbeTheme.s2) {
                            SectionTitle("采集时长")
                            Text(elapsed).font(ProbeTheme.mono(28)).foregroundStyle(ProbeTheme.text)
                        }
                    }
                    ProbeCard {
                        VStack(alignment: .leading, spacing: ProbeTheme.s2) {
                            SectionTitle("运动样本")
                            Text("\(store.motionSamples)").font(ProbeTheme.mono(28)).foregroundStyle(ProbeTheme.text)
                        }
                    }
                }

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s3) {
                        SectionTitle("数据记录", trailing: "\(store.experimentRecords.count) 条")
                        if store.experimentRecords.isEmpty {
                            EmptyStateView(icon: "flask", title: "暂无记录",
                                           message: "开始一次采集后，进度会记录在这里；原始数据写入 JSONL。",
                                           source: .experimental)
                        } else {
                            ForEach(store.experimentRecords.suffix(10), id: \.self) { record in
                                HStack {
                                    Text(record).font(ProbeTheme.mono(11)).foregroundStyle(ProbeTheme.textSecondary)
                                    Spacer()
                                }
                            }
                        }
                    }
                }

                HStack {
                    ShareLink(item: store.exportURL) {
                        Label("导出 JSONL 日志", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.bordered)
                    Spacer()
                }
            }
            .padding(ProbeTheme.s6)
        }
        .background(ProbeTheme.canvas)
    }
}
