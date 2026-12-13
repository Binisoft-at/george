import Foundation

// The Smart Trainer: per exercise, today's best way to train for muscle growth – from the coach's
// rule (`CoachRule`, written by the AI that wrote the program), the exercise's history, the day's
// energy and the muscular load. It recommends; the person applies it with one tap.
//
// The principles it follows (docs/SMART_TRAINER.md): most sets close to failure but not past the
// rule's reps in reserve; load goes up in small steps once the reps are there (double progression by
// default); volume grows a set at a time while you recover and progress; a stall gets the coach's
// answer (reset lighter, one more set, or a variation); a low-energy day or a high muscular load
// holds back as the coach says; intensifiers only on fresh days, never to failure on a main lift.

/// The day as the Smart Trainer sees it.
public struct TrainingDay: Hashable, Sendable {
    public var intensity: CoachIntensity
    /// The highest load status of the exercise's main muscles.
    public var loadStatus: LoadStatus?
    /// The plan week's kind: a deload or test week follows the plan, no recommendation.
    public var weekKind: WeekKind?

    public init(intensity: CoachIntensity = .normal, loadStatus: LoadStatus? = nil, weekKind: WeekKind? = nil) {
        self.intensity = intensity
        self.loadStatus = loadStatus
        self.weekKind = weekKind
    }

    /// Fresh enough for more volume and an intensifier.
    var isFresh: Bool {
        intensity != .calm && loadStatus != .fatigued && loadStatus != .overtraining
    }
}

/// What the Smart Trainer recommends for one exercise today.
public struct SmartRecommendation: Hashable, Sendable {
    public enum Verdict: String, Sendable {
        /// No history yet: find the weight for the rule's reps.
        case start
        /// The next load step.
        case progress
        /// Same load, one more rep.
        case addReps
        /// Same load.
        case hold
        /// A step lighter.
        case lighten
        /// Stalled: reset lighter and build back up.
        case deload
        /// Far too much load this week: lighter and fewer sets.
        case easeOff
    }

    public var verdict: Verdict
    /// Every working set's weight in kg; nil keeps the planned weight (bodyweight, bands).
    public var weightKg: Double?
    /// Every working set's reps ("8" or "8-12").
    public var reps: String?
    /// The effort to aim for.
    public var rir: RIRRange?
    /// Working sets in total (done ones included).
    public var workingSets: Int
    public var plannedWorkingSets: Int
    public var intensifier: Intensifier
    /// The drop set's or back-off set's weight.
    public var extraSetWeightKg: Double?
    /// The reps the drop set or back-off set aims for.
    public var extraSetReps: Int?
    /// Why, in plain words – the first is the main reason.
    public var reasons: [String]
    /// The coach's cue for the exercise.
    public var note: String?

    /// "Go up: 62.5 kg × 8–12 reps".
    public func headline(unit: WeightUnit) -> String {
        let lead: String
        switch verdict {
        case .start: lead = "Find your weight"
        case .progress: lead = "Go up"
        case .addReps: lead = "One more rep"
        case .hold: lead = "Hold"
        case .lighten: lead = "A step lighter"
        case .deload: lead = "Reset lighter"
        case .easeOff: lead = "Ease off"
        }
        var parts: [String] = []
        if let weightKg, weightKg > 0 { parts.append(Format.weight(weightKg, unit: unit)) }
        if let reps { parts.append(reps.replacingOccurrences(of: "-", with: "–") + (reps == "1" ? " rep" : " reps")) }
        return parts.isEmpty ? lead : "\(lead): " + parts.joined(separator: " × ")
    }

    /// What applying it changes besides the numbers: "4 sets instead of 3", "Then a drop set: 45 kg".
    public func changes(unit: WeightUnit) -> [String] {
        var lines: [String] = []
        if workingSets != plannedWorkingSets {
            lines.append("\(workingSets) \(workingSets == 1 ? "set" : "sets") instead of \(plannedWorkingSets)")
        }
        let extra = extraSetWeightKg.map { Format.weight($0, unit: unit) }
        let extraReps = extraSetReps.map { " × \($0)" } ?? ""
        switch intensifier {
        case .none: break
        case .dropSet: lines.append("Then a drop set" + (extra.map { ": \($0)\(extraReps)" } ?? ""))
        case .restPause: lines.append("Last set: rest-pause")
        case .myoReps: lines.append("Last set: myo-reps")
        case .backOff: lines.append("Then a back-off set" + (extra.map { ": \($0)\(extraReps)" } ?? ""))
        case .failure: lines.append("Last set to failure, clean form")
        }
        if let rir {
            lines.append(rir.low == rir.high ? "Leave \(rir.low) \(rir.low == 1 ? "rep" : "reps") in reserve"
                                             : "Leave \(rir.low)–\(rir.high) reps in reserve")
        }
        return lines
    }
}

public enum SmartTrainer {
    /// Marks the sets and notes a recommendation added, so applying again replaces them.
    public static let notePrefix = "Smart Trainer · "

    /// Today's recommendation for `item` (its open sets as planned). `history`: the exercise's done
    /// sets per performed session, newest first, normal weeks only (`PreviousPerformance.entries`).
    /// Nil in a deload or test week, for timed or distance work, cardio phases, and when every set is
    /// done.
    public static func recommend(rule: CoachRule, item: WorkoutItem, history: [[WorkoutSet]], day: TrainingDay,
                                 defaultIncrementKg: Double, usesBand: Bool = false, unit: WeightUnit = .kg) -> SmartRecommendation? {
        if let kind = day.weekKind, kind != .normal { return nil }
        guard item.isExerciseItem, item.mode == .reps else { return nil }
        guard item.sets.contains(where: { !$0.isClosed && $0.kind != .warmup }) else { return nil }

        let plannedCount = max(1, item.sets.filter { isWorking($0) && !isAdded($0) }.count)
        let plan = item.sets.first { !$0.isClosed && isWorking($0) } ?? item.sets.first { isWorking($0) }
        let useCase = rule.useCase
        let range = rule.repRange ?? plan?.targetRepsRange ?? 8...12
        let rangeText = range.lowerBound == range.upperBound ? "\(range.lowerBound)" : "\(range.lowerBound)-\(range.upperBound)"
        let rir = rule.rir ?? plan?.targetRIR.flatMap { RIRRange($0) } ?? useCase?.defaultRIR ?? RIRRange(low: 1, high: 3)
        let step = (rule.incrementKg ?? defaultIncrementKg) > 0 ? (rule.incrementKg ?? defaultIncrementKg) : 2.5
        let minSets = max(1, min(rule.minSets ?? 1, plannedCount))
        let maxSets = rule.maxSets ?? plannedCount
        func clampSets(_ n: Int) -> Int { max(minSets, min(n, max(maxSets, minSets))) }
        func rounded(_ kg: Double) -> Double { max(0, (kg / step).rounded() * step) }
        let rirText = rir.low == rir.high ? "\(rir.low)" : "\(rir.low)–\(rir.high)"

        let sessions = history.map(ProgressionAdvisor.judgedSets).filter { !$0.isEmpty }
        guard let last = sessions.first else {
            return SmartRecommendation(
                verdict: .start, weightKg: nil, reps: rangeText, rir: rir, workingSets: clampSets(plannedCount),
                plannedWorkingSets: plannedCount, intensifier: .none,
                reasons: ["First time with your coach's rule – pick a weight you can lift for \(rangeText.replacingOccurrences(of: "-", with: "–")) reps with \(rirText) in reserve"],
                note: rule.note
            )
        }

        let top = last.max { ($0.effectiveWeight ?? 0, $0.effectiveReps ?? 0) < ($1.effectiveWeight ?? 0, $1.effectiveReps ?? 0) }
        let topWeight = usesBand ? 0 : (top?.effectiveWeight ?? 0)
        let weighted = topWeight > 0
        let repsDone = last.compactMap(\.effectiveReps)
        let minReps = repsDone.min() ?? 0
        let logged = last.last { $0.loggedRIR != nil }?.loggedRIR
        let lastCount = last.filter { $0.kind != .drop }.count

        let allTop = !repsDone.isEmpty && repsDone.allSatisfy { $0 >= range.upperBound }
        let madeAll = !repsDone.isEmpty && repsDone.allSatisfy { $0 >= range.lowerBound }
        let missed = minReps < range.lowerBound
        let effortOK = logged.map { $0 >= rir.low } ?? true
        let tooEasy = logged.map { $0 >= rir.high + 2 } ?? false
        let allOut = logged == 0

        var verdict: SmartRecommendation.Verdict
        var weight: Double? = weighted ? topWeight : nil
        var reps = rangeText
        var reasons: [String] = []

        switch rule.progression {
        case .hold:
            verdict = .hold
            reasons.append("Your coach holds this load – own every rep at \(rirText) in reserve")
        case .linear:
            let target = plan?.targetRepsValue ?? range.lowerBound
            if repsDone.allSatisfy({ $0 >= target }) && !allOut {
                verdict = .progress
                weight = weighted ? topWeight + step : nil
                reps = String(target)
                reasons.append("Every set made its \(target) reps – the next step")
            } else if missed && allOut {
                verdict = .lighten
                weight = weighted ? rounded(topWeight - step) : nil
                reasons.append("Reps were missed at full effort – a step lighter")
            } else {
                verdict = .hold
                reps = String(target)
                reasons.append("Not every set made its reps – same load again")
            }
        case .double:
            if allTop && effortOK {
                verdict = .progress
                weight = weighted ? topWeight + step : nil
                reasons.append("Every set reached \(range.upperBound) reps" + (logged.map { " with \($0) in reserve" } ?? "") + " – the next load step")
            } else if tooEasy && madeAll {
                verdict = .progress
                weight = weighted ? topWeight + step : nil
                reasons.append("It felt easy (\(logged ?? 0) in reserve, the aim is \(rirText)) – the next load step")
            } else if missed && (allOut || logged == nil) {
                verdict = .lighten
                weight = weighted ? rounded(topWeight - step) : nil
                reasons.append("Reps were missed" + (allOut ? " at full effort" : "") + " – a step lighter, then build back")
            } else {
                verdict = .addReps
                let target = min(range.upperBound, max(range.lowerBound, minReps + 1))
                reps = String(target)
                reasons.append("Same load – beat last time by a rep (\(minReps) → \(target))")
            }
        case .autoregulated:
            let reserve = Double(logged ?? (rir.low + rir.high) / 2)
            let best = last.compactMap { set -> Double? in
                guard let w = set.effectiveWeight, w > 0, let r = set.effectiveReps, r > 0 else { return nil }
                return w * (1 + (Double(r) + reserve) / 30)
            }.max()
            let targetReps = (range.lowerBound + range.upperBound) / 2
            reps = String(targetReps)
            if let best, weighted {
                let aim = Double(rir.low + rir.high) / 2
                let next = max(step, ((best / (1 + (Double(targetReps) + aim) / 30)) / step).rounded(.down) * step)
                weight = next
                verdict = next > topWeight ? .progress : (next < topWeight ? .lighten : .hold)
                reasons.append("From your estimated max (≈ \(Format.weight(best, unit: unit))): \(Format.weight(next, unit: unit)) × \(targetReps) leaves about \(rirText) in reserve")
            } else {
                verdict = .addReps
                reasons.append("Aim for \(targetReps) reps with \(rirText) in reserve")
            }
        }
        if !weighted, verdict == .progress {
            reasons[0] = "Top of the range reached – add load (a vest, a dumbbell) or slow the tempo"
        }

        // A stall gets the coach's answer.
        var sets = clampSets(lastCount > plannedCount && lastCount <= maxSets ? lastCount : plannedCount)
        let scores = sessions.map(score)
        let n = rule.stallSessions
        if rule.progression != .hold, verdict != .progress, scores.count > n,
           let recent = scores.prefix(n).max(), recent <= scores[n] {
            let stall = "No progress in \(n) sessions"
            switch rule.stallAction {
            case .deload:
                if weighted {
                    verdict = .deload
                    weight = rounded(topWeight * (1 - rule.deloadPercent / 100))
                    reps = rangeText
                    reasons.insert("\(stall) – reset \(Format.number(rule.deloadPercent)) % lighter and build back up", at: 0)
                } else {
                    reasons.insert("\(stall) – slow the tempo or ask your AI for a harder variation", at: 0)
                }
            case .addSet:
                let cap = rule.maxSets ?? plannedCount + 1
                if sets < cap {
                    sets += 1
                    reasons.insert("\(stall) – one more set to grow the stimulus", at: 0)
                } else {
                    reasons.insert("\(stall) at the most sets your coach allows – ask your AI for a variation", at: 0)
                }
            case .variation:
                reasons.insert("\(stall) – time for a variation: ask your AI for a swap", at: 0)
            }
        }

        // Volume grows a set at a time while you recover and keep progressing.
        let improving = scores.count >= 2 && scores[0] > scores[1]
        if verdict == .addReps, improving, day.isFresh, rule.maxSets != nil, sets < maxSets {
            sets += 1
            reasons.append("Recovered and still progressing – one more set for growth (\(sets) of up to \(maxSets))")
        }

        func adjust(_ adjustment: DayAdjustment, _ label: String) {
            switch adjustment {
            case .hold:
                if verdict == .progress || verdict == .addReps {
                    verdict = .hold
                    weight = weighted ? topWeight : nil
                    reps = rangeText
                }
                reasons.append("\(label) – hold last time's load")
            case .reduceSets:
                if sets > minSets {
                    sets -= 1
                    reasons.append("\(label) – one set fewer, every rep good")
                } else {
                    reasons.append("\(label) – keep it to \(sets) \(sets == 1 ? "set" : "sets")")
                }
            case .reduceLoad:
                if weighted {
                    weight = rounded(min(weight ?? topWeight, topWeight) - step)
                    if verdict != .deload { verdict = .lighten }
                }
                reasons.append("\(label) – a step lighter")
            case .train:
                reasons.append("\(label) – your coach says train as planned")
            }
        }

        // The day.
        var intensifier = rule.intensifier
        if day.loadStatus == .overtraining {
            verdict = .easeOff
            if weighted { weight = rounded(min(weight ?? topWeight, topWeight) - step) }
            sets = max(minSets, sets - 1)
            reasons.insert("Your muscular load is far above usual – a step lighter and one set fewer today", at: 0)
        } else {
            if day.intensity == .calm { adjust(rule.lowEnergy, "Low-energy day") }
            if day.loadStatus == .fatigued { adjust(rule.highLoad, "Load is high this week") }
        }
        // Intensifiers: on fresh days only; never to failure on a main lift, never for prehab.
        if useCase == .prehab { intensifier = .none }
        if useCase == .mainLift, intensifier.isToFailure { intensifier = .backOff }
        if !weighted, intensifier == .dropSet || intensifier == .backOff { intensifier = .none }
        if intensifier != .none, !day.isFresh || verdict == .deload || verdict == .easeOff || verdict == .lighten {
            reasons.append("No \(intensifier.title.lowercased()) today – save it for a fresher day")
            intensifier = .none
        }
        let workWeight = weight ?? topWeight
        var extraWeight: Double?
        var extraReps: Int?
        switch intensifier {
        case .dropSet:
            extraWeight = rounded(workWeight * 0.75)
            extraReps = range.upperBound
        case .backOff:
            extraWeight = rounded(workWeight * 0.85)
            extraReps = range.upperBound
        default:
            break
        }

        return SmartRecommendation(
            verdict: verdict, weightKg: weight, reps: reps, rir: rir, workingSets: sets, plannedWorkingSets: plannedCount,
            intensifier: intensifier, extraSetWeightKg: extraWeight, extraSetReps: extraReps, reasons: reasons, note: rule.note
        )
    }

    /// A session's best set as one number: the estimated max for weighted work (Epley), the most
    /// reps for bodyweight.
    static func score(_ sets: [WorkoutSet]) -> Double {
        sets.map { set in
            let reps = Double(set.effectiveReps ?? 0)
            guard let w = set.effectiveWeight, w > 0 else { return reps }
            return w * (1 + reps / 30)
        }.max() ?? 0
    }

    static func isWorking(_ set: WorkoutSet) -> Bool { set.kind == .working || set.kind == .failure }

    /// A set an earlier recommendation added (a drop or back-off set).
    static func isAdded(_ set: WorkoutSet) -> Bool {
        set.addedLive == true && set.note?.hasPrefix(notePrefix) == true
    }
}

public extension WorkoutItem {
    /// Applies a recommendation to the sets still to do: the working sets' weight and reps, as many
    /// working sets as recommended (open ones added or removed at the end, done ones never touched),
    /// and the intensifier on the last working set. Applying again replaces what the last one added.
    mutating func applySmart(_ recommendation: SmartRecommendation) {
        let prefix = SmartTrainer.notePrefix
        // What an earlier recommendation added or marked.
        sets.removeAll { !$0.isClosed && SmartTrainer.isAdded($0) }
        for i in sets.indices where !sets[i].isClosed && sets[i].note?.hasPrefix(prefix) == true {
            if sets[i].kind == .failure { sets[i].kind = .working }
            sets[i].note = nil
        }

        // As many working sets as recommended.
        var working = sets.indices.filter { SmartTrainer.isWorking(sets[$0]) }
        if recommendation.workingSets > working.count, let lastIndex = working.last {
            var insertAt = lastIndex + 1
            for _ in working.count..<recommendation.workingSets {
                var copy = sets[lastIndex].clearedCopy()
                copy.kind = .working
                copy.note = prefix + "one more set"
                copy.addedLive = true
                sets.insert(copy, at: insertAt)
                insertAt += 1
            }
        } else if recommendation.workingSets < working.count {
            var excess = working.count - recommendation.workingSets
            for index in working.reversed() where excess > 0 && !sets[index].isClosed {
                sets.remove(at: index)
                excess -= 1
            }
        }

        // Numbers on the open working sets.
        let reps = recommendation.reps
        for i in sets.indices where !sets[i].isClosed && SmartTrainer.isWorking(sets[i]) {
            if let weight = recommendation.weightKg { sets[i].setValue(.weight, weight, inSession: true) }
            if let reps {
                if let single = Int(reps) {
                    sets[i].setValue(.reps, Double(single), inSession: true)
                } else {
                    sets[i].targetReps = reps
                    sets[i].reps = nil
                }
            }
            if let rir = recommendation.rir { sets[i].targetRIR = rir.normalized }
        }

        // The intensifier on the last working set.
        working = sets.indices.filter { SmartTrainer.isWorking(sets[$0]) }
        guard let lastIndex = working.last, !sets[lastIndex].isClosed else { return }
        switch recommendation.intensifier {
        case .none:
            break
        case .dropSet, .backOff:
            let isDrop = recommendation.intensifier == .dropSet
            var extra = sets[lastIndex].clearedCopy()
            extra.kind = isDrop ? .drop : .working
            extra.addedLive = true
            extra.targetWeight = recommendation.extraSetWeightKg
            extra.weight = nil
            extra.targetReps = recommendation.extraSetReps.map(String.init)
            extra.targetRIR = isDrop ? "0-1" : sets[lastIndex].targetRIR
            extra.note = prefix + (isDrop ? "drop set – straight after the last set, about 25 % lighter, close to failure"
                                          : "back-off set – about 15 % lighter, aim for the top of the range")
            sets.insert(extra, at: lastIndex + 1)
        case .restPause:
            sets[lastIndex].kind = .failure
            sets[lastIndex].note = prefix + "rest-pause – to about 1 rep in reserve, 15 s rest, two more mini-sets"
        case .myoReps:
            sets[lastIndex].kind = .failure
            sets[lastIndex].note = prefix + "myo-reps – an activation set, then 3–5 mini-sets of 3–5 reps, 5 breaths between"
        case .failure:
            sets[lastIndex].kind = .failure
            sets[lastIndex].note = prefix + "to failure with clean form"
        }
    }
}

/// The text George hands to the AI that wrote the program: the instructions (docs/
/// SMART_TRAINER_PROMPT.md), today's status, the program, the training log and the current rules –
/// everything it needs to write a George coach CSV v1.
public enum SmartTrainerBrief {
    public static let marker = "# George training brief v1"

    public static func compose(prompt: String, date: Date, unit: WeightUnit, incrementKg: Double, status: [String],
                               programCSV: String?, logCSV: String, logWeeks: Int, rules: CoachRules?,
                               timeZone: TimeZone = .current) -> String {
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.calendar = Calendar(identifier: .gregorian)
        day.timeZone = timeZone
        day.dateFormat = "yyyy-MM-dd"
        var text = prompt.trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n"
        text += marker + "\n"
        text += "Created: \(day.string(from: date)) · units: \(unit.rawValue) · smallest load step: \(Format.weight(incrementKg, unit: unit))\n"
        text += "\n## Status today\n"
        text += status.isEmpty ? "- No energy or load data yet\n" : status.map { "- \($0)\n" }.joined()
        text += "\n## Program (George program CSV v2)\n"
        if let programCSV, !programCSV.isEmpty {
            text += "```csv\n" + programCSV.trimmingCharacters(in: .newlines) + "\n```\n"
        } else {
            text += "No active program – write rules for the exercises in the log.\n"
        }
        text += "\n## Training log (last \(logWeeks) weeks, one row per set)\n"
        text += "```csv\n" + logCSV.trimmingCharacters(in: .newlines) + "\n```\n"
        text += "\n## Current coach rules (George coach CSV v1)\n"
        if let rules, !rules.isEmpty {
            text += "```csv\n" + CoachRulesCSV.write(rules).trimmingCharacters(in: .newlines) + "\n```\n"
        } else {
            text += "None yet.\n"
        }
        return text
    }
}
