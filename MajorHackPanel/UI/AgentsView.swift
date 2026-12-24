import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import UIKit

struct AgentsView: View {
    @EnvironmentObject var store: AppStore
    @State private var search = ""
    @State private var selectedCategory = "الكل"

    private var categories: [String] {
        var seen = Set<String>()
        var list = ["الكل"]
        for a in store.agents {
            if !seen.contains(a.category) {
                seen.insert(a.category)
                list.append(a.category)
            }
        }
        return list
    }

    private var filteredAgents: [AgentConfig] {
        store.agents.filter { a in
            let catOK = (selectedCategory == "الكل" || a.category == selectedCategory)
            let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
            let searchOK = q.isEmpty || a.name.localizedCaseInsensitiveContains(q) || a.role.localizedCaseInsensitiveContains(q) || a.skills.contains(where: { $0.localizedCaseInsensitiveContains(q) })
            return catOK && searchOK
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                // Header status strip
                HStack(spacing: 8) {
                    Text("\(store.agents.count) وكيل")
                        .font(.caption.weight(.bold))
                        .foregroundColor(store.activeTheme.accent)
                    if store.isAdminMode {
                        Text("👑 مشرف")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color.yellow.opacity(0.2))
                            .foregroundColor(.yellow)
                            .clipShape(Capsule())
                    }
                    let mcpCount = store.mcpServers.filter { $0.isEnabled && !$0.tools.isEmpty }.count
                    if mcpCount > 0 {
                        Text("🔌 \(mcpCount) MCP")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color.green.opacity(0.2))
                            .foregroundColor(.green)
                            .clipShape(Capsule())
                    }
                    Spacer()
                    Text(store.globalModel)
                        .font(.caption2.monospaced())
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .padding(.horizontal)

                // Category filter chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(categories, id: \.self) { cat in
                            Button {
                                selectedCategory = cat
                                store.haptic(.light)
                            } label: {
                                Text(cat)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(selectedCategory == cat ? store.activeTheme.accent : store.activeTheme.surface)
                                    .foregroundColor(selectedCategory == cat ? .white : store.activeTheme.text)
                                    .clipShape(Capsule())
                            }
                        }
                    }
                    .padding(.horizontal)
                }

                List(filteredAgents) { agent in
                    NavigationLink(destination: AgentChatView(agentID: agent.id)) {
                        HStack(spacing: 12) {
                            Image(systemName: agent.icon)
                                .font(.title3)
                                .foregroundColor(store.activeTheme.accent)
                                .frame(width: 40, height: 40)
                                .background(store.activeTheme.accent.opacity(0.14))
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(agent.name).font(.headline).foregroundColor(store.activeTheme.text)
                                    let count = store.agentHistories[agent.id]?.count ?? 0
                                    if count > 0 {
                                        Text("\(count)")
                                            .font(.caption2.weight(.bold))
                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                            .background(store.activeTheme.accent.opacity(0.2))
                                            .foregroundColor(store.activeTheme.accent)
                                            .clipShape(Capsule())
                                    }
                                }
                                Text(agent.role).font(.caption).foregroundColor(.secondary).lineLimit(1)
                                Text(agent.category).font(.caption2).foregroundColor(store.activeTheme.accent)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .listRowBackground(store.activeTheme.surface)
                }
                .scrollContentBackground(.hidden)
                .searchable(text: $search, prompt: "ابحث في الوكلاء أو المهارات...")
            }
            .background(store.activeTheme.background.ignoresSafeArea())
            .navigationTitle("الوكلاء (MAJOR AI)")
        }
    }
}

struct ThinkingBubble: View {
    @EnvironmentObject var store: AppStore
    let onStop: () -> Void
    @State private var dotCount = 1
    private let timer = Timer.publish(every: 0.45, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack {
            HStack(spacing: 10) {
                ProgressView()
                    .tint(store.activeTheme.accent)
                    .scaleEffect(0.85)
                Text("جارِ التفكير" + String(repeating: ".", count: dotCount))
                    .font(.callout.weight(.medium))
                    .foregroundColor(store.activeTheme.text)
                Spacer(minLength: 4)
                Button(action: onStop) {
                    Image(systemName: "stop.circle.fill")
                        .font(.title3)
                        .foregroundColor(.red)
                }
                .accessibilityLabel("إيقاف الطلب")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(store.activeTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .onReceive(timer) { _ in
                dotCount = (dotCount % 3) + 1
            }
            Spacer(minLength: 60)
        }
    }
}

struct AgentChatView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var speaker = SpeechSpeaker()
    let agentID: String

    @State private var input = ""
    @State private var sending = false
    @State private var activeTask: Task<Void, Never>?
    @State private var webSearchOn = false
    @State private var showConfig = false
    @State private var showExport = false
    @State private var showFileImporter = false
    @State private var selectedPhotos: [PhotosPickerItem] = []
    @State private var pendingAttachments: [ChatAttachment] = []
    @State private var copiedID: UUID?
    @State private var rememberedID: UUID?

    private var agent: AgentConfig {
        store.agents.first(where: { $0.id == agentID }) ?? AgentRegistry.allDefaults[0]
    }
    private var messages: [AgentMessage] {
        store.agentHistories[agentID] ?? []
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if messages.isEmpty {
                            VStack(spacing: 10) {
                                Image(systemName: agent.icon)
                                    .font(.largeTitle)
                                    .foregroundColor(store.activeTheme.accent)
                                Text(agent.name).font(.title3.weight(.bold)).foregroundColor(store.activeTheme.text)
                                Text(agent.role).font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)
                                Text(store.isAdminMode ? "👑 وضع المشرف مفعّل" : "👤 وضع المستخدم العادي")
                                    .font(.caption2.weight(.bold))
                                    .foregroundColor(store.isAdminMode ? .yellow : .secondary)
                                Text("اكتب /help للأوامر • يدعم روابط سفاري وبطاقات البرومبت والملفات")
                                    .font(.caption2)
                                    .foregroundColor(store.activeTheme.accent)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24)
                        }

                        ForEach(messages) { msg in
                            HStack {
                                if msg.role == "user" { Spacer(minLength: 36) }
                                VStack(alignment: .leading, spacing: 8) {
                                    if !msg.attachmentNames.isEmpty {
                                        Text("📎 " + msg.attachmentNames.joined(separator: ", "))
                                            .font(.caption2)
                                            .foregroundColor(store.activeTheme.accent)
                                    }

                                    if msg.role == "error" {
                                        Text(msg.text)
                                            .font(.callout)
                                            .foregroundColor(.red)
                                            .textSelection(.enabled)
                                    } else {
                                        RichMessageView(
                                            text: msg.text,
                                            theme: store.activeTheme,
                                            isAssistant: msg.role == "model",
                                            onQuickAction: { followUp in
                                                input = followUp
                                                triggerSend()
                                            },
                                            onHaptic: {
                                                store.haptic(.light)
                                            }
                                        )
                                    }

                                    if !msg.sources.isEmpty {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("المصادر:").font(.caption2.weight(.bold)).foregroundColor(.secondary)
                                            ForEach(msg.sources) { s in
                                                if let u = URL(string: s.url) {
                                                    Link(destination: u) {
                                                        HStack(spacing: 4) {
                                                            Image(systemName: "safari")
                                                            Text(s.title).lineLimit(1)
                                                        }
                                                        .font(.caption2)
                                                        .foregroundColor(store.activeTheme.accent)
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    HStack(spacing: 12) {
                                        if !msg.modelUsed.isEmpty {
                                            Text(msg.modelUsed).font(.caption2.monospaced()).foregroundColor(.secondary)
                                        }
                                        if msg.role == "model" {
                                            Button {
                                                UIPasteboard.general.string = msg.text
                                                copiedID = msg.id
                                                store.haptic(.light)
                                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                                    if copiedID == msg.id { copiedID = nil }
                                                }
                                            } label: {
                                                Label(copiedID == msg.id ? "نُسخ" : "نسخ", systemImage: copiedID == msg.id ? "checkmark" : "doc.on.doc")
                                                    .font(.caption2)
                                                    .foregroundColor(copiedID == msg.id ? .green : store.activeTheme.accent)
                                            }

                                            Button {
                                                speaker.toggle(id: msg.id, text: msg.text)
                                                store.haptic(.light)
                                            } label: {
                                                Label(speaker.speakingID == msg.id ? "إيقاف" : "استماع", systemImage: speaker.speakingID == msg.id ? "stop.circle.fill" : "speaker.wave.2.fill")
                                                    .font(.caption2)
                                                    .foregroundColor(speaker.speakingID == msg.id ? .red : .secondary)
                                            }

                                            Button {
                                                store.addSmartMemory(String(msg.text.prefix(160)))
                                                rememberedID = msg.id
                                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                                    if rememberedID == msg.id { rememberedID = nil }
                                                }
                                            } label: {
                                                Label(rememberedID == msg.id ? "حُفظت" : "ذاكرة", systemImage: rememberedID == msg.id ? "checkmark.circle.fill" : "brain.head.profile")
                                                    .font(.caption2)
                                                    .foregroundColor(rememberedID == msg.id ? .green : .secondary)
                                            }
                                        }
                                    }
                                }
                                .padding(12)
                                .background(msg.role == "user" ? store.activeTheme.accent.opacity(0.24) : store.activeTheme.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                                if msg.role != "user" { Spacer(minLength: 20) }
                            }
                            .id(msg.id)
                        }

                        if sending {
                            ThinkingBubble(onStop: cancelActiveTask)
                                .id("thinking_bubble")
                        }
                    }
                    .padding()
                }
                .onChange(of: messages.count) { _ in
                    if let last = messages.last?.id {
                        withAnimation { proxy.scrollTo(last, anchor: .bottom) }
                    }
                }
                .onChange(of: sending) { isSending in
                    if isSending {
                        withAnimation { proxy.scrollTo("thinking_bubble", anchor: .bottom) }
                    }
                }
            }

            // Mode switcher + quick commands + skills bar
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button {
                        webSearchOn.toggle()
                        store.haptic(.light)
                    } label: {
                        Label(webSearchOn ? "بحث ويب: مفعّل" : "بحث ويب", systemImage: "globe")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(webSearchOn ? store.activeTheme.accent : store.activeTheme.surface)
                            .foregroundColor(webSearchOn ? .white : store.activeTheme.text)
                            .clipShape(Capsule())
                    }

                    ForEach(AppStore.chatModes, id: \.self) { mode in
                        Button {
                            store.chatMode = mode
                            store.persist()
                            store.haptic(.light)
                        } label: {
                            Text(modeIcon(mode) + " " + mode)
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(store.chatMode == mode ? store.activeTheme.accent.opacity(0.85) : store.activeTheme.surface)
                                .foregroundColor(store.chatMode == mode ? .white : store.activeTheme.text)
                                .clipShape(Capsule())
                        }
                    }

                    Button("/mcp") { input = "/mcp"; triggerSend() }
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(store.activeTheme.surface)
                        .foregroundColor(.green)
                        .clipShape(Capsule())

                    Button("/status") { input = "/status"; triggerSend() }
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(store.activeTheme.surface)
                        .foregroundColor(store.activeTheme.accent)
                        .clipShape(Capsule())

                    ForEach(agent.skills, id: \.self) { sk in
                        Button("⚡ \(sk)") {
                            input = input.isEmpty ? sk : "\(input) — \(sk)"
                            store.haptic(.light)
                        }
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(store.activeTheme.surface)
                        .foregroundColor(store.activeTheme.text)
                        .clipShape(Capsule())
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 5)
            }

            if !pendingAttachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(pendingAttachments) { att in
                            HStack(spacing: 6) {
                                Image(systemName: att.isImage ? "photo.fill" : "doc.fill")
                                    .foregroundColor(store.activeTheme.accent)
                                Text(att.fileName).font(.caption2).lineLimit(1)
                                Button { pendingAttachments.removeAll { $0.id == att.id } } label: {
                                    Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                                }
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(store.activeTheme.surface)
                            .clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal)
                }
            }

            // Composer
            HStack(spacing: 8) {
                PhotosPicker(selection: $selectedPhotos, maxSelectionCount: 4, matching: .images) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.title3)
                        .foregroundColor(store.activeTheme.accent)
                }
                Button { showFileImporter = true } label: {
                    Image(systemName: "paperclip")
                        .font(.title3)
                        .foregroundColor(store.activeTheme.accent)
                }
                TextField("اكتب أمرك لـ \(agent.name)...", text: $input, axis: .vertical)
                    .lineLimit(1...4)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(store.activeTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .foregroundColor(store.activeTheme.text)
                if sending {
                    Button(action: cancelActiveTask) {
                        Image(systemName: "stop.circle.fill")
                            .font(.title2)
                            .foregroundColor(.red)
                    }
                } else {
                    Button(action: triggerSend) {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                            .foregroundColor(store.activeTheme.accent)
                    }
                }
            }
            .padding()
            .background(store.activeTheme.background)
        }
        .background(store.activeTheme.background.ignoresSafeArea())
        .navigationTitle(agent.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button { showExport = true } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                Button {
                    speaker.stop()
                    store.agentHistories[agentID] = []
                    store.persist()
                    store.haptic(.light)
                } label: {
                    Image(systemName: "trash")
                }
                Button { showConfig = true } label: {
                    Image(systemName: "slider.horizontal.3")
                }
            }
        }
        .onAppear { webSearchOn = store.globalWebSearch }
        .onDisappear { speaker.stop() }
        .onChange(of: selectedPhotos) { items in
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        pendingAttachments.append(AttachmentHelper.fromImageData(data, index: pendingAttachments.count + 1))
                    }
                }
                selectedPhotos.removeAll()
            }
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.data, .content, .pdf, .plainText, .zip], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result {
                for u in urls {
                    pendingAttachments.append(AttachmentHelper.fromFileURL(u))
                }
            }
        }
        .sheet(isPresented: $showConfig) {
            AgentConfigSheet(agentID: agentID)
        }
        .sheet(isPresented: $showExport) {
            NavigationStack {
                ScrollView {
                    Text(store.exportChatText(for: agentID))
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .padding()
                }
                .navigationTitle("تصدير المحادثة")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("نسخ الكل") {
                            UIPasteboard.general.string = store.exportChatText(for: agentID)
                            store.haptic(.light)
                        }
                    }
                    ToolbarItem(placement: .cancellationAction) {
                        Button("إغلاق") { showExport = false }
                    }
                }
            }
        }
    }

    private func modeIcon(_ mode: String) -> String {
        switch mode {
        case "بحث عميق": return "🔬"
        case "وضع الدراسة": return "📚"
        case "تحليل بيانات": return "📊"
        case "برومبت": return "✍️"
        default: return "💬"
        }
    }

    private func triggerSend() {
        activeTask?.cancel()
        activeTask = Task { await send() }
    }

    private func cancelActiveTask() {
        activeTask?.cancel()
        activeTask = nil
        sending = false
        store.haptic(.light)
    }

    private func send() async {
        let prompt = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let atts = pendingAttachments
        guard !prompt.isEmpty || !atts.isEmpty else { return }

        input = ""
        pendingAttachments = []
        store.haptic(.light)

        var hist = messages
        hist.append(AgentMessage(role: "user", text: prompt.isEmpty ? "تحليل المرفقات" : prompt, attachmentNames: atts.map { $0.fileName }))
        store.agentHistories[agentID] = hist
        store.persist()

        if let localOut = store.handleLocalSlashCommand(prompt) {
            hist.append(AgentMessage(role: "model", text: localOut, modelUsed: "local-tool"))
            store.agentHistories[agentID] = hist
            store.recordAudit("أمر محلي: \(prompt.prefix(40))")
            return
        }

        sending = true

        if prompt.lowercased().hasPrefix("/call ") {
            let rest = String(prompt.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            let pieces = rest.split(separator: " ", maxSplits: 1).map(String.init)
            let toolName = pieces.first ?? ""
            let jsonArgs = pieces.count > 1 ? pieces[1] : "{}"
            let out = await store.runMCPTool(named: toolName, jsonArgs: jsonArgs)
            if !Task.isCancelled {
                hist.append(AgentMessage(role: "model", text: out, modelUsed: "MCP"))
                store.agentHistories[agentID] = hist
                store.persist()
            }
            sending = false
            return
        }

        let start = Date()
        do {
            let roleAwareAgent = store.agentWithIdentity(agent)
            let res = try await store.gemini.generate(
                apiKey: store.currentAPIKey(),
                agent: roleAwareAgent,
                history: hist.dropLast(),
                userPrompt: prompt,
                attachments: atts,
                enableSearch: webSearchOn
            )
            if !Task.isCancelled {
                let elapsed = String(format: "%.1fs", Date().timeIntervalSince(start))
                hist.append(AgentMessage(role: "model", text: res.text, modelUsed: "\(res.model) • \(elapsed)", sources: res.sources))
                store.recordAudit("رد \(agent.name) عبر \(res.model)")
                store.haptic(.medium)
            }
        } catch {
            if !Task.isCancelled {
                hist.append(AgentMessage(role: "error", text: error.localizedDescription))
            }
        }
        store.agentHistories[agentID] = hist
        store.persist()
        sending = false
    }
}

struct AgentConfigSheet: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let agentID: String

    @State private var model = ""
    @State private var instruction = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("الموديل الخاص بهذا الوكيل") {
                    TextField("gemini-3.5-flash-lite", text: $model)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                }
                Section("تعليمات النظام (System Instruction)") {
                    TextEditor(text: $instruction).frame(minHeight: 160)
                }
            }
            .navigationTitle("إعداد الوكيل")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("حفظ") {
                        if let i = store.agents.firstIndex(where: { $0.id == agentID }) {
                            store.agents[i].model = model.trimmingCharacters(in: .whitespacesAndNewlines)
                            store.agents[i].systemInstruction = instruction
                            store.persist()
                        }
                        dismiss()
                    }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("إلغاء") { dismiss() }
                }
            }
            .onAppear {
                if let a = store.agents.first(where: { $0.id == agentID }) {
                    model = a.model
                    instruction = a.systemInstruction
                }
            }
        }
    }
}
