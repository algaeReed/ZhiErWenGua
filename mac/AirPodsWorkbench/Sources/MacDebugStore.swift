import Foundation
import Combine

/// macOS 调试页数据层：只读取公开 API；不可用能力明确标记，不伪造数值。
@MainActor
final class MacDebugStore: ObservableObject {
    @Published var connected = false
    @Published var motionAvailable = false
    @Published var motionActive = false
    @Published var samples = 0
    @Published var rate: Double = 0
    @Published var summary = "尚未开始"
    @Published var events: [String] = []
    @Published var logLines: [String] = []

    // 实时动作检测（调试设置页展示，复用正式起卦的识别器与阈值）
    @Published var detectedAction = "等待动作"
    @Published var detectedDetail = ""
    @Published var detectedHistory: [String] = []
    @Published var lastToss = "尚未检测"
    @Published var peakX: Double = 0
    @Published var peakY: Double = 0
    @Published var peakZ: Double = 0

    // 逐动作调试：聚焦某一项敏感度时，单独统计该项的命中。
    @Published var focusedCueRaw: String? = nil
    @Published var focusHits = 0
    @Published var focusDetail = ""

    /// 哪些动作有独立轨迹模型；其余四项无独立模型（复用掷下算法、门槛独立）。
    static func hasIndependentModel(_ cue: EarbudAnimationCue) -> Bool {
        switch cue {
        case .nod, .tilt, .shake, .swing, .drop: return true
        case .lift, .flip, .rebox, .settle: return false
        }
    }

    private static func cue(fromLabel label: String) -> EarbudAnimationCue? {
        switch label {
        case "点头": return .nod
        case "侧倾": return .tilt
        case "摇头": return .shake
        case "甩动": return .swing
        case "掷下": return .drop
        default: return nil
        }
    }

    let logger: ProbeLogger
    private let headphone: HeadphoneMotionProbe
    private var pollTask: Task<Void, Never>?
    private let gestureRecognizer = GestureRecognizer()
    private let tossDetector = TossMotionDetector()
    private var lastPeakFlush: TimeInterval = 0

    init() {
        let docs = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        try? FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        logger = ProbeLogger(fileURL: docs.appendingPathComponent("divination-macos-debug.jsonl"))
        headphone = HeadphoneMotionProbe(logger: logger)
        motionAvailable = headphone.isAvailable
        connected = headphone.connectionActive

        headphone.onUpdate = { [weak self] in
            Task { @MainActor in self?.sync() }
        }
        headphone.onConnectionChange = { [weak self] isOn in
            Task { @MainActor in
                self?.connected = isOn
                self?.addLog(type: "connection", detail: isOn ? "耳机已连接" : "耳机已断开")
            }
        }
        headphone.onSample = { [weak self] sample in
            guard let self else { return }
            self.gestureRecognizer.consume(sample)
            self.tossDetector.consume(sample)
            if sample.t - self.lastPeakFlush >= 0.1 {
                self.lastPeakFlush = sample.t
                self.peakX = abs(sample.rx)
                self.peakY = abs(sample.ry)
                self.peakZ = abs(sample.rz)
            }
        }
        gestureRecognizer.onGesture = { [weak self] g in
            guard let self else { return }
            self.recordAction(g.label, detail: g.detail)
            self.noteFocusHit(label: g.label, detail: g.detail)
        }
        gestureRecognizer.onWeakMotion = { [weak self] hint in
            guard let self else { return }
            self.detectedDetail = hint
        }
        tossDetector.onCandidate = { [weak self] r in
            guard let self else { return }
            self.lastToss = r.detail
            self.recordAction("掷下", detail: r.detail)
            self.noteFocusHit(label: "掷下", detail: r.detail)
        }
        tossDetector.onWeakMotion = { [weak self] hint in
            guard let self else { return }
            self.detectedDetail = hint
        }
        sync()
        reloadLogs()
    }

    private func recordAction(_ label: String, detail: String) {
        detectedAction = label
        detectedDetail = detail
        detectedHistory.insert("\(stamp()) \(label) · \(detail)", at: 0)
        if detectedHistory.count > 8 { detectedHistory.removeLast() }
        addLog(type: "gesture_detected", detail: "\(label) · \(detail)")
    }

    /// 聚焦调试：只有识别动作与当前聚焦项一致时才计数。
    private func noteFocusHit(label: String, detail: String) {
        guard let raw = focusedCueRaw,
              let cue = Self.cue(fromLabel: label),
              cue.rawValue == raw else { return }
        focusHits += 1
        focusDetail = "\(stamp()) \(detail)"
    }

    /// 开始/停止某一项的单独调试。切换项时清空该项计数。
    func toggleFocus(_ cue: EarbudAnimationCue) {
        if focusedCueRaw == cue.rawValue {
            focusedCueRaw = nil
            focusHits = 0
            focusDetail = ""
        } else {
            focusedCueRaw = cue.rawValue
            focusHits = 0
            focusDetail = ""
            if !motionActive { startMotion() }
        }
    }

    private func stamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: Date())
    }

    func clearDetections() {
        detectedHistory = []
        detectedAction = motionActive ? "等待动作" : "已停止"
        detectedDetail = ""
        lastToss = "尚未检测"
    }

    var exportURL: URL { logger.fileURL }

    func startMotion() {
        guard motionAvailable else {
            addLog(type: "motion_error", detail: "此 Mac 不支持耳机运动服务")
            return
        }
        if !headphone.isActive { _ = headphone.start() }
        motionActive = true
        gestureRecognizer.reset()
        tossDetector.reset()
        detectedAction = "等待动作"
        detectedDetail = ""
        lastToss = "尚未检测"
        peakX = 0; peakY = 0; peakZ = 0
        sync()
        addLog(type: "motion_start", detail: "请求耳机运动数据")
        pollTask?.cancel()
        pollTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                sync()
            }
        }
    }

    func stopMotion() {
        pollTask?.cancel()
        pollTask = nil
        headphone.stop()
        motionActive = false
        detectedAction = "已停止"
        detectedDetail = ""
        sync()
        addLog(type: "motion_stop", detail: "共 \(samples) 条样本")
    }

    func markEvent() {
        headphone.mark("manual_mark")
        addLog(type: "experiment_event", detail: "manual_mark")
    }

    func refresh() {
        sync()
        reloadLogs()
    }

    private func sync() {
        samples = headphone.sampleCount
        rate = headphone.estimatedRate
        summary = headphone.lastSummary
        events = headphone.connectionEvents
        connected = headphone.connectionActive
    }

    private func addLog(type: String, detail: String) {
        logger.log(type, source: "debug", ["detail": detail])
        reloadLogs()
    }

    private func reloadLogs() {
        logLines = logger.readAll()
            .split(separator: "\n")
            .suffix(80)
            .map(String.init)
            .reversed()
    }
}
