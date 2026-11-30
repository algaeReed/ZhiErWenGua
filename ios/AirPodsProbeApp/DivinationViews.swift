import SwiftUI

private extension CastMode {
    /// 起卦方式图标（不再用数字序号）
    var symbol: String {
        switch self {
        case .wear: return "moon.stars"
        case .toss: return "dice"
        case .blend: return "arrow.triangle.merge"
        }
    }
}

/// 快捷提问换一批（规避本机 Xcode-beta 的 @State 宏异常）
@MainActor
final class QuickQuestionController: ObservableObject {
    @Published var index = 0

    var questions: [String] { QuickQuestionBank.groups[index % QuickQuestionBank.groups.count] }

    func refresh() {
        withAnimation(DivTheme.select) {
            index = (index + 1) % QuickQuestionBank.groups.count
        }
    }
}

/// 用户端唯一页面：起卦 → 采集中 → 结果。
/// 调试入口（实验探针、动画预览、调校、演示模式、历史回放、日志导出）均已移除。
struct ContentView: View {
    @StateObject private var store = DivinationStore()

    var body: some View {
        NavigationStack {
            Group {
                switch store.phase {
                case .setup:
                    SetupView(store: store)
                case .casting:
                    CastingView(store: store)
                case .result:
                    // 结果页由 navigationDestination push，保留根页以获得系统返回键与侧滑返回。
                    SetupView(store: store)
                }
            }
            .navigationTitle("掷耳问卦")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink {
                        CastHistoryView(history: store.history, sessions: store.sessions)
                    } label: {
                        Image(systemName: "clock.arrow.circlepath")
                            .foregroundStyle(DivTheme.gold)
                            .accessibilityLabel("卜卦历史")
                    }
                }
            }
            // iOS 16 可用：把结果页压入导航栈，系统返回键与侧滑返回自动可用。
            .navigationDestination(isPresented: Binding(
                get: { store.result != nil },
                set: { active in
                    if !active { store.backFromResult() }
                }
            )) {
                if let record = store.result {
                    ResultView(record: record, store: store)
                }
            }
            // 真实起卦完成后，全屏卜卦动画揭晓真实卦象
            .fullScreenCover(item: Binding(
                get: { store.revealRecord },
                set: { store.revealRecord = $0 }
            )) { record in
                AirPodsPopupView(revealRecord: record) {
                    store.revealRecord = nil
                }
            }
        }
        .animation(.default, value: store.phase)
    }
}

/// 品牌头右侧的紧凑设备状态：名字 + 连接状态，嵌进标题行不单独占地方。
private struct DeviceStatusBadge: View {
    @ObservedObject var store: DivinationStore

    private var connected: Bool { store.bluetoothAudioConnected || store.headphoneConnected }
    private var info: AirPodsBroadcastInfo { store.deviceInfo }

    private var deviceName: String {
        if !store.systemDeviceName.isEmpty { return store.systemDeviceName }
        if info.fromBroadcast && info.modelName != "未知型号" { return info.modelName }
        return "耳机待识别"
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 3) {
            HStack(spacing: 4) {
                Circle()
                    .fill(connected ? DivTheme.cinnabar : DivTheme.faint)
                    .frame(width: 5, height: 5)
                Text(connected ? "已连接" : "未连接")
                    .font(.system(size: 10))
                    .foregroundStyle(connected ? DivTheme.cinnabar : DivTheme.faint)
            }
            Text(deviceName)
                .font(.system(size: 10))
                .foregroundStyle(DivTheme.muted)
                .lineLimit(1)
        }
    }
}

// MARK: - 起卦页

private struct SetupView: View {
    @ObservedObject var store: DivinationStore
    @StateObject private var questions = QuickQuestionController()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                DivinationBrandHeader {
                    DeviceStatusBadge(store: store)
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: "心中所问", trailing: "可留空")
                    TextField("写下所问之事，或留空以心念起卦", text: $store.question)
                        .font(.system(size: 15))
                        .foregroundStyle(DivTheme.ink)
                        .textFieldStyle(.plain)
                        .padding(.vertical, 10)
                        .overlay(alignment: .bottom) {
                            Rectangle()
                                .fill(DivTheme.hairline)
                                .frame(height: 0.5)
                        }
                    Text("不必写出来也可以，留空则以「心中所问」起卦。")
                        .font(.system(size: 12))
                        .foregroundStyle(DivTheme.faint)

                    HStack {
                        Text("快捷提问")
                            .font(DivTheme.section(11))
                            .foregroundStyle(DivTheme.muted)
                            .kerning(1)
                        Spacer()
                        Button {
                            questions.refresh()
                        } label: {
                            Label("换一批", systemImage: "arrow.clockwise")
                                .font(.system(size: 11))
                                .foregroundStyle(DivTheme.gold)
                        }
                        .buttonStyle(PressStyle())
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(questions.questions, id: \.self) { question in
                                Button {
                                    withAnimation(DivTheme.select) {
                                        store.question = question
                                    }
                                } label: {
                                    Text(question)
                                        .font(.system(size: 12))
                                        .foregroundStyle(DivTheme.inkSoft)
                                        .lineLimit(1)
                                        .padding(.horizontal, 11)
                                        .padding(.vertical, 7)
                                        .background(
                                            Capsule()
                                                .stroke(DivTheme.gold.opacity(0.32), lineWidth: 1)
                                        )
                                        .background(DivTheme.wash.opacity(0.55), in: Capsule())
                                }
                                .buttonStyle(PressStyle())
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    SectionHeader(title: "起卦方式", trailing: "三择其一")
                    ForEach(CastMode.allCases) { m in
                        modeRow(m)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    InkButton("开始起卦", systemImage: "sparkles") {
                        store.start()
                    }
                    if !store.notice.isEmpty {
                        Text(store.notice)
                            .font(.system(size: 12))
                            .foregroundStyle(DivTheme.cinnabar)
                    }
                }

                Text("请佩戴支持运动数据的 AirPods；当前验证设备为 AirPods Pro 2。六步动作与落地声共同成卦，只在本机计算，不录音不上传；结果用于自我反思与娱乐，不构成决策依据。")
                    .font(.system(size: 11))
                    .foregroundStyle(DivTheme.faint)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(DivTheme.paper)
    }

    /// 编辑式模式行：图标 + 标题 + 副题，选中仅用左侧金竖条与淡金底
    private func modeRow(_ m: CastMode) -> some View {
        let selected = store.mode == m
        return Button { withAnimation(DivTheme.select) { store.mode = m } } label: {
            HStack(spacing: 14) {
                Image(systemName: m.symbol)
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(selected ? DivTheme.gold : DivTheme.faint)
                    .frame(width: 26)

                VStack(alignment: .leading, spacing: 3) {
                    Text(m.rawValue)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(DivTheme.ink)
                    Text(m.subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(DivTheme.muted)
                }
                Spacer()
                Circle()
                    .fill(selected ? DivTheme.gold : DivTheme.hairline)
                    .frame(width: 7, height: 7)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: DivTheme.radiusSm, style: .continuous)
                    .fill(selected ? DivTheme.goldWash : Color.clear)
            )
            .overlay(alignment: .leading) {
                if selected {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(DivTheme.gold)
                        .frame(width: 3, height: 34)
                }
            }
        }
        .buttonStyle(PressStyle())
    }
}

// MARK: - 采集中

private struct CastingView: View {
    @ObservedObject var store: DivinationStore

    private var total: Int {
        store.mode.gestureCount + store.mode.tossCount
    }
    private var done: Int {
        store.mode == .blend && store.stage == .throwSound
            ? store.mode.gestureCount + store.step : store.step
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                ProgressView(value: Double(done), total: Double(max(total, 1)))
                    .tint(DivTheme.gold)

                stageHeader
                castingAnimation
                instructionCard

                HStack(spacing: 8) {
                    ForEach(0..<total, id: \.self) { i in
                        Circle()
                            .fill(i < done ? DivTheme.gold : DivTheme.hairline)
                            .frame(width: 7, height: 7)
                    }
                }
                .padding(.top, 2)

                liveHexagram

                Button("取消") { store.cancel() }
                    .font(.system(size: 13))
                    .foregroundStyle(DivTheme.muted)
                    .buttonStyle(PressStyle())
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(DivTheme.paper)
    }

    /// 采集中逐爻进度：按最终 lines 的位置顺序，每确认一爻就亮起
    private var liveHexagram: some View {
        HStack(spacing: 20) {
            VStack(spacing: 5) {
                ForEach((0..<6).reversed(), id: \.self) { idx in
                    let bit = store.collectedLines[idx]
                    HStack(spacing: 5) {
                        if bit == 1 {
                            Capsule().fill(DivTheme.gold).frame(width: 48, height: 4)
                        } else if bit == 0 {
                            Capsule().fill(DivTheme.gold).frame(width: 21, height: 4)
                            Capsule().fill(DivTheme.gold).frame(width: 21, height: 4)
                        } else {
                            Capsule().fill(DivTheme.hairline).frame(width: 48, height: 4)
                        }
                    }
                    .frame(height: 4)
                    .animation(.easeInOut(duration: 0.25), value: bit)
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("逐爻成卦")
                    .font(DivTheme.section())
                    .foregroundStyle(DivTheme.ink)
                Text("已定 \(store.collectedLines.filter { $0 >= 0 }.count) / 6 爻")
                    .font(.system(size: 12))
                    .foregroundStyle(DivTheme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.vertical, 4)
    }

    private var stageHeader: some View {
        HStack {
            Text(stageTitle)
                .font(DivTheme.section())
                .foregroundStyle(DivTheme.ink)
                .kerning(1)
            Spacer()
            Text("\(done) / \(total)")
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(DivTheme.muted)
        }
    }

    private var instructionCard: some View {
        VStack(spacing: 10) {
            Text(instruction)
                .font(DivTheme.display(30))
                .foregroundStyle(DivTheme.ink)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 60)

            Text(store.liveHint)
                .font(.system(size: 14))
                .foregroundStyle(DivTheme.muted)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.85)

            if !store.notice.isEmpty {
                Text(store.notice)
                    .font(.system(size: 12))
                    .foregroundStyle(DivTheme.cinnabar)
                    .multilineTextAlignment(.center)
            }

            if store.tossTimedOut {
                Button { store.retryToss() } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.clockwise")
                        Text("重扔一次")
                    }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(DivTheme.gold)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(DivTheme.gold.opacity(0.12), in: Capsule())
                }
                .buttonStyle(PressStyle())
            }
        }
        .padding(.vertical, 22)
        .padding(.horizontal, 12)
        .background(DivTheme.wash, in: RoundedRectangle(cornerRadius: DivTheme.radiusLg, style: .continuous))
        .overlay(alignment: .top) {
            Rectangle()
                .fill(DivTheme.gold.opacity(0.7))
                .frame(width: 44, height: 2)
        }
    }

    /// 六步动作的耳机动画提示：沿用 AirPods 3D 揭晓场景，按当前动作改变姿态。
    private var castingAnimation: some View {
        ZStack {
            DivTheme.revealPanel
            ZStack {
                Circle()
                    .stroke(DivTheme.revealGold.opacity(0.22), lineWidth: 1)
                    .frame(width: 132, height: 132)
                AirPodsSceneView(stage: .opening, cue: store.stepGuide.cue, floatUp: false)
                    .frame(height: 150)
            }
            VStack {
                HStack {
                    Text("第 \(min(done + 1, total)) / \(total) 步")
                        .font(DivTheme.section(10))
                        .foregroundStyle(DivTheme.revealGoldSoft)
                        .kerning(1)
                    Spacer()
                    Text(store.stepGuide.action)
                        .font(DivTheme.section(12))
                        .foregroundStyle(DivTheme.revealGold)
                }
                Spacer()
                Text(store.stepGuide.cue.caption)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .kerning(1)
            }
            .padding(14)
        }
        .frame(height: 186)
        .clipShape(RoundedRectangle(cornerRadius: DivTheme.radiusLg, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: DivTheme.radiusLg, style: .continuous)
                .stroke(DivTheme.revealGold.opacity(0.30), lineWidth: 1)
        )
        .animation(DivTheme.select, value: store.stepGuide.cue)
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
        case .gesture, .throwSound:
            return "请做：\(store.stepGuide.action)"
        case .none: return "准备中…"
        }
    }
}

// MARK: - 结果页

private struct ResultView: View {
    let record: CastRecord
    @ObservedObject var store: DivinationStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                // 揭晓动画还在全屏播放时不挂载回放，避免曲线在封面背后先播完。
                CastRecordDetailBody(record: record,
                                     snapshot: store.revealRecord == nil ? store.currentSession?.snapshot : nil)
                InkButton("再问一卦") { store.restart() }
                    .padding(.top, 4)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(DivTheme.paper)
        .navigationTitle("卦象")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: - 卦象绘制

struct HexagramView: View {
    let lines: [Int]

    var body: some View {
        VStack(spacing: 11) {
            ForEach(Array(lines.reversed().enumerated()), id: \.offset) { _, bit in
                HStack(spacing: 13) {
                    if bit == 1 {
                        Rectangle().fill(DivTheme.ink).frame(height: 10)
                            .clipShape(RoundedRectangle(cornerRadius: 2))
                    } else {
                        Rectangle().fill(DivTheme.ink).frame(height: 10)
                            .clipShape(RoundedRectangle(cornerRadius: 2))
                        Rectangle().fill(DivTheme.ink).frame(height: 10)
                            .clipShape(RoundedRectangle(cornerRadius: 2))
                    }
                }
                .frame(maxWidth: 168)
            }
        }
    }
}
