import Foundation

/// The watch's heart rate as the iPhone shows it in live mode: the latest reading the watch sent
/// (every 5 seconds while it records the workout) and when it came. A reading that stopped coming –
/// the watch off the wrist, out of range, its recording ended – is not shown as if it were now.
public struct LiveHeartRate: Equatable, Sendable {
    /// Beats per minute.
    public var bpm: Double
    public var receivedAt: Date

    /// Four messages missed in a row: the number is gone rather than stuck.
    public static let freshFor: TimeInterval = 20

    /// Nil without a usable reading (none, zero, not a number).
    public init?(bpm: Double?, receivedAt: Date) {
        guard let bpm, bpm.isFinite, bpm > 0 else { return nil }
        self.bpm = bpm
        self.receivedAt = receivedAt
    }

    /// Whole beats ("148").
    public var whole: Int { Int(bpm.rounded()) }

    /// Still current at `date`. A reading stamped a little ahead (the two clocks) counts as current.
    public func isFresh(at date: Date) -> Bool {
        date.timeIntervalSince(receivedAt) <= Self.freshFor
    }

    /// The reading against a phase's heart-rate guide; nil without a guide.
    public func position(in guide: IntensityRange?) -> RangePosition? {
        guide?.position(of: bpm)
    }

    /// Under the number: "In zone 140–155", "Below 140–155", "Above 140–155" – or "Guide 140–155"
    /// while there's no reading to compare.
    public static func guideLine(_ guide: IntensityRange, position: RangePosition?) -> String {
        "\(position?.word ?? "Guide") \(guide.text)"
    }

    /// VoiceOver: "Heart rate 148, inside the guide 140–155".
    public static func spoken(bpm: Int?, guide: IntensityRange?, position: RangePosition?) -> String {
        var text = "Heart rate \(bpm.map(String.init) ?? "not available")"
        if let guide {
            text += ", " + (position.map { "\($0.spoken) \(guide.text)" } ?? "guide \(guide.text)")
        }
        return text
    }
}

public extension RangePosition {
    /// "Below", "In zone", "Above" – before the guide's range.
    var word: String {
        switch self {
        case .below: "Below"
        case .within: "In zone"
        case .above: "Above"
        }
    }

    /// For VoiceOver, before the guide's range.
    var spoken: String {
        switch self {
        case .below: "below the guide"
        case .within: "inside the guide"
        case .above: "above the guide"
        }
    }
}

/// The iPhone's demo interval workout (`-DemoScreen live-cardio`): a neutral example, never anyone's
/// data – bike warm-up, 4 rounds of 4 minutes hard with 3 minutes active recovery between, cool-down,
/// each phase with its intensity and heart-rate guide. The heart rate the demo shows sits inside the
/// hard phase's guide.
public enum LiveCardioDemo {
    public static let title = "Intervals"
    /// Beats per minute, inside `hardGuide`.
    public static let heartRate: Double = 148
    public static let hardGuide = IntensityRange(low: 140, high: 155)
    public static let easyGuide = IntensityRange(low: 110, high: 125)

    public static func blocks() -> [WorkoutBlock] {
        [
            WorkoutBlock(section: "CARDIO", items: [bike(.warmUp, minutes: 5, rounds: 1, level: 3, zone: "Z1", rpe: (2, 3),
                                                         guide: IntensityRange(low: 95, high: 110))],
                         part: .cardio),
            WorkoutBlock(section: "CARDIO", style: .interval, rounds: 4, restAfterRoundSeconds: 0,
                         items: [bike(.hard, minutes: 4, rounds: 4, level: 8, zone: "Z4", rpe: (7, 8), guide: hardGuide),
                                 bike(.activeRecovery, minutes: 3, rounds: 3, level: 4, zone: "Z2", rpe: (3, 4), guide: easyGuide)],
                         part: .cardio, roundRest: .betweenRounds),
            WorkoutBlock(section: "CARDIO", items: [bike(.coolDown, minutes: 5, rounds: 1, level: 2, zone: "Z1", rpe: (2, 3), guide: nil)],
                         part: .cardio),
        ]
    }

    private static func bike(_ kind: PhaseKind, minutes: Int, rounds: Int, level: Int, zone: String, rpe: (Double, Double),
                             guide: IntensityRange?) -> WorkoutItem {
        WorkoutItem(name: "Bike", kind: .cardio, mode: .time,
                    sets: (0..<rounds).map { _ in WorkoutSet(targetLoad: "Level \(level)", targetSeconds: minutes * 60) },
                    restSeconds: 0,
                    phase: CardioPhase(kind: kind, zone: zone, rpe: IntensityRange(low: rpe.0, high: rpe.1), heartRate: guide))
    }
}
