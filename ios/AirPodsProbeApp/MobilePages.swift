import SwiftUI

// MARK: - 状态首页

struct MobileHomePage: View {
    @ObservedObject var store: MobileStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ProbeTheme.s5) {
                VStack(alignment: .leading, spacing: ProbeTheme.s2) {
                    Text("设备状态")
                        .font(ProbeTheme.title(26))
                        .foregroundStyle(ProbeTheme.text)
                    Text("AirPods Sensor Explorer · 硬件能力验证")
                        .font(ProbeTheme.caption())
                        .foregroundStyle(ProbeTheme.textTertiary)
                }

                NavigationLink {
                    MobileSettingsPage(store: store)
                        .navigationTitle("设置")
                        .navigationBarTitleDisplayMode(.inline)
                } label: {
                    ProbeCard {
                        HStack(spacing: 12) {
                            Image(systemName: "gearshape")
                                .font(.system(size: 18))
                                .foregroundStyle(ProbeTheme.accent)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("设置")
                                    .font(ProbeTheme.body())
                                    .foregroundStyle(ProbeTheme.text)
                                Text("无耳机模式、采集偏好")
                                    .font(ProbeTheme.caption())
                                    .foregroundStyle(ProbeTheme.textTertiary)
                            }
                            Spacer()
                            Text("›")
                                .foregroundStyle(ProbeTheme.textTertiary)
                        }
                    }
                }
                .buttonStyle(.plain)

                NavigationLink {
                    MobileDevicePage(store: store)
                        .navigationTitle("设备详情")
                        .navigationBarTitleDisplayMode(.inline)
                } label: {
                    ProbeCard {
                        VStack(alignment: .leading, spacing: ProbeTheme.s2) {
                            SectionTitle("当前设备", trailing: "查看 ›")
                            DeviceStatusRow(
                                name: store.audioRoute,
                                detail: "通过 CMHeadphoneMotionManager 观察",
                                connected: store.connected
                            )
                        }
                    }
                }
                .buttonStyle(.plain)

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: ProbeTheme.s3) {
                    BatteryGauge(title: "左耳", state: .unavailable(reason: "公开 API 不提供单耳电量"), source: .unavailable)
                    BatteryGauge(title: "右耳", state: .unavailable(reason: "公开 API 不提供单耳电量"), source: .unavailable)
                    BatteryGauge(title: "充电盒", state: .unavailable(reason: "公开 API 不提供盒电量"), source: .unavailable)
                }

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s3) {
                        SectionTitle("佩戴状态", trailing: "无公开 API")
                        EmptyStateView(
                            icon: "ear", title: "无法读取佩戴状态",
                            message: "入耳/离耳需私有 AAP 协议。本项目只读取公开运动数据，离耳由连接断流间接确认。",
                            source: .unavailable
                        )
                    }
                }

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s2) {
                        SectionTitle("实时概况")
                        SensorValueRow(label: "连接", state: .value(store.connected ? "已连接" : "未连接"), source: .real)
                        SensorValueRow(label: "运动样本", state: .value("\(store.samples)"), unit: "条", source: .real)
                        SensorValueRow(label: "采样率", state: .value(String(format: "%.0f", store.rate)), unit: "/s", source: .real)
                    }
                }

                HStack(spacing: ProbeTheme.s3) {
                    Button {
                        if store.motionActive { store.stopMotion() } else { store.startMotion() }
                    } label: {
                        Label(store.motionActive ? "停止采集" : "开始采集",
                              systemImage: store.motionActive ? "stop.fill" : "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(ProbeTheme.accent)

                    Button("刷新") { store.reloadLogs() }
                        .buttonStyle(.bordered)
                        .tint(ProbeTheme.accent)
                }
            }
            .padding(ProbeTheme.s4)
        }
        .background(ProbeTheme.canvas)
    }
}

// MARK: - 设置 / 调试

private enum MobileDebugTab: String, CaseIterable, Identifiable {
    case settings = "设置"
    case debug = "调试"
    var id: String { rawValue }
}

/// 规避本机 Xcode-beta 的 @State 宏异常：用 ObservableObject 承载 tab 选中项。
private final class MobileDebugTabController: ObservableObject {
    @Published var tab: MobileDebugTab = .settings
}

struct MobileSettingsPage: View {
    @ObservedObject var store: MobileStore
    @ObservedObject private var noHeadphone = NoHeadphoneSettings.shared
    @ObservedObject private var impact = ImpactSettings.shared
    @ObservedObject private var sensitivity = ActionSensitivitySettings.shared
    @StateObject private var tabs = MobileDebugTabController()

    var body: some View {
        VStack(spacing: ProbeTheme.s3) {
            Picker("", selection: $tabs.tab) {
                ForEach(MobileDebugTab.allCases) { t in
                    Text(t.rawValue).tag(t)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, ProbeTheme.s4)

            ScrollView {
                switch tabs.tab {
                case .settings: settingsContent
                case .debug: debugContent
                }
            }
        }
        .background(ProbeTheme.canvas)
        .tint(ProbeTheme.accent)
    }

    private var settingsContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ProbeTheme.s4) {
                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s3) {
                        SectionTitle("起卦来源", trailing: "设置")
                        Toggle(isOn: $noHeadphone.enabled) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("无耳机模式")
                                    .font(ProbeTheme.body())
                                    .foregroundStyle(ProbeTheme.text)
                                Text("开启后不连接 AirPods 也能走完六步起卦；结果标记为模拟，不会伪装成真实采集。")
                                    .font(ProbeTheme.caption())
                                    .foregroundStyle(ProbeTheme.textTertiary)
                            }
                        }
                        .tint(ProbeTheme.accent)
                    }
                }

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s3) {
                        SectionTitle("落地声敏感度", trailing: "阈值")
                        Picker("", selection: $impact.level) {
                            ForEach(ImpactSensitivity.allCases) { level in
                                Text(level.shortLabel).tag(level)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        Text(impact.level.hint)
                            .font(ProbeTheme.caption(10))
                            .foregroundStyle(ProbeTheme.textTertiary)
                        Text("下次起卦开始时生效；安静环境用低，轻放也想检出用高。")
                            .font(ProbeTheme.caption(10))
                            .foregroundStyle(ProbeTheme.textTertiary)
                    }
                }

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s3) {
                        HStack {
                            SectionTitle("动作敏感度", trailing: "九项独立")
                            Spacer()
                            Button("重置") { sensitivity.resetAll() }
                                .font(ProbeTheme.caption(10))
                                .foregroundStyle(ProbeTheme.accent)
                        }
                        Text("每项下方可单独开启实时调试：戴好 AirPods 做出该动作，命中会计入本项。")
                            .font(ProbeTheme.caption(10))
                            .foregroundStyle(ProbeTheme.textTertiary)
                        ForEach(EarbudAnimationCue.allCases) { cue in
                            sensitivityRow(cue)
                        }
                    }
                }
            }
            .padding(ProbeTheme.s4)
        }
        .background(ProbeTheme.canvas)
    }

    private func sensitivityRow(_ cue: EarbudAnimationCue) -> some View {
        let focused = store.focusedCueRaw == cue.rawValue
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(cue.action)
                    .font(ProbeTheme.caption(12))
                    .foregroundStyle(ProbeTheme.text)
                Text(sensitivity.level(for: cue).detail)
                    .font(ProbeTheme.caption(9))
                    .foregroundStyle(ProbeTheme.textTertiary)
                Spacer()
                Button {
                    store.toggleFocus(cue)
                } label: {
                    Label(focused ? "停止调试" : "调试此项",
                          systemImage: focused ? "stop.fill" : "waveform.path.ecg")
                        .font(ProbeTheme.caption(10))
                }
                .buttonStyle(.plain)
                .foregroundStyle(focused ? ProbeTheme.accent : ProbeTheme.textTertiary)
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
            if focused { debugStrip(for: cue) }
        }
    }

    @ViewBuilder
    private func debugStrip(for cue: EarbudAnimationCue) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            SensorValueRow(label: "实时角速度峰值",
                           state: .value(String(format: "%.1f / %.1f / %.1f",
                                                store.peakX, store.peakY, store.peakZ)),
                           unit: "rad/s", source: .real)
            if MobileStore.hasIndependentModel(cue) {
                SensorValueRow(label: "本项命中", state: .value("\(store.focusHits) 次"), source: .real)
                if !store.focusDetail.isEmpty {
                    Text(store.focusDetail)
                        .font(ProbeTheme.mono(10))
                        .foregroundStyle(ProbeTheme.accent)
                        .lineLimit(1)
                }
                Text("做出「\(cue.action)」动作时会计入本项；无命中请加大幅度或调灵敏。")
                    .font(ProbeTheme.caption(10))
                    .foregroundStyle(ProbeTheme.textTertiary)
            } else {
                Text("「\(cue.action)」无独立轨迹模型，复用掷下算法、门槛独立。此处显示实时峰值供你对照调档，不单独计数命中。")
                    .font(ProbeTheme.caption(10))
                    .foregroundStyle(ProbeTheme.textTertiary)
            }
        }
        .padding(ProbeTheme.s3)
        .background(ProbeTheme.surface, in: RoundedRectangle(cornerRadius: ProbeTheme.radiusMd, style: .continuous))
    }

    private var debugContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ProbeTheme.s4) {
                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s3) {
                        SectionTitle("运动轨迹检测", trailing: store.motionActive ? "检测中" : "未开始")
                        Text("戴好 AirPods 后开始检测，点头、摇头、侧倾、甩动、掷下会即时显示。单项调试请到「设置」tab。")
                            .font(ProbeTheme.caption())
                            .foregroundStyle(ProbeTheme.textTertiary)

                        HStack(spacing: 10) {
                            Button {
                                store.motionActive ? store.stopMotion() : store.startMotion()
                            } label: {
                                Label(store.motionActive ? "停止检测" : "开始检测",
                                      systemImage: store.motionActive ? "stop.fill" : "play.fill")
                                    .font(ProbeTheme.caption())
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(ProbeTheme.accent)

                            if !store.detectedHistory.isEmpty {
                                Button("清空记录") { store.clearDetections() }
                                    .font(ProbeTheme.caption())
                                    .foregroundStyle(ProbeTheme.accent)
                            }
                            Spacer()
                        }

                        SensorValueRow(label: "识别动作",
                                       state: .value(store.detectedAction),
                                       source: .real)
                        SensorValueRow(label: "角速度峰值",
                                       state: .value(String(format: "%.1f / %.1f / %.1f",
                                                            store.peakX, store.peakY, store.peakZ)),
                                       unit: "rad/s",
                                       source: .real)
                        SensorValueRow(label: "掷下检测",
                                       state: .value(store.lastToss), source: .real)
                        if !store.detectedDetail.isEmpty {
                            Text(store.detectedDetail)
                                .font(ProbeTheme.caption(10))
                                .foregroundStyle(ProbeTheme.accent)
                        }
                        if !store.detectedHistory.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(Array(store.detectedHistory.prefix(5)), id: \.self) { line in
                                    Text(line)
                                        .font(ProbeTheme.mono(10))
                                        .foregroundStyle(ProbeTheme.textSecondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                }

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s2) {
                        SectionTitle("声音变量", trailing: "已接入")
                        Text("掷下阶段会用麦克风取落地声峰值，与运动轨迹共同定爻。只在本机计算声压，不录音、不上传。")
                            .font(ProbeTheme.caption())
                            .foregroundStyle(ProbeTheme.textTertiary)
                    }
                }
            }
            .padding(ProbeTheme.s4)
        }
        .background(ProbeTheme.canvas)
    }
}

// MARK: - 设备详情

struct MobileDevicePage: View {
    @ObservedObject var store: MobileStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ProbeTheme.s5) {
                Text("设备详情")
                    .font(ProbeTheme.title(26))
                    .foregroundStyle(ProbeTheme.text)

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s2) {
                        SectionTitle("基本信息")
                        SensorValueRow(label: "音频端口", state: .value(store.audioRoute), source: .real)
                        SensorValueRow(label: "型号标识", state: .unavailable(reason: "公开 API 不返回型号"), source: .unavailable)
                        SensorValueRow(label: "设备地址", state: .unavailable(reason: "出于隐私不展示"), source: .unavailable)
                        SensorValueRow(label: "连接状态", state: .value(store.connected ? "已连接" : "未连接"), source: .real)
                    }
                }

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s3) {
                        SectionTitle("电量详情")
                        EmptyStateView(
                            icon: "battery.50", title: "电量数据不可用",
                            message: "iOS 公开 API 不提供 AirPods 的左右耳与充电盒电量。此处不显示估算值，避免把推测当成真实数据。",
                            source: .unavailable
                        )
                    }
                }

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s3) {
                        SectionTitle("连接事件", trailing: "\(store.events.count) 条")
                        if store.events.isEmpty {
                            EmptyStateView(icon: "link", title: "暂无事件",
                                           message: "连接或断开 AirPods 后，事件会显示在这里。",
                                           source: .real)
                        } else {
                            ForEach(store.events.suffix(10), id: \.self) { e in
                                HStack {
                                    Circle().fill(ProbeTheme.accent).frame(width: 5, height: 5)
                                    Text(e).font(ProbeTheme.mono(11)).foregroundStyle(ProbeTheme.textSecondary)
                                    Spacer()
                                }
                            }
                        }
                    }
                }
            }
            .padding(ProbeTheme.s4)
        }
        .background(ProbeTheme.canvas)
    }
}

// MARK: - 传感器

struct MobileSensorsPage: View {
    @ObservedObject var store: MobileStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ProbeTheme.s5) {
                Text("传感器")
                    .font(ProbeTheme.title(26))
                    .foregroundStyle(ProbeTheme.text)

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s2) {
                        SectionTitle("可用能力", trailing: "公开 API")
                        SensorValueRow(label: "耳机运动", state: .value(store.motionAvailable ? "可用" : "不可用"), source: .real)
                        SensorValueRow(label: "采集状态", state: .value(store.motionActive ? "采集中" : "已停止"), source: .real)
                        SensorValueRow(label: "累计样本", state: .value("\(store.samples)"), unit: "条", source: .real)
                        SensorValueRow(label: "估算采样率", state: .value(String(format: "%.0f", store.rate)), unit: "/s", source: .real)
                        SensorValueRow(label: "手机加速度", state: .value("可用"), unit: "", source: .real)
                        SensorValueRow(label: "撞击声", state: .value("已接入 · 起卦时启用"), source: .real)
                        SensorValueRow(label: "佩戴状态", state: .unavailable(reason: "需私有协议"), source: .unavailable)
                    }
                }

                SensorChartCard(title: "运动采样状态", source: .real) {
                    if store.motionActive {
                        VStack(spacing: ProbeTheme.s2) {
                            Text(store.summary)
                                .font(ProbeTheme.mono(12))
                                .foregroundStyle(ProbeTheme.text)
                            ProgressView(value: min(Double(store.samples % 200), 200), total: 200)
                                .tint(ProbeTheme.accent)
                            Text("原始角速度/加速度写入 JSONL，日志页可导出后绘制完整曲线。")
                                .font(ProbeTheme.caption(10))
                                .foregroundStyle(ProbeTheme.textTertiary)
                        }
                    } else {
                        EmptyStateView(icon: "waveform", title: "无实时数据",
                                       message: "开始采集后这里显示采样状态。", source: .real)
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

                    Button("标记动作") { store.markEvent("manual_mark") }
                        .buttonStyle(.bordered)
                        .tint(ProbeTheme.accent)
                        .disabled(!store.motionActive)
                }
            }
            .padding(ProbeTheme.s4)
        }
        .background(ProbeTheme.canvas)
    }
}

// MARK: - 数据采集

struct MobileCapturePage: View {
    @ObservedObject var store: MobileStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: ProbeTheme.s5) {
                Text("数据采集")
                    .font(ProbeTheme.title(26))
                    .foregroundStyle(ProbeTheme.text)

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s4) {
                        SectionTitle("采集控制")
                        TextField("采集名称", text: $store.captureName)
                            .textFieldStyle(.roundedBorder)
                            .disabled(store.captureRunning)

                        HStack(spacing: ProbeTheme.s3) {
                            Button {
                                store.captureRunning ? store.stopCapture() : store.startCapture()
                            } label: {
                                Label(store.captureRunning ? "停止采集" : "开始采集",
                                      systemImage: store.captureRunning ? "stop.fill" : "record.circle")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(store.captureRunning ? ProbeTheme.error : ProbeTheme.accent)

                            if store.captureRunning {
                                StatusBadge(text: "采集中 \(store.captureSeconds)s", tone: .error)
                            } else {
                                StatusBadge(text: "空闲", tone: .neutral)
                            }
                            Spacer()
                        }
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: ProbeTheme.s3) {
                    ProbeCard {
                        VStack(alignment: .leading, spacing: ProbeTheme.s2) {
                            SectionTitle("时长")
                            Text("\(store.captureSeconds)s")
                                .font(ProbeTheme.mono(24)).foregroundStyle(ProbeTheme.text)
                        }
                    }
                    ProbeCard {
                        VStack(alignment: .leading, spacing: ProbeTheme.s2) {
                            SectionTitle("样本")
                            Text("\(store.samples)")
                                .font(ProbeTheme.mono(24)).foregroundStyle(ProbeTheme.text)
                        }
                    }
                }

                ProbeCard {
                    VStack(alignment: .leading, spacing: ProbeTheme.s3) {
                        SectionTitle("保存记录", trailing: "\(store.captureRecords.count) 条")
                        if store.captureRecords.isEmpty {
                            EmptyStateView(icon: "flask", title: "暂无记录",
                                           message: "完成一次采集后记录会出现在这里，原始数据写入 JSONL。",
                                           source: .experimental)
                        } else {
                            ForEach(store.captureRecords.suffix(10), id: \.self) { r in
                                HStack {
                                    Text(r).font(ProbeTheme.mono(11)).foregroundStyle(ProbeTheme.textSecondary)
                                    Spacer()
                                }
                            }
                        }
                    }
                }

                ShareLink(item: store.exportURL) {
                    Label("导出 JSONL 日志", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(ProbeTheme.accent)
            }
            .padding(ProbeTheme.s4)
        }
        .background(ProbeTheme.canvas)
    }
}

// MARK: - 日志

struct MobileLogsPage: View {
    @ObservedObject var store: MobileStore

    private var filtered: [LogListView.Entry] {
        guard let f = store.logFilter else { return store.logEntries }
        return store.logEntries.filter { $0.source == f }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: ProbeTheme.s4) {
            Text("事件日志")
                .font(ProbeTheme.title(26))
                .foregroundStyle(ProbeTheme.text)

            Picker("来源", selection: $store.logFilter) {
                Text("全部").tag(nil as DataSource?)
                Text("真实").tag(DataSource.real as DataSource?)
                Text("实验").tag(DataSource.experimental as DataSource?)
            }
            .pickerStyle(.segmented)

            ProbeCard {
                LogListView(filtered)
            }

            HStack {
                Text("最近 \(filtered.count) 条").font(ProbeTheme.caption()).foregroundStyle(ProbeTheme.textTertiary)
                Spacer()
                Button("刷新") { store.reloadLogs() }
                    .font(ProbeTheme.caption())
                    .foregroundStyle(ProbeTheme.accent)
                ShareLink(item: store.exportURL) {
                    Label("导出", systemImage: "square.and.arrow.up")
                }
                .font(ProbeTheme.caption())
                .foregroundStyle(ProbeTheme.accent)
            }
        }
        .padding(ProbeTheme.s4)
        .background(ProbeTheme.canvas)
    }
}
