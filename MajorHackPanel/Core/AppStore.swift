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
    @Published public var smartMemories: [String]
    @Published public var responseStyle: String
    @Published public var chatMode: String

    public static let responseStyles = ["تلقائي", "مختصر ومباشر", "مفصل وشامل", "برمجي وتقني", "سعودي ودود", "رسمي واحترافي"]
    public static let chatModes = ["عادي", "بحث عميق", "وضع الدراسة", "تحليل بيانات", "برومبت"]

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
        self.smartMemories = ud.stringArray(forKey: "mhp2_smart_memories") ?? []
        self.responseStyle = ud.string(forKey: "mhp2_response_style") ?? "تلقائي"
        self.chatMode = ud.string(forKey: "mhp2_chat_mode") ?? "عادي"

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
        ud.set(responseStyle, forKey: "mhp2_response_style")
        ud.set(chatMode, forKey: "mhp2_chat_mode")
        if let d = try? JSONEncoder().encode(themes) { ud.set(d, forKey: "mhp2_themes") }
        if let d = try? JSONEncoder().encode(agents) { ud.set(d, forKey: "mhp2_agents") }
        if let d = try? JSONEncoder().encode(agentHistories) { ud.set(d, forKey: "mhp2_histories") }
        if let d = try? JSONEncoder().encode(mcpServers) { ud.set(d, forKey: "mhp2_mcp_servers") }
        ud.set(Array(auditTrail.prefix(100)), forKey: "mhp2_audit_trail")
        ud.set(Array(smartMemories.prefix(50)), forKey: "mhp2_smart_memories")
    }

    public func addSmartMemory(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if !smartMemories.contains(clean) {
            smartMemories.insert(clean, at: 0)
            recordAudit("إضافة ذاكرة ذكية")
            haptic(.light)
        }
    }

    public func removeSmartMemory(at offsets: IndexSet) {
        smartMemories.remove(atOffsets: offsets)
        persist()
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
        var extra = ""

        if !enabledMCP.isEmpty {
            let toolNames = enabledMCP.flatMap { $0.tools.map { $0.name } }.prefix(20).joined(separator: ", ")
            extra += "\n[CONNECTED MCP PLUGINS]: Available tools: \(toolNames). Remind the user they can execute any tool via /call <tool_name> {\"arg\":\"value\"} or list them via /mcp."
        }

        if !smartMemories.isEmpty {
            let memText = smartMemories.prefix(20).map { "- \($0)" }.joined(separator: "\n")
            extra += "\n[SMART MEMORY — Remembered user context]:\n\(memText)"
        }

        if responseStyle != "تلقائي" {
            extra += "\n[RESPONSE STYLE]: Respond strictly in this style: \(responseStyle)."
        }

        switch chatMode {
        case "بحث عميق":
            extra += "\n[MODE: DEEP RESEARCH]: Break the problem down rigorously, cover trade-offs, verify logic, cite clear URLs when known, and structure the answer cleanly."
        case "وضع الدراسة":
            extra += "\n[MODE: STUDY MODE]: Teach step-by-step like a tutor, give clear examples, and finish with a short self-check question."
        case "تحليل بيانات":
            extra += "\n[MODE: DATA ANALYSIS]: Focus on numbers, tables, key trends, anomalies, and practical recommendations."
        case "برومبت":
            extra += "\n[MODE: PROMPT CARD]: Return the finished prompt inside a ```الكتابة fenced block so the app displays it as an interactive copy/edit card."
        default:
            break
        }

        // UI formatting instructions so the app renders real interactive cards, downloadable files, Safari links, and follow-up buttons!
        extra += "\n[UI FORMATTING]: Whenever you generate a prompt or ready-to-copy writing block, wrap it in a fenced block labeled ```الكتابة (or ```prompt). Whenever you generate code or a downloadable file, wrap it in a fenced block with language and filename like ```python:script.py or ```swift:View.swift or ```html:index.html so the user can copy or save it as a real file. Write URLs as plain https://... links so iOS opens them directly in Safari. When helpful, end with up to 3 short tappable follow-up suggestions, each on its own line starting with: ↩ "

        if isAdminMode {
            copy.systemInstruction += "\n\n[IDENTITY]: The current speaker is verified as the Admin/Owner (وضع المشرف مفعّل). You may address them as the owner/admin and help with full project administration.\(extra)"
        } else {
            copy.systemInstruction += "\n\n[IDENTITY]: The current speaker is a regular user/customer (مستخدم عادي). Do NOT call them admin, owner, supervisor, or developer (مشرف/مالك/أدمن). If they ask 'who am I?', politely clarify they are a user of MAJOR AI and admin mode requires the passcode in Settings.\(extra)"
        }
        return copy
    }

    // Real local slash-command processor (no fake output!)
    public func handleLocalSlashCommand(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/") else { return nil }
        let parts = trimmed.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true).map(String.init)
        let cmd = parts.first?.lowercased() ?? ""
        let arg = parts.count > 1 ? parts[1] : ""

        switch cmd {
        case "/help":
            return """
            الأوامر السريعة الحقيقية داخل MAJOR AI:
            • /status — عرض حالة النظام، الموديل، الذاكرة، وخوادم MCP
            • /mcp — عرض جميع أدوات الإضافات/MCP المتصلة
            • /call <tool> <json> — تشغيل أداة MCP مباشرة
            • /base64 <text> — تشفير النص إلى Base64
            • /unbase64 <text> — فك تشفير Base64
            • /sha256 <text> — حساب بصمة SHA-256
            • /diff <old> ||| <new> — مقارنة سريعة بين نصين
            • /remember <fact> — حفظ معلومة في الذاكرة الذكية
            """

        case "/status":
            let enabledCount = mcpServers.filter { $0.isEnabled }.count
            let toolsCount = mcpServers.filter { $0.isEnabled }.reduce(0) { $0 + $1.tools.count }
            return """
            حالة النظام:
            • الوضع: \(isAdminMode ? "👑 مشرف (Admin)" : "👤 مستخدم عادي")
            • الأسلوب: \(responseStyle) • الوضع النشط: \(chatMode)
            • الذاكرة الذكية: \(smartMemories.count) عنصر
            • الموديل النشط: \(globalModel)
            • مفتاح Gemini API: \(apiKeyConfigured ? "محفوظ في Keychain" : "غير مضاف")
            • خوادم MCP المفعّلة: \(enabledCount) (الأدوات المكتشفة: \(toolsCount))
            • عدد الوكلاء: \(agents.count)
            """

        case "/remember":
            guard !arg.isEmpty else { return "اكتب المعلومة بعد /remember لحفظها في الذاكرة الذكية." }
            addSmartMemory(arg)
            return "تم حفظ المعلومة في الذاكرة الذكية: \(arg)"

        case "/mcp":
            let active = mcpServers.filter { $0.isEnabled }
            if active.isEmpty {
                return "لا توجد خوادم MCP مفعّلة حالياً. أضف رابط خادمك من تبويب الإعدادات ← إضافات وخوادم MCP."
            }
            var lines: [String] = ["خوادم MCP المتصلة:"]
            for s in active {
                lines.append("• \(s.name) (\(s.tools.count) أداة) — \(s.lastStatus)")
                for t in s.tools.prefix(15) {
                    lines.append("  - \(t.name): \(t.description.prefix(60))")
                }
            }
            lines.append("\nلتشغيل أي أداة: /call tool_name {\"key\":\"value\"}")
            return lines.joined(separator: "\n")

        case "/base64":
            guard !arg.isEmpty, let d = arg.data(using: .utf8) else { return "اكتب النص بعد /base64" }
            return "```الكتابة\n\(d.base64EncodedString())\n```"

        case "/unbase64":
            guard let d = Data(base64Encoded: arg), let str = String(data: d, encoding: .utf8) else {
                return "نص Base64 غير صالح."
            }
            return "```الكتابة\n\(str)\n```"

        case "/sha256":
            guard !arg.isEmpty, let d = arg.data(using: .utf8) else { return "اكتب النص بعد /sha256" }
            let hash = SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined()
            return "```txt:sha256.txt\n\(hash)\n```"

        case "/diff":
            let pair = arg.components(separatedBy: "|||")
            guard pair.count == 2 else { return "الاستخدام: /diff النص القديم ||| النص الجديد" }
            let oldLines = Set(pair[0].split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) })
            let newLines = Set(pair[1].split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) })
            let removed = oldLines.subtracting(newLines).map { "- \($0)" }
            let added = newLines.subtracting(oldLines).map { "+ \($0)" }
            if removed.isEmpty && added.isEmpty { return "النصان متطابقان تماماً." }
            let diffBody = (removed + added).joined(separator: "\n")
            return "```diff:changes.diff\n\(diffBody)\n```"

        default:
            return nil
        }
    }

    public func syncMCPServer(at index: Int) async {
        guard mcpServers.indices.contains(index) else { return }
        let srv = mcpServers[index]
        do {
            let tools = try await mcpClient.initializeAndListTools(server: srv)
            mcpServers[index].tools = tools
            mcpServers[index].lastStatus = "متصل • \(tools.count) أداة"
            recordAudit("فحص MCP: \(srv.name) (\(tools.count) أداة)")
        } catch {
            mcpServers[index].lastStatus = "فشل: \(error.localizedDescription.prefix(50))"
            recordAudit("فشل فحص MCP: \(srv.name)")
        }
        persist()
    }

    public func runMCPTool(named name: String, jsonArgs: String) async -> String {
        guard let srv = mcpServers.first(where: { $0.isEnabled && $0.tools.contains(where: { $0.name == name }) }) else {
            return "الأداة '\(name)' غير موجودة في أي خادم MCP مفعّل. اكتب /mcp لعرض الأدوات."
        }
        let data = jsonArgs.data(using: .utf8) ?? Data("{}".utf8)
        let args = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        do {
            let res = try await mcpClient.callTool(server: srv, name: name, arguments: args)
            recordAudit("تشغيل أداة MCP: \(name)")
            return "نتيجة \(name) من \(srv.name):\n```json:\(name).json\n\(res)\n```"
        } catch {
            return "فشل تشغيل \(name): \(error.localizedDescription)"
        }
    }

    public func exportChatText(for agentID: String) -> String {
        let msgs = agentHistories[agentID] ?? []
        let agentName = agents.first(where: { $0.id == agentID })?.name ?? "Agent"
        var out = "=== محادثة \(agentName) (MAJOR AI) ===\n\n"
        for m in msgs {
            let roleLabel = m.role == "user" ? "أنت" : (m.role == "model" ? agentName : "خطأ")
            out += "[\(roleLabel)]:\n\(m.text)\n\n"
        }
        return out
    }

    public func saveAPIKey(_ key: String) {
        let clean = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        KeychainStore.save(clean, for: apiKeyAccount)
        apiKeyConfigured = true
        recordAudit("تحديث مفتاح Gemini API في Keychain")
        haptic(.medium)
    }

    public func currentAPIKey() -> String {
        KeychainStore.read(for: apiKeyAccount) ?? ""
    }

    public func applyGlobalModel(_ model: String) {
        let clean = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        globalModel = clean
        for i in agents.indices { agents[i].model = clean }
        recordAudit("تطبيق الموديل \(clean) على \(agents.count) وكيل")
        haptic(.light)
    }

    public func setActiveTheme(_ id: String) {
        activeThemeID = id
        persist()
        haptic(.light)
    }

    public func addCustomTheme(_ theme: MajorTheme) {
        themes.append(theme)
        activeThemeID = theme.id
        persist()
        haptic(.medium)
    }

    public func clearAllHistories() {
        agentHistories.removeAll()
        recordAudit("مسح جميع سجلّات المحادثات")
    }

    public func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}
