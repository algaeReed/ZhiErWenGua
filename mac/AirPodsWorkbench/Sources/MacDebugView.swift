import SwiftUI

/// 调试页与主链路同源：直接取 MacTheme 的「金石纸墨」色板。
private enum DebugTheme {
    static let paper = MacTheme.paper
    static let wash = MacTheme.wash
    static let ink = MacTheme.ink
    static let muted = MacTheme.muted
    static let hairline = MacTheme.hairline
    static let gold = MacTheme.gold
}

private enum DebugTab: String, CaseIterable, Identifiable {
    case settings = "设置"
    case debug = "调试"
    var id: String { rawValue }
}

/// 规避本机 Xcode-beta 的 @State 宏异常：用 ObservableObject 承载 tab 选中项。
private final class DebugTabController: ObservableObject {
    @Published var tab: DebugTab = .settings
}

struct MacDebugView: View {
    @ObservedObject var store: MacDebugStore
    @ObservedObject private var noHeadphone = NoHeadphoneSettings.shared
    @ObservedObject private var impact = ImpactSettings.shared
    @ObservedObject private var sensitivity = ActionSensitivitySettings.shared
    @Environment(\.dismiss) private var dismiss
    @StateObject private var tabs = DebugTabController()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("调试 / 设置")
                        .font(.custom("Songti SC", size: 26).weight(.semibold))
                        .foregroundStyle(DebugTheme.ink)
                    Text("公开 API · 采集 · 日志 · 设置")
                        .font(.system(size: 11))
                        .foregroundStyle(DebugTheme.muted)
                }
                Spacer()
                Button("关闭") { dismiss() }
                    .font(.system(size: 12))
                    .foregroundStyle(DebugTheme.gold)
                    .buttonStyle(.plain)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(DebugTheme.wash, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    // sheet 原生支持 ESC 关闭；cancelAction 会给按钮套上系统蓝色焦点环，故不用。
            }

            Picker("", selection: $tabs.tab) {
                ForEach(DebugTab.allCases) { t in
                    Text(t.rawValue).tag(t)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 240)

            Divider()

            ScrollView {
                switch tabs.tab {
                case .settings: settingsContent
                case .debug: debugContent
                }
            }
        }
        .padding(24)
        .frame(minWidth: 620, minHeight: 520)
        .background(DebugTheme.paper)
        .tint(DebugTheme.gold)
    }

    // MARK: - 设置 tab

    private var settingsContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            debugCard {
                VStack(alignment: .leading, spacing: 10) {
                    sectionTitle("起卦来源", trailing: "设置")
                    Toggle(isOn: $noHeadphone.enabled) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("无耳机模式")
                                .font(.system(size: 12))
                                .foregroundStyle(DebugTheme.ink)
                            Text("开启后无需 AirPods 即可走完六步起卦；结果标记为模拟，不伪装成真实采集。")
                                .font(.system(size: 10))
                                .foregroundStyle(DebugTheme.muted)
                        }
                    }
                    .tint(DebugTheme.gold)
                    row("落地声", "已接入 · 起卦时启用")
                }
            }

            debugCard {
                VStack(alignment: .leading, spacing: 10) {
                    sectionTitle("落地声敏感度", trailing: "阈值")
                    Picker("", selection: $impact.level) {
                        ForEach(ImpactSensitivity.allCases) { level in
                            Text(level.shortLabel).tag(level)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Text(impact.level.hint)
                        .font(.system(size: 10))
                        .foregroundStyle(DebugTheme.muted)
                }
            }

            debugCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        sectionTitle("动作敏感度", trailing: "九项独立")
                        Button("重置") { sensitivity.resetAll() }
                            .font(.system(size: 10))
                            .foregroundStyle(DebugTheme.gold)
                            .buttonStyle(.plain)
                    }
                    Text("每项下方可单独开启实时调试：戴好 AirPods 做出该动作，命中会计入本项。改用对应档位后再测一次即可比较门槛。")
                        .font(.system(size: 10))
                        .foregroundStyle(DebugTheme.muted)

                    ForEach(EarbudAnimationCue.allCases) { cue in
                        sensitivityRow(cue)
                    }
                }
            }
        }
    }

    private func sensitivityRow(_ cue: EarbudAnimationCue) -> some View {
        let focused = store.focusedCueRaw == cue.rawValue
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(cue.action)
                    .font(.system(size: 12))
                    .foregroundStyle(DebugTheme.ink)
                Text(sensitivity.level(for: cue).detail)
                    .font(.system(size: 9))
                    .foregroundStyle(DebugTheme.muted)
                Spacer()
                Button {
                    store.toggleFocus(cue)
                } label: {
                    Label(focused ? "停止调试" : "调试此项",
                          systemImage: focused ? "stop.fill" : "waveform.path.ecg")
                        .font(.system(size: 10))
                }
                .buttonStyle(.plain)
                .foregroundStyle(focused ? DebugTheme.gold : DebugTheme.muted)
                .help(focused ? "停止调试「\(cue.action)」" : "单独调试「\(cue.action)」")
            }

            Picker("", selection: Binding(
                get: { sensitivity.level(for: cue) },
                set: { sensitivity.setLevel($0, for: cue) }
            )) {
                ForEach(ActionLevel.allCases) { level in
                    Text(level.label).tag(level)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if focused {
                debugStrip(for: cue)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func debugStrip(for cue: EarbudAnimationCue) -> some View {
        if MacDebugStore.hasIndependentModel(cue) {
            VStack(alignment: .leading, spacing: 4) {
                row("实时角速度峰值", String(format: "%.1f / %.1f / %.1f rad/s",
                                             store.peakX, store.peakY, store.peakZ))
                row("本项命中", "\(store.focusHits) 次")
                if !store.focusDetail.isEmpty {
                    Text(store.focusDetail)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(DebugTheme.gold)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Text("做出「\(cue.action)」动作时会计入本项；无命中请加大幅度或调灵敏。")
                    .font(.system(size: 9))
                    .foregroundStyle(DebugTheme.muted)
            }
            .padding(10)
            .background(DebugTheme.paper, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        } else {
            VStack(alignment: .leading, spacing: 4) {
                row("实时角速度峰值", String(format: "%.1f / %.1f / %.1f rad/s",
                                             store.peakX, store.peakY, store.peakZ))
                Text("「\(cue.action)」无独立轨迹模型，复用掷下算法、门槛独立。此条实时显示运动峰值供你对照调档，不会单独计数命中。")
                    .font(.system(size: 9))
                    .foregroundStyle(DebugTheme.muted)
            }
            .padding(10)
            .background(DebugTheme.paper, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }

    // MARK: - 调试 tab

    private var debugContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                metric("连接", store.connected ? "已连接" : "未连接")
                metric("运动服务", store.motionAvailable ? "可用" : "不可用")
                metric("样本", "\(store.samples)")
                metric("采样率", String(format: "%.0f/s", store.rate))
            }

            debugCard {
                VStack(alignment: .leading, spacing: 8) {
                    sectionTitle("公开 API 状态")
                    row("采集状态", store.motionActive ? "采集中" : "已停止")
                    row("最后摘要", store.summary.isEmpty ? "—" : store.summary)
                    row("连接事件", "\(store.events.count) 条")
                }
            }

            debugCard {
                VStack(alignment: .leading, spacing: 10) {
                    sectionTitle("运动轨迹检测", trailing: store.motionActive ? "检测中" : "未开始")
                    Text("戴好 AirPods 后开始检测，点头、摇头、侧倾、甩动、掷下会即时显示。阈值与正式起卦一致；单项调试请到「设置」tab。")
                        .font(.system(size: 10))
                        .foregroundStyle(DebugTheme.muted)

                    row("识别动作", store.detectedAction)
                    row("角速度峰值", String(format: "%.1f / %.1f / %.1f rad/s",
                                             store.peakX, store.peakY, store.peakZ))
                    row("掷下检测", store.lastToss)
                    if !store.detectedDetail.isEmpty {
                        Text(store.detectedDetail)
                            .font(.system(size: 10))
                            .foregroundStyle(DebugTheme.gold)
                    }
                    if !store.detectedHistory.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(store.detectedHistory.prefix(5)), id: \.self) { line in
                                Text(line)
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(DebugTheme.muted)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                    }
                }
            }

            HStack(spacing: 10) {
                Button {
                    store.motionActive ? store.stopMotion() : store.startMotion()
                } label: {
                    Label(store.motionActive ? "停止采集" : "开始采集",
                          systemImage: store.motionActive ? "stop.fill" : "play.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(DebugTheme.gold)

                Button {
                    store.markEvent()
                } label: {
                    Label("标记动作", systemImage: "flag")
                }
                .buttonStyle(.bordered)
                .disabled(!store.motionActive)

                Button {
                    store.refresh()
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)

                if !store.detectedHistory.isEmpty {
                    Button("清空记录") { store.clearDetections() }
                        .font(.system(size: 11))
                        .foregroundStyle(DebugTheme.gold)
                }
                Spacer()
            }

            debugCard {
                VStack(alignment: .leading, spacing: 8) {
                    sectionTitle("事件日志", trailing: "\(store.logLines.count) 条")
                    if store.logLines.isEmpty {
                        Text("暂无日志")
                            .font(.system(size: 12))
                            .foregroundStyle(DebugTheme.muted)
                    } else {
                        ForEach(Array(store.logLines.prefix(60).enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(DebugTheme.muted)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }
            }

            ShareLink(item: store.exportURL) {
                Label("导出调试日志", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.bordered)
        }
    }

    // MARK: - 通用组件

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(DebugTheme.muted)
            Text(value)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(DebugTheme.ink)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(DebugTheme.wash, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func sectionTitle(_ title: String, trailing: String = "") -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(DebugTheme.ink)
            Spacer()
            if !trailing.isEmpty {
                Text(trailing)
                    .font(.system(size: 10))
                    .foregroundStyle(DebugTheme.muted)
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12))
                .foregroundStyle(DebugTheme.muted)
            Spacer()
            Text(value)
                .font(.system(size: 12))
                .foregroundStyle(DebugTheme.ink)
                .lineLimit(2)
        }
    }

    private func debugCard<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DebugTheme.wash, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(DebugTheme.hairline, lineWidth: 1)
            )
    }
}
