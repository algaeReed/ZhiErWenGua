import SwiftUI

private let castDateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateStyle = .medium
    f.timeStyle = .short
    f.locale = Locale(identifier: "zh_CN")
    return f
}()

/// 卜卦历史：卦象存 50 条，曲线快照存最近 20 场。
/// 列表只展示用户真正需要的信息：时间、所问、卦名与起卦方式。
struct CastHistoryView: View {
    @ObservedObject var history: DivinationHistory
    @ObservedObject var sessions: CastSessionIndex

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("卜卦历史")
                        .font(DivTheme.display(28))
                        .foregroundStyle(DivTheme.ink)
                    Text("共 \(history.records.count) 卦 · 点开可查看卦象与采集曲线回放")
                        .font(.system(size: 12))
                        .foregroundStyle(DivTheme.muted)
                }

                if history.records.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 30))
                            .foregroundStyle(DivTheme.gold)
                        Text("还没有卜卦记录")
                            .font(DivTheme.section())
                            .foregroundStyle(DivTheme.ink)
                        Text("完成一次起卦后，卦象与采集曲线会保存在这台设备上。")
                            .font(.system(size: 12))
                            .foregroundStyle(DivTheme.muted)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 48)
                    .background(DivTheme.wash, in: RoundedRectangle(cornerRadius: DivTheme.radiusLg, style: .continuous))
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(history.records) { record in
                            NavigationLink {
                                CastHistoryDetailView(
                                    record: record,
                                    snapshot: sessions.meta(for: record.id.uuidString)?.snapshot
                                )
                            } label: {
                                historyRow(record)
                            }
                            .buttonStyle(PressStyle())
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    history.delete(id: record.id)
                                    sessions.remove(recordID: record.id.uuidString)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                            }
                        }
                    }
                }

                Text("记录只保存在本机。卦象保留最近 50 条，曲线快照保留最近 20 场；旧卦象仍可查看，但可能没有曲线。")
                    .font(.system(size: 11))
                    .foregroundStyle(DivTheme.faint)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(DivTheme.paper)
        .navigationTitle("卜卦历史")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func historyRow(_ record: CastRecord) -> some View {
        let hex = record.hexagram
        let hasCurve = sessions.meta(for: record.id.uuidString)?.snapshot != nil
        return HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(DivTheme.cinnabar.opacity(0.75), lineWidth: 1)
                Text("卜")
                    .font(.custom("Songti SC", size: 13))
                    .foregroundStyle(DivTheme.cinnabar)
            }
            .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Text("第 \(hex.number) 卦 · \(hex.name)")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(DivTheme.ink)
                    if hasCurve {
                        Text("有曲线")
                            .font(.system(size: 10))
                            .foregroundStyle(DivTheme.gold)
                    }
                }
                Text(record.question)
                    .font(.system(size: 12))
                    .foregroundStyle(DivTheme.inkSoft)
                    .lineLimit(1)
                Text("\(castDateFormatter.string(from: record.date)) · \(record.mode)")
                    .font(.system(size: 11))
                    .foregroundStyle(DivTheme.faint)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.system(size: 12))
                .foregroundStyle(DivTheme.faint)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(DivTheme.wash, in: RoundedRectangle(cornerRadius: DivTheme.radiusMd, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DivTheme.radiusMd, style: .continuous)
                .stroke(DivTheme.hairline, lineWidth: 0.5)
        )
    }
}

/// 历史详情：与结果页共用同一套卦象正文，并接上可重播、可倍速的采集曲线。
struct CastHistoryDetailView: View {
    let record: CastRecord
    let snapshot: ChartSnapshot?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                CastRecordDetailBody(record: record, snapshot: snapshot)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(DivTheme.paper)
        .navigationTitle("历史卦象")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// 结果页与历史页共用的卦象正文。回放组件在最后，方便看完卦辞再看采集过程。
struct CastRecordDetailBody: View {
    let record: CastRecord
    let snapshot: ChartSnapshot?

    private var hex: Hexagram { record.hexagram }

    private func lineName(_ i: Int) -> String {
        ["初爻", "二爻", "三爻", "四爻", "五爻", "上爻"][i]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            // 卦象主区：纸白底 + 金细边，朱砂卦名
            VStack(spacing: 12) {
                HexagramView(lines: record.lines)
                    .frame(height: 140)

                Text("第 \(hex.number) 卦 · \(hex.name)")
                    .font(DivTheme.display(26))
                    .foregroundStyle(DivTheme.cinnabar)
                Text(hex.pinyin)
                    .font(.system(size: 12))
                    .foregroundStyle(DivTheme.faint)
                Text("上卦 \(Hexagram.trigramName(Array(record.lines[3...]))) · 下卦 \(Hexagram.trigramName(Array(record.lines[0...2])))")
                    .font(.system(size: 12))
                    .foregroundStyle(DivTheme.muted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
            .background(DivTheme.paper)
            .overlay(
                RoundedRectangle(cornerRadius: DivTheme.radiusLg, style: .continuous)
                    .stroke(DivTheme.gold.opacity(0.42), lineWidth: 1)
            )

            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "卦意")
                Text(hex.meaning)
                    .font(.system(size: 15))
                    .foregroundStyle(DivTheme.ink)
                    .lineSpacing(5)
            }

            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "卦辞 · 六爻")
                Text("「\(hex.detail.oracle)」")
                    .font(.system(size: 14, weight: .medium, design: .serif))
                    .foregroundStyle(DivTheme.ink)
                Text(hex.detail.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(DivTheme.muted)
                    .lineSpacing(4)

                Rectangle().fill(DivTheme.hairline).frame(height: 0.5)

                ForEach(0..<6, id: \.self) { i in
                    HStack(alignment: .top, spacing: 10) {
                        Text(lineName(i))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(record.lines[i] == 1 ? DivTheme.cinnabar : DivTheme.gold)
                            .frame(width: 34, alignment: .leading)
                        Text(hex.detail.lines[i])
                            .font(.system(size: 13))
                            .foregroundStyle(DivTheme.inkSoft)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 3)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "所问")
                Text(record.question)
                    .font(.system(size: 14))
                    .foregroundStyle(DivTheme.ink)
            }

            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "六步轨迹", trailing: "按操作先后")
                ForEach(Array(record.executionEvidence.prefix(6).enumerated()), id: \.offset) { i, item in
                    HStack(spacing: 10) {
                        Text("\(i + 1)")
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(DivTheme.faint)
                            .frame(width: 14)
                        Text(item.label)
                            .font(.system(size: 12))
                            .foregroundStyle(DivTheme.inkSoft)
                        Spacer(minLength: 4)
                        Text(item.bit == 1 ? "阳" : "阴")
                            .font(.system(size: 12, weight: .medium, design: .serif))
                            .foregroundStyle(item.bit == 1 ? DivTheme.cinnabar : DivTheme.gold)
                    }
                }
                if record.mode == CastMode.blend.rawValue {
                    Text("前 3 步定上卦（第 4～6 爻），后 3 步定下卦（第 1～3 爻）。")
                        .font(.system(size: 11))
                        .foregroundStyle(DivTheme.faint)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                SectionHeader(title: "采集曲线", trailing: "可重播 / 倍速")
                if let snapshot {
                    ReplayView(snapshot: snapshot)
                } else {
                    Text("这一卦没有保存曲线快照（早期记录或数据已清理），仅保留卦象与六步轨迹。")
                        .font(.system(size: 12))
                        .foregroundStyle(DivTheme.muted)
                        .padding()
                        .background(DivTheme.wash, in: RoundedRectangle(cornerRadius: DivTheme.radiusMd, style: .continuous))
                }
            }
        }
    }
}
