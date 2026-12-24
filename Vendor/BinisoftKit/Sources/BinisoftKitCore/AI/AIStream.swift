import Foundation

// The streamed answer: server-sent events, one JSON object per `data:` line, assembled into the
// final assistant message while the UI gets text and thinking as they arrive.

/// One event of a streamed answer.
public enum AIStreamEvent: Sendable, Hashable {
    /// `message_start`: the message object (id, model, usage so far).
    case messageStart(AIJSON)
    /// `content_block_start`: a block begins at `index` (its initial JSON).
    case blockStart(index: Int, block: AIJSON)
    /// `content_block_delta`: a piece of the block (`text_delta`, `thinking_delta`, …).
    case blockDelta(index: Int, delta: AIJSON)
    /// `content_block_stop`
    case blockStop(index: Int)
    /// `message_delta`: stop reason and the final usage.
    case messageDelta(delta: AIJSON, usage: AIJSON?)
    /// `message_stop`: the message is complete.
    case messageStop
    case ping
}

/// Turns the lines of an event stream into events.
///
/// Each `data:` line is a complete JSON object and is read on its own (blank lines, which some
/// line readers drop, don't matter). `event:`, `id:`, `retry:` and comment lines are skipped, a
/// trailing `\r` is tolerated, unknown event types are ignored and an `error` event is thrown as
/// an `AIError`.
public struct AISSEParser: Sendable {
    public init() {}

    public mutating func feed(_ line: String) throws -> AIStreamEvent? {
        var text = Substring(line)
        while let last = text.last, last == "\r" || last == "\n" || last == "\r\n" { text = text.dropLast() }
        guard text.hasPrefix("data:") else { return nil }
        var payload = text.dropFirst(5)
        if payload.first == " " { payload = payload.dropFirst() }
        guard !payload.isEmpty else { return nil }
        let json: AIJSON
        do {
            json = try AIJSON.parse(String(payload))
        } catch {
            throw AIError.badResponse(detail: "unreadable stream data (\(error))")
        }
        switch json["type"]?.stringValue {
        case "message_start":
            return .messageStart(json["message"] ?? .emptyObject)
        case "content_block_start":
            guard let index = json["index"]?.intValue else { throw AIError.badResponse(detail: "block without index") }
            return .blockStart(index: index, block: json["content_block"] ?? .emptyObject)
        case "content_block_delta":
            guard let index = json["index"]?.intValue else { throw AIError.badResponse(detail: "delta without index") }
            return .blockDelta(index: index, delta: json["delta"] ?? .emptyObject)
        case "content_block_stop":
            guard let index = json["index"]?.intValue else { throw AIError.badResponse(detail: "stop without index") }
            return .blockStop(index: index)
        case "message_delta":
            return .messageDelta(delta: json["delta"] ?? .emptyObject, usage: json["usage"])
        case "message_stop":
            return .messageStop
        case "ping":
            return .ping
        case "error":
            let error = json["error"] ?? .emptyObject
            throw AIError.from(AIAPIErrorBody(status: 200, type: error["type"]?.stringValue,
                                              message: error["message"]?.stringValue,
                                              code: error["details"]?["error_code"]?.stringValue))
        default:
            return nil
        }
    }
}

/// Why the model stopped.
public enum AIStopReason: Sendable, Hashable {
    case endTurn
    /// Wants tool results, then continues.
    case toolUse
    /// A long server-side turn paused; send the message back unchanged to continue.
    case pauseTurn
    /// Hit `max_tokens`: the answer is cut off.
    case maxTokens
    case stopSequence
    /// Declined (safety classifiers or the model itself).
    case refusal
    /// Structured output never matched its schema; discard and resend.
    case schemaEnforcementFailed
    /// The context window is full.
    case contextWindowExceeded
    case other(String)

    public init(_ raw: String) {
        switch raw {
        case "end_turn": self = .endTurn
        case "tool_use": self = .toolUse
        case "pause_turn": self = .pauseTurn
        case "max_tokens": self = .maxTokens
        case "stop_sequence": self = .stopSequence
        case "refusal": self = .refusal
        case "schema_enforcement_failed": self = .schemaEnforcementFailed
        case "model_context_window_exceeded": self = .contextWindowExceeded
        default: self = .other(raw)
        }
    }

    public var rawValue: String {
        switch self {
        case .endTurn: "end_turn"
        case .toolUse: "tool_use"
        case .pauseTurn: "pause_turn"
        case .maxTokens: "max_tokens"
        case .stopSequence: "stop_sequence"
        case .refusal: "refusal"
        case .schemaEnforcementFailed: "schema_enforcement_failed"
        case .contextWindowExceeded: "model_context_window_exceeded"
        case .other(let raw): raw
        }
    }
}

/// Tokens of one answer (or a sum of answers).
public struct AITokenCount: Codable, Sendable, Hashable {
    /// Input tokens that were not read from or written to the cache.
    public var input: Int
    public var output: Int
    /// Input tokens written to the cache.
    public var cacheWrite: Int
    /// Input tokens read from the cache (billed at a fraction).
    public var cacheRead: Int

    public init(input: Int = 0, output: Int = 0, cacheWrite: Int = 0, cacheRead: Int = 0) {
        self.input = input
        self.output = output
        self.cacheWrite = cacheWrite
        self.cacheRead = cacheRead
    }

    /// All input, cached or not.
    public var totalInput: Int { input + cacheWrite + cacheRead }
    public var total: Int { totalInput + output }

    public static func + (lhs: AITokenCount, rhs: AITokenCount) -> AITokenCount {
        AITokenCount(input: lhs.input + rhs.input, output: lhs.output + rhs.output,
                     cacheWrite: lhs.cacheWrite + rhs.cacheWrite, cacheRead: lhs.cacheRead + rhs.cacheRead)
    }

    public static func += (lhs: inout AITokenCount, rhs: AITokenCount) { lhs = lhs + rhs }

    /// Takes every usage field present in `json` (message_start and message_delta both carry some).
    mutating func merge(_ json: AIJSON?) {
        guard let json else { return }
        if let value = json["input_tokens"]?.intValue { input = value }
        if let value = json["output_tokens"]?.intValue { output = value }
        if let value = json["cache_creation_input_tokens"]?.intValue { cacheWrite = value }
        if let value = json["cache_read_input_tokens"]?.intValue { cacheRead = value }
    }
}

/// What the UI hears while an answer streams in.
public enum AIStreamUpdate: Sendable, Hashable {
    /// The answer started; `model` is the model that is answering.
    case started(model: String?)
    case textDelta(String)
    /// A piece of the readable thinking summary.
    case thinkingDelta(String)
    /// The model began a tool call.
    case toolUseStarted(id: String, name: String)
    /// A block finished (`type` "text", "thinking", "tool_use" …).
    case blockFinished(type: String)
    /// The requested model declined and another one continues (server-side fallback).
    case fallback(from: String?, to: String?)
}

/// The complete assistant message.
public struct AIAssembledMessage: Sendable, Hashable {
    public var id: String?
    /// The model that produced it (after a fallback: the fallback model).
    public var model: String?
    /// Every block exactly as received; tool inputs parsed from the streamed JSON.
    public var content: [AIJSON]
    public var stopReason: AIStopReason
    /// Only set for refusals (category, explanation).
    public var stopDetails: AIJSON?
    public var usage: AITokenCount
    /// The tool calls to run: those after the last fallback marker, in order.
    public var toolCalls: [AIToolCall]

    /// What goes into the history (see `AIBlock.echoContent`).
    public var historyContent: [AIJSON] { AIBlock.echoContent(content) }

    public init(id: String? = nil, model: String? = nil, content: [AIJSON], stopReason: AIStopReason,
                stopDetails: AIJSON? = nil, usage: AITokenCount = AITokenCount(), toolCalls: [AIToolCall] = []) {
        self.id = id
        self.model = model
        self.content = content
        self.stopReason = stopReason
        self.stopDetails = stopDetails
        self.usage = usage
        self.toolCalls = toolCalls
    }
}

/// Builds the assistant message from stream events.
public struct AIMessageAssembler: Sendable {
    private struct Block: Sendable {
        var start: AIJSON
        var type: String
        var text = ""
        var signature: String?
        var partialJSON = ""
        var citations: [AIJSON] = []
    }

    public private(set) var id: String?
    public private(set) var model: String?
    public private(set) var stopReason: AIStopReason?
    public private(set) var stopDetails: AIJSON?
    public private(set) var usage = AITokenCount()
    /// `message_stop` arrived.
    public private(set) var isComplete = false
    private var blocks: [Int: Block] = [:]

    public init() {}

    /// Applies one event; returns what the UI should hear.
    public mutating func apply(_ event: AIStreamEvent) -> [AIStreamUpdate] {
        switch event {
        case .messageStart(let message):
            id = message["id"]?.stringValue
            model = message["model"]?.stringValue
            usage.merge(message["usage"])
            return [.started(model: model)]
        case .blockStart(let index, let block):
            let type = block.blockType ?? "unknown"
            blocks[index] = Block(start: block, type: type)
            switch type {
            case "tool_use":
                return [.toolUseStarted(id: block["id"]?.stringValue ?? "", name: block["name"]?.stringValue ?? "")]
            case "fallback":
                // A mid-answer switch: `message_start` named the declining model, the rest comes
                // from the fallback model.
                let to = block["to"]?["model"]?.stringValue
                if let to { model = to }
                return [.fallback(from: block["from"]?["model"]?.stringValue, to: to)]
            case "text":
                let initial = block["text"]?.stringValue ?? ""
                return initial.isEmpty ? [] : [.textDelta(initial)]
            default:
                return []
            }
        case .blockDelta(let index, let delta):
            guard var block = blocks[index] else { return [] }
            var updates: [AIStreamUpdate] = []
            switch delta.blockType {
            case "text_delta":
                let piece = delta["text"]?.stringValue ?? ""
                block.text += piece
                if !piece.isEmpty { updates.append(.textDelta(piece)) }
            case "thinking_delta":
                let piece = delta["thinking"]?.stringValue ?? ""
                block.text += piece
                if !piece.isEmpty { updates.append(.thinkingDelta(piece)) }
            case "signature_delta":
                block.signature = (block.signature ?? "") + (delta["signature"]?.stringValue ?? "")
            case "input_json_delta":
                block.partialJSON += delta["partial_json"]?.stringValue ?? ""
            case "citations_delta":
                if let citation = delta["citation"] { block.citations.append(citation) }
            default:
                break
            }
            blocks[index] = block
            return updates
        case .blockStop(let index):
            return [.blockFinished(type: blocks[index]?.type ?? "unknown")]
        case .messageDelta(let delta, let deltaUsage):
            if let reason = delta["stop_reason"]?.stringValue { stopReason = AIStopReason(reason) }
            if let details = delta["stop_details"], !details.isNull { stopDetails = details }
            usage.merge(deltaUsage)
            return []
        case .messageStop:
            isComplete = true
            return []
        case .ping:
            return []
        }
    }

    /// The finished message. Throws `.connectionLost` when the stream ended before `message_stop`.
    public func finish() throws -> AIAssembledMessage {
        guard isComplete else { throw AIError.connectionLost }
        var content: [AIJSON] = []
        var calls: [AIToolCall] = []
        for index in blocks.keys.sorted() {
            guard let block = blocks[index] else { continue }
            let (json, call) = Self.finalize(block)
            // Calls the declining model made before a fallback marker never run.
            if block.type == "fallback" { calls.removeAll() }
            content.append(json)
            if let call { calls.append(call) }
        }
        return AIAssembledMessage(id: id, model: model, content: content, stopReason: stopReason ?? .other("none"),
                                  stopDetails: stopDetails, usage: usage, toolCalls: calls)
    }

    private static func finalize(_ block: Block) -> (AIJSON, AIToolCall?) {
        var json = block.start
        switch block.type {
        case "text":
            json = json.setting("text", to: .string((json["text"]?.stringValue ?? "") + block.text))
            if !block.citations.isEmpty {
                json = json.setting("citations", to: .array((json["citations"]?.arrayValue ?? []) + block.citations))
            }
            return (json, nil)
        case "thinking":
            json = json.setting("thinking", to: .string((json["thinking"]?.stringValue ?? "") + block.text))
            if let signature = block.signature {
                json = json.setting("signature", to: .string(signature))
            }
            return (json, nil)
        case "tool_use", "server_tool_use":
            var unparsed: String?
            if !block.partialJSON.isEmpty {
                if let input = try? AIJSON.parse(block.partialJSON), input.isObject {
                    json = json.setting("input", to: input)
                } else {
                    unparsed = block.partialJSON
                    json = json.setting("input", to: .emptyObject)
                }
            } else if json["input"] == nil {
                json = json.setting("input", to: .emptyObject)
            }
            guard block.type == "tool_use", var call = AIToolCall(block: json) else { return (json, nil) }
            call.unparsedInput = unparsed
            return (json, call)
        default:
            return (json, nil)
        }
    }
}
