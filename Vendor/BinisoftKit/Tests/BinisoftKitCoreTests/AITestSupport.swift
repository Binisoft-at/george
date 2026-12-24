import Foundation
@testable import BinisoftKitCore

/// A scripted transport: each streaming request takes the next reply. Records every request.
final class FakeTransport: AITransport, @unchecked Sendable {
    enum Reply {
        /// A 200 event stream.
        case stream([String])
        /// An event stream that stops after these lines and then waits until cancelled.
        case hang([String])
        /// A non-200 status with a JSON body.
        case status(Int, body: String, headers: [String: String] = [:])
        /// A thrown error (network).
        case failure(AIError)
    }

    private let lock = NSLock()
    private var replies: [Reply]
    private var plainReplies: [AIHTTPResponse]
    private var recorded: [AIHTTPRequest] = []

    init(_ replies: [Reply] = [], plain: [AIHTTPResponse] = []) {
        self.replies = replies
        plainReplies = plain
    }

    var requests: [AIHTTPRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    /// The parsed JSON bodies of the recorded requests.
    var bodies: [AIJSON] {
        requests.compactMap { $0.body.flatMap { try? AIJSON.parse($0) } }
    }

    func send(_ request: AIHTTPRequest) async throws -> AIHTTPResponse {
        lock.lock()
        recorded.append(request)
        let reply = plainReplies.isEmpty ? AIHTTPResponse(status: 500) : plainReplies.removeFirst()
        lock.unlock()
        return reply
    }

    func stream(_ request: AIHTTPRequest) async throws -> AIStreamingResponse {
        lock.lock()
        recorded.append(request)
        let reply = replies.isEmpty ? Reply.status(500, body: "{}") : replies.removeFirst()
        lock.unlock()
        switch reply {
        case .stream(let lines):
            return AIStreamingResponse(status: 200, lines: Self.lines(lines))
        case .hang(let lines):
            let stream = AsyncThrowingStream<String, Error> { continuation in
                for line in lines { continuation.yield(line) }
                // Never finishes on its own; ends when the reader is cancelled.
            }
            return AIStreamingResponse(status: 200, lines: stream)
        case .status(let status, let body, let headers):
            return AIStreamingResponse(status: status, headers: headers, lines: Self.lines(body.components(separatedBy: "\n")))
        case .failure(let error):
            throw error
        }
    }

    private static func lines(_ lines: [String]) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            for line in lines { continuation.yield(line) }
            continuation.finish()
        }
    }
}

/// Builds event streams the way the API sends them.
enum SSE {
    enum Block {
        case text(String)
        /// Readable summary (may be empty) and signature.
        case thinking(String, signature: String)
        /// Input JSON in fragments, as `input_json_delta` sends it.
        case toolUse(id: String, name: String, fragments: [String])
        case fallback(from: String, to: String)
    }

    static func event(_ name: String, _ json: String) -> [String] {
        ["event: \(name)", "data: \(json)", ""]
    }

    static func escaped(_ text: String) -> String {
        let json = AIJSON.string(text).jsonString
        return String(json.dropFirst().dropLast())
    }

    /// A complete answer.
    static func message(_ blocks: [Block], stop: String = "end_turn", model: String = "model-a",
                        input: Int = 120, output: Int = 40, cacheRead: Int = 0, cacheWrite: Int = 0,
                        stopDetails: String? = nil) -> [String] {
        var lines = event("message_start", """
        {"type":"message_start","message":{"id":"msg_1","type":"message","role":"assistant","model":"\(model)","content":[],"stop_reason":null,"usage":{"input_tokens":\(input),"cache_creation_input_tokens":\(cacheWrite),"cache_read_input_tokens":\(cacheRead),"output_tokens":1}}}
        """)
        for (index, block) in blocks.enumerated() {
            switch block {
            case .text(let text):
                lines += event("content_block_start", #"{"type":"content_block_start","index":\#(index),"content_block":{"type":"text","text":""}}"#)
                lines += event("content_block_delta", #"{"type":"content_block_delta","index":\#(index),"delta":{"type":"text_delta","text":"\#(escaped(text))"}}"#)
            case .thinking(let text, let signature):
                lines += event("content_block_start", #"{"type":"content_block_start","index":\#(index),"content_block":{"type":"thinking","thinking":"","signature":""}}"#)
                if !text.isEmpty {
                    lines += event("content_block_delta", #"{"type":"content_block_delta","index":\#(index),"delta":{"type":"thinking_delta","thinking":"\#(escaped(text))"}}"#)
                }
                lines += event("content_block_delta", #"{"type":"content_block_delta","index":\#(index),"delta":{"type":"signature_delta","signature":"\#(signature)"}}"#)
            case .toolUse(let id, let name, let fragments):
                lines += event("content_block_start", #"{"type":"content_block_start","index":\#(index),"content_block":{"type":"tool_use","id":"\#(id)","name":"\#(name)","input":{}}}"#)
                for fragment in fragments {
                    lines += event("content_block_delta", #"{"type":"content_block_delta","index":\#(index),"delta":{"type":"input_json_delta","partial_json":"\#(escaped(fragment))"}}"#)
                }
            case .fallback(let from, let to):
                lines += event("content_block_start", #"{"type":"content_block_start","index":\#(index),"content_block":{"type":"fallback","from":{"model":"\#(from)"},"to":{"model":"\#(to)"}}}"#)
            }
            lines += event("content_block_stop", #"{"type":"content_block_stop","index":\#(index)}"#)
        }
        let details = stopDetails.map { #","stop_details":\#($0)"# } ?? ""
        lines += event("message_delta", #"{"type":"message_delta","delta":{"stop_reason":"\#(stop)","stop_sequence":null\#(details)},"usage":{"output_tokens":\#(output)}}"#)
        lines += event("message_stop", #"{"type":"message_stop"}"#)
        return lines
    }

    static func error(_ type: String, _ message: String) -> String {
        #"{"type":"error","error":{"type":"\#(type)","message":"\#(message)"}}"#
    }
}

/// Collects a turn's events.
struct TurnLog {
    var events: [AIEvent] = []

    var result: AITurnResult? {
        for event in events.reversed() { if case .finished(let result) = event { return result } }
        return nil
    }

    var text: String {
        events.compactMap { if case .textDelta(let text) = $0 { text } else { nil } }.joined()
    }

    var thinking: String {
        events.compactMap { if case .thinkingDelta(let text) = $0 { text } else { nil } }.joined()
    }

    var added: [AIMessage] {
        events.compactMap { if case .messageAdded(let message) = $0 { message } else { nil } }
    }

    var retries: [AIError] {
        events.compactMap { if case .retrying(let error, _, _) = $0 { error } else { nil } }
    }

    var finishedTools: [(AIToolCall, AIToolResult)] {
        events.compactMap { if case .toolFinished(let call, let result) = $0 { (call, result) } else { nil } }
    }

    static func run(_ stream: AsyncStream<AIEvent>) async -> TurnLog {
        var log = TurnLog()
        for await event in stream { log.events.append(event) }
        return log
    }
}

/// Records the waits between retries without waiting.
final class SleepRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Double] = []

    var delays: [Double] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    var sleep: @Sendable (Double) async throws -> Void {
        { [self] seconds in
            lock.lock()
            recorded.append(seconds)
            lock.unlock()
        }
    }
}

/// Collects usage callbacks.
final class UsageRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [(String, AITokenCount)] = []

    var entries: [(String, AITokenCount)] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    var callback: @Sendable (String, AITokenCount) -> Void {
        { [self] model, tokens in
            lock.lock()
            recorded.append((model, tokens))
            lock.unlock()
        }
    }
}
