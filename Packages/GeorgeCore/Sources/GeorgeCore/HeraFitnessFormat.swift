import Foundation

// George → Hera: the fitness file, format v1.
//
// Reference code for George and Hera: Hera copies this file verbatim. Foundation only – no types of either
// app in here, and every helper carries the `HeraFitness` prefix, so it sits next to copies of
// ExchangeFormat.swift and HeraSleepFormat.swift without clashing. Test file:
// Packages/GeorgeCore/Tests/GeorgeCoreTests/Fixtures/hera/fitness.json.
//
// The way: the shared App Group `group.at.binisoft.shared`. George writes one rolling file per device into
// its own folder, deliberately outside `George/exchange/` (Thalia never sees it):
//
//     <group>/George/hera/fitness.json   written anew whenever George's fitness score changes, atomically
//                                        (temp + rename), only when the content changed – else once a day as
//                                        a heartbeat; then the Darwin notification `at.binisoft.george.hera.changed`
//
// Only while Hera's folder `<group>/Hera/` exists (Hera creates it at its first start): without it George
// writes nothing and removes a file it wrote earlier (`HeraFitness.isHeraSetUp`).
//
// The score uses Apple Health values (VO₂ max, resting heart rate, sleep, HRV, body measurements), so the
// file stays on the device: no iCloud, no CloudKit, no key-value store, no iCloud Drive, the folder is
// excluded from backup – and the reader keeps it that way (App Store guideline 5.1.3(ii)). Never written or
// read on Apple Watch. Switched off in George, the file is deleted. Deleting George doesn't delete it while
// another Binisoft app keeps the App Group: a reader treats an old `generatedAt` as stale.
//
//     {"app":"George","appVersion":"2.0.0","current":{"band":"strong","baseline":68,"change":4,"coverage":85,
//      "day":"2026-12-22","parts":{"body":70,"cardio":66,"consistency":88,"recovery":74,"strength":71},"score":72},
//      "days":[{"band":"strong","coverage":85,"day":"2026-12-22","parts":{"body":70,"cardio":66,"consistency":88,
//      "recovery":74,"strength":71},"score":72}],"generatedAt":"2026-12-22T19:05:00+01:00","goal":"fitness",
//      "scoreVersion":"gfs-1","source":"george","timeZone":"Europe/Vienna","v":1}
//
// All numbers are whole numbers: scores and parts 0–100, coverage in percent 0–100. Compact JSON, keys
// sorted, slashes not escaped. Dates: ISO 8601 with the offset, no fractions.
//
// Top level: `v` (format version; new fields come without a bump, readers ignore unknown fields; v rises
// only on an incompatible change), `source` "george", `app`, `appVersion`, `generatedAt`, `timeZone` (IANA
// zone the days were counted in), `scoreVersion` (George's formula, "gfs-1" – when it changes, every day in
// the file was computed with the new formula), `goal` (George's training goal that weights the parts:
// "muscle", "strength", "fitness" or "endurance"), `current?` (the latest day with a score; missing while
// George has too little data for one), `days` (ascending by day).
// Day: `day` ("YYYY-MM-DD"), `score` (the fitness score as George shows it – smoothed, it moves over weeks),
// `band` ("excellent" 85+, "strong" 70–84, "solid" 55–69, "building" 40–54, "gettingStarted" under 40),
// `coverage` (how much of the goal's weight had data, %; George shows no score under 50), `parts` (`cardio`,
// `strength`, `consistency`, `body`, `recovery` – each the day's own points 0–100, missing when George had
// no data for it, never 0-filled).
// Current: the fields of a day, plus `baseline?` (the person's own starting score: the mean of their first
// 28 days with a score) and `change?` (score − baseline, signed).
//
// This is a slow fitness trait, not a day state: Hera's recovery and readiness stay Hera's own and are never
// mixed into it. A day without a score = no entry: a gap means "unknown", never 0. The window is today and
// the 62 days before. The file is the whole state: what isn't in it, George no longer delivers.
//
// Reading (`HeraFitnessReader`): `v` and `source` are checked first. Then `days` must be there and be a list
// (else the file is refused); `current` may be missing. A day is skipped – the rest stays – when its day is
// missing or no calendar day, `score` or `coverage` is missing or isn't a number or lies outside 0–100
// (decimals are rounded first), a part of `parts` isn't a number or lies outside 0–100 (missing or null is
// "no data"), or `parts` isn't an object. A `band` that is missing or unknown is taken from the score.
// The reason names the day by its day when that is readable ("Tag 2026-12-21: Fitnesswert 140 liegt nicht
// zwischen 0 und 100."), else by its position ("Tag 3: Das Feld „day“ fehlt."). A `current` that can't be
// read is left out, with its reason ("Aktuell: …").

/// Constants and file helpers of the Hera fitness file.
public enum HeraFitness {
    /// The format version this file reads and writes.
    public static let version = 1
    public static let appGroup = "group.at.binisoft.shared"
    /// George's folder in the App Group.
    public static let appFolderName = "George"
    /// `<group>/George/hera` – lower case like `exchange`.
    public static let folderName = "hera"
    public static let fileName = "fitness.json"
    /// `source` of the file.
    public static let source = "george"
    /// Posted (Darwin notification center) after the file was written or removed.
    public static let changedNotification = "at.binisoft.george.hera.changed"
    /// Days older than this many days before today are left out.
    public static let keepDays = 62
    /// Hera's folder in the App Group, `<group>/Hera`. Hera creates it at its first start; George writes the
    /// file only while it exists.
    public static let heraFolderName = "Hera"

    /// `<group>/George` – `groupFolder` is the App Group's container.
    public static func appFolder(groupFolder: URL) -> URL {
        groupFolder.appendingPathComponent(appFolderName, isDirectory: true)
    }

    /// `<group>/Hera`
    public static func heraFolder(groupFolder: URL) -> URL {
        groupFolder.appendingPathComponent(heraFolderName, isDirectory: true)
    }

    /// Whether Hera is set up on this device: `<group>/Hera` exists and is a folder. It stays when Hera is
    /// deleted while another app keeps the App Group, so this says "Hera was set up", not "Hera runs".
    public static func isHeraSetUp(groupFolder: URL) -> Bool {
        var isFolder: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: heraFolder(groupFolder: groupFolder).path, isDirectory: &isFolder)
        return exists && isFolder.boolValue
    }

    /// `<app folder>/hera` – the app folder is `<group>/George`.
    public static func folder(appFolder: URL) -> URL {
        appFolder.appendingPathComponent(folderName, isDirectory: true)
    }

    /// `<app folder>/hera/fitness.json`
    public static func fileURL(appFolder: URL) -> URL {
        folder(appFolder: appFolder).appendingPathComponent(fileName)
    }

    /// JSON as the file is written: compact, keys sorted, slashes unescaped.
    public static func encode(_ file: HeraFitnessFile) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(file)
    }

    /// "2026-12-22" – a real calendar day.
    public static func isDay(_ text: String) -> Bool {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), day >= 1 else { return false }
        let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return day <= lengths[month - 1]
    }
}

/// The five bands, as written in `band`.
public enum HeraFitnessBand: String, CaseIterable, Codable, Sendable {
    case excellent, strong, solid, building, gettingStarted

    /// The band of a score: 85+, 70–84, 55–69, 40–54, under 40.
    public init(score: Int) {
        switch score {
        case 85...: self = .excellent
        case 70..<85: self = .strong
        case 55..<70: self = .solid
        case 40..<55: self = .building
        default: self = .gettingStarted
        }
    }

    /// German, as Hera shows it.
    public var title: String {
        switch self {
        case .excellent: return "Ausgezeichnet"
        case .strong: return "Stark"
        case .solid: return "Solide"
        case .building: return "Im Aufbau"
        case .gettingStarted: return "Am Anfang"
        }
    }
}

/// The whole file: George's fitness score of the last two months.
public struct HeraFitnessFile: Codable, Equatable, Sendable {
    /// The five parts, each 0–100; nil when George had no data for it.
    public struct Parts: Codable, Equatable, Sendable {
        public var cardio: Int?
        public var strength: Int?
        public var consistency: Int?
        public var body: Int?
        public var recovery: Int?

        public init(cardio: Int? = nil, strength: Int? = nil, consistency: Int? = nil, body: Int? = nil, recovery: Int? = nil) {
            self.cardio = cardio
            self.strength = strength
            self.consistency = consistency
            self.body = body
            self.recovery = recovery
        }

        /// A part that is missing or null stays nil ("no data"); one that isn't a number or lies outside
        /// 0–100 throws, so the day is skipped.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            cardio = try HeraFitnessField.part(c, .cardio)
            strength = try HeraFitnessField.part(c, .strength)
            consistency = try HeraFitnessField.part(c, .consistency)
            body = try HeraFitnessField.part(c, .body)
            recovery = try HeraFitnessField.part(c, .recovery)
        }

        enum CodingKeys: String, CodingKey { case cardio, strength, consistency, body, recovery }
    }

    /// One day with a score.
    public struct Day: Codable, Equatable, Sendable {
        /// "2026-12-22"
        public var day: String
        /// The fitness score as George shows it (smoothed), 0–100.
        public var score: Int
        /// `HeraFitnessBand` raw value.
        public var band: String
        /// Share of the goal's weight with data, %.
        public var coverage: Int
        public var parts: Parts

        public init(day: String, score: Int, band: String? = nil, coverage: Int, parts: Parts = Parts()) {
            self.day = day
            self.score = score
            self.band = band ?? HeraFitnessBand(score: score).rawValue
            self.coverage = coverage
            self.parts = parts
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard let day = HeraFitnessField.text(c, .day) else { throw HeraFitnessField.missing("day", decoder) }
            guard HeraFitness.isDay(day) else { throw HeraFitnessField.BadDay(day: day) }
            self.day = day
            guard c.contains(.score) else { throw HeraFitnessField.missing("score", decoder) }
            score = try HeraFitnessField.score(c, .score, label: "Fitnesswert")
            guard c.contains(.coverage) else { throw HeraFitnessField.missing("coverage", decoder) }
            coverage = try HeraFitnessField.score(c, .coverage, label: "Abdeckung")
            band = HeraFitnessField.band(c, .band, score: score)
            parts = try HeraFitnessField.parts(c, .parts, decoder)
        }

        enum CodingKeys: String, CodingKey { case day, score, band, coverage, parts }

        public var bandValue: HeraFitnessBand { HeraFitnessBand(rawValue: band) ?? HeraFitnessBand(score: score) }
    }

    /// The latest day with a score, with the person's baseline.
    public struct Current: Codable, Equatable, Sendable {
        public var day: String
        public var score: Int
        public var band: String
        public var coverage: Int
        /// The mean of the first 28 days with a score; nil before there is one.
        public var baseline: Int?
        /// `score − baseline`, signed; nil without a baseline.
        public var change: Int?
        public var parts: Parts

        public init(day: String, score: Int, band: String? = nil, coverage: Int, baseline: Int? = nil, change: Int? = nil,
                    parts: Parts = Parts()) {
            self.day = day
            self.score = score
            self.band = band ?? HeraFitnessBand(score: score).rawValue
            self.coverage = coverage
            self.baseline = baseline
            self.change = change
            self.parts = parts
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard let day = HeraFitnessField.text(c, .day) else { throw HeraFitnessField.missing("day", decoder) }
            guard HeraFitness.isDay(day) else { throw HeraFitnessField.BadDay(day: day) }
            self.day = day
            guard c.contains(.score) else { throw HeraFitnessField.missing("score", decoder) }
            score = try HeraFitnessField.score(c, .score, label: "Fitnesswert")
            guard c.contains(.coverage) else { throw HeraFitnessField.missing("coverage", decoder) }
            coverage = try HeraFitnessField.score(c, .coverage, label: "Abdeckung")
            band = HeraFitnessField.band(c, .band, score: score)
            baseline = try HeraFitnessField.part(c, .baseline, label: "Ausgangswert")
            change = HeraFitnessField.int(c, .change).flatMap { (-100...100).contains($0) ? $0 : nil }
            parts = try HeraFitnessField.parts(c, .parts, decoder)
        }

        enum CodingKeys: String, CodingKey { case day, score, band, coverage, baseline, change, parts }

        public var bandValue: HeraFitnessBand { HeraFitnessBand(rawValue: band) ?? HeraFitnessBand(score: score) }
    }

    public var v: Int
    /// "george"
    public var source: String
    /// The writer's display name ("George").
    public var app: String
    public var appVersion: String
    /// ISO 8601 with offset, no fractions.
    public var generatedAt: String
    /// IANA time zone the days were counted in ("Europe/Vienna").
    public var timeZone: String
    /// George's formula ("gfs-1").
    public var scoreVersion: String
    /// George's training goal ("fitness").
    public var goal: String
    public var current: Current?
    /// Ascending by day.
    public var days: [Day]

    public init(v: Int = HeraFitness.version, source: String = HeraFitness.source, app: String = "George", appVersion: String,
                generatedAt: String, timeZone: String, scoreVersion: String, goal: String, current: Current? = nil, days: [Day] = []) {
        self.v = v
        self.source = source
        self.app = app
        self.appVersion = appVersion
        self.generatedAt = generatedAt
        self.timeZone = timeZone
        self.scoreVersion = scoreVersion
        self.goal = goal
        self.current = current
        self.days = days
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        v = HeraFitnessField.int(c, .v) ?? HeraFitness.version
        guard let source = HeraFitnessField.text(c, .source) else { throw HeraFitnessField.missing("source", decoder) }
        self.source = source.lowercased()
        app = HeraFitnessField.text(c, .app) ?? ""
        appVersion = HeraFitnessField.text(c, .appVersion) ?? ""
        generatedAt = HeraFitnessField.text(c, .generatedAt) ?? ""
        timeZone = HeraFitnessField.text(c, .timeZone) ?? ""
        scoreVersion = HeraFitnessField.text(c, .scoreVersion) ?? ""
        goal = HeraFitnessField.text(c, .goal)?.lowercased() ?? ""
        // `days` must be a list (an empty one is fine); a broken day inside is skipped on its own.
        guard c.contains(.days) else { throw HeraFitnessField.missing("days", decoder) }
        guard let list = try? c.decode([HeraFitnessLossy<Day>].self, forKey: .days) else {
            throw HeraFitnessField.wrongType(CodingKeys.days, decoder)
        }
        days = list.compactMap(\.value).sorted { $0.day < $1.day }
        current = (try? c.decodeIfPresent(Current.self, forKey: .current)) ?? nil
    }

    enum CodingKeys: String, CodingKey { case v, source, app, appVersion, generatedAt, timeZone, scoreVersion, goal, current, days }

    public var generatedDate: Date? { HeraFitnessField.date(generatedAt) }

    /// The entry of `day`, if George has one.
    public func day(_ day: String) -> Day? { days.first { $0.day == day } }

    /// The file as it is written.
    public func encoded() throws -> Data { try HeraFitness.encode(self) }
}

/// Why the file can't be used – said plainly (German, shown in Hera).
public enum HeraFitnessReadError: Error, Equatable, Sendable {
    case empty
    case notJSON
    case notAnObject
    case missingField(String)
    case wrongType(String)
    /// A list element that isn't an object.
    case elementNotAnObject
    /// Written by a newer George with an incompatible format.
    case newerVersion(Int)
    case unsupportedVersion(Int)
    case wrongSource(String)

    public var reason: String {
        switch self {
        case .empty: return "Die Datei ist leer."
        case .notJSON: return "Die Datei ist kein lesbares JSON."
        case .notAnObject: return "Die Datei enthält kein JSON-Objekt."
        case .missingField(let name): return "Das Feld \u{201E}\(name)\u{201C} fehlt."
        case .wrongType(let name): return "Das Feld \u{201E}\(name)\u{201C} hat einen falschen Typ."
        case .elementNotAnObject: return "Kein JSON-Objekt."
        case .newerVersion(let v):
            return "Die Datei hat eine neuere Formatversion (\(v)). George ist neuer \u{2013} bitte Hera aktualisieren."
        case .unsupportedVersion(let v): return "Formatversion \(v) wird nicht unterstützt."
        case .wrongSource(let source): return "Die Datei stammt nicht von George (\u{201E}\(source)\u{201C})."
        }
    }
}

/// The file as read, with the entries that couldn't be read (and why).
public struct HeraFitnessRead: Equatable, Sendable {
    public var file: HeraFitnessFile
    /// By day when the day is readable, else by position: "Tag 2026-12-21: Fitnesswert 140 liegt nicht
    /// zwischen 0 und 100.", "Tag 2: „2026-13-40“ ist kein Tag (erwartet JJJJ-MM-TT).", "Aktuell: …".
    public var skipped: [String]

    public init(file: HeraFitnessFile, skipped: [String] = []) {
        self.file = file
        self.skipped = skipped
    }
}

/// Reading the file tolerantly per day: unknown fields are ignored, numbers may be whole or decimal
/// (rounded) or a number as text, a broken day is skipped with its reason, a broken file is refused with
/// its reason. Refused: no JSON object, `source` missing or not "george", a `v` this reader doesn't know,
/// `days` missing or not a list. Skipped (the rest of the file stays): a day without a readable day, a
/// `score` or `coverage`, with a value or a part outside 0–100 or no number, or with `parts` that isn't an
/// object. A missing `current` is fine; an unreadable one is left out with its reason.
public enum HeraFitnessReader {
    public static func read(_ data: Data) -> Result<HeraFitnessRead, HeraFitnessReadError> {
        guard !data.isEmpty, !data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) else {
            return .failure(.empty)
        }
        guard let value = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return .failure(.notJSON)
        }
        guard value is [String: Any] else { return .failure(.notAnObject) }
        let decoder = JSONDecoder()
        // The version and the source first: a newer format may change everything else.
        let head: Head
        do {
            head = try decoder.decode(Head.self, from: data)
        } catch {
            return .failure(HeraFitnessField.error(error))
        }
        guard head.v >= 1 else { return .failure(.unsupportedVersion(head.v)) }
        guard head.v <= HeraFitness.version else { return .failure(.newerVersion(head.v)) }
        guard head.source == HeraFitness.source else { return .failure(.wrongSource(head.source)) }
        let file: HeraFitnessFile
        do {
            file = try decoder.decode(HeraFitnessFile.self, from: data)
        } catch {
            return .failure(HeraFitnessField.error(error))
        }
        var skipped: [String] = []
        if let raw = try? decoder.decode(Raw.self, from: data) {
            for (index, day) in raw.days.enumerated() {
                guard let reason = day.error else { continue }
                skipped.append("Tag \(day.day ?? String(index + 1)): \(reason)")
            }
            if let reason = raw.current?.error { skipped.append("Aktuell: \(reason)") }
        }
        return .success(HeraFitnessRead(file: file, skipped: skipped))
    }

    /// `v` and `source`, read the same way as in `HeraFitnessFile`.
    struct Head: Decodable {
        var v: Int
        var source: String

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: HeraFitnessFile.CodingKeys.self)
            v = HeraFitnessField.int(c, .v) ?? HeraFitness.version
            guard let source = HeraFitnessField.text(c, .source) else { throw HeraFitnessField.missing("source", decoder) }
            self.source = source.lowercased()
        }
    }

    struct Raw: Decodable {
        var days: [HeraFitnessLossy<HeraFitnessFile.Day>]
        /// Nil when missing or null.
        var current: HeraFitnessLossy<HeraFitnessFile.Current>?

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            days = ((try? c.decodeIfPresent([HeraFitnessLossy<HeraFitnessFile.Day>].self, forKey: .days)) ?? nil) ?? []
            if c.contains(.current), (try? c.decodeNil(forKey: .current)) != true {
                current = try? c.decode(HeraFitnessLossy<HeraFitnessFile.Current>.self, forKey: .current)
            }
        }

        enum CodingKeys: String, CodingKey { case days, current }
    }
}

/// An element that may fail on its own: the list survives, the element is skipped.
struct HeraFitnessLossy<T: Decodable>: Decodable {
    let value: T?
    /// The reason, when the element couldn't be read.
    let error: String?
    /// The element's `day` when it couldn't be read but its day is a real calendar day (names it in the reason).
    let day: String?

    init(from decoder: Decoder) throws {
        do {
            value = try T(from: decoder)
            error = nil
            day = nil
        } catch let bad as HeraFitnessField.BadDay {
            value = nil
            error = "\u{201E}\(bad.day)\u{201C} ist kein Tag (erwartet JJJJ-MM-TT)."
            day = nil
        } catch let bad as HeraFitnessField.BadScore {
            value = nil
            error = bad.reason
            day = HeraFitnessField.readableDay(decoder)
        } catch {
            value = nil
            self.error = HeraFitnessField.error(error).reason
            day = HeraFitnessField.readableDay(decoder)
        }
    }
}

/// Tolerant field reading for the types above.
enum HeraFitnessField {
    struct BadDay: Error {
        let day: String
    }

    /// A value 0–100 that isn't a number (`value` nil) or lies outside 0–100.
    struct BadScore: Error {
        /// "Fitnesswert", "Abdeckung", "Teilwert „cardio“"
        let label: String
        let value: Int?

        var reason: String {
            guard let value else { return "\(label) ist keine Zahl." }
            return "\(label) \(value) liegt nicht zwischen 0 und 100."
        }
    }

    /// A value 0–100 that is there (decimals and numbers as text are rounded first); throws `BadScore`
    /// when it isn't a number (null included) or lies outside 0–100.
    static func score<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K, label: String) throws -> Int {
        guard let value = int(c, key) else { throw BadScore(label: label, value: nil) }
        guard (0...100).contains(value) else { throw BadScore(label: label, value: value) }
        return value
    }

    /// An optional value 0–100: nil when missing or null, else as `score`.
    static func part<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K, label: String? = nil) throws -> Int? {
        guard c.contains(key), (try? c.decodeNil(forKey: key)) != true else { return nil }
        return try score(c, key, label: label ?? "Teilwert \u{201E}\(key.stringValue)\u{201C}")
    }

    /// `parts`: missing or null is no parts; not an object makes the entry unreadable.
    static func parts<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K, _ decoder: Decoder) throws -> HeraFitnessFile.Parts {
        do {
            return try c.decodeIfPresent(HeraFitnessFile.Parts.self, forKey: key) ?? HeraFitnessFile.Parts()
        } catch let bad as BadScore {
            throw bad
        } catch {
            throw wrongType(key, decoder)
        }
    }

    /// A known band, else the score's.
    static func band<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K, score: Int) -> String {
        if let text = text(c, key), let band = HeraFitnessBand(rawValue: text) { return band.rawValue }
        return HeraFitnessBand(score: score).rawValue
    }

    /// The `day` of a list element that couldn't be read, when it is a real calendar day; else nil.
    static func readableDay(_ decoder: Decoder) -> String? {
        guard let c = try? decoder.container(keyedBy: AnyKey.self),
              let day = text(c, AnyKey("day")), HeraFitness.isDay(day) else { return nil }
        return day
    }

    /// A text field; nil when missing, empty or not text.
    static func text<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> String? {
        guard let text = (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// A whole number: an integer, a decimal (rounded) or a number as text ("72", "72.4", "72,4"); nil when
    /// missing, unreadable, not finite or 10¹² and more.
    static func int<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Int? {
        if let number = (try? c.decodeIfPresent(Int.self, forKey: key)) ?? nil { return number }
        var double = (try? c.decodeIfPresent(Double.self, forKey: key)) ?? nil
        if double == nil, let text = (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil {
            double = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
        }
        guard let value = double, value.isFinite, abs(value) < 1e12 else { return nil }
        return Int(value.rounded())
    }

    static func missing(_ name: String, _ decoder: Decoder) -> DecodingError {
        DecodingError.keyNotFound(AnyKey(name), .init(codingPath: decoder.codingPath, debugDescription: "missing \(name)"))
    }

    /// `key` is there but of the wrong type; `error(_:)` turns it into `.wrongType(key)`.
    static func wrongType(_ key: CodingKey, _ decoder: Decoder) -> DecodingError {
        DecodingError.typeMismatch(Any.self, .init(codingPath: decoder.codingPath + [key],
                                                   debugDescription: "\(key.stringValue) has the wrong type"))
    }

    static func error(_ error: Error) -> HeraFitnessReadError {
        guard let decoding = error as? DecodingError else { return .notJSON }
        switch decoding {
        case .keyNotFound(let key, _): return .missingField(key.stringValue)
        case .typeMismatch(_, let context), .valueNotFound(_, let context):
            guard let last = context.codingPath.last else { return .notAnObject }
            if last.intValue != nil { return .elementNotAnObject }
            return .wrongType(last.stringValue)
        default: return .notJSON
        }
    }

    /// "2026-12-22T19:05:00+01:00" (also with "Z", fractions or "+0100"); nil for anything else.
    static func date(_ text: String) -> Date? {
        let t = text.trimmingCharacters(in: .whitespaces)
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: t) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: t)
    }

    struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init(_ name: String) {
            stringValue = name
            intValue = nil
        }
        init?(stringValue: String) { self.init(stringValue) }
        init?(intValue: Int) {
            stringValue = String(intValue)
            self.intValue = intValue
        }
    }
}
