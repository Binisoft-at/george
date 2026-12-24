import Foundation
import Testing
@testable import BinisoftKitCore

@Suite("AI JSON")
struct AIJSONTests {
    @Test func parsedObjectsKeepTheirOrder() throws {
        let text = #"{"zeta":1,"alpha":{"b":true,"a":null},"list":[1.5,"x",-2]}"#
        let value = try AIJSON.parse(text)
        #expect(value.keys == ["zeta", "alpha", "list"])
        #expect(value["alpha"]?.keys == ["b", "a"])
        #expect(value.jsonString == text)
    }

    @Test func builtObjectsAreSortedAndStable() {
        let value: AIJSON = ["type": "object", "properties": ["b": 1, "a": 2], "required": ["a"]]
        #expect(value.jsonString == #"{"properties":{"a":2,"b":1},"required":["a"],"type":"object"}"#)
        let dictionary: [String: AIJSON] = ["m": 1, "c": 2, "x": 3]
        #expect(AIJSON.object(dictionary).keys == ["c", "m", "x"])
    }

    @Test func stringsAreEscapedBothWays() throws {
        let original = "Line \"one\"\nTab\there \\ slash / é 🍎 \u{01}"
        let encoded = AIJSON.string(original).jsonString
        #expect(encoded == #""Line \"one\"\nTab\there \\ slash / é 🍎 \u0001""#)
        #expect(try AIJSON.parse(encoded) == .string(original))
        #expect(try AIJSON.parse(#""\ud83c\udf4e \u00e9 \/""#) == .string("🍎 é /"))
        #expect(try AIJSON.parse(#""\ud83c x""#) == .string("\u{FFFD} x"))
    }

    @Test func numbers() throws {
        #expect(AIJSON.number(3).jsonString == "3")
        #expect(AIJSON.number(-0.25).jsonString == "-0.25")
        #expect(AIJSON.number(1.5).jsonString == "1.5")
        #expect(try AIJSON.parse("2.50e2") == .number(250))
        #expect(try AIJSON.parse("-0") == .number(0))
        #expect(AIJSON.number(42).intValue == 42)
        #expect(AIJSON.number(4.2).intValue == nil)
        #expect(AIJSON.number(.infinity).jsonString == "null")
    }

    @Test func strictParsingRejectsBrokenJSON() {
        let broken = [
            "", "{", #"{"a":1,}"#, "[1,2", #"{a:1}"#, "01", "1.", "+1", "tru", #""unterminated"#,
            "{\"a\":\"line\nbreak\"}", #"{"a":1} trailing"#, "[1 2]", "NaN", #"{"a" 1}"#,
        ]
        for text in broken {
            #expect(throws: AIJSONError.self) { try AIJSON.parse(text) }
        }
        #expect(throws: AIJSONError.self) { try AIJSON.parse(String(repeating: "[", count: 500)) }
    }

    @Test func whitespaceAroundTheValueIsFine() throws {
        #expect(try AIJSON.parse(" \n{ \"a\" : [ 1 , 2 ] }\r\n") == .object([.init("a", [1, 2])]))
    }

    @Test func accessorsAndEdits() throws {
        let value = try AIJSON.parse(#"{"a":1,"b":"x","c":[true,{"d":null}]}"#)
        #expect(value["a"]?.intValue == 1)
        #expect(value["b"]?.stringValue == "x")
        #expect(value["c"]?[0]?.boolValue == true)
        #expect(value["c"]?[1]?["d"]?.isNull == true)
        #expect(value["missing"] == nil)
        #expect(value.setting("a", to: 2).jsonString == #"{"a":2,"b":"x","c":[true,{"d":null}]}"#)
        #expect(value.setting("z", to: "new").keys == ["a", "b", "c", "z"])
        #expect(value.removing("b").keys == ["a", "c"])
    }

    @Test func prettyPrinting() {
        let value: AIJSON = ["a": [1, 2], "b": [:]]
        #expect(value.prettyJSONString == "{\n  \"a\": [\n    1,\n    2\n  ],\n  \"b\": {}\n}")
    }

    @Test func codableRoundTrip() throws {
        let value: AIJSON = ["name": "Topfen", "grams": 250, "tags": ["dairy"], "fresh": true, "note": .null]
        let data = try JSONEncoder().encode(value)
        #expect(try JSONDecoder().decode(AIJSON.self, from: data) == value)
    }

    @Test func savedMessagesKeepTheExactBlocks() throws {
        let block = try AIJSON.parse(#"{"type":"tool_use","id":"toolu_1","name":"log","input":{"z":1,"a":[2.5]}}"#)
        let thinking = try AIJSON.parse(#"{"type":"thinking","thinking":"","signature":"c2ln"}"#)
        let message = AIMessage(role: .assistant, content: [thinking, block])
        let data = try JSONEncoder().encode([message])
        let restored = try JSONDecoder().decode([AIMessage].self, from: data)
        #expect(restored == [message])
        #expect(restored[0].json.jsonString == message.json.jsonString)
        #expect(restored[0].content[1]["input"]?.keys == ["z", "a"])
    }
}

@Suite("AI messages and tools")
struct AIMessageTests {
    @Test func messageHelpers() throws {
        let message = AIMessage(role: .assistant, content: [
            try AIJSON.parse(#"{"type":"thinking","thinking":"Checking the diary.","signature":"s"}"#),
            AIBlock.text("You ate "),
            AIBlock.text("1,850 kcal."),
            try AIJSON.parse(#"{"type":"tool_use","id":"t1","name":"read_day","input":{"date":"2026-12-21"}}"#),
        ])
        #expect(message.text == "You ate 1,850 kcal.")
        #expect(message.thinkingSummary == "Checking the diary.")
        #expect(message.toolCalls.map(\.name) == ["read_day"])
        #expect(message.toolCalls.first?.input["date"]?.stringValue == "2026-12-21")
        let results = AIMessage(role: .user, content: [AIBlock.toolResult(id: "t1", .text("ok"))])
        #expect(results.isToolResultsOnly)
        #expect(!AIMessage.user("Hi").isToolResultsOnly)
    }

    @Test func toolResultBlocks() throws {
        #expect(AIBlock.toolResult(id: "t1", .text("done")).jsonString
                == #"{"type":"tool_result","tool_use_id":"t1","content":"done"}"#)
        #expect(AIBlock.toolResult(id: "t2", .error("nope")).jsonString
                == #"{"type":"tool_result","tool_use_id":"t2","content":"nope","is_error":true}"#)
        let invalid = AIToolResult.invalidJSON(#"{"grams": 12"#)
        #expect(invalid.isError)
        #expect(invalid.text == #"{"INVALID_JSON":"{\"grams\": 12"}"#)
        #expect(try AIJSON.parse(invalid.text)["INVALID_JSON"]?.stringValue == #"{"grams": 12"#)
    }

    @Test func echoAfterAFallbackDropsTheDeclinedModelsInternals() throws {
        let content = try [
            #"{"type":"thinking","thinking":"a","signature":"s1"}"#,
            #"{"type":"text","text":"Partial "}"#,
            #"{"type":"tool_use","id":"t0","name":"x","input":{}}"#,
            #"{"type":"server_tool_use","id":"s1","name":"web_search","input":{}}"#,
            #"{"type":"web_search_tool_result","tool_use_id":"s1","content":[]}"#,
            #"{"type":"server_tool_use","id":"s2","name":"web_search","input":{}}"#,
            #"{"type":"mystery","x":1}"#,
            #"{"type":"fallback","from":{"model":"model-a"},"to":{"model":"model-b"}}"#,
            #"{"type":"thinking","thinking":"b","signature":"s2"}"#,
            #"{"type":"text","text":"answer"}"#,
            #"{"type":"tool_use","id":"t1","name":"y","input":{}}"#,
        ].map(AIJSON.parse)
        let echoed = AIBlock.echoContent(content)
        #expect(echoed.map { $0.blockType ?? "" } == [
            "text", "server_tool_use", "web_search_tool_result", "fallback", "thinking", "text", "tool_use",
        ])
        #expect(echoed[4]["signature"]?.stringValue == "s2")
    }

    @Test func echoWithoutFallbackIsUnchangedExceptEmptyText() throws {
        let content = try [
            #"{"type":"thinking","thinking":"","signature":"s"}"#,
            #"{"type":"text","text":""}"#,
            #"{"type":"redacted_thinking","data":"abc"}"#,
            #"{"type":"text","text":"Hi"}"#,
        ].map(AIJSON.parse)
        #expect(AIBlock.echoContent(content) == [content[0], content[2], content[3]])
    }

    static let mealSchema: AIJSON = [
        "type": "object",
        "properties": [
            "date": ["type": "string", "minLength": 10],
            "meal": ["type": "string", "enum": ["breakfast", "lunch", "dinner", "snack"]],
            "items": [
                "type": "array", "minItems": 1,
                "items": [
                    "type": "object",
                    "properties": ["name": ["type": "string"], "grams": ["type": "number", "minimum": 0]],
                    "required": ["name", "grams"],
                    "additionalProperties": false,
                ],
            ],
            "servings": ["type": "integer"],
            "note": ["type": ["string", "null"]],
        ],
        "required": ["date", "items"],
    ]

    @Test func schemaCheckAcceptsValidInput() throws {
        let input = try AIJSON.parse(#"{"date":"2026-12-22","meal":"lunch","items":[{"name":"Semmel","grams":50}],"servings":2,"note":null}"#)
        #expect(AISchemaCheck.problems(in: input, schema: Self.mealSchema).isEmpty)
    }

    @Test func schemaCheckNamesEveryProblem() throws {
        let input = try AIJSON.parse(#"{"meal":"brunch","items":[{"name":"Semmel","grams":"50","extra":1},{"grams":-1}],"servings":1.5}"#)
        let problems = AISchemaCheck.problems(in: input, schema: Self.mealSchema)
        #expect(problems.contains("input.date: missing"))
        #expect(problems.contains { $0.hasPrefix("input.meal: must be one of") })
        #expect(problems.contains("input.items[0].grams: expected number, got string"))
        #expect(problems.contains("input.items[0].extra: not allowed"))
        #expect(problems.contains("input.items[1].name: missing"))
        #expect(problems.contains("input.items[1].grams: must be at least 0"))
        #expect(problems.contains("input.servings: expected integer, got number"))
        #expect(AISchemaCheck.problems(in: "text", schema: Self.mealSchema) == ["input: expected object, got string"])
    }

    @Test func toolboxValidatesBeforeRunning() async {
        let counter = Counter()
        let tool = AIFunctionTool(name: "log_meal", description: "Call this to propose a meal.",
                                  inputSchema: Self.mealSchema) { _ in
            counter.increment()
            return .text("proposed")
        }
        let toolbox = AIToolList([tool])
        let good = AIToolCall(id: "1", name: "log_meal", input: ["date": "2026-12-22", "items": [["name": "Apfel", "grams": 150]]])
        #expect(await toolbox.execute(good) == .text("proposed"))
        let bad = AIToolCall(id: "2", name: "log_meal", input: ["items": []])
        let badResult = await toolbox.execute(bad)
        #expect(badResult.isError && badResult.text.contains("INVALID_INPUT"))
        let unparsed = AIToolCall(id: "3", name: "log_meal", input: .emptyObject, unparsedInput: "{\"date\":")
        #expect(await toolbox.execute(unparsed) == .invalidJSON("{\"date\":"))
        let unknown = await toolbox.execute(AIToolCall(id: "4", name: "delete_everything", input: .emptyObject))
        #expect(unknown.isError)
        #expect(counter.value == 1)
        #expect(toolbox.specs.first?.json(eagerInputStreaming: true)["eager_input_streaming"] == .bool(true))
    }
}

/// Thread-safe counter for tool runs.
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}
