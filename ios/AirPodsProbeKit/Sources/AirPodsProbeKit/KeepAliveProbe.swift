import Foundation
import AVFoundation

/// E8 实验：借鉴 AirPointer 的做法，持续播放一段人耳几乎听不到的低频音频，
/// 尝试让 AirPods 在离耳 / 握持状态下仍保持连接与运动数据流。
/// 这是对「能否不靠麦克风、仅靠耳机自身检测掉落」的正面验证。
public final class KeepAliveProbe {

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var running = false

    public var isRunning: Bool { running }
    public private(set) var lastSummary = "尚未开始"

    public init() {}

    public func start() throws {
        guard !running else { return }

        let session = AVAudioSession.sharedInstance()
        // 输出走耳机本身，才能维持耳机的连接状态
        try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try session.setActive(true)

        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let frames = AVAudioFrameCount(format.sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else {
            throw NSError(domain: "KeepAliveProbe", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法创建静音缓冲"])
        }
        buffer.frameLength = buffer.frameCapacity
        if let channel = buffer.floatChannelData {
            // 20Hz 正弦，幅度 0.0004（-68dB），人耳不可闻但蓝牙链路有数据
            let n = Int(buffer.frameLength)
            for i in 0..<n {
                let phase = 2.0 * Double.pi * 20.0 * Double(i) / format.sampleRate
                channel[0][i] = Float(sin(phase) * 0.0004)
            }
        }

        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        player.scheduleBuffer(buffer, at: nil, options: [.loops], completionHandler: nil)
        try engine.start()
        player.play()
        running = true
        lastSummary = "静音保活中（20Hz / -68dB）"
    }

    public func stop() {
        guard running else { return }
        player.stop()
        engine.stop()
        engine.detach(player)
        running = false
        lastSummary = "已停止"
    }
}
