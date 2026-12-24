import Foundation

/// One message of a conversation: a role and its content blocks, kept raw.
///
/// Assistant messages hold exactly what the API sent (thinking blocks with signatures, tool calls,
/// fallback markers …) and are never changed afterwards: the API checks that earlier turns come
/// back unchanged. Saved transcripts (`Codable`) keep each block's exact JSON.
public struct AIMessage: Sendable, Hashable {
    public enum Role: String, Codable, Sendable {
        case user, assistant
    }

    public let role: Role
    public let content: [AIJSON]

    public init(role: Role, content: [AIJSON]) {
        self.role = role
        self.content = content
    }

    /// A user message with one text block.
    public static func user(_ text: String) -> AIMessage {
        AIMessage(role: .user, content: [AIBlock.text(text)])
    }

    public static func user(_ blocks: [AIJSON]) -> AIMessage {
        AIMessage(role: .user, content: blocks)
    }

    /// `{"role": …, "content": […]}` as the API expects it.
    public var json: AIJSON {
        .object([.init("role", .string(role.rawValue)), .init("content", .array(content))])
    }

    /// All text blocks joined (what a chat bubble shows).
    public var text: String {
        content.compactMap { $0.blockType == "text" ? $0["text"]?.stringValue : nil }.joined()
    }

    /// The readable thinking summaries (empty when thinking text is omitted).
    public var thinkingSummary: String {
        content.compactMap { $0.blockType == "thinking" ? $0["thinking"]?.stringValue : nil }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")
    }

    /// The tool calls in this (assistant) message.
    public var toolCalls: [AIToolCall] {
        content.compactMap(AIToolCall.init(block:))
    }

    /// A user message that only answers tool calls (hidden in a chat transcript).
    public var isToolResultsOnly: Bool {
        role == .user && !content.isEmpty && content.allSatisfy { $0.blockType == "tool_result" }
    }

    /// The models that declined and took over in this message (server-side fallback markers).
    public var fallbackSwitches: [(from: String?, to: String?)] {
        content.filter { $0.blockType == "fallback" }.map {
            ($0["from"]?["model"]?.stringValue, $0["to"]?["model"]?.stringValue)
        }
    }
}

extension AIMessage: Codable {
    private enum CodingKeys: String, CodingKey {
        case role
        case contentJSON
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        role = try container.decode(Role.self, forKey: .role)
        let text = try container.decode(String.self, forKey: .contentJSON)
        guard let blocks = try AIJSON.parse(text).arrayValue else {
            throw DecodingError.dataCorruptedError(forKey: .contentJSON, in: container, debugDescription: "content is not an array")
        }
        content = blocks
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(role, forKey: .role)
        try container.encode(AIJSON.array(content).jsonString, forKey: .contentJSON)
    }
}

/// Builders for the content blocks an app sends.
public enum AIBlock {
    /// `{"type": "text", "text": …}`
    public static func text(_ text: String) -> AIJSON {
        .object([.init("type", "text"), .init("text", .string(text))])
    }

    /// An image the person chose to send (base64, e.g. `image/jpeg`).
    public static func image(base64 data: String, mediaType: String) -> AIJSON {
        .object([
            .init("type", "image"),
            .init("source", .object([
                .init("type", "base64"),
                .init("media_type", .string(mediaType)),
                .init("data", .string(data)),
            ])),
        ])
    }

    /// The answer to one tool call.
    public static func toolResult(id: String, _ result: AIToolResult) -> AIJSON {
        var members: [AIJSON.Member] = [.init("type", "tool_result"), .init("tool_use_id", .string(id))]
        switch result.content {
        case .text(let text):
            members.append(.init("content", .string(text)))
        case .blocks(let blocks):
            members.append(.init("content", .array(blocks)))
        }
        if result.isError { members.append(.init("is_error", true)) }
        return .object(members)
    }

    /// The content to send back for an assistant message, following the API's rules:
    ///
    /// - After a server-side fallback (a `fallback` block), the declined model's thinking, tool
    ///   calls and other model-internal blocks before the last `fallback` block are left out; text,
    ///   paired server-tool blocks and the `fallback` blocks themselves stay where they were.
    /// - Empty text blocks are left out (the API rejects them in a request).
    ///
    /// Everything else goes back exactly as received.
    public static func echoContent(_ content: [AIJSON]) -> [AIJSON] {
        let boundary = content.lastIndex(where: { $0.blockType == "fallback" })
        let serverToolIDs = Set(content.compactMap { $0.blockType == "server_tool_use" ? $0["id"]?.stringValue : nil })
        let answeredIDs = Set(content.compactMap { block -> String? in
            guard block.blockType != "tool_result" else { return nil }
            return block["tool_use_id"]?.stringValue
        })
        var result: [AIJSON] = []
        for (index, block) in content.enumerated() {
            let type = block.blockType ?? ""
            if type == "text", (block["text"]?.stringValue ?? "").isEmpty,
               (block["citations"]?.arrayValue ?? []).isEmpty {
                continue
            }
            guard let boundary, index < boundary else {
                result.append(block)
                continue
            }
            switch type {
            case "text", "fallback":
                result.append(block)
            case "server_tool_use":
                if let id = block["id"]?.stringValue, answeredIDs.contains(id) { result.append(block) }
            default:
                // A server tool's result pairs with its server_tool_use; anything else before the
                // boundary (thinking, redacted thinking, tool calls, unknown kinds) is left out.
                if let id = block["tool_use_id"]?.stringValue, serverToolIDs.contains(id) { result.append(block) }
            }
        }
        return result
    }
}
