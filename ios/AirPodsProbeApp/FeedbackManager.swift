import Foundation
import AVFoundation
import UIKit

/// 起卦仪式的音效与触感反馈。
/// 音效为本地合成的短音（木磬 / 木鱼 / 鼓），静音模式下随系统静音，不打扰他人；
/// 触感由系统 Feedback Generator 产生，无需额外权限。
enum DivinationFeedback {
    case open   // 开盖聚气
    case line   // 一爻落定
    case seal   // 朱砂盖印
    case cue    // 六步动作提示（木鱼轻音）
}

@MainActor
final class FeedbackManager {
    static let shared = FeedbackManager()

    private var players: [DivinationFeedback: AVAudioPlayer] = [:]
    private var sessionReady = false

    private init() {
        let table: [(DivinationFeedback, String)] = [
            (.open, "fx_open"), (.line, "fx_line"), (.seal, "fx_seal"), (.cue, "fx_line")
        ]
        for (kind, name) in table {
            guard let url = Bundle.main.url(forResource: name, withExtension: "wav") else { continue }
            players[kind] = try? AVAudioPlayer(contentsOf: url)
        }
    }

    private func prepareSession() {
        guard !sessionReady else { return }
        sessionReady = true
        // ambient：遵循静音键、可与背景音乐混音，适合仪式类轻音效
        try? AVAudioSession.sharedInstance().setCategory(
            .ambient, mode: .default, options: [.mixWithOthers]
        )
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    func play(_ kind: DivinationFeedback) {
        prepareSession()

        switch kind {
        case .open:
            let g = UIImpactFeedbackGenerator(style: .medium)
            g.prepare(); g.impactOccurred()
        case .line:
            let g = UIImpactFeedbackGenerator(style: .light)
            g.prepare(); g.impactOccurred()
        case .seal:
            let g = UINotificationFeedbackGenerator()
            g.prepare(); g.notificationOccurred(.success)
        case .cue:
            let g = UIImpactFeedbackGenerator(style: .light)
            g.prepare(); g.impactOccurred()
        }

        guard let player = players[kind] else { return }
        player.currentTime = 0
        player.play()
    }
}
