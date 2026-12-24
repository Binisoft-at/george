import Foundation
import Testing
@testable import BinisoftKitCore

@Suite("AI stream")
struct AIStreamTests {
    /// A recorded answer: CRLF line ends, comments, pings, an unknown event type, thinking with a
    /// signature, text in pieces and a tool call whose input arrives in fragments.
    static let recorded: [String] = [
        ": stream opened\r",
        "event: message_start\r",
        #"data: {"type":"message_start","message":{"id":"msg_01","type":"message","role":"assistant","model":"model-a","content":[],"stop_reason":null,"usage":{"input_tokens":12,"cache_creation_input_tokens":2048,"cache_read_input_tokens":0,"output_tokens":3}}}"# + "\r",
        "\r",
        "event: ping",
        #"data: {"type": "ping"}"#,
        "",
        "event: content_block_start",
        #"data: {"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":"","signature":""}}"#,
        "event: content_block_delta",
        #"data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"The person asks about "}}"#,
        #"data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"protein."}}"#,
        #"data: {"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"RXJzdGVy"}}"#,
        #"data: {"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"VGVpbA=="}}"#,
        #"data: {"type":"content_block_stop","index":0}"#,
        "event: future_event",
        #"data: {"type":"future_event","something":true}"#,
        #"data: {"type":"content_block_start","index":1,"content_block":{"type":"text","text":""}}"#,
        #"data: {"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"Let me look "}}"#,
        #"data: {"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"at your week."}}"#,
        #"data: {"type":"content_block_delta","index":1,"delta":{"type":"future_delta","x":1}}"#,
        #"data: {"type":"content_block_stop","index":1}"#,
        #"data: {"type":"content_block_start","index":2,"content_block":{"type":"tool_use","id":"toolu_01","name":"read_days","input":{}}}"#,
        #"data: {"type":"content_block_delta","index":2,"delta":{"type":"input_json_delta","partial_json":""}}"#,
        #"data: {"type":"content_block_delta","index":2,"delta":{"type":"input_json_delta","partial_json":"{\"from\": \"2026-12-"}}"#,
        #"data: {"type":"content_block_delta","index":2,"delta":{"type":"input_json_delta","partial_json":"15\", \"days\""}}"#,
        #"data: {"type":"content_block_delta","index":2,"delta":{"type":"input_json_delta","partial_json":": 7}"}}"#,
        #"data: {"type":"content_block_stop","index":2}"#,
        "event: message_delta",
        #"data: {"type":"message_delta","delta":{"stop_reason":"tool_use","stop_sequence":null},"usage":{"output_tokens":87}}"#,
        "event: message_stop",
        #"data: {"type":"message_stop"}"#,
    ]

    static func assemble(_ lines: [String]) throws -> (AIAssembledMessage, [AIStreamUpdate]) {
        var parser = AISSEParser()
        var assembler = AIMessageAssembler()
        var updates: [AIStreamUpdate] = []
        for line in lines {
            if let event = try parser.feed(line) { updates += assembler.apply(event) }
        }
        return (try assembler.finish(), updates)
    }

    @Test func recordedStreamIsAssembledInOrder() throws {
        let (message, updates) = try Self.assemble(Self.recorded)
        #expect(message.id == "msg_01")
        #expect(message.model == "model-a")
        #expect(message.stopReason == .toolUse)
        #expect(message.content.map { $0.blockType ?? "" } == ["thinking", "text", "tool_use"])
        #expect(message.content[0].jsonString == #"{"type":"thinking","thinking":"The person asks about protein.","signature":"RXJzdGVyVGVpbA=="}"#)
        #expect(message.content[1].jsonString == #"{"type":"text","text":"Let me look at your week."}"#)
        #expect(message.content[2].jsonString == #"{"type":"tool_use","id":"toolu_01","name":"read_days","input":{"from":"2026-12-15","days":7}}"#)
        // Object members keep the order the model wrote them in (built literals are sorted).
        let input = try AIJSON.parse(#"{"from":"2026-12-15","days":7}"#)
        #expect(message.toolCalls == [AIToolCall(id: "toolu_01", name: "read_days", input: input)])
        #expect(input != ["from": "2026-12-15", "days": 7])
        #expect(message.usage == AITokenCount(input: 12, output: 87, cacheWrite: 2048, cacheRead: 0))
        #expect(updates == [
            .started(model: "model-a"),
            .thinkingDelta("The person asks about "),
            .thinkingDelta("protein."),
            .blockFinished(type: "thinking"),
            .textDelta("Let me look "),
            .textDelta("at your week."),
            .blockFinished(type: "text"),
            .toolUseStarted(id: "toolu_01", name: "read_days"),
            .blockFinished(type: "tool_use"),
        ])
    }

    @Test func parserSkipsWhatIsNotData() throws {
        var parser = AISSEParser()
        #expect(try parser.feed("event: message_stop") == nil)
        #expect(try parser.feed(": keep-alive") == nil)
        #expect(try parser.feed("") == nil)
        #expect(try parser.feed("id: 4") == nil)
        #expect(try parser.feed("retry: 1000") == nil)
        #expect(try parser.feed("data:") == nil)
        #expect(try parser.feed(#"data: {"type":"brand_new"}"#) == nil)
        #expect(try parser.feed("data:{\"type\":\"message_stop\"}\r") == .messageStop)
        #expect(try parser.feed(#"data: {"type":"ping"}"#) == .ping)
        #expect(throws: AIError.self) { try parser.feed("data: {not json") }
    }

    @Test func errorEventsAreThrown() {
        var parser = AISSEParser()
        #expect(throws: AIError.overloaded) {
            try parser.feed("data: " + SSE.error("overloaded_error", "Overloaded"))
        }
        #expect(throws: AIError.server(status: 500)) {
            try parser.feed("data: " + SSE.error("api_error", "Internal error"))
        }
        #expect(throws: AIError.rateLimited(retryAfter: nil)) {
            try parser.feed("data: " + SSE.error("rate_limit_error", "Slow down"))
        }
    }

    @Test func aStreamThatStopsEarlyIsALostConnection() throws {
        let lines = Array(Self.recorded.prefix(20))
        var parser = AISSEParser()
        var assembler = AIMessageAssembler()
        for line in lines {
            if let event = try parser.feed(line) { _ = assembler.apply(event) }
        }
        #expect(!assembler.isComplete)
        #expect(throws: AIError.connectionLost) { try assembler.finish() }
    }

    @Test func brokenToolInputIsKeptForTheErrorAnswer() throws {
        let lines = SSE.message([.toolUse(id: "t1", name: "log_food", fragments: [#"{"name": "Semmel", "grams": "#, "5O}"])], stop: "tool_use")
        let (message, _) = try Self.assemble(lines)
        let call = try #require(message.toolCalls.first)
        #expect(call.unparsedInput == #"{"name": "Semmel", "grams": 5O}"#)
        #expect(call.input == .emptyObject)
        #expect(message.content[0]["input"] == .emptyObject)
    }

    @Test func toolWithoutInputGetsAnEmptyObject() throws {
        let (message, _) = try Self.assemble(SSE.message([.toolUse(id: "t1", name: "today", fragments: [])], stop: "tool_use"))
        #expect(message.toolCalls == [AIToolCall(id: "t1", name: "today", input: .emptyObject)])
    }

    @Test func callsBeforeAFallbackDoNotRun() throws {
        let lines = SSE.message([
            .toolUse(id: "t1", name: "declined", fragments: ["{}"]),
            .fallback(from: "model-a", to: "model-b"),
            .text("Here you go."),
            .toolUse(id: "t2", name: "read_days", fragments: [#"{"days":3}"#]),
        ], stop: "tool_use", model: "model-a")
        let (message, updates) = try Self.assemble(lines)
        #expect(message.toolCalls.map(\.id) == ["t2"])
        #expect(updates.contains(.fallback(from: "model-a", to: "model-b")))
        // The answer (and its usage) belongs to the model that took over.
        #expect(message.model == "model-b")
        #expect(message.historyContent.map { $0.blockType ?? "" } == ["fallback", "text", "tool_use"])
    }

    @Test func refusalDetailsAreKept() throws {
        let lines = SSE.message([.text("")], stop: "refusal", stopDetails: #"{"type":"refusal","category":"cyber"}"#)
        let (message, _) = try Self.assemble(lines)
        #expect(message.stopReason == .refusal)
        #expect(message.stopDetails?["category"]?.stringValue == "cyber")
        #expect(message.historyContent.isEmpty)
    }

    @Test func stopReasonsRoundTrip() {
        for raw in ["end_turn", "tool_use", "pause_turn", "max_tokens", "stop_sequence", "refusal",
                    "schema_enforcement_failed", "model_context_window_exceeded", "something_new"] {
            #expect(AIStopReason(raw).rawValue == raw)
        }
        #expect(AIStopReason("model_context_window_exceeded") == .contextWindowExceeded)
    }
}
