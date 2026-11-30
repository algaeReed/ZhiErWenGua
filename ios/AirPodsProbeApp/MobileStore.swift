import Foundation
import SwiftUI

/// iPhone 工作台的数据层：设备状态 / 传感器 / 采集 / 日志。
/// 只读取公开 API；无能力的数据一律标记 unavailable，不伪造。
@MainActor
final class MobileStore: ObservableObject {

    @Published var connected = false
    @Published var motionAvailable = false
    @Published var motionActive = false
    @Published var samples = 0
    @Published var rate: Double = 0
    @Published var summary = "尚未开始"
    @Published var events: [String] = []
    /// 公开 AVAudioSession 路由给出的端口名，替代硬编码设备名。
    @Published var audioRoute = "未知音频输出"

    // 实时动作检测（调试设置页展示，复用正式起卦的识别器与阈值）
    @Published var detectedAction = "等待动作"
    @Published var detectedDetail = ""
    @Published var detectedHistory: [String] = []
    @Published var detectedCount = 0
    @Published var lastToss = "尚未检测"
    @Published var peakX: Double = 0
    @Published var peakY: Double = 0
    @Published var peakZ: Double = 0

    // 逐动作调试：聚焦某一项敏感度时，单独统计该项的命中。
    @Published var focusedCueRaw: String? = nil
    @Published var focusHits = 0
    @Published var focusDetail = ""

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

    @Published var captureRunning = false
    @Published var captureStart: Date?
    @Published var captureSeconds = 0
    @Published var captureName = "未命名采集"
    @Published var captureRecords: [String] = []

    @Published var logFilter: DataSource? = nil
    @Published var logEntries: [LogListView.Entry] = []

    let logger: ProbeLogger
    private let headphone: HeadphoneMotionProbe
    private let routeProbe: AudioRouteProbe
    private var motionTask: Task<Void, Never>?
    private var captureTask: Task<Void, Never>?
    private let gestureRecognizer = GestureRecognizer()
    private let tossDetector = TossMotionDetector()
    private var lastPeakFlush: TimeInterval = 0

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        logger = ProbeLogger(fileURL: docs.appendingPathComponent("mobile-workbench.jsonl"))
        headphone = HeadphoneMotionProbe(logger: logger)
        routeProbe = AudioRouteProbe(logger: logger)
        routeProbe.onUpdate = { [weak self] in
            Task { @MainActor in
                self?.audioRoute = self?.routeProbe.outputs.first ?? "无音频输出"
            }
        }
        routeProbe.start()
        motionAvailable = headphone.isAvailable
        connected = headphone.connectionActive

        headphone.onUpdate = { [weak self] in
            Task { @MainActor in self?.sync() }
        }
        headphone.onConnectionChange = { [weak self] isOn in
            Task { @MainActor in
                self?.connected = isOn
                self?.addLog(type: "connection", source: .real,
                             detail: isOn ? "耳机已连接" : "耳机已断开")
            }
        }
        // onSample 已由探针切到主线程，直接驱动识别器即可。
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
            self.recordAction(g.label, detail: g.detail, source: .real)
            self.noteFocusHit(label: g.label, detail: g.detail)
        }
        gestureRecognizer.onWeakMotion = { [weak self] hint in
            guard let self else { return }
            self.detectedDetail = hint
        }
        tossDetector.onCandidate = { [weak self] r in
            guard let self else { return }
            self.lastToss = r.detail
            self.recordAction("掷下", detail: r.detail, source: .real)
            self.noteFocusHit(label: "掷下", detail: r.detail)
        }
        tossDetector.onWeakMotion = { [weak self] hint in
            guard let self else { return }
            self.detectedDetail = hint
        }
        reloadLogs()
    }

    private func recordAction(_ label: String, detail: String, source: DataSource) {
        detectedAction = label
        detectedDetail = detail
        detectedCount += 1
        detectedHistory.insert("\(stamp()) \(label) · \(detail)", at: 0)
        if detectedHistory.count > 8 { detectedHistory.removeLast() }
        addLog(type: "gesture_detected", source: source, detail: "\(label) · \(detail)")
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
        detectedCount = 0
        detectedAction = motionActive ? "等待动作" : "已停止"
        detectedDetail = ""
        lastToss = "尚未检测"
    }

    var exportURL: URL { logger.fileURL }

    // MARK: - 传感器

    func startMotion() {
        guard motionAvailable else {
            addLog(type: "motion_error", source: .unavailable, detail: "此设备不支持耳机运动服务")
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
        addLog(type: "motion_start", source: .real, detail: "请求耳机运动数据")
        motionTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                sync()
            }
        }
    }

    func stopMotion() {
        motionTask?.cancel()
        motionTask = nil
        headphone.stop()
        motionActive = false
        detectedAction = "已停止"
        detectedDetail = ""
        sync()
        addLog(type: "motion_stop", source: .real, detail: "共 \(samples) 条样本")
    }

    func markEvent(_ action: String) {
        headphone.mark(action)
        addLog(type: "experiment_event", source: .experimental, detail: action)
    }

    private func sync() {
        samples = headphone.sampleCount
        rate = headphone.estimatedRate
        summary = headphone.lastSummary
        events = headphone.connectionEvents
        connected = headphone.connectionActive
    }

    // MARK: - 采集

    func startCapture() {
        guard !captureRunning else { return }
        captureRunning = true
        captureStart = Date()
        captureSeconds = 0
        if !motionActive { startMotion() }
        logger.log("experiment_event", source: "mobile", ["action": "start", "name": captureName])
        addLog(type: "capture_start", source: .experimental, detail: captureName)
        captureTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let start = captureStart else { return }
                captureSeconds = Int(Date().timeIntervalSince(start))
            }
        }
    }

    func stopCapture() {
        captureTask?.cancel()
        captureTask = nil
        guard let start = captureStart else { return }
        let duration = Date().timeIntervalSince(start)
        captureRunning = false
        captureStart = nil
        let record = "\(captureName) · \(Int(duration))秒 · \(samples)样本"
        captureRecords.append(record)
        logger.log("experiment_event", source: "mobile", [
            "action": "stop", "name": captureName,
            "duration": duration, "samples": samples
        ])
        addLog(type: "capture_stop", source: .experimental, detail: record)
        if motionActive { stopMotion() }
    }

    // MARK: - 日志

    func reloadLogs() {
        let text = logger.readAll()
        let rows = text.split(separator: "\n").suffix(80).compactMap { line -> LogListView.Entry? in
            guard let data = line.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let type = obj["type"] as? String,
                  let iso = obj["iso"] as? String,
                  let sourceName = obj["source"] as? String else { return nil }
            let time = String(iso.suffix(12).prefix(8))
            let src: DataSource = sourceName == "headphone" ? .real :
                                 (sourceName == "mobile" ? .experimental : .experimental)
            let detail = obj.filter { ["action", "name", "detail", "state", "error"].contains($0.key) }
                .map { "\($0.key)=\($0.value)" }.joined(separator: " ")
            return LogListView.Entry(time: time, type: type, source: src, detail: detail.isEmpty ? sourceName : detail)
        }
        logEntries = rows.reversed()
    }

    private func addLog(type: String, source: DataSource, detail: String) {
        logger.log(type, source: source.rawValue, ["detail": detail])
        reloadLogs()
    }
}
