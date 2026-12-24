import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @State private var apiKeyInput = ""
    @State private var modelInput = ""
    @State private var adminCodeInput = ""
    @State private var memoryInput = ""
    @State private var status = ""
    @State private var liveModels: [String] = []
    @State private var loadingModels = false

    // MCP / Plugins form
    @State private var mcpName = ""
    @State private var mcpURL = ""
    @State private var mcpToken = ""
    @State private var syncingMCPID: UUID?

    var body: some View {
        NavigationStack {
            List {
                // 1) Admin Mode (MAJOR11)
                Section("وضع المشرف (Admin Mode)") {
                    HStack {
                        Text("الحالة الحالية")
                        Spacer()
                        Text(store.isAdminMode ? "👑 مشرف مفعّل" : "👤 مستخدم عادي")
                            .font(.caption.weight(.bold))
                            .foregroundColor(store.isAdminMode ? .yellow : .secondary)
                    }
                    if store.isAdminMode {
                        Button("قفل وضع المشرف والعودة لمستخدم عادي", role: .destructive) {
                            store.exitAdminMode()
                            status = "تم قفل وضع المشرف."
                        }
                    } else {
                        SecureField("أدخل رمز المشرف", text: $adminCodeInput)
                            .autocapitalization(.allCharacters)
                            .disableAutocorrection(true)
                        Button("تفعيل وضع المشرف") {
                            if store.verifyAdminCode(adminCodeInput) {
                                adminCodeInput = ""
                                status = "تم تفعيل وضع المشرف بنجاح!"
                            } else {
                                status = "رمز المشرف غير صحيح."
                            }
                        }
                        .foregroundColor(store.activeTheme.accent)
                    }
                }

                // 2) Smart Memory & Response Style
                Section("الذاكرة الذكية وأسلوب الرد") {
                    Picker("أسلوب الرد الافتراضي", selection: $store.responseStyle) {
                        ForEach(AppStore.responseStyles, id: \.self) { st in
                            Text(st).tag(st)
                        }
                    }
                    .onChange(of: store.responseStyle) { _ in store.persist() }

                    HStack {
                        TextField("أضف معلومة يتذكرها جميع الوكلاء...", text: $memoryInput)
                        Button("حفظ") {
                            store.addSmartMemory(memoryInput)
                            memoryInput = ""
                            status = "تم الحفظ في الذاكرة الذكية."
                        }
                        .foregroundColor(store.activeTheme.accent)
                    }

                    if !store.smartMemories.isEmpty {
                        ForEach(store.smartMemories, id: \.self) { m in
                            Text("🧠 \(m)")
                                .font(.caption)
                                .foregroundColor(store.activeTheme.text)
                        }
                        .onDelete(perform: store.removeSmartMemory)
                    }
                }

                // 3) Real Plugins / MCP Servers (Cloudflare, GitHub, Custom HTTPS)
                Section("إضافات وخوادم MCP (Plugins)") {
                    TextField("اسم الخادم (مثال: Cloudflare MCP)", text: $mcpName)
                    TextField("https://your-worker.workers.dev/mcp", text: $mcpURL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    SecureField("Bearer Token اختياري (يُحفظ في Keychain)", text: $mcpToken)
                    Button("إضافة وفحص الخادم") {
                        let cleanName = mcpName.trimmingCharacters(in: .whitespacesAndNewlines)
                        let cleanURL = mcpURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !cleanName.isEmpty, cleanURL.hasPrefix("http") else {
                            status = "أدخل اسماً ورابط HTTP/HTTPS صالحاً لخادم MCP."
                            return
                        }
                        let newSrv = MCPServerConfig(name: cleanName, urlString: cleanURL)
                        store.mcpClient.saveToken(mcpToken, for: newSrv.id)
                        store.mcpServers.append(newSrv)
                        let idx = store.mcpServers.count - 1
                        mcpName = ""; mcpURL = ""; mcpToken = ""
                        store.persist()
                        Task {
                            syncingMCPID = newSrv.id
                            await store.syncMCPServer(at: idx)
                            syncingMCPID = nil
                            status = store.mcpServers[idx].lastStatus
                        }
                    }
                    .foregroundColor(store.activeTheme.accent)

                    ForEach(store.mcpServers.indices, id: \.self) { i in
                        let srv = store.mcpServers[i]
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Toggle(isOn: Binding(
                                    get: { store.mcpServers[i].isEnabled },
                                    set: { store.mcpServers[i].isEnabled = $0; store.persist() }
                                )) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(srv.name).font(.headline).foregroundColor(store.activeTheme.text)
                                        Text(srv.urlString).font(.caption2.monospaced()).foregroundColor(.secondary).lineLimit(1)
                                    }
                                }
                                .tint(store.activeTheme.accent)
                            }
                            HStack(spacing: 12) {
                                Text(srv.lastStatus)
                                    .font(.caption2)
                                    .foregroundColor(srv.tools.isEmpty ? .orange : .green)
                                Spacer()
                                Button {
                                    Task {
                                        syncingMCPID = srv.id
                                        await store.syncMCPServer(at: i)
                                        syncingMCPID = nil
                                    }
                                } label: {
                                    if syncingMCPID == srv.id { ProgressView().scaleEffect(0.75) }
                                    else { Text("فحص الأدوات").font(.caption2.weight(.bold)).foregroundColor(store.activeTheme.accent) }
                                }
                                Button("حذف", role: .destructive) {
                                    store.mcpClient.deleteToken(for: srv.id)
                                    store.mcpServers.remove(at: i)
                                    store.persist()
                                }
                                .font(.caption2.weight(.bold))
                            }
                            if !srv.tools.isEmpty {
                                Text("الأدوات: " + srv.tools.prefix(8).map { $0.name }.joined(separator: "، "))
                                    .font(.caption2.monospaced())
                                    .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                // 4) Gemini API Key (Keychain)
                Section("Google Gemini API (مخزّن في Keychain)") {
                    HStack {
                        Text("الحالة")
                        Spacer()
                        Text(store.apiKeyConfigured ? KeychainStore.masked(store.currentAPIKey()) : "غير مضاف")
                            .font(.caption.monospaced())
                            .foregroundColor(store.apiKeyConfigured ? .green : .orange)
                    }
                    SecureField("ألصق مفتاح Gemini API هنا", text: $apiKeyInput)
                    Button("حفظ المفتاح بأمان") {
                        store.saveAPIKey(apiKeyInput)
                        apiKeyInput = ""
                        status = "تم الحفظ في Keychain."
                    }
                    .foregroundColor(store.activeTheme.accent)
                }

                // 5) Global Model Switcher
                Section("الموديل العام لجميع الوكلاء (\(store.agents.count))") {
                    TextField("gemini-3.5-flash-lite", text: $modelInput)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Button("تطبيق الموديل على جميع الوكلاء") {
                        store.applyGlobalModel(modelInput)
                        status = "تم تطبيق \(store.globalModel) على \(store.agents.count) وكيل."
                    }
                    .foregroundColor(store.activeTheme.accent)
                    Button {
                        loadingModels = true
                        Task {
                            do {
                                liveModels = try await store.gemini.listModels(apiKey: store.currentAPIKey())
                                status = "تم جلب \(liveModels.count) موديل."
                            } catch {
                                status = error.localizedDescription
                            }
                            loadingModels = false
                        }
                    } label: {
                        HStack {
                            Text("جلب الموديلات المتاحة")
                            if loadingModels { Spacer(); ProgressView() }
                        }
                    }
                    if !liveModels.isEmpty {
                        ForEach(liveModels.prefix(15), id: \.self) { m in
                            Button {
                                modelInput = m
                                store.applyGlobalModel(m)
                                status = "تم اختيار \(m)"
                            } label: {
                                HStack {
                                    Text(m).font(.caption.monospaced())
                                    Spacer()
                                    if store.globalModel == m {
                                        Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                                    }
                                }
                            }
                        }
                    }
                }

                // 6) Search & Audit Trail
                Section("البحث والسجل المشترك (Audit Trail)") {
                    Toggle("تفعيل بحث Google افتراضياً", isOn: $store.globalWebSearch)
                        .tint(store.activeTheme.accent)
                        .onChange(of: store.globalWebSearch) { _ in store.persist() }
                    Button("مسح جميع سجلّات المحادثات", role: .destructive) {
                        store.clearAllHistories()
                        status = "تم مسح جميع المحادثات."
                    }
                    if !store.auditTrail.isEmpty {
                        DisclosureGroup("عرض آخر \(min(store.auditTrail.count, 15)) عملية") {
                            ForEach(store.auditTrail.prefix(15), id: \.self) { line in
                                Text(line).font(.caption2.monospaced()).foregroundColor(.secondary)
                            }
                        }
                    }
                }

                if !status.isEmpty {
                    Section("الحالة") {
                        Text(status).font(.caption).foregroundColor(store.activeTheme.accent)
                    }
                }

                Section("المطور") {
                    Link("حساب المطور الرسمي على تلغرام (@Maj_ors0)", destination: URL(string: store.devTelegramURL)!)
                        .foregroundColor(store.activeTheme.accent)
                }
            }
            .scrollContentBackground(.hidden)
            .background(store.activeTheme.background.ignoresSafeArea())
            .navigationTitle("الإعدادات")
            .onAppear { modelInput = store.globalModel }
        }
    }
}
