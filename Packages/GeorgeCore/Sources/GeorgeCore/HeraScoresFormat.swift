import Foundation

// Hera → the sister apps: the day scores file, format v1.
//
// Reference code for Hera and George: Hera writes the file, George reads it, and Hera copies this file verbatim.
// Foundation only – no types of either app in here, and every helper carries the `HeraScores` prefix, so it sits
// next to copies of ExchangeFormat.swift and Serena's HeraSleepFormat.swift without clashing. Test file:
// Packages/GeorgeCore/Tests/GeorgeCoreTests/Fixtures/hera/scores.json (George).
//
// The way: the shared App Group `group.at.binisoft.shared`. Hera writes one rolling file per device into its own
// folder, next to its snapshot and deliberately outside an `exchange/` folder (Thalia never sees it):
//
//     <group>/Hera/sisters/scores.json   `HeraScoresFile.trimmed(today:)`, written anew whenever a day's scores
//                                        change, atomically (temp + rename), only when the content changed – else
//                                        once a day as a heartbeat (`HeraScores.needsWrite`); then the Darwin
//                                        notification `at.binisoft.hera.sisters.changed`
//
// Only while a reader is set up: one of the folders `<group>/<App>` in `HeraScores.readerFolderNames` exists
// (George creates `<group>/George` at its first start on iPhone, iPad and Mac; Nina has `<group>/Nina`). Without one Hera writes nothing and
// removes a file it wrote earlier (`HeraScores.isReaderSetUp`).
//
// Health-derived: the scores come from Apple Health (heart rate, HRV, sleep, workouts) and Hera's journal. So the
// file stays on the device: no iCloud, no CloudKit, no key-value store, no iCloud Drive, the folder is excluded from
// backup, never written or read on Apple Watch (App Store guideline 5.1.3(ii)). A reader keeps it that way: it
// treats every value as Apple Health data, keeps what it reads on the device (never in its synced store, its own
// exchange files, a share with other people or a backup) and sends it to an AI service only behind an explicit,
// device-only switch for Health data. Switched off in Hera, the file is deleted. Deleting Hera doesn't delete it
// while another Binisoft app keeps the App Group: a reader treats an old `generatedAt` as stale (`isStale`).
//
//     {"app":"Hera","appVersion":"1.2.0","days":[
//       {"day":"2026-12-23","energy":64,"hrvMs":48,"mood":3.5,"nutrition":71,"recovery":68,"restingHR":56,"sleep":74,
//        "sleepMin":431,"strain":55,"stress":32}],
//      "generatedAt":"2026-12-23T21:05:00+01:00","source":"hera","timeZone":"Europe/Vienna","v":1}
//
// Compact JSON, keys sorted, slashes not escaped. Dates: ISO 8601 with the offset, no fractions.
//
// Top level: `v` (format version; new fields come without a bump, readers ignore unknown fields; v rises only on an
// incompatible change), `source` "hera", `app`, `appVersion`, `generatedAt`, `timeZone` (IANA zone the days were
// counted in), `days` (ascending, at most one per day).
// Day: `day` ("YYYY-MM-DD"), then, each missing when Hera has no number that day (too early, no data – never
// 0-filled): Hera's six scores as Hera shows them, whole numbers 0–100 – `recovery`, `sleep` (the sleep score),
// `stress` (lower is calmer), `energy`, `strain` (the day's load), `nutrition`; `mood` (the journal's mood, 1 = very
// low … 5 = very good, one decimal: an average when answered more than once); `sleepMin` (minutes asleep in the night
// that ended that day), `hrvMs` (HRV asleep, ms), `restingHR` (resting heart rate, bpm) – whole numbers;
// `strainLow` and `strainHigh` (the day's target range for `strain`, whole numbers 0–100; on rest and sick days a
// light range from 0) and `mode` ("normal", "rest", "sick" or "travel" – an unknown mode reads as none). Today's
// scores may still change while the day runs.
//
// Days: a night counts for the day it ends (the wake-up day), as in Serena's file. The window is today and the 13
// days before (`keepDays` = 14). No day = no entry: a gap means "unknown", never 0. The file is the whole state: what
// isn't in it, Hera no longer delivers.
//
// Reading (`HeraScoresReader`): `v` and `source` are checked first. Then `days` must be there and be a list (else the
// file is refused). A day is skipped – the rest stays – when its day is missing or no calendar day, it repeats an
// earlier day (the first counts), a score isn't a number or lies outside 0–100 (decimals are rounded first; missing
// or null = no number), `strainLow`/`strainHigh` lie outside 0–100, `mood` lies outside 1–5, or `sleepMin` (0–1440),
// `hrvMs` (1–300) or `restingHR` (20–250) lie outside their range. A range whose low end lies above its high end is
// read as no range. The reason (English: George shows it) names the day when it is readable ("Day 2026-12-21:
// recovery 140 is not between 0 and 100."), else its position ("Day 3: The field “day” is missing.").

/// Constants and file helpers of Hera's scores file.
public enum HeraScores {
    /// The format version this file reads and writes.
    public static let version = 1
    public static let appGroup = "group.at.binisoft.shared"
    /// Hera's folder in the App Group.
    public static let appFolderName = "Hera"
    /// `<group>/Hera/sisters` – lower case like `exchange`.
    public static let folderName = "sisters"
    public static let fileName = "scores.json"
    /// `source` of the file.
    public static let source = "hera"
    /// Posted (Darwin notification center) after the file was written or removed.
    public static let changedNotification = "at.binisoft.hera.sisters.changed"
    /// Days in the file: today and the 13 before.
    public static let keepDays = 14
    /// Hera writes at least once a day; a file older than this is stale.
    public static let staleAfter: TimeInterval = 48 * 3600
    /// Larger files are refused unread.
    public static let maxFileSize = 256 * 1024
    /// The apps that read the file – Hera writes it only while one of their folders `<group>/<App>` exists.
    public static let readerFolderNames = ["George", "Nina"]

    public static let scoreRange = 0...100
    public static let moodRange = 1.0...5.0
    public static let sleepMinRange = 0...1440
    public static let hrvMsRange = 1...300
    public static let restingHRRange = 20...250

    /// `<group>/Hera` – `groupFolder` is the App Group's container.
    public static func appFolder(groupFolder: URL) -> URL { groupFolder.appendingPathComponent(appFolderName, isDirectory: true) }

    /// `<app folder>/sisters` – the app folder is `<group>/Hera`.
    public static func folder(appFolder: URL) -> URL { appFolder.appendingPathComponent(folderName, isDirectory: true) }

    /// `<app folder>/sisters/scores.json`
    public static func fileURL(appFolder: URL) -> URL { folder(appFolder: appFolder).appendingPathComponent(fileName) }

    /// `<group>/Hera/sisters/scores.json`
    public static func fileURL(groupFolder: URL) -> URL { fileURL(appFolder: appFolder(groupFolder: groupFolder)) }

    /// Whether a reader is set up on this device: one of `readerFolderNames` exists in the App Group as a folder. It
    /// stays when the app is deleted while another app keeps the App Group, so this says "was set up", not "runs".
    public static func isReaderSetUp(groupFolder: URL) -> Bool {
        readerFolderNames.contains { name in
            var isFolder: ObjCBool = false
            let path = groupFolder.appendingPathComponent(name, isDirectory: true).path
            return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue
        }
    }

    /// JSON as the file is written: compact, keys sorted, slashes unescaped.
    public static func encode(_ file: HeraScoresFile) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(file)
    }

    /// "2026-12-22" – a real calendar day.
    public static func isDay(_ text: String) -> Bool { ordinal(text) != nil }

    /// The day `days` after `day` ("2026-12-22", -13 → "2026-12-09"); nil when `day` is none.
    public static func day(_ day: String, adding days: Int) -> String? {
        ordinal(day).map { dayString(ordinal: $0 + days) }
    }

    /// The oldest day the file keeps for `today` (13 days before).
    public static func oldestDay(today: String) -> String? { day(today, adding: -(keepDays - 1)) }

    /// A score as Hera shows it: rounded, nil when missing, not finite or outside 0–100.
    public static func score(_ value: Double?) -> Int? {
        guard let value, value.isFinite else { return nil }
        let rounded = Int(value.rounded())
        return scoreRange.contains(rounded) ? rounded : nil
    }

    /// A mood as written: one decimal, nil when missing, not finite or outside 1–5.
    public static func mood(_ value: Double?) -> Double? {
        guard let value, value.isFinite else { return nil }
        let rounded = (value * 10).rounded() / 10
        return moodRange.contains(rounded) ? rounded : nil
    }

    /// Whether Hera writes `file` over `existing`: there is none, it can't be read, its content differs (apart from
    /// `generatedAt`), or it was generated on an earlier day (the daily heartbeat).
    public static func needsWrite(_ file: HeraScoresFile, existing: Data?) -> Bool {
        guard let existing, case .success(let read) = HeraScoresReader.read(existing), read.skipped.isEmpty else { return true }
        return !read.file.sameContent(as: file) || read.file.generatedAt.prefix(10) != file.generatedAt.prefix(10)
    }

    // Days since 1970-01-01 (Howard Hinnant's days_from_civil), so this file needs no calendar type.
    static func ordinal(_ text: String) -> Int? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              parts.allSatisfy({ $0.allSatisfy { $0.isASCII && $0.isNumber } }),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), day >= 1 else { return nil }
        let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        guard day <= lengths[month - 1] else { return nil }
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * ((month + 9) % 12) + 2) / 5 + day - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }

    static func dayString(ordinal: Int) -> String {
        let z = ordinal + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        return String(format: "%04d-%02d-%02d", yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
    }
}

/// Hera's six scores, by their key in a day.
public enum HeraScoresKind: String, CaseIterable, Sendable {
    case recovery, sleep, stress, energy, strain, nutrition
}

/// What kind of day Hera counts it as: the person said they rest, are sick or travel, or none of these.
public enum HeraScoresMode: String, Codable, CaseIterable, Sendable {
    case normal, rest, sick, travel
}

/// The whole file: Hera's day scores of the last two weeks.
public struct HeraScoresFile: Codable, Equatable, Sendable {
    /// One day; every value is optional (nil = Hera has no number that day).
    public struct Day: Codable, Equatable, Sendable {
        /// "2026-12-22" (a night counts for its wake-up day).
        public var day: String
        public var recovery: Int?
        /// The sleep score.
        public var sleep: Int?
        /// Lower is calmer.
        public var stress: Int?
        public var energy: Int?
        /// The day's load.
        public var strain: Int?
        public var nutrition: Int?
        /// The journal's mood, 1 (very low) … 5 (very good), one decimal.
        public var mood: Double?
        /// Minutes asleep in the night that ended this day.
        public var sleepMin: Int?
        /// HRV asleep, milliseconds.
        public var hrvMs: Int?
        /// Resting heart rate, beats per minute.
        public var restingHR: Int?
        /// The day's target range for `strain` (0–100); both nil when Hera has none.
        public var strainLow: Int?
        public var strainHigh: Int?
        /// Rest, sick or travel day – nil when Hera doesn't say.
        public var mode: HeraScoresMode?

        public init(day: String, recovery: Int? = nil, sleep: Int? = nil, stress: Int? = nil, energy: Int? = nil,
                    strain: Int? = nil, nutrition: Int? = nil, mood: Double? = nil, sleepMin: Int? = nil, hrvMs: Int? = nil,
                    restingHR: Int? = nil, strainLow: Int? = nil, strainHigh: Int? = nil, mode: HeraScoresMode? = nil) {
            (self.day, self.recovery, self.sleep, self.stress, self.energy) = (day, recovery, sleep, stress, energy)
            (self.strain, self.nutrition, self.mood) = (strain, nutrition, mood)
            (self.sleepMin, self.hrvMs, self.restingHR) = (sleepMin, hrvMs, restingHR)
            (self.strainLow, self.strainHigh, self.mode) = (strainLow, strainHigh, mode)
        }

        /// Missing or null stays nil; a value that isn't a number or lies outside its range throws, so the day is skipped.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            guard let day = HeraScoresField.text(c, .day) else { throw HeraScoresField.missing("day", decoder) }
            guard HeraScores.isDay(day) else { throw HeraScoresField.BadDay(day: day) }
            self.day = day
            recovery = try HeraScoresField.int(c, .recovery, in: HeraScores.scoreRange)
            sleep = try HeraScoresField.int(c, .sleep, in: HeraScores.scoreRange)
            stress = try HeraScoresField.int(c, .stress, in: HeraScores.scoreRange)
            energy = try HeraScoresField.int(c, .energy, in: HeraScores.scoreRange)
            strain = try HeraScoresField.int(c, .strain, in: HeraScores.scoreRange)
            nutrition = try HeraScoresField.int(c, .nutrition, in: HeraScores.scoreRange)
            mood = try HeraScoresField.mood(c, .mood)
            sleepMin = try HeraScoresField.int(c, .sleepMin, in: HeraScores.sleepMinRange)
            hrvMs = try HeraScoresField.int(c, .hrvMs, in: HeraScores.hrvMsRange)
            restingHR = try HeraScoresField.int(c, .restingHR, in: HeraScores.restingHRRange)
            let low = try HeraScoresField.int(c, .strainLow, in: HeraScores.scoreRange)
            let high = try HeraScoresField.int(c, .strainHigh, in: HeraScores.scoreRange)
            (strainLow, strainHigh) = HeraScoresField.range(low, high)
            mode = HeraScoresField.text(c, .mode).flatMap { HeraScoresMode(rawValue: $0.lowercased()) }
        }

        enum CodingKeys: String, CodingKey {
            case day, recovery, sleep, stress, energy, strain, nutrition, mood, sleepMin, hrvMs, restingHR
            case strainLow, strainHigh, mode
        }

        public func score(_ kind: HeraScoresKind) -> Int? {
            switch kind {
            case .recovery: return recovery
            case .sleep: return sleep
            case .stress: return stress
            case .energy: return energy
            case .strain: return strain
            case .nutrition: return nutrition
            }
        }

        /// Nothing but the day.
        public var isEmpty: Bool {
            HeraScoresKind.allCases.allSatisfy { score($0) == nil } && mood == nil && sleepMin == nil && hrvMs == nil
                && restingHR == nil && strainLow == nil && strainHigh == nil && mode == nil
        }

        /// The day as Hera writes it: a value outside its range is left out (one odd reading never costs the reader
        /// the whole day), the mood to one decimal – exactly what reading it back gives.
        public var normalized: Day {
            func kept(_ value: Int?, _ range: ClosedRange<Int>) -> Int? { value.flatMap { range.contains($0) ? $0 : nil } }
            let scores = HeraScores.scoreRange
            let range = HeraScoresField.range(kept(strainLow, scores), kept(strainHigh, scores))
            return Day(day: day, recovery: kept(recovery, scores), sleep: kept(sleep, scores), stress: kept(stress, scores),
                       energy: kept(energy, scores), strain: kept(strain, scores), nutrition: kept(nutrition, scores),
                       mood: HeraScores.mood(mood), sleepMin: kept(sleepMin, HeraScores.sleepMinRange),
                       hrvMs: kept(hrvMs, HeraScores.hrvMsRange), restingHR: kept(restingHR, HeraScores.restingHRRange),
                       strainLow: range.low, strainHigh: range.high, mode: mode)
        }
    }

    public var v: Int
    /// "hera"
    public var source: String
    /// The writer's display name ("Hera").
    public var app: String
    public var appVersion: String
    /// ISO 8601 with offset, no fractions.
    public var generatedAt: String
    /// IANA time zone the days were counted in ("Europe/Vienna").
    public var timeZone: String
    /// Ascending by day, one per day.
    public var days: [Day]

    public init(v: Int = HeraScores.version, source: String = HeraScores.source, app: String = "Hera", appVersion: String,
                generatedAt: String, timeZone: String, days: [Day] = []) {
        (self.v, self.source, self.app, self.appVersion) = (v, source, app, appVersion)
        (self.generatedAt, self.timeZone, self.days) = (generatedAt, timeZone, days)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        v = HeraScoresField.whole(c, .v) ?? HeraScores.version
        guard let source = HeraScoresField.text(c, .source) else { throw HeraScoresField.missing("source", decoder) }
        self.source = source.lowercased()
        app = HeraScoresField.text(c, .app) ?? ""
        appVersion = HeraScoresField.text(c, .appVersion) ?? ""
        generatedAt = HeraScoresField.text(c, .generatedAt) ?? ""
        timeZone = HeraScoresField.text(c, .timeZone) ?? ""
        // `days` must be a list (an empty one is fine); a broken day inside is skipped on its own, a repeated one too.
        guard c.contains(.days) else { throw HeraScoresField.missing("days", decoder) }
        guard let list = try? c.decode([HeraScoresLossy<Day>].self, forKey: .days) else {
            throw HeraScoresField.wrongType(CodingKeys.days, decoder)
        }
        var seen = Set<String>()
        days = list.compactMap(\.value).filter { seen.insert($0.day).inserted }.sorted { $0.day < $1.day }
    }

    enum CodingKeys: String, CodingKey { case v, source, app, appVersion, generatedAt, timeZone, days }

    public var generatedDate: Date? { HeraScoresField.date(generatedAt) }

    /// The day `day`, if Hera has one.
    public func day(_ day: String) -> Day? { days.first { $0.day == day } }
    /// The newest day in the file.
    public var latest: Day? { days.last }

    /// Not written for `HeraScores.staleAfter` (or no readable `generatedAt`): Hera no longer runs here.
    public func isStale(at now: Date) -> Bool {
        guard let generated = generatedDate else { return true }
        return now.timeIntervalSince(generated) > HeraScores.staleAfter
    }

    /// Equal apart from `generatedAt` (nothing new to tell).
    public func sameContent(as other: HeraScoresFile) -> Bool {
        v == other.v && source == other.source && app == other.app && appVersion == other.appVersion
            && timeZone == other.timeZone && days == other.days
    }

    /// The file as Hera writes it for `today`: the window only (no day after today), ascending, one per day (the last
    /// one given wins), each day `normalized`, days with nothing left out. Hera writes this, never `self` as built.
    public func trimmed(today: String) -> HeraScoresFile {
        guard let oldest = HeraScores.oldestDay(today: today) else { return self }
        var byDay: [String: Day] = [:]
        for entry in days.map(\.normalized)
        where HeraScores.isDay(entry.day) && entry.day >= oldest && entry.day <= today && !entry.isEmpty {
            byDay[entry.day] = entry
        }
        var copy = self
        copy.days = byDay.keys.sorted().compactMap { byDay[$0] }
        return copy
    }

    /// The file as it is written.
    public func encoded() throws -> Data { try HeraScores.encode(self) }
}

/// Why the file can't be used – said plainly (English: George shows it).
public enum HeraScoresReadError: Error, Equatable, Sendable {
    case empty
    case tooLarge(Int)
    case notJSON
    case notAnObject
    case missingField(String)
    case wrongType(String)
    /// A list element that isn't an object.
    case elementNotAnObject
    /// Written by a newer Hera with an incompatible format.
    case newerVersion(Int)
    case unsupportedVersion(Int)
    case wrongSource(String)

    public var reason: String {
        switch self {
        case .empty: return "The file is empty."
        case .tooLarge(let bytes): return "The file is too large (\(bytes / 1024) KB)."
        case .notJSON: return "The file isn't readable JSON."
        case .notAnObject: return "The file doesn't hold a JSON object."
        case .missingField(let name): return "The field \u{201C}\(name)\u{201D} is missing."
        case .wrongType(let name): return "The field \u{201C}\(name)\u{201D} has the wrong type."
        case .elementNotAnObject: return "Not a JSON object."
        case .newerVersion(let v): return "The file has a newer format (\(v)). Hera is newer \u{2013} please update this app."
        case .unsupportedVersion(let v): return "Format version \(v) isn't supported."
        case .wrongSource(let source): return "The file doesn't come from Hera (\u{201C}\(source)\u{201D})."
        }
    }
}

/// The file as read, with the days that couldn't be read (and why).
public struct HeraScoresRead: Equatable, Sendable {
    public var file: HeraScoresFile
    /// "Day 2026-12-21: recovery 140 is not between 0 and 100.", "Day 3: The field “day” is missing."
    public var skipped: [String]

    public init(file: HeraScoresFile, skipped: [String] = []) { (self.file, self.skipped) = (file, skipped) }
}

/// Reading the file tolerantly per day: unknown fields are ignored, numbers may be whole or decimal (rounded) or a
/// number as text, a broken day is skipped with its reason, a broken file is refused with its reason. Refused: no
/// JSON object, `source` missing or not "hera", a `v` this reader doesn't know, `days` missing or not a list.
public enum HeraScoresReader {
    public static func read(_ data: Data) -> Result<HeraScoresRead, HeraScoresReadError> {
        guard !data.isEmpty, !data.allSatisfy({ $0 == 0x20 || $0 == 0x0A || $0 == 0x0D || $0 == 0x09 }) else {
            return .failure(.empty)
        }
        guard data.count <= HeraScores.maxFileSize else { return .failure(.tooLarge(data.count)) }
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
            return .failure(HeraScoresField.error(error))
        }
        guard head.v >= 1 else { return .failure(.unsupportedVersion(head.v)) }
        guard head.v <= HeraScores.version else { return .failure(.newerVersion(head.v)) }
        guard head.source == HeraScores.source else { return .failure(.wrongSource(head.source)) }
        let file: HeraScoresFile
        do {
            file = try decoder.decode(HeraScoresFile.self, from: data)
        } catch {
            return .failure(HeraScoresField.error(error))
        }
        var skipped: [String] = []
        var seen = Set<String>()
        if let raw = try? decoder.decode(RawDays.self, from: data) {
            for (index, entry) in raw.days.enumerated() {
                if let day = entry.value?.day, !seen.insert(day).inserted {
                    skipped.append("Day \(day): It appears twice; the first one counts.")
                } else if let reason = entry.error {
                    skipped.append("Day \(entry.day ?? String(index + 1)): \(reason)")
                }
            }
        }
        return .success(HeraScoresRead(file: file, skipped: skipped))
    }

    /// The file at `url`; nil when there is none (Hera isn't set up or doesn't deliver).
    public static func read(fileAt url: URL) -> Result<HeraScoresRead, HeraScoresReadError>? {
        guard let size = HeraScoresField.fileSize(url) else { return nil }
        guard size <= HeraScores.maxFileSize else { return .failure(.tooLarge(size)) }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return read(data)
    }

    /// `v` and `source`, read the same way as in `HeraScoresFile`.
    struct Head: Decodable {
        var v: Int
        var source: String

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: HeraScoresFile.CodingKeys.self)
            v = HeraScoresField.whole(c, .v) ?? HeraScores.version
            guard let source = HeraScoresField.text(c, .source) else { throw HeraScoresField.missing("source", decoder) }
            self.source = source.lowercased()
        }
    }

    struct RawDays: Decodable {
        var days: [HeraScoresLossy<HeraScoresFile.Day>]

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            days = ((try? c.decodeIfPresent([HeraScoresLossy<HeraScoresFile.Day>].self, forKey: .days)) ?? nil) ?? []
        }

        enum CodingKeys: String, CodingKey { case days }
    }
}

/// An element of a list that may fail on its own: the list survives, the element is skipped.
struct HeraScoresLossy<T: Decodable>: Decodable {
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
        } catch let bad as HeraScoresField.BadDay {
            value = nil
            error = "\u{201C}\(bad.day)\u{201D} isn't a day (expected YYYY-MM-DD)."
            day = nil
        } catch let bad as HeraScoresField.BadValue {
            value = nil
            error = bad.reason
            day = HeraScoresField.readableDay(decoder)
        } catch {
            value = nil
            self.error = HeraScoresField.error(error).reason
            day = HeraScoresField.readableDay(decoder)
        }
    }
}

/// Tolerant field reading for the types above.
enum HeraScoresField {
    struct BadDay: Error { let day: String }

    /// A value that isn't a number (`value` nil) or lies outside its range.
    struct BadValue: Error {
        /// "recovery", "mood"
        let name: String
        let value: String?
        let range: String

        var reason: String {
            guard let value else { return "\(name) isn't a number." }
            return "\(name) \(value) is not between \(range)."
        }
    }

    /// A whole number in `range`: nil when missing or null; throws `BadValue` when it isn't a number or lies outside.
    static func int<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K, in range: ClosedRange<Int>) throws -> Int? {
        guard c.contains(key), (try? c.decodeNil(forKey: key)) != true else { return nil }
        let label = "\(range.lowerBound) and \(range.upperBound)"
        guard let value = whole(c, key) else { throw BadValue(name: key.stringValue, value: nil, range: label) }
        guard range.contains(value) else { throw BadValue(name: key.stringValue, value: String(value), range: label) }
        return value
    }

    /// A strain range: both ends, or neither when one is missing or the low end lies above the high end.
    static func range(_ low: Int?, _ high: Int?) -> (low: Int?, high: Int?) {
        guard let low, let high, low <= high else { return (nil, nil) }
        return (low, high)
    }

    /// The mood, one decimal in 1–5: nil when missing or null; throws `BadValue` when it isn't a number or lies outside.
    static func mood<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) throws -> Double? {
        guard c.contains(key), (try? c.decodeNil(forKey: key)) != true else { return nil }
        let label = "1 and 5"
        guard let value = number(c, key) else { throw BadValue(name: key.stringValue, value: nil, range: label) }
        let rounded = (value * 10).rounded() / 10
        guard HeraScores.moodRange.contains(rounded) else {
            throw BadValue(name: key.stringValue, value: String(rounded), range: label)
        }
        return rounded
    }

    /// The `day` of a list element that couldn't be read, when it is a real calendar day; else nil.
    static func readableDay(_ decoder: Decoder) -> String? {
        guard let c = try? decoder.container(keyedBy: AnyKey.self),
              let day = text(c, AnyKey("day")), HeraScores.isDay(day) else { return nil }
        return day
    }

    /// A text field; nil when missing, empty or not text.
    static func text<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> String? {
        guard let text = (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// A number: a number or a number as text ("72", "3.5", "3,5"); nil when missing, unreadable, not finite or
    /// 10¹² and more.
    static func number<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Double? {
        var double = (try? c.decodeIfPresent(Double.self, forKey: key)) ?? nil
        if double == nil, let text = (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil {
            double = Double(text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
        }
        guard let value = double, value.isFinite, abs(value) < 1e12 else { return nil }
        return value
    }

    /// A whole number: `number`, rounded.
    static func whole<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> Int? {
        number(c, key).map { Int($0.rounded()) }
    }

    static func missing(_ name: String, _ decoder: Decoder) -> DecodingError {
        DecodingError.keyNotFound(AnyKey(name), .init(codingPath: decoder.codingPath, debugDescription: "missing \(name)"))
    }

    /// `key` is there but of the wrong type; `error(_:)` turns it into `.wrongType(key)`.
    static func wrongType(_ key: CodingKey, _ decoder: Decoder) -> DecodingError {
        DecodingError.typeMismatch(Any.self, .init(codingPath: decoder.codingPath + [key],
                                                   debugDescription: "\(key.stringValue) has the wrong type"))
    }

    static func error(_ error: Error) -> HeraScoresReadError {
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

    /// The size of the file at `url` in bytes; nil when there is none.
    static func fileSize(_ url: URL) -> Int? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        switch attributes[.size] {
        case let size as Int: return size
        case let size as UInt64: return Int(clamping: size)
        case let size as NSNumber: return size.intValue
        default: return nil
        }
    }

    /// "2026-12-22T07:05:00+01:00" (also with "Z" or fractions); nil for anything else.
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
        var intValue: Int? { nil }
        init(_ name: String) { stringValue = name }
        init?(stringValue: String) { self.init(stringValue) }
        init?(intValue: Int) { return nil }
    }
}
