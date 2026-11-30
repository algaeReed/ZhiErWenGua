import SwiftUI
#if canImport(UIKit)
import UIKit
private typealias PlatformColor = UIColor
#elseif canImport(AppKit)
import AppKit
private typealias PlatformColor = NSColor
#endif

/// 全 App 统一视觉 token：碑林同源「金石纸墨」
///
/// 设计来源：
/// - 碑林：纸墨基底、古金、金石朱印、宋体标题、细线编辑式排版
/// - apple-design：光学字阶、spring 手感、减弱动效
/// - ui-design-languages：语义化 token 单源派生、克制强调色
///
/// 原则：纸墨承载界面，金色只出现在「选中 / 主操作 / 卦象」，朱砂只出现在「印」。
/// 这套 token 同时供 iOS 与 macOS 使用，避免两端曲线/回放组件各写一套颜色。
enum DivTheme {
    // MARK: 语义色（纸墨基底）

    /// 纸底：浅色暖白，深色暖黑
    static let paper = dynamicColor(light: "#FAF7F2", dark: "#161310")
    /// 次级纸面：浅色宣纸浅晕，深色面板
    static let wash = dynamicColor(light: "#F3EDE4", dark: "#211C17")
    /// 主墨色
    static let ink = dynamicColor(light: "#3E2F1F", dark: "#ECE2D0")
    static let inkSoft = dynamicColor(light: "#6E5E4B", dark: "#C7BBA8")
    static let muted = dynamicColor(light: "#9B8B7A", dark: "#A3937C")
    static let faint = dynamicColor(light: "#B7A995", dark: "#81796C")
    static let hairline = dynamicColor(light: "#EAE2D7", dark: "#2E2820")

    // MARK: 强调色（单轴）

    /// 古金：选中态、主操作描边、卦象
    static let gold = dynamicColor(light: "#8A6C4F", dark: "#C9A06B")
    static let goldBright = dynamicColor(light: "#9B7954", dark: "#D9BD83")
    static let goldWash = gold.opacity(0.10)
    /// 朱砂：卦印、落定
    static let cinnabar = dynamicColor(light: "#9E4638", dark: "#C46A56")
    static let cinnabarWash = cinnabar.opacity(0.08)

    /// 揭晓/动画舞台的暖黑底（与 macOS MacTheme.revealInk 同源）
    static let revealInk = color(platformColor(hex: "#161310"))
    static let revealPanel = color(platformColor(hex: "#211C17"))
    static let revealGold = color(platformColor(hex: "#C9A06B"))
    static let revealGoldSoft = revealGold.opacity(0.55)

    // MARK: 圆角（单源派生，对应 shadcn --radius 体系）

    static let radiusSm: CGFloat = 6
    static let radiusMd: CGFloat = 10
    static let radiusLg: CGFloat = 14

    // MARK: 动效

    static let press = Animation.spring(response: 0.26, dampingFraction: 0.72)
    static let select = Animation.spring(response: 0.32, dampingFraction: 0.78)

    // MARK: 字阶

    /// 品牌大标题：宋体拉开气质，避免系统默认 sans 的模板感
    static func display(_ size: CGFloat = 34) -> Font {
        .custom("Songti SC", size: size).weight(.semibold)
    }

    /// 章节标题：小字 + 字距，建立编辑式层级
    static func section(_ size: CGFloat = 12) -> Font {
        .system(size: size, weight: .semibold, design: .default)
    }

    private static func dynamicColor(light: String, dark: String) -> Color {
        let lightColor = platformColor(hex: light)
        let darkColor = platformColor(hex: dark)
        #if canImport(UIKit)
        return Color(uiColor: PlatformColor { traits in
            traits.userInterfaceStyle == .dark ? darkColor : lightColor
        })
        #else
        return Color(nsColor: PlatformColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? darkColor : lightColor
        })
        #endif
    }
}

private func platformColor(hex: String) -> PlatformColor {
    let raw = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
    let value = UInt32(raw, radix: 16) ?? 0
    let r = CGFloat((value >> 16) & 0xFF) / 255
    let g = CGFloat((value >> 8) & 0xFF) / 255
    let b = CGFloat(value & 0xFF) / 255
    #if canImport(UIKit)
    return UIColor(red: r, green: g, blue: b, alpha: 1)
    #else
    return NSColor(calibratedRed: r, green: g, blue: b, alpha: 1)
    #endif
}

private func color(_ platform: PlatformColor) -> Color {
    #if canImport(UIKit)
    return Color(uiColor: platform)
    #else
    return Color(nsColor: platform)
    #endif
}

/// 按压回缩 + spring 回弹
struct PressStyle: ButtonStyle {
    var scale: CGFloat = 0.975

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(DivTheme.press, value: configuration.isPressed)
    }
}

/// 实色墨按钮：金石纸墨主操作
struct InkButton: View {
    let title: String
    let systemImage: String?
    let action: () -> Void

    init(_ title: String, systemImage: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let systemImage {
                    Image(systemName: systemImage)
                }
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .kerning(1)
            }
            .foregroundStyle(DivTheme.paper)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(DivTheme.ink, in: RoundedRectangle(cornerRadius: DivTheme.radiusMd, style: .continuous))
        }
        .buttonStyle(PressStyle())
    }
}

/// 章节标题 + 细分隔线
struct SectionHeader: View {
    let title: String
    var trailing: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(DivTheme.section())
                    .foregroundStyle(DivTheme.ink)
                    .kerning(1.2)
                Spacer()
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 11))
                        .foregroundStyle(DivTheme.faint)
                }
            }
            .padding(.bottom, 8)
            Rectangle()
                .fill(DivTheme.hairline)
                .frame(height: 0.5)
        }
    }
}

/// 品牌头：宋体大字 + 朱砂小印。右侧 accessory 可塞入设备状态，避免单独占一整行。
struct DivinationBrandHeader<Accessory: View>: View {
    private let accessory: Accessory

    init(@ViewBuilder accessory: () -> Accessory = { EmptyView() }) {
        self.accessory = accessory()
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("掷耳问卦")
                    .font(DivTheme.display())
                    .foregroundStyle(DivTheme.ink)
                Text("以耳为筊 · 以动成卦")
                    .font(.system(size: 13))
                    .foregroundStyle(DivTheme.muted)
            }
            Spacer(minLength: 6)
            accessory
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .stroke(DivTheme.cinnabar.opacity(0.85), lineWidth: 1.2)
                    .frame(width: 30, height: 30)
                Text("卜")
                    .font(.custom("Songti SC", size: 17))
                    .foregroundStyle(DivTheme.cinnabar)
            }
        }
        .padding(.top, 4)
    }
}
