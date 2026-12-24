import SwiftUI

struct RootTabView: View {
    @EnvironmentObject var store: AppStore

    var body: some View {
        TabView {
            AgentsView()
                .tabItem { Label("الوكلاء (108)", systemImage: "brain.head.profile") }
            ThemesView()
                .tabItem { Label("الثيمات", systemImage: "paintpalette.fill") }
            SettingsView()
                .tabItem { Label("الإعدادات", systemImage: "gearshape.fill") }
        }
        .tint(store.activeTheme.accent)
        .preferredColorScheme(.dark)
    }
}
