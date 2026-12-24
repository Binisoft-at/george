import Foundation

// Accountability partners (docs/PLAN-2.0.md §4): one CloudKit zone per circle, shared zone-wide with
// a `CKShare`, synced with CKSyncEngine next to SwiftData. Every record is one JSON payload (an
// encrypted bytes field in CloudKit) plus `modifiedAt` and `schemaVersion` (handbook CONVENTIONS §6).
// This file has the platform-free part: record types, record and zone names, the JSON form and the
// last-writer-wins merge. The app wraps these in CKRecords; nothing here imports CloudKit.

/// A record of a circle: its JSON payload with the handbook's two sync fields.
public protocol PartnerPayload: Codable, Hashable, Sendable {
    static var recordType: PartnerRecords.RecordType { get }
    /// The payload's format; 1 for all of 2.0. A newer app may write a higher one – read what is known.
    var schemaVersion: Int { get }
    /// When the author last changed it – the merge keeps the later one.
    var modifiedAt: Date { get set }
    /// The record's name in its zone, always derived from the payload (deterministic).
    var recordName: String { get }
    /// The user record name of the only member who may write the record.
    var author: String { get }
}

public enum PartnerRecords {
    /// The format of every 2.0 payload.
    public static let schemaVersion = 1

    /// CloudKit record types (`cloudkit/schema.ckdb`: `payload` bytes, `modifiedAt`, `schemaVersion`).
    public enum RecordType: String, CaseIterable, Codable, Sendable {
        case circle = "GCircle"
        case member = "GMember"
        case day = "GDay"
        case challenge = "GChallenge"
        case entry = "GEntry"
        case cheer = "GCheer"
        /// One finished workout with its details (`PartnerRecords.Session`).
        case session = "GSession"
        /// A workout template one member sends to the circle or to one partner (`SharedWorkout`).
        case workout = "GWorkout"
    }

    // MARK: - Names

    /// Deterministic record names, so two devices of one member write the same record and a record's
    /// name alone says whose it is (where it can).
    public enum Name {
        public static let circle = "circle"

        /// "member-<user record name>"
        public static func member(_ user: String) -> String { "member-" + user }

        /// "day-<user>-2026-12-21" – the day on the member's own calendar.
        public static func day(_ user: String, day: String) -> String { "day-" + user + "-" + day }

        /// "challenge-<UUID>"
        public static func challenge(_ id: UUID) -> String { "challenge-" + id.uuidString }

        /// "entry-<challenge UUID>-<user>"
        public static func entry(challenge: UUID, user: String) -> String { "entry-" + challenge.uuidString + "-" + user }

        /// "cheer-<UUID>"
        public static func cheer(_ id: UUID) -> String { "cheer-" + id.uuidString }

        /// "session-<user>-<workout UUID>" – one record per finished workout, rewritten after an edit.
        public static func session(_ user: String, workout: UUID) -> String { "session-" + user + "-" + workout.uuidString }

        /// "workout-<UUID>"
        public static func workout(_ id: UUID) -> String { "workout-" + id.uuidString }

        /// What a record name stands for.
        public enum Parsed: Hashable, Sendable {
            case circle
            case member(user: String)
            case day(user: String, day: String)
            case challenge(UUID)
            case entry(challenge: UUID, user: String)
            case cheer(UUID)
            case session(user: String, workout: UUID)
            case workout(UUID)

            public var recordType: RecordType {
                switch self {
                case .circle: return .circle
                case .member: return .member
                case .day: return .day
                case .challenge: return .challenge
                case .entry: return .entry
                case .cheer: return .cheer
                case .session: return .session
                case .workout: return .workout
                }
            }
        }

        /// Reads a record name; nil for anything George doesn't write (the share record, strangers).
        /// Users are read from the end or after the fixed-length UUID, so a user name with "-" works.
        public static func parse(_ name: String) -> Parsed? {
            if name == circle { return .circle }
            if let user = name.dropPrefix("member-"), isUser(user) { return .member(user: user) }
            if let rest = name.dropPrefix("day-"), rest.count > 11 {
                let day = String(rest.suffix(10))
                let user = String(rest.dropLast(11))
                guard rest.dropLast(10).hasSuffix("-"), BinisoftExchange.isDay(day), isUser(user) else { return nil }
                return .day(user: user, day: day)
            }
            if let rest = name.dropPrefix("challenge-"), let id = UUID(uuidString: rest) { return .challenge(id) }
            if let rest = name.dropPrefix("entry-"), rest.count > 37 {
                let idText = String(rest.prefix(36))
                let user = String(rest.dropFirst(37))
                guard rest.dropFirst(36).hasPrefix("-"), let id = UUID(uuidString: idText), isUser(user) else { return nil }
                return .entry(challenge: id, user: user)
            }
            if let rest = name.dropPrefix("cheer-"), let id = UUID(uuidString: rest) { return .cheer(id) }
            if let rest = name.dropPrefix("session-"), rest.count > 37 {
                let idText = String(rest.suffix(36))
                let user = String(rest.dropLast(37))
                guard rest.dropLast(36).hasSuffix("-"), let id = UUID(uuidString: idText), isUser(user) else { return nil }
                return .session(user: user, workout: id)
            }
            if let rest = name.dropPrefix("workout-"), let id = UUID(uuidString: rest) { return .workout(id) }
            return nil
        }

        /// Whether the record named `name` is one of `user`'s by its name alone: their member, day,
        /// entry and workout-detail records. Nil when the name can't tell (the circle, challenges,
        /// cheers and shared workouts name no user – look at the payload's `author`).
        public static func belongs(_ name: String, to user: String) -> Bool? {
            switch parse(name) {
            case .member(let owner)?: return owner == user
            case .day(let owner, _)?: return owner == user
            case .entry(_, let owner)?: return owner == user
            case .session(let owner, _)?: return owner == user
            case .circle?, .challenge?, .cheer?, .workout?, nil: return nil
            }
        }

        /// A usable user record name: not empty, not CloudKit's placeholder for "me", one line.
        public static func isUser(_ user: String) -> Bool {
            !user.isEmpty && user.count <= 200 && user != PartnerAuthorship.currentUserPlaceholder
                && !user.unicodeScalars.contains { $0.properties.isWhitespace || $0.properties.generalCategory == .control }
        }
    }

    // MARK: - Zones

    /// One zone per circle in the creator's private database: "circle-<UUID>". The sync engine is
    /// limited to these zones, so it never touches SwiftData's own zone.
    public enum Zone {
        public static let prefix = "circle-"

        public static func name(for circle: UUID) -> String { prefix + circle.uuidString }

        /// The circle of a zone name; nil for every other zone (SwiftData's
        /// "com.apple.coredata.cloudkit.zone" included).
        public static func circleID(fromZoneName name: String) -> UUID? {
            name.dropPrefix(prefix).flatMap(UUID.init(uuidString:))
        }

        public static func isCircleZone(_ name: String) -> Bool { circleID(fromZoneName: name) != nil }
    }

    // MARK: - Days

    /// "2026-12-21": the calendar day of `date` in `calendar` – each member's days are their own.
    public static func dayKey(for date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    /// The start of the day `key` names in `calendar`; nil for a text that is no calendar day.
    public static func date(fromDayKey key: String, calendar: Calendar) -> Date? {
        guard BinisoftExchange.isDay(key) else { return nil }
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// Whole days from `a` to `b` ("2026-12-21" → "2026-12-24": 3); nil when either is no day.
    public static func days(from a: String, to b: String) -> Int? {
        guard let x = BinisoftExchange.civilDays(a), let y = BinisoftExchange.civilDays(b) else { return nil }
        return y - x
    }

    // MARK: - JSON

    public enum CodingFailure: Error, Equatable {
        /// Not a payload of this type, or a required field is missing.
        case unreadable
        /// `schemaVersion` below 1.
        case badSchemaVersion
    }

    /// The payload's bytes: compact JSON, keys sorted, dates as UTC ISO-8601 with milliseconds – the
    /// same content gives the same bytes on every device.
    public static func encode<P: PartnerPayload>(_ payload: P) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(ExchangeDate.string(normalized(date), timeZone: utc, fractional: true))
        }
        return try encoder.encode(payload)
    }

    /// Reads a payload. Unknown fields (a newer app's) are ignored; a newer `schemaVersion` is read
    /// for the fields this version knows.
    public static func decode<P: PartnerPayload>(_ type: P.Type, from data: Data) throws -> P {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = ExchangeDate.parse(text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "not a date")
            }
            return normalized(date)
        }
        let payload: P
        do {
            payload = try decoder.decode(type, from: data)
        } catch {
            throw CodingFailure.unreadable
        }
        guard payload.schemaVersion >= 1 else { throw CodingFailure.badSchemaVersion }
        return payload
    }

    /// Whole milliseconds, as the JSON keeps them: a payload compares equal after a round trip.
    public static func normalized(_ date: Date) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 * 1000).rounded() / 1000)
    }

    static let utc = TimeZone(identifier: "UTC") ?? TimeZone(secondsFromGMT: 0)!

    // MARK: - Merge

    /// Last writer wins by `modifiedAt`. With the same time the larger JSON wins, so every device
    /// keeps the same one.
    public static func merge<P: PartnerPayload>(local: P, remote: P) -> P {
        prefersLocal(local, over: remote) ? local : remote
    }

    /// Either side may be missing (not on this device yet, or deleted).
    public static func merge<P: PartnerPayload>(local: P?, remote: P?) -> P? {
        switch (local, remote) {
        case let (l?, r?): return merge(local: l, remote: r)
        case let (l?, nil): return l
        case let (nil, r?): return r
        case (nil, nil): return nil
        }
    }

    /// Whether the local version should be sent again on top of the server's: it is newer.
    public static func prefersLocal<P: PartnerPayload>(_ local: P, over remote: P) -> Bool {
        let l = normalized(local.modifiedAt), r = normalized(remote.modifiedAt)
        if l != r { return l > r }
        guard let a = try? encode(local), let b = try? encode(remote) else { return false }
        return a.lexicographicallyPrecedes(b) == false && a != b
    }

    /// The same content apart from `modifiedAt` – nothing new to upload.
    public static func sameContent<P: PartnerPayload>(_ a: P, _ b: P) -> Bool {
        var copy = a
        copy.modifiedAt = b.modifiedAt
        return copy == b
    }
}

extension String {
    /// The rest after `prefix`, nil without it.
    func dropPrefix(_ prefix: String) -> String? {
        hasPrefix(prefix) ? String(dropFirst(prefix.count)) : nil
    }
}
