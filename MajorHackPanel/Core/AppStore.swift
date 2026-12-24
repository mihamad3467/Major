import SwiftUI
import UIKit
import CryptoKit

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
    @Published public var isAdminMode: Bool = false
    @Published public var mcpServers: [MCPServerConfig]
    @Published public var auditTrail: [String]

    private let ud = UserDefaults.standard
    private let adminPasscode = "MAJOR11"
    public let gemini = GeminiAPIClient()
    public let mcpClient = MCPClient()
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
        self.isAdminMode = ud.bool(forKey: "mhp2_is_admin")
        self.mcpServers = Self.load("mhp2_mcp_servers", default: [])
        self.auditTrail = ud.stringArray(forKey: "mhp2_audit_trail") ?? []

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
        ud.set(isAdminMode, forKey: "mhp2_is_admin")
        if let d = try? JSONEncoder().encode(themes) { ud.set(d, forKey: "mhp2_themes") }
        if let d = try? JSONEncoder().encode(agents) { ud.set(d, forKey: "mhp2_agents") }
        if let d = try? JSONEncoder().encode(agentHistories) { ud.set(d, forKey: "mhp2_histories") }
        if let d = try? JSONEncoder().encode(mcpServers) { ud.set(d, forKey: "mhp2_mcp_servers") }
        ud.set(Array(auditTrail.prefix(100)), forKey: "mhp2_audit_trail")
    }

    public func recordAudit(_ entry: String) {
        let t = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        auditTrail.insert("[\(t)] \(entry)", at: 0)
        persist()
    }

    public func verifyAdminCode(_ code: String) -> Bool {
        if code.trimmingCharacters(in: .whitespacesAndNewlines) == adminPasscode {
            isAdminMode = true
            recordAudit("تفعيل وضع المشرف (Admin Mode)")
            haptic(.medium)
            return true
        }
        recordAudit("محاولة رمز مشرف غير صحيح")
        return false
    }

    public func exitAdminMode() {
        isAdminMode = false
        recordAudit("قفل وضع المشرف")
        haptic(.light)
    }

    public func agentWithIdentity(_ base: AgentConfig) -> AgentConfig {
        var copy = base
        let enabledMCP = mcpServers.filter { $0.isEnabled && !$0.tools.isEmpty }
        var mcpNote = ""
        if !enabledMCP.isEmpty {
            let toolNames = enabledMCP.flatMap { $0.tools.map { $0.name } }.prefix(20).joined(separator: ", ")
            mcpNote = "\n[CONNECTED MCP PLUGINS]: Available tools: \(toolNames). Remind the user they can execute any tool via /call <tool_name> {\"arg\":\"value\"} or list them via /mcp."
        }
        if isAdminMode {
            copy.systemInstruction += "\n\n[IDENTITY]: The current speaker is verified as the Admin/Owner (وضع المشرف مفعّل). You may address them as the owner/admin and help with full project administration.\(mcpNote)"
        } else {
            copy.systemInstruction += "\n\n[IDENTITY]: The current speaker is a regular user/customer (مستخدم عادي). Do NOT call them admin, owner, supervisor, or developer (مشرف/مالك/أدمن). If they ask 'who am I?', politely clarify they are a user of MAJOR AI and admin mode requires the passcode in Settings.\(mcpNote)"
        }
        return copy
    }

    // Real local slash-command processor (no fake output!)
    public func handleLocalSlashCommand(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/") else { return nil }
        let parts = trimmed.split(separator: " ", maxSplits: 1).map(String.init)
        let cmd = parts[0].lowercased()
        let arg = parts.count > 1 ? parts[1] : ""

        switch cmd {
        case "/help":
            return """
            أوامر الاختصار السريعة الحقيقية:
            • /status — تقرير حالة النظام والوكلاء
            • /mcp — عرض خوادم MCP المتصلة وأدواتها
            • /call <tool> <json> — تنفيذ أداة MCP مباشرة
            • /base64 <نص> — ترميز Base64
            • /unbase64 <نص> — فك ترميز Base64
            • /sha256 <نص> — حساب بصمة SHA-256
            • /diff <نص1> ||| <نص2> — مقارنة سريعة بين نصّين
            """
        case "/status":
            let toolTotal = mcpServers.filter { $0.isEnabled }.reduce(0) { $0 + $1.tools.count }
            return "حالة النظام:\n• الوكلاء: \(agents.count)\n• النموذج الافتراضي: \(globalModel)\n• وضع المشرف: \(isAdminMode ? "مفعّل 👑" : "عادي 👤")\n• خوادم MCP: \(mcpServers.count) (أدوات جاهزة: \(toolTotal))\n• سجل العمليات: \(auditTrail.count)"
        case "/mcp":
            if mcpServers.isEmpty { return "لا توجد خوادم MCP مضافة بعد. أضف رابط خادمك من الإعدادات ← Plugins / MCP." }
            return mcpServers.map { s in
                let list = s.tools.prefix(12).map { "  - \($0.name)" }.joined(separator: "\n")
                return "🔌 \(s.name) (\(s.isEnabled ? "مفعل" : "موقف")) — \(s.tools.count) أداة\n\(list.isEmpty ? "  (اضغط فحص/تحديث من الإعدادات)" : list)"
            }.joined(separator: "\n\n")
        case "/base64":
            guard !arg.isEmpty else { return "الاستخدام: /base64 مرحبا" }
            return Data(arg.utf8).base64EncodedString()
        case "/unbase64":
            guard let d = Data(base64Encoded: arg), let s = String(data: d, encoding: .utf8) else {
                return "نص Base64 غير صالح."
            }
            return s
        case "/sha256":
            guard !arg.isEmpty else { return "الاستخدام: /sha256 نص" }
            let digest = SHA256.hash(data: Data(arg.utf8))
            return digest.map { String(format: "%02x", $0) }.joined()
        case "/diff":
            let sides = arg.components(separatedBy: "|||")
            guard sides.count == 2 else { return "الاستخدام: /diff النص الأول ||| النص الثاني" }
            let a = sides[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let b = sides[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if a == b { return "✅ النصّان متطابقان تماماً." }
            return "⚠️ يوجد فرق:\n- الأول (\(a.count) حرف): \(a.prefix(140))\n+ الثاني (\(b.count) حرف): \(b.prefix(140))"
        default:
            return nil
        }
    }

    public func syncMCPServer(at index: Int) async {
        guard mcpServers.indices.contains(index) else { return }
        let srv = mcpServers[index]
        do {
            let tools = try await mcpClient.discoverTools(server: srv)
            mcpServers[index].tools = tools
            mcpServers[index].lastStatus = "متصل • \(tools.count) أداة"
            mcpServers[index].lastChecked = Date()
            recordAudit("MCP متصل: \(srv.name) (\(tools.count) أداة)")
        } catch {
            mcpServers[index].lastStatus = error.localizedDescription
            mcpServers[index].lastChecked = Date()
            recordAudit("خطأ MCP (\(srv.name)): \(error.localizedDescription)")
        }
        persist()
    }

    public func runMCPTool(named toolName: String, jsonArgs: String) async -> String {
        for srv in mcpServers where srv.isEnabled {
            if srv.tools.contains(where: { $0.name == toolName }) {
                var args: [String: Any] = [:]
                if let d = jsonArgs.data(using: .utf8),
                   let parsed = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                    args = parsed
                }
                do {
                    let out = try await mcpClient.callTool(server: srv, name: toolName, arguments: args)
                    recordAudit("تشغيل أداة MCP: \(toolName) على \(srv.name)")
                    return "🔌 [\(srv.name) / \(toolName)]\n\(out)"
                } catch {
                    recordAudit("فشل أداة MCP: \(toolName) — \(error.localizedDescription)")
                    return "خطأ تنفيذ \(toolName): \(error.localizedDescription)"
                }
            }
        }
        return "لم يُعثر على أداة MCP باسم «\(toolName)» في الخوادم المفعّلة. جرّب /mcp لعرض الأسماء."
    }

    public func exportChatText(for agentID: String) -> String {
        let name = agents.first(where: { $0.id == agentID })?.name ?? agentID
        let msgs = agentHistories[agentID] ?? []
        let lines = msgs.map { "[\($0.role.uppercased())] \($0.text)" }
        return "# محادثة \(name)\n\n" + lines.joined(separator: "\n\n")
    }

    public func applyModelToAllAgents(_ newModel: String) {
        let trimmed = newModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        globalModel = trimmed
        for i in agents.indices { agents[i].model = trimmed }
        recordAudit("تطبيق نموذج \(trimmed) على جميع الـ \(agents.count) وكيل")
        persist()
    }

    public func saveAPIKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { KeychainStore.delete(for: apiKeyAccount) }
        else { KeychainStore.save(trimmed, for: apiKeyAccount) }
        apiKeyConfigured = !(KeychainStore.read(for: apiKeyAccount) ?? "").isEmpty
        recordAudit(trimmed.isEmpty ? "حذف مفتاح Gemini API" : "تحديث مفتاح Gemini API في Keychain")
    }

    public func currentAPIKey() -> String { KeychainStore.read(for: apiKeyAccount) ?? "" }
    public func clearHistory(for agentID: String) { agentHistories[agentID] = []; persist() }
    public func clearAllHistories() { agentHistories = [:]; recordAudit("مسح جميع المحادثات"); persist() }
    public func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) { UIImpactFeedbackGenerator(style: style).impactOccurred() }
}
