import Foundation

// The model list comes from the Models API at runtime (`GET /v1/models`, newest first) – the apps
// never name a model. Listing models costs no tokens, so it also checks a key.

/// One model the key can use.
public struct AIModelInfo: Sendable, Hashable, Codable, Identifiable {
    public var id: String
    /// "Claude …" – what Settings shows.
    public var displayName: String
    public var createdAt: Date?
    /// Context window.
    public var maxInputTokens: Int?
    /// Largest `max_tokens`.
    public var maxOutputTokens: Int?
    /// nil: the API didn't say.
    public var supportsAdaptiveThinking: Bool?
    /// nil: the API didn't say.
    public var supportsEffort: Bool?
    /// Effort levels the API listed as supported.
    public var supportedEfforts: [AIEffort]?

    public init(id: String, displayName: String, createdAt: Date? = nil, maxInputTokens: Int? = nil,
                maxOutputTokens: Int? = nil, supportsAdaptiveThinking: Bool? = nil, supportsEffort: Bool? = nil,
                supportedEfforts: [AIEffort]? = nil) {
        self.id = id
        self.displayName = displayName
        self.createdAt = createdAt
        self.maxInputTokens = maxInputTokens
        self.maxOutputTokens = maxOutputTokens
        self.supportsAdaptiveThinking = supportsAdaptiveThinking
        self.supportsEffort = supportsEffort
        self.supportedEfforts = supportedEfforts
    }

    /// Reads one entry of `data[]` leniently: unknown fields are ignored, missing ones stay nil.
    public init?(json: AIJSON) {
        guard let id = json["id"]?.stringValue, !id.isEmpty else { return nil }
        self.id = id
        displayName = json["display_name"]?.stringValue ?? id
        createdAt = json["created_at"]?.stringValue.flatMap(AIModelInfo.date(from:))
        maxInputTokens = json["max_input_tokens"]?.intValue
        maxOutputTokens = json["max_tokens"]?.intValue
        let capabilities = json["capabilities"]
        supportsAdaptiveThinking = capabilities?["thinking"]?["types"]?["adaptive"]?["supported"]?.boolValue
        let effort = capabilities?["effort"]
        supportsEffort = effort?["supported"]?.boolValue
        let levels = AIEffort.allCases.filter { effort?[$0.rawValue]?["supported"]?.boolValue == true }
        let listed = AIEffort.allCases.contains { effort?[$0.rawValue]?["supported"]?.boolValue != nil }
        supportedEfforts = listed ? levels : nil
    }

    /// Whether the model takes `effort`; nil when the API didn't say.
    public func supports(_ effort: AIEffort) -> Bool? {
        if supportsEffort == false { return false }
        guard let supportedEfforts else { return nil }
        return supportedEfforts.contains(effort)
    }

    static func date(from text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }
}

/// One page of `GET /v1/models`.
public struct AIModelPage: Sendable, Hashable {
    public var models: [AIModelInfo]
    public var hasMore: Bool
    /// Pass as `after_id` for the next page.
    public var lastID: String?

    public init(models: [AIModelInfo], hasMore: Bool, lastID: String?) {
        self.models = models
        self.hasMore = hasMore
        self.lastID = lastID
    }
}

public enum AIModelsAPI {
    /// `GET /v1/models?limit=…[&after_id=…]`. Carries the key: never log its headers.
    public static func request(apiKey: String, afterID: String? = nil, limit: Int = 100) -> AIHTTPRequest {
        var components = URLComponents(url: AIAPI.modelsURL, resolvingAgainstBaseURL: false)
        var items = [URLQueryItem(name: "limit", value: String(limit))]
        if let afterID { items.append(URLQueryItem(name: "after_id", value: afterID)) }
        components?.queryItems = items
        return AIHTTPRequest(method: "GET", url: components?.url ?? AIAPI.modelsURL,
                             headers: AIHTTPRequest.apiHeaders(apiKey: apiKey))
    }

    public static func page(from data: Data) throws -> AIModelPage {
        guard let json = try? AIJSON.parse(data), let entries = json["data"]?.arrayValue else {
            throw AIError.badResponse(detail: "model list unreadable")
        }
        return AIModelPage(models: entries.compactMap(AIModelInfo.init(json:)),
                           hasMore: json["has_more"]?.boolValue ?? false,
                           lastID: json["last_id"]?.stringValue)
    }

    /// Every model the key can use, newest first. Throws `AIError` (401 → `.invalidKey`).
    public static func fetchAll(transport: any AITransport, apiKey: String, maxPages: Int = 10) async throws -> [AIModelInfo] {
        var models: [AIModelInfo] = []
        var afterID: String?
        for _ in 0..<max(1, maxPages) {
            let response = try await transport.send(Self.request(apiKey: apiKey, afterID: afterID))
            guard (200..<300).contains(response.status) else {
                throw AIError.from(AIAPIErrorBody(status: response.status, body: response.body),
                                   retryAfter: AIError.retryAfter(from: response.headers))
            }
            let current = try Self.page(from: response.body)
            let known = Set(models.map(\.id))
            models.append(contentsOf: current.models.filter { !known.contains($0.id) })
            guard current.hasMore, let next = current.lastID, next != afterID else { break }
            afterID = next
        }
        return newestFirst(models)
    }

    /// Sorted by release date, newest first; models without a date keep the API's order at the end.
    public static func newestFirst(_ models: [AIModelInfo]) -> [AIModelInfo] {
        models.enumerated().sorted { lhs, rhs in
            switch (lhs.element.createdAt, rhs.element.createdAt) {
            case let (left?, right?) where left != right: return left > right
            case (.some, nil): return true
            case (nil, .some): return false
            default: return lhs.offset < rhs.offset
            }
        }.map(\.element)
    }
}
