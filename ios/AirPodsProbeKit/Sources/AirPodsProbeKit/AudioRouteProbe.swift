import Foundation
#if canImport(AVFoundation)
import AVFoundation
#endif

/// 监听音频输出路由变化。不主动改 category，避免干扰耳机运动采样。
/// 公开 API 只能告诉你"蓝牙输出在不在"，看不到左右耳单独状态。
public final class AudioRouteProbe {

    private let logger: ProbeLogger
    private var observer: NSObjectProtocol?

    public private(set) var outputs: [String] = []
    public private(set) var changeCount = 0
    public var onUpdate: (() -> Void)?

    public init(logger: ProbeLogger) {
        self.logger = logger
    }

    public func start() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        outputs = Self.describe(session.currentRoute.outputs)
        changeCount = 0
        observer = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self = self else { return }
            let s = AVAudioSession.sharedInstance()
            let previous = Self.describe(s.currentRoute.outputs)
            self.outputs = previous
            self.changeCount += 1

            var reason = "unknown"
            if let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
               let r = AVAudioSession.RouteChangeReason(rawValue: raw) {
                reason = Self.reasonText(r)
            }
            self.logger.log("route", source: "audio", [
                "reason": reason,
                "outputs": previous
            ])
            self.notify()
        }
        logger.log("route_snapshot", source: "audio", ["outputs": outputs])
        notify()
        #else
        outputs = ["macOS: AVAudioSession 不可用"]
        notify()
        #endif
    }

    public func stop() {
        #if os(iOS)
        if let observer = observer {
            NotificationCenter.default.removeObserver(observer)
            self.observer = nil
        }
        #endif
    }

    private func notify() {
        DispatchQueue.main.async { [weak self] in self?.onUpdate?() }
    }

    #if os(iOS)
    private static func describe(_ ports: [AVAudioSessionPortDescription]) -> [String] {
        ports.map { "\($0.portName)[\($0.portType.rawValue)]" }
    }

    private static func reasonText(_ reason: AVAudioSession.RouteChangeReason) -> String {
        switch reason {
        case .unknown: return "unknown"
        case .newDeviceAvailable: return "newDeviceAvailable"
        case .oldDeviceUnavailable: return "oldDeviceUnavailable"
        case .categoryChange: return "categoryChange"
        case .override: return "override"
        case .wakeFromSleep: return "wakeFromSleep"
        case .noSuitableRouteForCategory: return "noSuitableRoute"
        case .routeConfigurationChange: return "routeConfigurationChange"
        @unknown default: return "future"
        }
    }
    #endif
}
