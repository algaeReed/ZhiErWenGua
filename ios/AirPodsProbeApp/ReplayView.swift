import SwiftUI

/// 回放倍速。默认 3×，选择会被记住。
enum ReplaySpeed: Double, CaseIterable, Identifiable {
    case half = 0.5
    case one = 1
    case two = 2
    case three = 3
    case four = 4

    var id: Double { rawValue }

    var label: String {
        switch self {
        case .half: return "0.5×"
        case .one: return "1×"
        case .two: return "2×"
        case .three: return "3×"
        case .four: return "4×"
        }
    }
}

/// 回放时钟。用真实经过时间 × 倍速推进进度，Timer 由类持有，避免 SwiftUI 值类型捕获定时器造成循环引用。
final class ReplayClock: ObservableObject {
    @Published var progress: Double = 1
    @Published var playing = false
    @Published var speed: ReplaySpeed = .three

    private static let speedKey = "replay.speed.v1"
    private var timer: Timer?
    private var origin: TimeInterval = 0
    private var duration: TimeInterval = 1
    private var resumeAfterScrub = false

    init() {
        let saved = UserDefaults.standard.double(forKey: Self.speedKey)
        speed = ReplaySpeed(rawValue: saved) ?? .three
    }

    deinit { timer?.invalidate() }

    func play(duration: TimeInterval) {
        self.duration = max(0.5, duration)
        if progress >= 0.999 { progress = 0 }
        startTimer()
    }

    func toggle(duration: TimeInterval) {
        if playing { pause() } else { play(duration: duration) }
    }

    /// 播放中也能切倍速：按当前进度重建计时器，播放头不跳。
    func setSpeed(_ option: ReplaySpeed) {
        guard speed != option else { return }
        let wasPlaying = playing
        if wasPlaying { pause() }
        speed = option
        UserDefaults.standard.set(speed.rawValue, forKey: Self.speedKey)
        if wasPlaying { startTimer() }
    }

    /// 从头重播（像视频点「重播」，不先停在 0）。
    func replay(duration: TimeInterval) {
        progress = 0
        play(duration: duration)
    }

    func pause() {
        timer?.invalidate()
        timer = nil
        playing = false
    }

    func reset() {
        pause()
        progress = 0
    }

    func beginScrub() {
        resumeAfterScrub = playing
        pause()
    }

    func endScrub(duration: TimeInterval) {
        guard resumeAfterScrub else { return }
        resumeAfterScrub = false
        play(duration: duration)
    }

    func scrub(_ value: Double) {
        progress = value
    }

    private func startTimer() {
        timer?.invalidate()
        // origin 按当前倍速反推，保证播放中切速时播放头连续。
        origin = Date().timeIntervalSince1970 - progress * duration / speed.rawValue
        playing = true
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] timer in
            self?.tick(timer)
        }
    }

    private func tick(_ timer: Timer) {
        let p = (Date().timeIntervalSince1970 - origin) * speed.rawValue / duration
        if p >= 1 {
            progress = 1
            pause()
        } else {
            progress = p
        }
    }
}

/// 结果页的采集回放：按整场起卦的真实时间轴播放，默认 3×，可暂停继续、拖动定位、切换倍速。
struct ReplayView: View {
    let snapshot: ChartSnapshot
    @StateObject private var clock = ReplayClock()

    private var duration: TimeInterval { snapshot.duration }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("采集曲线回放", systemImage: "waveform.path.ecg")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(DivTheme.ink)
                Spacer()
                Text(String(format: "%.1f / %.1f 秒 · %@",
                            clock.progress * duration, duration, clock.speed.label))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(DivTheme.muted)
            }

            if snapshot.motion.isEmpty && snapshot.audio.isEmpty {
                Text("本场没有可用的曲线采样")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if !snapshot.motion.isEmpty {
                SignalCard(kind: .motion,
                           points: snapshot.motion.map { $0.wave },
                           live: false,
                           replayStart: snapshot.start,
                           replayEnd: snapshot.end,
                           progress: clock.progress)
            }

            if !snapshot.audio.isEmpty {
                SignalCard(kind: .audio,
                           points: snapshot.audio.map { $0.wave },
                           threshold: snapshot.threshold,
                           live: false,
                           replayStart: snapshot.start,
                           replayEnd: snapshot.end,
                           progress: clock.progress)
            }

            HStack(spacing: 10) {
                Button { clock.toggle(duration: duration) } label: {
                    Image(systemName: clock.playing ? "pause.circle.fill" : "play.circle.fill")
                        .font(.title2)
                }
                .buttonStyle(.plain)
                .foregroundStyle(DivTheme.ink)
                .accessibilityLabel(clock.playing ? "暂停" : "播放")

                Button { clock.replay(duration: duration) } label: {
                    Label("重播", systemImage: "backward.end.fill")
                        .font(.system(size: 12))
                }
                .foregroundStyle(DivTheme.muted)
                .buttonStyle(.plain)

                Spacer()
            }

            // 倍速做成常驻按钮，播放中直接点即可切换
            HStack(spacing: 6) {
                Text("倍速").font(.system(size: 11)).foregroundStyle(DivTheme.muted)
                ForEach(ReplaySpeed.allCases) { option in
                    Button { clock.setSpeed(option) } label: {
                        Text(option.label)
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(
                                RoundedRectangle(cornerRadius: DivTheme.radiusSm, style: .continuous)
                                    .fill(clock.speed == option ? DivTheme.ink : DivTheme.wash)
                            )
                            .foregroundStyle(clock.speed == option ? DivTheme.paper : DivTheme.muted)
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }

            Slider(value: Binding(get: { clock.progress },
                                  set: { clock.scrub($0) }),
                   in: 0...1,
                   onEditingChanged: { editing in
                       if editing { clock.beginScrub() }
                       else { clock.endScrub(duration: duration) }
                   })

            Text("红 / 绿 / 蓝 = 点头 / 侧倾 / 摇头；青线 = 声压，橙虚线 = 触发阈值。暂停后可拖动定位，继续播放。")
                .font(.system(size: 11)).foregroundStyle(DivTheme.faint)
        }
        .padding()
        .background(DivTheme.wash, in: RoundedRectangle(cornerRadius: DivTheme.radiusMd, style: .continuous))
        .onAppear {
            if !clock.playing && clock.progress >= 0.999 {
                clock.replay(duration: duration)
            }
        }
        .onDisappear { clock.pause() }
    }
}
