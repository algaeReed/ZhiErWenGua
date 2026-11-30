import SwiftUI
import Combine

/// 规避本机 Xcode-beta 的 @State 宏异常：用 ObservableObject 承载调试页开关。
final class DebugSheetController: ObservableObject {
    @Published var showDebug = false
}

/// 用户端主入口仍是占卜；右下角保留一个低干扰的调试入口。
/// 调试页通过悬浮按钮进入，不影响正常起卦流程。
struct AppShellView: View {
    @StateObject private var debugStore = MobileStore()
    @StateObject private var sheet = DebugSheetController()

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            ContentView()

            Button {
                sheet.showDebug = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(DivTheme.gold)
                    .frame(width: 38, height: 38)
                    .background(DivTheme.paper.opacity(0.92), in: Circle())
                    .overlay(
                        Circle()
                            .stroke(DivTheme.gold.opacity(0.45), lineWidth: 1)
                    )
                    .shadow(color: DivTheme.ink.opacity(0.10), radius: 8, y: 3)
            }
            .buttonStyle(PressStyle())
            .padding(.trailing, 18)
            .padding(.bottom, 22)
            .accessibilityLabel("调试")
        }
        .fullScreenCover(
            isPresented: Binding(
                get: { sheet.showDebug },
                set: { sheet.showDebug = $0 }
            )
        ) {
            NavigationStack {
                MobileHomePage(store: debugStore)
                    .navigationTitle("调试 / 设置")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("关闭") { sheet.showDebug = false }
                                .foregroundStyle(DivTheme.gold)
                        }
                    }
            }
        }
    }
}
