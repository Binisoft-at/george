import Foundation

/// When George's widgets matter in a Smart Stack: a running workout above everything, today's
/// planned workout around the time the owner trains (the training reminder's time) and lower the rest
/// of the day, a suggestion lower still, and little once today's workout is done. No location clues.
public enum WidgetRelevanceRule {
    /// iPhone scores (`TimelineEntryRelevance`): only their order matters to the system.
    public enum Score {
        public static let live: Float = 100
        public static let plannedInWindow: Float = 90
        public static let suggestionInWindow: Float = 60
        public static let plannedToday: Float = 40
        public static let doneRecently: Float = 30
        public static let suggestion: Float = 20
        public static let doneEarlier: Float = 5
        public static let idle: Float = 0
    }

    /// The iPhone's peak starts this long before the training time…
    public static let leadTime: TimeInterval = 60 * 60
    /// …and lasts this long.
    public static let peakLength: TimeInterval = 3 * 60 * 60
    /// A workout done today stays of interest this long, then drops low until midnight.
    public static let doneFor: TimeInterval = 3 * 60 * 60
    /// The watch's window starts this long before the training time and lasts `windowLength`.
    public static let watchLeadTime: TimeInterval = 45 * 60
    public static let windowLength: TimeInterval = 3 * 60 * 60
    /// A running workout's window on the watch.
    public static let liveWindow: TimeInterval = 2 * 60 * 60

    /// The iPhone timeline's relevance from `now` until midnight: one entry per change, each valid
    /// until the next (`duration`; 0 for the last). Ends with a reset to nothing at midnight – what
    /// tomorrow holds comes with the app's next snapshot.
    /// - `trainingMinutes`: minutes after midnight the owner trains; nil scores today flat.
    public static func entries(now: Date, isLive: Bool, plannedToday: Bool, hasSuggestion: Bool, doneTodayAt: Date?,
                               trainingMinutes: Int?, calendar: Calendar) -> [(date: Date, score: Float, duration: TimeInterval)] {
        if isLive { return [(date: now, score: Score.live, duration: 0)] }
        let dayStart = calendar.startOfDay(for: now)
        let midnight = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(24 * 60 * 60)

        var points: [(date: Date, score: Float)] = []
        if let done = doneTodayAt, calendar.isDate(done, inSameDayAs: now) {
            let calm = done.addingTimeInterval(doneFor)
            points = now < calm
                ? [(date: now, score: Score.doneRecently), (date: calm, score: Score.doneEarlier)]
                : [(date: now, score: Score.doneEarlier)]
        } else if plannedToday || hasSuggestion {
            let base = plannedToday ? Score.plannedToday : Score.suggestion
            let peak = plannedToday ? Score.plannedInWindow : Score.suggestionInWindow
            if let trainingMinutes {
                let start = dayStart.addingTimeInterval(TimeInterval(trainingMinutes) * 60 - leadTime)
                let end = start.addingTimeInterval(peakLength)
                if now < start {
                    points = [(date: now, score: base), (date: start, score: peak), (date: end, score: base)]
                } else if now < end {
                    points = [(date: now, score: peak), (date: end, score: base)]
                } else {
                    points = [(date: now, score: base)]
                }
            } else {
                points = [(date: now, score: base)]
            }
        } else {
            points = [(date: now, score: Score.idle)]
        }
        // Today only: what lies past midnight belongs to tomorrow's snapshot.
        points = points.filter { $0.date < midnight }
        points.append((date: midnight, score: Score.idle))

        return points.enumerated().map { index, point in
            let duration = index + 1 < points.count ? points[index + 1].date.timeIntervalSince(point.date) : 0
            return (date: point.date, score: point.score, duration: duration)
        }
    }

    /// The kind of a watch window (`RelevantContext.DateKind`: `.live` and `.scheduled` map to
    /// `.scheduled`, `.informational` to `.informational`).
    public enum WindowKind: String, Equatable, Sendable {
        case live, scheduled, informational
    }

    /// The watch's relevance windows (`RelevantContext.date(interval:kind:)`), at most one:
    /// - a running workout: from now for two hours;
    /// - with a training time: from 45 minutes before it for three hours, `.scheduled` for a planned
    ///   workout and `.informational` for a suggestion (today only, never past midnight);
    /// - without one: a planned day from 07:00 to 21:00, `.informational`.
    /// Nothing once today's workout is done or the window is over.
    public static func windows(now: Date, isLive: Bool, plannedToday: Bool, hasSuggestion: Bool, doneTodayAt: Date?,
                               trainingMinutes: Int?, calendar: Calendar) -> [(interval: DateInterval, kind: WindowKind)] {
        if isLive { return [(interval: DateInterval(start: now, duration: liveWindow), kind: .live)] }
        if let done = doneTodayAt, calendar.isDate(done, inSameDayAs: now) { return [] }
        let dayStart = calendar.startOfDay(for: now)
        let midnight = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(24 * 60 * 60)

        let window: (start: Date, end: Date, kind: WindowKind)
        if let trainingMinutes, plannedToday || hasSuggestion {
            let start = dayStart.addingTimeInterval(TimeInterval(trainingMinutes) * 60 - watchLeadTime)
            window = (start: max(dayStart, start), end: min(midnight, start.addingTimeInterval(windowLength)),
                      kind: plannedToday ? WindowKind.scheduled : WindowKind.informational)
        } else if trainingMinutes == nil, plannedToday {
            window = (start: dayStart.addingTimeInterval(7 * 60 * 60), end: dayStart.addingTimeInterval(21 * 60 * 60), kind: WindowKind.informational)
        } else {
            return []
        }
        guard window.end > window.start, window.end > now else { return [] }
        return [(interval: DateInterval(start: window.start, end: window.end), kind: window.kind)]
    }
}
