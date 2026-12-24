import Foundation

public struct MCPToolInfo: Identifiable, Codable, Equatable {
    public var id: String { name }
    public let name: String
    public let description: String
}

public struct MCPServerConfig: Identifiable, Codable, Equatable {
    public var id: UUID = UUID()
    public var name: String
    public var urlString: String
    public var isEnabled: Bool = true
    public var tools: [MCPToolInfo] = []
    public var lastStatus: String = "غير مفحوص"
    public var lastChecked: Date?
}

public enum MCPClientError: LocalizedError {
    case invalidURL
    case httpError(Int, String)
    case serverError(String)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .invalidURL: return "رابط خادم MCP غير صالح (استخدم HTTPS)."
        case .httpError(let code, let body): return "خطأ اتصال MCP (HTTP \(code)): \(body.prefix(220))"
        case .serverError(let msg): return "خطأ من خادم MCP: \(msg)"
        case .invalidResponse: return "استجابة MCP غير متوافقة مع JSON-RPC 2.0."
        }
    }
}

public final class MCPClient {
    private let session: URLSession

    public init(timeout: TimeInterval = 25) {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout + 10
        self.session = URLSession(configuration: cfg)
    }

    private func tokenKey(for serverID: UUID) -> String {
        "mcp_token_\(serverID.uuidString)"
    }

    public func saveToken(_ token: String, for serverID: UUID) {
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { KeychainStore.delete(for: tokenKey(for: serverID)) }
        else { KeychainStore.save(t, for: tokenKey(for: serverID)) }
    }

    public func readToken(for serverID: UUID) -> String {
        KeychainStore.read(for: tokenKey(for: serverID)) ?? ""
    }

    public func deleteToken(for serverID: UUID) {
        KeychainStore.delete(for: tokenKey(for: serverID))
    }

    private func sendRPC(server: MCPServerConfig, method: String, params: [String: Any]) async throws -> [String: Any] {
        guard let url = URL(string: server.urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https" || url.scheme == "http" else {
            throw MCPClientError.invalidURL
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        let token = readToken(for: server.id)
        if !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let body: [String: Any] = [
            "jsonrpc": "2.0",
            "id": Int(Date().timeIntervalSince1970 * 1000) % 1_000_000,
            "method": method,
            "params": params
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let raw = String(data: data, encoding: .utf8) ?? ""
        guard (200...299).contains(code) else {
            throw MCPClientError.httpError(code, raw)
        }

        // Support both plain JSON and SSE ("data: {...}") Streamable HTTP responses
        var jsonString = raw
        if raw.contains("data:") {
            let lines = raw.components(separatedBy: .newlines)
            if let dataLine = lines.last(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("data:") }) {
                jsonString = dataLine.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "data:", with: "").trimmingCharacters(in: .whitespaces)
            }
        }
        guard let jsonData = jsonString.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            throw MCPClientError.invalidResponse
        }
        if let err = dict["error"] as? [String: Any], let msg = err["message"] as? String {
            throw MCPClientError.serverError(msg)
        }
        return dict
    }

    /// Runs MCP initialize (best-effort) followed by tools/list
    public func discoverTools(server: MCPServerConfig) async throws -> [MCPToolInfo] {
        _ = try? await sendRPC(server: server, method: "initialize", params: [
            "protocolVersion": "2024-11-05",
            "capabilities": [String: Any](),
            "clientInfo": ["name": "MAJOR-AI-iOS", "version": "2.1.0"]
        ])
        let res = try await sendRPC(server: server, method: "tools/list", params: [:])
        guard let result = res["result"] as? [String: Any],
              let list = result["tools"] as? [[String: Any]] else {
            return []
        }
        return list.compactMap { item in
            guard let name = item["name"] as? String else { return nil }
            let desc = (item["description"] as? String) ?? ""
            return MCPToolInfo(name: name, description: desc)
        }
    }

    /// Executes a real MCP tool call (tools/call)
    public func callTool(server: MCPServerConfig, name: String, arguments: [String: Any]) async throws -> String {
        let res = try await sendRPC(server: server, method: "tools/call", params: [
            "name": name,
            "arguments": arguments
        ])
        guard let result = res["result"] as? [String: Any] else {
            throw MCPClientError.invalidResponse
        }
        if let content = result["content"] as? [[String: Any]] {
            let texts = content.compactMap { $0["text"] as? String }
            if !texts.isEmpty { return texts.joined(separator: "\n") }
        }
        if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted]),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return "تم التنفيذ."
    }
}