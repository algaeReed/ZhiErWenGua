import SwiftUI
import Combine

/// 规避本机 Xcode-beta 的 @State 宏异常。
final class MacDebugSheetController: ObservableObject {
    @Published var showDebug = false
    @Published var showHistory = false
}

/// macOS 与 iOS 同源：碑林「金石纸墨」
enum MacTheme {
    static let paper = dynamic(light: "#FAF7F2", dark: "#161310")
    static let wash = dynamic(light: "#F3EDE4", dark: "#211C17")
    static let ink = dynamic(light: "#3E2F1F", dark: "#ECE2D0")
    static let inkSoft = dynamic(light: "#6E5E4B", dark: "#C7BBA8")
    static let muted = dynamic(light: "#9B8B7A", dark: "#A3937C")
    static let faint = dynamic(light: "#B7A995", dark: "#81796C")
    static let hairline = dynamic(light: "#EAE2D7", dark: "#2E2820")
    static let gold = dynamic(light: "#8A6C4F", dark: "#C9A06B")
    static let goldBright = dynamic(light: "#9B7954", dark: "#D9BD83")
    static let goldWash = gold.opacity(0.10)
    static let cinnabar = dynamic(light: "#9E4638", dark: "#C46A56")
    static let revealInk = Color(nsColor: NSColor(hex: "#161310"))
    static let revealPanel = Color(nsColor: NSColor(hex: "#211C17"))

    private static func dynamic(light: String, dark: String) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(hex: dark)
                : NSColor(hex: light)
        })
    }
}

private extension NSColor {
    convenience init(hex: String) {
        let raw = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        let value = UInt32(raw, radix: 16) ?? 0
        self.init(
            calibratedRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }
}

private extension CastMode {
    var symbol: String {
        switch self {
        case .wear: return "moon.stars"
        case .toss: return "dice"
        case .blend: return "arrow.triangle.merge"
        }
    }
}

@MainActor
final class MacQuickQuestionController: ObservableObject {
    @Published var index = 0

    var questions: [String] { QuickQuestionBank.groups[index % QuickQuestionBank.groups.count] }

    func refresh() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
            index = (index + 1) % QuickQuestionBank.groups.count
        }
    }
}

/// macOS 用户端：只有起卦、采集中、结果三态。
struct MacDivinationView: View {
    @ObservedObject var store: MacDivinationStore
    @StateObject private var debugStore = MacDebugStore()
    @StateObject private var sheet = MacDebugSheetController()

    var body: some View {
        ZStack {
            MacTheme.paper.ignoresSafeArea()

            VStack(spacing: 0) {
                header
                Divider()
                Group {
                    switch store.phase {
                    case .setup:
                        MacSetupView(store: store)
                    case .casting:
                        MacCastingView(store: store)
                    case .result:
                        if let record = store.result {
                            MacResultView(record: record, store: store)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            // 历史：遮罩式弹窗。macOS 系统 sheet 无法点击外部关闭，改用遮罩 + 点击空白关闭。
            if sheet.showHistory {
                ZStack {
                    MacTheme.ink.opacity(0.32)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture { sheet.showHistory = false }
                    MacCastHistoryView(history: store.history, sessions: store.sessions)
                        .frame(width: 720, height: 560)
                        .background(MacTheme.paper)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .stroke(MacTheme.gold.opacity(0.45), lineWidth: 1)
                        )
                        .shadow(color: MacTheme.ink.opacity(0.22), radius: 20, y: 8)
                        .onExitCommand { sheet.showHistory = false }

                    // Esc 关闭：keyboardShortcut 注册到 window 级，无需焦点即可响应。
                    Button { sheet.showHistory = false } label: { Color.clear }
                        .keyboardShortcut(.cancelAction)
                        .frame(width: 0, height: 0)
                        .opacity(0.001)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
                .animation(.easeOut(duration: 0.18), value: sheet.showHistory)
            }
        }
        .sheet(item: Binding(
            get: { store.revealRecord },
            set: { store.revealRecord = $0 }
        )) { record in
            MacRevealView(record: record) { store.revealRecord = nil }
        }
        .overlay(alignment: .bottomTrailing) {
            Button {
                sheet.showDebug = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .renderingMode(.template)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(MacTheme.gold)
                    .frame(width: 36, height: 36)
                    .background(MacTheme.paper.opacity(0.92), in: Circle())
                    .overlay(
                        Circle()
                            .stroke(MacTheme.gold.opacity(0.55), lineWidth: 1)
                    )
                    .shadow(color: MacTheme.ink.opacity(0.12), radius: 6, y: 2)
            }
            .buttonStyle(.plain)
            .focusable(false)
            .padding(20)
            .help("调试")
        }
        .sheet(
            isPresented: Binding(
                get: { sheet.showDebug },
                set: { sheet.showDebug = $0 }
            )
        ) {
            // 尺寸只由 MacDebugView 自身的 frame 决定：外层再套 frame 会用较小值
            // 作为 sheet 实际宽度，导致内层内容左右被裁掉一截。
            MacDebugView(store: debugStore)
        }
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                Text("掷耳问卦")
                    .font(.custom("Songti SC", size: 30).weight(.semibold))
                    .foregroundStyle(MacTheme.ink)
                Text("以耳为筊 · 以动成卦")
                    .font(.system(size: 12))
                    .foregroundStyle(MacTheme.muted)
            }
            Spacer()
            MacDeviceStatusBadge(store: store)
            HStack(spacing: 12) {
                Button {
                    sheet.showHistory = true
                } label: {
                    Image(systemName: "book.closed")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(MacTheme.gold)
                        .frame(width: 28, height: 28)
                        .background(MacTheme.paper.opacity(0.9), in: Circle())
                        .overlay(
                            Circle()
                                .stroke(MacTheme.gold.opacity(0.5), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
                .focusable(false)
                .help("卜卦历史")

                ZStack {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .stroke(MacTheme.cinnabar.opacity(0.85), lineWidth: 1.2)
                        .frame(width: 30, height: 30)
                    Text("卜")
                        .font(.system(size: 17, weight: .medium, design: .serif))
                        .foregroundStyle(MacTheme.cinnabar)
                }
            }
        }
        .padding(.horizontal, 32)
        .padding(.top, 22)
        .padding(.bottom, 14)
    }
}

/// macOS 品牌头右侧的紧凑设备状态：名字 + 连接状态，嵌进标题行不单独占地方。
private struct MacDeviceStatusBadge: View {
    @ObservedObject var store: MacDivinationStore

    private var connected: Bool { store.deviceConnected }

    private var deviceName: String {
        let info = store.deviceInfo
        let system = store.systemBattery
        if !system.deviceName.isEmpty { return system.deviceName }
        if info.fromBroadcast && info.modelName != "未知型号" { return info.modelName }
        return "耳机待识别"
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(connected ? MacTheme.cinnabar : MacTheme.faint)
                .frame(width: 5, height: 5)
            Text(connected ? "已连接" : "未连接")
                .font(.system(size: 11))
                .foregroundStyle(connected ? MacTheme.cinnabar : MacTheme.faint)
            Text(deviceName)
                .font(.system(size: 11))
                .foregroundStyle(MacTheme.muted)
                .lineLimit(1)
        }
    }
}

// MARK: - 起卦页

private struct MacSetupView: View {
    @ObservedObject var store: MacDivinationStore
    @StateObject private var questions = MacQuickQuestionController()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 10) {
                    sectionTitle("心中所问", trailing: "可留空")
                    TextField("写下所问之事，或留空以心念起卦", text: $store.question)
                        .textFieldStyle(.plain)
                        .font(.system(size: 15))
                        .foregroundStyle(MacTheme.ink)
                        .padding(.vertical, 10)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(MacTheme.hairline).frame(height: 0.5)
                        }
                    Text("不必写出来也可以，留空则以「心中所问」起卦。")
                        .font(.system(size: 12))
                        .foregroundStyle(MacTheme.faint)

                    HStack {
                        Text("快捷提问")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(MacTheme.muted)
                            .kerning(1)
                        Spacer()
                        Button {
                            questions.refresh()
                        } label: {
                            Label("换一批", systemImage: "arrow.clockwise")
                                .font(.system(size: 11))
                                .foregroundStyle(MacTheme.gold)
                        }
                        .buttonStyle(.plain)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(questions.questions, id: \.self) { question in
                                Button {
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                                        store.question = question
                                    }
                                } label: {
                                    Text(question)
                                        .font(.system(size: 12))
                                        .foregroundStyle(MacTheme.inkSoft)
                                        .lineLimit(1)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 6)
                                        .background(
                                            Capsule()
                                                .stroke(MacTheme.gold.opacity(0.32), lineWidth: 1)
                                        )
                                        .background(MacTheme.wash.opacity(0.55), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    sectionTitle("起卦方式", trailing: "三择其一")
                    ForEach(CastMode.allCases) { mode in
                        modeRow(mode)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        store.start()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles")
                            Text("开始起卦").kerning(1)
                        }
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(MacTheme.paper)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(MacTheme.ink, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    if !store.notice.isEmpty {
                        Text(store.notice)
                            .font(.system(size: 12))
                            .foregroundStyle(MacTheme.cinnabar)
                    }
                }

                Text("请佩戴支持运动数据的 AirPods；当前验证设备为 AirPods Pro 2。六步动作与落地声共同成卦，只在本机计算，不录音不上传；结果用于自我反思与娱乐，不构成决策依据。")
                    .font(.system(size: 11))
                    .foregroundStyle(MacTheme.faint)
            }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(32)
        }
    }

    private func sectionTitle(_ title: String, trailing: String) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(MacTheme.muted)
                .kerning(1)
            Rectangle().fill(MacTheme.hairline).frame(height: 0.5)
            Text(trailing)
                .font(.system(size: 11))
                .foregroundStyle(MacTheme.faint)
        }
    }

    private func modeRow(_ mode: CastMode) -> some View {
        let selected = store.mode == mode
        return Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { store.mode = mode } } label: {
            HStack(spacing: 14) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(selected ? MacTheme.gold : MacTheme.faint)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 3) {
                    Text(mode.rawValue)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(MacTheme.ink)
                    Text(mode.subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(MacTheme.muted)
                }
                Spacer()
                Circle()
                    .fill(selected ? MacTheme.gold : MacTheme.hairline)
                    .frame(width: 7, height: 7)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(selected ? MacTheme.goldWash : Color.clear)
            )
            .overlay(alignment: .leading) {
                if selected {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(MacTheme.gold)
                        .frame(width: 3, height: 34)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 采集中

private struct MacCastingView: View {
    @ObservedObject var store: MacDivinationStore

    private var total: Int { store.mode.gestureCount + store.mode.tossCount }
    private var done: Int {
        store.mode == .blend && store.stage == .throwSound
            ? store.mode.gestureCount + store.step : store.step
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                    .tint(MacTheme.gold)

                HStack {
                    Text(stageTitle)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(MacTheme.muted)
                        .kerning(1)
                    Spacer()
                    Text("\(done) / \(total)")
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(MacTheme.faint)
                }

                macCastingAnimation

                VStack(spacing: 10) {
                    Text(instruction)
                        .font(.system(size: 28, weight: .semibold, design: .serif))
                        .foregroundStyle(MacTheme.ink)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 58)
                    Text(store.liveHint)
                        .font(.system(size: 14))
                        .foregroundStyle(MacTheme.muted)
                        .multilineTextAlignment(.center)
                    if !store.notice.isEmpty {
                        Text(store.notice)
                            .font(.system(size: 12))
                            .foregroundStyle(MacTheme.cinnabar)
                            .multilineTextAlignment(.center)
                    }
                    if store.tossTimedOut {
                        Button { store.retryToss() } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.clockwise")
                                Text("重扔一次")
                            }
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(MacTheme.gold)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 7)
                            .background(MacTheme.gold.opacity(0.12), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 22)
                .padding(.horizontal, 16)
                .background(MacTheme.wash, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(alignment: .top) {
                    Rectangle().fill(MacTheme.gold.opacity(0.7)).frame(width: 44, height: 2)
                }

                macLiveHexagram(store.collectedLines)

                Button("取消") { store.cancel() }
                    .font(.system(size: 13))
                    .foregroundStyle(MacTheme.muted)
                    .buttonStyle(.plain)
            }
            .frame(maxWidth: 560)
            .padding(32)
        }
    }

    /// macOS 用同一套动作提示，但以 SF Symbol 做轻量姿态动画，不引入 SceneKit。
    private var macCastingAnimation: some View {
        let cue = store.stepGuide.cue
        return ZStack {
            MacTheme.revealInk
            ZStack {
                Circle()
                    .stroke(MacTheme.gold.opacity(0.22), lineWidth: 1)
                    .frame(width: 118, height: 118)
                Image(systemName: "airpodspro")
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(MacTheme.gold)
                    .rotationEffect(.degrees(Double(cue.rotation.x * 60)))
                    .rotation3DEffect(.degrees(Double(cue.rotation.y * 60)), axis: (x: 0, y: 1, z: 0))
                    .rotationEffect(.degrees(Double(cue.rotation.z * 60)))
                    .offset(y: CGFloat(-cue.earLift) * 7)
            }
            VStack {
                HStack {
                    Text("第 \(min(done + 1, total)) / \(total) 步")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(MacTheme.gold.opacity(0.65))
                        .kerning(1)
                    Spacer()
                    Text(cue.action)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(MacTheme.gold)
                }
                Spacer()
                Text(cue.caption)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .kerning(1)
            }
            .padding(14)
        }
        .frame(height: 168)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(MacTheme.gold.opacity(0.30), lineWidth: 1)
        )
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: cue)
    }

    private var stageTitle: String {
        switch store.stage {
        case .gesture: return store.mode == .blend ? "上卦 · 静心摇卦" : "静心摇卦"
        case .throwSound: return store.mode == .blend ? "下卦 · 掷耳问卦" : "掷耳问卦"
        case .none: return "起卦中"
        }
    }

    private var instruction: String {
        switch store.stage {
        case .gesture, .throwSound: return "请做：\(store.stepGuide.action)"
        case .none: return "准备中…"
        }
    }
}

// MARK: - 结果页

private struct MacResultView: View {
    let record: CastRecord
    @ObservedObject var store: MacDivinationStore

    private var hex: Hexagram { record.hexagram }
    private func lineName(_ i: Int) -> String {
        ["初爻", "二爻", "三爻", "四爻", "五爻", "上爻"][i]
    }

    var body: some View {
        VStack(spacing: 0) {
            // 返回按钮固定在顶部，不随卦文滚动；始终可点，避免滚到长文底部后找不到出口。
            HStack {
                Button {
                    store.backFromResult()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left")
                        Text("返回起卦页")
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(MacTheme.gold)
                }
                .buttonStyle(.plain)
                Spacer()
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 10)
            .background(MacTheme.paper)

            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                VStack(spacing: 12) {
                    MacHexagramView(lines: record.lines)
                        .frame(height: 140)
                    Text("第 \(hex.number) 卦 · \(hex.name)")
                        .font(.system(size: 26, weight: .semibold, design: .serif))
                        .foregroundStyle(MacTheme.cinnabar)
                    Text(hex.pinyin)
                        .font(.system(size: 12))
                        .foregroundStyle(MacTheme.faint)
                    Text("上卦 \(Hexagram.trigramName(Array(record.lines[3...]))) · 下卦 \(Hexagram.trigramName(Array(record.lines[0...2])))")
                        .font(.system(size: 12))
                        .foregroundStyle(MacTheme.muted)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .background(MacTheme.paper)
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(MacTheme.gold.opacity(0.42), lineWidth: 1)
                )

                VStack(alignment: .leading, spacing: 8) {
                    sectionTitle("卦意", trailing: "")
                    Text(hex.meaning)
                        .font(.system(size: 15))
                        .foregroundStyle(MacTheme.ink)
                        .lineSpacing(5)
                }

                VStack(alignment: .leading, spacing: 10) {
                    sectionTitle("卦辞 · 六爻", trailing: "")
                    Text("「\(hex.detail.oracle)」")
                        .font(.system(size: 14, weight: .medium, design: .serif))
                        .foregroundStyle(MacTheme.ink)
                    Text(hex.detail.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(MacTheme.muted)
                        .lineSpacing(4)
                    Rectangle().fill(MacTheme.hairline).frame(height: 0.5)
                    ForEach(0..<6, id: \.self) { i in
                        HStack(alignment: .top, spacing: 10) {
                            Text(lineName(i))
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(record.lines[i] == 1 ? MacTheme.cinnabar : MacTheme.gold)
                                .frame(width: 34, alignment: .leading)
                            Text(hex.detail.lines[i])
                                .font(.system(size: 13))
                                .foregroundStyle(MacTheme.ink)
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 3)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    sectionTitle("所问", trailing: "")
                    Text(record.question)
                        .font(.system(size: 14))
                        .foregroundStyle(MacTheme.ink)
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
                    // 揭晓动画还在 sheet 上时不挂载回放，避免曲线在弹窗背后先播完。
                    if let snapshot = store.revealRecord == nil ? store.currentSession?.snapshot : nil {
                        ReplayView(snapshot: snapshot)
                    } else {
                        Text("这一卦没有保存曲线快照，仅保留卦象与六步轨迹。")
                            .font(.system(size: 12))
                            .foregroundStyle(MacTheme.muted)
                            .padding()
                            .background(MacTheme.wash, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }

                Button {
                    store.restart()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                        Text("再问一卦").kerning(1)
                    }
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(MacTheme.paper)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(MacTheme.ink, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                }
            .frame(maxWidth: 640, alignment: .leading)
            .padding(32)
            }
        }
    }

    private func sectionTitle(_ title: String, trailing: String) -> some View {
        HStack(spacing: 10) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(MacTheme.muted)
                .kerning(1)
            Rectangle().fill(MacTheme.hairline).frame(height: 0.5)
            if !trailing.isEmpty {
                Text(trailing).font(.system(size: 11)).foregroundStyle(MacTheme.faint)
            }
        }
    }
}

// MARK: - 揭晓动画

@MainActor
final class MacRevealController: ObservableObject {
    @Published var revealed = 0
    private var task: Task<Void, Never>?

    func start() {
        task?.cancel()
        task = Task { @MainActor in
            for i in 1...6 {
                try? await Task.sleep(nanoseconds: 190_000_000)
                guard !Task.isCancelled else { return }
                revealed = i
            }
        }
    }

    func stop() { task?.cancel(); task = nil }
}

private struct MacRevealView: View {
    let record: CastRecord
    let onDone: () -> Void
    @StateObject private var ctrl = MacRevealController()

    var body: some View {
        ZStack {
            MacTheme.revealInk.ignoresSafeArea()

            VStack(spacing: 18) {
                Text("掷 耳 问 卦")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(MacTheme.gold)
                    .kerning(7)
                Text("静心凝神 · 卦象渐显")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.45))
                    .kerning(2)

                ZStack {
                    Circle()
                        .stroke(MacTheme.gold.opacity(0.22), lineWidth: 1)
                        .frame(width: 168, height: 168)
                    Image(systemName: "airpodspro")
                        .font(.system(size: 56, weight: .light))
                        .foregroundStyle(MacTheme.gold.opacity(0.7))
                }
                .padding(.top, 4)

                HStack(alignment: .center, spacing: 20) {
                    MacHexagramGlyph(lines: record.lines, revealed: ctrl.revealed)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("第 \(record.hexagram.number) 卦")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.white.opacity(0.5))
                        Text(record.hexagram.name)
                            .font(.system(size: 24, weight: .semibold, design: .serif))
                            .foregroundStyle(MacTheme.cinnabar)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .stroke(MacTheme.cinnabar.opacity(0.85), lineWidth: 1.4)
                            )
                        Text(record.hexagram.meaning)
                            .font(.system(size: 12))
                            .foregroundStyle(Color.white.opacity(0.62))
                            .lineLimit(3)
                    }
                }

                Button {
                    onDone()
                } label: {
                    Text("查看完整结果")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(MacTheme.revealInk)
                        .frame(width: 180, height: 38)
                        .background(MacTheme.gold, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(ctrl.revealed < 6)
                .opacity(ctrl.revealed < 6 ? 0.35 : 1)
            }
            .padding(32)
        }
        .frame(minWidth: 520, minHeight: 480)
        .onAppear { ctrl.start() }
        .onDisappear { ctrl.stop() }
    }
}

// MARK: - 通用卦象绘制

private func macLiveHexagram(_ lines: [Int]) -> some View {
    HStack(spacing: 20) {
        VStack(spacing: 5) {
            ForEach((0..<6).reversed(), id: \.self) { idx in
                let bit = lines[idx]
                HStack(spacing: 5) {
                    if bit == 1 {
                        Capsule().fill(bit >= 0 ? MacTheme.gold : MacTheme.hairline).frame(width: 48, height: 4)
                    } else if bit == 0 {
                        Capsule().fill(MacTheme.gold).frame(width: 21, height: 4)
                        Capsule().fill(MacTheme.gold).frame(width: 21, height: 4)
                    } else {
                        Capsule().fill(MacTheme.hairline).frame(width: 48, height: 4)
                    }
                }
                .frame(height: 4)
                .animation(.easeInOut(duration: 0.25), value: bit)
            }
        }
        VStack(alignment: .leading, spacing: 4) {
            Text("逐爻成卦")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(MacTheme.ink)
            Text("已定 \(lines.filter { $0 >= 0 }.count) / 6 爻")
                .font(.system(size: 12))
                .foregroundStyle(MacTheme.muted)
        }
    }
    .frame(maxWidth: .infinity, alignment: .center)
}

struct MacHexagramView: View {
    let lines: [Int]

    var body: some View {
        VStack(spacing: 11) {
            ForEach(Array(lines.reversed().enumerated()), id: \.offset) { _, bit in
                HStack(spacing: 13) {
                    if bit == 1 {
                        Rectangle().fill(MacTheme.ink).frame(height: 10)
                            .clipShape(RoundedRectangle(cornerRadius: 2))
                    } else {
                        Rectangle().fill(MacTheme.ink).frame(height: 10)
                            .clipShape(RoundedRectangle(cornerRadius: 2))
                        Rectangle().fill(MacTheme.ink).frame(height: 10)
                            .clipShape(RoundedRectangle(cornerRadius: 2))
                    }
                }
                .frame(maxWidth: 168)
            }
        }
    }
}

private struct MacHexagramGlyph: View {
    let lines: [Int]
    let revealed: Int

    var body: some View {
        VStack(spacing: 6) {
            ForEach(Array(lines.enumerated().reversed()), id: \.offset) { idx, bit in
                let on = idx < revealed
                HStack(spacing: 6) {
                    if bit == 1 {
                        Capsule().fill(on ? MacTheme.gold : Color.white.opacity(0.14))
                            .frame(width: 56, height: 5)
                    } else {
                        Capsule().fill(on ? MacTheme.gold : Color.white.opacity(0.14))
                            .frame(width: 24, height: 5)
                        Capsule().fill(on ? MacTheme.gold : Color.white.opacity(0.14))
                            .frame(width: 24, height: 5)
                    }
                }
                .shadow(color: on ? MacTheme.gold.opacity(0.65) : .clear, radius: on ? 6 : 0)
                .scaleEffect(on ? 1 : 0.88)
                .opacity(on ? 1 : 0.55)
                .animation(.spring(response: 0.34, dampingFraction: 0.62), value: on)
            }
        }
        .frame(width: 62)
    }
}
