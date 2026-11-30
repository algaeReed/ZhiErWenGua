import Foundation
import AVFoundation

/// 用麦克风采集落地冲击声，作为起卦的「此时此刻」变量之一。
/// 只计算声压峰值与发生时刻，不录音、不上传；并与耳机运动轨迹共同映射六爻。
/// iOS 启动时会把音频路由切到手机扬声器，避免被 AirPods 抢占输入。
public final class ImpactAudioProbe {

    private let engine = AVAudioEngine()
    private let logger: ProbeLogger
    private var lastImpactTime: TimeInterval = 0
    private var baseline: Float = 0.0005
    private var running = false
    private var eventPeak: Float = 0
    private var eventStart: TimeInterval = 0
    private let eventFloor: Float = 0.006

    public private(set) var impactCount = 0
    public private(set) var currentRMS: Float = 0
    public private(set) var currentThreshold: Float = 0.02
    /// 绝对 RMS 下限，可由外部按敏感度档位设置（默认 E6b 实测最优值）。
    public var thresholdFloor: Float = 0.02
    public var isRunning: Bool { running }
    public var onImpact: ((Float) -> Void)?
    /// 每一帧音频的 RMS 电平（约 47/s），已在主线程，供实时波形绘制。
    public var onLevel: ((Float) -> Void)?
    public var onUpdate: (() -> Void)?

    public init(logger: ProbeLogger) {
        self.logger = logger
    }

    public func requestPermission(_ handler: @escaping (Bool) -> Void) {
        #if os(iOS)
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
            DispatchQueue.main.async { handler(granted) }
        }
        #else
        handler(true)
        #endif
    }

    public func start() throws {
        guard !running else { return }

        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
        try session.setActive(true)
        #endif

        let input = engine.inputNode
        let format = input.inputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            self?.process(buffer)
        }
        try engine.start()
        running = true
        baseline = 0.0005
        logger.log("probe_start", source: "mic", ["bufferSize": 1024, "sampleRate": format.sampleRate])
    }

    public func stop() {
        guard running else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        running = false
        logger.log("probe_stop", source: "mic", ["impacts": impactCount])
    }

    private func process(_ buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.floatChannelData else { return }
        let samples = channel[0]
        let n = Int(buffer.frameLength)
        guard n > 0 else { return }

        var sum: Float = 0
        for i in 0..<n {
            sum += samples[i] * samples[i]
        }
        let rms = sqrt(sum / Float(n))

        // 自适应底噪 + 峰值检测。阈值 = max(4×底噪, 敏感度档位下限)
        // 默认 0.02：E6 实测真实落地 RMS 0.041–0.044，0.035 余量不足导致硬桌面漏检。
        // 关门 0.0247 的误报由 6 秒受控窗口隔离——窗口开启时用户正在扔耳机。
        // 档位可在设置页切换：低 0.030 / 标准 0.020 / 高 0.012。
        baseline = baseline * 0.995 + rms * 0.005
        let threshold = max(baseline * 4.0, thresholdFloor)
        currentThreshold = threshold
        let now = Date().timeIntervalSince1970

        // 记录每一次声波峰值（含未触发的），用于离线确定最佳阈值。
        // 峰值定义：rms 高于 eventFloor 的连续区段内的最大值，
        // 区段结束（rms 回落到 floor 以下）时落盘。
        if rms >= eventFloor {
            if eventPeak == 0 { eventStart = now }
            eventPeak = max(eventPeak, rms)
        } else if eventPeak > 0 {
            let peak = eventPeak
            let duration = now - eventStart
            eventPeak = 0
            logger.log("acoustic_peak", source: "mic", [
                "peak": peak,
                "duration": duration,
                "threshold": threshold,
                "triggered": peak > threshold
            ])
            if peak > threshold && now - lastImpactTime > 0.15 {
                lastImpactTime = now
                impactCount += 1
                logger.log("impact", source: "mic", [
                    "rms": peak,
                    "baseline": baseline,
                    "threshold": threshold,
                    "count": impactCount
                ])
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    self.onImpact?(peak)
                    self.onUpdate?()
                }
            }
        }

        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.currentRMS = rms
            self.onLevel?(rms)
        }
    }
}
