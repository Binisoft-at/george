import Foundation
import BinisoftKitCore

// Live coaching: one conversation per workout (route `.live`). Every later message is one line of
// state for the set just done – "Bench Press set 3/4: 80 kg × 7 (plan 8–10, RIR 1–3), felt hard,
// HR 148→112 in 60 s, rest 120 s." – and the answer is one line of at most 140 characters, shown on
// the phone's live screen and spoken by the voice coach when it is on. George asks only when the
// person taps "Ask George" or for the automatic cues they turned on (at most 6 a workout); a late or
// missing answer shows nothing, and George's own scripted cues stay the floor. Heart rate is an
// Apple Health value: it is in the line only with Health sharing on.

extension GeorgeAI {
    /// The longest live answer (characters).
    public static let liveReplyLimit = 140
    /// Automatic cues per workout.
    public static let maxAutomaticCues = 6
    /// A heart rate that falls less than this in the first minute of rest counts as slow recovery.
    public static let slowRecoveryDrop = 12

    /// Heart rate at the end of the set and after `seconds` of rest (from the watch – Apple Health).
    public struct HeartRateRecovery: Equatable, Sendable {
        public var atSetEnd: Int
        public var afterRest: Int
        public var seconds: Int

        public init(atSetEnd: Int, afterRest: Int, seconds: Int) {
            self.atSetEnd = atSetEnd
            self.afterRest = afterRest
            self.seconds = seconds
        }

        /// The fall per minute of rest.
        public var dropPerMinute: Double {
            seconds > 0 ? Double(atSetEnd - afterRest) * 60 / Double(seconds) : 0
        }
    }

    /// The set just done, as the live line tells it.
    public struct LiveSetState: Equatable, Sendable {
        public var exercise: String
        public var setNumber: Int
        public var setCount: Int
        public var weightKg: Double?
        public var reps: Int?
        public var seconds: Int?
        public var meters: Double?
        /// A band set's band ("red band").
        public var band: String?
        /// The plan: "8-10" (or a per-set list "12/10/8") and "1-3".
        public var plannedReps: String?
        public var plannedRIR: String?
        public var loggedRIR: Int?
        /// How it felt, in the person's word ("hard", "easy").
        public var felt: String?
        public var heartRate: HealthDerived<HeartRateRecovery>?
        /// The rest George set before the next set.
        public var restSeconds: Int?
        public var isLastSetOfExercise: Bool
        public var skipped: Bool

        public init(exercise: String, setNumber: Int, setCount: Int, weightKg: Double? = nil, reps: Int? = nil, seconds: Int? = nil,
                    meters: Double? = nil, band: String? = nil, plannedReps: String? = nil, plannedRIR: String? = nil,
                    loggedRIR: Int? = nil, felt: String? = nil, heartRate: HealthDerived<HeartRateRecovery>? = nil,
                    restSeconds: Int? = nil, isLastSetOfExercise: Bool = false, skipped: Bool = false) {
            self.exercise = exercise
            self.setNumber = setNumber
            self.setCount = setCount
            self.weightKg = weightKg
            self.reps = reps
            self.seconds = seconds
            self.meters = meters
            self.band = band
            self.plannedReps = plannedReps
            self.plannedRIR = plannedRIR
            self.loggedRIR = loggedRIR
            self.felt = felt
            self.heartRate = heartRate
            self.restSeconds = restSeconds
            self.isLastSetOfExercise = isLastSetOfExercise
            self.skipped = skipped
        }

        /// The planned reps of this set: "8-10" → 8...10, "12/10/8" → this set's number.
        public var plannedRange: ClosedRange<Int>? {
            guard let plannedReps else { return nil }
            let list = plannedReps.split(whereSeparator: { $0 == "/" || $0 == "," }).map(String.init)
            let part = list.count > 1 ? list[min(max(setNumber - 1, 0), list.count - 1)] : plannedReps
            let bounds = part.replacingOccurrences(of: "–", with: "-").split(separator: "-")
                .map { Int($0.trimmingCharacters(in: .whitespaces)) }
            guard (1...2).contains(bounds.count), let low = bounds[0], let high = bounds[bounds.count - 1], low <= high else { return nil }
            return low...high
        }
    }

    /// The state line for a live message.
    public static func liveLine(_ state: LiveSetState, sharing: Sharing) -> String {
        var text = "\(cell(state.exercise)) set \(state.setNumber)/\(max(state.setCount, state.setNumber)): "
        if state.skipped {
            text += "skipped"
        } else {
            var done: [String] = []
            if let band = state.band { done.append(band) } else if let weight = state.weightKg, weight > 0 { done.append("\(kg(weight)) kg") }
            if let reps = state.reps { done.append(done.isEmpty ? "\(reps) \(reps == 1 ? "rep" : "reps")" : "\(reps)") }
            if let seconds = state.seconds { done.append("\(seconds) s") }
            if let meters = state.meters { done.append(Format.distance(meters)) }
            text += done.isEmpty ? "done" : done.joined(separator: " × ")
        }
        var plan: [String] = []
        if let reps = state.plannedReps { plan.append("plan " + reps.replacingOccurrences(of: "-", with: "–")) }
        if let rir = state.plannedRIR.flatMap(RIRRange.init) { plan.append(rir.text) }
        if !plan.isEmpty { text += " (\(plan.joined(separator: ", ")))" }
        if let logged = state.loggedRIR { text += ", RIR \(logged) logged" }
        if let felt = state.felt.map(cell), !felt.isEmpty { text += ", felt \(felt)" }
        if let heart = state.heartRate?.value(sharing) {
            text += ", HR \(heart.atSetEnd)→\(heart.afterRest) in \(heart.seconds) s"
        }
        if let rest = state.restSeconds { text += ", rest \(rest) s" }
        if state.isLastSetOfExercise { text += ", last set" }
        return text + "."
    }

    /// A live answer fitted to one line: no Markdown or line breaks, at most `limit` characters
    /// (cut at a word, with "…").
    public static func clampLiveReply(_ reply: String, limit: Int = liveReplyLimit) -> String {
        var text = reply
        let lines = text.components(separatedBy: .newlines).map { line -> String in
            var line = line.trimmingCharacters(in: .whitespaces)
            for bullet in ["- ", "• ", "* "] where line.hasPrefix(bullet) { line.removeFirst(bullet.count) }
            // "1. " or "2) " starting a line of a list.
            let digits = line.prefix { $0.isNumber }
            if !digits.isEmpty, digits.count <= 2, line.dropFirst(digits.count).hasPrefix(". ") || line.dropFirst(digits.count).hasPrefix(") ") {
                line.removeFirst(digits.count + 2)
            }
            // Markdown emphasis and headings, spoken aloud by the voice coach otherwise.
            for mark in ["**", "__", "*", "`", "#"] { line = line.replacingOccurrences(of: mark, with: "") }
            return line.trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
        text = lines.joined(separator: " ").split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        guard text.count > limit, limit > 1 else { return text }
        var cut = String(text.prefix(limit - 1))
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) > limit / 2 {
            cut = String(cut[..<space])
        }
        while let last = cut.last, ",;:–- ".contains(last) { cut.removeLast() }
        return cut + "…"
    }

    // MARK: Automatic cues

    /// What may make George ask for a cue on his own (Settings → George AI → Live; all off by default).
    public enum CueTrigger: String, CaseIterable, Codable, Sendable, Identifiable {
        /// An exercise's last set is done.
        case lastSet = "last_set"
        /// A set clearly off the plan (reps or effort), or skipped.
        case offPlan = "off_plan"
        /// Heart rate falls slowly in the first minute of rest (needs shared Apple Health values).
        case slowHeartRateRecovery = "slow_hr_recovery"

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .lastSet: return "After an exercise's last set"
            case .offPlan: return "When a set is off the plan"
            case .slowHeartRateRecovery: return "When heart rate recovers slowly"
            }
        }
    }

    /// A set clearly off its plan: two or more reps under the range or three over, effort two or
    /// more reps of reserve away from the planned RIR, or skipped.
    public static func isOffPlan(_ state: LiveSetState) -> Bool {
        if state.skipped { return true }
        if let range = state.plannedRange, let reps = state.reps,
           reps <= range.lowerBound - 2 || reps >= range.upperBound + 3 { return true }
        if let rir = state.plannedRIR.flatMap(RIRRange.init), let logged = state.loggedRIR,
           logged <= rir.low - 2 || logged >= rir.high + 2 { return true }
        return false
    }

    /// Whether heart rate fell slowly after the set (at least 30 s of rest measured).
    public static func isSlowRecovery(_ heart: HeartRateRecovery) -> Bool {
        heart.seconds >= 30 && heart.dropPerMinute < Double(slowRecoveryDrop)
    }

    /// The automatic cue this set calls for, if any: off the plan first, then slow recovery, then
    /// the last set – only triggers the person turned on, and none after `maxAutomaticCues`.
    public static func automaticCue(for state: LiveSetState, enabled: Set<CueTrigger>, cuesSoFar: Int,
                                    sharing: Sharing) -> CueTrigger? {
        guard cuesSoFar < maxAutomaticCues, !enabled.isEmpty else { return nil }
        if enabled.contains(.offPlan), isOffPlan(state) { return .offPlan }
        if enabled.contains(.slowHeartRateRecovery), let heart = state.heartRate?.value(sharing), isSlowRecovery(heart) {
            return .slowHeartRateRecovery
        }
        if enabled.contains(.lastSet), state.isLastSetOfExercise, !state.skipped { return .lastSet }
        return nil
    }
}
