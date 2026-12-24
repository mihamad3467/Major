import SwiftUI

struct SplashView: View {
    @EnvironmentObject var store: AppStore
    @State private var progress: CGFloat = 0.15

    var body: some View {
        ZStack {
            store.activeTheme.background.ignoresSafeArea()
            RadialGradient(
                colors: [store.activeTheme.accent.opacity(0.26), .clear],
                center: .top, startRadius: 20, endRadius: 340
            ).ignoresSafeArea()
            VStack(spacing: 16) {
                Spacer()
                CrownBrandMark(size: 72)
                Text("MAJOR AI")
                    .font(.system(size: 40, weight: .black, design: .rounded))
                    .foregroundColor(store.activeTheme.text)
                Text("108 SPECIALIZED AGENTS")
                    .font(.caption.monospaced().weight(.bold))
                    .foregroundColor(store.activeTheme.accent)
                    .tracking(3)
                Spacer()
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12)).frame(height: 6)
                    Capsule().fill(store.activeTheme.accent).frame(width: 210 * progress, height: 6)
                }.frame(width: 210)
                Spacer().frame(height: 40)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.8)) { progress = 1.0 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                withAnimation(.easeOut(duration: 0.25)) { store.showSplash = false }
            }
        }
    }
}
