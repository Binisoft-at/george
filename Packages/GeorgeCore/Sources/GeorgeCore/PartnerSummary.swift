import Foundation

// A member's `GDay` records, built only from George's own synced workouts – like the Thalia export.
// Never heart rate, kcal (George's estimate may use the Apple Health body mass), body mass, Apple
// Health workouts, readiness, Hera or Nina. The weekly goal is the streak's, evaluated without Apple
// Health workouts even when they count for the person's own streak.

/// A finished George workout as the partner summary sees it.
public struct PartnerSession: Hashable, Sendable {
    /// Where it came from: George on iPhone, iPad or Mac, the watch – or only Apple Health (never shared).
    public typealias Origin = ThaliaWorkout.Source

    /// From George's history (`SessionHistory`): performed sessions only. `energyKcal` is never read.
    public var record: SessionRecord
    /// A rescue mini workout (counts as a training day with less time, double once a week).
    public var isRescue: Bool
    public var origin: Origin
    /// How hard it felt (1–10) when the person rated it; nil when not rated.
    public var effort: Int?

    public init(record: SessionRecord, isRescue: Bool = false, origin: Origin = .george, effort: Int? = nil) {
        self.record = record
        self.isRescue = isRescue
        self.origin = origin
        self.effort = effort
    }

    /// From George's own store: the only sessions a partner summary reads.
    public var isGeorgeOwn: Bool { origin != .appleHealth }
}

/// A fitness score handed to the summary, tagged with what it was made from.
public struct PartnerScore: Hashable, Sendable {
    public enum Basis: String, Hashable, Sendable {
        /// Strength and consistency from George's own records – the only score partners may see.
        case georgeOnly
        /// The full score: uses Apple Health values and never leaves the device.
        case includesHealth
    }

    public var basis: Basis
    /// The day it is for (any time on it).
    public var day: Date
    /// 0–100.
    public var value: Int

    public init(basis: Basis, day: Date, value: Int) {
        self.basis = basis
        self.day = day
        self.value = value
    }
}

public enum PartnerSummary {
    /// Everything the day records are made of – George's own data only.
    public struct Input: Sendable {
        /// Performed workouts, oldest or newest first; Apple Health ones are dropped.
        public var sessions: [PartnerSession]
        /// The weekly goal and its history (`SyncedSettings.streakConfig`).
        public var streak: StreakConfig
        /// Settings → Streak: minutes for a training day and a rescue workout.
        public var minimumMinutes: Double
        public var rescueMinutes: Double
        /// Break weeks as stored (`ExcusedWeek.weekStart`).
        public var breakWeeks: Set<Date>
        /// Fitness scores by day; only `.georgeOnly` ones are ever used.
        public var scores: [PartnerScore]

        public init(sessions: [PartnerSession], streak: StreakConfig = StreakConfig(), minimumMinutes: Double = 10,
                    rescueMinutes: Double = 10, breakWeeks: Set<Date> = [], scores: [PartnerScore] = []) {
            self.sessions = sessions
            self.streak = streak
            self.minimumMinutes = minimumMinutes
            self.rescueMinutes = rescueMinutes
            self.breakWeeks = breakWeeks
            self.scores = scores
        }
    }

    /// The day records of `user` from `from` through `through` (clamped to `PartnerRetention`'s 12
    /// weeks and to today, see `dayKeys`). A day gets a record when it has a George workout. While the
    /// weekly goal is shared, today always gets one (so partners see the week's status), and so does
    /// the last day of a week with George workouts (the week's final status – otherwise it would end
    /// with the live status of its last workout day). `libraryName` gives the library name of an
    /// exercise id (`ExerciseCatalog.exercise(id:)?.name`), nil for anything else.
    public static func days(_ input: Input, user: String, sharing: PartnerSharing, from: Date, through: Date,
                            calendar: Calendar, now: Date, libraryName: (String) -> String?) -> [PartnerRecords.Day] {
        // Sharing nothing writes nothing (not even empty days). Workout details are `GSession` records.
        guard PartnerSharing.Choice.allCases.contains(where: { $0 != .workoutDetails && sharing[$0] }) else { return [] }
        let todayKey = PartnerRecords.dayKey(for: now, calendar: calendar)
        guard let keys = dayKeys(from: from, through: through, calendar: calendar, now: now),
              var day = PartnerRecords.date(fromDayKey: keys.first, calendar: calendar) else { return [] }
        let firstKey = keys.first, lastKey = keys.last

        let sessions = georgeSessions(input.sessions)
        var byDay: [String: [PartnerSession]] = [:]
        var weeksTrained = Set<Date>()
        for session in sessions {
            byDay[PartnerRecords.dayKey(for: session.record.date, calendar: calendar), default: []].append(session)
            weeksTrained.insert(calendar.weekStart(for: session.record.date))
        }
        let entries = trainingEntries(sessions, input: input)
        let trainingDays = Set(entries.map { PartnerRecords.dayKey(for: $0.date, calendar: calendar) })
        let records = sharing.records ? recordsByDay(sessions.map(\.record), calendar: calendar, from: firstKey) : [:]
        var scores: [String: Int] = [:]
        for score in input.scores where score.basis == .georgeOnly {
            scores[PartnerRecords.dayKey(for: score.day, calendar: calendar)] = max(0, min(100, score.value))
        }
        let engine = StreakEngine(calendar: calendar)

        var result: [PartnerRecords.Day] = []
        var key = firstKey
        var guardCounter = 0
        while key <= lastKey && guardCounter < PartnerRetention.dayKeepDays + 2 {
            guardCounter += 1
            let done = byDay[key] ?? []
            let weekStart = calendar.weekStart(for: day)
            let closesWeek = key != todayKey && calendar.weekStart(for: calendar.addingDays(1, to: day)) != weekStart
                && weeksTrained.contains(weekStart)
            if !done.isEmpty || (sharing.goalStatus && (key == todayKey || closesWeek)) {
                var record = PartnerRecords.Day(user: user, day: key, modifiedAt: PartnerRecords.normalized(now))
                if sharing.workoutDays { record.workoutDay = trainingDays.contains(key) }
                if sharing.sessions { record.sessions = done.count }
                if sharing.minutes {
                    let seconds = done.reduce(0.0) { $0 + max(0, $1.record.durationSeconds) }
                    let cardio = done.reduce(0.0) { $0 + cardioSeconds($1.record) }
                    record.minutes = wholeMinutes(seconds)
                    record.cardioMinutes = min(wholeMinutes(seconds), wholeMinutes(cardio))
                }
                if sharing.hardSets { record.hardSets = done.reduce(0) { $0 + hardSets($1.record) } }
                if sharing.volume { record.volumeKg = done.reduce(0.0) { $0 + $1.record.workingVolumeKg }.rounded() }
                if sharing.records {
                    let found = records[key] ?? []
                    record.records = found.count
                    record.highlights = highlights(found, libraryName: libraryName)
                }
                if sharing.goalStatus {
                    record.goal = goal(on: day, entries: entries, input: input, engine: engine, calendar: calendar, now: now)
                }
                if sharing.fitnessScore { record.fitnessScore = scores[key] }
                result.append(record)
            }
            day = calendar.addingDays(1, to: day)
            key = PartnerRecords.dayKey(for: day, calendar: calendar)
        }
        return result
    }

    /// `days` with the library names of `catalog`.
    public static func days(_ input: Input, user: String, sharing: PartnerSharing, from: Date, through: Date,
                            calendar: Calendar, now: Date, catalog: ExerciseCatalog) -> [PartnerRecords.Day] {
        days(input, user: user, sharing: sharing, from: from, through: through, calendar: calendar, now: now,
             libraryName: { catalog.exercise(id: $0)?.name })
    }

    /// The first and last day `days` builds for `from` … `through`: not before the oldest day partners
    /// keep, not after today. Nil when nothing is left. Pass these to `changes(built:…)`.
    public static func dayKeys(from: Date, through: Date, calendar: Calendar, now: Date) -> (first: String, last: String)? {
        let todayKey = PartnerRecords.dayKey(for: now, calendar: calendar)
        guard let oldestKept = PartnerRetention.oldestKeptDay(today: todayKey) else { return nil }
        let first = max(PartnerRecords.dayKey(for: from, calendar: calendar), oldestKept)
        let last = min(PartnerRecords.dayKey(for: through, calendar: calendar), todayKey)
        return first <= last ? (first, last) : nil
    }

    /// What to rebuild after a workout was finished, edited or deleted, or the day changed: last week
    /// (its final goal status) and this week up to today.
    public static func recentRange(now: Date, calendar: Calendar) -> (from: Date, through: Date) {
        (calendar.addingWeeks(-1, to: calendar.weekStart(for: now)), now)
    }

    /// Everything partners keep (12 weeks) – after the sharing choices changed, an iCloud import, or
    /// on joining a circle.
    public static func fullRange(now: Date, calendar: Calendar) -> (from: Date, through: Date) {
        (calendar.addingDays(-(PartnerRetention.dayKeepDays - 1), to: calendar.startOfDay(for: now)), now)
    }

    // MARK: - Uploading

    /// What to upload for a rebuilt range: `save` the records that are new or changed (an unchanged
    /// one isn't sent again), `delete` the names of `user`'s existing day records in the range that
    /// have no record any more (the workout was deleted). Days outside `firstDay`…`lastDay` are left alone.
    public struct Changes: Hashable, Sendable {
        public var save: [PartnerRecords.Day]
        public var delete: [String]

        public var isEmpty: Bool { save.isEmpty && delete.isEmpty }
    }

    public static func changes(built: [PartnerRecords.Day], existing: [PartnerRecords.Day], user: String,
                               firstDay: String, lastDay: String) -> Changes {
        let mine = existing.filter { $0.user == user }
        let old = Dictionary(mine.map { ($0.day, $0) }, uniquingKeysWith: { a, b in PartnerRecords.merge(local: a, remote: b) })
        let builtDays = Set(built.map(\.day))
        let save = built.filter { record in
            guard let before = old[record.day] else { return true }
            return !PartnerRecords.sameContent(record, before)
        }
        let delete = mine.filter { $0.day >= firstDay && $0.day <= lastDay && !builtDays.contains($0.day) }.map(\.recordName)
        return Changes(save: save.sorted { $0.day < $1.day }, delete: Array(Set(delete)).sorted())
    }

    // MARK: - Parts

    /// The sessions a summary may read: George's own, never Apple Health's.
    public static func georgeSessions(_ sessions: [PartnerSession]) -> [PartnerSession] {
        sessions.filter(\.isGeorgeOwn)
    }

    /// The streak's training days from George's own workouts only (`TrainingDays.entries` without
    /// Health workouts, whatever Settings → Streak says about counting them).
    static func trainingEntries(_ sessions: [PartnerSession], input: Input) -> [ActivityEntry] {
        let workouts = sessions.filter(\.isGeorgeOwn).map { session in
            TrainingDays.Workout(date: session.record.date, minutes: session.record.durationSeconds / 60,
                                 doneSets: session.record.content.completedSets, isRescue: session.isRescue,
                                 kind: session.record.kind)
        }
        return TrainingDays.entries(workouts: workouts, health: [], countHealth: false,
                                    minimumMinutes: input.minimumMinutes, rescueMinutes: max(1, input.rescueMinutes))
    }

    /// The weekly goal as of `day`: today as of `now`; a past day as of its end – the week's final
    /// state on its last day.
    static func goal(on day: Date, entries: [ActivityEntry], input: Input, engine: StreakEngine, calendar: Calendar, now: Date) -> PartnerGoal {
        let start = calendar.startOfDay(for: day)
        let next = calendar.addingDays(1, to: start)
        let isToday = start == calendar.startOfDay(for: now)
        let weekEnds = calendar.weekStart(for: next) != calendar.weekStart(for: start)
        let at = isToday ? now : (weekEnds ? next.addingTimeInterval(-1) : next)
        let week = engine.evaluate(entries: entries, excusedWeeks: input.breakWeeks, config: input.streak, now: at).thisWeek
        let state: PartnerGoalState
        if weekEnds && !isToday {
            let isBreak = Set(input.breakWeeks.map { calendar.weekStart(for: $0) }).contains(week.weekStart)
            switch WeekGoal.state(effectiveDays: week.effectiveDays, goal: week.goal, isBreak: isBreak) {
            case .reached: state = .met
            case .onBreak: state = .onBreak
            case .below: state = .notReached
            }
        } else {
            state = liveState(week, rescueCountsDouble: input.streak.rescueCountsDouble)
        }
        return PartnerGoal(goal: week.goal, days: week.effectiveDays,
                           weekStart: PartnerRecords.dayKey(for: week.weekStart, calendar: calendar), state: state)
    }

    /// A running week by the numbers – the streak's saves are the person's own business.
    static func liveState(_ week: CurrentWeek, rescueCountsDouble: Bool) -> PartnerGoalState {
        if week.status == .goalMet || week.neededDays == 0 && week.status != .onBreak { return .met }
        if week.status == .onBreak { return .onBreak }
        let available = week.remainingDays - (week.workedOutToday ? 1 : 0)
        if week.neededDays < available { return .onTrack }
        if week.neededDays == available { return .tight }
        // The rescue's bonus day comes on top of every day left – also after a workout on the
        // week's last day (as `StreakEngine` says: `rescueAvailable`).
        if rescueCountsDouble && !week.hadRescue && week.neededDays <= available + 1 { return .tight }
        return .outOfReach
    }

    /// New records per day from `firstDay` on, one per exercise – the finish screen's rule: a record
    /// beats an earlier best, so the first time an exercise is done is never one.
    static func recordsByDay(_ sessions: [SessionRecord], calendar: Calendar, from firstDay: String) -> [String: [PersonalRecord]] {
        var best: [String: Double] = [:]
        var found: [String: [String: PersonalRecord]] = [:]
        for session in sessions.sorted(by: { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }) {
            let key = PartnerRecords.dayKey(for: session.date, calendar: calendar)
            for record in StatsEngine.personalRecords(in: [session]) where record.metric != .volume {
                guard let old = best[record.id] else {
                    best[record.id] = record.value
                    continue
                }
                guard record.value > old + 0.0001 else { continue }
                best[record.id] = record.value
                if key >= firstDay { found[key, default: [:]][record.id] = record }
            }
        }
        return found.mapValues { StatsEngine.collapsedPerExercise(Array($0.values)) }
    }

    /// Up to `limit` highlights: the library's names, else the names the person gave their exercises
    /// (`exerciseName(_:typedName:libraryName:)`).
    static func highlights(_ records: [PersonalRecord], libraryName: (String) -> String?, limit: Int = 3) -> [PartnerHighlight] {
        var result: [PartnerHighlight] = []
        for record in records {
            let name = exerciseName(record.exerciseKey, typedName: record.exerciseName, libraryName: libraryName)
            let highlight = PartnerHighlight(exercise: name, metric: record.metric)
            if !result.contains(highlight) { result.append(highlight) }
            if result.count == limit { break }
        }
        return result
    }

    /// The name partners see for an exercise (owner decision 2026-12-24: custom names as typed): the
    /// library's name for a library exercise; else the name in the workout when it passes
    /// `PartnerNames` (60 characters); "Custom exercise" when neither does.
    public static func exerciseName(_ exerciseKey: String, typedName: String, libraryName: (String) -> String?) -> String {
        let library = exerciseName(exerciseKey, libraryName: libraryName)
        guard library == PartnerHighlight.customName else { return library }
        return PartnerNames.shown(typedName, fallback: PartnerHighlight.customName, maxLength: PartnerNames.workoutNameLength)
    }

    /// The library's name for a library exercise; "Custom exercise" for the person's own exercises,
    /// exercises without an id and anything the library doesn't know.
    public static func exerciseName(_ exerciseKey: String, libraryName: (String) -> String?) -> String {
        guard !exerciseKey.hasPrefix("custom:"), !exerciseKey.hasPrefix("name:"),
              let name = libraryName(exerciseKey)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
            return PartnerHighlight.customName
        }
        return name
    }

    /// The cardio part of a workout with parts; all of a cardio or HIIT workout without parts.
    static func cardioSeconds(_ record: SessionRecord) -> Double {
        if let parts = ThaliaParts(content: record.content) { return Double(max(0, parts.cardioSeconds)) }
        return record.kind.unitCategory == .cardio ? max(0, record.durationSeconds) : 0
    }

    /// Done working sets of exercises that count as hard sets (not stretching, yoga, mobility or cardio).
    static func hardSets(_ record: SessionRecord) -> Int {
        record.content.exerciseItems.reduce(0) { total, item in
            MuscleEngine.countsAsHardSets(item.kind ?? record.kind) ? total + item.workingSets : total
        }
    }

    static func wholeMinutes(_ seconds: Double) -> Int {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        return Int((seconds / 60).rounded())
    }
}
