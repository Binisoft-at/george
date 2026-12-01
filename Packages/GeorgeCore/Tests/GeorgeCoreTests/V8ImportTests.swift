import XCTest
@testable import GeorgeCore

/// CSV v2 import, export, re-import planning (DESIGN §3, tests A1, A2, A4, A7). Neutral data only.
final class V8ImportTests: XCTestCase {

    // MARK: - Files

    static func repoFile(_ path: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(path)
    }

    static func fixture(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/v8/\(name)")
    }

    static func text(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    /// The first ```csv block of docs/CSV_FORMAT.md (the v1 example).
    static func formatGuideExample() throws -> String {
        let doc = try text(repoFile("docs/CSV_FORMAT.md"))
        let start = try XCTUnwrap(doc.range(of: "```csv\n"))
        let end = try XCTUnwrap(doc.range(of: "```", range: start.upperBound..<doc.endIndex))
        return String(doc[start.upperBound..<end.lowerBound])
    }

    // MARK: - A1 golden snapshot (recorded with the v7 parser, before v8 changed it)

    struct GoldenSet: Codable, Equatable {
        var kind: String
        var targetReps: String?
        var targetWeight: String?
        var targetLoad: String?
        var targetSeconds: Int?
        var targetMeters: String?
        var targetRPE: String?
    }

    struct GoldenItem: Codable, Equatable {
        var name: String
        var exerciseID: String?
        var kind: String?
        var mode: String
        var perSide: Bool
        var restSeconds: Int?
        var tempo: String?
        var notes: String?
        var links: [String]
        var equipment: String?
        var muscles: [String]
        var imageURL: String?
        var sets: [GoldenSet]
    }

    struct GoldenBlock: Codable, Equatable {
        var section: String?
        var style: String
        var rounds: Int?
        var restAfterRoundSeconds: Int?
        var items: [GoldenItem]
    }

    struct GoldenWorkout: Codable, Equatable {
        var name: String
        var subtitle: String
        var kind: String
        var notes: String
        var order: Int
        var scheduleDays: [Int]
        var estimatedMinutes: Int?
        var tags: [String]
        var structureSignature: [String]
        var blocks: [GoldenBlock]
    }

    struct GoldenProgram: Codable, Equatable {
        var name: String
        var notes: String
        var colorHex: String?
        var workouts: [GoldenWorkout]
    }

    struct GoldenResult: Codable, Equatable {
        var rowCount: Int
        var warnings: [String]
        var programs: [GoldenProgram]
    }

    /// Numbers as Swift prints them (shortest round-trip form, the same on every platform).
    private static func number(_ value: Double?) -> String? {
        value.map { String($0) }
    }

    static func golden(_ result: CSVImportResult) -> GoldenResult {
        GoldenResult(
            rowCount: result.rowCount,
            warnings: result.warnings.map { "\($0.line): \($0.message)" },
            programs: result.programs.map { program in
                GoldenProgram(name: program.name, notes: program.notes, colorHex: program.colorHex, workouts: program.workouts.map { workout in
                    GoldenWorkout(
                        name: workout.name, subtitle: workout.subtitle, kind: workout.kind.rawValue, notes: workout.notes,
                        order: workout.order, scheduleDays: workout.scheduleDays, estimatedMinutes: workout.estimatedMinutes,
                        tags: workout.tags, structureSignature: workout.content.structureSignature,
                        blocks: workout.content.blocks.map { block in
                            GoldenBlock(section: block.section, style: block.style.rawValue, rounds: block.rounds,
                                        restAfterRoundSeconds: block.restAfterRoundSeconds, items: block.items.map { item in
                                GoldenItem(
                                    name: item.name, exerciseID: item.exerciseID, kind: item.kind?.rawValue, mode: item.mode.rawValue,
                                    perSide: item.perSide, restSeconds: item.restSeconds, tempo: item.tempo, notes: item.notes,
                                    links: item.links, equipment: item.equipment, muscles: item.muscles, imageURL: item.imageURL,
                                    sets: item.sets.map { set in
                                        GoldenSet(kind: set.kind.rawValue, targetReps: set.targetReps, targetWeight: number(set.targetWeight),
                                                  targetLoad: set.targetLoad, targetSeconds: set.targetSeconds,
                                                  targetMeters: number(set.targetMeters), targetRPE: number(set.targetRPE))
                                    })
                            })
                        })
                })
            })
    }

    /// The v1 inputs A1 pins: both samples, the format guide's example, a v1 file with a "Week" column.
    static func v1Inputs() throws -> [String: String] {
        [
            "elastic-bands-tennis": try text(repoFile("samples/elastic-bands-tennis.csv")),
            "gym-strength-block": try text(repoFile("samples/gym-strength-block.csv")),
            "csv-format-example": try formatGuideExample(),
            "v1-with-week-column": try text(fixture("v1-with-week-column.csv")),
        ]
    }

    func testV1FilesUnchanged() throws {
        let data = try Data(contentsOf: Self.fixture("a1-golden.json"))
        let expected = try JSONDecoder().decode([String: GoldenResult].self, from: data)
        let inputs = try Self.v1Inputs()
        XCTAssertEqual(Set(expected.keys), Set(inputs.keys))
        for (name, csv) in inputs {
            let result = try ProgramCSV.parse(csv)
            XCTAssertEqual(Self.golden(result), expected[name], name)
        }
    }
}
