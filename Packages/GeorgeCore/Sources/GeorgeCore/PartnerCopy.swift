import Foundation

// What George tells the person about their circle: local notifications after a sync brought news
// (best effort – CloudKit's silent push wakes the sync engine) and the Monday recap. Plain English,
// facts only, nothing that shames a pause. A circle's notifications share the zone's thread.

/// News in a partner's day record worth a notification.
public enum PartnerEvent: Hashable, Sendable {
    case finishedWorkout(user: String, day: String, count: Int, goal: PartnerGoal?)
    case newRecords(user: String, day: String, count: Int, highlight: PartnerHighlight?)

    public var user: String {
        switch self {
        case .finishedWorkout(let user, _, _, _), .newRecords(let user, _, _, _): return user
        }
    }

    /// What changed from `old` (nil: the record is new) to `new`. Only for a day within one day of
    /// the viewer's `today` (partners may be a time zone apart), so a first sync of 12 weeks or an
    /// edit of last month stays quiet.
    public static func events(old: PartnerRecords.Day?, new: PartnerRecords.Day, today: String) -> [PartnerEvent] {
        guard let offset = PartnerRecords.days(from: new.day, to: today), abs(offset) <= 1 else { return [] }
        if let old, old.user != new.user || old.day != new.day { return [] }
        var events: [PartnerEvent] = []
        // A number that was just turned on (shared now, not before) is no news.
        let added: Int
        if let count = new.sessions, old == nil || old?.sessions != nil {
            added = count - (old?.sessions ?? 0)
        } else if new.workoutDay == true, old.map({ $0.workoutDay == false }) ?? (new.sessions == nil) {
            added = 1
        } else {
            added = 0
        }
        if added > 0 { events.append(.finishedWorkout(user: new.user, day: new.day, count: added, goal: new.goal)) }
        let records = old == nil || old?.records != nil ? (new.records ?? 0) - (old?.records ?? 0) : 0
        if records > 0 {
            events.append(.newRecords(user: new.user, day: new.day, count: records, highlight: records == 1 ? new.highlights?.first : nil))
        }
        return events
    }
}

/// A local notification: the circle's name as title, one line as body.
public struct PartnerNotice: Hashable, Sendable {
    /// `UNNotificationCategory` identifier for every partner notification.
    public static let category = "george.partner"

    public var title: String
    public var body: String
    /// The circle's zone name: one thread per circle.
    public var threadID: String

    public init(title: String, body: String, threadID: String) {
        self.title = title
        self.body = body
        self.threadID = threadID
    }
}

public enum PartnerCopy {
    /// "Alex", "Alex and Sam", "Alex, Sam and Kim".
    public static func list(_ names: [String]) -> String {
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        default: return names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
        }
    }

    /// "Sam finished a workout – 3 of 4 this week", "… – weekly goal met", "Sam finished 2 workouts".
    public static func finishedWorkout(name: String, count: Int = 1, goal: PartnerGoal? = nil) -> String {
        var text = count <= 1 ? "\(name) finished a workout" : "\(name) finished \(count) workouts"
        if let goal {
            switch goal.state {
            case .met?: text += " – weekly goal met"
            case .onBreak?, nil: break
            default: if goal.goal > 0 { text += " – " + goal.progressText }
            }
        }
        return text
    }

    /// "Sam set a new record: Bench Press – heaviest weight", "Sam set 2 new records".
    public static func newRecords(name: String, count: Int, highlight: PartnerHighlight? = nil) -> String {
        if count <= 1 { return "\(name) set a new record" + (highlight.map { ": " + $0.text } ?? "") }
        return "\(name) set \(count) new records"
    }

    /// "You were overtaken in Most workout days · 7 days – Alex is ahead".
    public static func overtaken(in title: String, by names: [String]) -> String {
        let who = list(names)
        guard !who.isEmpty else { return "You were overtaken in \(title)" }
        return "You were overtaken in \(title) – \(who) \(names.count == 1 ? "is" : "are") ahead"
    }

    /// "High five from Alex"
    public static func cheer(_ kind: PartnerCheer.Kind, from name: String) -> String {
        kind.receivedText(from: name)
    }

    /// "Alex sent you a workout: Upper A" (to one partner), "Alex shared a workout: Upper A" (to all).
    public static func sharedWorkout(_ workout: PartnerRecords.SharedWorkout, from name: String) -> String {
        (workout.to == nil ? "\(name) shared a workout: " : "\(name) sent you a workout: ") + workout.shownTitle
    }

    /// A workout sent to `me` (or to everyone) as a notification of `circle`; nil when it isn't for `me`.
    public static func notice(for workout: PartnerRecords.SharedWorkout, me: String, circle: PartnerRecords.Circle,
                              name: (String) -> String) -> PartnerNotice? {
        guard workout.isFor(me) else { return nil }
        return PartnerNotice(title: PartnerNames.shown(circle.name, fallback: PartnerNames.circleFallback),
                             body: sharedWorkout(workout, from: name(workout.from)), threadID: circle.zoneName)
    }

    /// "Alex started Most workout days · 7 days – are you in?"
    public static func challengeStarted(by name: String, title: String) -> String {
        "\(name) started \(title) – are you in?"
    }

    /// "Most workout days · 7 days is over – Alex won with 5 workout days"
    public static func challengeFinished(_ state: PartnerChallenge.State, me: String, name: (String) -> String, unit: WeightUnit = .kg) -> String {
        "\(state.challenge.title) is over – " + state.progressText(me: me, name: name, unit: unit)
    }

    /// The line for an event; `name` gives display names.
    public static func text(for event: PartnerEvent, name: (String) -> String) -> String {
        switch event {
        case let .finishedWorkout(user, _, count, goal): return finishedWorkout(name: name(user), count: count, goal: goal)
        case let .newRecords(user, _, count, highlight): return newRecords(name: name(user), count: count, highlight: highlight)
        }
    }

    /// An event as a notification of `circle` (its name filtered again: it came from the owner's device).
    public static func notice(for event: PartnerEvent, circle: PartnerRecords.Circle, name: (String) -> String) -> PartnerNotice {
        PartnerNotice(title: PartnerNames.shown(circle.name, fallback: PartnerNames.circleFallback), body: text(for: event, name: name),
                      threadID: circle.zoneName)
    }

    /// A cheer someone sent as a notification of `circle` ("High five from Alex"); nil for a kind a
    /// newer app added.
    public static func notice(for cheer: PartnerRecords.Cheer, circle: PartnerRecords.Circle, name: (String) -> String) -> PartnerNotice? {
        guard let kind = cheer.kind else { return nil }
        return PartnerNotice(title: PartnerNames.shown(circle.name, fallback: PartnerNames.circleFallback),
                             body: kind.receivedText(from: name(cheer.from)), threadID: circle.zoneName)
    }

    // MARK: - Reporting (App Review 1.2)

    public static let reportSubject = "Report in George partners"

    /// The mail to the support address: circle and member as they show, and the date. Nothing else
    /// leaves the device; the person adds what happened.
    public static func reportBody(circleName: String, memberName: String, now: Date, timeZone: TimeZone = .current) -> String {
        """
        Circle: \(circleName)
        Member: \(memberName)
        Date: \(ExchangeDate.day(now, timeZone: timeZone))

        What happened:

        """
    }
}

/// The Monday recap: last week of everyone in a circle, one line.
public struct PartnerRecap: Hashable, Sendable {
    public struct Line: Hashable, Sendable, Identifiable {
        public var id: String { user }
        public var user: String
        /// Workout days; nil when not shared.
        public var days: Int?
        /// The weekly goal, when shared.
        public var goal: Int?
        public var goalMet: Bool
        public var workouts: Int?
        public var minutes: Int?
    }

    /// The recapped week's first day ("2026-12-14").
    public var weekStart: String
    /// The viewer first, then by workout days.
    public var lines: [Line]

    public var workoutsTogether: Int { lines.reduce(0) { $0 + ($1.workouts ?? 0) } }
    public var minutesTogether: Int { lines.reduce(0) { $0 + ($1.minutes ?? 0) } }

    /// "Last week in Gym crew"
    public static func title(circleName: String) -> String { "Last week in \(circleName)" }

    /// "You: 4 of 4 days, goal met · Sam: 3 of 4 days · Alex: 2 days. 9 workouts together."
    public func body(name: (String) -> String) -> String {
        let parts = lines.compactMap { line -> String? in
            guard let days = line.days else { return nil }
            let dayWord = days == 1 ? "day" : "days"
            var text = name(line.user) + ": "
            if let goal = line.goal, goal > 0 { text += "\(days) of \(goal) \(goal == 1 ? "day" : "days")" } else { text += "\(days) \(dayWord)" }
            if line.goalMet { text += ", goal met" }
            return text
        }
        var body = parts.joined(separator: " · ")
        let together = workoutsTogether
        if together > 0 {
            body += (body.isEmpty ? "" : ". ") + (together == 1 ? "1 workout together." : "\(together) workouts together.")
        } else if !body.isEmpty {
            body += "."
        }
        return body
    }

    /// The week before the one containing `now` (in `calendar`, the circle's week). Nil when nobody
    /// shared anything for it.
    public static func lastWeek(days: [PartnerRecords.Day], members: [String: PartnerRecords.Member], me: String,
                                now: Date, calendar: Calendar) -> PartnerRecap? {
        let start = calendar.addingWeeks(-1, to: calendar.weekStart(for: now))
        return week(starting: PartnerRecords.dayKey(for: start, calendar: calendar), days: days, members: members, me: me)
    }

    /// The 7 days from `weekStart`, for every member with a day record in them.
    public static func week(starting weekStart: String, days: [PartnerRecords.Day], members: [String: PartnerRecords.Member],
                            me: String) -> PartnerRecap? {
        guard let last = BinisoftExchange.day(weekStart, adding: 6) else { return nil }
        let inWeek = days.filter { $0.day >= weekStart && $0.day <= last && members[$0.user] != nil }
        var lines: [Line] = []
        for (user, list) in Dictionary(grouping: inWeek, by: \.user) {
            let sorted = list.sorted { $0.day < $1.day }
            let sharesDays = sorted.contains { $0.workoutDay != nil }
            let goal = sorted.last { $0.goal != nil }?.goal
            let workouts = sorted.contains { $0.sessions != nil } ? sorted.reduce(0) { $0 + ($1.sessions ?? 0) } : nil
            let minutes = sorted.contains { $0.minutes != nil } ? sorted.reduce(0) { $0 + ($1.minutes ?? 0) } : nil
            // The week's latest goal is how it ended (`PartnerSummary` closes a week on its last day).
            lines.append(Line(user: user, days: sharesDays ? sorted.filter { $0.workoutDay == true }.count : nil,
                              goal: goal?.goal, goalMet: goal?.state == .met, workouts: workouts, minutes: minutes))
        }
        guard lines.contains(where: { $0.days != nil || $0.workouts != nil }) else { return nil }
        lines.sort { a, b in
            if (a.user == me) != (b.user == me) { return a.user == me }
            if (a.days ?? -1) != (b.days ?? -1) { return (a.days ?? -1) > (b.days ?? -1) }
            return (members[a.user]?.displayName ?? a.user) < (members[b.user]?.displayName ?? b.user)
        }
        return PartnerRecap(weekStart: weekStart, lines: lines)
    }

    /// When the next recap is due: the next week start (in `calendar`) at `hour`, after `date`.
    public static func nextDelivery(after date: Date, calendar: Calendar, hour: Int = 9) -> Date {
        let thisWeek = calendar.weekStart(for: date)
        let candidate = calendar.date(bySettingHour: max(0, min(23, hour)), minute: 0, second: 0, of: thisWeek) ?? thisWeek
        if candidate > date { return candidate }
        let next = calendar.addingWeeks(1, to: thisWeek)
        return calendar.date(bySettingHour: max(0, min(23, hour)), minute: 0, second: 0, of: next) ?? next
    }
}
