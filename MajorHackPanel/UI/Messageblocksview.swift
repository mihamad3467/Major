import SwiftUI
import UIKit
import AVFoundation

// MARK: - TTS Read-Aloud Helper (No extra Info.plist permission required)
@MainActor
final class SpeechSpeaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    private let synth = AVSpeechSynthesizer()
    @Published var speakingID: UUID?

    override init() {
        super.init()
        synth.delegate = self
    }

    func toggle(id: UUID, text: String) {
        if speakingID == id {
            stop()
            return
        }
        stop()
        let cleaned = text
            .replacingOccurrences(of: "```", with: " ")
            .replacingOccurrences(of: "↩", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }

        let utterance = AVSpeechUtterance(string: cleaned)
        let hasArabic = cleaned.range(of: "\\p{Arabic}", options: .regularExpression) != nil
        utterance.voice = AVSpeechSynthesisVoice(language: hasArabic ? "ar-SA" : "en-US")
        utterance.rate = 0.5
        speakingID = id
        synth.speak(utterance)
    }

    func stop() {
        if synth.isSpeaking {
            synth.stopSpeaking(at: .immediate)
        }
        speakingID = nil
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speakingID = nil }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.speakingID = nil }
    }
}

// MARK: - Native iOS Share / Save-to-Files Sheet
struct FileShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

func makeTempExportFile(fileName: String, content: String) -> URL? {
    let safeName = fileName
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "..", with: "_")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    let finalName = safeName.isEmpty ? "major_output.txt" : safeName
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(finalName)
    do {
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    } catch {
        return nil
    }
}

// MARK: - Rich Message Parser
enum MessageBlock: Identifiable {
    case text(id: UUID = UUID(), content: String)
    case card(id: UUID = UUID(), title: String, fileName: String, content: String, isCode: Bool)

    var id: UUID {
        switch self {
        case .text(let id, _): return id
        case .card(let id, _, _, _, _): return id
        }
    }
}

struct ParsedRichMessage {
    let blocks: [MessageBlock]
    let actions: [String]
    let urls: [URL]
}

private func guessExtension(for tag: String) -> (ext: String, isCode: Bool, label: String) {
    let clean = tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    if clean.isEmpty || clean == "prompt" || clean == "writing" || clean == "الكتابة" || clean == "برومبت" || clean == "text" || clean == "txt" {
        return ("txt", false, clean == "برومبت" || clean == "prompt" ? "البرومبت" : "الكتابة")
    }
    switch clean {
    case "swift": return ("swift", true, "Swift")
    case "python", "py": return ("py", true, "Python")
    case "javascript", "js": return ("js", true, "JavaScript")
    case "typescript", "ts": return ("ts", true, "TypeScript")
    case "html": return ("html", true, "HTML")
    case "css": return ("css", true, "CSS")
    case "json": return ("json", true, "JSON")
    case "bash", "sh", "shell", "zsh": return ("sh", true, "Shell")
    case "sql": return ("sql", true, "SQL")
    case "xml", "plist": return ("xml", true, "XML")
    case "yaml", "yml": return ("yml", true, "YAML")
    case "markdown", "md": return ("md", false, "Markdown")
    case "csv": return ("csv", true, "CSV")
    case "c": return ("c", true, "C")
    case "cpp", "c++": return ("cpp", true, "C++")
    case "objc", "objective-c", "m": return ("m", true, "Objective-C")
    default: return ("txt", true, tag.isEmpty ? "الكود" : tag)
    }
}

func extractURLs(from text: String) -> [URL] {
    guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
        return []
    }
    let ns = text as NSString
    let matches = detector.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
    var seen = Set<String>()
    var results: [URL] = []
    for m in matches {
        if let url = m.url, let scheme = url.scheme?.lowercased(), (scheme == "http" || scheme == "https") {
            let key = url.absoluteString
            if !seen.contains(key) {
                seen.insert(key)
                results.append(url)
            }
        }
    }
    return results
}

func attributedWithLinks(_ text: String, accent: Color, baseColor: Color) -> AttributedString {
    var attr = AttributedString(text)
    attr.foregroundColor = baseColor
    guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
        return attr
    }
    let ns = text as NSString
    let matches = detector.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
    for m in matches {
        if let url = m.url,
           let scheme = url.scheme?.lowercased(),
           (scheme == "http" || scheme == "https"),
           let swiftRange = Range(m.range, in: text),
           let attrRange = Range(swiftRange, in: attr) {
            attr[attrRange].link = url
            attr[attrRange].foregroundColor = accent
            attr[attrRange].underlineStyle = .single
        }
    }
    return attr
}

func parseRichMessage(_ raw: String) -> ParsedRichMessage {
    let lines = raw.components(separatedBy: "\n")
    var blocks: [MessageBlock] = []
    var actions: [String] = []
    var textBuffer: [String] = []
    var inFence = false
    var fenceHeader = ""
    var fenceBuffer: [String] = []
    var cardIndex = 1

    func flushText() {
        let joined = textBuffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if !joined.isEmpty {
            blocks.append(.text(content: joined))
        }
        textBuffer.removeAll()
    }

    for line in lines {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("```") {
            if !inFence {
                flushText()
                inFence = true
                fenceHeader = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                fenceBuffer.removeAll()
            } else {
                inFence = false
                let content = fenceBuffer.joined(separator: "\n").trimmingCharacters(in: .newlines)
                let parts = fenceHeader.split(separator: ":", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
                let langTag = parts.first ?? ""
                let info = guessExtension(for: langTag)
                let fileName: String
                if parts.count > 1 && !parts[1].isEmpty {
                    fileName = parts[1]
                } else {
                    fileName = "major_\(cardIndex).\(info.ext)"
                }
                let displayTitle = (parts.count > 1 && !parts[1].isEmpty) ? parts[1] : info.label
                blocks.append(.card(title: displayTitle, fileName: fileName, content: content, isCode: info.isCode))
                cardIndex += 1
                fenceHeader = ""
                fenceBuffer.removeAll()
            }
            continue
        }

        if inFence {
            fenceBuffer.append(line)
        } else if trimmed.hasPrefix("↩") {
            let act = trimmed.dropFirst(1).trimmingCharacters(in: .whitespaces)
            if !act.isEmpty {
                actions.append(act)
            }
        } else {
            textBuffer.append(line)
        }
    }

    if inFence && !fenceBuffer.isEmpty {
        let content = fenceBuffer.joined(separator: "\n")
        let info = guessExtension(for: fenceHeader)
        blocks.append(.card(title: info.label, fileName: "major_\(cardIndex).\(info.ext)", content: content, isCode: info.isCode))
    } else {
        flushText()
    }

    // If there is a Writing/Prompt card and no explicit follow-up buttons, provide helpful quick actions
    if actions.isEmpty && blocks.contains(where: {
        if case .card(_, _, _, _, let isCode) = $0 { return !isCode }
        return false
    }) {
        actions = [
            "حوّل النص إلى برومبت مفصل",
            "حسّن الصياغة والأسلوب",
            "اكتب النسخة بالإنجليزية"
        ]
    }

    let urls = extractURLs(from: raw)
    return ParsedRichMessage(blocks: blocks, actions: actions, urls: urls)
}

// MARK: - Rich Message View
struct RichMessageView: View {
    let text: String
    let theme: MajorTheme
    let isAssistant: Bool
    let onQuickAction: (String) -> Void
    let onHaptic: () -> Void

    @State private var editingCard: EditableCard?
    @State private var shareURL: URL?

    struct EditableCard: Identifiable {
        let id = UUID()
        var title: String
        var fileName: String
        var content: String
    }

    var body: some View {
        let parsed = parseRichMessage(text)

        VStack(alignment: .leading, spacing: 10) {
            ForEach(parsed.blocks) { block in
                switch block {
                case .text(_, let content):
                    Text(attributedWithLinks(content, accent: theme.accent, baseColor: theme.text))
                        .font(.callout)
                        .textSelection(.enabled)
                        .tint(theme.accent)
                        .fixedSize(horizontal: false, vertical: true)

                case .card(_, let title, let fileName, let content, let isCode):
                    WritingOrCodeCardView(
                        title: title,
                        fileName: fileName,
                        content: content,
                        isCode: isCode,
                        theme: theme,
                        onEdit: {
                            editingCard = EditableCard(title: title, fileName: fileName, content: content)
                        },
                        onShareFile: {
                            if let url = makeTempExportFile(fileName: fileName, content: content) {
                                shareURL = url
                            }
                        },
                        onHaptic: onHaptic
                    )
                }
            }

            // Instant 1-tap Safari link chips
            if !parsed.urls.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(parsed.urls, id: \.absoluteString) { url in
                            Link(destination: url) {
                                HStack(spacing: 5) {
                                    Image(systemName: "safari.fill")
                                        .font(.caption2)
                                    Text(url.host ?? "فتح الرابط")
                                        .font(.caption2.weight(.semibold))
                                        .lineLimit(1)
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 9, weight: .bold))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(theme.accent.opacity(0.16))
                                .foregroundColor(theme.accent)
                                .overlay(Capsule().stroke(theme.accent.opacity(0.45), lineWidth: 0.8))
                                .clipShape(Capsule())
                            }
                        }
                    }
                }
            }

            // Interactive underlined follow-up action buttons (like the reference screenshot)
            if isAssistant && !parsed.actions.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(parsed.actions, id: \.self) { action in
                        Button {
                            onHaptic()
                            onQuickAction(action)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.turn.down.left")
                                    .font(.caption2.weight(.bold))
                                    .foregroundColor(.secondary)
                                Text(action)
                                    .font(.caption.weight(.medium))
                                    .foregroundColor(theme.text.opacity(0.92))
                                    .underline()
                                    .multilineTextAlignment(.leading)
                            }
                            .padding(.vertical, 2)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 2)
            }
        }
        .sheet(item: $editingCard) { card in
            PromptEditorSheet(
                title: card.title,
                fileName: card.fileName,
                initialContent: card.content,
                theme: theme,
                onSendBack: { edited in
                    onQuickAction(edited)
                }
            )
        }
        .sheet(isPresented: Binding(
            get: { shareURL != nil },
            set: { if !$0 { shareURL = nil } }
        )) {
            if let u = shareURL {
                FileShareSheet(items: [u])
            }
        }
    }
}

// MARK: - Writing / Prompt / Code Card (Matches Reference Screenshot)
struct WritingOrCodeCardView: View {
    let title: String
    let fileName: String
    let content: String
    let isCode: Bool
    let theme: MajorTheme
    let onEdit: () -> Void
    let onShareFile: () -> Void
    let onHaptic: () -> Void

    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Card Header
            HStack(spacing: 12) {
                Button {
                    UIPasteboard.general.string = content
                    copied = true
                    onHaptic()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        copied = false
                    }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.subheadline)
                        .foregroundColor(copied ? .green : theme.text.opacity(0.88))
                }
                .accessibilityLabel("نسخ")

                Button(action: onEdit) {
                    Image(systemName: "pencil")
                        .font(.subheadline)
                        .foregroundColor(theme.text.opacity(0.88))
                }
                .accessibilityLabel("فتح وتعديل كامل النص")

                Button(action: onShareFile) {
                    Image(systemName: "square.and.arrow.down")
                        .font(.subheadline)
                        .foregroundColor(theme.accent)
                }
                .accessibilityLabel("حفظ أو مشاركة كملف")

                Spacer()

                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color.white.opacity(0.04))

            Divider().background(Color.white.opacity(0.08))

            ScrollView(.horizontal, showsIndicators: isCode) {
                Text(content)
                    .font(isCode ? .system(.caption, design: .monospaced) : .callout)
                    .foregroundColor(theme.text)
                    .textSelection(.enabled)
                    .padding(14)
                    .frame(maxWidth: isCode ? nil : .infinity, alignment: .leading)
            }
        }
        .background(Color(red: 0.08, green: 0.08, blue: 0.11))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

// MARK: - Full-Screen Prompt / Code Editor Sheet (Opened via Pencil Icon)
struct PromptEditorSheet: View {
    let title: String
    let fileName: String
    @State private var draft: String
    let theme: MajorTheme
    let onSendBack: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var copied = false
    @State private var shareURL: URL?

    init(title: String, fileName: String, initialContent: String, theme: MajorTheme, onSendBack: @escaping (String) -> Void) {
        self.title = title
        self.fileName = fileName
        self._draft = State(initialValue: initialContent)
        self.theme = theme
        self.onSendBack = onSendBack
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                TextEditor(text: $draft)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .background(Color(red: 0.08, green: 0.08, blue: 0.11))
                    .foregroundColor(theme.text)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.accent.opacity(0.35), lineWidth: 1))

                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = draft
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                    } label: {
                        Label(copied ? "تم النسخ" : "نسخ الكل", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(copied ? Color.green.opacity(0.25) : theme.surface)
                            .foregroundColor(copied ? .green : theme.text)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }

                    Button {
                        if let u = makeTempExportFile(fileName: fileName, content: draft) {
                            shareURL = u
                        }
                    } label: {
                        Label("حفظ كملف", systemImage: "square.and.arrow.down")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(theme.accent.opacity(0.2))
                            .foregroundColor(theme.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }

                Button {
                    onSendBack("حدّث أو نفّذ هذا النص:\n\(draft)")
                    dismiss()
                } label: {
                    Label("إرسال للمحادثة", systemImage: "paperplane.fill")
                        .font(.subheadline.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(theme.accent)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding()
            .background(theme.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("إغلاق") { dismiss() }
                }
            }
            .sheet(isPresented: Binding(
                get: { shareURL != nil },
                set: { if !$0 { shareURL = nil } }
            )) {
                if let u = shareURL {
                    FileShareSheet(items: [u])
                }
            }
        }
    }
}
