import Foundation

// Tools are how the model reads the app's data and proposes changes. The app supplies them; the
// kit validates each call's input against the tool's schema, runs the calls of one turn (in
// parallel where the tool allows it) and sends all results back in one message.
//
// Rule for every app: tools that would change data only *propose* – they return at once with a
// short summary for the model and hand the proposal to the app, which shows a preview the person
// confirms later. The kit never waits for a person inside the loop.

/// One tool call from the model.
public struct AIToolCall: Sendable, Hashable, Identifiable {
    /// The API's `tool_use` id; the result must name it.
    public var id: String
    public var name: String
    /// The parsed input object (`{}` when the input couldn't be parsed).
    public var input: AIJSON
    /// The raw input text when it wasn't valid JSON (the call then doesn't run).
    public var unparsedInput: String?

    public init(id: String, name: String, input: AIJSON, unparsedInput: String? = nil) {
        self.id = id
        self.name = name
        self.input = input
        self.unparsedInput = unparsedInput
    }

    /// A `tool_use` block → a call; nil for other blocks.
    public init?(block: AIJSON) {
        guard block.blockType == "tool_use", let id = block["id"]?.stringValue,
              let name = block["name"]?.stringValue else { return nil }
        self.init(id: id, name: name, input: block["input"] ?? .emptyObject)
    }
}

/// What a tool answers.
public struct AIToolResult: Sendable, Hashable {
    public enum Content: Sendable, Hashable {
        case text(String)
        /// Content blocks (text, image).
        case blocks([AIJSON])
    }

    public var content: Content
    /// The call failed; the model reads the text and can try again differently.
    public var isError: Bool

    public init(content: Content, isError: Bool = false) {
        self.content = content
        self.isError = isError
    }

    public static func text(_ text: String) -> AIToolResult {
        AIToolResult(content: .text(text))
    }

    /// A JSON answer (compact; models read it well).
    public static func json(_ value: AIJSON) -> AIToolResult {
        AIToolResult(content: .text(value.jsonString))
    }

    /// A failure the model should see, in plain words.
    public static func error(_ message: String) -> AIToolResult {
        AIToolResult(content: .text(message), isError: true)
    }

    /// The input wasn't valid JSON: `{"INVALID_JSON": "<what arrived>"}`.
    public static func invalidJSON(_ raw: String) -> AIToolResult {
        AIToolResult(content: .text(AIJSON.object([.init("INVALID_JSON", .string(raw))]).jsonString), isError: true)
    }

    /// The input didn't match the schema: `{"INVALID_INPUT": "<problems>"}`.
    public static func invalidInput(_ problems: [String]) -> AIToolResult {
        let text = problems.joined(separator: "; ")
        return AIToolResult(content: .text(AIJSON.object([.init("INVALID_INPUT", .string(text))]).jsonString), isError: true)
    }

    /// The text of the result (blocks joined).
    public var text: String {
        switch content {
        case .text(let text): text
        case .blocks(let blocks): blocks.compactMap { $0["text"]?.stringValue }.joined(separator: "\n")
        }
    }
}

/// A tool the model can call.
public protocol AITool: Sendable {
    /// `snake_case`, unique in the toolbox.
    var name: String { get }
    /// Say *when* to call it ("Call this when the person asks about …"), then what it returns.
    var description: String { get }
    /// JSON Schema of the input object.
    var inputSchema: AIJSON { get }
    /// True when calls may run at the same time as other calls of the same turn (lookups).
    /// Proposals that the app collects in order should say false.
    var runsConcurrently: Bool { get }
    /// Runs one call whose input already passed the schema check. Never throws: failures are
    /// `AIToolResult.error`.
    func run(_ call: AIToolCall) async -> AIToolResult
}

public extension AITool {
    var runsConcurrently: Bool { true }

    var spec: AIToolSpec { AIToolSpec(name: name, description: description, inputSchema: inputSchema) }
}

/// The app's tools. Keep the order fixed for a conversation: the tool list is part of the cached
/// prompt prefix.
public protocol AIToolbox: Sendable {
    var tools: [any AITool] { get }
}

public extension AIToolbox {
    func tool(named name: String) -> (any AITool)? {
        tools.first { $0.name == name }
    }

    var specs: [AIToolSpec] { tools.map(\.spec) }

    /// Checks and runs one call: unknown tool, unparseable or invalid input → an error result the
    /// model can learn from; otherwise the tool's own answer.
    func execute(_ call: AIToolCall) async -> AIToolResult {
        guard let tool = tool(named: call.name) else {
            return .error("There is no tool named \(call.name).")
        }
        if let raw = call.unparsedInput { return .invalidJSON(raw) }
        let problems = AISchemaCheck.problems(in: call.input, schema: tool.inputSchema)
        guard problems.isEmpty else { return .invalidInput(problems) }
        return await tool.run(call)
    }
}

/// A toolbox from a list.
public struct AIToolList: AIToolbox {
    public let tools: [any AITool]

    public init(_ tools: [any AITool]) {
        self.tools = tools
    }
}

/// A tool from a closure.
public struct AIFunctionTool: AITool {
    public let name: String
    public let description: String
    public let inputSchema: AIJSON
    public let runsConcurrently: Bool
    private let body: @Sendable (AIToolCall) async -> AIToolResult

    public init(name: String, description: String, inputSchema: AIJSON, runsConcurrently: Bool = true,
                run: @escaping @Sendable (AIToolCall) async -> AIToolResult) {
        self.name = name
        self.description = description
        self.inputSchema = inputSchema
        self.runsConcurrently = runsConcurrently
        body = run
    }

    public func run(_ call: AIToolCall) async -> AIToolResult {
        await body(call)
    }
}

// MARK: - Schema check

/// Checks a tool input against the subset of JSON Schema tools use: `type` (one or a list),
/// `properties`, `required`, `additionalProperties: false`, `items`, `enum`, `minimum`,
/// `maximum`, `minItems`, `maxItems`, `minLength`, `maxLength`. Unknown keywords are ignored.
public enum AISchemaCheck {
    /// Plain-language problems, e.g. `input.meals[1].grams: expected a number`; empty when valid.
    public static func problems(in value: AIJSON, schema: AIJSON, path: String = "input") -> [String] {
        var found: [String] = []
        check(value, schema, path, &found)
        return found
    }

    private static func typeName(_ value: AIJSON) -> String {
        switch value {
        case .null: "null"
        case .bool: "boolean"
        case .number: value.intValue != nil ? "integer" : "number"
        case .string: "string"
        case .array: "array"
        case .object: "object"
        }
    }

    private static func matches(_ value: AIJSON, type: String) -> Bool {
        let actual = typeName(value)
        switch type {
        case "number": return actual == "number" || actual == "integer"
        default: return actual == type
        }
    }

    private static func check(_ value: AIJSON, _ schema: AIJSON, _ path: String, _ found: inout [String]) {
        guard schema.isObject else { return }
        var allowedTypes: [String] = []
        if let type = schema["type"]?.stringValue { allowedTypes = [type] }
        if let types = schema["type"]?.arrayValue { allowedTypes = types.compactMap(\.stringValue) }
        if !allowedTypes.isEmpty, !allowedTypes.contains(where: { matches(value, type: $0) }) {
            found.append("\(path): expected \(allowedTypes.joined(separator: " or ")), got \(typeName(value))")
            return
        }
        if let options = schema["enum"]?.arrayValue, !options.contains(value) {
            let list = options.map(\.jsonString).joined(separator: ", ")
            found.append("\(path): must be one of \(list)")
        }
        switch value {
        case .number(let number):
            if let minimum = schema["minimum"]?.doubleValue, number < minimum {
                found.append("\(path): must be at least \(AIJSON.number(minimum).jsonString)")
            }
            if let maximum = schema["maximum"]?.doubleValue, number > maximum {
                found.append("\(path): must be at most \(AIJSON.number(maximum).jsonString)")
            }
        case .string(let text):
            if let minLength = schema["minLength"]?.intValue, text.count < minLength {
                found.append("\(path): must have at least \(minLength) characters")
            }
            if let maxLength = schema["maxLength"]?.intValue, text.count > maxLength {
                found.append("\(path): must have at most \(maxLength) characters")
            }
        case .array(let items):
            if let minItems = schema["minItems"]?.intValue, items.count < minItems {
                found.append("\(path): needs at least \(minItems) items")
            }
            if let maxItems = schema["maxItems"]?.intValue, items.count > maxItems {
                found.append("\(path): allows at most \(maxItems) items")
            }
            if let itemSchema = schema["items"], itemSchema.isObject {
                for (index, item) in items.enumerated() {
                    check(item, itemSchema, "\(path)[\(index)]", &found)
                }
            }
        case .object(let members):
            let properties = schema["properties"]?.members ?? []
            for required in schema["required"]?.arrayValue?.compactMap(\.stringValue) ?? []
            where !members.contains(where: { $0.key == required }) {
                found.append("\(path).\(required): missing")
            }
            let known = Set(properties.map(\.key))
            for member in members {
                if let propertySchema = properties.last(where: { $0.key == member.key })?.value {
                    check(member.value, propertySchema, "\(path).\(member.key)", &found)
                } else if schema["additionalProperties"] == .bool(false), !known.contains(member.key) {
                    found.append("\(path).\(member.key): not allowed")
                } else if let extra = schema["additionalProperties"], extra.isObject {
                    check(member.value, extra, "\(path).\(member.key)", &found)
                }
            }
        default:
            break
        }
    }
}
