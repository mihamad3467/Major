import SwiftUI

struct GlassCard<Content: View>: View {
    @EnvironmentObject var store: AppStore
    let content: Content

    init(@ViewBuilder content: () -> Content) { self.content = content() }

    var body: some View {
        content
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(store.activeTheme.surface.opacity(0.86))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(store.activeTheme.accent.opacity(0.28), lineWidth: 1)
                    )
            )
    }
}

struct CrownBrandMark: View {
    @EnvironmentObject var store: AppStore
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: "crown.fill")
            .font(.system(size: size, weight: .bold))
            .foregroundColor(store.activeTheme.accent)
            .shadow(color: store.activeTheme.accent.opacity(0.55), radius: 10)
    }
}
