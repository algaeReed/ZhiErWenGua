import Foundation
#if os(iOS)
import CoreMotion
#endif

/// 手机自身加速度，用作对照信号：判断"扔耳机的动作"是否在手机上也留下痕迹。
/// CMMotionManager 在 macOS 上不可用，这里用条件编译保留同一套接口。
public final class PhoneMotionProbe {

    #if os(iOS)
    private let manager = CMMotionManager()
    #endif
    private let logger: ProbeLogger
    private let queue = OperationQueue()

    public private(set) var isAvailable = false
    public private(set) var isActive = false
    public private(set) var sampleCount = 0
    public var onUpdate: (() -> Void)?

    public init(logger: ProbeLogger) {
        self.logger = logger
        #if os(iOS)
        self.isAvailable = manager.isAccelerometerAvailable
        #else
        self.isAvailable = false
        #endif
        queue.maxConcurrentOperationCount = 1
    }

    public func start() -> String {
        #if os(iOS)
        guard isAvailable else {
            let msg = "此设备无加速度计（模拟器上属正常）"
            notify()
            return msg
        }
        manager.accelerometerUpdateInterval = 1.0 / 50.0
        manager.startAccelerometerUpdates(to: queue) { [weak self] data, error in
            guard let self = self else { return }
            if let error = error {
                self.logger.log("motion_error", source: "phone", ["error": error.localizedDescription])
                return
            }
            guard let d = data else { return }
            self.sampleCount += 1
            self.logger.log("motion", source: "phone", [
                "x": d.acceleration.x,
                "y": d.acceleration.y,
                "z": d.acceleration.z
            ])
            if self.sampleCount % 50 == 0 { self.notify() }
        }
        isActive = true
        logger.log("probe_start", source: "phone", ["hz": 50])
        notify()
        return "手机加速度采集中"
        #else
        let msg = "macOS 不提供 CMMotionManager，此探针仅供 iPhone 使用"
        notify()
        return msg
        #endif
    }

    public func stop() {
        #if os(iOS)
        manager.stopAccelerometerUpdates()
        #endif
        isActive = false
        logger.log("probe_stop", source: "phone", ["samples": sampleCount])
        notify()
    }

    private func notify() {
        DispatchQueue.main.async { [weak self] in self?.onUpdate?() }
    }
}
