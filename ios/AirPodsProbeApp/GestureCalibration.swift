import Foundation

/// 动作识别阈值。默认值即作者 AirPods Pro 2 的 E7 实测参数。
/// 不同耳机型号 / 佩戴松紧下峰值可差数倍，故提供档位与个人标定。
struct GestureThresholds: Codable, Equatable {
    var enter: Double = 1.2
    var exit: Double = 0.5
    var minPeak: Double = 2.5
    var quietDuration: Double = 0.25
    var refractory: Double = 0.5

    static let standard = GestureThresholds()
    static let sensitive = GestureThresholds(enter: 0.8, exit: 0.35, minPeak: 1.6,
                                             quietDuration: 0.22, refractory: 0.45)
    static let robust = GestureThresholds(enter: 2.0, exit: 0.85, minPeak: 3.6,
                                          quietDuration: 0.30, refractory: 0.60)
}

/// 阈值设置，持久化到 UserDefaults。借鉴 AirCursor / HeadControl 的首次校准思路。
final class GestureSettings: ObservableObject {
    static let shared = GestureSettings()

    @Published var thresholds: GestureThresholds {
        didSet { persist() }
    }
    /// 标准 / 灵敏 / 迟钝 / 已标定
    @Published var source: String {
        didSet { persist() }
    }

    private let thresholdKey = "gesture.thresholds.v1"
    private let sourceKey = "gesture.thresholdSource.v1"

    init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: thresholdKey),
           let decoded = try? JSONDecoder().decode(GestureThresholds.self, from: data) {
            thresholds = decoded
        } else {
            thresholds = .standard
        }
        source = defaults.string(forKey: sourceKey) ?? "标准"
    }

    func apply(_ thresholds: GestureThresholds, source: String) {
        self.thresholds = thresholds
        self.source = source
    }

    private func persist() {
        let defaults = UserDefaults.standard
        if let data = try? JSONEncoder().encode(thresholds) {
            defaults.set(data, forKey: thresholdKey)
        }
        defaults.set(source, forKey: sourceKey)
    }
}
