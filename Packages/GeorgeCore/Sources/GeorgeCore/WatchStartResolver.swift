import Foundation

/// A workout the watch can start (App Intents, the Action button, Home's Start), with the command
/// the phone gets for it.
public struct WatchStartChoice: Hashable, Identifiable, Sendable {
    /// "session-<id>", "template-<id>", or "open" for Open George.
    public var id: String
    public var title: String
    /// "Today · W9", "6 exercises · ~55 min".
    public var subtitle: String
    public var kind: WorkoutKind
    /// Nil for Open George: nothing to start yet.
    public var command: WatchCommand?
    /// The workout a plain "Start" means: today's planned one, else the suggested template.
    public var isNext: Bool

    public init(id: String, title: String, subtitle: String, kind: WorkoutKind, command: WatchCommand?, isNext: Bool = false) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.kind = kind
        self.command = command
        self.isNext = isNext
    }
}

/// What the watch offers to start, from the phone's last snapshot – the same order everywhere: the
/// next workout first (today's planned session, else the suggested template), then the rest of
/// today's plan, the templates (suggested first, then in the phone's order) and other planned days.
public enum WatchStartResolver {
    public static let maxChoices = 5

    public static func choices(snapshot: WatchSnapshot?, now: Date = Date(), calendar: Calendar = .current) -> [WatchStartChoice] {
        guard let snapshot, !(snapshot.upcoming.isEmpty && snapshot.templates.isEmpty) else { return [openGeorge] }
        let today = snapshot.upcoming.filter { SnapshotTiming.plan($0.date, on: now, calendar: calendar) == .today }
        let otherDays = snapshot.upcoming.filter { SnapshotTiming.plan($0.date, on: now, calendar: calendar) != .today }
        let templates = snapshot.templates.filter(\.isSuggested) + snapshot.templates.filter { !$0.isSuggested }

        var result = today.map { choice(for: $0, now: now, calendar: calendar) }
            + templates.map(choice(for:))
            + otherDays.map { choice(for: $0, now: now, calendar: calendar) }
        // Today's plan comes first by itself; without one the suggested template is next.
        if let first = result.first, today.first != nil || templates.first?.isSuggested == true {
            result[0] = WatchStartChoice(id: first.id, title: first.title, subtitle: first.subtitle, kind: first.kind,
                                         command: first.command, isNext: true)
        }
        return Array(result.prefix(maxChoices))
    }

    /// Nothing to start on the watch yet: the plan lives on the iPhone.
    public static let openGeorge = WatchStartChoice(id: "open", title: "Open George", subtitle: "Plan a workout on your iPhone",
                                                    kind: .other, command: nil)

    private static func choice(for session: WatchSessionSummary, now: Date, calendar: Calendar) -> WatchStartChoice {
        let day: String
        switch SnapshotTiming.plan(session.date, on: now, calendar: calendar) {
        case .today: day = "Today"
        case .missed(let date): day = "Missed · \(weekday(of: date, calendar: calendar))"
        case .later(let date): day = weekday(of: date, calendar: calendar)
        }
        let subtitle = [session.stageLabel, day].compactMap { $0 }.joined(separator: " · ")
        return WatchStartChoice(id: "session-\(session.id.uuidString)", title: session.title, subtitle: subtitle,
                                kind: session.kind, command: .startSession(session.id))
    }

    /// "W9 · 6 exercises · ~110 min": the week a Start uses (plan templates) first, as Home lists it.
    private static func choice(for template: WatchTemplate) -> WatchStartChoice {
        var parts = [template.stageLabel].compactMap { $0 }
        if !template.subtitle.isEmpty {
            parts.append(template.subtitle)
        } else {
            if template.exerciseCount > 0 {
                parts.append("\(template.exerciseCount) exercise\(template.exerciseCount == 1 ? "" : "s")")
            }
            if template.estimatedMinutes > 0 { parts.append("~\(template.estimatedMinutes) min") }
        }
        return WatchStartChoice(id: "template-\(template.id.uuidString)", title: template.name, subtitle: parts.joined(separator: " · "),
                                kind: template.kind, command: .startTemplate(template.id))
    }

    /// "Mon"… in English, whatever the device's language (George's words are English).
    private static func weekday(of date: Date, calendar: Calendar) -> String {
        let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        let index = calendar.component(.weekday, from: date) - 1
        return names.indices.contains(index) ? names[index] : ""
    }
}
