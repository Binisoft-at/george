#if !os(watchOS)
import Foundation
import BinisoftKitCore
import GeorgeCore
#if os(iOS)
import WidgetKit
#endif

/// The kinds of George's widgets and controls. Never renamed: a widget or control someone placed is
/// found again by its kind.
enum WidgetKinds {
    static let nextWorkout = "NextWorkout"
    /// This Week (the kind keeps the widget's first name).
    static let streak = "Streak"
    static let startControl = "StartWorkoutControl"
    static let nextSetControl = "NextSetControl"
    static let skipRestControl = "SkipRestControl"
    /// The configurable Workout widget: one chosen template with its own Start.
    static let workout = "Workout"
}

/// What the Home and Lock Screen widgets and the Start control show. The app writes it to the shared
/// App Group (`<group>/George/widgets.json`, see WidgetBridge); only this small summary goes there.
/// Fields added later are optional, so a snapshot an older build wrote still reads.
struct WidgetSnapshot: Codable, Hashable {
    struct Workout: Codable, Hashable {
        var title: String
        /// "6 exercises · 45 min".
        var detail: String
        var symbol: String
        /// A planned session (true) or the program's suggestion (false).
        var isPlanned: Bool
        var programName: String
        /// The day a planned session is planned for (nil for a suggestion and in older snapshots).
        /// The widget says "Today" or "Missed · Tue" from it as its timeline moves on.
        var plannedDay: Date? = nil
        /// The planned session's or the template's id (`isSession` says which).
        var id: UUID? = nil
        var isSession: Bool? = nil
        /// What a Start runs, one line per exercise ("Bench Press 3 × 8 · 60 kg"), at most four.
        var exercises: [String]? = nil
        /// The workout's own colour, else its kind's ("#RRGGBB").
        var tintHex: String? = nil
        /// Minutes and exercises of what a Start runs (the plan week it picks).
        var minutes: Int? = nil
        var exerciseCount: Int? = nil
    }

    /// The workout done today: the widgets show it until midnight instead of suggesting another.
    struct Done: Codable, Hashable {
        var title: String
        var symbol: String
        var tintHex: String? = nil
        var minutes: Int
        var sets: Int
        var finishedAt: Date
        /// What comes after today ("Next: LOWER · Sat"); no day for the program's rotation.
        var nextTitle: String? = nil
        var nextDay: Date? = nil
    }

    /// One day of the week strip, drawn like Today's (GeorgeCore `WeekAgenda`).
    struct DayMark: Codable, Hashable {
        enum Kind: String, Codable {
            case done, planned, scheduled, missed, none
        }

        var kind: Kind
        /// The planned or scheduled workout's initial.
        var initial: String? = nil
        /// A planned workout's colour.
        var tintHex: String? = nil
        var isToday = false
        /// The day for VoiceOver ("Thursday 17, today, planned Upper").
        var label = ""
    }

    struct Streak: Codable, Hashable {
        var weeks: Int
        var doneDays: Int
        var goal: Int
        var headline: String
        /// One per day of the week, starting at `weekStart`.
        var dots: [Bool]
        var weekStart: Date
        /// Seven marks in the order of `dots` (nil in older snapshots: the dots then stand alone).
        var marks: [DayMark]? = nil
    }

    /// This week's numbers against last week's up to the same weekday.
    struct WeekTotals: Codable, Hashable {
        var weekStart: Date
        var workouts: Int
        var sets: Int
        var volumeKg: Double
        /// Nil when last week had nothing to compare with.
        var workoutsDelta: Int? = nil
        var setsDelta: Int? = nil
        var volumeDeltaKg: Double? = nil
        var unit: WeightUnit = .kg
    }

    /// A coming training day: a planned workout or the program's template for that weekday.
    struct Upcoming: Codable, Hashable {
        var title: String
        var day: Date
        var symbol: String
        var tintHex: String? = nil
        var isPlanned: Bool
    }

    /// The workout running right now (the widget says so instead of suggesting another one).
    struct Live: Codable, Hashable {
        var title: String
        var symbol: String
        var tintHex: String? = nil
        var completedSets: Int? = nil
        var totalSets: Int? = nil
    }

    /// A workout the configurable Workout widget can show and start: one of the app's templates.
    struct Template: Codable, Hashable, Identifiable {
        var id: UUID
        var name: String
        var symbol: String
        /// The template's own colour, else its kind's ("#RRGGBB").
        var tintHex: String? = nil
        /// "6 exercises · ~55 min" (the badge shows the kind).
        var detail: String
        var lastUsedAt: Date? = nil
    }

    var next: Workout?
    var streak: Streak?
    var live: Live?
    var updatedAt: Date
    var doneToday: Done? = nil
    var week: WeekTotals? = nil
    /// At most three, soonest first.
    var upcoming: [Upcoming]? = nil
    /// When the owner trains (the training reminder's time, minutes after midnight); nil while the
    /// reminder is off. Ranks the widgets in a Smart Stack (GeorgeCore `WidgetRelevanceRule`).
    var trainingMinutes: Int? = nil
    /// The templates the Workout widget offers, at most 30, in the order Siri and Shortcuts list them
    /// (the active program's first). Nil from older apps.
    var templates: [Template]? = nil
    /// The owner chose Quiet for George (Settings → Appearance → George): the widgets show no buddy
    /// figure. Nil for Compact and Full and from older apps.
    var buddyQuiet: Bool? = nil
    /// Today is a rest day, as Today's hero says it (`WatchSnapshot.restDay`): Up Next says so on that
    /// day and offers no Start. Nil otherwise and from older apps.
    var restDay: WatchRestDay? = nil

    static let fileName = "widgets.json"
    /// As many templates as the snapshot carries.
    static let templateLimit = 30

    /// The template a Workout widget was set up with; nil once it's deleted.
    func template(id: UUID?) -> Template? {
        guard let id else { return nil }
        return templates?.first { $0.id == id }
    }

    /// Same content apart from the time stamp.
    func hasSameContent(as other: WidgetSnapshot?) -> Bool {
        guard var other else { return false }
        other.updatedAt = updatedAt
        return self == other
    }
}

/// Words the widgets share with the app's snapshot writer – English, whatever the device's language
/// (George's words are English).
enum WidgetWords {
    /// "Sat".
    static func weekday(_ date: Date, calendar: Calendar = .current) -> String {
        var english = calendar
        english.locale = Locale(identifier: "en_US_POSIX")
        let symbols = english.shortWeekdaySymbols
        let index = english.component(.weekday, from: date) - 1
        return symbols.indices.contains(index) ? symbols[index] : ""
    }

    /// "Today", "Tomorrow" or "Sat".
    static func day(_ date: Date, from now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) { return "Tomorrow" }
        return weekday(date, calendar: calendar)
    }

    /// The first letter of a workout's name, for a day's mark.
    static func initial(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() } ?? "•"
    }
}

extension WidgetSnapshot.Streak {
    /// The dots for the week that contains `date` (all open once the snapshot's week is over).
    func dots(on date: Date, calendar: Calendar = .current) -> [Bool] {
        SnapshotTiming.dots(dots, weekStart: weekStart, on: date, calendar: calendar)
    }

    /// Index of `date` in the week (nil outside the snapshot's week).
    func todayIndex(on date: Date, calendar: Calendar = .current) -> Int? {
        guard SnapshotTiming.isInWeek(startingAt: weekStart, date, calendar: calendar) else { return nil }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: weekStart), to: calendar.startOfDay(for: date)).day ?? -1
        return (0..<7).contains(days) ? days : nil
    }

    /// Days done in the week that contains `date`: the snapshot's count while its week runs, 0 once
    /// it is over.
    func doneDays(on date: Date, calendar: Calendar = .current) -> Int {
        SnapshotTiming.doneDays(doneDays, weekStart: weekStart, on: date, calendar: calendar)
    }

    /// The first day of the week that contains `date`: the snapshot's, or a later one once it is over.
    func weekStart(on date: Date, calendar: Calendar = .current) -> Date {
        let start = calendar.startOfDay(for: weekStart)
        let days = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: date)).day ?? 0
        guard days >= 7 else { return start }
        return calendar.date(byAdding: .day, value: days / 7 * 7, to: start) ?? start
    }

    /// One-letter weekday names in the order of `dots`.
    func letters(calendar: Calendar = .current) -> [String] {
        var english = calendar
        english.locale = Locale(identifier: "en_US_POSIX")
        let symbols = english.veryShortWeekdaySymbols
        let first = english.component(.weekday, from: weekStart) - 1
        return (0..<7).map { symbols[(first + $0) % 7] }
    }

    /// The week strip as of `date`, always seven days: today moves with the timeline, a planned day
    /// that passed reads as missed, a new week starts empty, and an older snapshot's dots stand in for
    /// the marks.
    func dayMarks(on date: Date, calendar: Calendar = .current) -> [WidgetSnapshot.DayMark] {
        let start = weekStart(on: date, calendar: calendar)
        // Counted from the week `date` falls in, so a later week rings its today too.
        let offset = calendar.dateComponents([.day], from: start, to: calendar.startOfDay(for: date)).day ?? -1
        let today: Int? = (0..<7).contains(offset) ? offset : nil
        let inWeek = SnapshotTiming.isInWeek(startingAt: weekStart, date, calendar: calendar)
        let stored = inWeek && marks?.count == 7 ? marks : nil
        let done = dots(on: date, calendar: calendar)
        return (0..<7).map { index in
            let old = stored?[index]
            let isToday = index == today
            var kind: WidgetSnapshot.DayMark.Kind = old?.kind ?? (index < done.count && done[index] ? .done : .none)
            if let today, index < today {
                if kind == .planned { kind = .missed } else if kind == .scheduled { kind = .none }
            }
            // The app's own sentence while nothing moved since it wrote it.
            if let old, old.kind == kind, old.isToday == isToday, !old.label.isEmpty { return old }
            var mark = WidgetSnapshot.DayMark(kind: kind, initial: old?.kind == kind ? old?.initial : nil,
                                              tintHex: old?.kind == kind ? old?.tintHex : nil, isToday: isToday)
            let day = calendar.date(byAdding: .day, value: index, to: start) ?? start
            mark.label = Self.label(day: day, mark: mark, calendar: calendar)
            return mark
        }
    }

    /// "Thursday 17, today, trained" – for a day without the app's own sentence.
    private static func label(day: Date, mark: WidgetSnapshot.DayMark, calendar: Calendar) -> String {
        var english = calendar
        english.locale = Locale(identifier: "en_US_POSIX")
        let index = english.component(.weekday, from: day) - 1
        let name = english.weekdaySymbols.indices.contains(index) ? english.weekdaySymbols[index] : ""
        var parts = ["\(name) \(english.component(.day, from: day))"]
        if mark.isToday { parts.append("today") }
        switch mark.kind {
        case .done: parts.append("trained")
        case .planned: parts.append("planned")
        case .missed: parts.append("missed")
        case .scheduled, .none: break
        }
        return parts.joined(separator: ", ")
    }
}

extension WidgetSnapshot.Workout {
    /// "Today", "Missed · Tue" or "Up next" as of `date` – a timeline entry at midnight must not call
    /// yesterday's plan "Today" (GeorgeCore `SnapshotTiming.plan`).
    func caption(on date: Date, updatedAt: Date, calendar: Calendar = .current) -> String {
        guard isPlanned else { return "Up next" }
        guard let plannedDay else {
            // An older snapshot without the day: planned for the day it was written.
            return calendar.isDate(updatedAt, inSameDayAs: date) ? "Today" : "Up next"
        }
        switch SnapshotTiming.plan(plannedDay, on: date, calendar: calendar) {
        case .today: return "Today"
        case .missed(let day): return "Missed · \(WidgetWords.weekday(day, calendar: calendar))"
        case .later: return "Up next"
        }
    }

    /// Planned for the day of `date`.
    func isPlannedToday(on date: Date, updatedAt: Date, calendar: Calendar = .current) -> Bool {
        caption(on: date, updatedAt: updatedAt, calendar: calendar) == "Today"
    }

    /// "~55 min · 6 ex"; the detail line of an older snapshot without the numbers.
    var facts: String {
        var parts: [String] = []
        if let minutes, minutes > 0 { parts.append("~\(minutes) min") }
        if let exerciseCount, exerciseCount > 0 { parts.append("\(exerciseCount) ex") }
        return parts.isEmpty ? detail : parts.joined(separator: " · ")
    }
}

extension WidgetSnapshot.Done {
    /// Done on the day of `date`: a timeline entry at midnight ends the done state.
    func isOn(_ date: Date, calendar: Calendar = .current) -> Bool {
        calendar.isDate(finishedAt, inSameDayAs: date)
    }

    /// "52 min · 17 sets".
    var facts: String {
        var parts: [String] = []
        if minutes > 0 { parts.append("\(minutes) min") }
        if sets > 0 { parts.append(sets == 1 ? "1 set" : "\(sets) sets") }
        return parts.joined(separator: " · ")
    }

    /// "Next: LOWER · Sat"; nil when nothing comes.
    func nextLine(from now: Date, calendar: Calendar = .current) -> String? {
        guard let nextTitle else { return nil }
        guard let nextDay else { return "Next: \(nextTitle)" }
        return "Next: \(nextTitle) · \(WidgetWords.day(nextDay, from: now, calendar: calendar))"
    }
}

extension WidgetSnapshot.Live {
    /// "3 of 17 sets"; nil from an older app.
    var progress: String? {
        guard let completedSets, let totalSets, totalSets > 0 else { return nil }
        return "\(completedSets) of \(totalSets) sets"
    }
}

/// What the Start control shows: "Open Workout" while one runs, else "Start" and the next workout's
/// name. The app reloads the control only when this changes (each logged set changes the snapshot).
struct StartControlLabel: Equatable, Sendable {
    var title: String
    var symbol: String

    static let fallback = StartControlLabel(title: "Start Workout", symbol: "figure.strengthtraining.traditional")

    init(title: String, symbol: String) {
        self.title = title
        self.symbol = symbol
    }

    init(snapshot: WidgetSnapshot?) {
        if let live = snapshot?.live {
            self.init(title: "Open Workout", symbol: live.symbol)
        } else if let next = snapshot?.next {
            self.init(title: "Start \(next.title)", symbol: next.symbol)
        } else {
            self = .fallback
        }
    }
}

extension WidgetSnapshot {
    /// What the widgets lead with as of `date`: the running workout, then today's done one, then
    /// what's next.
    enum Showing: Equatable {
        case live(Live)
        case done(Done)
        /// A rest day: why, and the workout that waits (no Start – it's behind the app).
        case rest(WatchRestDay, next: Workout?)
        case next(Workout)
        case empty
    }

    func showing(on date: Date, calendar: Calendar = .current) -> Showing {
        if let live { return .live(live) }
        if let doneToday, doneToday.isOn(date, calendar: calendar) { return .done(doneToday) }
        if let restDay, restDay.isOn(date, calendar: calendar) { return .rest(restDay, next: next) }
        if let next { return .next(next) }
        return .empty
    }

    /// The states the widgets draw, with neutral sample data: Xcode previews and the widget gallery.
    enum Sample: CaseIterable {
        /// The program's suggestion, nothing planned today.
        case idle
        /// A workout planned for today.
        case today
        case doneToday
        case live
    }

    static func sample(_ sample: Sample, now: Date = Date(), calendar: Calendar = .current) -> WidgetSnapshot {
        let today = calendar.startOfDay(for: now)
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? today
        let todayIndex = max(0, min(6, calendar.dateComponents([.day], from: weekStart, to: today).day ?? 0))
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today) ?? today }
        let upper = WorkoutKind.gym.colorHex
        let mobility = WorkoutKind.mobility.colorHex

        var next = Workout(
            title: "Upper Body", detail: "6 exercises · 55 min", symbol: WorkoutKind.gym.symbol, isPlanned: sample == .today,
            programName: "Strength", plannedDay: sample == .today ? today : nil,
            id: UUID(uuidString: "6B1C1A52-3F0B-4F51-9C55-6E0D2B6A1001"), isSession: sample == .today,
            exercises: ["Bench Press 3 × 8 · 60 kg", "Barbell Row 3 × 8 · 50 kg", "Overhead Press 3 × 10 · 30 kg", "Pull-up 3 × 6"],
            tintHex: upper, minutes: 55, exerciseCount: 6
        )
        if sample == .doneToday {
            next.title = "Lower Body"
            next.exercises = ["Back Squat 4 × 6 · 80 kg", "Romanian Deadlift 3 × 8 · 60 kg", "Walking Lunge 3 × 10", "Plank 3 × 45 s"]
        }

        // Done on two earlier days, the rest as the plan has it.
        var marks: [DayMark] = (0..<7).map { index in
            if index < todayIndex { return DayMark(kind: index % 2 == 0 ? .done : .none) }
            if index == todayIndex + 2 { return DayMark(kind: .planned, initial: "L", tintHex: upper) }
            if index == todayIndex + 4 { return DayMark(kind: .scheduled, initial: "M") }
            return DayMark(kind: .none)
        }
        switch sample {
        case .today: marks[todayIndex] = DayMark(kind: .planned, initial: "U", tintHex: upper)
        case .doneToday: marks[todayIndex] = DayMark(kind: .done)
        case .idle, .live: break
        }
        var dots = marks.map { $0.kind == .done }
        if sample == .live { dots[todayIndex] = false }
        let doneDays = dots.filter { $0 }.count
        for index in marks.indices { marks[index].isToday = index == todayIndex }

        return WidgetSnapshot(
            next: next,
            streak: Streak(weeks: 4, doneDays: doneDays, goal: 3, headline: doneDays >= 3 ? "Goal reached this week" : "\(3 - doneDays) more this week",
                           dots: dots, weekStart: weekStart, marks: marks),
            live: sample == .live ? Live(title: "Upper Body", symbol: WorkoutKind.gym.symbol, tintHex: upper, completedSets: 3, totalSets: 17) : nil,
            updatedAt: now,
            doneToday: sample == .doneToday
                ? Done(title: "Upper Body", symbol: WorkoutKind.gym.symbol, tintHex: upper, minutes: 52, sets: 17,
                       finishedAt: now.addingTimeInterval(-60 * 60), nextTitle: "Lower Body", nextDay: day(2))
                : nil,
            week: WeekTotals(weekStart: weekStart, workouts: doneDays, sets: doneDays * 17, volumeKg: Double(doneDays) * 3_150,
                             workoutsDelta: 1, setsDelta: 6, volumeDeltaKg: 850),
            upcoming: [
                Upcoming(title: "Lower Body", day: day(2), symbol: WorkoutKind.gym.symbol, tintHex: upper, isPlanned: true),
                Upcoming(title: "Mobility", day: day(4), symbol: WorkoutKind.mobility.symbol, tintHex: mobility, isPlanned: false),
                Upcoming(title: "Upper Body", day: day(6), symbol: WorkoutKind.gym.symbol, tintHex: upper, isPlanned: false),
            ],
            trainingMinutes: 17 * 60 + 30,
            templates: sampleTemplates(now: now)
        )
    }

    /// The sample templates; the first is `sample`'s next workout.
    static func sampleTemplates(now: Date = Date()) -> [Template] {
        [
            Template(id: UUID(uuidString: "6B1C1A52-3F0B-4F51-9C55-6E0D2B6A1001") ?? UUID(), name: "Upper Body",
                     symbol: WorkoutKind.gym.symbol, tintHex: WorkoutKind.gym.colorHex, detail: "6 exercises · ~55 min",
                     lastUsedAt: now.addingTimeInterval(-3 * 86_400)),
            Template(id: UUID(uuidString: "6B1C1A52-3F0B-4F51-9C55-6E0D2B6A1002") ?? UUID(), name: "Lower Body",
                     symbol: WorkoutKind.gym.symbol, tintHex: WorkoutKind.gym.colorHex, detail: "5 exercises · ~50 min",
                     lastUsedAt: now.addingTimeInterval(-5 * 86_400)),
            Template(id: UUID(uuidString: "6B1C1A52-3F0B-4F51-9C55-6E0D2B6A1003") ?? UUID(), name: "Easy Run",
                     symbol: WorkoutKind.cardio.symbol, tintHex: WorkoutKind.cardio.colorHex, detail: "1 exercise · ~30 min"),
            Template(id: UUID(uuidString: "6B1C1A52-3F0B-4F51-9C55-6E0D2B6A1004") ?? UUID(), name: "Mobility",
                     symbol: WorkoutKind.mobility.symbol, tintHex: WorkoutKind.mobility.colorHex, detail: "8 exercises · ~20 min"),
        ]
    }
}

/// The widget snapshot in the shared App Group: `<group>/George/widgets.json`.
enum WidgetBridge {
    /// The app's folder in the shared group (the same name as `AppInfo.name`).
    static let appFolder = "George"

    @MainActor private static var lastPublished: WidgetSnapshot?

    static var folder: URL? {
        guard let group = AppIdentifiers.main.sharedAppGroup,
              let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return root.appendingPathComponent(appFolder, isDirectory: true)
    }

    /// Writes the snapshot and reloads the widgets and the Start control – only when the content changed.
    @MainActor
    static func publish(_ snapshot: WidgetSnapshot) {
        #if os(iOS)
        guard !snapshot.hasSameContent(as: lastPublished), let folder else { return }
        do {
            try SnapshotFile<WidgetSnapshot>(folder: folder, name: WidgetSnapshot.fileName).write(snapshot)
            let previous = lastPublished
            lastPublished = snapshot
            WidgetCenter.shared.reloadAllTimelines()
            // The Start control names the next workout ("Open Workout" while one runs), so it reloads
            // only when that changes, not with every logged set; Next Set and Skip Rest never change.
            if previous == nil || StartControlLabel(snapshot: previous) != StartControlLabel(snapshot: snapshot) {
                ControlCenter.shared.reloadControls(ofKind: WidgetKinds.startControl)
            }
        } catch {
            AppLog.warning("Widget snapshot not written: \(error.localizedDescription)", category: "widgets")
        }
        #endif
    }

    static func read() -> WidgetSnapshot? {
        guard let folder else { return nil }
        return SnapshotFile<WidgetSnapshot>(folder: folder, name: WidgetSnapshot.fileName).read()
    }
}
#endif
