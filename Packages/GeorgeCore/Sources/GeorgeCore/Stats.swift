import Foundation

/// Lightweight, platform-independent view of a performed session used for statistics.
public struct SessionRecord: Sendable, Identifiable, Hashable {
    public var id: UUID
    public var date: Date
    public var title: String
    public var kind: WorkoutKind
    public var durationSeconds: Double
    public var energyKcal: Double
    public var isCompleted: Bool
    public var content: WorkoutContent

    public init(id: UUID, date: Date, title: String, kind: WorkoutKind, durationSeconds: Double, energyKcal: Double = 0, isCompleted: Bool, content: WorkoutContent) {
        self.id = id
        self.date = date
        self.title = title
        self.kind = kind
        self.durationSeconds = durationSeconds
        self.energyKcal = energyKcal
        self.isCompleted = isCompleted
        self.content = content
    }
}

public struct WeekStat: Identifiable, Hashable, Sendable {
    public var id: Date { weekStart }
    public var weekStart: Date
    public var sessions: Int
    public var workoutDays: Int
    public var minutes: Double
    public var volumeKg: Double
    public var sets: Int
    public var energyKcal: Double
    /// Days as the streak counts them: `workoutDays`, plus one for a rescue workout when it counts
    /// double (`StreakConfig.rescueCountsDouble`) – what decides whether the week met its goal.
    public var effectiveDays: Int = 0
    /// Gym, cardio and other units of the week's workouts (`SessionRecord.units`).
    public var units = UnitCounts()
    /// Some workout of the week has parts (strength and cardio counted apart).
    public var hasParts = false
}

public struct ExercisePoint: Identifiable, Hashable, Sendable {
    public var id: UUID { sessionID }
    public var sessionID: UUID
    public var date: Date
    public var bestWeight: Double?
    public var bestReps: Int?
    public var bestSeconds: Int?
    public var estimatedOneRepMax: Double?
    /// Working volume (no warm-ups, × 2 for each-side moves); 0 for a band exercise.
    public var volume: Double
    public var sets: [WorkoutSet]
    /// Done with an elastic band (`WorkoutItem.usesBand`): progress is reps per band, never weight.
    public var usesBand = false
}

public struct PersonalRecord: Identifiable, Hashable, Sendable {
    public enum Metric: String, Sendable { case weight, reps, oneRepMax, duration, volume, band }
    /// One record per exercise and metric – for a band exercise one on the named scale, and one per
    /// colour or custom band (those have no order).
    public var id: String {
        guard metric == .band, let level = BandLevel.parse(band), level.scale == .named else {
            return exerciseKey + metric.rawValue + (metric == .band ? ":" + (band ?? "").lowercased() : "")
        }
        return exerciseKey + metric.rawValue
    }
    public var exerciseKey: String
    public var exerciseName: String
    public var metric: Metric
    /// The number compared: kg, reps, seconds – for `.band` see `StatsEngine.bandRecordValue`.
    public var value: Double
    public var date: Date
    /// `.band`: the band ("Heavy band") and the reps done on it.
    public var band: String?
    public var reps: Int?

    public init(exerciseKey: String, exerciseName: String, metric: Metric, value: Double, date: Date,
                band: String? = nil, reps: Int? = nil) {
        self.exerciseKey = exerciseKey
        self.exerciseName = exerciseName
        self.metric = metric
        self.value = value
        self.date = date
        self.band = band
        self.reps = reps
    }

    /// Which record counts most when one exercise sets several at once.
    var priority: Int {
        switch metric {
        case .weight: return 0
        case .oneRepMax: return 1
        case .band: return 2
        case .reps: return 3
        case .duration: return 4
        case .volume: return 5
        }
    }

    /// "e1RM 96 kg", "12 reps", "15 reps · Heavy band", "1:30" – the value in words.
    public func detail(unit: WeightUnit = .kg) -> String {
        switch metric {
        case .weight: return Format.weight(value, unit: unit)
        case .oneRepMax: return "e1RM " + Format.estimate(value, unit: unit)
        case .reps: return Int(value) == 1 ? "1 rep" : "\(Int(value)) reps"
        case .duration: return Format.clock(Int(value))
        case .volume: return Format.volume(value, unit: unit)
        case .band:
            let count = reps ?? Int(value)
            return (count == 1 ? "1 rep" : "\(count) reps") + (band.map { " · \($0)" } ?? "")
        }
    }
}

/// How an exercise went compared with the last time it was done.
public struct ExerciseComparison: Hashable, Sendable, Identifiable {
    public enum Direction: String, Sendable { case up, same, down }
    public enum Measure: String, Sendable { case oneRepMax, reps, seconds }
    public var id: String { exerciseKey }
    public var exerciseKey: String
    public var exerciseName: String
    public var measure: Measure
    public var before: Double
    public var now: Double
    public var direction: Direction
    /// A band exercise: the band of each side ("Medium band"); `before`/`now` are the reps on it.
    public var bandBefore: String?
    public var bandNow: String?

    /// "80 → 82.5 kg", "30 → 36 reps", "30 → 36 reps · Medium band", "30 reps Medium band → 24 reps
    /// Heavy band", "0:45 → 1:00".
    public func change(unit: WeightUnit = .kg) -> String {
        switch measure {
        case .oneRepMax:
            // Both sides rounded the same way, in the display unit.
            return "\(Format.number(Format.estimateValue(before, unit: unit))) → \(Format.estimate(now, unit: unit))"
        case .reps:
            if let bandBefore, let bandNow, bandBefore != bandNow {
                return "\(Int(before)) reps \(bandBefore) → \(Int(now)) reps \(bandNow)"
            }
            return "\(Int(before)) → \(Int(now)) reps" + (bandNow.map { " · \($0)" } ?? "")
        case .seconds: return "\(Format.clock(Int(before))) → \(Format.clock(Int(now)))"
        }
    }
}

/// A session compared with the previous one of the same workout.
public struct SessionComparison: Hashable, Sendable {
    public var previousDate: Date
    public var exercises: [ExerciseComparison]
    /// Volume (kg) now minus before.
    public var volumeDelta: Double
    public var up: Int { exercises.filter { $0.direction == .up }.count }
    public var same: Int { exercises.filter { $0.direction == .same }.count }
    public var down: Int { exercises.filter { $0.direction == .down }.count }
}

/// A trend of one exercise over a period.
public struct ExerciseTrend: Hashable, Sendable, Identifiable {
    public var id: String { exerciseKey }
    public var exerciseKey: String
    public var exerciseName: String
    public var measure: ExerciseComparison.Measure
    /// (date, value) oldest first.
    public var points: [TrendPoint]
    /// A band exercise: the band every point was done on ("Heavy band" – the latest one).
    public var band: String?
    public var first: Double { points.first?.value ?? 0 }
    public var last: Double { points.last?.value ?? 0 }
    public var delta: Double { last - first }
    public var sessions: Int { points.count }
}

public struct TrendPoint: Hashable, Sendable, Identifiable {
    public var id: Date { date }
    public var date: Date
    public var value: Double
    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}

public struct ExerciseSummary: Identifiable, Hashable, Sendable {
    public var id: String { key }
    public var key: String
    public var name: String
    public var sessions: Int
    public var lastDate: Date
}

public enum StatsEngine {
    /// Epley estimate.
    public static func oneRepMax(weight: Double, reps: Int) -> Double {
        guard weight > 0, reps > 0 else { return 0 }
        if reps == 1 { return weight }
        return weight * (1 + Double(reps) / 30)
    }

    /// Per-week numbers. Sets and volume are working sets only (`WorkoutContent.workingSets`,
    /// `workingVolumeKg`). Pass `trainingDays` (the streak's qualifying entries, see `TrainingDays`)
    /// so workout days match the streak – a too-short routine doesn't count, an Apple Health workout
    /// does when it counts for the streak; without them every performed session's day counts.
    /// `effectiveDays` follows the streak's rescue rule (`rescueCountsDouble`), from the rescue flags
    /// of `trainingDays`. `units` count a workout's performed parts (gym and cardio) – days don't.
    public static func weekly(_ sessions: [SessionRecord], calendar: Calendar = .training(), weeks: Int = 12, now: Date = Date(),
                              trainingDays: [ActivityEntry]? = nil, rescueCountsDouble: Bool = true) -> [WeekStat] {
        let current = calendar.weekStart(for: now)
        var stats: [Date: WeekStat] = [:]
        for offset in 0..<max(1, weeks) {
            let start = calendar.addingWeeks(-offset, to: current)
            stats[start] = WeekStat(weekStart: start, sessions: 0, workoutDays: 0, minutes: 0, volumeKg: 0, sets: 0, energyKcal: 0)
        }
        var days: [Date: Set<Date>] = [:]
        for session in sessions {
            let start = calendar.weekStart(for: session.date)
            guard var stat = stats[start] else { continue }
            stat.sessions += 1
            stat.minutes += session.durationSeconds / 60
            stat.volumeKg += session.workingVolumeKg
            stat.sets += session.content.workingSets
            stat.energyKcal += session.energyKcal
            stat.units += session.units
            if session.content.hasParts { stat.hasParts = true }
            stats[start] = stat
            if trainingDays == nil { days[start, default: []].insert(calendar.startOfDay(for: session.date)) }
        }
        var rescueWeeks = Set<Date>()
        for entry in trainingDays ?? [] where entry.date <= now.addingTimeInterval(60) {
            let start = calendar.weekStart(for: entry.date)
            guard stats[start] != nil else { continue }
            days[start, default: []].insert(calendar.startOfDay(for: entry.date))
            if entry.isRescue { rescueWeeks.insert(start) }
        }
        for (start, set) in days {
            stats[start]?.workoutDays = set.count
            // The streak's rule: a rescue workout counts double, once a week.
            let bonus = rescueCountsDouble && rescueWeeks.contains(start) && !set.isEmpty ? 1 : 0
            stats[start]?.effectiveDays = set.count + bonus
        }
        return stats.values.sorted { $0.weekStart < $1.weekStart }
    }

    /// History of one exercise, oldest first. Exercises only (a cardio phase has no history of its
    /// own); a band exercise has no weight, e1RM or volume, whatever was typed as kg.
    public static func history(of exerciseKey: String, in sessions: [SessionRecord]) -> [ExercisePoint] {
        var points: [ExercisePoint] = []
        for session in sessions.sorted(by: { $0.date < $1.date }) {
            let items = session.content.exerciseItems.filter { $0.exerciseKey == exerciseKey }
            guard !items.isEmpty else { continue }
            let done = items.flatMap { $0.sets.filter(\.isDone) }
            guard !done.isEmpty else { continue }
            let band = items.contains { $0.usesBand(workoutKind: session.kind) }
            // Bests come from working sets, as records do; warm-ups stay listed in `sets`.
            let working = done.filter { $0.kind != .warmup }
            let bestWeight = band ? nil : working.compactMap(\.effectiveWeight).max()
            let bestReps = working.compactMap(\.effectiveReps).max()
            let bestSeconds = working.compactMap(\.effectiveSeconds).max()
            let orm = band ? nil : working.map { oneRepMax(weight: $0.effectiveWeight ?? 0, reps: $0.effectiveReps ?? 0) }.max()
            // Working volume, × 2 for each-side moves – the same number the finish screen shows.
            let volume = band ? 0 : items.reduce(0.0) { $0 + $1.workingVolumeKg }
            points.append(ExercisePoint(
                sessionID: session.id, date: session.date, bestWeight: bestWeight, bestReps: bestReps,
                bestSeconds: bestSeconds, estimatedOneRepMax: (orm ?? 0) > 0 ? orm : nil, volume: volume, sets: done,
                usesBand: band
            ))
        }
        return points
    }

    /// Sets performed the last time this exercise was done before `date`.
    public static func lastPerformance(of exerciseKey: String, in sessions: [SessionRecord], before date: Date = .distantFuture, excluding sessionID: UUID? = nil) -> [WorkoutSet]? {
        let sorted = sessions.filter { $0.date < date && $0.id != sessionID }.sorted { $0.date > $1.date }
        for session in sorted {
            if let item = session.content.exerciseItems.first(where: { $0.exerciseKey == exerciseKey && $0.completedSets > 0 }) {
                return item.sets
            }
        }
        return nil
    }

    /// The best of every exercise (exercises only, never a cardio phase), from working sets – a
    /// warm-up is never a record. A band exercise has band records – (band, reps) on the named
    /// scale, reps per colour or custom band – and no weight or e1RM records.
    public static func personalRecords(in sessions: [SessionRecord]) -> [PersonalRecord] {
        var best: [String: PersonalRecord] = [:]
        func consider(_ record: PersonalRecord) {
            if let existing = best[record.id], existing.value >= record.value { return }
            best[record.id] = record
        }
        for session in sessions {
            for item in session.content.exerciseItems {
                // A longer stretch or yoga hold is no record; strength holds (plank) are.
                let holdCounts = MuscleEngine.countsAsHardSets(item.kind ?? session.kind)
                let usesBand = item.usesBand(workoutKind: session.kind)
                for set in item.sets where set.isDone && set.kind != .warmup {
                    if usesBand, let level = set.bandLevel, let r = set.effectiveReps, r > 0 {
                        consider(PersonalRecord(exerciseKey: item.exerciseKey, exerciseName: item.name, metric: .band,
                                                value: bandRecordValue(band: level, reps: r), date: session.date,
                                                band: level.text, reps: r))
                    } else if !usesBand, let w = set.effectiveWeight, w > 0 {
                        consider(PersonalRecord(exerciseKey: item.exerciseKey, exerciseName: item.name, metric: .weight, value: w, date: session.date))
                        if let r = set.effectiveReps, r > 0 {
                            consider(PersonalRecord(exerciseKey: item.exerciseKey, exerciseName: item.name, metric: .oneRepMax, value: oneRepMax(weight: w, reps: r), date: session.date))
                        }
                    }
                    if let r = set.effectiveReps, r > 0, usesBand ? set.bandLevel == nil : (set.effectiveWeight ?? 0) <= 0 {
                        consider(PersonalRecord(exerciseKey: item.exerciseKey, exerciseName: item.name, metric: .reps, value: Double(r), date: session.date))
                    }
                    // Only a measured hold (not the planned time) of a strength move.
                    if item.mode == .time, holdCounts, set.seconds != nil, let s = set.effectiveSeconds, s > 0 {
                        consider(PersonalRecord(exerciseKey: item.exerciseKey, exerciseName: item.name, metric: .duration, value: Double(s), date: session.date))
                    }
                }
            }
        }
        return best.values.sorted { $0.date > $1.date }
    }

    /// Records set in a specific session (compared with everything before it): at most one per
    /// exercise, in the order weight > e1RM > band > reps (bodyweight sets only) > duration.
    public static func newRecords(in session: SessionRecord, comparedTo previous: [SessionRecord]) -> [PersonalRecord] {
        let before = personalRecords(in: previous.filter { $0.date < session.date && $0.id != session.id })
        let beforeMap = Dictionary(before.map { ($0.id, $0.value) }, uniquingKeysWith: { Swift.max($0, $1) })
        let beaten = personalRecords(in: [session]).filter { record in
            guard record.metric != .volume else { return false }
            guard let old = beforeMap[record.id] else { return false }
            return record.value > old + 0.0001
        }
        return collapsedPerExercise(beaten)
    }

    /// One record per exercise (the most meaningful one), newest first.
    public static func collapsedPerExercise(_ records: [PersonalRecord]) -> [PersonalRecord] {
        var best: [String: PersonalRecord] = [:]
        for record in records {
            if let existing = best[record.exerciseKey], existing.priority <= record.priority { continue }
            best[record.exerciseKey] = record
        }
        return best.values.sorted { ($0.date, $1.exerciseName) > ($1.date, $0.exerciseName) }
    }

    /// The comparable measure of one exercise's done sets: best e1RM for weighted reps, total reps for
    /// bodyweight reps, the top band and its reps for band reps (`BandMeasure`, never kg), longest hold
    /// for timed sets.
    static func measured(_ item: WorkoutItem, workoutKind: WorkoutKind?) -> (measure: ExerciseComparison.Measure, value: Double, band: BandMeasure?)? {
        let done = item.sets.filter { $0.isDone && $0.kind != .warmup }
        guard !done.isEmpty else { return nil }
        if item.mode == .time {
            let best = done.compactMap(\.effectiveSeconds).max() ?? 0
            return best > 0 ? (.seconds, Double(best), nil) : nil
        }
        if item.usesBand(workoutKind: workoutKind) {
            guard let band = BandMeasure(sets: done) else { return nil }
            return (.reps, Double(band.reps), band)
        }
        let weighted = done.filter { ($0.effectiveWeight ?? 0) > 0 && ($0.effectiveReps ?? 0) > 0 }
        if !weighted.isEmpty {
            let best = weighted.map { oneRepMax(weight: $0.effectiveWeight ?? 0, reps: $0.effectiveReps ?? 0) }.max() ?? 0
            return (.oneRepMax, best, nil)
        }
        let reps = done.compactMap(\.effectiveReps).reduce(0, +)
        return reps > 0 ? (.reps, Double(reps), nil) : nil
    }

    /// Compares a session with the latest earlier performed one of the same workout (same template, or
    /// the same title when there is no template). Nil when there is nothing to compare with.
    public static func compare(_ session: SessionRecord, templateID: UUID?, previous sessions: [SessionRecord], templateOf: (UUID) -> UUID? = { _ in nil }) -> SessionComparison? {
        let earlier = sessions
            .filter { $0.id != session.id && $0.date < session.date && $0.content.completedSets > 0 }
            .sorted { $0.date > $1.date }
        let match = earlier.first { candidate in
            if let templateID, let other = templateOf(candidate.id) { return other == templateID }
            return candidate.title.lowercased() == session.title.lowercased()
        }
        guard let previous = match else { return nil }
        var comparisons: [ExerciseComparison] = []
        var seen = Set<String>()
        for item in session.content.exerciseItems where !seen.contains(item.exerciseKey) {
            seen.insert(item.exerciseKey)
            guard let now = measured(item, workoutKind: session.kind),
                  let oldItem = previous.content.exerciseItems.first(where: { $0.exerciseKey == item.exerciseKey }),
                  let before = measured(oldItem, workoutKind: previous.kind), before.measure == now.measure else { continue }
            let direction: ExerciseComparison.Direction
            switch (now.band, before.band) {
            case let (nowBand?, beforeBand?):
                // Bands: heavier first, then reps; colours and custom bands only with the same band.
                guard let byBand = nowBand.direction(from: beforeBand) else { continue }
                direction = byBand
            case (nil, nil):
                let tolerance = now.measure == .oneRepMax ? 0.25 : 0.5
                direction = now.value > before.value + tolerance ? .up : (now.value < before.value - tolerance ? .down : .same)
            default:
                continue
            }
            comparisons.append(ExerciseComparison(exerciseKey: item.exerciseKey, exerciseName: item.name, measure: now.measure,
                                                  before: before.value, now: now.value, direction: direction,
                                                  bandBefore: before.band?.band?.text, bandNow: now.band?.band?.text))
        }
        guard !comparisons.isEmpty else { return nil }
        return SessionComparison(previousDate: previous.date, exercises: comparisons,
                                 volumeDelta: session.workingVolumeKg - previous.workingVolumeKg)
    }

    /// The trend of one exercise since a date (one point per session, oldest first). A band exercise
    /// follows its latest band: the reps of the sessions done on that band.
    public static func trend(of exerciseKey: String, in sessions: [SessionRecord], since: Date) -> ExerciseTrend? {
        var entries: [(date: Date, name: String, measure: ExerciseComparison.Measure, value: Double, band: BandMeasure?)] = []
        for session in sessions.sorted(by: { $0.date < $1.date }) where session.date >= since {
            guard let item = session.content.exerciseItems.first(where: { $0.exerciseKey == exerciseKey && $0.completedSets > 0 }),
                  let m = measured(item, workoutKind: session.kind) else { continue }
            entries.append((session.date, item.name, m.measure, m.value, m.band))
        }
        guard let first = entries.first else { return nil }
        // The measure of the first session; for bands, the band of the latest one.
        let latestBand = entries.last { $0.measure == first.measure }?.band?.band
        let kept = entries.filter { entry in
            guard entry.measure == first.measure else { return false }
            switch (entry.band?.band, latestBand) {
            case (nil, nil): return true
            case let (band?, latest?): return band.isSameBand(as: latest)
            default: return false
            }
        }
        guard let last = kept.last else { return nil }
        return ExerciseTrend(exerciseKey: exerciseKey, exerciseName: last.name, measure: first.measure,
                             points: kept.map { TrendPoint(date: $0.date, value: $0.value) }, band: latestBand?.text)
    }

    /// The most-trained exercises since a date with their trends (most sessions first).
    public static func topTrends(in sessions: [SessionRecord], since: Date, limit: Int = 6) -> [ExerciseTrend] {
        var counts: [String: Int] = [:]
        for session in sessions where session.date >= since {
            for key in Set(session.content.exerciseItems.filter { $0.completedSets > 0 }.map(\.exerciseKey)) {
                counts[key, default: 0] += 1
            }
        }
        let keys = counts.filter { $0.value >= 2 }.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(limit * 2).map(\.key)
        return Array(keys.compactMap { trend(of: $0, in: sessions, since: since) }.filter { $0.sessions >= 2 }.prefix(limit))
    }

    /// The exercises done (never a cardio phase), the latest first.
    public static func exercises(in sessions: [SessionRecord]) -> [ExerciseSummary] {
        var map: [String: ExerciseSummary] = [:]
        for session in sessions {
            for item in session.content.exerciseItems where item.completedSets > 0 {
                if var existing = map[item.exerciseKey] {
                    existing.sessions += 1
                    if session.date > existing.lastDate {
                        existing.lastDate = session.date
                        existing.name = item.name
                    }
                    map[item.exerciseKey] = existing
                } else {
                    map[item.exerciseKey] = ExerciseSummary(key: item.exerciseKey, name: item.name, sessions: 1, lastDate: session.date)
                }
            }
        }
        return map.values.sorted { $0.lastDate > $1.lastDate }
    }

    public static func muscleSets(in sessions: [SessionRecord], since: Date, lookup: (WorkoutItem) -> [String]) -> [(muscle: String, sets: Int)] {
        var totals: [String: Int] = [:]
        for session in sessions where session.date >= since {
            for (muscle, count) in session.content.muscleSets(completedOnly: true, lookup: lookup) {
                totals[muscle, default: 0] += count
            }
        }
        return totals.map { (muscle: $0.key, sets: $0.value) }.sorted { $0.sets > $1.sets }
    }

    public static func kindMinutes(in sessions: [SessionRecord], since: Date) -> [(kind: WorkoutKind, minutes: Double)] {
        var totals: [WorkoutKind: Double] = [:]
        for session in sessions where session.date >= since {
            totals[session.kind, default: 0] += session.durationSeconds / 60
        }
        return totals.map { (kind: $0.key, minutes: $0.value) }.sorted { $0.minutes > $1.minutes }
    }
}

/// Totals of a period (Progress tiles).
public struct PeriodTotals: Hashable, Sendable {
    public var workouts: Int
    public var seconds: Double
    public var sets: Int
    public var volumeKg: Double
    /// Gym, cardio and other units (`SessionRecord.units`): a workout with a strength and a cardio
    /// part is one workout and two units.
    public var units: UnitCounts
    /// Some workout of the period has parts – the Workouts tile then shows the units too.
    public var hasParts: Bool

    public init(workouts: Int = 0, seconds: Double = 0, sets: Int = 0, volumeKg: Double = 0, units: UnitCounts = UnitCounts(),
                hasParts: Bool = false) {
        self.workouts = workouts
        self.seconds = seconds
        self.sets = sets
        self.volumeKg = volumeKg
        self.units = units
        self.hasParts = hasParts
    }
}

extension UnitCounts {
    /// "Gym 9 · Cardio 8" (with "Other 2" when there are other units) – the Workouts tile and the
    /// week tooltip on Progress.
    public var breakdownText: String {
        var parts = ["Gym \(gym)", "Cardio \(cardio)"]
        if other > 0 { parts.append("Other \(other)") }
        return parts.joined(separator: " · ")
    }
}

/// Minutes per workout type, George workouts and Apple Health workouts together.
public struct TypeTime: Hashable, Sendable, Identifiable {
    public var id: String { title }
    public var title: String
    /// For colour and symbol.
    public var kind: WorkoutKind
    public var minutes: Double
    /// Some of the time comes from Apple Health workouts (tennis, runs …).
    public var includesHealth: Bool

    public init(title: String, kind: WorkoutKind, minutes: Double, includesHealth: Bool) {
        self.title = title
        self.kind = kind
        self.minutes = minutes
        self.includesHealth = includesHealth
    }
}

public extension StatsEngine {
    /// Workouts, active time, done sets, volume and units of the sessions in an interval.
    static func totals(of sessions: [SessionRecord], in interval: DateInterval) -> PeriodTotals {
        var totals = PeriodTotals()
        for session in sessions where session.date >= interval.start && session.date < interval.end {
            totals.workouts += 1
            totals.seconds += session.durationSeconds
            // Working sets and volume (no warm-ups; each-side moves count both sides).
            totals.sets += session.content.workingSets
            totals.volumeKg += session.workingVolumeKg
            totals.units += session.units
            if session.content.hasParts { totals.hasParts = true }
        }
        return totals
    }

    /// All-time records that were set since a date – one per exercise (the most meaningful), newest first.
    /// Uses the finish screen's rule (`newRecords`): a record beats an earlier best, so the first time
    /// an exercise is done is never one. One pass, oldest first, with a running best per record.
    static func recordsSet(in sessions: [SessionRecord], since: Date) -> [PersonalRecord] {
        var best: [String: Double] = [:]
        var found: [String: PersonalRecord] = [:]
        for session in sessions.sorted(by: { $0.date < $1.date }) {
            for record in personalRecords(in: [session]) where record.metric != .volume {
                guard let old = best[record.id] else {
                    best[record.id] = record.value
                    continue
                }
                guard record.value > old + 0.0001 else { continue }
                best[record.id] = record.value
                if session.date >= since { found[record.id] = record }
            }
        }
        return collapsedPerExercise(Array(found.values))
    }

    /// Minutes per type in an interval: George workouts by kind, Apple Health workouts by sport.
    /// A Health sport with the same name as a George kind ("Yoga") shares its row.
    static func timeByType(_ sessions: [SessionRecord], external: [ExternalWorkout] = [], in interval: DateInterval) -> [TypeTime] {
        var rows: [String: TypeTime] = [:]
        func add(title: String, kind: WorkoutKind, minutes: Double, health: Bool) {
            let key = title.lowercased()
            if var row = rows[key] {
                row.minutes += minutes
                row.includesHealth = row.includesHealth || health
                rows[key] = row
            } else {
                rows[key] = TypeTime(title: title, kind: kind, minutes: minutes, includesHealth: health)
            }
        }
        for session in sessions where session.date >= interval.start && session.date < interval.end {
            add(title: session.kind.displayName, kind: session.kind, minutes: session.durationSeconds / 60, health: false)
        }
        for workout in external where workout.start >= interval.start && workout.start < interval.end {
            add(title: workout.name, kind: WorkoutKind(workout.activity), minutes: workout.durationSeconds / 60, health: true)
        }
        return rows.values.filter { $0.minutes > 0 }.sorted { ($0.minutes, $1.title) > ($1.minutes, $0.title) }
    }
}

/// Energy estimate from METs when no heart-rate based number is available.
public enum EnergyEstimator {
    /// kcal = MET × body mass (kg) × hours, scaled ±25% by effort (1–10, 5 = neutral).
    public static func kilocalories(kind: WorkoutKind, durationSeconds: Double, bodyMassKg: Double, effort: Int? = nil) -> Double {
        guard durationSeconds > 0 else { return 0 }
        var met = kind.met
        if let effort, effort > 0 {
            let factor = 1 + (Double(min(10, max(1, effort))) - 5) * 0.05
            met *= factor
        }
        return met * max(30, bodyMassKg) * durationSeconds / 3600
    }
}
