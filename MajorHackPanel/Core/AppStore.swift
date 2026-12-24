import SwiftUI

@MainActor
public final class AppStore: ObservableObject {
    @Published public var showSplash = true
    @Published public var activeThemeID: String
    @Published public var themes: [MajorTheme]
    @Published public var agents: [AgentConfig]
    @Published public var agentHistories: [String: [AgentMessage]]
    @Published public var globalModel: String
    @Published public var globalWebSearch: Bool
    @Published public var apiKeyConfigured: Bool = false

    private let ud = UserDefaults.standard
    public let gemini = GeminiAPIClient()
    public let apiKeyAccount = "google_gemini_api_key"
    public let devTelegramURL = "https://t.me/Maj_ors0"

    public var activeTheme: MajorTheme {
        themes.first(where: { $0.id == activeThemeID }) ?? MajorTheme.presets[0]
    }

    public init() {
        self.activeThemeID = ud.string(forKey: "mhp2_active_theme") ?? "cyber_red"
        self.themes = Self.load("mhp2_themes", default: MajorTheme.presets)
        let loadedModel = ud.string(forKey: "mhp2_global_model") ?? AgentRegistry.defaultModel
        let cleanModel = (loadedModel == "gemini-2.5-flash" || loadedModel.isEmpty) ? AgentRegistry.defaultModel : loadedModel
        self.globalModel = cleanModel
        self.globalWebSearch = ud.object(forKey: "mhp2_global_search") as? Bool ?? false

        var loadedAgents = Self.load("mhp2_agents", default: AgentRegistry.allDefaults)
        if loadedAgents.count < AgentRegistry.allDefaults.count {
            loadedAgents = AgentRegistry.allDefaults
        }
        for i in loadedAgents.indices where loadedAgents[i].model == "gemini-2.5-flash" || loadedAgents[i].model.isEmpty {
            loadedAgents[i].model = cleanModel
        }
        self.agents = loadedAgents
        self.agentHistories = Self.load("mhp2_histories", default: [:])
        self.apiKeyConfigured = !(KeychainStore.read(for: apiKeyAccount) ?? "").isEmpty
        persist()
    }

    private static func load<T: Decodable>(_ key: String, default fallback: T) -> T {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode(T.self, from: data) else {
            return fallback
        }
        return decoded
    }

    public func persist() {
        ud.set(activeThemeID, forKey: "mhp2_active_theme")
        ud.set(globalModel, forKey: "mhp2_global_model")
        ud.set(globalWebSearch, forKey: "mhp2_global_search")
        if let d = try? JSONEncoder().encode(themes) { ud.set(d, forKey: "mhp2_themes") }
        if let d = try? JSONEncoder().encode(agents) { ud.set(d, forKey: "mhp2_agents") }
        if let d = try? JSONEncoder().encode(agentHistories) { ud.set(d, forKey: "mhp2_histories") }
    }

    public func applyModelToAllAgents(_ newModel: String) {
        let trimmed = newModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        globalModel = trimmed
        for i in agents.indices {
            agents[i].model = trimmed
        }
        persist()
    }

    public func saveAPIKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            KeychainStore.delete(for: apiKeyAccount)
        } else {
            KeychainStore.save(trimmed, for: apiKeyAccount)
        }
        apiKeyConfigured = !(KeychainStore.read(for: apiKeyAccount) ?? "").isEmpty
    }

    public func currentAPIKey() -> String {
        KeychainStore.read(for: apiKeyAccount) ?? ""
    }

    public func clearAllHistories() {
        agentHistories = [:]
        persist()
    }
}
