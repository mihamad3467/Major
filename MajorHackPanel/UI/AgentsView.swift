import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

struct AgentsView: View {
    @EnvironmentObject var store: AppStore
    @State private var search = ""
    @State private var selectedCategory = "الكل"

    var categories: [String] {
        ["الكل", "المفضلة"] + AgentRegistry.categories.map { $0.name }
    }

    var filteredAgents: [AgentConfig] {
        var list = store.agents
        if selectedCategory == "المفضلة" {
            list = list.filter { $0.isFavorite }
        } else if selectedCategory != "الكل" {
            list = list.filter { $0.category == selectedCategory }
        }
        let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            list = list.filter {
                $0.name.localizedCaseInsensitiveContains(q) ||
                $0.role.localizedCaseInsensitiveContains(q) ||
                $0.category.localizedCaseInsensitiveContains(q)
            }
        }
        return list
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    CrownBrandMark(size: 18)
                    Text("\(store.agents.count) وكيل جاهز")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(store.activeTheme.text)
                    Spacer()
                    Text(store.globalModel)
                        .font(.caption2.monospaced())
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(store.activeTheme.accent.opacity(0.18))
                        .foregroundColor(store.activeTheme.accent)
                        .clipShape(Capsule())
                }
                .padding(.horizontal)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(categories, id: \.self) { cat in
                            Button(cat) { selectedCategory = cat }
                                .font(.caption.weight(.bold))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .background(selectedCategory == cat ? store.activeTheme.accent : store.activeTheme.surface)
                                .foregroundColor(selectedCategory == cat ? .black : store.activeTheme.text)
                                .clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal)
                }

                List {
                    ForEach(filteredAgents) { agent in
                        NavigationLink {
                            AgentChatView(agentID: agent.id)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: agent.icon)
                                    .font(.system(size: 18))
                                    .foregroundColor(store.activeTheme.accent)
                                    .frame(width: 38, height: 38)
                                    .background(store.activeTheme.accent.opacity(0.14))
                                    .clipShape(RoundedRectangle(cornerRadius: 11))
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(agent.name).font(.headline).foregroundColor(store.activeTheme.text)
                                        if agent.isFavorite {
                                            Image(systemName: "star.fill").font(.caption2).foregroundColor(.yellow)
                                        }
                                    }
                                    Text(agent.role).font(.caption).foregroundColor(.secondary).lineLimit(1)
                                    Text(agent.category).font(.caption2).foregroundColor(store.activeTheme.accent)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                        .listRowBackground(store.activeTheme.surface)
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .background(store.activeTheme.background.ignoresSafeArea())
            .searchable(text: $search, prompt: "ابحث في الـ 108 وكيل...")
            .navigationTitle("AI Agents")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct AgentChatView: View {
    @EnvironmentObject var store: AppStore
    let agentID: String

    @State private var input = ""
    @State private var sending = false
    @State private var showConfig = false
    @State private var showFileImporter = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var pendingAttachments: [AgentAttachment] = []
    @State private var webSearchOn = true

    private var agentIndex: Int? { store.agents.firstIndex(where: { $0.id == agentID }) }
    private var agent: AgentConfig { agentIndex.map { store.agents[$0] } ?? AgentRegistry.allDefaults[0] }
    private var messages: [AgentMessage] { store.agentHistories[agentID] ?? [] }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 10) {
                        if messages.isEmpty {
                            GlassCard {
                                VStack(spacing: 8) {
                                    Image(systemName: agent.icon).font(.largeTitle).foregroundColor(store.activeTheme.accent)
                                    Text(agent.name).font(.title3.weight(.bold)).foregroundColor(store.activeTheme.text)
                                    Text(agent.role).font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)
                                    Text("\(agent.category) • \(agent.model)")
                                        .font(.caption2.monospaced())
                                        .foregroundColor(store.activeTheme.accent)
                                }
                                .frame(maxWidth: .infinity)
                            }
                        }

                        ForEach(messages) { msg in
                            HStack {
                                if msg.role == "user" { Spacer(minLength: 36) }
                                VStack(alignment: .leading, spacing: 6) {
                                    if !msg.attachmentNames.isEmpty {
                                        Text("📎 " + msg.attachmentNames.joined(separator: ", "))
                                            .font(.caption2)
                                            .foregroundColor(store.activeTheme.accent)
                                    }
                                    Text(msg.text)
                                        .font(.callout)
                                        .foregroundColor(msg.role == "error" ? .red : store.activeTheme.text)
                                        .textSelection(.enabled)
                                    if !msg.sources.isEmpty {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("المصادر:").font(.caption2.weight(.bold)).foregroundColor(.secondary)
                                            ForEach(msg.sources) { s in
                                                if let u = URL(string: s.url) {
                                                    Link(s.title, destination: u)
                                                        .font(.caption2)
                                                        .foregroundColor(store.activeTheme.accent)
                                                        .lineLimit(1)
                                                }
                                            }
                                        }
                                    }
                                    if !msg.modelUsed.isEmpty {
                                        Text(msg.modelUsed).font(.caption2.monospaced()).foregroundColor(.secondary)
                                    }
                                }
                                .padding(12)
                                .background(msg.role == "user" ? store.activeTheme.accent.opacity(0.26) : store.activeTheme.surface)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                                if msg.role != "user" { Spacer(minLength: 36) }
                            }
                            .id(msg.id)
                        }
                    }
                    .padding()
                }
                .onChange(of: messages.count) { _ in
                    if let last = messages.last?.id {
                        withAnimation { proxy.scrollTo(last, anchor: .bottom) }
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button { webSearchOn.toggle() } label: {
                        Label(webSearchOn ? "بحث ويب: مفعل" : "بحث ويب: مغلق", systemImage: "globe")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(webSearchOn ? store.activeTheme.accent.opacity(0.22) : store.activeTheme.surface)
                            .foregroundColor(webSearchOn ? store.activeTheme.accent : .secondary)
                            .clipShape(Capsule())
                    }
                    ForEach(agent.skills, id: \.self) { sk in
                        Button("⚡ \(sk)") {
                            input = input.isEmpty ? sk : "\(input) — \(sk)"
                        }
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(store.activeTheme.surface)
                        .foregroundColor(store.activeTheme.text)
                        .clipShape(Capsule())
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 4)
            }

            if !pendingAttachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(pendingAttachments) { att in
                            HStack(spacing: 6) {
                                Image(systemName: att.isImage ? "photo.fill" : "doc.fill")
                                    .foregroundColor(store.activeTheme.accent)
                                Text(att.fileName).font(.caption2).lineLimit(1)
                                Button {
                                    pendingAttachments.removeAll { $0.id == att.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill").foregroundColor(.secondary)
                                }
                            }
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(store.activeTheme.surface)
                            .clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal)
                }
            }

            HStack(spacing: 8) {
                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 20))
                        .foregroundColor(store.activeTheme.accent)
                        .frame(width: 34, height: 34)
                }
                Button { showFileImporter = true } label: {
                    Image(systemName: "paperclip")
                        .font(.system(size: 20))
                        .foregroundColor(store.activeTheme.accent)
                        .frame(width: 34, height: 34)
                }
                TextField("اكتب أمرك لـ \(agent.name)...", text: $input, axis: .vertical)
                    .lineLimit(1...4)
                    .padding(10)
                    .background(store.activeTheme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                Button { Task { await send() } } label: {
                    if sending {
                        ProgressView().tint(store.activeTheme.accent).frame(width: 36, height: 36)
                    } else {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.system(size: 32))
                            .foregroundColor(store.activeTheme.accent)
                    }
                }
                .disabled(sending || (input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pendingAttachments.isEmpty))
            }
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(store.activeTheme.background)
        }
        .background(store.activeTheme.background.ignoresSafeArea())
        .navigationTitle(agent.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    if let idx = agentIndex {
                        store.agents[idx].isFavorite.toggle()
                        store.persist()
                    }
                } label: {
                    Image(systemName: agent.isFavorite ? "star.fill" : "star")
                        .foregroundColor(agent.isFavorite ? .yellow : store.activeTheme.accent)
                }
                Button { showConfig = true } label: {
                    Image(systemName: "slider.horizontal.3")
                }
            }
        }
        .onAppear { webSearchOn = store.globalWebSearch }
        .onChange(of: selectedPhotoItem) { newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let att = AttachmentHelper.fromImageData(data, name: "photo_\(Int(Date().timeIntervalSince1970)).jpg") {
                    pendingAttachments.append(att)
                }
                selectedPhotoItem = nil
            }
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.item]) { res in
            switch res {
            case .success(let url):
                do {
                    pendingAttachments.append(try AttachmentHelper.fromFileURL(url))
                } catch {
                    var hist = messages
                    hist.append(AgentMessage(role: "error", text: "خطأ قراءة الملف: \(error.localizedDescription)"))
                    store.agentHistories[agentID] = hist
                }
            case .failure(let err):
                var hist = messages
                hist.append(AgentMessage(role: "error", text: err.localizedDescription))
                store.agentHistories[agentID] = hist
            }
        }
        .sheet(isPresented: $showConfig) {
            if let idx = agentIndex {
                AgentConfigSheet(agent: $store.agents[idx]) { store.persist() }
            }
        }
    }

    private func send() async {
        let prompt = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let atts = pendingAttachments
        guard !prompt.isEmpty || !atts.isEmpty else { return }

        input = ""
        pendingAttachments = []
        sending = true

        var hist = messages
        hist.append(AgentMessage(role: "user", text: prompt.isEmpty ? "تحليل المرفقات" : prompt, attachmentNames: atts.map { $0.fileName }))
        store.agentHistories[agentID] = hist
        store.persist()

        do {
            let res = try await store.gemini.generate(
                apiKey: store.currentAPIKey(),
                agent: agent,
                history: hist.dropLast(),
                userPrompt: prompt,
                attachments: atts,
                enableSearch: webSearchOn
            )
            hist.append(AgentMessage(role: "model", text: res.text, modelUsed: res.model, sources: res.sources))
        } catch {
            hist.append(AgentMessage(role: "error", text: error.localizedDescription))
        }
        store.agentHistories[agentID] = hist
        store.persist()
        sending = false
    }
}

struct AgentConfigSheet: View {
    @Binding var agent: AgentConfig
    let onSave: () -> Void
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("النموذج (مستقل لهذا الوكيل)") {
                    TextField("gemini-3.5-flash-lite", text: $agent.model)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    Stepper("Temperature: \(agent.temperature, specifier: "%.1f")", value: $agent.temperature, in: 0.0...2.0, step: 0.1)
                    Stepper("Max Tokens: \(agent.maxTokens)", value: $agent.maxTokens, in: 256...8192, step: 256)
                }
                Section("تعليمات التخصص (System Instruction)") {
                    TextEditor(text: $agent.systemInstruction).frame(minHeight: 160)
                }
            }
            .navigationTitle(agent.name)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("حفظ") { onSave(); dismiss() }
                }
            }
        }
    }
}
