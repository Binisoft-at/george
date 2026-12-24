import XCTest
import BinisoftKitCore
@testable import GeorgeCore

/// The tour's words name the buttons the person actually sees: when a step's text names the coach's own
/// main button ("Tap Continue when you're ready"), it is the title that button has on that step – in the
/// full tour and in "What's new".
final class TourTextTests: XCTestCase {
    func testStepsNameTheCoachButtonAsItReads() throws {
        let coachButtons = ["Next", "Skip", "Continue", "Let's Go"]
        let catalog = GeorgeTour.catalog
        let tours = [catalog.allSteps] + (1..<GeorgeTour.version).map { catalog.steps(newerThan: $0) }
        for steps in tours {
            for step in steps {
                let progress = TourProgress(steps: steps, start: GeorgeTourSnapshot(), startAt: step.id)
                for text in [step.body, step.macBody] {
                    let lower = text.lowercased()
                    for button in coachButtons {
                        let named = ["tap", "click"].contains { verb in
                            lower.contains("\(verb) \(button.lowercased()) ") || lower.contains("\(verb) \(button.lowercased()).")
                        }
                        if named { XCTAssertEqual(button, progress.primaryTitle, "\(step.id): \(text)") }
                    }
                }
            }
        }
        // The fitness score step has no goal on the practice page: its button reads Continue.
        let fitness = try XCTUnwrap(catalog.steps.first { $0.id == "fitness" })
        XCTAssertTrue(fitness.goal.isManual)
        XCTAssertTrue(fitness.body.contains("Tap Continue when you're ready."), fitness.body)
        XCTAssertTrue(fitness.macBody.contains("Click Continue when you're ready."), fitness.macBody)
        XCTAssertEqual(TourProgress(steps: catalog.allSteps, start: GeorgeTourSnapshot(), startAt: "fitness").primaryTitle, "Continue")
        XCTAssertEqual(fitness.symbol, "gauge.with.dots.needle.67percent", "the fitness score's own symbol")
    }
}
