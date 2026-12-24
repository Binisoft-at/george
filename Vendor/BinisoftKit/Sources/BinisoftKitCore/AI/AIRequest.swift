import Foundation

// The Messages API request, built by hand (there is no Swift SDK): the JSON body and the headers.
// No model is ever named in code – the owner picks one from the Models API list at runtime.

/// Fixed facts about the Anthropic API that every request uses.
public enum AIAPI {
    public static let messagesURL = URL(string: "https://api.anthropic.com/v1/messages")!
    public static let modelsURL = URL(string: "https://api.anthropic.com/v1/models")!
    /// The `anthropic-version` header.
    public static let version = "2026-10-21"
    /// Beta that lets the API answer a declined request with another model in the same call.
    public static let fallbackBeta = "server-side-fallback-2026-07-01"
    /// Output budget of one chat answer (streaming, so long answers don't time out).
    public static let chatMaxTokens = 32_000
}

/// How hard the model thinks before it answers (`output_config.effort`).
public enum AIEffort: String, CaseIterable, Codable, Sendable, Identifiable {
    case low, medium, high, xhigh, max

    public var id: String { rawValue }

    /// The default for chats: careful answers at a sensible cost.
    public static let standard: AIEffort = .high

    /// What Settings → AI offers.
    public static let settingsChoices: [AIEffort] = [.medium, .high, .xhigh]

    public var title: String {
        switch self {
        case .low: "Light"
        case .medium: "Quick"
        case .high: "Standard"
        case .xhigh: "Thorough"
        case .max: "Maximum"
        }
    }

    public var detail: String {
        switch self {
        case .low: "Fastest and cheapest, for simple questions."
        case .medium: "Faster answers for everyday questions."
        case .high: "Careful answers. The right choice for most questions."
        case .xhigh: "Thinks longer for analyses and plans. Slower and uses more tokens."
        case .max: "As much thinking as the model allows. Slowest and most expensive."
        }
    }

    /// Lowest first.
    var rank: Int { AIEffort.allCases.firstIndex(of: self) ?? 0 }
}

/// Whether the API returns a readable summary of the model's thinking.
public enum AIThinkingDisplay: String, Codable, Sendable {
    /// A short summary the app can show while the model works ("Thinking…").
    case summarized
    /// Thinking happens but its text comes back empty.
    case omitted
}

/// A tool as the API sees it.
public struct AIToolSpec: Sendable, Hashable {
    public var name: String
    /// Says *when* to call the tool, not only what it does.
    public var description: String
    /// JSON Schema of the input (an object schema).
    public var inputSchema: AIJSON

    public init(name: String, description: String, inputSchema: AIJSON) {
        self.name = name
        self.description = description
        self.inputSchema = inputSchema
    }

    /// `eagerInputStreaming`: stream the input as it is generated (streaming requests). The kit then
    /// parses and validates the input itself before any tool runs.
    public func json(eagerInputStreaming: Bool) -> AIJSON {
        var members: [AIJSON.Member] = [
            .init("name", .string(name)),
            .init("description", .string(description)),
            .init("input_schema", inputSchema),
        ]
        if eagerInputStreaming { members.append(.init("eager_input_streaming", true)) }
        return .object(members)
    }
}

/// One Messages API request.
///
/// Never sent: `temperature`, `top_p`, `top_k`, `budget_tokens`, `tool_choice` other than the
/// default (auto), or a prefilled assistant answer – current models reject them. (The only
/// assistant message at the end is a `pause_turn` answer sent back unchanged to resume it.)
public struct AIRequest: Sendable, Equatable {
    public var model: String
    public var maxTokens: Int
    /// System prompt blocks. Keep them byte-stable: no dates or times (they go into the user turn).
    public var system: [String]
    public var messages: [AIMessage]
    public var tools: [AIToolSpec]
    /// nil leaves `thinking` out (models without adaptive thinking).
    public var thinkingDisplay: AIThinkingDisplay?
    /// nil leaves `output_config.effort` out (models without effort control).
    public var effort: AIEffort?
    public var stream: Bool
    /// Cache breakpoint on the last system block (tools + system are the stable prefix).
    public var cacheSystemPrompt: Bool
    /// Top-level automatic caching for the growing conversation.
    public var automaticCaching: Bool
    /// `"fallbacks": "default"`: a declined request is answered by another model in the same call.
    public var fallbacks: Bool
    /// More `anthropic-beta` values.
    public var betas: [String]

    public init(model: String, maxTokens: Int = AIAPI.chatMaxTokens, system: [String] = [], messages: [AIMessage],
                tools: [AIToolSpec] = [], thinkingDisplay: AIThinkingDisplay? = .summarized,
                effort: AIEffort? = .standard, stream: Bool = true, cacheSystemPrompt: Bool = true,
                automaticCaching: Bool = true, fallbacks: Bool = false, betas: [String] = []) {
        self.model = model
        self.maxTokens = maxTokens
        self.system = system
        self.messages = messages
        self.tools = tools
        self.thinkingDisplay = thinkingDisplay
        self.effort = effort
        self.stream = stream
        self.cacheSystemPrompt = cacheSystemPrompt
        self.automaticCaching = automaticCaching
        self.fallbacks = fallbacks
        self.betas = betas
    }

    private static let ephemeral: AIJSON = .object([.init("type", "ephemeral")])

    /// The JSON body. Members in a fixed order, so equal requests are equal bytes.
    public var body: AIJSON {
        var members: [AIJSON.Member] = [
            .init("model", .string(model)),
            .init("max_tokens", .number(Double(maxTokens))),
        ]
        let systemBlocks = system.filter { !$0.isEmpty }
        if !systemBlocks.isEmpty {
            let blocks: [AIJSON] = systemBlocks.enumerated().map { offset, text in
                var block: [AIJSON.Member] = [.init("type", "text"), .init("text", .string(text))]
                if cacheSystemPrompt, offset == systemBlocks.count - 1 {
                    block.append(.init("cache_control", Self.ephemeral))
                }
                return .object(block)
            }
            members.append(.init("system", .array(blocks)))
        }
        members.append(.init("messages", .array(messages.map(\.json))))
        if !tools.isEmpty {
            members.append(.init("tools", .array(tools.map { $0.json(eagerInputStreaming: stream) })))
        }
        if let thinkingDisplay {
            members.append(.init("thinking", .object([.init("type", "adaptive"), .init("display", .string(thinkingDisplay.rawValue))])))
        }
        if let effort {
            members.append(.init("output_config", .object([.init("effort", .string(effort.rawValue))])))
        }
        if stream { members.append(.init("stream", true)) }
        if automaticCaching { members.append(.init("cache_control", Self.ephemeral)) }
        if fallbacks { members.append(.init("fallbacks", "default")) }
        return .object(members)
    }

    public var bodyData: Data { body.jsonData }

    /// Every `anthropic-beta` value this request needs.
    public var betaHeader: String? {
        var values = betas
        if fallbacks, !values.contains(AIAPI.fallbackBeta) { values.append(AIAPI.fallbackBeta) }
        return values.isEmpty ? nil : values.joined(separator: ",")
    }

    /// The HTTP request. It carries the key: never log its headers.
    public func httpRequest(apiKey: String) -> AIHTTPRequest {
        var headers = AIHTTPRequest.apiHeaders(apiKey: apiKey)
        headers["content-type"] = "application/json"
        if stream { headers["accept"] = "text/event-stream" }
        if let betaHeader { headers["anthropic-beta"] = betaHeader }
        return AIHTTPRequest(method: "POST", url: AIAPI.messagesURL, headers: headers, body: bodyData)
    }
}

// MARK: - Transport

/// A plain HTTP request. `headers` carry the API key: never log them.
public struct AIHTTPRequest: Sendable, Equatable {
    public var method: String
    public var url: URL
    /// Lower-case header names.
    public var headers: [String: String]
    public var body: Data?

    public init(method: String, url: URL, headers: [String: String], body: Data? = nil) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
    }

    /// `x-api-key` and `anthropic-version`, the headers every API call needs.
    public static func apiHeaders(apiKey: String) -> [String: String] {
        ["x-api-key": apiKey, "anthropic-version": AIAPI.version]
    }
}

/// A complete HTTP response.
public struct AIHTTPResponse: Sendable, Equatable {
    public var status: Int
    /// Lower-case header names.
    public var headers: [String: String]
    public var body: Data

    public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status
        self.headers = headers
        self.body = body
    }
}

/// A streaming HTTP response: the status and headers, then the body line by line.
public struct AIStreamingResponse: Sendable {
    public var status: Int
    /// Lower-case header names.
    public var headers: [String: String]
    /// The body's lines without line endings (empty lines may be left out).
    public var lines: AsyncThrowingStream<String, Error>

    public init(status: Int, headers: [String: String] = [:], lines: AsyncThrowingStream<String, Error>) {
        self.status = status
        self.headers = headers
        self.lines = lines
    }
}

/// Sends requests. BinisoftKit's `AIHTTPTransport` uses URLSession; tests use a fake.
///
/// Network failures should be thrown as `AIError` (`.offline`, `.connectionLost`, `.timedOut`) and
/// cancellation as `CancellationError`.
public protocol AITransport: Sendable {
    /// A plain request (the model list).
    func send(_ request: AIHTTPRequest) async throws -> AIHTTPResponse
    /// A streaming request (chat). Any status: the caller reads error bodies from `lines`.
    func stream(_ request: AIHTTPRequest) async throws -> AIStreamingResponse
}
