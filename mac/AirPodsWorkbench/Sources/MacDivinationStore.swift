import Foundation
import Combine
import AppKit

enum MacCastPhase: String {
    case setup, casting, result
}

enum MacCastStage: String {
    case none, gesture, throwSound
}

/// macOS 用户端占卜数据层：只保留真实采集与成卦，不暴露任何调试入口。
/// 日志仍静默写入本地，供开发期复核，界面不展示。
@MainActor
final class MacDivinationStore: ObservableObject {
    let headphone: HeadphoneMotionProbe
    let audio: ImpactAudioProbe

    private let logger: ProbeLogger
    private let recognizer = GestureRecognizer()
    private let tossDetector = TossMotionDetector()
    private let sessionLogger = CastSessionLogger()
    private let broadcast = AirPodsBroadcastProbe()
    private let systemBatteryProbe = MacSystemBatteryProbe()
    let sessions = CastSessionIndex()
    let history = DivinationHistory()
    @Published var currentSession: CastSessionMeta?

    @Published var phase: MacCastPhase = .setup
    @Published var mode: CastMode = .blend
    @Published var question = ""
    @Published var stage: MacCastStage = .none
    @Published var step = 0
    @Published var notice = "请把支持运动数据的 AirPods 连接到这台 Mac（当前验证设备：AirPods Pro 2）"
    @Published var liveHint = ""
    /// 掷下 8 秒未捕获时置起，采集中页显示「重扔一次」，不丢已定爻。
    @Published var tossTimedOut = false
    @Published var result: CastRecord?
    @Published var revealRecord: CastRecord?
    @Published var collectedLines: [Int] = Array(repeating: -1, count: 6)
    @Published var headphoneConnected = false
    /// 首页耳机状态：连接来自运动管理器；电量为系统蓝牙报告真实值，型号/佩戴为广播近似值。
    @Published var deviceInfo = AirPodsBroadcastInfo()
    @Published var systemBattery = MacSystemBatteryInfo()
    @Published var bluetoothReady = false

    /// 首页连接状态：实时连接监听优先，系统轮询兜底。
    /// - 运动管理器 connection 回调是真监听，首页已常驻启用，断连当帧即可反映。
    /// - 系统蓝牙报告每 30 秒轮询，滞后；仅当运动监听未启用/不支持时才用它兜底。
    /// - 广播探针没有丢失回调，状态会粘住，绝不参与连接判定。
    var deviceConnected: Bool {
        if headphone.connectionMonitoringActive { return headphoneConnected }
        return systemBattery.deviceConnected || headphoneConnected
    }
    @Published var stepGuide: CastStepGuide = CastRitual.gestureSteps[0] {
        didSet { tossDetector.activeCue = stepGuide.cue }
    }
    @Published var isSimulated = false
    @Published var audioAvailable = false
    @Published var impactCount = 0

    // 与 iOS 同源的整场曲线缓存；20Hz 批量落盘，结果页/历史页共用回放组件。
    @Published var motionPoints: [WavePoint] = []
    private var pendingMotion: [WavePoint] = []
    private var pendingAudio: [WavePoint] = []
    private var lastChartFlush: TimeInterval = 0
    private var lastAudioFlush: TimeInterval = 0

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
    private var roundImpactPeak: Float?
    private var roundImpactAt: TimeInterval = 0
    /// 上次声学定爻时刻，用于过滤同一次掷下的弹跳二次撞击。
    private var lastImpactCommitAt: TimeInterval = 0
    private var simTask: Task<Void, Never>?

    init() {
        let docs = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        try? FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        logger = ProbeLogger(fileURL: docs.appendingPathComponent("divination-macos.jsonl"))
        headphone = HeadphoneMotionProbe(logger: logger)
        audio = ImpactAudioProbe(logger: logger)
        audio.thresholdFloor = ImpactSettings.shared.floor
        headphoneConnected = headphone.connectionActive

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
                // 连接变化立即刷新系统报告，不等 30 秒轮询，让电量与连接同步更新。
                self.systemBatteryProbe.refresh()
                if !connected {
                    self.confirmTossOnDisconnect()
                } else if self.stage == .throwSound {
                    self.notice = "耳机已连接，做下一次掷下动作"
                }
            }
        }
        recognizer.onGesture = { [weak self] g in
            Task { @MainActor in self?.acceptGesture(g) }
        }
        recognizer.onWeakMotion = { [weak self] text in
            Task { @MainActor in self?.liveHint = text }
        }
        tossDetector.onCandidate = { [weak self] r in
            Task { @MainActor in self?.handleTossCandidate(r) }
        }
        tossDetector.onWeakMotion = { [weak self] text in
            Task { @MainActor in self?.liveHint = text }
        }

        broadcast.onUpdate = { [weak self] in
            guard let self = self else { return }
            self.deviceInfo = self.broadcast.info
            self.bluetoothReady = self.broadcast.info.fromBroadcast
        }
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
                "raw07": d.lastType07Hex,
                "note": d.note
            ])
        }
        // macOS 公开 API 无系统级蓝牙连接事件回调（registerForConnectionEvents 仅 iOS）。
        // 断开检测靠 system_profiler 每 30 秒轮询 + 起卦期运动管理器 delegate 监听。
        broadcast.start()

        // 系统蓝牙报告是 macOS 上可靠的电量来源；每 30 秒刷新一次。
        systemBatteryProbe.onUpdate = { [weak self] in
            guard let self = self else { return }
            self.systemBattery = self.systemBatteryProbe.info
            self.logger.log("system_battery", source: "system_profiler", [
                "device": self.systemBattery.deviceName,
                "left": self.systemBattery.left as Any,
                "right": self.systemBattery.right as Any,
                "case": self.systemBattery.caseBattery as Any,
                "diagnostic": self.systemBatteryProbe.lastDiagnostic
            ])
        }
        systemBatteryProbe.start()

        // 首页即启用连接状态监听（不采运动数据），断连实时可见，不再等系统轮询。
        headphone.startConnectionMonitoring()
        headphoneConnected = headphone.connectionActive
        logger.log("connection_monitor", source: "headphone", [
            "active": headphone.connectionMonitoringActive,
            "connected": headphoneConnected
        ])
    }

    deinit {
        broadcast.stop()
        systemBatteryProbe.stop()
    }

    // MARK: - 曲线缓存

    private func push(_ point: WavePoint) {
        pendingMotion.append(point)
        let now = Date().timeIntervalSince1970
        guard now - lastChartFlush >= 0.05 else { return }
        lastChartFlush = now
        flushCharts()
    }

    private func flushCharts() {
        guard !pendingMotion.isEmpty else { return }
        sessionLogger.logMotion(pendingMotion)
        motionPoints.append(contentsOf: pendingMotion)
        pendingMotion.removeAll()
        if motionPoints.count > 360 { motionPoints.removeFirst(motionPoints.count - 360) }
    }

    private func pushAudio(_ rms: Float) {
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

    private func clearCharts() {
        motionPoints = []
        pendingMotion = []
        pendingAudio = []
    }

    // MARK: - 流程

    func start() {
        isSimulated = NoHeadphoneSettings.shared.enabled
        if !isSimulated {
            guard headphone.isAvailable else {
                notice = "此 Mac 不支持耳机运动服务；可在设置页开启无耳机模式"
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
        phase = .casting
        recognizer.reset()
        clearCharts()
        currentSession = nil
        sessionLogger.begin(question: question, mode: mode.rawValue)
        logger.log("cast_start", source: "app", [
            "mode": mode.rawValue, "question": question, "simulated": isSimulated
        ])

        if mode.gestureCount > 0 {
            beginGestureStage()
        } else {
            beginThrowStage()
        }
    }

    /// 六步动作提示音：只在静心摇卦阶段播放，掷下阶段保持安静以免干扰落地声采集。
    private func playStepCue() {
        guard let url = Bundle.main.url(forResource: "fx_line", withExtension: "wav"),
              let sound = NSSound(contentsOf: url, byReference: false) else { return }
        sound.volume = 0.35
        sound.play()
    }

    private func beginGestureStage() {
        stage = .gesture
        step = 0
        stepGuide = CastRitual.guide(index: 0, isToss: false)
        playStepCue()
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
            notice = "戴上耳机，按六步提示掷下（离耳即确认一次）"
        }
        tossDetector.reset()
        // 纯掷卦没有前置的静心阶段，模拟脚本需要从这里启动。
        if isSimulated, mode.gestureCount == 0 { startSimulation() }
        prepareTossRound()
    }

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
                do {
                    self.audio.thresholdFloor = ImpactSettings.shared.floor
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
        let lineIndex = mode == .blend ? 3 + step : step
        if collectedLines.indices.contains(lineIndex) { collectedLines[lineIndex] = g.bit }
        gestureEvidence.append(LineEvidence(
            source: "motion", label: g.label, detail: g.detail, bit: g.bit,
            phase: "gesture"
        ))
        logger.log("cast_gesture", source: "app", [
            "label": g.label, "bit": g.bit, "index": step
        ])
        step += 1
        if stage == .gesture {
            stepGuide = CastRitual.guide(index: step, isToss: false)
            playStepCue()
        }
        liveHint = "\(g.label) → \(g.bit == 1 ? "阳爻" : "阴爻")"
        finalizing = false

        if step >= mode.gestureCount {
            if mode.tossCount > 0 { beginThrowStage() } else { finish() }
        }
    }

    // MARK: - 运动轨迹判定掷下

    /// 落地声峰值：掷下阶段的声音是独立触发源。
    /// E6b 实测：摘机即断流，运动峰值常采不到；但麦克风不受断流影响，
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

    private func prepareTossRound() {
        roundStart = Date().timeIntervalSince1970
        tossCandidate = nil
        tossTimedOut = false
        roundImpactPeak = nil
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
        lastImpactCommitAt = 0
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
        let soundTerm = roundImpactPeak.map { Int($0 * 10000) } ?? 0
        let bit = (Int(result.peakRotation * 10) + Int(result.peakAccel * 100)
                   + Int(latency * 10) + soundTerm) % 2
        let soundText = roundImpactPeak.map { String(format: "声峰 %.3f", $0) } ?? "无声峰"
        let sourceLabel = result.source == "sound" ? "sound"
            : (roundImpactPeak == nil ? "motion" : "motion+sound")
        let confirmText = result.source == "sound" ? "声学确认"
            : (confirmedByDisconnect ? "离耳确认" : "轨迹确认")
        throwBits.append(bit)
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
            "peak": result.peakRotation,
            "latency": latency,
            "audio_peak": roundImpactPeak ?? 0,
            "disconnect": confirmedByDisconnect,
            "trigger": result.source,
            "simulated": isSimulated,
            "bit": bit
        ])
        step += 1
        if stage == .throwSound { stepGuide = CastRitual.guide(index: step, isToss: true) }
        liveHint = "\(soundText) → \(bit == 1 ? "阳爻" : "阴爻") · 已定 \(step) / \(mode.tossCount)"
        finalizing = false

        if step >= mode.tossCount { finish() } else { prepareTossRound() }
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
        history.save(record)
        currentSession = meta
    }

    // MARK: - 无耳机模式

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
                        label: guide.action, detail: "模拟 · \(guide.action)", bit: bit
                    ))
                    try? await Task.sleep(nanoseconds: 180_000_000)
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
                    impactCount = i + 1
                    await emitSimulatedAudio(peak: roundImpactPeak ?? 0.034)
                    let result = TossMotionDetector.Result(
                        peakRotation: 10.6, peakAccel: 2.9, duration: 0.8,
                        detail: "模拟 \(guide.action)"
                    )
                    handleTossCandidate(result)
                    try? await Task.sleep(nanoseconds: 220_000_000)
                    guard !Task.isCancelled, stage == .throwSound else { return }
                    commitTossFromMotion(confirmedByDisconnect: true)
                    try? await Task.sleep(nanoseconds: 220_000_000)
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
        notice = "请把支持运动数据的 AirPods 连接到这台 Mac（当前验证设备：AirPods Pro 2）"
    }
}
