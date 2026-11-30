import Foundation

/// 曲线快照的一个点：[t, a, b, c]。运动为角速度三轴，音频为 RMS + 阈值。
struct ChartPoint: Codable, Hashable {
    let t: TimeInterval
    let a: Double
    let b: Double
    let c: Double

    init(_ t: TimeInterval, _ a: Double, _ b: Double = 0, _ c: Double = 0) {
        self.t = t; self.a = a; self.b = b; self.c = c
    }

    var wave: WavePoint { WavePoint(t, a, b, c) }
}

/// 结果页回放用的信号快照。保留整场起卦的时间轴（抽稀后），不是最后 6 秒。
struct ChartSnapshot: Codable, Hashable {
    let motion: [ChartPoint]
    let audio: [ChartPoint]
    let threshold: Double
    let start: TimeInterval
    let end: TimeInterval

    var duration: TimeInterval { max(0.5, end - start) }

    init(motion: [ChartPoint], audio: [ChartPoint], threshold: Double,
         start: TimeInterval, end: TimeInterval) {
        self.motion = motion
        self.audio = audio
        self.threshold = threshold
        self.start = start
        self.end = end
    }

    enum CodingKeys: String, CodingKey {
        case motion, audio, threshold, start, end
    }

    /// 兼容早期只存 6 秒快照、没有起止时间的旧记录。
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        motion = try c.decode([ChartPoint].self, forKey: .motion)
        audio = try c.decode([ChartPoint].self, forKey: .audio)
        threshold = try c.decodeIfPresent(Double.self, forKey: .threshold) ?? 0.02
        let all = motion.map(\.t) + audio.map(\.t)
        start = try c.decodeIfPresent(TimeInterval.self, forKey: .start) ?? all.min() ?? 0
        end = try c.decodeIfPresent(TimeInterval.self, forKey: .end) ?? all.max() ?? (start + 1)
    }
}

/// 每次起卦的会话元数据。存 UserDefaults，供历史列表导出对应日志。
struct CastSessionMeta: Codable, Hashable {
    let id: String
    let recordID: String
    let date: Date
    let question: String
    let mode: String
    let hexNumber: Int
    let hexName: String
    let fileName: String
    let analysis: CastAnalysis
    var snapshot: ChartSnapshot?

    var fileURL: URL {
        CastSessionLogger.directory.appendingPathComponent(fileName)
    }
}

/// 起卦的自动分析摘要，随日志一同落盘。
struct CastAnalysis: Codable, Hashable {
    let duration: Double
    let motionSamples: Int
    let audioSamples: Int
    let peakX: Double
    let peakY: Double
    let peakZ: Double
    let audioPeak: Double
    let audioMean: Double
    let dominant: String
    let text: String
}

/// 会话索引：recordID → 会话元数据。
final class CastSessionIndex: ObservableObject {
    @Published var metas: [String: CastSessionMeta] = [:]
    private let key = "divination.sessions.v1"

    init() { load() }

    func save(_ meta: CastSessionMeta) {
        metas[meta.recordID] = meta
        // 快照比过去大得多（整场时间轴），只保留最近 20 场，避免 UserDefaults 膨胀。
        if metas.count > 20 {
            let recent = metas.values.sorted { $0.date > $1.date }.prefix(20)
            metas = Dictionary(uniqueKeysWithValues: recent.map { ($0.recordID, $0) })
        }
        persist()
    }

    func meta(for recordID: String) -> CastSessionMeta? { metas[recordID] }

    func remove(recordID: String) {
        metas.removeValue(forKey: recordID)
        persist()
    }

    func clear() {
        metas = [:]
        persist()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key) else { return }
        metas = (try? JSONDecoder().decode([String: CastSessionMeta].self, from: data)) ?? [:]
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(metas) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

/// 每次起卦写一份独立 JSONL：会话信息 + 原始采样 + 识别事件 + 结果 + 分析。
/// 文件保存在 Documents/casts/，可用 ShareLink 直接导出。
final class CastSessionLogger {
    static let directory: URL = {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = docs.appendingPathComponent("casts", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private var logger: ProbeLogger?
    private var id = ""
    private var fileName = ""
    private var startT: TimeInterval = 0

    private var motionCount = 0
    private var audioCount = 0
    private var peakX: Double = 0
    private var peakY: Double = 0
    private var peakZ: Double = 0
    private var audioPeak: Double = 0
    private var audioSum: Double = 0

    // 曲线回放快照：保留整场时间轴，超过上限时做保峰抽稀（不是截断末尾）。
    // 早期版本按「最近 6 秒」裁剪，扔耳机阶段超过 6 秒就把前面的动作波形全丢掉了。
    private var recentMotion: [ChartPoint] = []
    private var recentAudio: [ChartPoint] = []
    private let snapshotLimit = 600
    var audioThreshold: Double = 0.02

    private(set) var currentFileName = ""

    func begin(question: String, mode: String) {
        id = UUID().uuidString
        fileName = "cast-\(id).jsonl"
        currentFileName = fileName
        logger = ProbeLogger(fileURL: Self.directory.appendingPathComponent(fileName))
        startT = Date().timeIntervalSince1970
        motionCount = 0
        audioCount = 0
        peakX = 0; peakY = 0; peakZ = 0
        audioPeak = 0; audioSum = 0
        recentMotion = []; recentAudio = []
        audioThreshold = Double(ImpactSettings.shared.floor)
        log("session_start", source: "session", [
            "id": id,
            "question": question,
            "mode": mode
        ])
    }

    /// 批量写运动采样：[t, rx, ry, rz]
    func logMotion(_ pts: [WavePoint]) {
        guard !pts.isEmpty else { return }
        let rows: [[Double]] = pts.map { [$0.t, $0.a, $0.b, $0.c] }
        log("motion", source: "session", ["pts": rows])
        motionCount += pts.count
        for p in pts {
            peakX = max(peakX, abs(p.a))
            peakY = max(peakY, abs(p.b))
            peakZ = max(peakZ, abs(p.c))
            recentMotion.append(ChartPoint(p.t, p.a, p.b, p.c))
        }
        trim(&recentMotion)
    }

    /// 批量写声压采样：[t, rms]
    func logAudio(_ pts: [WavePoint]) {
        guard !pts.isEmpty else { return }
        let rows: [[Double]] = pts.map { [$0.t, $0.a] }
        log("audio", source: "session", ["pts": rows])
        audioCount += pts.count
        for p in pts {
            audioPeak = max(audioPeak, p.a)
            audioSum += p.a
            recentAudio.append(ChartPoint(p.t, p.a))
        }
        trim(&recentAudio)
    }

    /// 保峰抽稀：每两个相邻点留一个绝对值更大的，短促的撞击/甩头尖峰不会被抹平。
    private func trim(_ buffer: inout [ChartPoint]) {
        guard buffer.count > snapshotLimit * 2 else { return }
        var out: [ChartPoint] = []
        out.reserveCapacity(buffer.count / 2)
        var i = 0
        while i < buffer.count {
            let a = buffer[i]
            if i + 1 < buffer.count {
                let b = buffer[i + 1]
                let sa = abs(a.a) + abs(a.b) + abs(a.c)
                let sb = abs(b.a) + abs(b.b) + abs(b.c)
                out.append(sb > sa ? b : a)
                i += 2
            } else {
                out.append(a)
                i += 1
            }
        }
        buffer = out
    }

    func logEvent(_ type: String, _ extra: [String: Any]) {
        log(type, source: "session", extra)
    }

    /// 记录本场实际生效的撞击阈值（自适应后的值，而不是设置档位的下限）。
    func setAudioThreshold(_ value: Double) {
        if value > 0 { audioThreshold = value }
    }

    func finish(record: CastRecord) -> CastSessionMeta {
        let duration = Date().timeIntervalSince1970 - startT
        let mean = audioCount > 0 ? audioSum / Double(audioCount) : 0
        let dominant = peakX >= peakY && peakX >= peakZ ? "X 点头"
            : (peakY >= peakZ ? "Y 侧倾" : "Z 摇头")
        let audioPart = audioCount > 0
            ? String(format: " · 声压 %d 点（峰 %.4f，均 %.4f）", audioCount, audioPeak, mean)
            : ""
        let text = String(
            format: "时长 %.1fs · 运动 %d 点（峰 X %.2f / Y %.2f / Z %.2f rad/s，主导 %@）%@",
            duration, motionCount, peakX, peakY, peakZ, dominant, audioPart
        )
        let analysis = CastAnalysis(
            duration: duration,
            motionSamples: motionCount,
            audioSamples: audioCount,
            peakX: peakX, peakY: peakY, peakZ: peakZ,
            audioPeak: audioPeak, audioMean: mean,
            dominant: dominant, text: text
        )

        log("session_end", source: "session", [
            "id": id,
            "record_id": record.id.uuidString,
            "hex_number": record.hexagram.number,
            "hex_name": record.hexagram.name,
            "lines": record.lines.map(String.init).joined(),
            "analysis": analysisDict(analysis)
        ])
        let lastT = max(recentMotion.last?.t ?? startT, recentAudio.last?.t ?? startT)
        logger = nil

        return CastSessionMeta(
            id: id,
            recordID: record.id.uuidString,
            date: record.date,
            question: record.question,
            mode: record.mode,
            hexNumber: record.hexagram.number,
            hexName: record.hexagram.name,
            fileName: fileName,
            analysis: analysis,
            snapshot: ChartSnapshot(motion: recentMotion, audio: recentAudio,
                                    threshold: audioThreshold,
                                    start: startT, end: max(lastT, startT + 0.5))
        )
    }

    private func analysisDict(_ a: CastAnalysis) -> [String: Any] {
        [
            "duration": a.duration,
            "motionSamples": a.motionSamples,
            "audioSamples": a.audioSamples,
            "peakX": a.peakX, "peakY": a.peakY, "peakZ": a.peakZ,
            "audioPeak": a.audioPeak, "audioMean": a.audioMean,
            "dominant": a.dominant
        ]
    }

    private func log(_ type: String, source: String, _ extra: [String: Any]) {
        logger?.log(type, source: source, extra)
    }
}
