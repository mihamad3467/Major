import Foundation

public struct GeminiUsage: Codable {
    public var promptTokenCount: Int?
    public var candidatesTokenCount: Int?
    public var totalTokenCount: Int?
}

public struct GeminiResponse {
    public let text: String
    public let model: String
    public let sources: [GroundingLink]
    public let usage: GeminiUsage?
}

public enum GeminiAPIError: LocalizedError {
    case missingAPIKey
    case invalidURL
    case httpError(Int, String)
    case emptyResponse
    case network(String)

    public var errorDescription: String? {
        switch self {
        case .missingAPIKey:
            return "مفتاح Gemini API غير مضاف. أضفه من الإعدادات (يُحفظ بأمان داخل Keychain)."
        case .invalidURL:
            return "اسم النموذج أو الرابط غير صالح."
        case .httpError(let code, let body):
            if code == 429 {
                return "تجاوز الحد (HTTP 429) على جميع النماذج المتاحة. عطّل «بحث ويب» وجرّب مجدداً أو تحقق من حصة Google AI Studio."
            }
            if code == 404 {
                return "النموذج غير متاح (HTTP 404). افتح الإعدادات ← «تحديث النماذج»."
            }
            return "خطأ Gemini API (HTTP \(code)): \(body.prefix(240))"
        case .emptyResponse:
            return "لم يُعد الخادم نصاً في الاستجابة."
        case .network(let msg):
            return "تعذّر الاتصال: \(msg)"
        }
    }
}

public final class GeminiAPIClient {
    private let session: URLSession
    private let baseURL = "https://generativelanguage.googleapis.com/v1beta"
    private let fallbackModels = ["gemini-3.5-flash-lite", "gemini-2.5-flash-lite", "gemini-2.0-flash"]

    public init(timeout: TimeInterval = 45) {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout + 20
        self.session = URLSession(configuration: cfg)
    }

    public func listModels(apiKey: String) async throws -> [String] {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw GeminiAPIError.missingAPIKey }
        guard let url = URL(string: "\(baseURL)/models?pageSize=100") else {
            throw GeminiAPIError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue(key, forHTTPHeaderField: "x-goog-api-key")

        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(code) else {
            throw GeminiAPIError.httpError(code, String(data: data, encoding: .utf8) ?? "")
        }
        struct ModelsEnvelope: Decodable {
            struct ModelInfo: Decodable {
                let name: String
                let supportedGenerationMethods: [String]?
            }
            let models: [ModelInfo]?
        }
        let decoded = try JSONDecoder().decode(ModelsEnvelope.self, from: data)
        return (decoded.models ?? [])
            .filter { ($0.supportedGenerationMethods ?? []).contains("generateContent") }
            .map { $0.name.replacingOccurrences(of: "models/", with: "") }
            .sorted()
    }

    public func generate(
        apiKey: String,
        agent: AgentConfig,
        history: [AgentMessage],
        userPrompt: String,
        attachments: [AgentAttachment],
        enableSearch: Bool
    ) async throws -> GeminiResponse {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { throw GeminiAPIError.missingAPIKey }

        // Build candidate model list starting with agent's chosen model, then automatic fallbacks
        let primary = agent.model.trimmingCharacters(in: .whitespacesAndNewlines)
        var candidates: [String] = []
        if !primary.isEmpty { candidates.append(primary) }
        for m in fallbackModels where !candidates.contains(m) {
            candidates.append(m)
        }

        // First try without google_search if search fails with 429 on free tier
        let searchAttempts: [Bool] = enableSearch ? [true, false] : [false]
        var lastError: Error = GeminiAPIError.emptyResponse

        for useSearch in searchAttempts {
            for model in candidates {
                do {
                    return try await singleRequest(
                        apiKey: trimmedKey,
                        model: model,
                        agent: agent,
                        history: history,
                        userPrompt: userPrompt,
                        attachments: attachments,
                        useSearch: useSearch
                    )
                } catch GeminiAPIError.httpError(let code, let body) where code == 404 || code == 429 {
                    lastError = GeminiAPIError.httpError(code, body)
                    continue
                } catch {
                    throw error
                }
            }
        }
        throw lastError
    }

    private func singleRequest(
        apiKey: String,
        model: String,
        agent: AgentConfig,
        history: [AgentMessage],
        userPrompt: String,
        attachments: [AgentAttachment],
        useSearch: Bool
    ) async throws -> GeminiResponse {
        guard let url = URL(string: "\(baseURL)/models/\(model):generateContent") else {
            throw GeminiAPIError.invalidURL
        }

        var contents: [[String: Any]] = []
        for msg in history.suffix(8) where msg.role == "user" || msg.role == "model" {
            contents.append([
                "role": msg.role,
                "parts": [["text": msg.text]]
            ])
        }

        var userParts: [[String: Any]] = []
        let promptText = userPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !promptText.isEmpty {
            userParts.append(["text": promptText])
        } else if !attachments.isEmpty {
            userParts.append(["text": "حلّل المرفقات التالية بدقة حسب تخصصك."])
        }

        for att in attachments {
            if let b64 = att.base64Data, !b64.isEmpty {
                userParts.append([
                    "inline_data": [
                        "mime_type": att.mimeType,
                        "data": b64
                    ]
                ])
            }
            if let txt = att.textPreview, !txt.isEmpty {
                userParts.append([
                    "text": "[ملف مرفق: \(att.fileName)]\n\(txt.prefix(24000))"
                ])
            }
        }

        contents.append(["role": "user", "parts": userParts])

        var payload: [String: Any] = [
            "system_instruction": ["parts": [["text": agent.systemInstruction]]],
            "contents": contents,
            "generationConfig": [
                "temperature": agent.temperature,
                "maxOutputTokens": agent.maxTokens
            ]
        ]

        if useSearch {
            payload["tools"] = [["google_search": [String: Any]()]]
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        do {
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...299).contains(code) else {
                throw GeminiAPIError.httpError(code, String(data: data, encoding: .utf8) ?? "")
            }
            struct Envelope: Decodable {
                struct GroundingChunk: Decodable {
                    struct Web: Decodable { let uri: String?; let title: String? }
                    let web: Web?
                }
                struct GroundingMeta: Decodable {
                    let groundingChunks: [GroundingChunk]?
                }
                struct Candidate: Decodable {
                    struct Content: Decodable {
                        struct Part: Decodable { let text: String? }
                        let parts: [Part]?
                    }
                    let content: Content?
                    let groundingMetadata: GroundingMeta?
                }
                let candidates: [Candidate]?
                let usageMetadata: GeminiUsage?
            }
            let env = try JSONDecoder().decode(Envelope.self, from: data)
            let first = env.candidates?.first
            let text = first?.content?.parts?.compactMap { $0.text }.joined(separator: "\n") ?? ""
            guard !text.isEmpty else { throw GeminiAPIError.emptyResponse }

            var links: [GroundingLink] = []
            var seen = Set<String>()
            for chunk in first?.groundingMetadata?.groundingChunks ?? [] {
                if let uri = chunk.web?.uri, !seen.contains(uri) {
                    seen.insert(uri)
                    links.append(GroundingLink(title: chunk.web?.title ?? uri, url: uri))
                }
            }
            return GeminiResponse(text: text, model: model, sources: Array(links.prefix(6)), usage: env.usageMetadata)
        } catch let e as GeminiAPIError {
            throw e
        } catch {
            throw GeminiAPIError.network(error.localizedDescription)
        }
    }
}
