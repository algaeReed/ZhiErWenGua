import SwiftUI

/// 曲线上的一个点。运动模式 a/b/c = rx/ry/rz；音频模式 a = RMS。
struct WavePoint {
    let t: TimeInterval
    let a: Double
    let b: Double
    let c: Double

    init(_ t: TimeInterval, _ a: Double, _ b: Double = 0, _ c: Double = 0) {
        self.t = t
        self.a = a
        self.b = b
        self.c = c
    }
}

// MARK: - 曲线卡片

struct SignalCard: View {
    enum Kind: String {
        case motion, audio
    }

    let kind: Kind
    let points: [WavePoint]
    var threshold: Double = 0.02
    var live: Bool = true
    var compact: Bool = false
    /// 回放时传入整场起卦的时间边界，不传则按实时「最近 6 秒」显示。
    var replayStart: TimeInterval? = nil
    var replayEnd: TimeInterval? = nil
    var progress: Double = 1

    private let window: TimeInterval = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(kind == .motion ? "头部角速度" : "撞击声电平",
                      systemImage: kind == .motion ? "gyroscope" : "waveform")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(DivTheme.ink)
                Spacer()
                if live {
                    HStack(spacing: 4) {
                        Circle().fill(DivTheme.cinnabar).frame(width: 6, height: 6)
                        Text("实时").font(.system(size: 11)).foregroundStyle(DivTheme.muted)
                    }
                }
            }

            SignalChart(kind: kind, points: points, threshold: threshold, window: window,
                        replayStart: replayStart, replayEnd: replayEnd, progress: progress)
                .frame(height: compact ? 104 : 132)

            HStack(spacing: 14) {
                ForEach(Array(legend.enumerated()), id: \.offset) { _, item in
                    HStack(spacing: 5) {
                        Circle().fill(item.color).frame(width: 7, height: 7)
                        Text(item.text).font(.system(size: 11)).foregroundStyle(DivTheme.muted)
                    }
                }
                Spacer()
            }

            Text(caption)
                .font(.system(size: 11)).foregroundStyle(DivTheme.faint)
        }
        .padding(12)
        .background(DivTheme.wash, in: RoundedRectangle(cornerRadius: DivTheme.radiusMd, style: .continuous))
    }

    private var tail: [WavePoint] {
        if let s = replayStart, let e = replayEnd {
            let cutoff = s + (e - s) * progress
            return Array(points.filter { $0.t <= cutoff }.suffix(12))
        }
        return Array(points.suffix(12))
    }

    private var legend: [(color: Color, text: String)] {
        let tail = self.tail
        func peak(_ pick: (WavePoint) -> Double) -> String {
            guard !tail.isEmpty else { return "0.00" }
            return String(format: "%.2f", tail.map(pick).max() ?? 0)
        }
        switch kind {
        case .motion:
            return [
                (.red, "点头 X \(peak { abs($0.a) })"),
                (.green, "侧倾 Y \(peak { abs($0.b) })"),
                (.blue, "摇头 Z \(peak { abs($0.c) })")
            ]
        case .audio:
            return [(.teal, "峰值 \(peak { $0.a })")]
        }
    }

    private var caption: String {
        switch kind {
        case .motion:
            return "纵轴 rad/s · 最近 6 秒 · Z 主导成阴爻，X / Y 主导成阳爻"
        case .audio:
            return String(format: "纵轴 RMS · 虚线为触发阈值 %.3f · 越线即记一次撞击", threshold)
        }
    }
}

// MARK: - 自绘曲线

private struct SignalChart: View {
    let kind: SignalCard.Kind
    let points: [WavePoint]
    let threshold: Double
    let window: TimeInterval
    var replayStart: TimeInterval? = nil
    var replayEnd: TimeInterval? = nil
    var progress: Double = 1

    private typealias Bounds = (start: TimeInterval, span: TimeInterval)
    private var isReplay: Bool { replayStart != nil && replayEnd != nil }

    private var bounds: Bounds {
        if let s = replayStart, let e = replayEnd {
            return (s, max(0.1, e - s))
        }
        guard let last = points.last else { return (0, window) }
        return (last.t - window, window)
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let b = bounds
            let visible = visiblePoints(bounds: b)
            // 纵轴用整场数据算，回放时波形不会随播放进度上下跳动。
            let top = yMax(scalePoints(bounds: b))
            let playX = CGFloat(max(0, min(1, progress))) * w

            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(DivTheme.paper)

                // 横向网格
                Path { p in
                    for i in 1..<4 {
                        let y = h * CGFloat(i) / 4
                        p.move(to: CGPoint(x: 0, y: y))
                        p.addLine(to: CGPoint(x: w, y: y))
                    }
                    for i in 1..<6 {
                        let x = w * CGFloat(i) / 6
                        p.move(to: CGPoint(x: x, y: 0))
                        p.addLine(to: CGPoint(x: x, y: h))
                    }
                }
                .stroke(Color.secondary.opacity(0.12), lineWidth: 0.5)

                // 音频阈值虚线
                if kind == .audio {
                    let ty = h - CGFloat(min(threshold / top, 1)) * h
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: ty))
                        p.addLine(to: CGPoint(x: w, y: ty))
                    }
                    .stroke(Color.orange, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                }

                // 曲线：回放时只画到播放头，形成真实推进的动画
                ForEach(Array(series.enumerated()), id: \.offset) { _, s in
                    let line = path(for: s.pick, points: visible, top: top,
                                    w: w, h: h, bounds: b)
                    if kind == .audio {
                        fillPath(line, points: visible, w: w, h: h, bounds: b)
                            .fill(LinearGradient(
                                colors: [Color.teal.opacity(0.28), Color.teal.opacity(0.02)],
                                startPoint: .top, endPoint: .bottom
                            ))
                    }
                    line.stroke(s.color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                }

                if isReplay {
                    Path { p in
                        p.move(to: CGPoint(x: playX, y: 0))
                        p.addLine(to: CGPoint(x: playX, y: h))
                    }
                    .stroke(Color.indigo.opacity(0.85), lineWidth: 1.5)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    private var series: [(color: Color, pick: (WavePoint) -> Double)] {
        switch kind {
        case .motion:
            return [
                (.red, { abs($0.a) }),
                (.green, { abs($0.b) }),
                (.blue, { abs($0.c) })
            ]
        case .audio:
            return [(.teal, { $0.a })]
        }
    }

    private func scalePoints(bounds b: Bounds) -> [WavePoint] {
        points.filter { $0.t >= b.start && $0.t <= b.start + b.span }
    }

    private func visiblePoints(bounds b: Bounds) -> [WavePoint] {
        let cutoff = isReplay ? b.start + b.span * max(0, min(1, progress)) : b.start + b.span
        return points.filter { $0.t >= b.start && $0.t <= cutoff }
    }

    private func yMax(_ pts: [WavePoint]) -> Double {
        guard !pts.isEmpty else { return kind == .motion ? 4 : 0.06 }
        let m = pts.map { p in
            series.map { s in s.pick(p) }.max() ?? 0
        }.max() ?? 0
        switch kind {
        case .motion: return max(4, min(12, m * 1.15))
        case .audio: return max(0.06, m * 1.2)
        }
    }

    private func x(_ t: TimeInterval, w: CGFloat, bounds b: Bounds) -> CGFloat {
        CGFloat(max(0, min(1, (t - b.start) / b.span))) * w
    }

    private func fillPath(_ line: Path, points pts: [WavePoint],
                          w: CGFloat, h: CGFloat, bounds b: Bounds) -> Path {
        var fill = line
        guard let first = pts.first, let last = pts.last else { return fill }
        fill.addLine(to: CGPoint(x: x(last.t, w: w, bounds: b), y: h))
        fill.addLine(to: CGPoint(x: x(first.t, w: w, bounds: b), y: h))
        fill.closeSubpath()
        return fill
    }

    private func path(for pick: (WavePoint) -> Double,
                      points pts: [WavePoint],
                      top: Double, w: CGFloat, h: CGFloat, bounds b: Bounds) -> Path {
        var path = Path()
        guard let first = pts.first else { return path }
        path.move(to: CGPoint(x: x(first.t, w: w, bounds: b),
                              y: h - CGFloat(min(pick(first) / top, 1)) * h))
        for p in pts.dropFirst() {
            path.addLine(to: CGPoint(x: x(p.t, w: w, bounds: b),
                                     y: h - CGFloat(min(pick(p) / top, 1)) * h))
        }
        return path
    }
}
