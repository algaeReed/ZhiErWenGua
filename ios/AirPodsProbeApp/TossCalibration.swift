import Foundation

/// 掷下检测阈值。默认值来自 E3b（摘下前旋转峰 10.27 rad/s）与 E7（佩戴甩动峰 6.65 rad/s）。
/// 型号 / 佩戴松紧差异较大，提供标准 / 灵敏 / 迟钝三档，并写入每次起卦日志便于复测。
struct TossThresholds: Codable, Equatable {
    var enterRotation: Double = 6.0
    var exitRotation: Double = 1.5
    var minRotation: Double = 8.0
    var enterAccel: Double = 1.2
    var exitAccel: Double = 0.4
    var minAccel: Double = 1.8
    var quiet: Double = 0.25
    var refractory: Double = 0.7

    static let standard = TossThresholds()
    /// 耳机型或动作幅度偏小：降低进入与确认峰，仍高于 E7 甩动峰 6.65
    static let sensitive = TossThresholds(
        enterRotation: 4.0, exitRotation: 1.0, minRotation: 6.8,
        enterAccel: 0.8, exitAccel: 0.3, minAccel: 1.2,
        quiet: 0.22, refractory: 0.6
    )
    /// 容易误判（如手上动作大）：提高门槛，需更明显的掷下动作
    static let robust = TossThresholds(
        enterRotation: 8.0, exitRotation: 2.2, minRotation: 11.0,
        enterAccel: 1.6, exitAccel: 0.5, minAccel: 2.4,
        quiet: 0.30, refractory: 0.8
    )
}

final class TossSettings: ObservableObject {
    static let shared = TossSettings()

    @Published var thresholds: TossThresholds { didSet { persist() } }
    @Published var source: String { didSet { persist() } }

    private let thresholdKey = "toss.thresholds.v1"
    private let sourceKey = "toss.thresholdSource.v1"

    init() {
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: thresholdKey),
           let decoded = try? JSONDecoder().decode(TossThresholds.self, from: data) {
            thresholds = decoded
        } else {
            thresholds = .standard
        }
        source = defaults.string(forKey: sourceKey) ?? "标准"
    }

    func apply(_ thresholds: TossThresholds, source: String) {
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
