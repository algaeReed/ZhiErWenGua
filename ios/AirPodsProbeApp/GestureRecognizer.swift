import Foundation

/// 根据 E7 实测阈值，把头部角速度突发段识别为一个爻。
///
/// E7 实测：点头 rx 峰 7.48、摇头 rz 峰 5.74/5.78、
/// 侧倾 ry 峰 4.33、甩动 ry 峰 6.65、静止 < 0.5 rad/s。
/// 规则：Z 轴主导 → 阴爻；X 或 Y 轴主导 → 阳爻。
final class GestureRecognizer {
    struct Result {
        let label: String
        let detail: String
        let bit: Int
    }

    var onGesture: ((Result) -> Void)?
    var onWeakMotion: ((String) -> Void)?

    private var inBurst = false
    private var lastAbove: TimeInterval = 0
    private var start: TimeInterval = 0
    private var peakX: Double = 0
    private var peakY: Double = 0
    private var peakZ: Double = 0
    private var readyAt: TimeInterval = 0

    /// burst 检测用最宽松阈值，保证各档位的动作都能进入判定；
    /// 最终确认用识别出的动作各自档位的 minPeak，让"每动作独立敏感度"真实生效。
    private var detection: GestureThresholds { GestureThresholds.sensitive }
    private var enter: Double { detection.enter }
    private var exit: Double { detection.exit }
    private var quietDuration: TimeInterval { detection.quietDuration }
    private var refractory: TimeInterval { detection.refractory }

    /// 甩动/侧倾的经验分界随甩动档位一起缩放。
    private var swingSplit: Double {
        5.5 * ActionSensitivitySettings.shared.gestureThresholds(for: .swing).minPeak
            / GestureThresholds.standard.minPeak
    }

    func reset() {
        inBurst = false
        peakX = 0
        peakY = 0
        peakZ = 0
        readyAt = 0
    }

    func consume(_ s: HeadphoneMotionProbe.MotionSample) {
        let ax = abs(s.rx), ay = abs(s.ry), az = abs(s.rz)
        let peak = max(ax, ay, az)

        if now() < readyAt { return }

        if !inBurst {
            if peak > enter {
                inBurst = true
                start = s.t
                lastAbove = s.t
                peakX = ax; peakY = ay; peakZ = az
            }
            return
        }

        peakX = max(peakX, ax)
        peakY = max(peakY, ay)
        peakZ = max(peakZ, az)

        if peak > exit {
            lastAbove = s.t
        } else if s.t - lastAbove >= quietDuration {
            finish(at: s.t)
        }
    }

    private func finish(at: TimeInterval) {
        inBurst = false
        readyAt = at + refractory

        // 先按主导轴确定动作，再取该动作对应档位的 minPeak 做确认。
        let cue: EarbudAnimationCue
        let label: String
        let detail: String
        let bit: Int
        if peakZ >= peakX && peakZ >= peakY {
            cue = .shake; label = "摇头"; bit = 0
            detail = String(format: "rz=%.2f rad/s（Z 主导）", peakZ)
        } else if peakX >= peakY {
            cue = .nod; label = "点头"; bit = 1
            detail = String(format: "rx=%.2f rad/s（X 主导）", peakX)
        } else {
            let isSwing = peakY > swingSplit
            cue = isSwing ? .swing : .tilt
            label = isSwing ? "甩动" : "侧倾"
            bit = 1
            detail = String(format: "ry=%.2f rad/s（Y 主导）", peakY)
        }

        let threshold = ActionSensitivitySettings.shared.gestureThresholds(for: cue)
        let m = max(peakX, peakY, peakZ)
        guard m >= threshold.minPeak else {
            onWeakMotion?(String(format: "%@ 峰值 %.2f rad/s，未达「%@」门槛，请加大幅度",
                                 label, m, ActionSensitivitySettings.shared.level(for: cue).label))
            return
        }
        onGesture?(Result(label: label, detail: detail, bit: bit))
    }

    private func now() -> TimeInterval { Date().timeIntervalSince1970 }
}
