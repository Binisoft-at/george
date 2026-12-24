import Foundation

// The two workout payloads of a circle (owner decision 2026-12-24): each finished George workout with
// its details (`GSession`), and a workout template one member sends to the others (`GWorkout`, a
// George program CSV v2 the receiver adds through the import preview). Both come only from George's
// own records – never heart rate, kcal, Apple Health workouts, Hera, Nina or body values.

public extension PartnerRecords {
    /// `GSession` "session-<user>-<workout UUID>": one finished George workout, built by
    /// `PartnerSummary.sessions` while `PartnerSharing.workoutDetails` is on. The duration, hard sets,
    /// volume and records follow their own sharing choices (nil when off). Kept as long as day records.
    struct Session: PartnerPayload {
        public static let recordType = RecordType.session
        public var schemaVersion: Int
        public var modifiedAt: Date
        public var user: String
        /// The workout's id in the member's George.
        public var workoutID: UUID
        /// The day on the member's own calendar ("2026-12-21").
        public var day: String
        /// When it started, as George recorded it.
        public var startedAt: Date
        /// The workout's title – a name the person gave it, so readers filter it again (`shownTitle`).
        public var title: String
        /// `WorkoutKind` raw value ("gym", "cardio" …).
        public var kindRaw: String
        /// Active seconds as George timed them, pauses excluded (`PartnerSharing.minutes`).
        public var durationSeconds: Int?
        /// Done working sets of every exercise (warm-ups left out).
        public var setsDone: Int
        /// Done working sets of strength work (`PartnerSharing.hardSets`).
        public var hardSets: Int?
        /// Working volume in kg (`PartnerSharing.volume`).
        public var volumeKg: Double?
        /// How hard it felt, 1–10, when it was rated.
        public var effort: Int?
        /// The exercises in the order they were done (at most `maxExercises`).
        public var exercises: [PartnerExercise]
        /// New records in this workout, one per exercise (`PartnerSharing.records`).
        public var records: [PartnerHighlight]?

        /// A long workout keeps its first 40 exercises – enough for any card, and the record stays small.
        public static let maxExercises = 40

        enum CodingKeys: String, CodingKey {
            case schemaVersion, modifiedAt, user, workoutID, day, startedAt, title, durationSeconds, setsDone, hardSets,
                 volumeKg, effort, exercises, records
            case kindRaw = "kind"
        }

        public init(user: String, workoutID: UUID, day: String, startedAt: Date, title: String, kind: WorkoutKind,
                    modifiedAt: Date, durationSeconds: Int? = nil, setsDone: Int = 0, hardSets: Int? = nil,
                    volumeKg: Double? = nil, effort: Int? = nil, exercises: [PartnerExercise] = [],
                    records: [PartnerHighlight]? = nil, schemaVersion: Int = PartnerRecords.schemaVersion) {
            self.schemaVersion = schemaVersion
            self.modifiedAt = modifiedAt
            self.user = user
            self.workoutID = workoutID
            self.day = day
            self.startedAt = startedAt
            self.title = title
            kindRaw = kind.rawValue
            self.durationSeconds = durationSeconds.map { max(0, $0) }
            self.setsDone = max(0, setsDone)
            self.hardSets = hardSets.map { max(0, $0) }
            self.volumeKg = volumeKg.map { max(0, $0) }
            self.effort = effort.flatMap { (1...10).contains($0) ? $0 : nil }
            self.exercises = Array(exercises.prefix(Self.maxExercises))
            self.records = records
        }

        public var kind: WorkoutKind { WorkoutKind(kindRaw) }

        /// The title to show: the stored one when it passes the name filter (60 characters), else the
        /// kind's name ("Gym").
        public var shownTitle: String {
            PartnerNames.check(title, maxLength: PartnerNames.workoutNameLength).name ?? kind.displayName
        }

        /// "52 min · 6 exercises · 18 sets" – whatever the member shares.
        public var factsText: String {
            var parts: [String] = []
            if let durationSeconds, durationSeconds > 0 { parts.append(Format.minutes(Double(max(60, durationSeconds)))) }
            let count = exercises.count
            if count > 0 { parts.append(count == 1 ? "1 exercise" : "\(count) exercises") }
            if setsDone > 0 { parts.append(setsDone == 1 ? "1 set" : "\(setsDone) sets") }
            return parts.joined(separator: " · ")
        }

        public var recordName: String { Name.session(user, workout: workoutID) }
        public var author: String { user }
    }

    /// `GWorkout` "workout-<UUID>": a workout one member sends – to everyone in the circle, or to one
    /// partner (`to`). The receiver adds it through George's import preview; nothing is imported by
    /// itself. Deleted after `PartnerRetention.workoutKeepDays`.
    struct SharedWorkout: PartnerPayload {
        public static let recordType = RecordType.workout
        public var schemaVersion: Int
        public var modifiedAt: Date
        public var id: UUID
        public var from: String
        /// One member; nil for everyone in the circle.
        public var to: String?
        /// The template's name as the sender has it (filtered again when shown: `shownTitle`).
        public var title: String
        /// `WorkoutKind` raw value.
        public var kindRaw: String
        /// Exercises in it (for the card, before importing).
        public var exerciseCount: Int
        /// George program CSV v2 of one template (`ProgramCSV.export`), as George writes it.
        public var csv: String
        public var createdAt: Date

        /// The CSV's largest size: one template is a few kilobytes; a CloudKit record holds 1 MB.
        public static let maxCSVBytes = 256 * 1024

        enum CodingKeys: String, CodingKey {
            case schemaVersion, modifiedAt, id, from, to, title, exerciseCount, csv, createdAt
            case kindRaw = "kind"
        }

        public init(id: UUID = UUID(), from: String, to: String? = nil, title: String, kind: WorkoutKind,
                    exerciseCount: Int, csv: String, createdAt: Date, modifiedAt: Date? = nil,
                    schemaVersion: Int = PartnerRecords.schemaVersion) {
            self.schemaVersion = schemaVersion
            self.modifiedAt = modifiedAt ?? createdAt
            self.id = id
            self.from = from
            self.to = to
            self.title = title
            kindRaw = kind.rawValue
            self.exerciseCount = max(0, exerciseCount)
            self.csv = csv
            self.createdAt = createdAt
        }

        public var kind: WorkoutKind { WorkoutKind(kindRaw) }

        /// The title to show (see `Session.shownTitle`).
        public var shownTitle: String {
            PartnerNames.check(title, maxLength: PartnerNames.workoutNameLength).name ?? "Workout"
        }

        /// Something to import, small enough for one record, not addressed to its own sender.
        public var isValid: Bool {
            !csv.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && csv.utf8.count <= Self.maxCSVBytes && to != from
                && (to.map(PartnerRecords.Name.isUser) ?? true)
        }

        /// Whether `user` is meant to get it (everyone but the sender, or the one partner named).
        public func isFor(_ user: String) -> Bool {
            user != from && (to == nil || to == user)
        }

        /// "6 exercises · Gym"
        public var factsText: String {
            let count = exerciseCount == 1 ? "1 exercise" : "\(exerciseCount) exercises"
            return count + " · " + kind.displayName
        }

        public var recordName: String { Name.workout(id) }
        public var author: String { from }
    }
}

/// One exercise of a shared workout: its name, the working sets done, the best of them and its volume.
public struct PartnerExercise: Codable, Hashable, Sendable {
    /// The library's name, else the name the person gave it (filtered); "Custom exercise" when neither passes.
    public var name: String
    /// Done working sets (no warm-ups).
    public var setsDone: Int
    /// The best done working set; nil when none has a number.
    public var best: PartnerBestSet?
    /// Working volume in kg (`PartnerSharing.volume`); nil when not shared or a band or bodyweight move.
    public var volumeKg: Double?

    public init(name: String, setsDone: Int, best: PartnerBestSet? = nil, volumeKg: Double? = nil) {
        self.name = name
        self.setsDone = max(0, setsDone)
        self.best = best
        self.volumeKg = volumeKg
    }
}

/// The best set of an exercise: the heaviest by estimated max for weighted sets, the most reps for
/// bodyweight and band sets, the longest hold or the longest distance.
public struct PartnerBestSet: Codable, Hashable, Sendable {
    public var weightKg: Double?
    public var reps: Int?
    public var seconds: Int?
    public var meters: Double?
    /// The band used ("Red", "Heavy") on a band exercise.
    public var band: String?

    public init(weightKg: Double? = nil, reps: Int? = nil, seconds: Int? = nil, meters: Double? = nil, band: String? = nil) {
        self.weightKg = weightKg
        self.reps = reps
        self.seconds = seconds
        self.meters = meters
        self.band = band
    }

    /// "100 kg × 5", "12 reps", "Red band × 12", "1:30", "400 m".
    public func text(unit: WeightUnit = .kg) -> String {
        var parts: [String] = []
        if let band, !band.isEmpty {
            let shown = PartnerNames.check(band, maxLength: 24).name ?? "Band"
            parts.append(shown.lowercased().hasSuffix("band") ? shown : shown + " band")
        } else if let weightKg, weightKg > 0 {
            parts.append(Format.weight(weightKg, unit: unit))
        }
        if let reps, reps > 0 {
            parts.append(parts.isEmpty ? (reps == 1 ? "1 rep" : "\(reps) reps") : "× \(reps)")
        }
        if let meters, meters > 0 { parts.append(Format.distance(meters)) }
        if let seconds, seconds > 0 { parts.append(Format.clock(seconds)) }
        return parts.joined(separator: " ")
    }
}
