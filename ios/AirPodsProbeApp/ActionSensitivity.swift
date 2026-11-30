import Foundation

/// 单个动作的敏感度档位。倍率作用于触发门槛：数值越小越灵敏。
enum ActionLevel: String, CaseIterable, Identifiable {
    case sensitive
    case standard
    case robust

    var id: String { rawValue }

    var label: String {
        switch self {
        case .sensitive: return "灵敏"
        case .standard: return "标准"
        case .robust: return "稳定"
        }
    }

    var detail: String {
        switch self {
        case .sensitive: return "门槛 ×0.70 · 小幅动作也能触发，误触会增多"
        case .standard: return "门槛 ×1.00 · E3b/E7 实测基准，推荐"
        case .robust: return "门槛 ×1.35 · 需更明显的动作，抗误触"
        }
    }

    var scale: Double {
        switch self {
        case .sensitive: return 0.70
        case .standard: return 1.00
        case .robust: return 1.35
        }
    }
}

/// 九个动作各自的敏感度，持久化到 UserDefaults。
/// 基准阈值固定用实测标准值，不再受旧全局档位影响，保证"每动作独立"语义清晰。
final class ActionSensitivitySettings: ObservableObject {
    static let shared = ActionSensitivitySettings()

    @Published private var levels: [String: String]

    private let key = "action.sensitivity.levels.v1"

    init() {
        let saved = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
        var merged: [String: String] = [:]
        for cue in EarbudAnimationCue.allCases {
            merged[cue.rawValue] = saved[cue.rawValue] ?? ActionLevel.standard.rawValue
        }
        levels = merged
    }

    func level(for cue: EarbudAnimationCue) -> ActionLevel {
        ActionLevel(rawValue: levels[cue.rawValue] ?? "") ?? .standard
    }

    func setLevel(_ level: ActionLevel, for cue: EarbudAnimationCue) {
        levels[cue.rawValue] = level.rawValue
        UserDefaults.standard.set(levels, forKey: key)
        objectWillChange.send()
    }

    func resetAll() {
        var reset: [String: String] = [:]
        for cue in EarbudAnimationCue.allCases { reset[cue.rawValue] = ActionLevel.standard.rawValue }
        levels = reset
        UserDefaults.standard.set(levels, forKey: key)
        objectWillChange.send()
    }

    /// 头部四动作的阈值：基准 × 该动作档位倍率。
    func gestureThresholds(for cue: EarbudAnimationCue) -> GestureThresholds {
        let base = GestureThresholds.standard
        let s = level(for: cue).scale
        return GestureThresholds(
            enter: base.enter * s,
            exit: base.exit * s,
            minPeak: base.minPeak * s,
            quietDuration: base.quietDuration,
            refractory: base.refractory
        )
    }

    /// 掷下阶段五动作的阈值：基准 × 该动作档位倍率。
    /// 抬手/翻转/回盒/落定目前复用运动突发检测算法，但各有独立门槛与档位。
    func tossThresholds(for cue: EarbudAnimationCue) -> TossThresholds {
        let base = TossThresholds.standard
        let s = level(for: cue).scale
        return TossThresholds(
            enterRotation: base.enterRotation * s,
            exitRotation: base.exitRotation * s,
            minRotation: base.minRotation * s,
            enterAccel: base.enterAccel * s,
            exitAccel: base.exitAccel * s,
            minAccel: base.minAccel * s,
            quiet: base.quiet,
            refractory: base.refractory
        )
    }
}
