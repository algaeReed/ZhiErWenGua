import SwiftUI

/// 调试页视觉 token：全部派生自「金石纸墨」DivTheme，与主链路保持同一套主题。
/// 只定义颜色 / 间距 / 字阶 / 圆角，不包含任何业务逻辑。
public enum ProbeTheme {

    // MARK: - 基底（纸墨）
    public static let canvas = DivTheme.paper
    public static let surface = DivTheme.wash
    public static let surfaceRaised = DivTheme.wash.opacity(0.85)
    public static let hairline = DivTheme.hairline

    // MARK: - 文字
    public static let text = DivTheme.ink
    public static let textSecondary = DivTheme.inkSoft
    public static let textTertiary = DivTheme.muted

    // MARK: - 强调（古金）
    public static let accent = DivTheme.gold
    public static let accentSoft = DivTheme.goldWash

    // MARK: - 状态语义色（同一色系内区分）
    public static let ok = DivTheme.gold
    public static let warning = DivTheme.goldBright
    public static let error = DivTheme.cinnabar

    // MARK: - 数据来源色（真实性标识，不参与美学强调）
    public static let sourceReal = DivTheme.gold
    public static let sourceExperimental = DivTheme.goldBright
    public static let sourceDemo = DivTheme.cinnabar
    public static let sourceUnavailable = DivTheme.faint

    // MARK: - 间距（4pt 栅格）
    public static let s1: CGFloat = 4
    public static let s2: CGFloat = 8
    public static let s3: CGFloat = 12
    public static let s4: CGFloat = 16
    public static let s5: CGFloat = 20
    public static let s6: CGFloat = 24

    // MARK: - 圆角（克制）
    public static let radiusSm: CGFloat = 6
    public static let radiusMd: CGFloat = 10
    public static let radiusLg: CGFloat = 14

    // MARK: - 字阶
    public static func title(_ size: CGFloat = 22) -> Font {
        DivTheme.display(size)
    }
    public static func headline(_ size: CGFloat = 15) -> Font {
        .system(size: size, weight: .medium)
    }
    public static func body(_ size: CGFloat = 13) -> Font {
        .system(size: size, weight: .regular)
    }
    public static func caption(_ size: CGFloat = 11) -> Font {
        .system(size: size, weight: .regular)
    }
    public static func mono(_ size: CGFloat = 13) -> Font {
        .system(size: size, weight: .regular, design: .monospaced)
    }
}

/// 数据来源：所有展示数值的组件都携带它，防止真实/实验/模拟混淆。
public enum DataSource: String {
    case real           // 公开 API 实际读取
    case experimental   // 实验性读取，未充分验证
    case demo           // 模拟数据
    case unavailable    // 暂时无法读取

    public var label: String {
        switch self {
        case .real: return "真实数据"
        case .experimental: return "实验数据"
        case .demo: return "模拟数据"
        case .unavailable: return "不可用"
        }
    }

    public var color: Color {
        switch self {
        case .real: return ProbeTheme.sourceReal
        case .experimental: return ProbeTheme.sourceExperimental
        case .demo: return ProbeTheme.sourceDemo
        case .unavailable: return ProbeTheme.sourceUnavailable
        }
    }
}

/// 数值可用性：无数据时显示原因，而不是编造 0。
public enum ValueState {
    case value(String)
    case unavailable(reason: String)
}
