import BinisoftKitCore
import XCTest
@testable import GeorgeCore

/// "How it's calculated" and the AI tool's summary: every part listed with its weights and sources, no
/// medical claims, and a compact summary that says whether Health went into it.
final class FitnessExplanationTests: XCTestCase {
    typealias FS = FitnessScore

    func testTheExplanationListsEveryPartWithWeightsAndSources() throws {
        for goal in TrainingGoal.allCases {
            let explanation = FS.explanation(goal: goal)
            XCTAssertEqual(explanation.version, "gfs-1")
            XCTAssertEqual(explanation.sections.compactMap(\.part), FS.Part.allCases)
            for part in FS.Part.allCases {
                let section = try XCTUnwrap(explanation.section(part))
                XCTAssertEqual(section.title, part.title)
                XCTAssertFalse(section.summary.isEmpty)
                XCTAssertGreaterThanOrEqual(section.uses.count, 3, "\(part)")
                XCTAssertGreaterThanOrEqual(section.sources.count, 2, "\(part)")
                XCTAssertEqual(section.weights.map(\.goal), TrainingGoal.allCases)
                for weight in section.weights {
                    XCTAssertEqual(weight.percent, Int(((FS.weights(for: weight.goal)[part] ?? 0) * 100).rounded()))
                    XCTAssertEqual(weight.isCurrent, weight.goal == goal)
                }
            }
            // The weights of one goal add up to 100 %.
            for g in TrainingGoal.allCases {
                let total = explanation.sections.compactMap { $0.weights.first { $0.goal == g }?.percent }.reduce(0, +)
                XCTAssertEqual(total, 100, "\(g)")
            }
            XCTAssertEqual(explanation.disclaimer, "For training guidance and motivation, not a medical assessment.")
            XCTAssertEqual(Set(explanation.sections.map(\.id)).count, explanation.sections.count)
            XCTAssertNotNil(explanation.sections.first { $0.id == "bands" })
        }
        let bands = try XCTUnwrap(FS.explanation().sections.first { $0.id == "bands" })
        XCTAssertEqual(bands.summary, "Excellent 85+ · Strong 70+ · Solid 55+ · Building 40+ · Getting started under 40")
        XCTAssertTrue(FS.explanation(variant: .georgeOnly).sections.last?.summary.contains("George-only") == true)
        XCTAssertTrue(FS.explanation().section(.cardio)?.sources.contains { $0.contains("FRIEND") } == true)
        XCTAssertTrue(FS.explanation().section(.consistency)?.sources.contains { $0.contains("Life's Essential 8") } == true)
        XCTAssertTrue(FS.explanation().section(.body)?.sources.contains { $0.contains("NG246") } == true)
    }

    /// What the screen says matches what the app does, in plain words.
    func testTheExplanationSaysWhatTheAppDoes() throws {
        let explanation = FS.explanation()
        XCTAssertTrue(explanation.intro.hasPrefix("Your fitness score combines five parts – cardio, strength, consistency, body and recovery – into one number from 0 to 100."),
                      explanation.intro)
        XCTAssertFalse(explanation.intro.contains("sums up"), "a weighted mix, not a sum")
        let cardio = try XCTUnwrap(explanation.section(.cardio))
        // The app never reads medicines from Apple Health (`heartRateMedication` stays unset): resting heart
        // rate always counts, and the screen says so instead of promising an adjustment.
        XCTAssertTrue(cardio.uses.contains("Resting heart rate always counts – George can't see heart-rate-lowering medicines in Health."))
        XCTAssertFalse(cardio.uses.contains { $0.contains("is left out") })
        XCTAssertTrue(cardio.uses.contains { $0.hasPrefix("A VO₂ max reading older than a month counts less") })
        XCTAssertTrue(cardio.uses.contains { $0.contains("50 bpm gives 100 points, 70 bpm gives 70, 90 bpm gives 20") })
        // George's own estimates are named on the screen itself, not only behind Sources.
        XCTAssertTrue(cardio.estimate?.hasPrefix("George's own estimates:") == true)
        XCTAssertTrue(cardio.estimate?.contains("70s") == true)
        let strength = try XCTUnwrap(explanation.section(.strength))
        XCTAssertTrue(strength.estimate?.contains("push-up ladders") == true)
        XCTAssertTrue(strength.estimate?.contains("1 % a year from 40") == true)
        for part in [FS.Part.consistency, .body, .recovery] {
            XCTAssertNil(explanation.section(part)?.estimate, "\(part)")
        }
        XCTAssertTrue(explanation.sections.filter { $0.part == nil }.allSatisfy { $0.estimate == nil })
        // The George-only score's strength section keeps its estimate note.
        XCTAssertNotNil(FS.explanation(variant: .georgeOnly).section(.strength)?.estimate)
    }

    func testNoMedicalClaimsAnywhere() {
        var texts: [String] = []
        let explanation = FS.explanation()
        texts.append(explanation.intro)
        texts.append(explanation.disclaimer)
        for section in explanation.sections { texts += [section.title, section.summary] + section.uses + [section.estimate].compactMap { $0 } }
        texts += FS.Part.allCases.map(\.title) + FS.Band.allCases.map(\.title) + FS.Measure.allCases.map(\.title)
        texts += FS.compute(FS.Inputs()).hints.map(\.text)
        for text in texts {
            let lower = text.lowercased()
            for word in ["mortality", "risk", "longevity", "biological age", "diagnos", "disease", "health score", "poor", "death"] {
                XCTAssertFalse(lower.contains(word), "\(word) in: \(text)")
            }
        }
    }

    func testTheAISummaryIsCompactAndSaysWhatWentIn() throws {
        let result = FS.compute(FitnessScoreTests.person(goal: .muscle))
        let baseline = FS.Baseline(score: 61.4, firstDay: "2026-10-01", lastDay: "2026-10-28", days: 28)
        let summary = result.aiSummary(shown: 66.6, baseline: baseline)
        XCTAssertEqual(summary.keys, ["band", "baseline", "baseline_settled", "change", "coverage", "goal", "health_derived", "hints",
                                      "missing", "parts", "score", "shown", "variant", "version"])
        XCTAssertEqual(summary["version"]?.stringValue, "gfs-1")
        XCTAssertEqual(summary["variant"]?.stringValue, "full")
        XCTAssertEqual(summary["goal"]?.stringValue, "muscle")
        XCTAssertEqual(summary["score"]?.intValue, result.score)
        XCTAssertEqual(summary["band"]?.stringValue, result.band?.rawValue)
        XCTAssertEqual(summary["health_derived"]?.boolValue, true)
        XCTAssertEqual(summary["shown"]?.intValue, 67)
        XCTAssertEqual(summary["baseline"]?.intValue, 61)
        XCTAssertEqual(summary["baseline_settled"]?.boolValue, true)
        // The shown numbers' difference (67 − 61), as the card shows it – not the unrounded 5.2.
        XCTAssertEqual(summary["change"]?.doubleValue, 6)
        XCTAssertEqual(summary["missing"]?.arrayValue, [])
        let parts = try XCTUnwrap(summary["parts"]?.arrayValue)
        XCTAssertEqual(parts.map { $0["part"]?.stringValue }, ["cardio", "strength", "consistency", "body", "recovery"])
        let cardio = try XCTUnwrap(parts.first)
        XCTAssertEqual(cardio.keys, ["confidence", "inputs", "part", "points", "weight"])
        XCTAssertEqual(cardio["weight"]?.doubleValue, 0.15)
        XCTAssertEqual(cardio["inputs"]?.arrayValue?.compactMap(\.stringValue), ["age", "sex", "vo2max", "resting_hr"])
        // Rounded: no long fractions in the prompt.
        for part in parts {
            if let confidence = part["confidence"]?.doubleValue { XCTAssertEqual(confidence, (confidence * 100).rounded() / 100) }
        }
        // Inputs are names, never raw Health values: a part carries exactly these five fields.
        XCTAssertTrue(parts.allSatisfy { $0.keys == ["confidence", "inputs", "part", "points", "weight"] })
        XCTAssertLessThan(summary.jsonString.utf8.count, 2000)
        // The same input always gives the same bytes (stable prompt).
        XCTAssertEqual(summary.jsonString, result.aiSummary(shown: 66.6, baseline: baseline).jsonString)
    }

    func testTheAISummaryWithoutAScoreAndForGeorgeOnly() throws {
        let empty = FS.compute(FS.Inputs(aerobicMinutesPerWeek: [.george(30)]), variant: .georgeOnly)
        let summary = empty.aiSummary()
        XCTAssertEqual(summary["score"], .null)
        XCTAssertEqual(summary["band"], .null)
        XCTAssertEqual(summary["variant"]?.stringValue, "georgeOnly")
        XCTAssertEqual(summary["health_derived"]?.boolValue, false)
        XCTAssertEqual(summary["missing"]?.arrayValue?.compactMap(\.stringValue), ["strength"])
        XCTAssertNil(summary["baseline"])
        XCTAssertNil(summary["shown"])
        let hints = try XCTUnwrap(summary["hints"]?.arrayValue)
        XCTAssertFalse(hints.isEmpty)
        XCTAssertLessThanOrEqual(hints.count, 3)
        XCTAssertEqual(empty.aiSummary(hintLimit: 1)["hints"]?.arrayValue?.count, 1)
        let strength = try XCTUnwrap(summary["parts"]?.arrayValue?.first)
        XCTAssertEqual(strength["points"], .null)
        // A baseline of another formula version is left out.
        let old = FS.Baseline(score: 50, firstDay: "2026-01-01", lastDay: "2026-01-28", days: 28, version: "gfs-0")
        XCTAssertNil(FS.compute(FitnessScoreTests.person()).aiSummary(baseline: old)["baseline"])
        // Round trip through the kit's parser.
        XCTAssertEqual(try AIJSON.parse(summary.jsonString), summary)
    }
}
