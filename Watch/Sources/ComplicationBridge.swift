import Foundation
import GeorgeCore
import WidgetKit

/// What the watch-face complications and the Smart Stack show: the running countdown (rest, hold
/// or cardio phase) and the due set while a workout runs, otherwise the next workout and the week.
///
/// The watch app writes it (`ComplicationBridge.write`) to the shared App Group,
/// `<group>/George/complication.json`; the GeorgeWatchWidgets extension reads it. This file is
/// compiled into both targets.
struct ComplicationData: Codable, Hashable, Sendable {
    struct Next: Codable, Hashable, Sendable {
        var title: String
        /// "Planned today", "6 exercises · 45 min".
        var detail: String
        var symbol: String
        /// A session planned for today (not just the program's suggestion), as of `updatedAt`.
        var isToday: Bool
        /// The day the session is planned for (nil for the suggestion). The complication says
        /// "TODAY" or "MISSED · TUE" from it as its timeline moves past midnight.
        var plannedDay: Date? = nil
        /// The workout kind's colour ("#RRGGBB"); nil from older versions.
        var tintHex: String? = nil
    }

    struct Live: Codable, Hashable, Sendable {
        var title: String
        /// The exercise that's due (empty once every set is done).
        var exercise: String
        var symbol: String
        var completedSets: Int
        var totalSets: Int
        /// A running rest – kept for complications written before `countdownStart`/`countdownEnd`.
        var restStartedAt: Date?
        var restEndsAt: Date?
        var isPaused: Bool
        /// The line under the countdown: "8 × 60 kg · 2/4", or what follows a cardio phase
        /// ("Next: Easy 3:00"). Nil from older versions.
        var setLine: String? = nil
        /// Set n of m within the exercise (0 when nothing is due).
        var setNumber: Int? = nil
        var setCount: Int? = nil
        /// The one countdown that runs (`LiveGlance`): a rest, a hold (one side of a per-side hold)
        /// or a cardio phase. Nil while paused or when none runs.
        var countdownStart: Date? = nil
        var countdownEnd: Date? = nil
        /// "rest", "hold" or "phase" (`LiveGlance.Countdown.Kind`).
        var countdownKind: String? = nil
        /// A cardio phase: "Hard 2/4".
        var caption: String? = nil
        /// The state in one short line (`GlanceCopy`): "REST", "HOLD", "HARD 2/4", "PAUSED",
        /// "NOW · SET 2 OF 4".
        var eyebrow: String? = nil
        /// The workout's own colour ("#RRGGBB", its kind's when it has none).
        var tintHex: String? = nil

        /// The running rest as a countdown range (nil without one).
        var restInterval: ClosedRange<Date>? {
            guard let restEndsAt else { return nil }
            return min(restStartedAt ?? restEndsAt, restEndsAt)...restEndsAt
        }
    }

    var next: Next?
    var live: Live?
    var streakWeeks: Int
    /// As counted on the phone (a rescue workout counts double) for the week from `weekStart`.
    var doneDays: Int
    var goal: Int
    /// The week `doneDays` belongs to (nil from older phone versions).
    var weekStart: Date? = nil
    /// One per day of the week from `weekStart`: trained that day. Nil from older versions.
    var dots: [Bool]? = nil
    /// When the owner trains, in minutes after midnight (the training reminder); nil while it's off.
    /// The Smart Stack shows the complication around then.
    var trainingMinutes: Int? = nil
    var updatedAt: Date

    func hasSameContent(as other: ComplicationData?) -> Bool {
        guard var other else { return false }
        other.updatedAt = updatedAt
        return self == other
    }

    /// What the week complication shows is the same.
    func hasSameWeek(as other: ComplicationData) -> Bool {
        streakWeeks == other.streakWeeks && doneDays == other.doneDays && goal == other.goal
            && weekStart == other.weekStart && dots == other.dots
    }

    /// What the Start Workout control says is the same: "Workout" and its symbol while one runs, else
    /// the next workout's name (`WatchNextValue`).
    func hasSameControl(as other: ComplicationData) -> Bool {
        (live == nil) == (other.live == nil) && live?.symbol == other.live?.symbol
            && (next == nil) == (other.next == nil) && next?.title == other.next?.title && next?.symbol == other.next?.symbol
    }

    /// What the Smart Stack windows depend on is the same (`WidgetRelevanceRule.windows`).
    func hasSameRelevance(as other: ComplicationData) -> Bool {
        (live == nil) == (other.live == nil) && (next == nil) == (other.next == nil)
            && next?.plannedDay == other.next?.plannedDay && trainingMinutes == other.trainingMinutes
            && dots == other.dots
    }

    static let placeholder = ComplicationData(
        next: Next(title: "Upper Body", detail: "6 exercises · 45 min", symbol: "dumbbell.fill", isToday: false,
                   tintHex: WorkoutKind.gym.colorHex),
        live: nil, streakWeeks: 4, doneDays: 2, goal: 3,
        dots: [true, false, true, false, false, false, false], updatedAt: Date()
    )
}

extension ComplicationData {
    /// Built from what the phone sent: the running workout first (as GeorgeCore's `LiveGlance` sees
    /// it, like the iPhone's Live Activity), then today's planned session or the program's suggested
    /// template. `now` only picks the running cardio phase and hold side.
    init(snapshot: WatchSnapshot?, live: WatchLiveState?, now: Date = Date()) {
        var liveData: Live?
        if let live {
            let glance = LiveGlance.make(live, now: now)
            let countdown = glance.countdown
            let rest = countdown?.kind == .rest ? countdown : nil
            liveData = Live(
                title: live.title, exercise: glance.exercise, symbol: live.kind.symbol,
                completedSets: glance.completedSets, totalSets: glance.totalSets,
                restStartedAt: rest?.start, restEndsAt: rest?.end, isPaused: glance.isPaused,
                setLine: Self.setLine(of: glance), setNumber: glance.setNumber, setCount: glance.setCount,
                countdownStart: countdown?.start, countdownEnd: countdown?.end, countdownKind: countdown?.kind.rawValue,
                caption: glance.caption, eyebrow: glance.eyebrow,
                tintHex: live.colorHex ?? live.kind.colorHex
            )
        }

        var next: Next?
        if let today = snapshot?.upcoming.first(where: { Calendar.current.isDate($0.date, inSameDayAs: now) }) {
            next = Next(title: today.title, detail: "Planned today", symbol: today.kind.symbol, isToday: true,
                        plannedDay: Calendar.current.startOfDay(for: today.date), tintHex: today.kind.colorHex)
        } else if let template = snapshot?.templates.first(where: \.isSuggested) ?? snapshot?.templates.first {
            var parts: [String] = []
            if template.exerciseCount > 0 { parts.append("\(template.exerciseCount) exercise\(template.exerciseCount == 1 ? "" : "s")") }
            if template.estimatedMinutes > 0 { parts.append("\(template.estimatedMinutes) min") }
            next = Next(title: template.name, detail: parts.joined(separator: " · "), symbol: template.kind.symbol, isToday: false,
                        tintHex: template.kind.colorHex)
        }

        self.init(
            next: next, live: liveData,
            streakWeeks: snapshot?.streak?.weeks ?? 0,
            doneDays: snapshot?.streak?.doneDays ?? 0,
            goal: snapshot?.streak?.goal ?? 0,
            weekStart: snapshot?.streak?.weekStart,
            dots: snapshot?.streak?.dots,
            trainingMinutes: snapshot?.trainingMinutes,
            updatedAt: now
        )
    }

    /// "8 × 60 kg · 2/4"; during a cardio phase what follows it ("Next: Easy 3:00").
    private static func setLine(of glance: LiveGlance) -> String {
        if glance.caption != nil, let next = glance.nextLine { return next }
        var parts: [String] = []
        if !glance.setLine.isEmpty { parts.append(glance.setLine) }
        if glance.setCount > 1 { parts.append("\(glance.setNumber)/\(glance.setCount)") }
        return parts.joined(separator: " · ")
    }

    /// Days done in the week that contains `date`: 0 once the snapshot's week is over (the
    /// timeline's midnight entry on a Monday shows a new week, not last week's "3 of 3").
    func doneDays(on date: Date, calendar: Calendar = .current) -> Int {
        SnapshotTiming.doneDays(doneDays, weekStart: weekStart, on: date, calendar: calendar)
    }

    /// The week's dots as of `date` (all open once the snapshot's week is over); nil from older phones.
    func dots(on date: Date, calendar: Calendar = .current) -> [Bool]? {
        guard let dots else { return nil }
        return SnapshotTiming.dots(dots, weekStart: weekStart, on: date, calendar: calendar)
    }

    /// Where `date`'s day sits in the week's dots (nil without a week start or outside the week).
    func dayIndex(of date: Date, calendar: Calendar = .current) -> Int? {
        guard let weekStart else { return nil }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: weekStart), to: calendar.startOfDay(for: date)).day ?? -1
        return (0..<7).contains(days) ? days : nil
    }

    /// A session is planned for `date`'s day (not just the program's suggestion).
    func isPlannedToday(on date: Date, calendar: Calendar = .current) -> Bool {
        guard let plannedDay = next?.plannedDay else { return false }
        return SnapshotTiming.plan(plannedDay, on: date, calendar: calendar) == .today
    }

    /// `date`'s day is trained already and nothing is still planned for it: the Smart Stack can let
    /// the complication rest.
    func trainedToday(on date: Date, calendar: Calendar = .current) -> Bool {
        guard !isPlannedToday(on: date, calendar: calendar), let index = dayIndex(of: date, calendar: calendar),
              let week = self.dots(on: date, calendar: calendar), index < week.count else { return false }
        return week[index]
    }
}

extension ComplicationData.Next {
    /// "TODAY", "MISSED · TUE" or "UP NEXT" as of `date` (a timeline entry after midnight).
    func eyebrow(on date: Date, updatedAt: Date, calendar: Calendar = .current) -> String {
        guard let plannedDay else {
            // Written by an older version: planned for the day it was written.
            return isToday && calendar.isDate(updatedAt, inSameDayAs: date) ? "TODAY" : GlanceCopy.upNext
        }
        switch SnapshotTiming.plan(plannedDay, on: date, calendar: calendar) {
        case .today: return "TODAY"
        case .missed(let day): return "MISSED · \(Self.weekday(day))"
        case .later(let day): return Self.weekday(day)
        }
    }

    /// The circular complication's word under the symbol: "TODAY", the planned weekday ("TUE"),
    /// or "NEXT" for the program's suggestion.
    func dayLabel(on date: Date, calendar: Calendar = .current) -> String {
        guard let plannedDay else { return GlanceCopy.next }
        switch SnapshotTiming.plan(plannedDay, on: date, calendar: calendar) {
        case .today: return "TODAY"
        case .missed(let day), .later(let day): return Self.weekday(day)
        }
    }

    private static func weekday(_ day: Date) -> String {
        day.formatted(.dateTime.weekday(.abbreviated)).uppercased()
    }
}

enum ComplicationBridge {
    /// The complication's widget kind (for targeted reloads).
    static let kind = "GeorgeComplication"
    /// The This Week complication's widget kind.
    static let weekKind = "GeorgeWeek"
    /// The Start Workout control's kind (Control Center and the Smart Stack).
    static let controlKind = "WatchStartControl"
    private static let folderName = "George"
    private static let fileName = "complication.json"
    private static let groupKey = "SharedAppGroup"

    @MainActor private static var lastWritten: ComplicationData?

    /// Call whenever the phone's snapshot or the live workout changed. Writes only when what the
    /// complications show changed, then reloads them (the budget for reloads is small: the week
    /// complication only when the week changed) and asks the Smart Stack for new windows when
    /// what they depend on changed.
    @MainActor
    static func write(snapshot: WatchSnapshot?, live: WatchLiveState?) {
        let data = ComplicationData(snapshot: snapshot, live: live)
        guard !data.hasSameContent(as: lastWritten), let url = fileURL else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(data).write(to: url, options: .atomic)
            let previous = lastWritten
            lastWritten = data
            let center = WidgetCenter.shared
            center.reloadTimelines(ofKind: kind)
            if previous.map({ !data.hasSameWeek(as: $0) }) ?? true {
                center.reloadTimelines(ofKind: weekKind)
            }
            if previous.map({ !data.hasSameRelevance(as: $0) }) ?? true {
                center.invalidateRelevance(ofKind: kind)
            }
            if previous.map({ !data.hasSameControl(as: $0) }) ?? true {
                ControlCenter.shared.reloadControls(ofKind: controlKind)
            }
        } catch {
            // No App Group in unsigned builds: the complication shows its placeholder.
        }
    }

    static func read() -> ComplicationData? {
        guard let url = fileURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(ComplicationData.self, from: data)
    }

    /// `<group>/George/complication.json`; nil without an App Group (unsigned builds).
    static var fileURL: URL? {
        guard let group = appGroup,
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return root.appendingPathComponent(folderName, isDirectory: true).appendingPathComponent(fileName)
    }

    /// From Info.plist (`SharedAppGroup` = $(SHARED_APP_GROUP)). The watch app falls back to its
    /// embedded widget extension's Info.plist, which always carries the key.
    private static let appGroup: String? = {
        if let group = clean(Bundle.main.object(forInfoDictionaryKey: groupKey)) { return group }
        guard let plugIns = Bundle.main.builtInPlugInsURL,
              let items = try? FileManager.default.contentsOfDirectory(at: plugIns, includingPropertiesForKeys: nil) else { return nil }
        for item in items where item.pathExtension == "appex" {
            if let group = clean(Bundle(url: item)?.object(forInfoDictionaryKey: groupKey)) { return group }
        }
        return nil
    }()

    private static func clean(_ value: Any?) -> String? {
        guard let text = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty, !text.contains("$(") else { return nil }
        return text
    }
}
