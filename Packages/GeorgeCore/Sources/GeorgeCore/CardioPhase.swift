import Foundation

// Cardio as timed phases: a phase item is a time item with `item.phase` set – one set per occurrence,
// `targetSeconds` its duration, the cue in `item.notes`, rest 0 (phases chain, they never rest). An
// interval is a grouped block [hard, active recovery] that rests only between rounds, so the recovery
// item has one set fewer than the hard one: H R H R H R H. The intensity guide (zone label, RPE, an
// optional heart-rate guide) comes from the program's zone table; items may override it.

/// What a cardio phase is for.
public enum PhaseKind: String, Codable, CaseIterable, Sendable {
    case warmUp, easy, zone2, tempo, hard, activeRecovery, coolDown

    /// An unknown value (a newer George) reads as `.easy`.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = PhaseKind(rawValue: raw) ?? .easy
    }

    /// Reads a CSV cell: case-insensitive, "-" and spaces as "_" ("warm-up", "Zone 2", "z2").
    public init?(csv: String) {
        let key = csv.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: " ", with: "_")
        switch key {
        case "warm_up", "warmup": self = .warmUp
        case "easy": self = .easy
        case "zone2", "zone_2", "z2": self = .zone2
        case "tempo": self = .tempo
        case "hard": self = .hard
        case "active_recovery", "recovery": self = .activeRecovery
        case "cool_down", "cooldown": self = .coolDown
        default: return nil
        }
    }

    /// The CSV spelling written by the export ("warm_up", "active_recovery").
    public var csvValue: String {
        switch self {
        case .warmUp: return "warm_up"
        case .easy: return "easy"
        case .zone2: return "zone2"
        case .tempo: return "tempo"
        case .hard: return "hard"
        case .activeRecovery: return "active_recovery"
        case .coolDown: return "cool_down"
        }
    }

    public var displayName: String {
        switch self {
        case .warmUp: return "Warm-up"
        case .easy: return "Easy"
        case .zone2: return "Zone 2"
        case .tempo: return "Tempo"
        case .hard: return "Hard"
        case .activeRecovery: return "Active recovery"
        case .coolDown: return "Cool-down"
        }
    }

    /// The short word in a cardio summary ("5 warm-up · 20 Z2 · 5 cool-down").
    public var summaryLabel: String {
        switch self {
        case .warmUp: return "warm-up"
        case .easy: return "easy"
        case .zone2: return "Z2"
        case .tempo: return "tempo"
        case .hard: return "hard"
        case .activeRecovery: return "recovery"
        case .coolDown: return "cool-down"
        }
    }

    /// Counts as the main work of the cardio part (everything but warm-up and cool-down).
    public var countsAsMain: Bool { self != .warmUp && self != .coolDown }

    public var isHard: Bool { self == .hard }
}

/// A target range such as RPE 7–8 or a heart-rate guide of 100–110 bpm. JSON {"low":7,"high":8}.
public struct IntensityRange: Codable, Hashable, Sendable {
    public var low: Double
    public var high: Double

    public init(low: Double, high: Double) {
        self.low = min(low, high)
        self.high = max(low, high)
    }

    /// Reads "7", "7-8", "7–8", "7 to 8" (decimal comma or dot; low ≤ high). Nil for anything else.
    public init?(parsing text: String) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: " to ", with: "-")
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ",", with: ".")
        let parts = cleaned.split(separator: "-", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count),
              let low = Double(String(parts[0])), let high = parts.count == 2 ? Double(String(parts[1])) : low,
              low.isFinite, high.isFinite, low >= 0, low <= high, high < 1000 else { return nil }
        self.low = low
        self.high = high
    }

    enum CodingKeys: String, CodingKey { case low, high }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let low = try? c.decodeIfPresent(Double.self, forKey: .low)
        let high = try? c.decodeIfPresent(Double.self, forKey: .high)
        guard let first = low ?? high else {
            throw DecodingError.dataCorruptedError(forKey: .low, in: c, debugDescription: "A range needs a value")
        }
        self.init(low: first, high: high ?? first)
    }

    /// A number JSON can't carry (NaN, infinity) is left out, so it never stops a workout from being
    /// saved; the phase then reads without that range.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if low.isFinite { try c.encode(low, forKey: .low) }
        if high.isFinite { try c.encode(high, forKey: .high) }
    }

    /// "7–8" or "7".
    public var text: String {
        low == high ? Format.number(low) : "\(Format.number(low))–\(Format.number(high))"
    }

    /// Where a reading sits against the range, rounded to whole units first (a heart rate of 139.6
    /// is inside 140–150). Bounds count as inside.
    public func position(of value: Double) -> RangePosition {
        let whole = value.rounded()
        if whole < low.rounded() { return .below }
        if whole > high.rounded() { return .above }
        return .within
    }
}

/// A reading below, inside or above an intensity range.
public enum RangePosition: String, Sendable {
    case below, within, above
}

/// One row of the program's zone table (`ProgramPlan.zones`): the guide for a phase kind.
public struct ZoneGuide: Codable, Hashable, Sendable {
    public var kind: PhaseKind
    /// Display label ("Z2").
    public var zone: String?
    /// Target RPE, for orientation.
    public var rpe: IntensityRange?
    /// Heart-rate guide in bpm – orientation only, never a success criterion.
    public var heartRate: IntensityRange?

    public init(kind: PhaseKind, zone: String? = nil, rpe: IntensityRange? = nil, heartRate: IntensityRange? = nil) {
        self.kind = kind
        self.zone = zone
        self.rpe = rpe
        self.heartRate = heartRate
    }

    enum CodingKeys: String, CodingKey { case kind, zone, rpe, heartRate }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? c.decodeIfPresent(PhaseKind.self, forKey: .kind)) ?? .easy
        zone = try? c.decodeIfPresent(String.self, forKey: .zone)
        rpe = try? c.decodeIfPresent(IntensityRange.self, forKey: .rpe)
        heartRate = try? c.decodeIfPresent(IntensityRange.self, forKey: .heartRate)
    }
}

/// The phase of a cardio item (JSON "phase"). Zone, RPE and heart-rate guide here override the zone
/// table; nil uses it. A session's phases carry the resolved guide, so later table edits never
/// change history.
public struct CardioPhase: Codable, Hashable, Sendable {
    public var kind: PhaseKind
    public var zone: String?
    public var rpe: IntensityRange?
    public var heartRate: IntensityRange?

    public init(kind: PhaseKind, zone: String? = nil, rpe: IntensityRange? = nil, heartRate: IntensityRange? = nil) {
        self.kind = kind
        self.zone = zone
        self.rpe = rpe
        self.heartRate = heartRate
    }

    enum CodingKeys: String, CodingKey { case kind, zone, rpe, heartRate }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? c.decodeIfPresent(PhaseKind.self, forKey: .kind)) ?? .easy
        zone = try? c.decodeIfPresent(String.self, forKey: .zone)
        rpe = try? c.decodeIfPresent(IntensityRange.self, forKey: .rpe)
        heartRate = try? c.decodeIfPresent(IntensityRange.self, forKey: .heartRate)
    }

    /// The phase with every field it leaves open taken from the guide of its kind. A guide for
    /// another kind changes nothing.
    public func resolved(with guide: ZoneGuide?) -> CardioPhase {
        guard let guide, guide.kind == kind else { return self }
        var copy = self
        if copy.zone?.isEmpty ?? true { copy.zone = guide.zone }
        if copy.rpe == nil { copy.rpe = guide.rpe }
        if copy.heartRate == nil { copy.heartRate = guide.heartRate }
        return copy
    }

    /// "Z2 · RPE 3–4 · HR guide 100–110" – only what is set; empty when nothing is.
    public func intensityText(showHeartRate: Bool) -> String {
        var parts: [String] = []
        if let zone = zone?.trimmingCharacters(in: .whitespaces), !zone.isEmpty { parts.append(zone) }
        if let rpe { parts.append("RPE \(rpe.text)") }
        if showHeartRate, let heartRate { parts.append("HR guide \(heartRate.text)") }
        return parts.joined(separator: " · ")
    }
}

/// One phase of a workout in the order it runs.
public struct PhaseStep: Hashable, Sendable {
    public var ref: WorkoutContent.SetRef
    public var setID: UUID
    public var blockID: UUID
    public var kind: PhaseKind
    /// The phase title ("Hard").
    public var title: String
    /// Planned seconds.
    public var seconds: Int
    /// Seconds from the start of the first step.
    public var offset: Int
    /// 1-based round and the round count, for phases in a grouped block.
    public var round: Int?
    public var roundCount: Int?

    public init(ref: WorkoutContent.SetRef, setID: UUID, blockID: UUID, kind: PhaseKind, title: String, seconds: Int,
                offset: Int, round: Int? = nil, roundCount: Int? = nil) {
        self.ref = ref
        self.setID = setID
        self.blockID = blockID
        self.kind = kind
        self.title = title
        self.seconds = seconds
        self.offset = offset
        self.round = round
        self.roundCount = roundCount
    }
}

extension WorkoutContent {
    /// The phase sets in execution order (phase items only), with their clock offsets. `part` limits
    /// it to one part's blocks (see `part(ofBlock:)`); nil takes every block.
    public func phaseSteps(in part: WorkoutPart? = nil) -> [PhaseStep] {
        var steps: [PhaseStep] = []
        var offset = 0
        for ref in executionOrder() {
            if let part, self.part(ofBlock: ref.blockIndex) != part { continue }
            guard let item = item(at: ref), let phase = item.phase, let set = set(at: ref) else { continue }
            let block = blocks[ref.blockIndex]
            var round: Int?
            var roundCount: Int?
            if block.style.isGrouped {
                let index = roundIndex(of: ref) ?? ref.setIndex
                if index >= 0 {
                    round = index + 1
                    roundCount = block.roundCount
                }
            }
            let seconds = max(0, set.targetSeconds ?? 0)
            steps.append(PhaseStep(ref: ref, setID: set.id, blockID: block.id, kind: phase.kind, title: item.displayName,
                                   seconds: seconds, offset: offset, round: round, roundCount: roundCount))
            offset += seconds
        }
        return steps
    }

    /// The phases of a part in one line: "5 warm-up · 20 Z2 · 10 tempo · 5 cool-down · 40 min",
    /// "8 warm-up · 4 × 4 hard, 3 recovery between · 5 cool-down · 38 min" (minutes). A workout
    /// without parts sums up all of its phases. Nil when there are none.
    public func cardioSummary(part: WorkoutPart = .cardio) -> String? {
        let steps = phaseSteps(in: hasParts ? part : nil)
        guard !steps.isEmpty else { return nil }
        var segments: [String] = []
        var start = 0
        while start < steps.count {
            var end = start
            while end < steps.count && steps[end].blockID == steps[start].blockID { end += 1 }
            if let block = blocks.first(where: { $0.id == steps[start].blockID }) {
                segments.append(Self.summary(of: Array(steps[start..<end]), in: block))
            }
            start = end
        }
        let total = steps.reduce(0) { $0 + $1.seconds }
        segments.append(Format.minutes(Double(total)))
        return segments.joined(separator: " · ")
    }

    /// One block of phases: "8 warm-up", "4 × 4 hard, 3 recovery between".
    private static func summary(of steps: [PhaseStep], in block: WorkoutBlock) -> String {
        var byItem: [Int: [PhaseStep]] = [:]
        for step in steps { byItem[step.ref.itemIndex, default: []].append(step) }
        let grouped = block.style.isGrouped && byItem.count > 1
        return byItem.keys.sorted().compactMap { index -> String? in
            guard let itemSteps = byItem[index], let first = itemSteps.first else { return nil }
            let durations = itemSteps.map(\.seconds)
            if grouped && first.kind == .activeRecovery {
                let placement = block.roundRest == .betweenRounds ? "between" : "after each"
                let time = Set(durations).count == 1 ? summaryMinutes(first.seconds) : durations.map(summaryMinutes).joined(separator: "+")
                return "\(time) \(first.kind.summaryLabel) \(placement)"
            }
            let time: String
            if durations.count == 1 {
                time = summaryMinutes(first.seconds)
            } else if Set(durations).count == 1 {
                time = "\(durations.count) × \(summaryMinutes(first.seconds))"
            } else {
                time = durations.map(summaryMinutes).joined(separator: "+")
            }
            return "\(time) \(first.kind.summaryLabel)"
        }.joined(separator: ", ")
    }

    /// Whole minutes as a number ("4"), anything else as a clock ("0:30", "2:30").
    private static func summaryMinutes(_ seconds: Int) -> String {
        seconds % 60 == 0 ? String(seconds / 60) : Format.clock(seconds)
    }

    /// Every phase resolved against the zone table (`CardioPhase.resolved(with:)`), in the blocks and
    /// in every plan variant. Sessions store the result, so they stay as planned when the table changes.
    public func applyingZoneGuides(_ zones: [ZoneGuide]) -> WorkoutContent {
        guard !zones.isEmpty else { return self }
        func apply(_ blocks: inout [WorkoutBlock]) {
            for b in blocks.indices {
                for i in blocks[b].items.indices {
                    guard let phase = blocks[b].items[i].phase else { continue }
                    blocks[b].items[i].phase = phase.resolved(with: zones.first { $0.kind == phase.kind })
                }
            }
        }
        var copy = self
        apply(&copy.blocks)
        if var plan = copy.plan {
            for v in plan.variants.indices { apply(&plan.variants[v].blocks) }
            copy.plan = plan
        }
        return copy
    }
}
