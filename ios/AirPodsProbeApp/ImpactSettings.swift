import Foundation

/// 撞击检测敏感度。借鉴 secret-agent 的 Low/Medium/High 设计。
/// 阈值是绝对 RMS 下限，自适应底噪仍按 4×baseline 叠加。
enum ImpactSensitivity: String, CaseIterable, Identifiable {
    case low      // 安静环境，避免关门/说话误触发
    case medium   // 默认，E6b 实测最优
    case high     // 嘈杂环境或轻放也想检出

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .low: return "低"
        case .medium: return "标准"
        case .high: return "高"
        }
    }

    var label: String {
        switch self {
        case .low: return "低（抗误触）"
        case .medium: return "标准（推荐）"
        case .high: return "高（灵敏）"
        }
    }

    var floor: Float {
        switch self {
        case .low: return 0.03
        case .medium: return 0.02
        case .high: return 0.012
        }
    }

    var hint: String {
        switch self {
        case .low: return "阈值 0.030 · 只有很用力掷才触发"
        case .medium: return "阈值 0.020 · E6b 实测最优，需用力掷"
        case .high: return "阈值 0.012 · 轻放也可能触发，误报增多"
        }
    }
}

final class ImpactSettings: ObservableObject {
    static let shared = ImpactSettings()

    @Published var level: ImpactSensitivity {
        didSet { UserDefaults.standard.set(level.rawValue, forKey: key) }
    }

    private let key = "impact.sensitivity.v1"

    init() {
        let raw = UserDefaults.standard.string(forKey: key) ?? ""
        level = ImpactSensitivity(rawValue: raw) ?? .medium
    }

    var floor: Float { level.floor }
}

/// 动作识别敏感度：一个档位同时作用于「静心摇卦」与「掷耳问卦」的阈值。
/// 底层仍复用各自独立的设置对象，便于以后单独标定某个动作。
enum MotionSensitivity: String, CaseIterable, Identifiable {
    case standard
    case sensitive
    case robust

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .standard: return "标准"
        case .sensitive: return "灵敏"
        case .robust: return "稳定"
        }
    }

    var detail: String {
        switch self {
        case .standard: return "默认阈值，按实测数据调校，适合大多数佩戴状态"
        case .sensitive: return "降低触发门槛，动作幅度小或耳机较松时选用，误触会增多"
        case .robust: return "提高触发门槛，动作幅度大或容易误判时选用"
        }
    }

    func apply() {
        switch self {
        case .standard:
            GestureSettings.shared.apply(.standard, source: "标准")
            TossSettings.shared.apply(.standard, source: "标准")
        case .sensitive:
            GestureSettings.shared.apply(.sensitive, source: "灵敏")
            TossSettings.shared.apply(.sensitive, source: "灵敏")
        case .robust:
            GestureSettings.shared.apply(.robust, source: "稳定")
            TossSettings.shared.apply(.robust, source: "稳定")
        }
    }

    static var current: MotionSensitivity {
        let source = GestureSettings.shared.source
        if source == "灵敏" { return .sensitive }
        if source == "稳定" || source == "迟钝" { return .robust }
        return .standard
    }
}
