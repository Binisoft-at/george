import Foundation
import Testing
@testable import BinisoftKitCore

@Suite("AI conversation")
struct AIConversationTests {
    static let system = ["You are a helpful nutrition assistant inside a diary app."]

    static let lookupSchema: AIJSON = [
        "type": "object",
        "properties": ["days": ["type": "integer", "minimum": 1, "maximum": 31]],
        "required": ["days"],
        "additionalProperties": false,
    ]

    final class Tools: AIToolbox, @unchecked Sendable {
        let runs = Counter()
        var tools: [any AITool] {
            [
                AIFunctionTool(name: "read_days", description: "Call this to read the diary of recent days.",
                               inputSchema: AIConversationTests.lookupSchema) { [runs] call in
                    runs.increment()
                    let days = call.input["days"]?.intValue ?? 0
                    return .json(["days": .number(Double(days)), "kcal": 1850])
                },
                AIFunctionTool(name: "propose_meal", description: "Call this to propose logging a meal. The person confirms it later.",
                               inputSchema: ["type": "object", "properties": ["name": ["type": "string"]], "required": ["name"]],
                               runsConcurrently: false) { [runs] call in
                    runs.increment()
                    return .text("Proposed \(call.input["name"]?.stringValue ?? "?"). The person will confirm it.")
                },
            ]
        }
    }

    static func conversation(_ transport: FakeTransport, toolbox: (any AIToolbox)? = nil, sleeper: SleepRecorder = SleepRecorder(),
                             fallbackSupport: AIFallbackSupport = AIFallbackSupport(), usage: UsageRecorder? = nil,
                             configure: (inout AIConversationSettings) -> Void = { _ in }) -> AIConversation {
        var settings = AIConversationSettings(model: "model-a", system: system)
        configure(&settings)
        return AIConversation(settings: settings, toolbox: toolbox, transport: transport, fallbackSupport: fallbackSupport,
                              apiKey: { "sk-ant-test-0000000000000000000000000000wxyz" }, onUsage: usage?.callback,
                              sleep: sleeper.sleep)
    }

    // MARK: Plain answers

    @Test func aSimpleAnswer() async throws {
        let transport = FakeTransport([.stream(SSE.message([.thinking("Short question.", signature: "c2ln"), .text("Hello! How can I help?")],
                                                           cacheWrite: 1500))])
        let usage = UsageRecorder()
        let conversation = Self.conversation(transport, usage: usage)
        let log = await TurnLog.run(conversation.send("Hi", context: ["Today is Tuesday."]))

        #expect(log.result == AITurnResult(ending: .completed, keptUserMessage: true, model: "model-a",
                                           usage: AITokenCount(input: 120, output: 40, cacheWrite: 1500)))
        #expect(log.text == "Hello! How can I help?")
        #expect(log.thinking == "Short question.")
        let history = await conversation.history
        #expect(history.count == 2)
        #expect(history[0].content == [AIBlock.text("Today is Tuesday."), AIBlock.text("Hi")])
        #expect(history[1].text == "Hello! How can I help?")
        #expect(history[1].content[0]["signature"]?.stringValue == "c2ln")
        #expect(log.added == history)
        #expect(usage.entries.map(\.0) == ["model-a"])
        #expect(await conversation.isRunning == false)
    }

    @Test func requestHasTheAgreedShape() async throws {
        let transport = FakeTransport([.stream(SSE.message([.text("Ok")]))])
        let conversation = Self.conversation(transport, toolbox: Tools())
        _ = await TurnLog.run(conversation.send("Hi"))
        let request = try #require(transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.headers["x-api-key"] == "sk-ant-test-0000000000000000000000000000wxyz")
        #expect(request.headers["anthropic-version"] == "2026-10-21")
        #expect(request.headers["content-type"] == "application/json")
        #expect(request.headers["anthropic-beta"] == "server-side-fallback-2026-07-01")
        let body = try #require(transport.bodies.first)
        #expect(body.keys == ["model", "max_tokens", "system", "messages", "tools", "thinking", "output_config", "stream", "cache_control", "fallbacks"])
        #expect(body["max_tokens"]?.intValue == 32_000)
        #expect(body["thinking"]?.jsonString == #"{"type":"adaptive","display":"summarized"}"#)
        #expect(body["output_config"]?.jsonString == #"{"effort":"high"}"#)
        #expect(body["cache_control"]?.jsonString == #"{"type":"ephemeral"}"#)
        #expect(body["fallbacks"]?.stringValue == "default")
        #expect(body["system"]?[0]?["cache_control"] != nil)
        #expect(body["tools"]?[0]?["eager_input_streaming"] == .bool(true))
        for forbidden in ["temperature", "top_p", "top_k", "tool_choice", "budget_tokens"] {
            #expect(body[forbidden] == nil)
            #expect(!body.jsonString.contains(forbidden))
        }
    }

    // MARK: Tools

    @Test func toolCallsRunAndAllResultsGoBackInOneMessage() async throws {
        let toolbox = Tools()
        let transport = FakeTransport([
            .stream(SSE.message([
                .thinking("", signature: "s1"),
                .text("Checking."),
                .toolUse(id: "t1", name: "read_days", fragments: [#"{"days":"#, "7}"]),
                .toolUse(id: "t2", name: "propose_meal", fragments: [#"{"name":"Topfenstrudel"}"#]),
                .toolUse(id: "t3", name: "read_days", fragments: [#"{"days":3}"#]),
            ], stop: "tool_use")),
            .stream(SSE.message([.text("Done – I proposed the meal.")])),
        ])
        let conversation = Self.conversation(transport, toolbox: toolbox)
        let log = await TurnLog.run(conversation.send("Log my Topfenstrudel"))

        #expect(log.result?.ending == .completed)
        #expect(toolbox.runs.value == 3)
        let history = await conversation.history
        #expect(history.map(\.role) == [.user, .assistant, .user, .assistant])
        let results = history[2].content
        #expect(results.map { $0["tool_use_id"]?.stringValue } == ["t1", "t2", "t3"])
        #expect(results[0]["content"]?.stringValue == #"{"days":7,"kcal":1850}"#)
        #expect(results[1]["content"]?.stringValue == "Proposed Topfenstrudel. The person will confirm it.")
        #expect(results.allSatisfy { $0["is_error"] == nil })
        #expect(history[2].isToolResultsOnly)
        // The second request carries the first answer unchanged (thinking with its signature).
        let second = try #require(transport.bodies.last)
        #expect(second["messages"]?[1] == history[1].json)
        #expect(second["messages"]?[1]?["content"]?[0]?.jsonString == #"{"type":"thinking","thinking":"","signature":"s1"}"#)
        #expect(log.finishedTools.count == 3)
    }

    @Test func invalidToolJSONIsAnsweredWithAnError() async throws {
        let toolbox = Tools()
        let transport = FakeTransport([
            .stream(SSE.message([.toolUse(id: "t1", name: "read_days", fragments: [#"{"days": 7"#])], stop: "tool_use")),
            .stream(SSE.message([.toolUse(id: "t2", name: "read_days", fragments: [#"{"days": "seven"}"#])], stop: "tool_use")),
            .stream(SSE.message([.text("Sorry, let me answer without it.")])),
        ])
        let conversation = Self.conversation(transport, toolbox: toolbox)
        let log = await TurnLog.run(conversation.send("How was my week?"))

        #expect(log.result?.ending == .completed)
        #expect(toolbox.runs.value == 0)
        let history = await conversation.history
        let first = try #require(history[2].content.first)
        #expect(first.jsonString == #"{"type":"tool_result","tool_use_id":"t1","content":"{\"INVALID_JSON\":\"{\\\"days\\\": 7\"}","is_error":true}"#)
        #expect(try AIJSON.parse(first["content"]?.stringValue ?? "")["INVALID_JSON"]?.stringValue == #"{"days": 7"#)
        #expect(history[1].content[0]["input"] == .emptyObject)
        let second = try #require(history[4].content.first)
        #expect(second["is_error"] == .bool(true))
        #expect(second["content"]?.stringValue?.contains("INVALID_INPUT") == true)
    }

    @Test func toolRoundsAreLimited() async throws {
        let replies = (1...3).map { round in
            FakeTransport.Reply.stream(SSE.message([.toolUse(id: "t\(round)", name: "read_days", fragments: [#"{"days":1}"#])], stop: "tool_use"))
        }
        let transport = FakeTransport(replies)
        let toolbox = Tools()
        let conversation = Self.conversation(transport, toolbox: toolbox) { $0.maxToolRounds = 2 }
        let log = await TurnLog.run(conversation.send("Loop"))

        #expect(log.result?.ending == .toolLimit)
        #expect(log.result?.ending.canContinue == true)
        #expect(toolbox.runs.value == 2)
        #expect(transport.requests.count == 3)
        let history = await conversation.history
        #expect(history.map(\.role) == [.user, .assistant, .user, .assistant, .user, .assistant, .user])
        #expect(history.last?.content.first?["is_error"] == .bool(true))
    }

    // MARK: Stop reasons

    @Test func pauseTurnIsResumed() async throws {
        let transport = FakeTransport([
            .stream(SSE.message([.text("Working on it…")], stop: "pause_turn")),
            .stream(SSE.message([.text(" Finished.")])),
        ])
        let conversation = Self.conversation(transport)
        let log = await TurnLog.run(conversation.send("Long task"))

        #expect(log.result?.ending == .completed)
        let history = await conversation.history
        #expect(history.map(\.role) == [.user, .assistant, .assistant])
        #expect(transport.bodies.count == 2)
        let resumed = try #require(transport.bodies.last?["messages"]?.arrayValue)
        #expect(resumed.count == 2)
        #expect(resumed.last == history[1].json)
    }

    @Test func pauseTurnGivesUpAfterTheLimit() async throws {
        let replies = (0..<3).map { _ in FakeTransport.Reply.stream(SSE.message([.text("…")], stop: "pause_turn")) }
        let transport = FakeTransport(replies)
        let conversation = Self.conversation(transport) { $0.maxPauseResumes = 2 }
        let log = await TurnLog.run(conversation.send("Long task"))
        #expect(transport.requests.count == 3)
        if case .failed(.badResponse)? = log.result?.ending {} else { Issue.record("expected a failure, got \(String(describing: log.result))") }
        #expect(log.result?.keptUserMessage == true)
    }

    @Test func refusalTakesTheMessageBack() async throws {
        let toolbox = Tools()
        let transport = FakeTransport([
            .stream(SSE.message([.text("I"), .toolUse(id: "t1", name: "read_days", fragments: [#"{"days":1}"#])], stop: "refusal",
                                stopDetails: #"{"type":"refusal","category":"cyber"}"#)),
        ])
        let conversation = Self.conversation(transport, toolbox: toolbox)
        let log = await TurnLog.run(conversation.send("Something odd"))
        #expect(log.result?.ending == .refused)
        #expect(log.result?.keptUserMessage == false)
        #expect(toolbox.runs.value == 0)
        #expect(await conversation.history.isEmpty)
        #expect(log.added.isEmpty)
        #expect(log.result?.ending.message != nil)
    }

    @Test func refusalLaterInATurnKeepsWhatWasAnswered() async throws {
        let transport = FakeTransport([
            .stream(SSE.message([.toolUse(id: "t1", name: "read_days", fragments: [#"{"days":1}"#])], stop: "tool_use")),
            .stream(SSE.message([], stop: "refusal")),
        ])
        let conversation = Self.conversation(transport, toolbox: Tools())
        let log = await TurnLog.run(conversation.send("Week?"))
        #expect(log.result == AITurnResult(ending: .refused, keptUserMessage: true, model: "model-a",
                                           usage: AITokenCount(input: 240, output: 80)))
        #expect(await conversation.history.map(\.role) == [.user, .assistant, .user])
    }

    @Test func schemaFailureIsRetriedOnceWithoutRunningTools() async throws {
        let toolbox = Tools()
        let transport = FakeTransport([
            .stream(SSE.message([.toolUse(id: "t1", name: "read_days", fragments: [#"{"days":1}"#])], stop: "schema_enforcement_failed")),
            .stream(SSE.message([.text("Here it is.")])),
        ])
        let conversation = Self.conversation(transport, toolbox: toolbox)
        let log = await TurnLog.run(conversation.send("Week?"))
        #expect(log.result?.ending == .completed)
        #expect(toolbox.runs.value == 0)
        #expect(transport.bodies[0]["messages"] == transport.bodies[1]["messages"])
        #expect(await conversation.history.map(\.role) == [.user, .assistant])

        let twice = FakeTransport([
            .stream(SSE.message([.text("x")], stop: "schema_enforcement_failed")),
            .stream(SSE.message([.text("y")], stop: "schema_enforcement_failed")),
        ])
        let failing = Self.conversation(twice)
        let failed = await TurnLog.run(failing.send("Week?"))
        if case .failed? = failed.result?.ending {} else { Issue.record("expected failure") }
        #expect(failed.result?.keptUserMessage == false)
        #expect(twice.requests.count == 2)
    }

    @Test func cutOffAnswersAreKeptAndOpenCallsAnswered() async throws {
        let transport = FakeTransport([
            .stream(SSE.message([.text("A long answer"), .toolUse(id: "t1", name: "read_days", fragments: [#"{"da"#])], stop: "max_tokens")),
        ])
        let toolbox = Tools()
        let conversation = Self.conversation(transport, toolbox: toolbox)
        let log = await TurnLog.run(conversation.send("Tell me everything"))
        #expect(log.result?.ending == .cutOff)
        #expect(log.result?.keptUserMessage == true)
        #expect(toolbox.runs.value == 0)
        let history = await conversation.history
        #expect(history.map(\.role) == [.user, .assistant, .user])
        #expect(history[2].content.first?["tool_use_id"]?.stringValue == "t1")
        #expect(history[2].content.first?["is_error"] == .bool(true))
    }

    @Test func fullContextEndsTheChat() async throws {
        let transport = FakeTransport([.stream(SSE.message([.text("Part")], stop: "model_context_window_exceeded"))])
        let conversation = Self.conversation(transport)
        let log = await TurnLog.run(conversation.send("More"))
        #expect(log.result?.ending == .contextFull)
        #expect(await conversation.history.isEmpty)
    }

    // MARK: Errors and retries

    @Test func rateLimitWaitsForRetryAfter() async throws {
        let sleeper = SleepRecorder()
        let transport = FakeTransport([
            .status(429, body: #"{"type":"error","error":{"type":"rate_limit_error","message":"Rate limited"}}"#, headers: ["retry-after": "3"]),
            .stream(SSE.message([.text("Hello")])),
        ])
        let conversation = Self.conversation(transport, sleeper: sleeper)
        let log = await TurnLog.run(conversation.send("Hi"))
        #expect(log.result?.ending == .completed)
        #expect(sleeper.delays == [3])
        #expect(log.retries == [.rateLimited(retryAfter: 3)])
        #expect(transport.bodies[0] == transport.bodies[1])
    }

    @Test func rateLimitIsRetriedOnlyOnce() async throws {
        let body = #"{"type":"error","error":{"type":"rate_limit_error","message":"Rate limited"}}"#
        let transport = FakeTransport([.status(429, body: body, headers: ["retry-after": "1"]),
                                       .status(429, body: body, headers: ["retry-after": "1"])])
        let sleeper = SleepRecorder()
        let log = await TurnLog.run(Self.conversation(transport, sleeper: sleeper).send("Hi"))
        #expect(log.result?.ending == .failed(.rateLimited(retryAfter: 1)))
        #expect(log.result?.keptUserMessage == false)
        #expect(sleeper.delays == [1])
    }

    @Test func spendLimitIsNotRetried() async throws {
        let body = #"{"type":"error","error":{"type":"rate_limit_error","message":"Limit","details":{"error_code":"enforced_spend_limit_reached"}}}"#
        let transport = FakeTransport([.status(429, body: body)])
        let log = await TurnLog.run(Self.conversation(transport).send("Hi"))
        #expect(log.result?.ending == .failed(.spendLimitReached))
        #expect(transport.requests.count == 1)
    }

    @Test func overloadedBacksOff() async throws {
        let sleeper = SleepRecorder()
        let overloaded = #"{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#
        let transport = FakeTransport([
            .status(529, body: overloaded),
            .stream(["event: message_start"] + SSE.message([.text("Hel")]).prefix(8) + ["data: " + SSE.error("overloaded_error", "Overloaded")]),
            .stream(SSE.message([.text("Hello")])),
        ])
        let conversation = Self.conversation(transport, sleeper: sleeper)
        let log = await TurnLog.run(conversation.send("Hi"))
        #expect(log.result?.ending == .completed)
        #expect(sleeper.delays == [2, 4])
        let partials = log.events.compactMap { event -> Bool? in
            if case .retrying(_, _, let discard) = event { discard } else { nil }
        }
        #expect(partials == [false, true])
        #expect(await conversation.history.last?.text == "Hello")
    }

    @Test func serverErrorsGiveUpAfterTwoRetries() async throws {
        let transport = FakeTransport([.status(500, body: "{}"), .status(502, body: "<html>"), .status(503, body: "")])
        let log = await TurnLog.run(Self.conversation(transport).send("Hi"))
        #expect(log.result?.ending == .failed(.server(status: 503)))
        #expect(transport.requests.count == 3)
    }

    @Test func wrongKeyFailsAtOnce() async throws {
        let transport = FakeTransport([.status(401, body: #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#)])
        let conversation = Self.conversation(transport)
        let log = await TurnLog.run(conversation.send("Hi"))
        #expect(log.result == AITurnResult(ending: .failed(.invalidKey), keptUserMessage: false))
        #expect(await conversation.history.isEmpty)
    }

    @Test func offlineKeepsTheDraft() async throws {
        let transport = FakeTransport([.failure(.offline)])
        let log = await TurnLog.run(Self.conversation(transport).send("Hi"))
        #expect(log.result == AITurnResult(ending: .failed(.offline), keptUserMessage: false))
    }

    @Test func missingKeyFailsBeforeSending() async throws {
        let transport = FakeTransport()
        let conversation = AIConversation(settings: AIConversationSettings(model: "model-a", system: Self.system),
                                          transport: transport, apiKey: { nil })
        let log = await TurnLog.run(conversation.send("Hi"))
        #expect(log.result?.ending == .failed(.noKey))
        #expect(transport.requests.isEmpty)
    }

    @Test func withoutConsentNothingIsSent() async throws {
        let transport = FakeTransport([.stream(SSE.message([.text("Never")]))])
        let conversation = AIConversation(settings: AIConversationSettings(model: "model-a", system: Self.system),
                                          transport: transport, apiKey: { "sk-ant-test-0000000000000000000000000000wxyz" },
                                          permission: { .noConsent })
        let log = await TurnLog.run(conversation.send("Hi"))
        #expect(log.result == AITurnResult(ending: .failed(.noConsent), keptUserMessage: false))
        #expect(transport.requests.isEmpty)
        #expect(await conversation.history.isEmpty)
    }

    @Test func turningConsentOffStopsARunningTurn() async throws {
        let consent = ConsentSwitch()
        let transport = FakeTransport([
            .stream(SSE.message([.toolUse(id: "t1", name: "read_days", fragments: [#"{"days":1}"#])], stop: "tool_use")),
            .stream(SSE.message([.text("Should not be asked for")])),
        ])
        // The tool runs while the person turns "Send data to Anthropic" off.
        let toolbox = AIToolList([
            AIFunctionTool(name: "read_days", description: "Call this to read recent days.",
                           inputSchema: Self.lookupSchema) { _ in
                consent.turnOff()
                return .text("1 day")
            },
        ])
        let conversation = AIConversation(settings: AIConversationSettings(model: "model-a", system: Self.system),
                                          toolbox: toolbox, transport: transport,
                                          apiKey: { "sk-ant-test-0000000000000000000000000000wxyz" },
                                          permission: { consent.isOn ? nil : .noConsent })
        let log = await TurnLog.run(conversation.send("Week?"))
        #expect(log.result?.ending == .failed(.noConsent))
        #expect(log.result?.keptUserMessage == true)
        #expect(transport.requests.count == 1)
        #expect(await conversation.history.map(\.role) == [.user, .assistant, .user])
    }

    @Test func fallbacksRejectionIsRememberedPerModel() async throws {
        let rejected = RejectedModels()
        let support = AIFallbackSupport(onChange: rejected.callback)
        let transport = FakeTransport([
            .status(400, body: #"{"type":"error","error":{"type":"invalid_request_error","message":"fallbacks: Extra inputs are not permitted"}}"#),
            .stream(SSE.message([.text("Hello")])),
            .stream(SSE.message([.text("Again")])),
        ])
        let conversation = Self.conversation(transport, fallbackSupport: support)
        let log = await TurnLog.run(conversation.send("Hi"))
        #expect(log.result?.ending == .completed)
        #expect(log.retries.isEmpty)
        let bodies = transport.bodies
        #expect(bodies[0]["fallbacks"]?.stringValue == "default")
        #expect(bodies[1]["fallbacks"] == nil)
        #expect(transport.requests[1].headers["anthropic-beta"] == nil)
        #expect(bodies[0].removing("fallbacks") == bodies[1])
        #expect(support.allowsFallbacks(for: "model-a") == false)
        #expect(support.allowsFallbacks(for: "model-b"))
        #expect(rejected.sets == [["model-a"]])

        // The next turn doesn't try again.
        _ = await TurnLog.run(conversation.send("And now?"))
        #expect(transport.bodies[2]["fallbacks"] == nil)
    }

    @Test func aFallbackAnswerCountsForTheModelThatAnswered() async throws {
        let usage = UsageRecorder()
        let transport = FakeTransport([
            .stream(SSE.message([.thinking("Hm.", signature: "c2ln"), .text("I"), .fallback(from: "model-a", to: "model-b"),
                                 .text("Here is the answer.")], model: "model-a")),
        ])
        let conversation = Self.conversation(transport, usage: usage)
        let log = await TurnLog.run(conversation.send("Hi"))
        #expect(log.result?.ending == .completed)
        #expect(log.result?.model == "model-b")
        #expect(usage.entries.map(\.0) == ["model-b"])
        // The declined model's thinking is left out of what goes back; text and the marker stay.
        #expect(await conversation.history[1].content.map { $0.blockType ?? "" } == ["text", "fallback", "text"])
    }

    @Test func otherBadRequestsAreNotRetried() async throws {
        let transport = FakeTransport([.status(400, body: #"{"type":"error","error":{"type":"invalid_request_error","message":"messages: roles must alternate"},"request_id":"req_1"}"#)])
        let log = await TurnLog.run(Self.conversation(transport).send("Hi"))
        guard case .failed(.badRequest(let detail))? = log.result?.ending else {
            Issue.record("expected a bad request")
            return
        }
        #expect(detail?.contains("req_1") == true)
        #expect(transport.requests.count == 1)
    }

    // MARK: History

    @Test func historyIsByteStableAcrossTurns() async throws {
        let transport = FakeTransport([
            .stream(SSE.message([.thinking("Plan.", signature: "c2lnMQ=="), .text("First."),
                                 .toolUse(id: "t1", name: "read_days", fragments: [#"{"days":2}"#])], stop: "tool_use")),
            .stream(SSE.message([.thinking("", signature: "c2lnMg=="), .text("Second.")], cacheRead: 900)),
            .stream(SSE.message([.text("Third.")], cacheRead: 1800)),
        ])
        let conversation = Self.conversation(transport, toolbox: Tools())
        _ = await TurnLog.run(conversation.send("One", context: [AIPromptContext.now(Date(timeIntervalSince1970: 1_798_000_000), timeZone: TimeZone(identifier: "Europe/Vienna")!)]))
        _ = await TurnLog.run(conversation.send("Two", context: [AIPromptContext.now(Date(timeIntervalSince1970: 1_798_100_000), timeZone: TimeZone(identifier: "Europe/Vienna")!)]))

        let requests = transport.requests.compactMap(\.body).map { String(decoding: $0, as: UTF8.self) }
        #expect(requests.count == 3)
        let bodies = transport.bodies
        // System prompt and tools never change.
        #expect(Set(bodies.map { $0["system"]?.jsonString ?? "" }).count == 1)
        #expect(Set(bodies.map { $0["tools"]?.jsonString ?? "" }).count == 1)
        // Each request's messages start with the previous request's messages, byte for byte.
        for index in 1..<bodies.count {
            let before = bodies[index - 1]["messages"]?.arrayValue ?? []
            let after = bodies[index]["messages"]?.arrayValue ?? []
            #expect(after.count > before.count)
            #expect(Array(after.prefix(before.count)).map(\.jsonString) == before.map(\.jsonString))
        }
        // And the bytes of the shared prefix are the same in the raw request text.
        let prefix = try #require(bodies[1]["messages"]?.arrayValue).map(\.jsonString).joined(separator: ",")
        #expect(requests[2].contains(prefix))
        let history = await conversation.history
        #expect(history.count == 6)
        #expect(history.map(\.json) == (bodies[2]["messages"]?.arrayValue ?? []) + [history[5].json])
        let restored = try JSONDecoder().decode([AIMessage].self, from: JSONEncoder().encode(history))
        #expect(restored == history)
    }

    @Test func aSavedHistoryContinues() async throws {
        let earlier = [AIMessage.user("Hi"), AIMessage(role: .assistant, content: [AIBlock.text("Hello!")])]
        let transport = FakeTransport([.stream(SSE.message([.text("Sure.")]))])
        let conversation = AIConversation(settings: AIConversationSettings(model: "model-a", system: Self.system),
                                          transport: transport, history: earlier, apiKey: { "sk-ant-x" })
        _ = await TurnLog.run(conversation.send("More"))
        #expect(transport.bodies.first?["messages"]?.arrayValue?.prefix(2).map(\.jsonString) == earlier.map(\.json.jsonString))
        #expect(await conversation.history.count == 4)
    }

    @Test func cancellingDropsThePartialAnswer() async throws {
        let partial = Array(SSE.message([.text("Half an ans")]).prefix(9))
        let transport = FakeTransport([.hang(partial)])
        let conversation = Self.conversation(transport)
        var events: [AIEvent] = []
        for await event in conversation.send("Hi") {
            events.append(event)
            if case .textDelta = event { await conversation.cancel() }
        }
        let log = TurnLog(events: events)
        #expect(log.text == "Half an ans")
        #expect(log.result == AITurnResult(ending: .cancelled, keptUserMessage: false, model: "model-a"))
        #expect(await conversation.history.isEmpty)
        #expect(await conversation.isRunning == false)
    }

    @Test func cancellingDuringToolsKeepsTheAnsweredPart() async throws {
        let gate = Gate()
        let transport = FakeTransport([
            .stream(SSE.message([.toolUse(id: "t1", name: "slow", fragments: ["{}"]),
                                 .toolUse(id: "t2", name: "ordered", fragments: ["{}"])], stop: "tool_use")),
        ])
        let toolbox = AIToolList([
            AIFunctionTool(name: "slow", description: "Slow lookup.", inputSchema: ["type": "object"]) { _ in
                await gate.wait()
                return .text("late")
            },
            AIFunctionTool(name: "ordered", description: "Runs alone.", inputSchema: ["type": "object"], runsConcurrently: false) { _ in
                .text("should not run")
            },
        ])
        let conversation = Self.conversation(transport, toolbox: toolbox)
        var events: [AIEvent] = []
        for await event in conversation.send("Go") {
            events.append(event)
            if case .toolStarted(let call) = event, call.id == "t2" {
                await conversation.cancel()
                gate.open()
            }
        }
        let log = TurnLog(events: events)
        #expect(log.result?.ending == .cancelled)
        #expect(log.result?.keptUserMessage == true)
        let history = await conversation.history
        #expect(history.map(\.role) == [.user, .assistant, .user])
        #expect(history[2].content.map { $0["tool_use_id"]?.stringValue } == ["t1", "t2"])
        #expect(history[2].content[1]["is_error"] == .bool(true))
    }

    @Test func aSecondSendWhileBusyIsRefused() async throws {
        let transport = FakeTransport([.hang(Array(SSE.message([.text("Wait")]).prefix(9)))])
        let conversation = Self.conversation(transport)
        let first = conversation.send("One")
        var iterator = first.makeAsyncIterator()
        while let event = await iterator.next() {
            if case .textDelta = event { break }
        }
        let second = await TurnLog.run(conversation.send("Two"))
        #expect(second.result == AITurnResult(ending: .failed(.busy), keptUserMessage: false))
        await conversation.cancel()
        while await iterator.next() != nil {}
        #expect(await conversation.history.isEmpty)
    }

    @Test func continueAfterACutOff() async throws {
        let transport = FakeTransport([
            .stream(SSE.message([.text("Part one")], stop: "max_tokens")),
            .stream(SSE.message([.text("Part two")])),
        ])
        let conversation = Self.conversation(transport)
        let first = await TurnLog.run(conversation.send("Long"))
        #expect(first.result?.ending.canContinue == true)
        let second = await TurnLog.run(conversation.continueAnswer())
        #expect(second.result?.ending == .completed)
        #expect(await conversation.history.map(\.role) == [.user, .assistant, .user, .assistant])
    }

    @Test func modelChangesKeepTheSystemPrompt() async throws {
        let transport = FakeTransport([.stream(SSE.message([.text("A")])), .stream(SSE.message([.text("B")], model: "model-b"))])
        let conversation = Self.conversation(transport)
        _ = await TurnLog.run(conversation.send("One"))
        await conversation.update(from: AIConversationSettings(model: "model-b", system: ["Different"], effort: .xhigh))
        let log = await TurnLog.run(conversation.send("Two"))
        #expect(transport.bodies[1]["model"]?.stringValue == "model-b")
        #expect(transport.bodies[1]["output_config"]?["effort"]?.stringValue == "xhigh")
        #expect(transport.bodies[1]["system"] == transport.bodies[0]["system"])
        #expect(log.result?.model == "model-b")
    }
}

/// Records the persisted fallback rejections.
final class RejectedModels: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Set<String>] = []
    var sets: [Set<String>] { lock.lock(); defer { lock.unlock() }; return recorded }
    var callback: @Sendable (Set<String>) -> Void {
        { [self] set in lock.lock(); recorded.append(set); lock.unlock() }
    }
}

/// The person's "Send data to Anthropic" switch, flipped from a tool.
final class ConsentSwitch: @unchecked Sendable {
    private let lock = NSLock()
    private var on = true
    var isOn: Bool { lock.lock(); defer { lock.unlock() }; return on }
    func turnOff() { lock.lock(); on = false; lock.unlock() }
}

/// Lets a tool wait until the test opens the gate.
final class Gate: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        await withCheckedContinuation { continuation in
            lock.lock()
            if isOpen {
                lock.unlock()
                continuation.resume()
            } else {
                waiters.append(continuation)
                lock.unlock()
            }
        }
    }

    func open() {
        lock.lock()
        isOpen = true
        let pending = waiters
        waiters = []
        lock.unlock()
        pending.forEach { $0.resume() }
    }
}
