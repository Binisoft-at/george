import Foundation

// Parts of a workout (strength, then cardio), block roles, how a round's rest is placed, and what
// happened to a set that was closed without being done. All of it is explicit data (written by the
// v2 import and the editor), never guessed from names, sections or notes. Content that has none of
// these fields behaves exactly as before.

/// The part of a workout a block belongs to. A workout uses parts when any block has one
/// (`WorkoutContent.hasParts`).
public enum WorkoutPart: String, Codable, CaseIterable, Sendable {
    case strength, cardio

    public var displayName: String {
        switch self {
        case .strength: return "Strength"
        case .cardio: return "Cardio"
        }
    }
}

/// What a block does inside its part. The pre-strength warm-up is `warmUp` in the strength part;
/// cardio warm-ups and cool-downs are phases (`CardioPhase`) in main blocks.
public enum BlockRole: String, Codable, CaseIterable, Sendable {
    case warmUp, main, coolDown

    /// An unknown value (a newer George) reads as `.main`.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = BlockRole(rawValue: raw) ?? .main
    }

    public var displayName: String {
        switch self {
        case .warmUp: return "Warm-up"
        case .main: return "Main"
        case .coolDown: return "Cool-down"
        }
    }
}

/// Where a superset/circuit/interval group rests: after every round (the v1 rule, also after the
/// last round) or only between rounds (nothing after the last one). Nil means after each round.
public enum RoundRestPlacement: String, Codable, Sendable {
    case afterEachRound, betweenRounds
}

/// A set that was closed without being done: skipped, or stopped while it ran (its elapsed seconds
/// are kept). Never set on a done set.
public enum SetOutcome: String, Codable, Sendable {
    case skipped, stopped
}

/// The (part, role) group of blocks a plan variant replaces.
public struct BlockSlot: Codable, Hashable, Sendable {
    public var part: WorkoutPart?
    public var role: BlockRole

    public init(part: WorkoutPart?, role: BlockRole = .main) {
        self.part = part
        self.role = role
    }

    enum CodingKeys: String, CodingKey { case part, role }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        part = try? c.decodeIfPresent(WorkoutPart.self, forKey: .part)
        role = (try? c.decodeIfPresent(BlockRole.self, forKey: .role)) ?? .main
    }
}

/// Optional extras logged for a cardio phase. Nothing here is ever required.
public struct CardioActuals: Codable, Hashable, Sendable {
    public var watts: Double?
    public var resistance: String?
    public var cadence: Int?
    public var heartRate: Int?

    public init(watts: Double? = nil, resistance: String? = nil, cadence: Int? = nil, heartRate: Int? = nil) {
        self.watts = watts
        self.resistance = resistance
        self.cadence = cadence
        self.heartRate = heartRate
    }

    public var isEmpty: Bool {
        watts == nil && (resistance?.isEmpty ?? true) && cadence == nil && heartRate == nil
    }

    enum CodingKeys: String, CodingKey { case watts, resistance, cadence, heartRate }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        watts = try? c.decodeIfPresent(Double.self, forKey: .watts)
        resistance = try? c.decodeIfPresent(String.self, forKey: .resistance)
        cadence = try? c.decodeIfPresent(Int.self, forKey: .cadence)
        heartRate = try? c.decodeIfPresent(Int.self, forKey: .heartRate)
    }

    /// Watts JSON can't carry (NaN, infinity) are left out, so one bad number never stops a workout
    /// from being saved.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if let watts, watts.isFinite { try c.encode(watts, forKey: .watts) }
        try c.encodeIfPresent(resistance, forKey: .resistance)
        try c.encodeIfPresent(cadence, forKey: .cadence)
        try c.encodeIfPresent(heartRate, forKey: .heartRate)
    }
}

/// A reps-in-reserve target: "3", "2-3". Shown as "RIR 2–3", never as RPE.
public struct RIRRange: Hashable, Sendable {
    public var low: Int
    public var high: Int

    public init(low: Int, high: Int) {
        self.low = min(low, high)
        self.high = max(low, high)
    }

    /// Reads "3", "2-3", "2–3", "2 to 3" (whole numbers 0…10, low ≤ high). Nil for anything else.
    public init?(_ text: String) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: " to ", with: "-")
            .replacingOccurrences(of: " ", with: "")
        let parts = cleaned.split(separator: "-", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count),
              let low = Int(parts[0]), let high = parts.count == 2 ? Int(parts[1]) : low,
              (0...10).contains(low), (0...10).contains(high), low <= high else { return nil }
        self.low = low
        self.high = high
    }

    /// The stored form of `WorkoutSet.targetRIR`: "3" or "2-3".
    public var normalized: String { low == high ? String(low) : "\(low)-\(high)" }

    /// "RIR 2–3", "RIR 3".
    public var text: String { low == high ? "RIR \(low)" : "RIR \(low)–\(high)" }
}
