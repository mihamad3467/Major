import SwiftUI

struct ThemesView: View {
    @EnvironmentObject var store: AppStore
    @State private var filter = "الكل"
    @State private var showCreate = false

    let filters = ["الكل", "مفضلة", "Cyberpunk", "Minimal", "Neon", "Anime", "Hacker", "Luxury"]

    var shown: [MajorTheme] {
        switch filter {
        case "الكل": return store.themes
        case "مفضلة": return store.themes.filter { $0.isFavorite }
        default: return store.themes.filter { $0.category == filter }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 12) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(filters, id: \.self) { f in
                                Button(f) { filter = f }
                                    .font(.caption.weight(.bold))
                                    .padding(.horizontal, 14).padding(.vertical, 8)
                                    .background(filter == f ? store.activeTheme.accent : store.activeTheme.surface)
                                    .foregroundColor(filter == f ? .black : store.activeTheme.text)
                                    .clipShape(Capsule())
                            }
                        }
                    }

                    ForEach(shown) { t in
                        GlassCard {
                            HStack(spacing: 12) {
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(LinearGradient(colors: [t.background, t.accent], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .frame(width: 54, height: 54)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(t.name).font(.headline).foregroundColor(store.activeTheme.text)
                                    Text(t.subtitle).font(.caption).foregroundColor(.secondary)
                                }
                                Spacer()
                                Button(store.activeThemeID == t.id ? "مطبق" : "تطبيق") {
                                    store.activeThemeID = t.id
                                    store.persist()
                                }
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 14).padding(.vertical, 7)
                                .background(store.activeThemeID == t.id ? Color.green.opacity(0.24) : store.activeTheme.accent)
                                .foregroundColor(store.activeThemeID == t.id ? .green : .black)
                                .clipShape(Capsule())
                            }
                        }
                    }
                }
                .padding()
            }
            .background(store.activeTheme.background.ignoresSafeArea())
            .navigationTitle("الثيمات")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showCreate = true } label: { Image(systemName: "plus.circle.fill") }
                }
            }
            .sheet(isPresented: $showCreate) { CreateThemeSheet() }
        }
    }
}

struct CreateThemeSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) var dismiss
    @State private var name = ""
    @State private var bg = "#06060A"
    @State private var accent = "#FF1744"

    var body: some View {
        NavigationStack {
            Form {
                TextField("اسم الثيم", text: $name)
                TextField("لون الخلفية HEX", text: $bg)
                TextField("لون النيون HEX", text: $accent)
            }
            .navigationTitle("ثيم جديد")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("حفظ") {
                        let t = MajorTheme(
                            id: "custom_\(Int(Date().timeIntervalSince1970))",
                            name: name.isEmpty ? "Custom Theme" : name,
                            subtitle: "ثيم مخصص",
                            category: "Custom",
                            backgroundHex: bg,
                            surfaceHex: "#15151C",
                            accentHex: accent,
                            textHex: "#FFFFFF",
                            isFavorite: true,
                            isBuiltIn: false
                        )
                        store.themes.insert(t, at: 0)
                        store.activeThemeID = t.id
                        store.persist()
                        dismiss()
                    }
                }
            }
        }
    }
}
