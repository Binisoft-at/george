import Foundation

// A member's `GSession` records: each finished George workout with its details, built from George's
// own synced records only (like `GDay`). The duration is George's timer, the effort the person's own
// rating; heart rate, kcal and anything from Apple Health never get in.

public extension PartnerSummary {
    /// Workout details from `from` through `through` (the same days as `days`, see `dayKeys`): one
    /// record per finished George workout while `sharing.workoutDetails` is on, none otherwise. The
    /// duration, hard sets, volume and records follow their own choices. `libraryName` as for `days`.
    static func sessions(_ input: Input, user: String, sharing: PartnerSharing, from: Date, through: Date,
                         calendar: Calendar, now: Date, libraryName: (String) -> String?) -> [PartnerRecords.Session] {
        guard sharing.workoutDetails,
              let keys = dayKeys(from: from, through: through, calendar: calendar, now: now) else { return [] }
        let sessions = georgeSessions(input.sessions)
            .sorted { ($0.record.date, $0.record.id.uuidString) < ($1.record.date, $1.record.id.uuidString) }
        let records = sharing.records ? recordsBySession(sessions.map(\.record), calendar: calendar, from: keys.first) : [:]
        var result: [PartnerRecords.Session] = []
        for session in sessions {
            let record = session.record
            let key = PartnerRecords.dayKey(for: record.date, calendar: calendar)
            guard key >= keys.first, key <= keys.last else { continue }
            let exercises = record.content.exerciseItems.compactMap { item in
                exercise(item, workoutKind: record.kind, sharesVolume: sharing.volume, libraryName: libraryName)
            }
            let title = PartnerNames.check(record.title, maxLength: PartnerNames.workoutNameLength).name ?? record.kind.displayName
            var shared = PartnerRecords.Session(user: user, workoutID: record.id, day: key,
                                                startedAt: PartnerRecords.normalized(record.date), title: title,
                                                kind: record.kind, modifiedAt: PartnerRecords.normalized(now),
                                                setsDone: record.content.workingSets, effort: session.effort,
                                                exercises: exercises)
            if sharing.minutes, record.durationSeconds.isFinite, record.durationSeconds > 0 {
                shared.durationSeconds = Int(record.durationSeconds.rounded())
            }
            if sharing.hardSets { shared.hardSets = hardSets(record) }
            if sharing.volume { shared.volumeKg = record.workingVolumeKg.rounded() }
            if sharing.records {
                shared.records = highlights(records[record.id] ?? [], libraryName: libraryName, limit: PartnerRecords.Session.maxRecords)
            }
            result.append(shared)
        }
        return result
    }

    /// `sessions` with the library names of `catalog`.
    static func sessions(_ input: Input, user: String, sharing: PartnerSharing, from: Date, through: Date,
                         calendar: Calendar, now: Date, catalog: ExerciseCatalog) -> [PartnerRecords.Session] {
        sessions(input, user: user, sharing: sharing, from: from, through: through, calendar: calendar, now: now,
                 libraryName: { catalog.exercise(id: $0)?.name })
    }

    /// What to upload for rebuilt workout details: new or changed records, and the names of `user`'s
    /// existing ones on `firstDay`…`lastDay` whose workout is gone (deleted, or details turned off).
    struct SessionChanges: Hashable, Sendable {
        public var save: [PartnerRecords.Session]
        public var delete: [String]

        public var isEmpty: Bool { save.isEmpty && delete.isEmpty }
    }

    static func sessionChanges(built: [PartnerRecords.Session], existing: [PartnerRecords.Session], user: String,
                               firstDay: String, lastDay: String) -> SessionChanges {
        let mine = existing.filter { $0.user == user }
        let old = Dictionary(mine.map { ($0.recordName, $0) }, uniquingKeysWith: { a, b in PartnerRecords.merge(local: a, remote: b) })
        let builtNames = Set(built.map(\.recordName))
        let save = built.filter { session in
            guard let before = old[session.recordName] else { return true }
            return !PartnerRecords.sameContent(session, before)
        }
        let delete = mine.filter { $0.day >= firstDay && $0.day <= lastDay && !builtNames.contains($0.recordName) }.map(\.recordName)
        return SessionChanges(save: save.sorted { ($0.startedAt, $0.recordName) < ($1.startedAt, $1.recordName) },
                              delete: Array(Set(delete)).sorted())
    }

    /// A stored record as readers show it: title and exercise names through `PartnerNames` again.
    static func shown(_ session: PartnerRecords.Session) -> PartnerRecords.Session {
        var copy = session
        copy.title = session.shownTitle
        copy.exercises = session.exercises.map { exercise in
            var shown = exercise
            shown.name = PartnerNames.shown(exercise.name, fallback: PartnerHighlight.customName, maxLength: PartnerNames.workoutNameLength)
            return shown
        }
        copy.records = session.records.map(shown)
        return copy
    }

    /// A stored day as readers show it: the highlights' exercise names through `PartnerNames` again.
    static func shown(_ day: PartnerRecords.Day) -> PartnerRecords.Day {
        guard let highlights = day.highlights else { return day }
        var copy = day
        copy.highlights = shown(highlights)
        return copy
    }

    // MARK: - Parts

    internal static func shown(_ highlights: [PartnerHighlight]) -> [PartnerHighlight] {
        highlights.map { highlight in
            var shown = highlight
            shown.exercise = PartnerNames.shown(highlight.exercise, fallback: PartnerHighlight.customName,
                                                maxLength: PartnerNames.workoutNameLength)
            return shown
        }
    }

    /// One exercise as partners see it; nil when none of its working sets is done.
    internal static func exercise(_ item: WorkoutItem, workoutKind: WorkoutKind, sharesVolume: Bool,
                                  libraryName: (String) -> String?) -> PartnerExercise? {
        let done = item.sets.filter { $0.isDone && $0.kind != .warmup }
        guard !done.isEmpty else { return nil }
        let name = exerciseName(item.exerciseKey, typedName: item.name, libraryName: libraryName)
        let usesBand = item.usesBand(workoutKind: workoutKind)
        var volume: Double?
        if sharesVolume, !usesBand {
            let kg = item.workingVolumeKg
            if kg > 0 { volume = kg.rounded() }
        }
        return PartnerExercise(name: name, setsDone: done.count, best: bestSet(done, mode: item.mode, usesBand: usesBand),
                               volumeKg: volume)
    }

    /// The best of done working sets: on a band the heaviest band (named scale) or most reps; with
    /// weight the highest estimated max; else the most reps, the longest hold or the longest distance.
    internal static func bestSet(_ sets: [WorkoutSet], mode: ExerciseMode, usesBand: Bool) -> PartnerBestSet? {
        if usesBand {
            var best: (value: Double, set: PartnerBestSet)?
            for set in sets {
                guard let level = set.bandLevel, let reps = set.effectiveReps, reps > 0 else { continue }
                let value = StatsEngine.bandRecordValue(band: level, reps: reps)
                if best == nil || value > (best?.value ?? 0) {
                    best = (value, PartnerBestSet(reps: reps, band: level.text))
                }
            }
            if let best { return best.set }
        } else {
            var best: (value: Double, set: PartnerBestSet)?
            for set in sets {
                guard let weight = set.effectiveWeight, weight > 0 else { continue }
                let reps = set.effectiveReps ?? 0
                let value = reps > 0 ? StatsEngine.oneRepMax(weight: weight, reps: reps) : weight
                if best == nil || value > (best?.value ?? 0) {
                    best = (value, PartnerBestSet(weightKg: weight, reps: reps > 0 ? reps : nil))
                }
            }
            if let best { return best.set }
        }
        switch mode {
        case .time:
            guard let seconds = sets.compactMap(\.effectiveSeconds).filter({ $0 > 0 }).max() else { break }
            return PartnerBestSet(seconds: seconds)
        case .distance:
            guard let meters = sets.compactMap(\.effectiveMeters).filter({ $0 > 0 }).max() else { break }
            return PartnerBestSet(meters: meters)
        case .reps:
            break
        }
        guard let reps = sets.compactMap(\.effectiveReps).filter({ $0 > 0 }).max() else { return nil }
        return PartnerBestSet(reps: reps)
    }

    /// New records per workout from `firstDay` on, one per exercise – `recordsByDay`'s rule.
    internal static func recordsBySession(_ sessions: [SessionRecord], calendar: Calendar,
                                          from firstDay: String) -> [UUID: [PersonalRecord]] {
        var best: [String: Double] = [:]
        var found: [UUID: [String: PersonalRecord]] = [:]
        for session in sessions.sorted(by: { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }) {
            let key = PartnerRecords.dayKey(for: session.date, calendar: calendar)
            for record in StatsEngine.personalRecords(in: [session]) where record.metric != .volume {
                guard let old = best[record.id] else {
                    best[record.id] = record.value
                    continue
                }
                guard record.value > old + 0.0001 else { continue }
                best[record.id] = record.value
                if key >= firstDay { found[session.id, default: [:]][record.id] = record }
            }
        }
        return found.mapValues { StatsEngine.collapsedPerExercise(Array($0.values)) }
    }
}

public extension PartnerRecords.Session {
    /// Records listed per workout.
    static let maxRecords = 5
}
