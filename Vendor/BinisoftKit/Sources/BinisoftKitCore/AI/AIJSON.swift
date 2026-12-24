import Foundation

// BinisoftAI keeps every content block of a conversation as raw JSON: thinking blocks (with their
// signatures), tool calls and anything the API adds later must go back to the API exactly as they
// came. AIJSON is that raw form – a small JSON value with its own strict parser and a
// deterministic writer:
//
// - Objects keep their member order. Objects parsed from the API keep the order they arrived in;
//   objects built in code (dictionary literals, `AIJSON.object(_:)`) are sorted by key. Either way
//   the same value always encodes to the same bytes, so cached prompt prefixes stay identical.
// - The parser is strict (RFC 8259): a tool input that isn't complete, valid JSON is reported, not
//   silently repaired.

/// A JSON value: null, bool, number, string, array or object.
public enum AIJSON: Sendable, Hashable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([AIJSON])
    /// Members in order (see the note at the top of the file).
    case object([Member])

    /// One `"key": value` pair of an object.
    public struct Member: Sendable, Hashable {
        public var key: String
        public var value: AIJSON

        public init(_ key: String, _ value: AIJSON) {
            self.key = key
            self.value = value
        }
    }

    /// An object with its keys sorted, so it always encodes the same way.
    public static func object(_ dictionary: [String: AIJSON]) -> AIJSON {
        .object(dictionary.keys.sorted().map { Member($0, dictionary[$0] ?? .null) })
    }

    /// An empty object, `{}`.
    public static let emptyObject = AIJSON.object([Member]())
}

// MARK: - Reading values

public extension AIJSON {
    /// The value of `key` in an object (the last one if a key repeats); nil for other values.
    subscript(key: String) -> AIJSON? {
        guard case .object(let members) = self else { return nil }
        return members.last(where: { $0.key == key })?.value
    }

    /// The element at `index` of an array; nil when out of range or not an array.
    subscript(index: Int) -> AIJSON? {
        guard case .array(let items) = self, items.indices.contains(index) else { return nil }
        return items[index]
    }

    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var doubleValue: Double? {
        if case .number(let value) = self { return value }
        return nil
    }

    /// The number as an Int when it is a whole number in range.
    var intValue: Int? {
        guard case .number(let value) = self, value.rounded() == value,
              value >= -9_007_199_254_740_992, value <= 9_007_199_254_740_992 else { return nil }
        return Int(value)
    }

    var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    var arrayValue: [AIJSON]? {
        if case .array(let value) = self { return value }
        return nil
    }

    var members: [Member]? {
        if case .object(let value) = self { return value }
        return nil
    }

    var isNull: Bool { self == .null }
    var isObject: Bool { members != nil }

    /// The object's keys in order.
    var keys: [String] { members?.map(\.key) ?? [] }

    /// A content block's `type` ("text", "thinking", "tool_use" …).
    var blockType: String? { self["type"]?.stringValue }

    /// This object with `key` set to `value`: replaced in place when present, appended otherwise.
    func setting(_ key: String, to value: AIJSON) -> AIJSON {
        guard case .object(var members) = self else { return self }
        if let index = members.lastIndex(where: { $0.key == key }) {
            members[index].value = value
        } else {
            members.append(Member(key, value))
        }
        return .object(members)
    }

    /// This object without `key`.
    func removing(_ key: String) -> AIJSON {
        guard case .object(let members) = self else { return self }
        return .object(members.filter { $0.key != key })
    }
}

// MARK: - Literals

extension AIJSON: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral,
                  ExpressibleByBooleanLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
    public init(integerLiteral value: Int) { self = .number(Double(value)) }
    public init(floatLiteral value: Double) { self = .number(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(arrayLiteral elements: AIJSON...) { self = .array(elements) }

    public typealias Key = String
    public typealias Value = AIJSON
    public typealias ArrayLiteralElement = AIJSON

    /// Keys are sorted; a repeated key keeps its last value.
    public init(dictionaryLiteral elements: (String, AIJSON)...) {
        var dictionary: [String: AIJSON] = [:]
        for (key, value) in elements { dictionary[key] = value }
        self = .object(dictionary)
    }
}

// MARK: - Writing

public extension AIJSON {
    /// Compact JSON text. Deterministic: members in stored order, no added whitespace, non-ASCII
    /// characters as UTF-8, whole numbers without a decimal point.
    var jsonString: String {
        var output = ""
        write(into: &output, indent: nil, level: 0)
        return output
    }

    /// JSON text with two-space indentation (for logs and previews).
    var prettyJSONString: String {
        var output = ""
        write(into: &output, indent: "  ", level: 0)
        return output
    }

    var jsonData: Data { Data(jsonString.utf8) }

    private func write(into output: inout String, indent: String?, level: Int) {
        switch self {
        case .null:
            output += "null"
        case .bool(let value):
            output += value ? "true" : "false"
        case .number(let value):
            output += AIJSON.format(value)
        case .string(let value):
            AIJSON.writeString(value, into: &output)
        case .array(let items):
            if items.isEmpty { output += "[]"; return }
            output += "["
            for (offset, item) in items.enumerated() {
                if offset > 0 { output += "," }
                if let indent { output += "\n" + String(repeating: indent, count: level + 1) }
                item.write(into: &output, indent: indent, level: level + 1)
            }
            if let indent { output += "\n" + String(repeating: indent, count: level) }
            output += "]"
        case .object(let members):
            if members.isEmpty { output += "{}"; return }
            output += "{"
            for (offset, member) in members.enumerated() {
                if offset > 0 { output += "," }
                if let indent { output += "\n" + String(repeating: indent, count: level + 1) }
                AIJSON.writeString(member.key, into: &output)
                output += indent == nil ? ":" : ": "
                member.value.write(into: &output, indent: indent, level: level + 1)
            }
            if let indent { output += "\n" + String(repeating: indent, count: level) }
            output += "}"
        }
    }

    private static func format(_ value: Double) -> String {
        guard value.isFinite else { return "null" }
        if value.rounded() == value, abs(value) <= 9_007_199_254_740_992 {
            return String(Int64(value))
        }
        return "\(value)"
    }

    private static func writeString(_ value: String, into output: inout String) {
        output += "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\"": output += "\\\""
            case "\\": output += "\\\\"
            case "\n": output += "\\n"
            case "\r": output += "\\r"
            case "\t": output += "\\t"
            case "\u{08}": output += "\\b"
            case "\u{0C}": output += "\\f"
            default:
                if scalar.value < 0x20 {
                    let hex = String(scalar.value, radix: 16)
                    output += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                } else {
                    output.unicodeScalars.append(scalar)
                }
            }
        }
        output += "\""
    }
}

// MARK: - Parsing

/// Why a text isn't valid JSON.
public struct AIJSONError: Error, Equatable, Sendable, CustomStringConvertible {
    /// Byte offset where parsing stopped.
    public let offset: Int
    public let reason: String

    public var description: String { "Invalid JSON at byte \(offset): \(reason)" }
}

public extension AIJSON {
    /// Parses complete, strict JSON (whitespace around the value is allowed, nothing else).
    static func parse(_ text: String) throws -> AIJSON {
        try parse(Data(text.utf8))
    }

    static func parse(_ data: Data) throws -> AIJSON {
        var parser = AIJSONParser(bytes: [UInt8](data))
        return try parser.parseDocument()
    }
}

private struct AIJSONParser {
    let bytes: [UInt8]
    var index = 0
    var depth = 0

    static let maxDepth = 200

    // ASCII bytes used below.
    static let quote: UInt8 = 0x22, backslash: UInt8 = 0x5C, slash: UInt8 = 0x2F
    static let openBrace: UInt8 = 0x7B, closeBrace: UInt8 = 0x7D
    static let openBracket: UInt8 = 0x5B, closeBracket: UInt8 = 0x5D
    static let comma: UInt8 = 0x2C, colon: UInt8 = 0x3A, minus: UInt8 = 0x2D, plus: UInt8 = 0x2B
    static let dot: UInt8 = 0x2E, zero: UInt8 = 0x30, nine: UInt8 = 0x39
    static let lowerE: UInt8 = 0x65, upperE: UInt8 = 0x45

    init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    mutating func parseDocument() throws -> AIJSON {
        // A UTF-8 byte order mark is not JSON; tolerate it at the very start.
        if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF { index = 3 }
        skipWhitespace()
        let value = try parseValue()
        skipWhitespace()
        guard index == bytes.count else { throw failure("unexpected text after the value") }
        return value
    }

    func failure(_ reason: String) -> AIJSONError {
        AIJSONError(offset: index, reason: reason)
    }

    mutating func skipWhitespace() {
        while index < bytes.count {
            switch bytes[index] {
            case 0x20, 0x09, 0x0A, 0x0D: index += 1
            default: return
            }
        }
    }

    mutating func parseValue() throws -> AIJSON {
        guard index < bytes.count else { throw failure("unexpected end of input") }
        let byte = bytes[index]
        switch byte {
        case Self.openBrace: return try parseObject()
        case Self.openBracket: return try parseArray()
        case Self.quote: return .string(try parseString())
        case 0x74: try expectWord("true"); return .bool(true)
        case 0x66: try expectWord("false"); return .bool(false)
        case 0x6E: try expectWord("null"); return .null
        default:
            if byte == Self.minus || (Self.zero...Self.nine).contains(byte) { return try parseNumber() }
            throw failure("unexpected character")
        }
    }

    mutating func expectWord(_ word: String) throws {
        let expected = Array(word.utf8)
        guard index + expected.count <= bytes.count,
              Array(bytes[index..<index + expected.count]) == expected else { throw failure("expected \(word)") }
        index += expected.count
    }

    mutating func enter() throws {
        depth += 1
        if depth > Self.maxDepth { throw failure("nested too deeply") }
    }

    mutating func parseObject() throws -> AIJSON {
        try enter()
        defer { depth -= 1 }
        index += 1
        var members: [AIJSON.Member] = []
        skipWhitespace()
        if index < bytes.count, bytes[index] == Self.closeBrace {
            index += 1
            return .object(members)
        }
        while true {
            skipWhitespace()
            guard index < bytes.count, bytes[index] == Self.quote else { throw failure("expected a quoted key") }
            let key = try parseString()
            skipWhitespace()
            guard index < bytes.count, bytes[index] == Self.colon else { throw failure("expected ':'") }
            index += 1
            skipWhitespace()
            let value = try parseValue()
            members.append(AIJSON.Member(key, value))
            skipWhitespace()
            guard index < bytes.count else { throw failure("unexpected end of input in an object") }
            if bytes[index] == Self.comma {
                index += 1
                continue
            }
            if bytes[index] == Self.closeBrace {
                index += 1
                return .object(members)
            }
            throw failure("expected ',' or '}'")
        }
    }

    mutating func parseArray() throws -> AIJSON {
        try enter()
        defer { depth -= 1 }
        index += 1
        var items: [AIJSON] = []
        skipWhitespace()
        if index < bytes.count, bytes[index] == Self.closeBracket {
            index += 1
            return .array(items)
        }
        while true {
            skipWhitespace()
            items.append(try parseValue())
            skipWhitespace()
            guard index < bytes.count else { throw failure("unexpected end of input in an array") }
            if bytes[index] == Self.comma {
                index += 1
                continue
            }
            if bytes[index] == Self.closeBracket {
                index += 1
                return .array(items)
            }
            throw failure("expected ',' or ']'")
        }
    }

    mutating func parseString() throws -> String {
        index += 1 // opening quote
        var buffer: [UInt8] = []
        while index < bytes.count {
            let byte = bytes[index]
            if byte == Self.quote {
                index += 1
                return String(decoding: buffer, as: UTF8.self)
            }
            if byte < 0x20 { throw failure("control character in a string") }
            if byte != Self.backslash {
                buffer.append(byte)
                index += 1
                continue
            }
            index += 1
            guard index < bytes.count else { break }
            let escaped = bytes[index]
            index += 1
            switch escaped {
            case Self.quote: buffer.append(Self.quote)
            case Self.backslash: buffer.append(Self.backslash)
            case Self.slash: buffer.append(Self.slash)
            case 0x62: buffer.append(0x08) // \b
            case 0x66: buffer.append(0x0C) // \f
            case 0x6E: buffer.append(0x0A) // \n
            case 0x72: buffer.append(0x0D) // \r
            case 0x74: buffer.append(0x09) // \t
            case 0x75: // \uXXXX
                var code = try parseHex4()
                if (0xD800...0xDBFF).contains(code) {
                    // A high surrogate needs its low half: \uDC00…\uDFFF.
                    if index + 6 <= bytes.count, bytes[index] == Self.backslash, bytes[index + 1] == 0x75 {
                        let save = index
                        index += 2
                        let low = try parseHex4()
                        if (0xDC00...0xDFFF).contains(low) {
                            code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
                        } else {
                            index = save
                            code = 0xFFFD
                        }
                    } else {
                        code = 0xFFFD
                    }
                } else if (0xDC00...0xDFFF).contains(code) {
                    code = 0xFFFD
                }
                let scalar = Unicode.Scalar(code) ?? "\u{FFFD}"
                buffer.append(contentsOf: Array(String(Character(scalar)).utf8))
            default:
                throw failure("unknown escape")
            }
        }
        throw failure("unterminated string")
    }

    mutating func parseHex4() throws -> UInt32 {
        guard index + 4 <= bytes.count else { throw failure("short \\u escape") }
        var value: UInt32 = 0
        for _ in 0..<4 {
            let byte = bytes[index]
            let digit: UInt32
            switch byte {
            case 0x30...0x39: digit = UInt32(byte - 0x30)
            case 0x41...0x46: digit = UInt32(byte - 0x41 + 10)
            case 0x61...0x66: digit = UInt32(byte - 0x61 + 10)
            default: throw failure("bad hex digit in \\u escape")
            }
            value = value * 16 + digit
            index += 1
        }
        return value
    }

    mutating func parseNumber() throws -> AIJSON {
        let start = index
        if bytes[index] == Self.minus { index += 1 }
        guard index < bytes.count, (Self.zero...Self.nine).contains(bytes[index]) else { throw failure("expected a digit") }
        if bytes[index] == Self.zero {
            index += 1
        } else {
            while index < bytes.count, (Self.zero...Self.nine).contains(bytes[index]) { index += 1 }
        }
        if index < bytes.count, bytes[index] == Self.dot {
            index += 1
            guard index < bytes.count, (Self.zero...Self.nine).contains(bytes[index]) else { throw failure("expected a digit after '.'") }
            while index < bytes.count, (Self.zero...Self.nine).contains(bytes[index]) { index += 1 }
        }
        if index < bytes.count, bytes[index] == Self.lowerE || bytes[index] == Self.upperE {
            index += 1
            if index < bytes.count, bytes[index] == Self.plus || bytes[index] == Self.minus { index += 1 }
            guard index < bytes.count, (Self.zero...Self.nine).contains(bytes[index]) else { throw failure("expected a digit in the exponent") }
            while index < bytes.count, (Self.zero...Self.nine).contains(bytes[index]) { index += 1 }
        }
        let text = String(decoding: bytes[start..<index], as: UTF8.self)
        guard let value = Double(text), value.isFinite else { throw failure("number out of range") }
        return .number(value)
    }
}

// MARK: - Codable

/// Codable as plain JSON. Decoding through `Decoder` can't see member order, so decoded objects
/// come back sorted by key; use `AIJSON.parse` when the order must survive (AIMessage does).
extension AIJSON: Codable {
    private struct MemberKey: CodingKey {
        let stringValue: String
        let intValue: Int? = nil
        init(_ string: String) { stringValue = string }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { return nil }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([AIJSON].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: AIJSON].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .null:
            var container = encoder.singleValueContainer()
            try container.encodeNil()
        case .bool(let value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        case .number(let value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        case .string(let value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        case .array(let items):
            var container = encoder.unkeyedContainer()
            for item in items { try container.encode(item) }
        case .object(let members):
            var container = encoder.container(keyedBy: MemberKey.self)
            for member in members { try container.encode(member.value, forKey: MemberKey(member.key)) }
        }
    }
}
