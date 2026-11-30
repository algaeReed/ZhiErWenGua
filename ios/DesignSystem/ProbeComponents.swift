import SwiftUI

// MARK: - 1. 统一卡片
public struct ProbeCard<Content: View>: View {
    let content: Content
    public init(@ViewBuilder content: () -> Content) { self.content = content() }

    public var body: some View {
        content
            .padding(ProbeTheme.s4)
            .background(ProbeTheme.surface, in: RoundedRectangle(cornerRadius: ProbeTheme.radiusMd, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: ProbeTheme.radiusMd, style: .continuous)
                    .stroke(ProbeTheme.hairline, lineWidth: 0.5)
            )
    }
}

// MARK: - 2. 设备状态组件
public struct DeviceStatusRow: View {
    public let name: String
    public let detail: String
    public let connected: Bool

    public init(name: String, detail: String = "", connected: Bool) {
        self.name = name
        self.detail = detail
        self.connected = connected
    }

    public var body: some View {
        HStack(spacing: ProbeTheme.s3) {
            Image(systemName: connected ? "airpodspro" : "airpodspro")
                .font(.system(size: 20))
                .foregroundStyle(connected ? ProbeTheme.ok : ProbeTheme.textTertiary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(ProbeTheme.headline()).foregroundStyle(ProbeTheme.text)
                if !detail.isEmpty {
                    Text(detail).font(ProbeTheme.caption()).foregroundStyle(ProbeTheme.textSecondary)
                }
            }
            Spacer()
            StatusBadge(text: connected ? "已连接" : "未连接", tone: connected ? .ok : .neutral)
        }
        .padding(.vertical, ProbeTheme.s2)
    }
}

// MARK: - 3. 电量组件（含无数据空状态）
public struct BatteryGauge: View {
    public let title: String
    public let state: ValueState
    public let source: DataSource

    public init(title: String, state: ValueState, source: DataSource = .unavailable) {
        self.title = title
        self.state = state
        self.source = source
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: ProbeTheme.s2) {
            HStack {
                Text(title).font(ProbeTheme.caption()).foregroundStyle(ProbeTheme.textSecondary)
                Spacer()
                SourceTag(source: source)
            }
            switch state {
            case .value(let text):
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text(text).font(ProbeTheme.mono(26)).foregroundStyle(ProbeTheme.text)
                    Text("%").font(ProbeTheme.caption()).foregroundStyle(ProbeTheme.textTertiary)
                }
            case .unavailable(let reason):
                Text("—").font(ProbeTheme.mono(26)).foregroundStyle(ProbeTheme.textTertiary)
                Text(reason).font(ProbeTheme.caption(10)).foregroundStyle(ProbeTheme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(ProbeTheme.s3)
        .background(ProbeTheme.surface, in: RoundedRectangle(cornerRadius: ProbeTheme.radiusSm, style: .continuous))
    }
}

// MARK: - 4. 传感器数值组件
public struct SensorValueRow: View {
    public let label: String
    public let state: ValueState
    public let unit: String
    public let source: DataSource

    public init(label: String, state: ValueState, unit: String = "", source: DataSource) {
        self.label = label
        self.state = state
        self.unit = unit
        self.source = source
    }

    public var body: some View {
        HStack(spacing: ProbeTheme.s2) {
            Text(label).font(ProbeTheme.body()).foregroundStyle(ProbeTheme.textSecondary)
            Spacer()
            switch state {
            case .value(let text):
                Text(text + unit)
                    .font(ProbeTheme.mono())
                    .foregroundStyle(ProbeTheme.text)
            case .unavailable(let reason):
                Text(reason).font(ProbeTheme.caption(10)).foregroundStyle(ProbeTheme.textTertiary)
                    .lineLimit(1)
            }
            SourceTag(source: source)
        }
        .padding(.vertical, 6)
    }
}

// MARK: - 5. 图表容器（图表本体由 SignalChart 提供，这里统一外观与来源标识）
public struct SensorChartCard<Content: View>: View {
    public let title: String
    public let source: DataSource
    public let content: Content

    public init(title: String, source: DataSource, @ViewBuilder content: () -> Content) {
        self.title = title
        self.source = source
        self.content = content()
    }

    public var body: some View {
        ProbeCard {
            VStack(alignment: .leading, spacing: ProbeTheme.s3) {
                HStack {
                    Text(title).font(ProbeTheme.headline()).foregroundStyle(ProbeTheme.text)
                    Spacer()
                    SourceTag(source: source)
                }
                content
            }
        }
    }
}

// MARK: - 6. 状态标签
public enum BadgeTone { case ok, warning, error, info, neutral }

public struct StatusBadge: View {
    public let text: String
    public let tone: BadgeTone

    public init(text: String, tone: BadgeTone) {
        self.text = text
        self.tone = tone
    }

    private var color: Color {
        switch tone {
        case .ok: return ProbeTheme.ok
        case .warning: return ProbeTheme.warning
        case .error: return ProbeTheme.error
        case .info: return ProbeTheme.accent
        case .neutral: return ProbeTheme.textTertiary
        }
    }

    public var body: some View {
        Text(text)
            .font(ProbeTheme.caption(10))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.12), in: Capsule())
    }
}

// MARK: - 7. 空状态组件
public struct EmptyStateView: View {
    public let icon: String
    public let title: String
    public let message: String
    public let source: DataSource?

    public init(icon: String, title: String, message: String, source: DataSource? = nil) {
        self.icon = icon
        self.title = title
        self.message = message
        self.source = source
    }

    public var body: some View {
        VStack(spacing: ProbeTheme.s3) {
            Image(systemName: icon)
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(ProbeTheme.textTertiary)
            Text(title).font(ProbeTheme.headline()).foregroundStyle(ProbeTheme.textSecondary)
            Text(message)
                .font(ProbeTheme.caption())
                .foregroundStyle(ProbeTheme.textTertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let source { SourceTag(source: source) }
        }
        .frame(maxWidth: .infinity)
        .padding(ProbeTheme.s5)
    }
}

// MARK: - 8. 加载组件
public struct LoadingView: View {
    public let text: String
    public init(_ text: String = "读取中…") { self.text = text }

    public var body: some View {
        HStack(spacing: ProbeTheme.s2) {
            ProgressView().controlSize(.small).tint(ProbeTheme.accent)
            Text(text).font(ProbeTheme.caption()).foregroundStyle(ProbeTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(ProbeTheme.s4)
    }
}

// MARK: - 9. 错误提示组件
public struct ErrorBanner: View {
    public let message: String
    public let retry: (() -> Void)?

    public init(_ message: String, retry: (() -> Void)? = nil) {
        self.message = message
        self.retry = retry
    }

    public var body: some View {
        HStack(spacing: ProbeTheme.s3) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(ProbeTheme.error)
            Text(message).font(ProbeTheme.body()).foregroundStyle(ProbeTheme.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            if let retry {
                Button("重试", action: retry)
                    .font(ProbeTheme.caption())
                    .foregroundStyle(ProbeTheme.accent)
            }
        }
        .padding(ProbeTheme.s3)
        .background(ProbeTheme.error.opacity(0.10), in: RoundedRectangle(cornerRadius: ProbeTheme.radiusSm, style: .continuous))
    }
}

// MARK: - 10. 日志列表组件
public struct LogListView: View {
    public struct Entry: Identifiable {
        public let id = UUID()
        public let time: String
        public let type: String
        public let source: DataSource
        public let detail: String
        public init(time: String, type: String, source: DataSource, detail: String) {
            self.time = time; self.type = type; self.source = source; self.detail = detail
        }
    }

    public let entries: [Entry]
    public init(_ entries: [Entry]) { self.entries = entries }

    public var body: some View {
        if entries.isEmpty {
            EmptyStateView(icon: "doc.text", title: "暂无事件", message: "开始采集或连接设备后，事件会按时间出现在这里。")
        } else {
            VStack(spacing: 0) {
                ForEach(entries) { e in
                    HStack(alignment: .top, spacing: ProbeTheme.s2) {
                        Text(e.time).font(ProbeTheme.caption(10)).foregroundStyle(ProbeTheme.textTertiary)
                            .frame(width: 62, alignment: .leading)
                        Text(e.type).font(ProbeTheme.caption()).foregroundStyle(ProbeTheme.text)
                            .frame(width: 92, alignment: .leading)
                        Text(e.detail).font(ProbeTheme.caption(10)).foregroundStyle(ProbeTheme.textSecondary)
                            .lineLimit(2)
                        Spacer()
                        SourceTag(source: e.source)
                    }
                    .padding(.vertical, 6)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(ProbeTheme.hairline).frame(height: 0.5)
                    }
                }
            }
        }
    }
}

// MARK: - 11. 数据来源标识组件
public struct SourceTag: View {
    public let source: DataSource
    public init(source: DataSource) { self.source = source }

    public var body: some View {
        HStack(spacing: 3) {
            Circle().fill(source.color).frame(width: 5, height: 5)
            Text(source.label)
                .font(ProbeTheme.caption(9))
                .foregroundStyle(source.color)
        }
    }
}

// MARK: - 12. 页面节标题（工作台版）
public struct SectionTitle: View {
    public let title: String
    public let trailing: String?
    public init(_ title: String, trailing: String? = nil) {
        self.title = title; self.trailing = trailing
    }
    public var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(ProbeTheme.headline(13)).foregroundStyle(ProbeTheme.text)
            Spacer()
            if let trailing {
                Text(trailing).font(ProbeTheme.caption()).foregroundStyle(ProbeTheme.textTertiary)
            }
        }
    }
}
