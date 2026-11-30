import Foundation
import SwiftUI

/// macOS 工作台的数据与状态层。
/// 所有读取都来自真实系统接口；读不到就明确标记 unavailable，绝不伪造数值。
@MainActor
final class WorkbenchStore: ObservableObject {

    // MARK: - 设备与电量
    struct BatteryProbe {
        var lastUpdate: Date?
        var rawHits: [(path: String, value: String)] = []
        var rawAvailable = false
        var errorMessage: String?
        var rawJSON: String = ""
    }

    @Published var battery = BatteryProbe()
    @Published var isProbingBattery = false

    // MARK: - 日志
    @Published var logEntries: [LogListView.Entry] = []
    @Published var motionSamples = 0
    @Published var motionRate: Double = 0
    @Published var motionActive = false
    @Published var motionSummary = "尚未开始"
    @Published var motionAvailable = false
    @Published var connectionEvents: [String] = []

    // MARK: - 实验采集
    // UI 导航状态（@State 宏在本机 Xcode-beta 的 macOS 目标上失效，统一放这里）
    @Published var selection: WorkbenchPage? = .overview
    @Published var logFilter: DataSource? = nil

    @Published var experimentName = "未命名实验"
    @Published var experimentRunning = false
    @Published var experimentStart: Date?
    @Published var experimentRecords: [String] = []

    let logger: ProbeLogger
    private let headphone: HeadphoneMotionProbe
    private var motionTask: Task<Void, Never>?
    private var experimentTask: Task<Void, Never>?

    init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        logger = ProbeLogger(fileURL: docs.appendingPathComponent("workbench.jsonl"))
        headphone = HeadphoneMotionProbe(logger: logger)
        motionAvailable = headphone.isAvailable
        headphone.onUpdate = { [weak self] in
            Task { @MainActor in self?.syncHeadphone() }
        }
        headphone.onConnectionChange = { [weak self] connected in
            Task { @MainActor in
                self?.addLog(type: "connection", source: .real,
                             detail: connected ? "耳机已连接" : "耳机已断开")
            }
        }
        reloadLogs()
    }

    // MARK: - 电量探测（复用 MacProbe 的 system_profiler 逻辑）

    /// 递归找出所有电量相关字段——与原 MacProbe/Sources/MacProbe/main.swift 的 collect() 等价。
    private func collect(_ value: Any, path: String = "", into result: inout [(String, String)]) {
        if let dict = value as? [String: Any] {
            for (key, child) in dict {
                let p = path.isEmpty ? key : "\(path).\(key)"
                let k = key.lowercased()
                if k.contains("battery") || k.contains("charge") || k.contains("level") {
                    result.append((p, "\(child)"))
                }
                collect(child, path: p, into: &result)
            }
        } else if let array = value as? [Any] {
            for (index, child) in array.enumerated() {
                collect(child, path: "\(path)[\(index)]", into: &result)
            }
        }
    }

    func probeBattery() async {
        isProbingBattery = true
        defer { isProbingBattery = false }
        let raw = await Task.detached(priority: .utility) {
            runSystemCommand("/usr/bin/env", ["system_profiler", "SPBluetoothDataType", "-json"])
        }.value

        battery.rawJSON = raw
        battery.lastUpdate = Date()
        var hits: [(String, String)] = []
        if let data = raw.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) {
            collect(json, into: &hits)
        }
        battery.rawHits = hits
        battery.rawAvailable = !hits.isEmpty
        battery.errorMessage = hits.isEmpty
            ? "macOS 未暴露 AirPods 电量字段，system_profiler 中找不到 battery/charge/level。这是系统限制，不是读取失败。"
            : nil
        logger.log("raw_system_profiler", source: "macOS", ["bytes": raw.utf8.count])
        addLog(type: "battery_probe", source: hits.isEmpty ? .unavailable : .experimental,
               detail: hits.isEmpty ? "未找到电量字段" : "找到 \(hits.count) 个候选字段")
    }

    // MARK: - 运动采集

    func startMotion() {
        guard motionAvailable else {
            addLog(type: "motion_error", source: .unavailable, detail: "此设备不支持耳机运动服务")
            return
        }
        if !headphone.isActive { _ = headphone.start() }
        motionActive = true
        motionSummary = headphone.lastSummary
        addLog(type: "motion_start", source: .real, detail: "请求耳机运动数据")
        motionTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                syncHeadphone()
            }
        }
    }

    func stopMotion() {
        motionTask?.cancel()
        motionTask = nil
        headphone.stop()
        motionActive = false
        syncHeadphone()
        addLog(type: "motion_stop", source: .real, detail: "共 \(motionSamples) 条样本")
    }

    private func syncHeadphone() {
        motionSamples = headphone.sampleCount
        motionRate = headphone.estimatedRate
        motionSummary = headphone.lastSummary
        connectionEvents = headphone.connectionEvents
    }

    func markEvent(_ action: String) {
        headphone.mark(action)
        addLog(type: "experiment_event", source: .experimental, detail: action)
    }

    // MARK: - 实验采集

    func startExperiment() {
        guard !experimentRunning else { return }
        experimentRunning = true
        experimentStart = Date()
        if !motionActive { startMotion() }
        logger.log("experiment_event", source: "workbench", [
            "action": "start", "name": experimentName
        ])
        addLog(type: "experiment_start", source: .experimental, detail: experimentName)
        experimentTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let start = experimentStart else { return }
                let elapsed = Int(Date().timeIntervalSince(start))
                if experimentRecords.last?.hasPrefix("已采集") == true {
                    experimentRecords[experimentRecords.count - 1] = "已采集 \(elapsed) 秒"
                } else {
                    experimentRecords.append("已采集 \(elapsed) 秒")
                }
            }
        }
    }

    func stopExperiment() {
        experimentTask?.cancel()
        experimentTask = nil
        guard let start = experimentStart else { return }
        let duration = Date().timeIntervalSince(start)
        experimentRunning = false
        experimentStart = nil
        logger.log("experiment_event", source: "workbench", [
            "action": "stop", "name": experimentName,
            "duration": duration, "samples": motionSamples
        ])
        addLog(type: "experiment_stop", source: .experimental,
               detail: "\(experimentName) · \(Int(duration)) 秒 · \(motionSamples) 样本")
        if motionActive { stopMotion() }
    }

    var exportURL: URL { logger.fileURL }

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
            let src: DataSource = sourceName == "macOS" ? .unavailable :
                                 (sourceName == "headphone" ? .real :
                                 (sourceName == "workbench" ? .experimental : .experimental))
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

/// 全局函数，避免 @MainActor 隔离导致无法在 Task.detached 中调用。
private func runSystemCommand(_ executable: String, _ arguments: [String]) -> String {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: executable)
    task.arguments = arguments
    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = pipe
    do { try task.run() } catch { return "启动失败：\(error.localizedDescription)" }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    return String(data: data, encoding: .utf8) ?? ""
}
