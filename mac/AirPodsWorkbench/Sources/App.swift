import SwiftUI

@main
struct AirPodsWorkbenchApp: App {
    @StateObject private var store = MacDivinationStore()

    var body: some Scene {
        WindowGroup("掷耳问卦") {
            MacDivinationView(store: store)
                .frame(minWidth: 900, minHeight: 700)
        }
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1200, height: 900)
    }
}
