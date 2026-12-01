import Foundation

// The calendar of a multi-week program (`Program.planData`): when it starts, how many weeks it has,
// the special weeks (deload, test), the review days after the last week, the intensity guide for
// cardio phases and which template each workout key of the import stands for. Nothing about a
// particular plan (12 weeks, a deload in week 7) is built in: it all comes from the import or the
// Plan screen.

/// Where a day falls in a program.
public enum ProgramPosition: Hashable, Sendable {
    /// Before the first week; `days` until it starts (1 = tomorrow).
    case before(days: Int)
    /// In week n (1-based).
    case week(Int)
    /// In the review days after the last week; `day` is 1-based.
    case review(day: Int)
    /// After the last week and the review days.
    case after
}

/// A program's plan (JSON in `Program.planData`). Read leniently; a plan from a newer George
/// (`isNewerFormat`) is shown but never written back.
public struct ProgramPlan: Codable, Hashable, Sendable {
    /// The newest format this build reads and writes.
    public static let currentVersion = 1

    /// The format the plan was read from (`currentVersion` for a new plan).
    public var version: Int
    /// The import's `program_key`: how a re-import finds the program.
    public var key: String?
    /// The first day of week 1, a local calendar day ("2027-03-01").
    public var start: String?
    public var weekCount: Int?
    /// The last day of the plan including the review days ("2027-03-29"); optional.
    public var end: String?
    /// Only weeks with a kind other than normal or with a label.
    public var specialWeeks: [PlanWeek]
    /// The intensity guide: at most one entry per phase kind.
    public var zones: [ZoneGuide]
    /// The import's `workout_key` → template id.
    public var templateKeys: [String: UUID]

    public init(version: Int = ProgramPlan.currentVersion, key: String? = nil, start: String? = nil, weekCount: Int? = nil,
                end: String? = nil, specialWeeks: [PlanWeek] = [], zones: [ZoneGuide] = [], templateKeys: [String: UUID] = [:]) {
        self.version = version
        self.key = key
        self.start = start
        self.weekCount = weekCount
        self.end = end
        self.specialWeeks = specialWeeks
        self.zones = zones
        self.templateKeys = templateKeys
    }

    enum CodingKeys: String, CodingKey { case version, key, start, weekCount, end, specialWeeks, zones, templateKeys }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = (try? c.decodeIfPresent(Int.self, forKey: .version)) ?? 1
        key = try? c.decodeIfPresent(String.self, forKey: .key)
        start = try? c.decodeIfPresent(String.self, forKey: .start)
        weekCount = try? c.decodeIfPresent(Int.self, forKey: .weekCount)
        end = try? c.decodeIfPresent(String.self, forKey: .end)
        specialWeeks = (try? c.decodeIfPresent([PlanWeek].self, forKey: .specialWeeks)) ?? []
        zones = (try? c.decodeIfPresent([ZoneGuide].self, forKey: .zones)) ?? []
        // One unreadable id costs that key only, not the whole map.
        let keys = (try? c.decodeIfPresent([String: String].self, forKey: .templateKeys)) ?? [:]
        templateKeys = keys.compactMapValues { UUID(uuidString: $0) }
    }

    // MARK: Storage

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    /// The plan stored in `data`; nil when there is none or it can't be read.
    public static func decode(_ data: Data?) -> ProgramPlan? {
        guard let data, !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(ProgramPlan.self, from: data)
    }

    /// The stored form; nil when it can't be encoded (never empty data that would erase a plan).
    public func encoded() -> Data? {
        try? ProgramPlan.encoder.encode(self)
    }

    /// Written by a newer George: show it, but don't edit or replace it (the import refuses).
    public var isNewerFormat: Bool { version > ProgramPlan.currentVersion }

    /// Whether the plan holds anything a session is resolved with: a start, a week count, special
    /// weeks or an intensity guide. A plan with only the import's keys (`program_key`, the
    /// `workout_key` map) is there for a re-import to find the program again: its workouts behave as
    /// without a plan – plain sessions, no `origin`, still format 2.
    public var shapesSessions: Bool {
        start != nil || weekCount != nil || !specialWeeks.isEmpty || !zones.isEmpty
    }

    // MARK: Calendar

    /// The first day of week 1 (start of that day in `calendar`); nil without a readable start.
    public func startDate(calendar: Calendar = .current) -> Date? {
        start.flatMap { ProgramPlan.day($0, calendar: calendar) }
    }

    /// The last day of the plan (start of that day); nil without a readable end.
    public func endDate(calendar: Calendar = .current) -> Date? {
        end.flatMap { ProgramPlan.day($0, calendar: calendar) }
    }

    /// Where `date` falls. Weeks are 7-day blocks from the start day, whatever weekday the locale
    /// starts its weeks on; days after the last week up to `end` are review days. Nil without a start.
    public func position(on date: Date, calendar: Calendar = .current) -> ProgramPosition? {
        guard let first = startDate(calendar: calendar) else { return nil }
        let day = calendar.startOfDay(for: date)
        let days = calendar.dateComponents([.day], from: first, to: day).day ?? 0
        if days < 0 { return .before(days: -days) }
        let week = days / 7 + 1
        let endDay = endDate(calendar: calendar)
        if let weekCount, weekCount > 0 {
            if week <= weekCount { return .week(week) }
            if let endDay, day <= endDay { return .review(day: days - weekCount * 7 + 1) }
            return .after
        }
        if let endDay, day > endDay { return .after }
        return .week(week)
    }

    /// Normal unless the plan says otherwise.
    public func kind(ofWeek week: Int) -> WeekKind {
        specialWeeks.first { $0.week == week }?.kind ?? .normal
    }

    /// The week's label ("Test week"), when it has one.
    public func label(ofWeek week: Int) -> String? {
        guard let label = specialWeeks.first(where: { $0.week == week })?.label?.trimmingCharacters(in: .whitespacesAndNewlines),
              !label.isEmpty else { return nil }
        return label
    }

    /// "Week 7 of 12 · Deload", "Week 3" – the label wins over the kind's name.
    public func title(ofWeek week: Int) -> String {
        var text = "Week \(week)"
        if let weekCount, weekCount > 0 { text += " of \(weekCount)" }
        let kind = kind(ofWeek: week)
        if let extra = label(ofWeek: week) ?? (kind == .normal ? nil : kind.displayName) { text += " · \(extra)" }
        return text
    }

    /// The days of a week: from its first day to the first day of the next (DST-safe calendar days).
    public func dates(ofWeek week: Int, calendar: Calendar = .current) -> DateInterval? {
        guard week >= 1, let first = startDate(calendar: calendar) else { return nil }
        let begin = calendar.addingDays(7 * (week - 1), to: first)
        let end = calendar.addingDays(7 * week, to: first)
        guard end > begin else { return nil }
        return DateInterval(start: begin, end: end)
    }

    /// The plan moved by whole weeks so that week 1 is the week of `date` (starting on the weekday the
    /// plan starts on), its end moving along – for a sample written for fixed dates, which would
    /// otherwise read "Plan ended" or start months ahead. Unchanged without a readable start.
    public func movedToWeek(of date: Date, calendar: Calendar = .current) -> ProgramPlan {
        guard let first = startDate(calendar: calendar) else { return self }
        let days = calendar.daysBetween(first, date)
        let shift = days - ((days % 7) + 7) % 7
        func text(_ day: Date) -> String {
            let c = calendar.dateComponents([.year, .month, .day], from: calendar.addingDays(shift, to: day))
            return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        }
        var moved = self
        moved.start = text(first)
        if let end = endDate(calendar: calendar) { moved.end = text(end) }
        return moved
    }

    /// The intensity guide for a phase kind.
    public func guide(for kind: PhaseKind) -> ZoneGuide? {
        zones.first { $0.kind == kind }
    }

    /// Deload and test weeks: they never count as "last time" for progression and are never judged.
    public var excludedFromProgression: Set<Int> {
        Set(specialWeeks.filter { $0.kind != .normal }.map(\.week))
    }

    /// For a duplicated program: template ids mapped old → new (keys of templates that weren't
    /// copied go), and no `key` – the copy is a new program, so a re-import never updates it by key.
    public func remapped(templates: [UUID: UUID]) -> ProgramPlan {
        var copy = self
        copy.key = nil
        copy.templateKeys = templateKeys.compactMapValues { templates[$0] }
        return copy
    }

    /// "2027-03-01" (also "2027-3-1") as the start of that day in `calendar`; nil for anything else.
    static func day(_ text: String, calendar: Calendar) -> Date? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), (1...31).contains(day) else { return nil }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = 12
        guard let noon = calendar.date(from: components) else { return nil }
        // 31 February rolls over into March: not a day.
        let check = calendar.dateComponents([.year, .month, .day], from: noon)
        guard check.year == year, check.month == month, check.day == day else { return nil }
        return calendar.startOfDay(for: noon)
    }
}
