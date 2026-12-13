import Foundation

// MARK: - Sets

public enum SetKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case warmup, working, drop, failure
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .warmup: return "Warm-up"
        case .working: return "Working"
        case .drop: return "Drop set"
        case .failure: return "To failure"
        }
    }
    /// Short badge shown on set chips ("W", "D", "F"). Working sets show their number instead.
    public var badge: String? {
        switch self {
        case .warmup: return "W"
        case .working: return nil
        case .drop: return "D"
        case .failure: return "F"
        }
    }

    init(loose raw: String) {
        switch raw.trimmingCharacters(in: .whitespaces).lowercased() {
        case "w", "warmup", "warm-up", "warm up", "wu": self = .warmup
        case "d", "drop", "dropset", "drop set", "drop-set": self = .drop
        case "f", "failure", "to failure", "amrap": self = .failure
        default: self = .working
        }
    }
}

/// One set of an exercise: a target (what the template prescribes) plus the actual result.
/// Weights are always stored in kilograms.
public struct WorkoutSet: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var kind: SetKind
    public var targetReps: String?
    public var targetWeight: Double?
    public var targetLoad: String?
    public var targetSeconds: Int?
    public var targetMeters: Double?
    public var targetRPE: Double?
    public var reps: Int?
    public var weight: Double?
    public var seconds: Int?
    public var meters: Double?
    public var rpe: Double?
    public var isDone: Bool
    public var doneAt: Date?
    /// When the set was started (the Start button, or the timer of a timed set).
    public var startedAt: Date?
    public var note: String?
    /// True for a set George added during the workout itself – the drop set of "Can't finish? Lower
    /// the weight" and warm-ups from "Add warm-up sets". Such sets are not saved back into the
    /// template, and a new workout never starts with the tag. Nil (not stored) for planned sets.
    public var addedLive: Bool?
    /// Target reps in reserve, normalized ("3", "2-3" – see `RIRRange`). Never an RPE.
    public var targetRIR: String?
    /// Reps in reserve as answered, 0…10 (written instead of `rpe` when the set has a `targetRIR`).
    public var rir: Int?
    /// Closed without being done (a skipped or stopped phase). Nil when open or done – never set
    /// together with `isDone`.
    public var outcome: SetOutcome?
    /// The load or band really used, only when it differs from `targetLoad` – written only into
    /// content that already needs format 3 (`WorkoutContent.setLoad`).
    public var load: String?
    /// Optional extras of a cardio phase (watts, resistance, cadence, heart rate).
    public var cardio: CardioActuals?

    public init(
        id: UUID = UUID(), kind: SetKind = .working, targetReps: String? = nil, targetWeight: Double? = nil,
        targetLoad: String? = nil, targetSeconds: Int? = nil, targetMeters: Double? = nil, targetRPE: Double? = nil,
        reps: Int? = nil, weight: Double? = nil, seconds: Int? = nil, meters: Double? = nil, rpe: Double? = nil,
        isDone: Bool = false, doneAt: Date? = nil, startedAt: Date? = nil, note: String? = nil,
        targetRIR: String? = nil, rir: Int? = nil, outcome: SetOutcome? = nil, load: String? = nil, cardio: CardioActuals? = nil
    ) {
        self.id = id
        self.kind = kind
        self.targetReps = targetReps
        self.targetWeight = targetWeight
        self.targetLoad = targetLoad
        self.targetSeconds = targetSeconds
        self.targetMeters = targetMeters
        self.targetRPE = targetRPE
        self.reps = reps
        self.weight = weight
        self.seconds = seconds
        self.meters = meters
        self.rpe = rpe
        self.isDone = isDone
        self.doneAt = doneAt
        self.startedAt = startedAt
        self.note = note
        self.targetRIR = targetRIR
        self.rir = rir
        self.outcome = outcome
        self.load = load
        self.cardio = cardio
    }

    enum CodingKeys: String, CodingKey {
        case id, kind, targetReps, targetWeight, targetLoad, targetSeconds, targetMeters, targetRPE
        case reps, weight, seconds, meters, rpe, isDone, doneAt, startedAt, note, addedLive
        case targetRIR, rir, outcome, load, cardio
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        kind = (try? c.decodeIfPresent(SetKind.self, forKey: .kind)) ?? .working
        targetReps = try c.decodeIfPresent(String.self, forKey: .targetReps)
        targetWeight = try c.decodeIfPresent(Double.self, forKey: .targetWeight)
        targetLoad = try c.decodeIfPresent(String.self, forKey: .targetLoad)
        targetSeconds = try c.decodeIfPresent(Int.self, forKey: .targetSeconds)
        targetMeters = try c.decodeIfPresent(Double.self, forKey: .targetMeters)
        targetRPE = try c.decodeIfPresent(Double.self, forKey: .targetRPE)
        reps = try c.decodeIfPresent(Int.self, forKey: .reps)
        weight = try c.decodeIfPresent(Double.self, forKey: .weight)
        seconds = try c.decodeIfPresent(Int.self, forKey: .seconds)
        meters = try c.decodeIfPresent(Double.self, forKey: .meters)
        rpe = try c.decodeIfPresent(Double.self, forKey: .rpe)
        isDone = try c.decodeIfPresent(Bool.self, forKey: .isDone) ?? false
        doneAt = try c.decodeIfPresent(Date.self, forKey: .doneAt)
        startedAt = try c.decodeIfPresent(Date.self, forKey: .startedAt)
        note = try c.decodeIfPresent(String.self, forKey: .note)
        addedLive = try? c.decodeIfPresent(Bool.self, forKey: .addedLive)
        targetRIR = try? c.decodeIfPresent(String.self, forKey: .targetRIR)
        rir = try? c.decodeIfPresent(Int.self, forKey: .rir)
        // An outcome this build doesn't know reads as open.
        outcome = try? c.decodeIfPresent(SetOutcome.self, forKey: .outcome)
        load = try? c.decodeIfPresent(String.self, forKey: .load)
        cardio = try? c.decodeIfPresent(CardioActuals.self, forKey: .cardio)
    }

    /// Done, skipped or stopped: nothing more happens to the set in a live workout. Progress and
    /// completion still count done sets only.
    public var isClosed: Bool { isDone || outcome != nil }

    /// The load or band used: the actual one when it was logged, else the planned one.
    public var effectiveLoad: String? { load ?? targetLoad }

    /// Whether the set holds anything that only exists in content format 3.
    var usesFormat3Keys: Bool {
        targetRIR != nil || rir != nil || outcome != nil || load != nil || cardio != nil
    }

    /// Sets the load text: as what was really used (`load`, kept only when it differs from the plan)
    /// or as the plan (`targetLoad`). Empty text is no load.
    mutating func setLoad(_ text: String?, asActual: Bool) {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = (trimmed?.isEmpty ?? true) ? nil : trimmed
        if asActual {
            load = value == targetLoad ? nil : value
        } else {
            targetLoad = value
        }
    }

    /// Lower bound of the target reps ("8-12" -> 8, "AMRAP" -> nil).
    public var targetRepsValue: Int? {
        guard let raw = targetReps?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        let digits = raw.prefix { $0.isNumber }
        return Int(digits)
    }

    /// Reps that count for this set: actual if logged, otherwise the target.
    public var effectiveReps: Int? { reps ?? targetRepsValue }
    public var effectiveWeight: Double? { weight ?? targetWeight }
    public var effectiveSeconds: Int? { seconds ?? targetSeconds }
    public var effectiveMeters: Double? { meters ?? targetMeters }

    public var hasActuals: Bool {
        reps != nil || weight != nil || seconds != nil || meters != nil || rpe != nil
            || rir != nil || load != nil || cardio.map { !$0.isEmpty } == true
    }

    /// A copy that keeps the prescription (incl. `targetRIR`) but clears what was performed.
    public func clearedCopy(newID: Bool = true) -> WorkoutSet {
        var copy = self
        if newID { copy.id = UUID() }
        copy.reps = nil
        copy.weight = nil
        copy.seconds = nil
        copy.meters = nil
        copy.rpe = nil
        copy.isDone = false
        copy.doneAt = nil
        copy.startedAt = nil
        copy.rir = nil
        copy.outcome = nil
        copy.load = nil
        copy.cardio = nil
        return copy
    }

    /// Promote performed values to targets (used when saving a session back into a template). A rep
    /// range ("8-12") and a rep target that was missed stay as planned.
    public func promotedToTarget() -> WorkoutSet {
        var copy = clearedCopy()
        copy.addedLive = nil
        if let r = reps, !keepsTargetReps(over: r) { copy.targetReps = String(r) }
        if let w = weight { copy.targetWeight = w }
        if let s = seconds { copy.targetSeconds = s }
        if let m = meters { copy.targetMeters = m }
        if let load, !load.isEmpty { copy.targetLoad = load }
        return copy
    }

    /// Label like "12 × 20 kg", "30s", "400 m", "AMRAP · red band". The load or band is the one
    /// really used when `preferActual`, else the planned one.
    public func label(mode: ExerciseMode, unit: WeightUnit, preferActual: Bool = true) -> String {
        var parts: [String] = []
        switch mode {
        case .reps:
            let repsText: String? = {
                if preferActual, let r = reps { return String(r) }
                return targetReps
            }()
            let weightKg = preferActual ? (weight ?? targetWeight) : targetWeight
            if let repsText, !repsText.isEmpty {
                if let weightKg, weightKg > 0 {
                    parts.append("\(repsText) × \(Format.weight(weightKg, unit: unit))")
                } else {
                    parts.append(repsText)
                }
            } else if let weightKg, weightKg > 0 {
                parts.append(Format.weight(weightKg, unit: unit))
            }
        case .time:
            if let s = preferActual ? (seconds ?? targetSeconds) : targetSeconds {
                parts.append(Format.shortDuration(s))
            }
            if let weightKg = preferActual ? (weight ?? targetWeight) : targetWeight, weightKg > 0 {
                parts.append(Format.weight(weightKg, unit: unit))
            }
        case .distance:
            if let m = preferActual ? (meters ?? targetMeters) : targetMeters {
                parts.append(Format.distance(m))
            }
            if let s = preferActual ? (seconds ?? targetSeconds) : targetSeconds {
                parts.append(Format.shortDuration(s))
            }
        }
        if let load = preferActual ? effectiveLoad : targetLoad, !load.isEmpty { parts.append(load) }
        if parts.isEmpty { return "—" }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Items (one exercise inside a block)

public struct WorkoutItem: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    /// Library id ("fedb:Band_Pull_Apart", "george:band-face-pull") or "custom:<uuid>".
    public var exerciseID: String?
    public var name: String
    public var kind: WorkoutKind?
    public var mode: ExerciseMode
    public var sets: [WorkoutSet]
    public var perSide: Bool
    public var restSeconds: Int?
    public var tempo: String?
    public var notes: String?
    public var links: [String]
    public var equipment: String?
    public var muscles: [String]
    public var imageURL: String?
    /// How fatigued the trained muscles felt after this exercise, 0…1 (asked after the last set).
    public var fatigue: Double?
    /// In a superset/circuit: the round this item's first set belongs to. Set when an exercise
    /// is swapped mid-workout, so the replacement continues in the round the old one stopped at.
    public var roundOffset: Int?
    /// Set for a cardio phase: a timed item that chains into the next phase without rest (its cue
    /// is `notes`). Nil for exercises.
    public var phase: CardioPhase?

    public init(
        id: UUID = UUID(), exerciseID: String? = nil, name: String, kind: WorkoutKind? = nil,
        mode: ExerciseMode = .reps, sets: [WorkoutSet] = [], perSide: Bool = false, restSeconds: Int? = nil,
        tempo: String? = nil, notes: String? = nil, links: [String] = [], equipment: String? = nil,
        muscles: [String] = [], imageURL: String? = nil, fatigue: Double? = nil, phase: CardioPhase? = nil
    ) {
        self.id = id
        self.exerciseID = exerciseID
        self.name = name
        self.kind = kind
        self.mode = mode
        self.sets = sets
        self.perSide = perSide
        self.restSeconds = restSeconds
        self.tempo = tempo
        self.notes = notes
        self.links = links
        self.equipment = equipment
        self.muscles = muscles
        self.imageURL = imageURL
        self.fatigue = fatigue
        self.phase = phase
    }

    enum CodingKeys: String, CodingKey {
        case id, exerciseID, name, kind, mode, sets, perSide, restSeconds, tempo, notes, links, equipment, muscles, imageURL, fatigue, roundOffset
        case phase
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        exerciseID = try c.decodeIfPresent(String.self, forKey: .exerciseID)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "Exercise"
        kind = try c.decodeIfPresent(WorkoutKind.self, forKey: .kind)
        mode = (try? c.decodeIfPresent(ExerciseMode.self, forKey: .mode)) ?? .reps
        sets = try c.decodeIfPresent([WorkoutSet].self, forKey: .sets) ?? []
        perSide = try c.decodeIfPresent(Bool.self, forKey: .perSide) ?? false
        restSeconds = try c.decodeIfPresent(Int.self, forKey: .restSeconds)
        tempo = try c.decodeIfPresent(String.self, forKey: .tempo)
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        links = try c.decodeIfPresent([String].self, forKey: .links) ?? []
        equipment = try c.decodeIfPresent(String.self, forKey: .equipment)
        muscles = try c.decodeIfPresent([String].self, forKey: .muscles) ?? []
        imageURL = try c.decodeIfPresent(String.self, forKey: .imageURL)
        fatigue = try c.decodeIfPresent(Double.self, forKey: .fatigue)
        roundOffset = try c.decodeIfPresent(Int.self, forKey: .roundOffset)
        phase = try? c.decodeIfPresent(CardioPhase.self, forKey: .phase)
    }

    /// The title shown for the item: the phase title ("Hard") for a cardio phase, else its name.
    public var displayName: String { phase?.kind.displayName ?? name }

    /// A real exercise, not a cardio phase. PRs, history, prefill, the progression chip and
    /// celebrations look at these only.
    public var isExerciseItem: Bool { phase == nil }

    /// Whether the item is trained with an elastic band, so its load shows as a band level instead of
    /// a weight: its kind (or the workout's, as items often have none) is band, its equipment names a
    /// band, or a set's load reads as one. A display rule only; cardio phases never are.
    public func usesBand(workoutKind: WorkoutKind?) -> Bool {
        guard phase == nil else { return false }
        if (kind ?? workoutKind) == .band { return true }
        if let equipment, equipment.lowercased().contains("band") { return true }
        return sets.contains { BandLevel.parse($0.targetLoad) != nil || BandLevel.parse($0.load) != nil }
    }

    /// Stable key used to match the same exercise across sessions.
    public var exerciseKey: String {
        if let exerciseID, !exerciseID.isEmpty { return exerciseID }
        return "name:" + name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public var completedSets: Int { sets.filter(\.isDone).count }
    public var isComplete: Bool { !sets.isEmpty && sets.allSatisfy(\.isDone) }

    /// "3 × 12 · 20 kg · RIR 2–3 · rest 60s · each side"; a cardio phase reads "Hard · 4 × 4:00 · RPE 7–8".
    public func prescription(unit: WeightUnit) -> String {
        if let phase { return phasePrescription(phase) }
        var parts: [String] = []
        let working = sets.filter { $0.kind != .warmup }
        let warmups = sets.count - working.count
        // An exercise of warm-up sets only (e.g. an imported general warm-up) shows those sets.
        let shown = working.isEmpty ? sets : working
        let count = shown.count
        if let reference = shown.first {
            let labels = Set(shown.map { $0.label(mode: mode, unit: unit, preferActual: false) })
            if labels.count == 1 {
                let label = reference.label(mode: mode, unit: unit, preferActual: false)
                parts.append(label == "—" ? "\(count) set\(count == 1 ? "" : "s")" : "\(count) × \(label)")
            } else {
                let joined = shown.map { $0.label(mode: mode, unit: unit, preferActual: false) }.joined(separator: ", ")
                parts.append(joined)
            }
        } else {
            parts.append("No sets")
        }
        if warmups > 0 { parts.append(working.isEmpty ? "warm-up" : "+\(warmups) warm-up") }
        if let rir = sharedTargetRIR(of: working) { parts.append(rir.text) }
        if perSide { parts.append("each side") }
        if let tempo, !tempo.isEmpty { parts.append("tempo \(tempo)") }
        if let restSeconds, restSeconds > 0 { parts.append("rest \(Format.shortDuration(restSeconds))") }
        return parts.joined(separator: " · ")
    }

    /// The RIR target every working set shares; nil when there is none or they differ.
    private func sharedTargetRIR(of working: [WorkoutSet]) -> RIRRange? {
        guard let first = working.first?.targetRIR, working.allSatisfy({ $0.targetRIR == first }) else { return nil }
        return RIRRange(first)
    }

    /// "Hard · 4 × 4:00 · RPE 7–8", "Warm-up · 8:00 · Level 3" – the guide as stored on the phase.
    private func phasePrescription(_ phase: CardioPhase) -> String {
        var parts = [phase.kind.displayName]
        let durations = sets.map { max(0, $0.targetSeconds ?? 0) }
        if let first = durations.first {
            if Set(durations).count == 1 {
                parts.append(durations.count == 1 ? Format.clock(first) : "\(durations.count) × \(Format.clock(first))")
            } else {
                parts.append(durations.map(Format.clock).joined(separator: ", "))
            }
        }
        let loads = Set(sets.compactMap(\.targetLoad).filter { !$0.isEmpty })
        if loads.count == 1, let load = loads.first { parts.append(load) }
        let intensity = phase.intensityText(showHeartRate: false)
        if !intensity.isEmpty { parts.append(intensity) }
        return parts.joined(separator: " · ")
    }

    /// Number shown on a working set chip (warm-ups don't count).
    public func displayIndex(of set: WorkoutSet) -> String {
        if let badge = set.kind.badge { return badge }
        var n = 0
        for s in sets where s.kind != .warmup {
            n += 1
            if s.id == set.id { return String(n) }
        }
        return "•"
    }

    /// A new set copied from the last set (targets only). Sets added for today only (the drop set
    /// after "Can't finish", live warm-ups) are skipped: a copy would lose that tag and be planned.
    public func makeNextSet() -> WorkoutSet {
        if let last = sets.last(where: { $0.addedLive != true }) ?? sets.last {
            var next = last.clearedCopy()
            // Only today's sets left: a plain set with their numbers.
            if next.addedLive == true { next.kind = .working }
            next.addedLive = nil
            return next
        }
        switch mode {
        case .reps: return WorkoutSet(targetReps: "10")
        case .time: return WorkoutSet(targetSeconds: 30)
        case .distance: return WorkoutSet(targetMeters: 400)
        }
    }
}

// MARK: - Blocks (single exercise, superset, circuit, ...)

public enum BlockStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case single, superset, circuit, emom, amrap, interval
    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .single: return "Straight sets"
        case .superset: return "Superset"
        case .circuit: return "Circuit"
        case .emom: return "EMOM"
        case .amrap: return "AMRAP"
        case .interval: return "Intervals"
        }
    }
    public var symbol: String {
        switch self {
        case .single: return "square.stack"
        case .superset: return "link"
        case .circuit: return "arrow.triangle.2.circlepath"
        case .emom: return "timer"
        case .amrap: return "infinity"
        case .interval: return "metronome"
        }
    }
    /// Whether exercises alternate round by round.
    public var isGrouped: Bool { self != .single }

    init(loose raw: String, itemCount: Int) {
        switch raw.trimmingCharacters(in: .whitespaces).lowercased() {
        case "superset", "ss", "pair", "super set": self = .superset
        case "circuit", "giant", "giant set", "giantset", "triset", "tri-set": self = .circuit
        case "emom": self = .emom
        case "amrap": self = .amrap
        case "interval", "intervals", "tabata", "hiit": self = .interval
        case "single", "straight", "straight sets", "none": self = itemCount > 1 ? .superset : .single
        default:
            if itemCount <= 1 { self = .single } else if itemCount == 2 { self = .superset } else { self = .circuit }
        }
    }
}

public struct WorkoutBlock: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    /// Section header shown above this block ("WARM-UP", "MAIN", "FINISHER").
    public var section: String?
    public var style: BlockStyle
    public var rounds: Int?
    public var restAfterRoundSeconds: Int?
    public var timeCapSeconds: Int?
    public var notes: String?
    public var items: [WorkoutItem]
    /// The part of the workout (strength or cardio); nil in workouts without parts.
    public var part: WorkoutPart?
    /// The block's role in its part; nil means `.main`.
    public var role: BlockRole?
    /// Where a grouped block rests; nil means after each round (also after the last one).
    public var roundRest: RoundRestPlacement?

    public init(
        id: UUID = UUID(), section: String? = nil, style: BlockStyle = .single, rounds: Int? = nil,
        restAfterRoundSeconds: Int? = nil, timeCapSeconds: Int? = nil, notes: String? = nil, items: [WorkoutItem] = [],
        part: WorkoutPart? = nil, role: BlockRole? = nil, roundRest: RoundRestPlacement? = nil
    ) {
        self.id = id
        self.section = section
        self.style = style
        self.rounds = rounds
        self.restAfterRoundSeconds = restAfterRoundSeconds
        self.timeCapSeconds = timeCapSeconds
        self.notes = notes
        self.items = items
        self.part = part
        self.role = role
        self.roundRest = roundRest
    }

    enum CodingKeys: String, CodingKey {
        case id, section, style, rounds, restAfterRoundSeconds, timeCapSeconds, notes, items
        case part, role, roundRest
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        section = try c.decodeIfPresent(String.self, forKey: .section)
        style = (try? c.decodeIfPresent(BlockStyle.self, forKey: .style)) ?? .single
        rounds = try c.decodeIfPresent(Int.self, forKey: .rounds)
        restAfterRoundSeconds = try c.decodeIfPresent(Int.self, forKey: .restAfterRoundSeconds)
        timeCapSeconds = try c.decodeIfPresent(Int.self, forKey: .timeCapSeconds)
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        items = try c.decodeIfPresent([WorkoutItem].self, forKey: .items) ?? []
        // Unknown values (a newer George): no part, the main role, rest after each round.
        part = try? c.decodeIfPresent(WorkoutPart.self, forKey: .part)
        role = try? c.decodeIfPresent(BlockRole.self, forKey: .role)
        roundRest = try? c.decodeIfPresent(RoundRestPlacement.self, forKey: .roundRest)
    }

    /// Rounds of a superset/circuit: the planned number, else as many as its exercises fill (warm-ups,
    /// drop sets and a swapped exercise's replacement don't add rounds – see `roundSlots`).
    public var roundCount: Int { rounds ?? workingRoundCount }

    /// The (part, role) group the block belongs to – what a plan variant replaces.
    public var slot: BlockSlot { BlockSlot(part: part, role: role ?? .main) }

    /// A straight-set block for items taken out of this one (ungroup, detach, duplicate): the same
    /// section, part and role, so nothing moves to another part or counts differently.
    func splitOff(_ items: [WorkoutItem]) -> WorkoutBlock {
        WorkoutBlock(section: section, style: .single, items: items, part: part, role: role)
    }

    /// A block of cardio phases only (no rest between them, no round rest).
    public var isPhaseBlock: Bool { !items.isEmpty && items.allSatisfy { $0.phase != nil } }

    /// The round sets item `itemIndex` should have: the block's rounds, one fewer for an active
    /// recovery in a group that rests only between rounds (nothing follows the last round).
    public func expectedRoundSets(itemIndex: Int) -> Int {
        max(0, roundCount - roundShortfall(itemIndex: itemIndex))
    }

    /// 1 for an active-recovery phase in a group that rests only between rounds, else 0.
    func roundShortfall(itemIndex: Int) -> Int {
        guard style.isGrouped, roundRest == .betweenRounds, items.indices.contains(itemIndex),
              items[itemIndex].phase?.kind == .activeRecovery else { return 0 }
        return 1
    }

    /// Rough time of the block: work per set plus rests (see `WorkoutContent.estimatedSeconds()`).
    /// A cardio phase takes exactly its planned time – no overhead, no rest, no round rest.
    public var estimatedSeconds: Int {
        var total = 0
        for item in items {
            for set in item.sets {
                if item.phase != nil {
                    total += max(0, set.targetSeconds ?? 0)
                    continue
                }
                let work: Int
                switch item.mode {
                case .reps: work = max(20, (set.targetRepsValue ?? 10) * 3)
                case .time: work = set.targetSeconds ?? 30
                case .distance: work = set.targetSeconds ?? Int((set.targetMeters ?? 400) / 3)
                }
                total += work * (item.perSide ? 2 : 1)
                if style == .single {
                    total += item.restSeconds ?? 60
                } else {
                    total += 10
                }
            }
        }
        if style.isGrouped && !isPhaseBlock {
            // The v1 rule rests after every round; between rounds leaves out the last one.
            let rests = roundRest == .betweenRounds ? roundCount - 1 : roundCount
            total += (restAfterRoundSeconds ?? 60) * max(0, rests)
        }
        return total
    }

    /// Whether the block holds anything that only exists in content format 3.
    var usesFormat3Keys: Bool {
        part != nil || role != nil || roundRest != nil
            || items.contains { $0.phase != nil || $0.sets.contains(where: \.usesFormat3Keys) }
    }

    public var title: String {
        if items.count == 1 { return items[0].name }
        return "\(style.displayName) · \(items.count) exercises"
    }
}

// MARK: - Content

/// Everything inside a workout: ordered blocks of exercises with their sets.
/// Stored as JSON in templates and sessions so the whole structure syncs as one value.
public struct WorkoutContent: Codable, Hashable, Sendable {
    /// The newest format this build reads and writes. Bump it whenever a field is added to the
    /// content (sets, items, blocks): a device on an older build then refuses to overwrite it instead
    /// of silently dropping the new field everywhere (see `StoredContent`). 1: the first format;
    /// 2: `roundOffset`; 3: parts, phases, RIR, set outcomes, actual loads, cardio extras, plan, origin.
    public static let currentVersion = 3

    /// The format the content was read from: `currentVersion` for anything this build understands
    /// (older formats are read up to it), higher when it came from a newer George.
    public var version: Int
    public var blocks: [WorkoutBlock]
    /// A template's week versions and alternatives. Sessions never carry it.
    public var plan: TemplatePlan?
    /// Where a session made from a plan came from: the planned prescription and the choice made.
    public var origin: SessionOrigin?

    public init(blocks: [WorkoutBlock] = [], plan: TemplatePlan? = nil, origin: SessionOrigin? = nil) {
        self.version = WorkoutContent.currentVersion
        self.blocks = blocks
        self.plan = plan
        self.origin = origin
    }

    enum CodingKeys: String, CodingKey { case version, blocks, plan, origin }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let stored = (try? c.decodeIfPresent(Int.self, forKey: .version)) ?? 1
        version = max(stored, WorkoutContent.currentVersion)
        blocks = try c.decodeIfPresent([WorkoutBlock].self, forKey: .blocks) ?? []
        plan = try c.decodeIfPresent(TemplatePlan.self, forKey: .plan)
        origin = try c.decodeIfPresent(SessionOrigin.self, forKey: .origin)
    }

    /// Writes the lowest format that holds the content (`requiredVersion`), so a workout without
    /// any of the format-3 fields stays format 2 and fully usable on an older George. Content read
    /// from a newer format keeps its number.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(version > WorkoutContent.currentVersion ? version : requiredVersion, forKey: .version)
        try c.encode(blocks, forKey: .blocks)
        try c.encodeIfPresent(plan, forKey: .plan)
        try c.encodeIfPresent(origin, forKey: .origin)
    }

    /// 3 when any field of format 3 is present (block `part`, `role`, `roundRest`; item `phase`; set
    /// `targetRIR`, `rir`, `outcome`, `load`, `cardio`; `plan`, `origin`), else 2.
    public var requiredVersion: Int {
        if plan != nil || origin != nil || blocks.contains(where: \.usesFormat3Keys) { return 3 }
        return 2
    }

    public static let empty = WorkoutContent()

    // MARK: Encoding

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return d
    }()

    /// Lenient read for lists and stats: empty content when there is nothing or it can't be read.
    /// Never write the result back over the stored data – see `StoredContent.write(_:over:)`.
    public static func decode(_ data: Data?) -> WorkoutContent {
        (try? decodeStrict(data)) ?? WorkoutContent()
    }

    /// Strict read: no data or empty data is an empty workout; data that can't be read throws.
    public static func decodeStrict(_ data: Data?) throws -> WorkoutContent {
        guard let data, !data.isEmpty else { return WorkoutContent() }
        return try decoder.decode(WorkoutContent.self, from: data)
    }

    /// The stored form. Throws when the content holds a number JSON can't carry (NaN, infinity).
    public func encodedData() throws -> Data {
        try WorkoutContent.encoder.encode(self)
    }

    /// The stored form, nil when it can't be encoded – never empty data that would erase a workout.
    public func encoded() -> Data? {
        try? encodedData()
    }

    // MARK: Queries

    public var isEmpty: Bool { blocks.allSatisfy { $0.items.isEmpty } }
    public var allItems: [WorkoutItem] { blocks.flatMap(\.items) }
    public var exerciseCount: Int { blocks.reduce(0) { $0 + $1.items.count } }
    public var totalSets: Int { allItems.reduce(0) { $0 + $1.sets.count } }
    public var completedSets: Int { allItems.reduce(0) { $0 + $1.completedSets } }
    public var progress: Double { totalSets == 0 ? 0 : Double(completedSets) / Double(totalSets) }
    public var isComplete: Bool { totalSets > 0 && completedSets == totalSets }
    public var hasAnyActuals: Bool { allItems.contains { $0.sets.contains { $0.isClosed || $0.hasActuals } } }

    /// The exercises without cardio phases – what PRs, history, prefill and celebrations look at.
    public var exerciseItems: [WorkoutItem] { allItems.filter(\.isExerciseItem) }

    /// Whether the workout is split into parts (strength, cardio): any block has a part.
    public var hasParts: Bool { blocks.contains { $0.part != nil } }

    /// The part block `index` counts for: its own, strength for a block left without one in a
    /// workout with parts, nil in a workout without parts.
    public func part(ofBlock index: Int) -> WorkoutPart? {
        guard blocks.indices.contains(index), hasParts else { return nil }
        return blocks[index].part ?? .strength
    }

    /// Ordered distinct section titles.
    public var sections: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for block in blocks {
            if let s = block.section, !s.isEmpty, !seen.contains(s) {
                seen.insert(s)
                result.append(s)
            }
        }
        return result
    }

    /// Total volume (reps × kg) of completed sets.
    public var volumeKg: Double {
        var total = 0.0
        for item in allItems {
            let sides: Double = item.perSide ? 2 : 1
            for set in item.sets where set.isDone {
                let reps = Double(set.effectiveReps ?? 0)
                let weight = set.effectiveWeight ?? 0
                total += reps * weight * sides
            }
        }
        return total
    }

    public var completedReps: Int {
        var total = 0
        for item in allItems {
            let sides = item.perSide ? 2 : 1
            for set in item.sets where set.isDone {
                total += (set.effectiveReps ?? 0) * sides
            }
        }
        return total
    }

    /// Distinct kinds of the exercises (falls back to the provided default).
    public func kinds(default fallback: WorkoutKind) -> [WorkoutKind] {
        let all = allItems.map { $0.kind ?? fallback }
        return Array(Set(all)).sorted()
    }

    /// Rough duration estimate: work time per set plus rest. Cardio phases count exactly their
    /// planned time (a 4 × 4 with 3 recoveries between and 8 + 5 minutes around it is 38:00); a group
    /// that rests only between rounds has one round rest fewer. See `WorkoutBlock.estimatedSeconds`.
    public func estimatedSeconds() -> Int {
        blocks.reduce(0) { $0 + $1.estimatedSeconds }
    }

    /// `estimatedSeconds()` of one part's blocks (see `part(ofBlock:)`); 0 in a workout without parts.
    public func plannedSeconds(part: WorkoutPart) -> Int {
        blocks.indices.reduce(0) { total, b in self.part(ofBlock: b) == part ? total + blocks[b].estimatedSeconds : total }
    }

    public func summary(unit: WeightUnit = .kg) -> String {
        let minutes = Int((Double(estimatedSeconds()) / 60).rounded())
        var parts = ["\(exerciseCount) exercise\(exerciseCount == 1 ? "" : "s")", "\(totalSets) set\(totalSets == 1 ? "" : "s")"]
        if minutes > 0 { parts.append("~\(minutes) min") }
        return parts.joined(separator: " · ")
    }

    /// Sets per primary muscle (completed only if `completedOnly`).
    public func muscleSets(completedOnly: Bool, lookup: (WorkoutItem) -> [String] = { $0.muscles }) -> [String: Int] {
        var result: [String: Int] = [:]
        for item in allItems {
            let count = completedOnly ? item.completedSets : item.sets.count
            guard count > 0 else { continue }
            for muscle in lookup(item) {
                result[muscle, default: 0] += count
            }
        }
        return result
    }

    // MARK: Locating

    public struct SetRef: Hashable, Sendable {
        public var blockIndex: Int
        public var itemIndex: Int
        public var setIndex: Int
        public init(blockIndex: Int, itemIndex: Int, setIndex: Int) {
            self.blockIndex = blockIndex
            self.itemIndex = itemIndex
            self.setIndex = setIndex
        }
    }

    public func locate(setID: UUID) -> SetRef? {
        for (b, block) in blocks.enumerated() {
            for (i, item) in block.items.enumerated() {
                if let s = item.sets.firstIndex(where: { $0.id == setID }) {
                    return SetRef(blockIndex: b, itemIndex: i, setIndex: s)
                }
            }
        }
        return nil
    }

    public func locate(itemID: UUID) -> (block: Int, item: Int)? {
        for (b, block) in blocks.enumerated() {
            if let i = block.items.firstIndex(where: { $0.id == itemID }) { return (b, i) }
        }
        return nil
    }

    public func item(id: UUID) -> WorkoutItem? {
        guard let loc = locate(itemID: id) else { return nil }
        return blocks[loc.block].items[loc.item]
    }

    public func set(id: UUID) -> WorkoutSet? {
        guard let ref = locate(setID: id) else { return nil }
        return blocks[ref.blockIndex].items[ref.itemIndex].sets[ref.setIndex]
    }

    public func item(at ref: SetRef) -> WorkoutItem? {
        guard blocks.indices.contains(ref.blockIndex), blocks[ref.blockIndex].items.indices.contains(ref.itemIndex) else { return nil }
        return blocks[ref.blockIndex].items[ref.itemIndex]
    }

    public func set(at ref: SetRef) -> WorkoutSet? {
        guard let item = item(at: ref), item.sets.indices.contains(ref.setIndex) else { return nil }
        return item.sets[ref.setIndex]
    }

    // MARK: Execution order

    /// One set's place in a superset/circuit: its round, and whether it is a drop set that follows the
    /// set before it straight away (same round, no rest).
    public struct RoundSlot: Hashable, Sendable {
        public var round: Int
        public var itemIndex: Int
        public var setIndex: Int
        /// 0 for the set itself, 1, 2 … for drop sets that follow it.
        public var follower: Int
    }

    /// The slots of a grouped block in the order they are done: warm-ups first as a straight lead-in
    /// (round -1, exercise by exercise), then round by round, each item's set followed by its drop
    /// sets. Items that replaced a swapped exercise start at their `roundOffset`.
    public func roundSlots(ofBlock b: Int) -> [RoundSlot] {
        guard blocks.indices.contains(b) else { return [] }
        return blocks[b].roundSlots()
    }

    /// Rows of a grouped block for the board: per round, the (item, set) pairs done in it.
    public func roundGrid(ofBlock b: Int) -> [[RoundSlot]] {
        var rows: [Int: [RoundSlot]] = [:]
        for slot in roundSlots(ofBlock: b) { rows[slot.round, default: []].append(slot) }
        return rows.keys.sorted().map { rows[$0] ?? [] }
    }

    /// The order sets are performed in. Straight sets run item by item; grouped blocks
    /// alternate exercises round by round (A1, B1, A2, B2, ...), drop sets right after their set.
    public func executionOrder() -> [SetRef] {
        var order: [SetRef] = []
        for (b, block) in blocks.enumerated() {
            if block.style.isGrouped && block.items.count > 1 {
                for slot in roundSlots(ofBlock: b) {
                    order.append(SetRef(blockIndex: b, itemIndex: slot.itemIndex, setIndex: slot.setIndex))
                }
            } else {
                for (i, item) in block.items.enumerated() {
                    for s in item.sets.indices {
                        order.append(SetRef(blockIndex: b, itemIndex: i, setIndex: s))
                    }
                }
            }
        }
        return order
    }

    /// Where "current" belongs after the workout was edited: the same set while it is still open,
    /// otherwise the next open set after the one that came before it (`anchorID`), so an edit
    /// elsewhere never moves the plan back to something skipped earlier.
    public func resolveCurrent(currentID: UUID?, anchorID: UUID?) -> SetRef? {
        if let currentID, let ref = locate(setID: currentID), set(at: ref)?.isClosed == false { return ref }
        if let anchorID, let anchor = locate(setID: anchorID) { return nextPendingSet(after: anchor) }
        return nextPendingSet()
    }

    /// The set before `ref` in execution order (the anchor for `resolveCurrent`).
    public func setBefore(_ ref: SetRef) -> SetRef? {
        let order = executionOrder()
        guard let index = order.firstIndex(of: ref), index > 0 else { return nil }
        return order[index - 1]
    }

    /// The first open set (not done, skipped or stopped), in execution order.
    public func nextPendingSet(after current: SetRef? = nil) -> SetRef? {
        let order = executionOrder()
        var startIndex = 0
        if let current, let idx = order.firstIndex(of: current) { startIndex = idx + 1 }
        if startIndex < order.count {
            for ref in order[startIndex...] where set(at: ref)?.isClosed == false { return ref }
        }
        // Wrap around to anything left open earlier (never to a skipped or stopped set).
        for ref in order where set(at: ref)?.isClosed == false { return ref }
        return nil
    }

    /// Rest to take after finishing the set at `ref`, or nil when no rest is needed. A set followed
    /// by its drop set gets no rest; grouped blocks rest after the last set of a round – except after
    /// the last round when the group rests only between rounds. Cardio phases never rest: the next
    /// phase follows.
    public func restAfter(_ ref: SetRef, defaultRest: Int) -> Int? {
        guard let item = item(at: ref) else { return nil }
        if item.phase != nil { return nil }
        if item.sets.indices.contains(ref.setIndex + 1), item.sets[ref.setIndex + 1].kind == .drop { return nil }
        let block = blocks[ref.blockIndex]
        if block.style.isGrouped && block.items.count > 1 {
            // Rest only after the last set of a round.
            let slots = roundSlots(ofBlock: ref.blockIndex)
            guard let slot = slots.first(where: { $0.itemIndex == ref.itemIndex && $0.setIndex == ref.setIndex }) else { return nil }
            // Warm-ups run as a lead-in before the first round: no round rest after them.
            if slot.round < 0 { return nil }
            if block.roundRest == .betweenRounds, slot.round >= (slots.last?.round ?? 0) { return nil }
            let lastInRound = slots.last { $0.round == slot.round }
            if lastInRound?.itemIndex == slot.itemIndex && lastInRound?.setIndex == slot.setIndex {
                return block.restAfterRoundSeconds ?? item.restSeconds ?? defaultRest
            }
            return nil
        }
        let rest = item.restSeconds ?? defaultRest
        return rest > 0 ? rest : nil
    }

    // MARK: Mutations

    public mutating func updateSet(id: UUID, _ body: (inout WorkoutSet) -> Void) {
        guard let ref = locate(setID: id) else { return }
        body(&blocks[ref.blockIndex].items[ref.itemIndex].sets[ref.setIndex])
    }

    public mutating func updateItem(id: UUID, _ body: (inout WorkoutItem) -> Void) {
        guard let loc = locate(itemID: id) else { return }
        body(&blocks[loc.block].items[loc.item])
    }

    public mutating func updateBlock(id: UUID, _ body: (inout WorkoutBlock) -> Void) {
        guard let index = blocks.firstIndex(where: { $0.id == id }) else { return }
        body(&blocks[index])
    }

    /// Toggle a set. When completing, targets are copied into actuals if nothing was logged. A
    /// skipped or stopped set is completed (its outcome goes): ticking it says it was done.
    @discardableResult
    public mutating func toggleSet(id: UUID, at date: Date = Date()) -> Bool {
        var nowDone = false
        updateSet(id: id) { set in
            if set.outcome != nil && !set.isDone {
                set.outcome = nil
                set.isDone = true
            } else {
                set.isDone.toggle()
                set.outcome = nil
            }
            nowDone = set.isDone
            if set.isDone {
                set.doneAt = date
                if set.reps == nil, let r = set.targetRepsValue { set.reps = r }
                if set.weight == nil, let w = set.targetWeight { set.weight = w }
                if set.seconds == nil, let s = set.targetSeconds { set.seconds = s }
                if set.meters == nil, let m = set.targetMeters { set.meters = m }
            } else {
                set.doneAt = nil
            }
        }
        return nowDone
    }

    public mutating func setAllSets(of itemID: UUID, done: Bool, at date: Date = Date()) {
        updateItem(id: itemID) { item in
            for i in item.sets.indices where item.sets[i].isDone != done {
                item.sets[i].isDone = done
                item.sets[i].doneAt = done ? date : nil
                if done {
                    item.sets[i].outcome = nil
                    if item.sets[i].reps == nil { item.sets[i].reps = item.sets[i].targetRepsValue }
                    if item.sets[i].weight == nil { item.sets[i].weight = item.sets[i].targetWeight }
                    if item.sets[i].seconds == nil { item.sets[i].seconds = item.sets[i].targetSeconds }
                }
            }
        }
    }

    public mutating func addSet(to itemID: UUID) {
        updateItem(id: itemID) { item in item.sets.append(item.makeNextSet()) }
    }

    /// The band or load chosen for every open set of an exercise (the band chip, "same for the rest").
    /// See `setLoad(_:setID:)`.
    public mutating func setLoad(_ text: String?, forOpenSetsOf itemID: UUID) {
        let writesActual = requiredVersion >= 3
        updateItem(id: itemID) { item in
            for i in item.sets.indices where !item.sets[i].isClosed {
                item.sets[i].setLoad(text, asActual: writesActual)
            }
        }
    }

    /// The band or load of one set. Content that already needs format 3 keeps the plan and stores
    /// what was really used in `load` (only when it differs from `targetLoad`); plain content
    /// changes `targetLoad` exactly as before, so a v7-style workout stays format 2.
    public mutating func setLoad(_ text: String?, setID: UUID) {
        let writesActual = requiredVersion >= 3
        updateSet(id: setID) { $0.setLoad(text, asActual: writesActual) }
    }

    public mutating func removeSet(id: UUID) {
        guard let ref = locate(setID: id) else { return }
        blocks[ref.blockIndex].items[ref.itemIndex].sets.remove(at: ref.setIndex)
    }

    public mutating func duplicateSet(id: UUID) {
        guard let ref = locate(setID: id) else { return }
        let copy = blocks[ref.blockIndex].items[ref.itemIndex].sets[ref.setIndex].clearedCopy()
        blocks[ref.blockIndex].items[ref.itemIndex].sets.insert(copy, at: ref.setIndex + 1)
    }

    /// Append exercises. With `asGroup` they form one superset/circuit block. In a workout with
    /// parts they join the part of the last block (as its main work).
    public mutating func append(items newItems: [WorkoutItem], asGroup: Bool = false, section: String? = nil) {
        guard !newItems.isEmpty else { return }
        let resolvedSection = section ?? blocks.last?.section
        let part = blocks.last?.part
        if asGroup && newItems.count > 1 {
            blocks.append(WorkoutBlock(section: resolvedSection, style: newItems.count == 2 ? .superset : .circuit, items: newItems,
                                       part: part))
        } else {
            for item in newItems {
                blocks.append(WorkoutBlock(section: resolvedSection, style: .single, items: [item], part: part))
            }
        }
    }

    /// Insert exercises right after the given item (or at the end), in the same section, part and
    /// role as its block.
    public mutating func insert(items newItems: [WorkoutItem], afterItem itemID: UUID?) {
        guard let itemID, let loc = locate(itemID: itemID) else {
            append(items: newItems)
            return
        }
        let anchor = blocks[loc.block]
        let newBlocks = newItems.map {
            WorkoutBlock(section: anchor.section, style: .single, items: [$0], part: anchor.part, role: anchor.role)
        }
        blocks.insert(contentsOf: newBlocks, at: loc.block + 1)
    }

    public mutating func removeItem(id: UUID) {
        guard let loc = locate(itemID: id) else { return }
        blocks[loc.block].items.remove(at: loc.item)
        normalizeBlocks()
    }

    public mutating func duplicateItem(id: UUID) {
        guard let loc = locate(itemID: id) else { return }
        var copy = blocks[loc.block].items[loc.item]
        copy.id = UUID()
        copy.sets = copy.sets.map { $0.clearedCopy() }
        if blocks[loc.block].style.isGrouped {
            blocks[loc.block].items.insert(copy, at: loc.item + 1)
        } else {
            blocks.insert(blocks[loc.block].splitOff([copy]), at: loc.block + 1)
        }
    }

    public mutating func removeBlock(id: UUID) {
        blocks.removeAll { $0.id == id }
    }

    public mutating func moveBlocks(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.sorted().map { blocks[$0] }
        var remaining: [WorkoutBlock] = []
        var insertAt = destination
        for (index, block) in blocks.enumerated() {
            if source.contains(index) {
                if index < destination { insertAt -= 1 }
            } else {
                remaining.append(block)
            }
        }
        insertAt = max(0, min(insertAt, remaining.count))
        remaining.insert(contentsOf: moving, at: insertAt)
        blocks = remaining
    }

    public mutating func moveItems(inBlock blockID: UUID, fromOffsets source: IndexSet, toOffset destination: Int) {
        guard let b = blocks.firstIndex(where: { $0.id == blockID }) else { return }
        var items = blocks[b].items
        let moving = source.sorted().map { items[$0] }
        var insertAt = destination
        for index in source.sorted(by: >) {
            items.remove(at: index)
            if index < destination { insertAt -= 1 }
        }
        insertAt = max(0, min(insertAt, items.count))
        items.insert(contentsOf: moving, at: insertAt)
        blocks[b].items = items
    }

    /// Move an exercise one position up or down in execution order (crossing block boundaries).
    public mutating func moveItem(id: UUID, by offset: Int) {
        guard let loc = locate(itemID: id) else { return }
        let block = blocks[loc.block]
        if block.items.count > 1 {
            let target = loc.item + offset
            if block.items.indices.contains(target) {
                blocks[loc.block].items.swapAt(loc.item, target)
                return
            }
            // Leave the group.
            let item = blocks[loc.block].items.remove(at: loc.item)
            let single = block.splitOff([item])
            blocks.insert(single, at: offset < 0 ? loc.block : loc.block + 1)
            normalizeBlocks()
            return
        }
        let target = loc.block + offset
        guard blocks.indices.contains(target) else { return }
        blocks.swapAt(loc.block, target)
    }

    /// Link the block containing `itemID` with the next block into a superset/circuit.
    public mutating func groupWithNext(itemID: UUID) {
        guard let loc = locate(itemID: itemID), blocks.indices.contains(loc.block + 1) else { return }
        let next = blocks.remove(at: loc.block + 1)
        blocks[loc.block].items.append(contentsOf: next.items)
        let count = blocks[loc.block].items.count
        if !blocks[loc.block].style.isGrouped || blocks[loc.block].style == .superset {
            blocks[loc.block].style = count == 2 ? .superset : .circuit
        }
    }

    /// Group a set of blocks (by id, in current order) into a single grouped block.
    public mutating func group(blockIDs: [UUID], style: BlockStyle? = nil) {
        let indices = blocks.indices.filter { blockIDs.contains(blocks[$0].id) }
        guard let first = indices.first, indices.count > 1 else { return }
        var merged = blocks[first]
        for index in indices.dropFirst() { merged.items.append(contentsOf: blocks[index].items) }
        merged.style = style ?? (merged.items.count == 2 ? .superset : .circuit)
        for index in indices.reversed() { blocks.remove(at: index) }
        blocks.insert(merged, at: first)
    }

    /// Split a grouped block back into straight-set blocks.
    public mutating func ungroup(blockID: UUID) {
        guard let b = blocks.firstIndex(where: { $0.id == blockID }) else { return }
        let block = blocks[b]
        guard block.items.count > 1 || block.style.isGrouped else { return }
        let singles = block.items.map { block.splitOff([$0]) }
        blocks.replaceSubrange(b...b, with: singles)
    }

    /// Take an exercise out of its group into its own block right after the group.
    public mutating func detach(itemID: UUID) {
        guard let loc = locate(itemID: itemID), blocks[loc.block].items.count > 1 else { return }
        let item = blocks[loc.block].items.remove(at: loc.item)
        blocks.insert(blocks[loc.block].splitOff([item]), at: loc.block + 1)
        normalizeBlocks()
    }

    public mutating func renameSection(from old: String?, to new: String?) {
        let cleaned = new?.trimmingCharacters(in: .whitespacesAndNewlines)
        for i in blocks.indices where blocks[i].section == old {
            blocks[i].section = (cleaned?.isEmpty ?? true) ? nil : cleaned
        }
    }

    /// Replace an exercise but keep the set structure.
    public mutating func replaceExercise(itemID: UUID, exerciseID: String?, name: String, kind: WorkoutKind?, mode: ExerciseMode?, muscles: [String], equipment: String?, imageURL: String?) {
        updateItem(id: itemID) { item in
            item.exerciseID = exerciseID
            item.name = name
            item.kind = kind
            item.muscles = muscles
            item.equipment = equipment
            item.imageURL = imageURL
            if let mode, mode != item.mode {
                item.mode = mode
                item.sets = item.sets.map { set in
                    var s = set.clearedCopy(newID: false)
                    switch mode {
                    case .reps: if s.targetReps == nil { s.targetReps = "10" }
                    case .time: if s.targetSeconds == nil { s.targetSeconds = 30 }
                    case .distance: if s.targetMeters == nil { s.targetMeters = 400 }
                    }
                    return s
                }
            }
        }
    }

    /// Drop empty blocks and collapse one-item groups to straight sets.
    public mutating func normalizeBlocks() {
        blocks.removeAll { $0.items.isEmpty }
        for i in blocks.indices where blocks[i].items.count == 1 && blocks[i].style == .superset {
            blocks[i].style = .single
        }
    }

    // MARK: Derivations

    /// A copy for a duplicated template (or a program's templates): new ids for the blocks, items and
    /// sets – those of every plan variant too – actuals cleared, targets kept. Answers that belong to
    /// one workout (the fatigue question) and the "added during the workout" tag don't carry over.
    /// A swapped exercise's `roundOffset` stays: its sets still continue the round of the one before.
    /// The `plan` stays; `origin` (a session's) goes.
    public func freshCopy() -> WorkoutContent {
        var copy = self
        // A new record holds only what this build knows (fields of a newer George aren't in it).
        copy.version = WorkoutContent.currentVersion
        copy.blocks = WorkoutContent.freshBlocks(blocks)
        if var plan = copy.plan {
            for v in plan.variants.indices { plan.variants[v].blocks = WorkoutContent.freshBlocks(plan.variants[v].blocks) }
            copy.plan = plan
        }
        copy.origin = nil
        return copy
    }

    /// A new session's content: `freshCopy()` without the plan (a session never carries one) and
    /// without an origin. Every session's content is built this way.
    public func sessionCopy() -> WorkoutContent {
        var copy = self
        copy.plan = nil
        return copy.freshCopy()
    }

    /// Blocks with new ids everywhere and the performed values cleared.
    private static func freshBlocks(_ blocks: [WorkoutBlock]) -> [WorkoutBlock] {
        var result = blocks
        for b in result.indices {
            result[b].id = UUID()
            for i in result[b].items.indices {
                result[b].items[i].id = UUID()
                result[b].items[i].fatigue = nil
                result[b].items[i].sets = result[b].items[i].sets.map {
                    var set = $0.clearedCopy()
                    set.addedLive = nil
                    return set
                }
            }
        }
        return result
    }

    /// Turn a performed session into a template: performed values become the new targets (a rep range
    /// and a target that was missed stay), sets added during the workout are left out, a swapped
    /// exercise in a superset is saved as its replacement, and fatigue answers are cleared.
    /// Sets that were never done keep their original targets. See `asTemplate(mode:base:)`.
    public func asTemplate(promoteActuals: Bool = true) -> WorkoutContent {
        templateCopy(promoteActuals: promoteActuals)
    }

    /// Clears all progress (ticks, numbers, fatigue answers) but keeps ids and the structure.
    public mutating func resetProgress() {
        for b in blocks.indices {
            for i in blocks[b].items.indices {
                blocks[b].items[i].fatigue = nil
                blocks[b].items[i].sets = blocks[b].items[i].sets.map { $0.clearedCopy(newID: false) }
            }
        }
    }

    /// Structural signature (exercises + set counts) used to detect edits made during a session.
    public var structureSignature: [String] {
        blocks.map { block in
            block.style.rawValue + ":" + block.items.map { "\($0.exerciseKey)x\($0.sets.count)" }.joined(separator: ",")
        }
    }

    /// Whether the structure differs from another content (added/removed/reordered exercises or set counts).
    public func structureDiffers(from other: WorkoutContent) -> Bool {
        structureSignature != other.structureSignature
    }

    /// Prefill targets from the last time each exercise was performed (progressive overload helper):
    /// each set starts at the weight lifted in the same set last time. In a normal week (and in a
    /// workout without a plan) that replaces the planned weight – you go on from what you really
    /// lifted; a deload or test week keeps its own planned weights and only fills sets without one.
    /// Reps stay as planned. Sets are paired by role (`WorkoutSet.matchingPrevious`): warm-ups with
    /// warm-ups, working sets with last time's working sets, drop sets with drop sets.
    public mutating func applyPrevious(_ lookup: (WorkoutItem) -> [WorkoutSet]?) {
        let keepsPlannedWeights = origin?.weekKind.map { $0 != .normal } ?? false
        for b in blocks.indices {
            for i in blocks[b].items.indices {
                let item = blocks[b].items[i]
                guard let previous = lookup(item), !previous.isEmpty else { continue }
                for s in item.sets.indices where !keepsPlannedWeights || item.sets[s].targetWeight == nil {
                    guard let prev = WorkoutSet.matchingPrevious(item.sets[s], in: item, previous: previous),
                          let w = prev.effectiveWeight, w > 0 else { continue }
                    blocks[b].items[i].sets[s].targetWeight = w
                }
            }
        }
    }
}
