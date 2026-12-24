import BinisoftKitCore
import Foundation

// The result as the AI tool `get_fitness_score` returns it: compact, keys sorted, numbers rounded, input
// names instead of raw values. Health rule: the app sends the `.georgeOnly` result unless the device-only
// switch for Apple Health in the AI is on – `health_derived` says which one this is.

extension FitnessScore.Result {
    /// `{"band":"strong","coverage":0.85,"goal":"fitness","health_derived":true,"hints":[…],"missing":[…],
    /// "parts":[{"confidence":0.9,"inputs":["vo2max","age","sex"],"part":"cardio","points":68,"weight":0.3},…],
    /// "score":72,"variant":"full","version":"gfs-1"}` – plus `shown`, `baseline` and `change` when given.
    /// Without a score (under 50 % coverage) `score` and `band` are null and `hints` say what to add.
    public func aiSummary(shown: Double? = nil, baseline: FitnessScore.Baseline? = nil, hintLimit: Int = 3) -> AIJSON {
        func number(_ value: Double, _ places: Double = 100) -> AIJSON { .number((value * places).rounded() / places) }
        var object: [String: AIJSON] = [
            "version": .string(version),
            "variant": .string(variant.rawValue),
            "goal": .string(goal.rawValue),
            "score": score.map { .number(Double($0)) } ?? .null,
            "band": band.map { .string($0.rawValue) } ?? .null,
            "coverage": number(coverage),
            "health_derived": .bool(usesHealthData),
        ]
        object["parts"] = .array(parts.map { part in
            .object([
                "part": .string(part.part.rawValue),
                "points": part.rounded.map { .number(Double($0)) } ?? .null,
                "confidence": number(part.confidence),
                "weight": number(part.weight),
                "inputs": .array(part.inputs.map { .string($0.rawValue) }),
            ])
        })
        let missing = parts.filter { !$0.hasData }.map { AIJSON.string($0.part.rawValue) }
        object["missing"] = .array(missing)
        object["hints"] = .array(hints.prefix(max(0, hintLimit)).map { .string($0.text) })
        if let shown { object["shown"] = .number(Double(Int(shown.rounded()))) }
        if let baseline, baseline.version == version {
            object["baseline"] = .number(Double(baseline.rounded))
            object["baseline_settled"] = .bool(baseline.isSettled)
            // With a shown score: the difference of the two shown numbers, as the app shows it (79 and 70 → 9).
            if let shown {
                object["change"] = .number(Double(Int(shown.rounded()) - baseline.rounded))
            } else if let change = baseline.change(exactScore) {
                object["change"] = number(change, 10)
            }
        }
        return .object(object)
    }
}
