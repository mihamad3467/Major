import SwiftUI

public struct MajorTheme: Identifiable, Codable, Equatable {
    public var id: String
    public var name: String
    public var subtitle: String
    public var category: String
    public var backgroundHex: String
    public var surfaceHex: String
    public var accentHex: String
    public var textHex: String
    public var isFavorite: Bool
    public var isBuiltIn: Bool

    public var background: Color { Color(hex: backgroundHex) }
    public var surface: Color { Color(hex: surfaceHex) }
    public var accent: Color { Color(hex: accentHex) }
    public var text: Color { Color(hex: textHex) }

    public static let presets: [MajorTheme] = [
        .init(id: "cyber_red", name: "Cyber Red", subtitle: "أسود مع نيون أحمر حاد", category: "Cyberpunk", backgroundHex: "#06060A", surfaceHex: "#121018", accentHex: "#FF1744", textHex: "#F5F7FA", isFavorite: true, isBuiltIn: true),
        .init(id: "dark_minimal", name: "Dark Minimal", subtitle: "أسود مطفي مع فضي أنيق", category: "Minimal", backgroundHex: "#09090D", surfaceHex: "#15151C", accentHex: "#E5E7EB", textHex: "#F9FAFB", isFavorite: true, isBuiltIn: true),
        .init(id: "hacker_matrix", name: "Hacker Core", subtitle: "أسود مع أخضر نيون تقني", category: "Hacker", backgroundHex: "#050A07", surfaceHex: "#0D1711", accentHex: "#00E676", textHex: "#E8F5E9", isFavorite: false, isBuiltIn: true),
        .init(id: "neon_blue", name: "Neon Blue", subtitle: "أزرق كهربائي مستقبلي", category: "Neon", backgroundHex: "#050814", surfaceHex: "#0E162B", accentHex: "#00B0FF", textHex: "#E3F2FD", isFavorite: false, isBuiltIn: true),
        .init(id: "anime_dark", name: "Anime Dark", subtitle: "بنفسجي قاتم بطابع أنمي", category: "Anime", backgroundHex: "#090612", surfaceHex: "#171026", accentHex: "#C026D3", textHex: "#FAF5FF", isFavorite: false, isBuiltIn: true),
        .init(id: "gothic_crimson", name: "Gothic Blood", subtitle: "قوطي داكن مع قرمزي عميق", category: "Gothic", backgroundHex: "#080506", surfaceHex: "#160D10", accentHex: "#D50000", textHex: "#F3E5E5", isFavorite: false, isBuiltIn: true),
        .init(id: "glass_black", name: "Glass Black", subtitle: "زجاجي بلمسة رمادية", category: "Minimal", backgroundHex: "#07090D", surfaceHex: "#141A24", accentHex: "#94A3B8", textHex: "#F8FAFC", isFavorite: false, isBuiltIn: true),
        .init(id: "royal_gold", name: "Royal Black", subtitle: "ملكي أسود وذهبي فاخر", category: "Luxury", backgroundHex: "#080705", surfaceHex: "#17140E", accentHex: "#F59E0B", textHex: "#FFFBEB", isFavorite: false, isBuiltIn: true),
        .init(id: "moonlight", name: "Moonlight", subtitle: "أزرق قمري هادئ", category: "Minimal", backgroundHex: "#0B0F14", surfaceHex: "#161E29", accentHex: "#7DD3FC", textHex: "#F0F9FF", isFavorite: false, isBuiltIn: true),
        .init(id: "ice_cyan", name: "Ice Cyan", subtitle: "سماوي نيون حاد", category: "Neon", backgroundHex: "#040A0E", surfaceHex: "#0C1820", accentHex: "#00E5FF", textHex: "#E0F7FA", isFavorite: false, isBuiltIn: true),
        .init(id: "amber_grid", name: "Amber Grid", subtitle: "كهرماني مستقبلي", category: "Cyberpunk", backgroundHex: "#0A0704", surfaceHex: "#1A120A", accentHex: "#FF9100", textHex: "#FFF3E0", isFavorite: false, isBuiltIn: true),
        .init(id: "red_obsidian", name: "Red Obsidian", subtitle: "أوبسيديان وأحمر ناري", category: "Cyberpunk", backgroundHex: "#050507", surfaceHex: "#140B0E", accentHex: "#FF2E63", textHex: "#FFFFFF", isFavorite: false, isBuiltIn: true)
    ]
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        if cleaned.count == 6 {
            self.init(
                red: Double((int >> 16) & 0xFF) / 255.0,
                green: Double((int >> 8) & 0xFF) / 255.0,
                blue: Double(int & 0xFF) / 255.0
            )
        } else {
            self.init(red: 1, green: 0.09, blue: 0.27)
        }
    }
}
