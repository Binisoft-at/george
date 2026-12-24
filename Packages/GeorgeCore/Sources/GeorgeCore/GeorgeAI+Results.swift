import Foundation
import BinisoftKitCore

// What the read tools answer: compact JSON built from George's own numbers, so every figure the
// model states comes from George. Each answer stays under `maxResultCharacters` – long lists lose
// their oldest rows and say so. Days are "yyyy-MM-dd" in the person's time zone, weights in kg.
//
// The fitness score, Hera, Nina and Thalia are built by other parts of George; here they arrive as
// finished JSON, and anything from Apple Health only as `HealthDerived`, so a missing switch turns
// into `{"available":false,"reason":…}` and never into the value.

extension GeorgeAI {
    // MARK: get_workouts

    /// `get_workouts`: the performed sessions on the days asked for, newest first. `workoutKeys`: a
    /// session's template key (for the workout_key filter and the rows). A workout's energy comes
    /// from Apple Health, so it is in the rows only with Health sharing on.
    public static func workoutsResult(_ sessions: [SessionRecord], query: WorkoutsQuery, sharing: Sharing,
                                      workoutKeys: [UUID: String] = [:], timeZone: TimeZone = .current) -> AIJSON {
        let wanted = query.workoutKey?.lowercased()
        let matching = sessions.filter { session in
            guard session.isCompleted, query.contains(day: ExchangeDate.day(session.date, timeZone: timeZone)) else { return false }
            guard let wanted else { return true }
            return workoutKeys[session.id]?.lowercased() == wanted || session.title.lowercased() == wanted
        }.sorted { $0.date > $1.date }
        let rows = matching.prefix(maxSessions).map { session -> AIJSON in
            var members = [
                AIJSON.Member("day", .string(ExchangeDate.day(session.date, timeZone: timeZone))),
                AIJSON.Member("title", .string(session.title)),
                AIJSON.Member("kind", .string(session.kind.rawValue)),
                AIJSON.Member("minutes", number(session.durationSeconds / 60, decimals: 0)),
                AIJSON.Member("working_sets", .number(Double(session.content.workingSets))),
                AIJSON.Member("volume_kg", number(session.workingVolumeKg, decimals: 0)),
                AIJSON.Member("avg_rir", number(averageRIR(session.content), decimals: 1)),
            ]
            if let key = workoutKeys[session.id] { members.append(AIJSON.Member("workout_key", .string(key))) }
            if sharing.healthValues, session.energyKcal > 0 {
                members.append(AIJSON.Member("energy_kcal", number(session.energyKcal, decimals: 0)))
            }
            if query.includeSets { members.append(AIJSON.Member("exercises", .array(exerciseRows(session)))) }
            return .object(members)
        }
        var head = [
            AIJSON.Member("from", .string(query.from)),
            AIJSON.Member("to", .string(query.to)),
        ]
        if matching.count > maxSessions {
            head.append(AIJSON.Member("note", .string("\(matching.count) sessions; the newest \(maxSessions) are listed – ask for fewer days.")))
        }
        if rows.isEmpty { head.append(AIJSON.Member("note", "No performed workouts on these days.")) }
        return fitting(head: head, key: "sessions", rows: Array(rows))
    }

    /// The exercises of a session with their done sets ("80 kg × 8, RIR 2"; "warm-up 40 kg × 10").
    static func exerciseRows(_ session: SessionRecord) -> [AIJSON] {
        session.content.exerciseItems.filter { $0.completedSets > 0 || $0.sets.contains { $0.outcome == .skipped } }.map { item in
            let band = item.usesBand(workoutKind: session.kind)
            var members = [
                AIJSON.Member("name", .string(item.name)),
                AIJSON.Member("exercise_id", exerciseIDJSON(item.exerciseKey)),
                AIJSON.Member("sets", .array(item.sets.compactMap { setText($0, mode: item.mode, band: band) }.map { .string($0) })),
            ]
            if item.perSide { members.append(AIJSON.Member("per_side", true)) }
            if let notes = item.notes.map(cell), !notes.isEmpty { members.append(AIJSON.Member("notes", .string(String(notes.prefix(200))))) }
            return .object(members)
        }
    }

    /// One done set in words; nil for a set not done (skipped sets say so).
    static func setText(_ set: WorkoutSet, mode: ExerciseMode, band: Bool) -> String? {
        if set.outcome == .skipped { return "skipped" }
        guard set.isDone else { return nil }
        var parts: [String] = []
        switch mode {
        case .reps:
            let load = band ? (set.load ?? "band") : set.effectiveWeight.flatMap { $0 > 0 ? "\(kg($0)) kg" : nil }
            let reps = set.effectiveReps.map(String.init) ?? "?"
            parts.append(load.map { "\($0) × \(reps)" } ?? "\(reps) reps")
        case .time:
            parts.append("\(set.seconds ?? set.targetSeconds ?? 0) s")
            if let weight = set.effectiveWeight, weight > 0 { parts[0] += " with \(kg(weight)) kg" }
        case .distance:
            parts.append(Format.distance(set.meters ?? set.targetMeters ?? 0))
            if let seconds = set.seconds { parts[0] += " in \(Format.shortDuration(seconds))" }
        }
        if let rir = set.rir { parts.append("RIR \(rir)") }
        if set.outcome == .stopped { parts.append("stopped early") }
        let text = parts.joined(separator: ", ")
        switch set.kind {
        case .warmup: return "warm-up " + text
        case .drop: return "drop " + text
        case .failure: return "to failure " + text
        case .working: return text
        }
    }

    /// The average RIR logged on the working sets; nil when none was logged.
    static func averageRIR(_ content: WorkoutContent) -> Double? {
        let values = content.exerciseItems.flatMap(\.sets).filter { $0.isDone && $0.kind != .warmup }.compactMap(\.rir)
        return values.isEmpty ? nil : Double(values.reduce(0, +)) / Double(values.count)
    }

    // MARK: get_exercise_stats

    /// The rep counts `get_exercise_stats` names a best weight for.
    public static let recordReps = [1, 3, 5, 8, 10, 12]

    /// The exercise key a stats question means: an id as given, else the name of an exercise done
    /// (any case), else the library's match for the name.
    public static func exerciseKey(for query: ExerciseStatsQuery, sessions: [SessionRecord], catalog: ExerciseCatalog? = nil) -> String? {
        let items = sessions.flatMap(\.content.exerciseItems)
        if items.contains(where: { $0.exerciseKey == query.exercise }) { return query.exercise }
        if query.isID {
            if items.contains(where: { $0.exerciseKey == query.exercise }) || catalog?.exercise(id: query.exercise) != nil {
                return query.exercise
            }
        }
        let name = query.exercise.lowercased()
        if let item = items.last(where: { $0.name.lowercased() == name }) { return item.exerciseKey }
        if let match = catalog?.exercise(named: query.exercise) ?? catalog?.fuzzyMatch(query.exercise) { return match.id }
        return query.isID ? query.exercise : nil
    }

    /// `get_exercise_stats`: best weights per rep count, the top set and e1RM per session over the
    /// weeks asked for, the last sessions' sets, its coach rule and today's recommendation (both
    /// from the app: `rule`, and `recommendation` as `SmartRecommendation.headline` with its reasons).
    public static func exerciseStatsResult(_ query: ExerciseStatsQuery, sessions: [SessionRecord], catalog: ExerciseCatalog? = nil,
                                           rule: CoachRule? = nil, recommendation: [String] = [], now: Date = Date(),
                                           timeZone: TimeZone = .current) -> AIJSON {
        let performed = sessions.filter(\.isCompleted)
        guard let key = exerciseKey(for: query, sessions: performed, catalog: catalog) else {
            return unavailable("No exercise called “\(query.exercise)” – call search_exercises for its exercise_id.")
        }
        let since = now.addingTimeInterval(-Double(query.weeks) * 7 * 86_400)
        let history = StatsEngine.history(of: key, in: performed)
        let name = performed.flatMap(\.content.exerciseItems).last { $0.exerciseKey == key }?.name
            ?? catalog?.exercise(id: key)?.name ?? query.exercise
        var records = RepRecordIndex()
        for session in performed { records.add(session.content, date: session.date) }
        let best: [AIJSON] = recordReps.compactMap { reps -> AIJSON? in
            guard let record = records.best(for: key, reps: reps) else { return nil }
            return .object([
                AIJSON.Member("reps", .number(Double(reps))),
                AIJSON.Member("weight_kg", number(record.weightKg, decimals: 2)),
                AIJSON.Member("done_reps", .number(Double(record.reps))),
                AIJSON.Member("day", .string(ExchangeDate.day(record.date, timeZone: timeZone))),
            ])
        }
        let points = history.filter { $0.date >= since }.suffix(26).map { point -> AIJSON in
            var top: AIJSON = .null
            if point.usesBand {
                top = point.bestReps.map { .string("\($0) reps") } ?? .null
            } else if let weight = point.bestWeight, let reps = point.bestReps {
                top = .string("\(kg(weight)) kg × \(reps)")
            } else if let seconds = point.bestSeconds {
                top = .string("\(seconds) s")
            }
            return .object([
                AIJSON.Member("day", .string(ExchangeDate.day(point.date, timeZone: timeZone))),
                AIJSON.Member("top_set", top),
                AIJSON.Member("e1rm_kg", number(point.estimatedOneRepMax, decimals: 1)),
                AIJSON.Member("working_sets", .number(Double(point.sets.filter { $0.isDone && $0.kind != .warmup }.count))),
                AIJSON.Member("volume_kg", number(point.volume, decimals: 0)),
            ])
        }
        let last = performed.filter { $0.content.exerciseItems.contains { $0.exerciseKey == key && $0.completedSets > 0 } }
            .sorted { $0.date > $1.date }.prefix(3).map { session -> AIJSON in
                let items = session.content.exerciseItems.filter { $0.exerciseKey == key }
                let sets = items.flatMap { item in
                    item.sets.compactMap { setText($0, mode: item.mode, band: item.usesBand(workoutKind: session.kind)) }
                }
                return .object([
                    AIJSON.Member("day", .string(ExchangeDate.day(session.date, timeZone: timeZone))),
                    AIJSON.Member("workout", .string(session.title)),
                    AIJSON.Member("sets", .array(sets.map { .string($0) })),
                ])
            }
        var members = [
            AIJSON.Member("exercise", .string(name)),
            AIJSON.Member("exercise_id", exerciseIDJSON(key)),
            AIJSON.Member("weeks", .number(Double(query.weeks))),
            AIJSON.Member("best_for_reps", .array(best)),
            AIJSON.Member("history", .array(Array(points))),
            AIJSON.Member("last_sessions", .array(Array(last))),
            AIJSON.Member("coach_rule", rule.map(ruleJSON) ?? .null),
            AIJSON.Member("recommendation_today", recommendation.isEmpty ? .null : .array(recommendation.map { .string($0) })),
        ]
        if history.isEmpty { members.append(AIJSON.Member("note", "Not done yet in a logged workout.")) }
        return capped(.object(members))
    }

    /// A coach rule as the model reads it (George coach CSV v1's columns).
    static func ruleJSON(_ rule: CoachRule) -> AIJSON {
        .object([
            AIJSON.Member("use_case", rule.useCase.map { .string($0.rawValue) } ?? .null),
            AIJSON.Member("rep_range", rule.repRange.map { .string("\($0.lowerBound)-\($0.upperBound)") } ?? .null),
            AIJSON.Member("rir", rule.rir.map { .string($0.normalized) } ?? .null),
            AIJSON.Member("progression", .string(rule.progression.rawValue)),
            AIJSON.Member("increment_kg", number(rule.incrementKg, decimals: 2)),
        ])
    }

    // MARK: get_training_summary

    /// Hard sets per muscle against the usual week, from George's muscle engine. Built from George's
    /// own workouts; a load that counts other sports from Apple Health ("Count other sports") goes in
    /// as `HealthDerived` (`trainingSummaryResult(healthLoad:)`).
    public struct MuscleLoad: Sendable {
        public var whole: LoadPoint?
        public var muscles: [(group: MuscleGroup, point: LoadPoint)]

        public init(whole: LoadPoint?, muscles: [(group: MuscleGroup, point: LoadPoint)]) {
            self.whole = whole
            self.muscles = muscles
        }
    }

    /// `get_training_summary`. By week: `StatsEngine.weekly` (pass the streak's `trainingDays` so
    /// days match the streak – days from Apple Health count only with Health sharing on) against
    /// `weekGoal`; by muscle: `healthLoad` with Health sharing on, else `load` (George's workouts
    /// only); by workout: the sessions by title. Weeks are `calendar`'s.
    public static func trainingSummaryResult(_ query: TrainingSummaryQuery, sessions: [SessionRecord], weekGoal: Int? = nil,
                                             load: MuscleLoad? = nil, healthLoad: HealthDerived<MuscleLoad>? = nil,
                                             trainingDays: [ActivityEntry]? = nil, sharing: Sharing = .none, now: Date = Date(),
                                             calendar: Calendar = .training(), timeZone: TimeZone = .current) -> AIJSON {
        let performed = sessions.filter(\.isCompleted)
        let load = healthLoad?.value(sharing) ?? load
        let head = [AIJSON.Member("group_by", .string(query.groupBy.rawValue)), AIJSON.Member("weeks", .number(Double(query.weeks)))]
        switch query.groupBy {
        case .week:
            let days = trainingDays.map { shareable($0, sharing: sharing) }
            let weeks = StatsEngine.weekly(performed, calendar: calendar, weeks: query.weeks, now: now, trainingDays: days)
            let rows = weeks.reversed().map { week -> AIJSON in
                let end = calendar.addingWeeks(1, to: week.weekStart)
                let cardio = performed.filter { $0.kind == .cardio && $0.date >= week.weekStart && $0.date < end }
                    .reduce(0) { $0 + $1.durationSeconds / 60 }
                return .object([
                    AIJSON.Member("week_of", .string(ExchangeDate.day(week.weekStart, timeZone: calendar.timeZone))),
                    AIJSON.Member("sessions", .number(Double(week.sessions))),
                    AIJSON.Member("workout_days", .number(Double(week.effectiveDays))),
                    AIJSON.Member("goal_days", weekGoal.map { .number(Double($0)) } ?? .null),
                    AIJSON.Member("minutes", number(week.minutes, decimals: 0)),
                    AIJSON.Member("working_sets", .number(Double(week.sets))),
                    AIJSON.Member("volume_kg", number(week.volumeKg, decimals: 0)),
                    AIJSON.Member("cardio_minutes", number(cardio, decimals: 0)),
                ])
            }
            return fitting(head: head + [AIJSON.Member("order", "newest first")], key: "weeks_list", rows: Array(rows))
        case .muscle:
            guard let load, load.whole != nil || !load.muscles.isEmpty else {
                return unavailable("George needs about two weeks of workouts to know the usual week.")
            }
            var rows: [AIJSON] = []
            if let whole = load.whole { rows.append(loadRow("whole body", whole)) }
            for (group, point) in load.muscles.sorted(by: { $0.group < $1.group }) where point.acuteSets >= 0.5 || point.usualSets >= 0.5 {
                rows.append(loadRow(group.displayName, point))
            }
            return fitting(head: head + [AIJSON.Member("note", "hard sets in the last 7 days against the usual week")],
                           key: "muscles", rows: rows)
        case .workout:
            let since = calendar.addingWeeks(-(query.weeks - 1), to: calendar.weekStart(for: now))
            let recent = performed.filter { $0.date >= since }
            let groups = Dictionary(grouping: recent, by: \.title)
            let lastDay: ([SessionRecord]) -> Date = { list in list.map(\.date).max() ?? .distantPast }
            let rows = groups.sorted { a, b in
                lastDay(a.value) != lastDay(b.value) ? lastDay(a.value) > lastDay(b.value) : a.key < b.key
            }.map { title, list in
                workoutRow(title, list, timeZone: timeZone)
            }
            return fitting(head: head, key: "workouts", rows: rows)
        }
    }

    /// Training days the AI may count: George's own, and Apple Health's only with Health sharing on.
    public static func shareable(_ days: [ActivityEntry], sharing: Sharing) -> [ActivityEntry] {
        sharing.healthValues ? days : days.filter { $0.source == .george }
    }

    static func workoutRow(_ title: String, _ list: [SessionRecord], timeZone: TimeZone) -> AIJSON {
        let count = Double(max(1, list.count))
        let minutes = list.reduce(0.0) { $0 + $1.durationSeconds / 60 }
        let sets = list.reduce(0) { $0 + $1.content.workingSets }
        let last = list.map(\.date).max() ?? Date()
        return .object([
            AIJSON.Member("workout", .string(title)),
            AIJSON.Member("sessions", .number(Double(list.count))),
            AIJSON.Member("last_day", .string(ExchangeDate.day(last, timeZone: timeZone))),
            AIJSON.Member("avg_minutes", number(minutes / count, decimals: 0)),
            AIJSON.Member("avg_working_sets", number(Double(sets) / count, decimals: 1)),
        ])
    }

    static func loadRow(_ name: String, _ point: LoadPoint) -> AIJSON {
        .object([
            AIJSON.Member("muscle", .string(name)),
            AIJSON.Member("hard_sets_7d", number(point.acuteSets, decimals: 1)),
            AIJSON.Member("usual_week", number(point.usualSets, decimals: 1)),
            AIJSON.Member("status", .string(point.status.rawValue)),
        ])
    }

    // MARK: Built elsewhere: fitness score, recovery, nutrition, goals

    /// `get_fitness_score`: the full score only with Health sharing (it uses Health values), else the
    /// George-only score (strength and consistency); both are the fitness part's `aiSummary()`.
    public static func fitnessScoreResult(full: HealthDerived<AIJSON>?, georgeOnly: AIJSON?, sharing: Sharing) -> AIJSON {
        if let full = full?.value(sharing) { return capped(full) }
        guard let georgeOnly else { return unavailable("George has no fitness score yet – it needs a few weeks of workouts.") }
        guard georgeOnly.isObject else { return capped(georgeOnly) }
        let reason = sharing.healthValues ? "No Apple Health values yet" : "Apple Health values aren't shared with George AI"
        // `setting`, not appending: the summary may name its scope itself, and a key appears once.
        return capped(georgeOnly.setting("scope", to: "george_only")
            .setting("note", to: .string("\(reason): strength and consistency only.")))
    }

    /// `get_recovery`: George's energy check-ins on `days`, and – only with Health sharing – the body
    /// signals and Hera's day scores (both built by their own parts).
    public static func recoveryResult(energy: [EnergyEntry], days: [String], body: HealthDerived<AIJSON>? = nil,
                                      hera: HealthDerived<AIJSON>? = nil, sharing: Sharing, timeZone: TimeZone = .current) -> AIJSON {
        let wanted = Set(days)
        var latest: [String: Int] = [:]
        for entry in energy.sorted(by: { $0.date < $1.date }) {
            let day = ExchangeDate.day(entry.date, timeZone: timeZone)
            if wanted.contains(day) { latest[day] = entry.level }
        }
        let rows: [AIJSON] = latest.keys.sorted(by: >).map { day in
            .object([AIJSON.Member("day", .string(day)), AIJSON.Member("energy", .number(Double(latest[day] ?? 0)))])
        }
        let notShared = unavailable("The person hasn't shared Apple Health values with George AI.")
        return capped(.object([
            AIJSON.Member("energy_checkins", rows.isEmpty ? unavailable("No energy check-ins on these days.") : .array(rows)),
            AIJSON.Member("energy_scale", "1 very low … 5 very high"),
            AIJSON.Member("body_signals", sharing.healthValues ? (body?.value(sharing) ?? unavailable("No body signals from Apple Health.")) : notShared),
            AIJSON.Member("hera", sharing.healthValues ? (hera?.value(sharing) ?? unavailable("No Hera scores on this device.")) : notShared),
        ]))
    }

    /// `get_nutrition`: Nina's summary (from the exchange) only with "Share Nina data".
    public static func nutritionResult(_ summary: AIJSON?, sharing: Sharing) -> AIJSON {
        guard sharing.nina else { return unavailable("The person hasn't shared Nina data with George AI.") }
        guard let summary else { return unavailable("No nutrition from Nina on this device.") }
        return capped(summary)
    }

    /// `get_goals`: George's goal and the week's workout days (`done` counted from `shareable` days);
    /// Thalia's goals only with "Share Thalia goals".
    public static func goalsResult(profile: TrainingProfile?, weekGoal: (goal: Int, done: Int)?, thalia: AIJSON?,
                                   sharing: Sharing) -> AIJSON {
        var members: [AIJSON.Member] = []
        if let profile {
            members.append(AIJSON.Member("training_goal", .string(profile.goal.rawValue)))
            members.append(AIJSON.Member("experience", .string(profile.experience.rawValue)))
        } else {
            members.append(AIJSON.Member("training_goal", .null))
        }
        if let weekGoal {
            members.append(AIJSON.Member("week_goal", .object([
                AIJSON.Member("workout_days", .number(Double(weekGoal.goal))),
                AIJSON.Member("done", .number(Double(weekGoal.done))),
                AIJSON.Member("left", .number(Double(max(0, weekGoal.goal - weekGoal.done)))),
            ])))
        } else {
            members.append(AIJSON.Member("week_goal", .null))
        }
        let thaliaPart: AIJSON
        if !sharing.thalia {
            thaliaPart = unavailable("The person hasn't shared Thalia goals with George AI.")
        } else {
            thaliaPart = thalia ?? unavailable("No Thalia goals linked to George on this device.")
        }
        members.append(AIJSON.Member("thalia", thaliaPart))
        return capped(.object(members))
    }

    // MARK: search_exercises

    /// `search_exercises`: the matches in George's library.
    public static func searchResult(_ exercises: [LibraryExercise], query: ExerciseSearchQuery) -> AIJSON {
        let rows = exercises.prefix(query.limit).map { exercise -> AIJSON in
            .object([
                AIJSON.Member("exercise_id", .string(exercise.id)),
                AIJSON.Member("name", .string(exercise.name)),
                AIJSON.Member("kind", .string(exercise.kind.rawValue)),
                AIJSON.Member("equipment", exercise.equipment.map { .string($0) } ?? .null),
                AIJSON.Member("primary", .array(exercise.primary.map { .string($0) })),
                AIJSON.Member("secondary", .array(exercise.secondary.map { .string($0) })),
                AIJSON.Member("measured", .string(exercise.mode.rawValue)),
                AIJSON.Member("per_side", .bool(exercise.perSide)),
                AIJSON.Member("level", exercise.level.map { .string($0) } ?? .null),
            ])
        }
        var head = [AIJSON.Member("query", .string(query.query))]
        if rows.isEmpty { head.append(AIJSON.Member("note", "No match – try fewer or plainer English words, or drop a filter.")) }
        return fitting(head: head, key: "exercises", rows: Array(rows))
    }

    // MARK: Size

    /// `head` plus `rows` under `key`, with rows dropped from the end until the answer fits
    /// `maxResultCharacters` (and a note saying how many).
    static func fitting(head: [AIJSON.Member], key: String, rows: [AIJSON], limit: Int = maxResultCharacters) -> AIJSON {
        var kept = rows
        func build(_ list: [AIJSON]) -> AIJSON {
            var members = head + [AIJSON.Member(key, .array(list))]
            if list.count < rows.count {
                members.append(AIJSON.Member("truncated", .string("\(rows.count - list.count) more rows left out – ask for a shorter range.")))
            }
            return .object(members)
        }
        var result = build(kept)
        while result.jsonString.count > limit, !kept.isEmpty {
            kept.removeLast(max(1, kept.count / 8))
            result = build(kept)
        }
        return result
    }

    /// An answer that is too long as a whole: replaced by a note (built elsewhere, so it can't be cut row by row).
    static func capped(_ json: AIJSON, limit: Int = maxResultCharacters) -> AIJSON {
        json.jsonString.count <= limit ? json : unavailable("The answer was too long – ask for fewer days or weeks.")
    }
}
