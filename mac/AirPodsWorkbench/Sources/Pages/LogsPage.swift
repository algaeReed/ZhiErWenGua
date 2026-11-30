import SwiftUI

struct LogsPage: View {
    @ObservedObject var store: WorkbenchStore

    private var filtered: [LogListView.Entry] {
        guard let filter = store.logFilter else { return store.logEntries }
        return store.logEntries.filter { $0.source == filter }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ProbeTheme.s4) {
            HStack {
                Text("事件日志")
                    .font(ProbeTheme.title(26))
                    .foregroundStyle(ProbeTheme.text)
                Spacer()
                Picker("来源筛选", selection: $store.logFilter) {
                    Text("全部").tag(nil as DataSource?)
                    Text("真实").tag(DataSource.real as DataSource?)
                    Text("实验").tag(DataSource.experimental as DataSource?)
                    Text("不可用").tag(DataSource.unavailable as DataSource?)
                }
                .pickerStyle(.segmented)
                .frame(width: 300)

                Button {
                    store.reloadLogs()
                } label: {
                    Image(systemName: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.bordered)
            }

            ProbeCard {
                LogListView(filtered)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }

            HStack {
                Text("显示最近 \(filtered.count) 条 · 原始 JSONL 可导出后用脚本复算")
                    .font(ProbeTheme.caption())
                    .foregroundStyle(ProbeTheme.textTertiary)
                Spacer()
                ShareLink(item: store.exportURL) {
                    Label("导出", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(ProbeTheme.s6)
        .background(ProbeTheme.canvas)
    }
}
