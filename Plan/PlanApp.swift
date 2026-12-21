import SwiftUI

@main
struct PlanApp: App {
    @StateObject private var store = PlanStore.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .tint(Color.accent)
        }
    }
}
