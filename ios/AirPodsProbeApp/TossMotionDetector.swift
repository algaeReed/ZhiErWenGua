import Foundation

/// 靠耳机自身运动轨迹判定「掷下」候选；声压峰值由 ImpactAudioProbe 提供，
/// 两者在 DivinationStore 中共同映射该爻。
///
/// 依据：
/// - E3b 实测：摘下耳机前 0.27s 角速度峰值 10.27 rad/s，而静止段 <0.5 rad/s；
/// - E7 实测：佩戴态甩动 ry 峰 6.65 rad/s，所以把最低触发峰定在 8 rad/s 以上，
///   避免把普通动作误判成抛掷。
///
/// 角速度突发段结束后给出一个候选，由 DivinationStore 结合 didDisconnect 确认离耳。
/// 摘下耳机常会立刻断流，此后没有新样本供「静默结束」判断，因此进入突发段后
/// 同时启动看门狗：到点强制收尾，避免候选永远卡在 inBurst 而漏检。
final class TossMotionDetector {
    struct Result {
        let peakRotation: Double
        let peakAccel: Double
        let duration: Double
        let detail: String
        /// motion = 运动突发触发；sound = 落地声独立触发（运动峰值缺失）。
        var source: String = "motion"
    }

    var onCandidate: ((Result) -> Void)?
    var onWeakMotion: ((String) -> Void)?

    /// 当前步骤动作，由 store 在步骤切换时设置；决定用哪个动作的敏感度档位。
    var activeCue: EarbudAnimationCue = .drop

    /// consume 来自运动回调线程，看门狗来自 dispatch 队列；状态统一用锁保护。
    private let lock = NSLock()
    private var inBurst = false
    private var start: TimeInterval = 0
    private var lastAbove: TimeInterval = 0
    private var peakR = 0.0
    private var peakA = 0.0
    private var readyAt: TimeInterval = 0
    private var watchdog: DispatchSourceTimer?
    /// reset / 收尾时递增，防止上一轮的看门狗误伤新一轮突发。
    private var burstToken: UInt64 = 0

    /// 阈值取当前步骤动作的档位，基准为 E3b/E7 实测参数。
    private var t: TossThresholds {
        ActionSensitivitySettings.shared.tossThresholds(for: activeCue)
    }
    private var enterRotation: Double { t.enterRotation }
    private var exitRotation: Double { t.exitRotation }
    private var minRotation: Double { t.minRotation }
    private var enterAccel: Double { t.enterAccel }
    private var exitAccel: Double { t.exitAccel }
    private var minAccel: Double { t.minAccel }
    private var quiet: TimeInterval { t.quiet }
    private var refractory: TimeInterval { t.refractory }

    /// 静默判定需要后续样本；摘机断流时没有样本，看门狗比它略晚一点强制收尾。
    private var watchdogDelay: TimeInterval { quiet + 0.15 }

    deinit {
        watchdog?.cancel()
    }

    func reset() {
        lock.lock()
        inBurst = false
        peakR = 0
        peakA = 0
        readyAt = 0
        burstToken &+= 1
        cancelWatchdogLocked()
        lock.unlock()
    }

    func consume(_ s: HeadphoneMotionProbe.MotionSample) {
        let r = sqrt(s.rx * s.rx + s.ry * s.ry + s.rz * s.rz)
        let a = sqrt(s.ax * s.ax + s.ay * s.ay + s.az * s.az)

        lock.lock()
        if s.t < readyAt { lock.unlock(); return }

        if !inBurst {
            if r > enterRotation || a > enterAccel {
                inBurst = true
                start = s.t
                lastAbove = s.t
                peakR = r
                peakA = a
                scheduleWatchdogLocked()
            }
            lock.unlock()
            return
        }

        peakR = max(peakR, r)
        peakA = max(peakA, a)
        var outcome: FinalizeOutcome?
        if r > exitRotation || a > exitAccel {
            lastAbove = s.t
        } else if s.t - lastAbove >= quiet {
            outcome = finishLocked(at: s.t)
        }
        lock.unlock()
        if let outcome { deliver(outcome) }
    }

    private enum FinalizeOutcome {
        case candidate(Result)
        case weak(String)
    }

    /// 调用方必须持有 lock。
    private func finishLocked(at time: TimeInterval) -> FinalizeOutcome {
        inBurst = false
        readyAt = time + refractory
        burstToken &+= 1
        cancelWatchdogLocked()
        guard peakR >= minRotation || peakA >= minAccel else {
            return .weak(String(
                format: "旋转峰 %.2f rad/s、加速度峰 %.2f g，未达掷下强度", peakR, peakA))
        }
        let duration = max(0, time - start)
        return .candidate(Result(
            peakRotation: peakR,
            peakAccel: peakA,
            duration: duration,
            detail: String(format: "旋转峰 %.2f rad/s · 加速度峰 %.2f g · 持续 %.2fs · 阈值 %@",
                           peakR, peakA, duration,
                           ActionSensitivitySettings.shared.level(for: activeCue).label)
        ))
    }

    private func deliver(_ outcome: FinalizeOutcome) {
        switch outcome {
        case .candidate(let result): onCandidate?(result)
        case .weak(let text): onWeakMotion?(text)
        }
    }

    /// 调用方必须持有 lock。
    private func scheduleWatchdogLocked() {
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .userInitiated))
        let token = burstToken
        timer.schedule(deadline: .now() + watchdogDelay)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.lock.lock()
            guard self.inBurst, self.burstToken == token else {
                self.lock.unlock()
                return
            }
            // 断流后不会再有样本，用最后活跃时刻 + 静默窗口作为逻辑收尾时间。
            let outcome = self.finishLocked(at: self.lastAbove + self.quiet)
            self.lock.unlock()
            self.deliver(outcome)
        }
        timer.resume()
        watchdog = timer
    }

    /// 调用方必须持有 lock。
    private func cancelWatchdogLocked() {
        watchdog?.cancel()
        watchdog = nil
    }
}
