import Foundation
import CoreMotion

/// 用公开 API 读取耳机运动数据。iOS 14+ / macOS 14+。
/// 关键待验证问题：耳机离耳、握持、落地后是否还有数据。
public final class HeadphoneMotionProbe: NSObject, CMHeadphoneMotionManagerDelegate {

    /// 供占卜动作识别器消费的轻量样本，避免耦合 CoreMotion 类型。
    public struct MotionSample {
        public let t: TimeInterval
        public let rx: Double
        public let ry: Double
        public let rz: Double
        public let ax: Double
        public let ay: Double
        public let az: Double
    }

    public enum AuthState: String {
        case authorized, denied, restricted, notDetermined, unknown
    }

    private let manager = CMHeadphoneMotionManager()
    private let logger: ProbeLogger
    private let queue = OperationQueue()
    private var lastSampleTime: TimeInterval = 0
    private var uiTick = 0

    public private(set) var isAvailable = false
    public private(set) var isActive = false
    /// 首页常驻的连接监听是否开启（只监听连接状态，不采运动数据）。
    public private(set) var connectionMonitoringActive = false
    public private(set) var connectionActive = false
    public private(set) var sampleCount = 0
    public private(set) var estimatedRate: Double = 0
    public private(set) var lastSummary = "尚未开始"
    public private(set) var connectionEvents: [String] = []

    /// 每次有状态变化时回调，已切到主线程，供 SwiftUI 刷新。
    public var onUpdate: (() -> Void)?
    /// 每个运动样本回调（约 50/s），已切到主线程，供占卜动作识别器消费。
    public var onSample: ((MotionSample) -> Void)?
    /// 耳机连接状态变化，已切到主线程。
    public var onConnectionChange: ((Bool) -> Void)?

    public init(logger: ProbeLogger) {
        self.logger = logger
        super.init()
        manager.delegate = self
        queue.maxConcurrentOperationCount = 1
        isAvailable = manager.isDeviceMotionAvailable
        connectionActive = Self.safeConnectionActive(manager)
        lastSummary = "可用：\(isAvailable) / 连接：\(connectionActive)"
    }

    public var authState: AuthState {
        #if os(iOS)
        switch CMHeadphoneMotionManager.authorizationStatus() {
        case .authorized: return .authorized
        case .denied: return .denied
        case .restricted: return .restricted
        case .notDetermined: return .notDetermined
        @unknown default: return .unknown
        }
        #else
        return .authorized
        #endif
    }

    /// 只监听连接状态，不启动运动采样。首页用它做实时断连检测，
    /// 避免系统蓝牙报告 30 秒轮询的滞后。公开 API，无需麦克风权限。
    public func startConnectionMonitoring() {
        guard isAvailable else { return }
        manager.startConnectionStatusUpdates()
        connectionMonitoringActive = true
        connectionActive = Self.safeConnectionActive(manager)
        notify()
    }

    public func start() -> String {
        guard isAvailable else {
            let msg = "此设备不支持耳机运动服务"
            lastSummary = msg
            notify()
            return msg
        }

        manager.startConnectionStatusUpdates()
        connectionMonitoringActive = true
        manager.startDeviceMotionUpdates(to: queue) { [weak self] motion, error in
            guard let self = self else { return }
            if let error = error {
                self.logger.log("motion_error", source: "headphone", ["error": error.localizedDescription])
                self.lastSummary = "错误：\(error.localizedDescription)"
                self.notify()
                return
            }
            guard let m = motion else { return }
            self.handle(m)
        }

        isActive = manager.isDeviceMotionActive
        connectionActive = Self.safeConnectionActive(manager)
        lastSummary = isActive ? "采集中…" : "已请求，等待耳机连接"
        logger.log("probe_start", source: "headphone", [
            "available": isAvailable,
            "active": isActive,
            "auth": authState.rawValue
        ])
        notify()
        return lastSummary
    }

    public func stop() {
        manager.stopDeviceMotionUpdates()
        // 保留连接状态监听，首页断连检测不因一次起卦结束而失效。
        isActive = false
        connectionActive = Self.safeConnectionActive(manager)
        lastSummary = "已停止采样，共 \(sampleCount) 条样本"
        logger.log("probe_stop", source: "headphone", ["samples": sampleCount])
        notify()
    }

    /// 完整关闭（含连接监听），仅 App 退出或明确需要时调用。
    public func stopAll() {
        manager.stopDeviceMotionUpdates()
        manager.stopConnectionStatusUpdates()
        connectionMonitoringActive = false
        isActive = false
        connectionActive = false
        notify()
    }

    public func mark(_ action: String) {
        logger.log("experiment_event", source: "probe", ["action": action])
        connectionEvents.append(action)
        notify()
    }

    private func handle(_ m: CMDeviceMotion) {
        sampleCount += 1
        let now = Date().timeIntervalSince1970
        if lastSampleTime > 0 {
            let delta = now - lastSampleTime
            if delta > 0 {
                estimatedRate = estimatedRate == 0 ? 1.0 / delta : estimatedRate * 0.9 + (1.0 / delta) * 0.1
            }
        }
        lastSampleTime = now

        let sample = MotionSample(
            t: now,
            rx: m.rotationRate.x,
            ry: m.rotationRate.y,
            rz: m.rotationRate.z,
            ax: m.userAcceleration.x,
            ay: m.userAcceleration.y,
            az: m.userAcceleration.z
        )
        DispatchQueue.main.async { [weak self] in self?.onSample?(sample) }

        logger.log("motion", source: "headphone", [
            "roll": m.attitude.roll,
            "pitch": m.attitude.pitch,
            "yaw": m.attitude.yaw,
            "rx": m.rotationRate.x,
            "ry": m.rotationRate.y,
            "rz": m.rotationRate.z,
            "ax": m.userAcceleration.x,
            "ay": m.userAcceleration.y,
            "az": m.userAcceleration.z,
            "gx": m.gravity.x,
            "gy": m.gravity.y,
            "gz": m.gravity.z
        ])

        uiTick += 1
        if uiTick % 10 == 0 {
            lastSummary = String(format: "%.0f 样本/秒 · 共 %d 条", estimatedRate, sampleCount)
            notify()
        }
    }

    private func notify() {
        DispatchQueue.main.async { [weak self] in self?.onUpdate?() }
    }

    /// isConnectionStatusActive 在部分模拟器/系统版本上不存在对应 selector（真机正常）。
    /// 用 responds(to:) 做运行时保护，缺失时回退为 false，避免 unrecognized selector 崩溃。
    private static func safeConnectionActive(_ manager: CMHeadphoneMotionManager) -> Bool {
        guard manager.responds(to: Selector(("isConnectionStatusActive"))) else { return false }
        return manager.isConnectionStatusActive
    }

    // MARK: - CMHeadphoneMotionManagerDelegate

    public func headphoneMotionManagerDidConnect(_ manager: CMHeadphoneMotionManager) {
        connectionActive = true
        let text = "didConnect @ \(timestampText())"
        connectionEvents.append(text)
        logger.log("connection", source: "headphone", ["state": "connected"])
        lastSummary = text
        DispatchQueue.main.async { [weak self] in self?.onConnectionChange?(true) }
        notify()
    }

    public func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        connectionActive = false
        let text = "didDisconnect @ \(timestampText())"
        connectionEvents.append(text)
        logger.log("connection", source: "headphone", ["state": "disconnected"])
        lastSummary = text
        DispatchQueue.main.async { [weak self] in self?.onConnectionChange?(false) }
        notify()
    }

    private func timestampText() -> String {
        let d = Date()
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f.string(from: d)
    }
}
