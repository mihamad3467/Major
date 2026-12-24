import SwiftUI

@main
struct MajorHackPanelApp: App {
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            Group {
                if store.showSplash {
                    SplashView()
                } else {
                    RootTabView()
                }
            }
            .environmentObject(store)
        }
    }
}
