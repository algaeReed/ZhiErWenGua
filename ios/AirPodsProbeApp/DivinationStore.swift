import Foundation
import SwiftUI

enum CastPhase: String {
    case setup, casting, result
}

enum CastStage: String {
    case none, gesture, throwSound
}

@MainActor
final class DivinationStore: ObservableObject {
    let headphone: HeadphoneMotionProbe
    let audio: ImpactAudioProbe
    private let recognizer = GestureRecognizer()
    private let tossDetector = TossMotionDetector()
    private let logger = ProbeLogger(filename: "divination.jsonl")
    private let sessionLogger = CastSessionLogger()
    private let broadcast = AirPodsBroadcastProbe()
    private let routeProbe: AudioRouteProbe
    let sessions = CastSessionIndex()
    let history = DivinationHistory()
    @Published var currentSession: CastSessionMeta?

    @Published var phase: CastPhase = .setup
    @Published var mode: CastMode = .blend
    @Published var question = ""
    @Published var stage: CastStage = .none
    @Published var step = 0
    @Published var notice = "请先把支持运动数据的 AirPods 连接到这台 iPhone（当前验证设备：AirPods Pro 2）"
    @Published var liveHint = ""
    /// 掷下 8 秒未捕获时置起，采集中页显示「重扔一次」，不丢已定爻。
    @Published var tossTimedOut = false
    @Published var result: CastRecord?
    /// 真实起卦完成后，用全屏卜卦动画揭晓
    @Published var revealRecord: CastRecord?
    /// 采集中逐爻状态，顺序对应最终 lines（自下而上）：-1 未定 / 1 阳 / 0 阴
    @Published var collectedLines: [Int] = Array(repeating: -1, count: 6)
    @Published var headphoneConnected = false
    /// 首页耳机状态：连接状态优先用公开音频路由（蓝牙输出在不在），
    /// 运动连接仅作补充（它只在起卦启动监听后才有值）；型号/电量来自 0x07 广播解析（近似值）。
    @Published var deviceInfo = AirPodsBroadcastInfo()
    @Published var bluetoothReady = false
    @Published var audioRoute = "未知音频输出"
    /// 系统音频路由给出的蓝牙设备名（去掉 `[BluetoothA2DP]` 等端口类型后缀），首页名称优先用。
    @Published var systemDeviceName = ""
    /// 是否有蓝牙音频输出（公开 AVAudioSession 路由，首页连接状态主判据）
    @Published var bluetoothAudioConnected = false
    /// 当前步骤的动作与推荐耳机动画
    @Published var stepGuide: CastStepGuide = CastRitual.gestureSteps[0] {
        didSet { tossDetector.activeCue = stepGuide.cue }
    }
    /// 无耳机模式（仅在设置页开启）：走同一套编码/日志链路，但数据标记为模拟
    @Published var isSimulated = false
    @Published var audioAvailable = false
    @Published var audioPeak: Float = 0
    @Published var impactCount = 0

    // 实时曲线（最近 6 秒，约 300 点）；20Hz 批量刷新，避免每帧重绘
    @Published var motionPoints: [WavePoint] = []
    private var pendingMotion: [WavePoint] = []
    private var lastChartFlush: TimeInterval = 0

    private var gestureBits: [Int] = []
    private var throwBits: [Int] = []
    private var gestureEvidence: [LineEvidence] = []
    private var throwEvidence: [LineEvidence] = []
    private var roundStart: TimeInterval = 0
    private var roundTask: Task<Void, Never>?
    private var tossConfirmTask: Task<Void, Never>?
    private var tossCandidate: TossMotionDetector.Result?
    private var tossCandidateAt: TimeInterval = 0
    private var finalizing = false

    /// 本轮掷下的声压峰值与发生时刻，作为「此时此刻」的成卦变量
    private var roundImpactPeak: Float?
    private var roundImpactAt: TimeInterval = 0
    /// 上次声学定爻时刻，用于过滤同一次掷下的弹跳二次撞击。
    private var lastImpactCommitAt: TimeInterval = 0
    private var simTask: Task<Void, Never>?

    private var pendingAudio: [WavePoint] = []
    private var lastAudioFlush: TimeInterval = 0

    init() {
        headphone = HeadphoneMotionProbe(logger: logger)
        audio = ImpactAudioProbe(logger: logger)
        audio.thresholdFloor = ImpactSettings.shared.floor
        routeProbe = AudioRouteProbe(logger: logger)
        routeProbe.onUpdate = { [weak self] in
            guard let self = self else { return }
            let outputs = self.routeProbe.outputs
            self.audioRoute = outputs.first ?? "无音频输出"
            // 公开音频路由里有 Bluetooth 端口即视为蓝牙音频已连接，首页即时可见，
            // 不必等起卦启动运动管理器。同时取该端口的系统设备名（去掉 [类型] 后缀）。
            let bluetoothPort = outputs.first { $0.contains("Bluetooth") }
            self.bluetoothAudioConnected = bluetoothPort != nil
            if let port = bluetoothPort {
                let name = port.split(separator: "[", omittingEmptySubsequences: false).first.map(String.init) ?? port
                self.systemDeviceName = name.trimmingCharacters(in: .whitespaces)
            } else {
                self.systemDeviceName = ""
            }
        }
        routeProbe.start()

        // 首页常驻连接监听（只监听连接状态，不采运动数据），断连实时回调，
        // 与音频路由变化互为冗余，避免单一路由事件漏报。
        headphone.startConnectionMonitoring()

        audio.onImpact = { [weak self] peak in
            Task { @MainActor in self?.handleImpact(peak) }
        }
        audio.onLevel = { [weak self] rms in
            Task { @MainActor in self?.pushAudio(rms) }
        }

        headphone.onSample = { [weak self] sample in
            guard let self = self else { return }
            self.push(WavePoint(sample.t, sample.rx, sample.ry, sample.rz))
            if self.stage == .gesture {
                self.recognizer.consume(sample)
            } else if self.stage == .throwSound {
                self.tossDetector.consume(sample)
            }
        }
        headphone.onConnectionChange = { [weak self] connected in
            Task { @MainActor in
                guard let self = self else { return }
                self.headphoneConnected = connected
                if !connected {
                    self.confirmTossOnDisconnect()
                } else if self.stage == .throwSound {
                    self.notice = "耳机已连接，做下一次掷下动作"
                }
            }
        }
        tossDetector.onCandidate = { [weak self] result in
            Task { @MainActor in self?.handleTossCandidate(result) }
        }
        tossDetector.onWeakMotion = { [weak self] text in
            Task { @MainActor in self?.liveHint = text }
        }
        recognizer.onGesture = { [weak self] g in
            Task { @MainActor in self?.acceptGesture(g) }
        }
        recognizer.onWeakMotion = { [weak self] text in
            Task { @MainActor in self?.liveHint = text }
        }

        // 首页设备状态：广播回调已在主线程，直接刷新；蓝牙开启后才有广播。
        broadcast.onUpdate = { [weak self] in
            guard let self = self else { return }
            self.deviceInfo = self.broadcast.info
            self.bluetoothReady = self.broadcast.info.fromBroadcast
        }
        // 扫描诊断落盘：用于排查真机上 iOS 是否把 AirPods 广播交给本 App。
        broadcast.onDiagnostic = { [weak self] in
            guard let self = self else { return }
            let d = self.broadcast.diagnostic
            self.logger.log("ble_scan_diag", source: "ble", [
                "state": d.state,
                "discoveries": d.discoveries,
                "manufacturer_packets": d.manufacturerPackets,
                "companies": d.companyHistogram,
                "apple_ads": d.appleAdvertisements,
                "type07": d.type07Packets,
                "raw": d.lastAppleHex,
                "note": d.note
            ])
        }
        broadcast.start()
    }

    deinit {
        broadcast.stop()
        routeProbe.stop()
    }

    /// 运动采样点入队，每 50ms 统一刷新一次 UI。
    private func push(_ point: WavePoint) {
        pendingMotion.append(point)
        let now = Date().timeIntervalSince1970
        guard now - lastChartFlush >= 0.05 else { return }
        lastChartFlush = now
        flushCharts()
    }

    /// 把未刷新的尾批采样落盘。结束起卦时必须调用，否则最后 50ms 的掷下波形会丢。
    private func flushCharts() {
        guard !pendingMotion.isEmpty else { return }
        sessionLogger.logMotion(pendingMotion)
        motionPoints.append(contentsOf: pendingMotion)
        pendingMotion.removeAll()
        if motionPoints.count > 360 { motionPoints.removeFirst(motionPoints.count - 360) }
    }

    private func clearCharts() {
        motionPoints = []
        pendingMotion = []
        pendingAudio = []
    }

    /// 声压采样入队，和运动曲线一样按 50ms 批量落盘，避免高频重绘。
    private func pushAudio(_ rms: Float) {
        audioPeak = rms
        let now = Date().timeIntervalSince1970
        pendingAudio.append(WavePoint(now, Double(rms)))
        guard now - lastAudioFlush >= 0.05 else { return }
        lastAudioFlush = now
        flushAudio()
    }

    private func flushAudio() {
        guard !pendingAudio.isEmpty else { return }
        sessionLogger.logAudio(pendingAudio)
        pendingAudio.removeAll()
    }

    /// 落地声峰值：掷下阶段的声音是独立触发源。
    /// E6b 实测：摘机即断流，运动峰值常采不到；但手机麦克风不受断流影响，
    /// 用力掷下声检 10/10。所以声峰达标即可定爻，不必等运动候选。
    private func handleImpact(_ peak: Float) {
        guard stage == .throwSound, !finalizing else { return }
        let now = Date().timeIntervalSince1970
        // 弹跳声过滤：同一次掷下的二次撞击在 0.6s 内到达，不另定一爻。
        if now - lastImpactCommitAt < 0.6 { return }
        impactCount = audio.impactCount
        roundImpactPeak = peak
        roundImpactAt = now
        sessionLogger.logEvent("impact", ["peak": peak, "index": step, "count": impactCount])

        if tossCandidate != nil {
            // 已有运动候选：落地声即离耳确认，立即定爻，不必再等 1.5s 兜底。
            roundTask?.cancel()
            tossConfirmTask?.cancel()
            lastImpactCommitAt = now
            commitTossFromMotion(confirmedByDisconnect: true, acousticPeak: peak)
            return
        }

        // 无运动候选：声峰独立定爻，合成一个来源标记为 sound 的候选走同一套映射。
        guard now - roundStart >= 0.15 else { return }
        lastImpactCommitAt = now
        let result = TossMotionDetector.Result(
            peakRotation: 0, peakAccel: 0, duration: now - roundStart,
            detail: String(format: "落地声峰 %.3f（声学独立触发）", peak),
            source: "sound"
        )
        tossCandidate = result
        tossCandidateAt = now
        roundTask?.cancel()
        commitTossFromMotion(confirmedByDisconnect: true, acousticPeak: peak)
    }

    // MARK: - 流程

    func start() {
        isSimulated = NoHeadphoneSettings.shared.enabled
        if !isSimulated {
            guard headphone.isAvailable else {
                notice = "此设备不支持耳机运动服务；可在设置页开启无耳机模式"
                return
            }
        }
        simTask?.cancel()
        simTask = nil
        gestureBits = []
        throwBits = []
        gestureEvidence = []
        throwEvidence = []
        result = nil
        revealRecord = nil
        collectedLines = Array(repeating: -1, count: 6)
        step = 0
        roundImpactPeak = nil
        impactCount = 0
        audioPeak = 0
        phase = .casting
        clearCharts()
        recognizer.reset()
        currentSession = nil
        sessionLogger.begin(question: question, mode: mode.rawValue)
        logger.log("cast_start", source: "app", [
            "mode": mode.rawValue,
            "question": question,
            "simulated": isSimulated
        ])

        if mode.gestureCount > 0 {
            beginGestureStage()
        } else {
            beginThrowStage()
        }
    }

    private func beginGestureStage() {
        stage = .gesture
        step = 0
        motionPoints = []
        stepGuide = CastRitual.guide(index: 0, isToss: false)
        FeedbackManager.shared.play(.cue)
        if isSimulated {
            notice = "无耳机模式 · 动作与卦象由本地模拟生成"
        } else {
            if !headphone.isActive { _ = headphone.start() }
            notice = headphoneConnected
                ? "双耳佩戴，按六步提示做动作"
                : "请戴上支持运动数据的 AirPods（当前验证设备：AirPods Pro 2）"
        }
        liveHint = stepGuide.hint
        // 只有显式开启「无耳机模式」才跑模拟脚本；真实起卦必须等用户做动作。
        if isSimulated { startSimulation() }
    }

    private func beginThrowStage() {
        stage = .throwSound
        step = 0
        lastImpactCommitAt = 0
        stepGuide = CastRitual.guide(index: 0, isToss: true)
        if isSimulated {
            notice = "无耳机模式 · 掷下与落地声由本地模拟生成"
        } else {
            if !headphone.isActive { _ = headphone.start() }
            startAudioProbe()
        }
        tossDetector.reset()
        notice = isSimulated
            ? "无耳机模式 · 掷下与落地声由本地模拟生成"
            : "戴上耳机，按六步提示掷下（离耳即确认一次）"
        // 纯掷卦没有前置的静心阶段，模拟脚本需要从这里启动。
        if isSimulated, mode.gestureCount == 0 { startSimulation() }
        prepareTossRound()
    }

    /// 麦克风只用于取落地声峰值；失败或拒绝时自动退回纯运动轨迹，不阻断起卦。
    private func startAudioProbe() {
        audio.requestPermission { [weak self] granted in
            guard let self = self else { return }
            Task { @MainActor in
                guard !self.isSimulated, self.stage == .throwSound else { return }
                guard granted else {
                    self.audioAvailable = false
                    self.notice = "未授权麦克风，继续用运动轨迹定爻"
                    return
                }
                self.audio.thresholdFloor = ImpactSettings.shared.floor
                do {
                    try self.audio.start()
                    self.audioAvailable = true
                    self.sessionLogger.setAudioThreshold(Double(self.audio.currentThreshold))
                    self.notice = "落地声已接入 · 与运动轨迹共同定爻"
                } catch {
                    self.audioAvailable = false
                    self.notice = "麦克风不可用，继续用运动轨迹定爻"
                }
            }
        }
    }

    private func acceptGesture(_ g: GestureRecognizer.Result) {
        guard stage == .gesture, step < mode.gestureCount, !finalizing else { return }
        finalizing = true
        gestureBits.append(g.bit)
        // 融合模式下静心摇卦定上卦（位置 3...5），其余模式从初爻顺序填
        let lineIndex = mode == .blend ? 3 + step : step
        if collectedLines.indices.contains(lineIndex) { collectedLines[lineIndex] = g.bit }
        gestureEvidence.append(LineEvidence(
            source: "motion", label: g.label, detail: g.detail, bit: g.bit,
            phase: "gesture"
        ))
        logger.log("cast_gesture", source: "app", [
            "label": g.label, "detail": g.detail, "bit": g.bit
        ])
        sessionLogger.logEvent("gesture", [
            "label": g.label, "detail": g.detail, "bit": g.bit, "index": step
        ])
        step += 1
        if stage == .gesture {
            stepGuide = CastRitual.guide(index: step, isToss: false)
            FeedbackManager.shared.play(.cue)
        }
        liveHint = "\(g.label) → \(g.bit == 1 ? "阳爻" : "阴爻")"
        finalizing = false

        if step >= mode.gestureCount {
            if mode.tossCount > 0 { beginThrowStage() }
            else { finish() }
        }
    }

    // MARK: - 运动轨迹判定掷下（与落地声峰值共同定爻）

    private func prepareTossRound() {
        roundStart = Date().timeIntervalSince1970
        tossCandidate = nil
        tossTimedOut = false
        roundImpactPeak = nil
        roundImpactAt = 0
        finalizing = false
        tossConfirmTask?.cancel()
        if stage == .throwSound { stepGuide = CastRitual.guide(index: step, isToss: true) }
        liveHint = stepGuide.hint
        roundTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard !Task.isCancelled, self.stage == .throwSound, !self.finalizing,
                  self.tossCandidate == nil else { return }
            self.tossTimedOut = true
            self.liveHint = self.audioAvailable
                ? "没听到落地声——用力扔到桌面上，或点「重扔一次」（已定爻保留）"
                : "麦克风未接入，无法用落地声定爻——请允许麦克风，或点「重扔一次」"
        }
    }

    /// 超时后原地重试本爻：只清掷下检测的瞬时状态，不动已定爻与已采集的动作。
    func retryToss() {
        guard stage == .throwSound, !finalizing else { return }
        roundTask?.cancel()
        tossConfirmTask?.cancel()
        tossCandidate = nil
        tossTimedOut = false
        roundImpactPeak = nil
        roundImpactAt = 0
        tossDetector.reset()
        prepareTossRound()
    }

    private func handleTossCandidate(_ result: TossMotionDetector.Result) {
        guard stage == .throwSound, tossCandidate == nil, !finalizing else { return }
        roundTask?.cancel()
        tossTimedOut = false
        tossCandidate = result
        tossCandidateAt = Date().timeIntervalSince1970
        liveHint = "检测到掷下轨迹，等待离耳确认…"
        // 没有断流也照常提交，保证只剩一只耳机或连接未断时流程不卡死。
        tossConfirmTask?.cancel()
        tossConfirmTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled, self.tossCandidate != nil else { return }
            self.commitTossFromMotion(confirmedByDisconnect: false)
        }
    }

    private func confirmTossOnDisconnect() {
        guard stage == .throwSound else { return }
        guard let candidate = tossCandidate else {
            liveHint = "耳机离耳，但没捕到明显的掷下轨迹，请加大幅度"
            return
        }
        guard Date().timeIntervalSince1970 - tossCandidateAt <= 2.0 else { return }
        tossConfirmTask?.cancel()
        // 重新取一次，避免候选已被超时任务清空。
        guard tossCandidate?.detail == candidate.detail else { return }
        commitTossFromMotion(confirmedByDisconnect: true)
    }

    private func commitTossFromMotion(confirmedByDisconnect: Bool, acousticPeak: Float? = nil) {
        guard let result = tossCandidate else { return }
        if let acousticPeak { roundImpactPeak = acousticPeak }
        tossConfirmTask?.cancel()
        tossCandidate = nil
        finalizing = true

        let latency = max(0, tossCandidateAt - roundStart)
        // 声音是「此时此刻」的变量：本轮声压峰值参与该爻的确定性映射。
        // 声学独立触发时运动峰为 0，声峰与延迟仍提供确定的散列输入。
        let soundTerm = roundImpactPeak.map { Int($0 * 10000) } ?? 0
        let bit = (Int(result.peakRotation * 10) + Int(result.peakAccel * 100)
                   + Int(latency * 10) + soundTerm) % 2
        let soundText = roundImpactPeak.map { String(format: "声峰 %.3f", $0) } ?? "无声峰"
        let sourceLabel = result.source == "sound" ? "sound"
            : (roundImpactPeak == nil ? "motion" : "motion+sound")
        let confirmText = result.source == "sound" ? "声学确认"
            : (confirmedByDisconnect ? "离耳确认" : "轨迹确认")
        throwBits.append(bit)
        // 融合模式下掷耳定下卦（位置 0...2），其余模式从初爻顺序填
        if collectedLines.indices.contains(step) { collectedLines[step] = bit }
        throwEvidence.append(LineEvidence(
            source: sourceLabel,
            label: "第 \(step + 1) 次掷下",
            detail: String(format: "%@ · 延迟 %.2fs · %@ · %@ · %@",
                           result.detail, latency, soundText, confirmText,
                           isSimulated ? "模拟" : "实测"),
            bit: bit,
            phase: "toss"
        ))
        logger.log("cast_throw_motion", source: "app", [
            "peak_rotation": result.peakRotation,
            "peak_accel": result.peakAccel,
            "duration": result.duration,
            "latency": latency,
            "audio_peak": roundImpactPeak ?? 0,
            "audio_at": roundImpactAt,
            "disconnect": confirmedByDisconnect,
            "trigger": result.source,
            "simulated": isSimulated,
            "bit": bit
        ])
        sessionLogger.logEvent("throw", [
            "index": step,
            "source": sourceLabel,
            "trigger": result.source,
            "count": 1,
            "peak": result.peakRotation,
            "peak_rotation": result.peakRotation,
            "peak_accel": result.peakAccel,
            "duration": result.duration,
            "latency": latency,
            "audio_peak": roundImpactPeak ?? 0,
            "disconnect": confirmedByDisconnect,
            "simulated": isSimulated,
            "bit": bit
        ])
        step += 1
        if stage == .throwSound { stepGuide = CastRitual.guide(index: step, isToss: true) }
        liveHint = "\(result.detail) · \(soundText) → \(bit == 1 ? "阳爻" : "阴爻")"
        finalizing = false

        if step >= mode.tossCount { finish() }
        else { prepareTossRound() }
    }

    private func finish() {
        roundTask?.cancel()
        tossConfirmTask?.cancel()
        tossCandidate = nil
        tossTimedOut = false
        tossDetector.reset()
        let lines: [Int]
        let evidence: [LineEvidence]
        switch mode {
        case .wear:
            lines = gestureBits
            evidence = gestureEvidence
        case .toss:
            lines = throwBits
            evidence = throwEvidence
        case .blend:
            // 爻序仍是下卦在前；证据按真实操作先后存：先静心动作，后掷下。
            lines = throwBits + gestureBits
            evidence = gestureEvidence + throwEvidence
        }

        let record = CastRecord(
            question: question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? "心中所问" : question,
            mode: mode,
            lines: lines,
            evidence: evidence
        )
        result = record
        phase = .result
        stage = .none
        // 触发全屏卜卦动画，用真实采集的 lines 揭晓
        revealRecord = record
        // 先落盘尾部采样，再停探针；顺序反了会漏掉最后一次掷下的波形。
        flushCharts()
        flushAudio()
        sessionLogger.setAudioThreshold(Double(audio.currentThreshold))
        if audio.isRunning { audio.stop() }
        audioAvailable = false
        if headphone.isActive { headphone.stop() }
        logger.log("cast_result", source: "app", [
            "number": record.hexagram.number,
            "name": record.hexagram.name,
            "lines": lines.map(String.init).joined()
        ])
        let meta = sessionLogger.finish(record: record)
        sessions.save(meta)
        // 卦象历史与曲线快照一并落盘：历史页可回看，不再依赖结果页 appear 时机。
        history.save(record)
        currentSession = meta
    }

    // MARK: - 无耳机模式（设置页显式开启）

    private func startSimulation() {
        guard isSimulated else { return }
        simTask?.cancel()
        simTask = Task { @MainActor in
            if stage == .gesture {
                for i in 0..<mode.gestureCount {
                    guard !Task.isCancelled, stage == .gesture else { return }
                    let guide = CastRitual.gestureSteps[i % CastRitual.gestureSteps.count]
                    liveHint = "无耳机模式 · \(guide.hint)"
                    await emitSimulatedMotion(axis: i % 3, peak: 7.2)
                    guard !Task.isCancelled, stage == .gesture else { return }
                    let bit = Int(Date().timeIntervalSince1970 * 1000) % 2
                    acceptGesture(GestureRecognizer.Result(
                        label: guide.action,
                        detail: "模拟 · \(guide.action)",
                        bit: bit
                    ))
                    try? await Task.sleep(nanoseconds: 380_000_000)
                }
            }

            if stage == .throwSound {
                for i in 0..<mode.tossCount {
                    guard !Task.isCancelled, stage == .throwSound else { return }
                    let guide = CastRitual.tossSteps[i % CastRitual.tossSteps.count]
                    liveHint = "无耳机模式 · \(guide.hint)"
                    await emitSimulatedMotion(axis: 1, peak: 11.4)
                    guard !Task.isCancelled, stage == .throwSound else { return }
                    roundImpactPeak = 0.034 + Float(i % 3) * 0.004
                    roundImpactAt = Date().timeIntervalSince1970
                    impactCount = i + 1
                    // 模拟模式也要有可回放的落地声曲线，走势与声压峰值一致。
                    await emitSimulatedAudio(peak: roundImpactPeak ?? 0.034)
                    let result = TossMotionDetector.Result(
                        peakRotation: 10.6, peakAccel: 2.9, duration: 0.8,
                        detail: "模拟 \(guide.action)"
                    )
                    handleTossCandidate(result)
                    try? await Task.sleep(nanoseconds: 220_000_000)
                    guard !Task.isCancelled, stage == .throwSound else { return }
                    commitTossFromMotion(confirmedByDisconnect: true)
                    try? await Task.sleep(nanoseconds: 380_000_000)
                }
            }
        }
    }

    private func emitSimulatedMotion(axis: Int, peak: Double) async {
        let t0 = Date().timeIntervalSince1970
        for i in 0..<24 {
            guard !Task.isCancelled else { return }
            let value = peak * abs(sin(Double(i) / 24.0 * .pi * 3))
            let x = axis == 0 ? value : 0
            let y = axis == 1 ? value : 0
            let z = axis == 2 ? value : 0
            push(WavePoint(t0 + Double(i) * 0.02, x, y, z))
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    /// 模拟落地声：短促尖峰，方便在无耳机模式下也能看到并回放声压曲线。
    private func emitSimulatedAudio(peak: Float) async {
        let t0 = Date().timeIntervalSince1970
        for i in 0..<12 {
            guard !Task.isCancelled else { return }
            let envelope = sin(Double(i + 1) / 13.0 * .pi)
            pushAudio(Float(Double(peak) * envelope))
            try? await Task.sleep(nanoseconds: 20_000_000)
        }
    }

    func cancel() {
        simTask?.cancel()
        simTask = nil
        roundTask?.cancel()
        tossConfirmTask?.cancel()
        tossCandidate = nil
        tossTimedOut = false
        roundImpactPeak = nil
        lastImpactCommitAt = 0
        tossDetector.reset()
        if audio.isRunning { audio.stop() }
        audioAvailable = false
        if headphone.isActive { headphone.stop() }
        clearCharts()
        phase = .setup
        stage = .none
        step = 0
        collectedLines = Array(repeating: -1, count: 6)
        revealRecord = nil
        notice = "已取消，可重新开始"
    }

    /// 从结果页返回起卦页：卦象已落盘，不清空所问之事。
    func backFromResult() {
        result = nil
        revealRecord = nil
        phase = .setup
        step = 0
        tossTimedOut = false
        collectedLines = Array(repeating: -1, count: 6)
        stepGuide = CastRitual.gestureSteps[0]
        notice = "已返回起卦页，可重新起卦"
    }

    func restart() {
        simTask?.cancel()
        simTask = nil
        roundTask?.cancel()
        tossConfirmTask?.cancel()
        tossCandidate = nil
        tossTimedOut = false
        roundImpactPeak = nil
        lastImpactCommitAt = 0
        tossDetector.reset()
        if audio.isRunning { audio.stop() }
        audioAvailable = false
        if headphone.isActive { headphone.stop() }
        clearCharts()
        phase = .setup
        result = nil
        revealRecord = nil
        collectedLines = Array(repeating: -1, count: 6)
        stepGuide = CastRitual.gestureSteps[0]
        question = ""
        notice = "请先把支持运动数据的 AirPods 连接到这台 iPhone（当前验证设备：AirPods Pro 2）"
    }
}
