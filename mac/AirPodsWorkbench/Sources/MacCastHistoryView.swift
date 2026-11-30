import SwiftUI

/// 规避本机 Xcode-beta 的 @State 宏异常：用 ObservableObject 承载列表选中项。
final class MacHistorySelection: ObservableObject {
    @Published var selectedID: UUID?
}

private let macCastDateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateStyle = .medium
    f.timeStyle = .short
    f.locale = Locale(identifier: "zh_CN")
    return f
}()

/// macOS 卜卦历史：左侧卦象列表，右侧卦象与采集曲线回放。
struct MacCastHistoryView: View {
    @ObservedObject var history: DivinationHistory
    @ObservedObject var sessions: CastSessionIndex
    @StateObject private var selection = MacHistorySelection()

    private var selectedRecord: CastRecord? {
        history.records.first { $0.id == selection.selectedID }
    }

    var body: some View {
        // 不用 NavigationSplitView：它会带系统分栏竖线与白色 detail 背景。
        // 改成同色 HStack，左右顶部对齐，中间用古金细线分隔，整页统一纸色。
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("卜卦历史")
                        .font(.custom("Songti SC", size: 22).weight(.semibold))
                        .foregroundStyle(MacTheme.ink)
                    Text("\(history.records.count) 卦 · 最近 20 场保留曲线")
                        .font(.system(size: 11))
                        .foregroundStyle(MacTheme.muted)
                }
                .padding(.horizontal, 16)
                .padding(.top, 28)
                // 固定标题区高度：右侧空状态用同样高度起排，两侧图标才能在同一水平线。
                .frame(height: 100, alignment: .top)

                if history.records.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 28))
                            .foregroundStyle(MacTheme.gold)
                        Text("还没有卜卦记录")
                            .font(.system(size: 13))
                            .foregroundStyle(MacTheme.ink)
                        Text("完成一次起卦后会出现在这里。")
                            .font(.system(size: 11))
                            .foregroundStyle(MacTheme.muted)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(history.records) { record in
                                HStack(spacing: 4) {
                                    Button {
                                        selection.selectedID = record.id
                                    } label: {
                                        row(record)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        delete(record)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 11))
                                            .foregroundStyle(MacTheme.muted)
                                            .frame(width: 22, height: 22)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .help("删除这一卦")
                                }
                                .padding(.leading, 16)
                                .padding(.trailing, 10)
                                .padding(.vertical, 8)
                                .background(
                                    selection.selectedID == record.id
                                        ? MacTheme.goldWash
                                        : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                                )
                            }
                        }
                    }
                }
            }
            .frame(width: 250)

            // 中间分割线：古金细线，上下留白与两侧标题对齐。
            Rectangle()
                .fill(MacTheme.gold.opacity(0.38))
                .frame(width: 1)
                .padding(.vertical, 20)

            Group {
                if let record = selectedRecord {
                    MacCastHistoryDetailView(
                        record: record,
                        snapshot: sessions.meta(for: record.id.uuidString)?.snapshot
                    )
                } else {
                    // 与左侧完全同构：等高标题占位 + 同距 VStack，
                    // 让书本图标和左侧时钟图标精确落在同一水平线上。
                    VStack(spacing: 12) {
                        Color.clear.frame(height: 100)
                        VStack(spacing: 10) {
                            Image(systemName: "book.closed")
                                .font(.system(size: 28))
                                .foregroundStyle(MacTheme.gold)
                            Text("选择一卦查看卦象与曲线")
                                .font(.system(size: 13))
                                .foregroundStyle(MacTheme.muted)
                            // 与左侧文案行数等高（不可见）：内容总高一致，居中后图标才精确对齐。
                            Text("完成一次起卦后会出现在这里。")
                                .font(.system(size: 11))
                                .opacity(0)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(MacTheme.paper)
        .onAppear {
            if selection.selectedID == nil { selection.selectedID = history.records.first?.id }
        }
    }

    private func delete(_ record: CastRecord) {
        withAnimation {
            if selection.selectedID == record.id {
                selection.selectedID = history.records.first { $0.id != record.id }?.id
            }
            history.delete(id: record.id)
            sessions.remove(recordID: record.id.uuidString)
        }
    }

    private func row(_ record: CastRecord) -> some View {
        let hex = record.hexagram
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text("第 \(hex.number) 卦 · \(hex.name)")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(MacTheme.ink)
                if sessions.meta(for: record.id.uuidString)?.snapshot != nil {
                    Circle().fill(MacTheme.gold).frame(width: 5, height: 5)
                }
            }
            Text(record.question)
                .font(.system(size: 11))
                .foregroundStyle(MacTheme.muted)
                .lineLimit(1)
            Text(macCastDateFormatter.string(from: record.date))
                .font(.system(size: 10))
                .foregroundStyle(MacTheme.faint)
        }
        .padding(.vertical, 3)
    }
}

private struct MacCastHistoryDetailView: View {
    let record: CastRecord
    let snapshot: ChartSnapshot?

    private var hex: Hexagram { record.hexagram }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(spacing: 10) {
                    MacHexagramView(lines: record.lines)
                        .frame(height: 130)
                    Text("第 \(hex.number) 卦 · \(hex.name)")
                        .font(.custom("Songti SC", size: 24).weight(.semibold))
                        .foregroundStyle(MacTheme.cinnabar)
                    Text(hex.pinyin)
                        .font(.system(size: 11))
                        .foregroundStyle(MacTheme.faint)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .background(MacTheme.paper)
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(MacTheme.gold.opacity(0.42), lineWidth: 1)
                )

                VStack(alignment: .leading, spacing: 8) {
                    sectionTitle("所问")
                    Text(record.question)
                        .font(.system(size: 14))
                        .foregroundStyle(MacTheme.ink)
                    Text("\(macCastDateFormatter.string(from: record.date)) · \(record.mode)")
                        .font(.system(size: 11))
                        .foregroundStyle(MacTheme.faint)
                }

                VStack(alignment: .leading, spacing: 8) {
                    sectionTitle("卦意")
                    Text(hex.meaning)
                        .font(.system(size: 14))
                        .foregroundStyle(MacTheme.ink)
                        .lineSpacing(4)
                }

                VStack(alignment: .leading, spacing: 6) {
                    sectionTitle("六步轨迹", trailing: "按操作先后")
                    ForEach(Array(record.executionEvidence.prefix(6).enumerated()), id: \.offset) { i, item in
                        HStack(spacing: 10) {
                            Text("\(i + 1)")
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(MacTheme.faint)
                                .frame(width: 14)
                            Text(item.label)
                                .font(.system(size: 12))
                                .foregroundStyle(MacTheme.inkSoft)
                            Spacer(minLength: 4)
                            Text(item.bit == 1 ? "阳" : "阴")
                                .font(.system(size: 12, weight: .semibold, design: .serif))
                                .foregroundStyle(item.bit == 1 ? MacTheme.cinnabar : MacTheme.gold)
                        }
                    }
                    if record.mode == CastMode.blend.rawValue {
                        Text("前 3 步定上卦（第 4～6 爻），后 3 步定下卦（第 1～3 爻）。")
                            .font(.system(size: 11))
                            .foregroundStyle(MacTheme.faint)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    sectionTitle("采集曲线", trailing: "可重播 / 倍速")
                    if let snapshot {
                        ReplayView(snapshot: snapshot)
                    } else {
                        Text("这一卦没有保存曲线快照（早期记录或数据已清理），仅保留卦象与六步轨迹。")
                            .font(.system(size: 12))
                            .foregroundStyle(MacTheme.muted)
                            .padding()
                            .background(MacTheme.wash, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(28)
        }
        .background(MacTheme.paper)
    }

    private func sectionTitle(_ title: String, trailing: String = "") -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(MacTheme.muted)
                .kerning(1)
            Rectangle().fill(MacTheme.hairline).frame(height: 0.5)
            if !trailing.isEmpty {
                Text(trailing)
                    .font(.system(size: 10))
                    .foregroundStyle(MacTheme.faint)
            }
        }
    }
}
