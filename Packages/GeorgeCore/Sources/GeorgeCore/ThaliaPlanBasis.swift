import Foundation
import BinisoftKitCore

// Thalia's Planbasis on this device (George 2.0, owner decision 2026-12-24: "Ziel Basis" is Thalia's Planbasis).
//
// Thalia writes the live Planbasis sections to `<group>/Thalia/exchange/planbasis.json` (exchange format v1):
//
//   {"v":1,"source":"thalia","generatedAt":"2026-12-24T09:00:00+01:00","entries":[
//    {"id":"…","title":"Sport","text":"- Dreimal pro Woche Bewegung, je mindestens 30 Minuten.","kind":"regel",
//     "from":null,"to":null,"order":0,"modifiedAt":"2026-12-20T18:00:00+01:00"}]}
//
// George reads it tolerantly: unknown fields are ignored, a missing `v` is 1, a missing `entries` is an empty list,
// a bad entry is skipped with a plain English reason and the rest still count. Every name starts with
// `ThaliaPlanBasis`, so nothing clashes with Thalia's own `PlanBasisFile` once George copies it verbatim.
//
// The Planbasis is the owner's own text. It stays on this device; George AI sees it only behind its Thalia switch.

/// Constants and the reader of Thalia's `planbasis.json`.
public enum ThaliaPlanBasis {
    /// Thalia's folder in the App Group.
    public static let folderName = "Thalia"
    public static let fileName = "planbasis.json"
    /// "thalia"
    public static let source = BinisoftExchange.sourceID(folderName)
    /// The format version George reads.
    public static let version = 1
    /// Larger files are skipped unread, as with the other exchange files.
    public static let maxFileSize = 256 * 1024

    /// `<group>/Thalia`
    public static func appFolder(groupFolder: URL) -> URL {
        groupFolder.appendingPathComponent(folderName, isDirectory: true)
    }

    /// `<group>/Thalia/exchange/planbasis.json`
    public static func fileURL(groupFolder: URL) -> URL {
        BinisoftExchange.exchangeFolder(appFolder: appFolder(groupFolder: groupFolder)).appendingPathComponent(fileName)
    }

    /// Reads a file's bytes. Bad entries are skipped (see `ThaliaPlanBasisFile.skipped`); only a file that isn't a
    /// Planbasis at all fails.
    public static func read(_ data: Data) -> Result<ThaliaPlanBasisFile, ThaliaPlanBasisError> {
        guard !data.isEmpty else { return .failure(.empty) }
        guard data.count <= maxFileSize else { return .failure(.tooLarge) }
        guard let json = try? AIJSON.parse(data) else { return .failure(.notJSON) }
        guard json.isObject else { return .failure(.notAnObject) }

        var version = 1
        if let raw = json["v"], !raw.isNull {
            guard let number = raw.doubleValue else { return .failure(.wrongType("v")) }
            guard number.isFinite, number == number.rounded(), number >= 1 else { return .failure(.unsupportedVersion(Format.number(number))) }
            guard number <= Double(self.version) else { return .failure(.newerVersion(Int(number))) }
            version = Int(number)
        }
        var source = self.source
        if let raw = json["source"], !raw.isNull {
            guard let text = raw.stringValue else { return .failure(.wrongType("source")) }
            guard BinisoftExchange.matches(folder: folderName, source: text) else { return .failure(.wrongSource(text)) }
            source = text
        }
        let generatedAt = json["generatedAt"]?.stringValue.flatMap(ExchangeDate.parse)
        var items: [AIJSON] = []
        if let raw = json["entries"], !raw.isNull {
            guard let array = raw.arrayValue else { return .failure(.wrongType("entries")) }
            items = array
        }

        var entries: [(entry: ThaliaPlanBasisEntry, index: Int)] = []
        var skipped: [String] = []
        var ids = Set<String>()
        for (index, item) in items.enumerated() {
            let label = "Section \(index + 1)"
            switch ThaliaPlanBasisEntry.parse(item, index: index) {
            case .success(let entry):
                guard ids.insert(entry.id).inserted else {
                    skipped.append("\(label): The id \u{201C}\(entry.id)\u{201D} appears twice; the first one counts.")
                    continue
                }
                entries.append((entry, index))
            case .failure(.deleted):
                continue
            case .failure(let problem):
                skipped.append("\(label): \(problem.englishReason)")
            }
        }
        let sorted = entries.sorted { $0.entry.order != $1.entry.order ? $0.entry.order < $1.entry.order : $0.index < $1.index }
        return .success(ThaliaPlanBasisFile(version: version, source: source, generatedAt: generatedAt,
                                            entries: sorted.map(\.entry), skipped: skipped))
    }

    /// Reads `<group>/Thalia/exchange/planbasis.json` on this device. No file is "not shared" (Thalia doesn't share
    /// its Planbasis yet), never a problem.
    public static func read(groupFolder: URL) -> ThaliaPlanBasisRead {
        let manager = FileManager.default
        var result = ThaliaPlanBasisRead()
        var isFolder: ObjCBool = false
        result.hasThalia = manager.fileExists(atPath: appFolder(groupFolder: groupFolder).path, isDirectory: &isFolder) && isFolder.boolValue
        let url = fileURL(groupFolder: groupFolder)
        guard manager.fileExists(atPath: url.path) else { return result }
        guard (NinaNutrition.fileSize(url) ?? 0) <= maxFileSize else {
            result.state = .unreadable
            result.problems = ["\(fileName): \(ThaliaPlanBasisError.tooLarge.englishReason)"]
            return result
        }
        guard let data = try? Data(contentsOf: url) else {
            result.state = .unreadable
            result.problems = ["\(fileName): The file couldn't be opened."]
            return result
        }
        return read(data: data)
    }

    /// The same as `read(groupFolder:)` for bytes already read (tests, demo).
    public static func read(data: Data) -> ThaliaPlanBasisRead {
        var result = ThaliaPlanBasisRead(hasThalia: true)
        switch read(data) {
        case .success(let file):
            result.state = .shared
            result.file = file
            result.problems = file.skipped.map { "\(fileName): \($0)" }
        case .failure(let error):
            result.state = .unreadable
            result.problems = ["\(fileName): \(error.englishReason)"]
        }
        return result
    }
}

/// One live Planbasis section.
public struct ThaliaPlanBasisEntry: Equatable, Hashable, Sendable, Identifiable {
    /// Thalia's `PlanBasisEntry.Kind` raw values.
    public enum Kind: String, CaseIterable, Sendable {
        case regel, termin, progression, hinweis

        /// For George's English screens.
        public var label: String {
            switch self {
            case .regel: return "Rule"
            case .termin: return "Date"
            case .progression: return "Progression"
            case .hinweis: return "Note"
            }
        }
    }

    public var id: String
    public var title: String
    public var text: String
    /// As written ("regel"); "" when missing. `kind` is nil for a kind a newer Thalia added.
    public var kindRaw: String
    public var kind: Kind?
    /// "2026-12-01" or nil (no start).
    public var from: String?
    /// "2027-03-31" or nil (no end).
    public var to: String?
    public var order: Int
    public var modifiedAt: Date?

    public init(id: String, title: String = "", text: String = "", kind: String = "", from: String? = nil, to: String? = nil,
                order: Int = 0, modifiedAt: Date? = nil) {
        self.id = id
        self.title = title
        self.text = text
        kindRaw = kind
        self.kind = Kind(rawValue: kind.lowercased())
        self.from = from
        self.to = to
        self.order = order
        self.modifiedAt = modifiedAt
    }

    /// Whether the section applies on `day` ("2026-12-24"): from and to are inclusive, a missing one is open.
    public func isActive(on day: String) -> Bool {
        if let from, day < from { return false }
        if let to, day > to { return false }
        return true
    }

    /// The title, or the text's first line when there is no title.
    public var heading: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        return line.trimmingCharacters(in: CharacterSet(charactersIn: "-•* ").union(.whitespaces))
    }

    /// The day the section started: `from`, else the day it was last changed (in `timeZone`).
    public func startDay(timeZone: TimeZone = .current) -> String? {
        from ?? modifiedAt.map { ExchangeDate.day($0, timeZone: timeZone) }
    }

    enum Problem: Error, Equatable {
        case notAnObject
        case noContent
        case wrongType(String)
        case badDay(String, String)
        case endBeforeStart
        case deleted

        var englishReason: String {
            switch self {
            case .notAnObject: return "Not a JSON object."
            case .noContent: return "It has neither a title nor a text."
            case .wrongType(let name): return "The field \u{201C}\(name)\u{201D} has the wrong type."
            case .badDay(let name, let value): return "\u{201C}\(value)\u{201D} in \u{201C}\(name)\u{201D} isn't a day (expected YYYY-MM-DD)."
            case .endBeforeStart: return "It ends before it starts."
            case .deleted: return "It was deleted."
            }
        }
    }

    static func parse(_ json: AIJSON, index: Int) -> Result<ThaliaPlanBasisEntry, Problem> {
        guard json.isObject else { return .failure(.notAnObject) }
        if let deleted = json["deleted"]?.boolValue, deleted { return .failure(.deleted) }
        if let deletedAt = json["deletedAt"], !deletedAt.isNull { return .failure(.deleted) }

        func text(_ name: String) -> Result<String?, Problem> {
            guard let raw = json[name], !raw.isNull else { return .success(nil) }
            guard let value = raw.stringValue else { return .failure(.wrongType(name)) }
            return .success(value)
        }
        func day(_ name: String) -> Result<String?, Problem> {
            switch text(name) {
            case .failure(let problem): return .failure(problem)
            case .success(nil): return .success(nil)
            case .success(let value?):
                let trimmed = value.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { return .success(nil) }
                guard BinisoftExchange.isDay(trimmed) else { return .failure(.badDay(name, value)) }
                return .success(trimmed)
            }
        }

        let title: String
        let body: String
        let kind: String
        let from: String?
        let to: String?
        switch text("title") { case .success(let value): title = value ?? ""; case .failure(let problem): return .failure(problem) }
        switch text("text") { case .success(let value): body = value ?? ""; case .failure(let problem): return .failure(problem) }
        switch text("kind") {
        case .success(let value): kind = (value ?? "").trimmingCharacters(in: .whitespaces)
        case .failure(let problem): return .failure(problem)
        }
        switch day("from") { case .success(let value): from = value; case .failure(let problem): return .failure(problem) }
        switch day("to") { case .success(let value): to = value; case .failure(let problem): return .failure(problem) }
        guard !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .failure(.noContent) }
        if let from, let to, to < from { return .failure(.endBeforeStart) }

        var id = "section-\(index + 1)"
        if let raw = json["id"], !raw.isNull {
            if let value = raw.stringValue, !value.trimmingCharacters(in: .whitespaces).isEmpty {
                id = value
            } else if let number = raw.doubleValue, number.isFinite {
                id = Format.number(number)
            } else if raw.stringValue == nil {
                return .failure(.wrongType("id"))
            }
        }
        var order = index
        if let number = json["order"]?.doubleValue, number.isFinite, abs(number) < 1e9 { order = Int(number.rounded()) }
        let modifiedAt = json["modifiedAt"]?.stringValue.flatMap(ExchangeDate.parse)
        return .success(ThaliaPlanBasisEntry(id: id, title: title, text: body, kind: kind, from: from, to: to, order: order,
                                             modifiedAt: modifiedAt))
    }
}

/// A read Planbasis: its live sections in Thalia's order.
public struct ThaliaPlanBasisFile: Equatable, Sendable {
    public var version: Int
    public var source: String
    public var generatedAt: Date?
    /// Live sections, sorted by `order` (then as written).
    public var entries: [ThaliaPlanBasisEntry]
    /// Sections that were skipped, with the reason ("Section 3: It has neither a title nor a text.").
    public var skipped: [String]

    public init(version: Int = ThaliaPlanBasis.version, source: String = ThaliaPlanBasis.source, generatedAt: Date? = nil,
                entries: [ThaliaPlanBasisEntry], skipped: [String] = []) {
        self.version = version
        self.source = source
        self.generatedAt = generatedAt
        self.entries = entries
        self.skipped = skipped
    }

    /// The sections that apply on `day` ("2026-12-24").
    public func active(on day: String) -> [ThaliaPlanBasisEntry] {
        entries.filter { $0.isActive(on: day) }
    }
}

/// Why `planbasis.json` couldn't be read at all.
public enum ThaliaPlanBasisError: Error, Equatable, Sendable {
    case empty
    case tooLarge
    case notJSON
    case notAnObject
    case wrongType(String)
    /// Written by a newer Thalia than this George reads.
    case newerVersion(Int)
    case unsupportedVersion(String)
    case wrongSource(String)

    public var englishReason: String {
        switch self {
        case .empty: return "The file is empty."
        case .tooLarge: return "The file is too large."
        case .notJSON: return "The file isn't readable JSON."
        case .notAnObject: return "The file doesn't hold a JSON object."
        case .wrongType(let name): return "The field \u{201C}\(name)\u{201D} has the wrong type."
        case .newerVersion(let v): return "A newer Thalia wrote it (format \(v)). Update George to read it."
        case .unsupportedVersion(let v): return "Format version \(v) isn't supported."
        case .wrongSource(let source): return "The source \u{201C}\(source)\u{201D} isn't Thalia."
        }
    }
}

/// What a read of Thalia's Planbasis on this device found.
public struct ThaliaPlanBasisRead: Equatable, Sendable {
    public enum State: String, Equatable, Sendable {
        /// No file: Thalia doesn't share its Planbasis (yet) on this device.
        case notShared
        /// Read; `file` holds it.
        case shared
        /// There is a file, but it couldn't be read (`problems` says why).
        case unreadable
    }

    public var state: State
    public var file: ThaliaPlanBasisFile?
    /// For Settings, in plain English.
    public var problems: [String]
    /// `<group>/Thalia` exists: Thalia was set up on this device.
    public var hasThalia: Bool

    public init(state: State = .notShared, file: ThaliaPlanBasisFile? = nil, problems: [String] = [], hasThalia: Bool = false) {
        self.state = state
        self.file = file
        self.problems = problems
        self.hasThalia = hasThalia
    }

    /// What George shows when there is nothing to use.
    public static let notSharedLine = "Thalia doesn't share your Planbasis yet."
}
