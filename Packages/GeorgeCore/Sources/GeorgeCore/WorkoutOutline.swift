import Foundation

// A one-screen overview of a long or structured workout: one row per part/section, so a workout with
// circuits, a cardio part or many exercises reads at a glance (the editor's outline card and the
// live sidebar group by these rows).

/// One row of `WorkoutContent.outline()`.
public struct OutlineRow: Hashable, Sendable, Identifiable {
    /// The id of the row's first block.
    public var id: String
    /// "STRENGTH", "CARDIO C", "CONDITIONING".
    public var title: String
    /// "8 exercises · 20 sets · ~65 min", "circuit 3 × 4 rounds · ~10 min", "4 × 4 · 38 min".
    public var detail: String
    public var part: WorkoutPart?
    /// The blocks the row stands for, in order.
    public var blockIndices: [Int]
    /// Rounds of a row that is one superset/circuit/interval group.
    public var roundCount: Int?

    public init(id: String, title: String, detail: String, part: WorkoutPart? = nil, blockIndices: [Int], roundCount: Int? = nil) {
        self.id = id
        self.title = title
        self.detail = detail
        self.part = part
        self.blockIndices = blockIndices
        self.roundCount = roundCount
    }
}

extension WorkoutContent {
    /// Rows of consecutive blocks with the same section and part (cardio phases apart from
    /// exercises). Empty blocks are left out.
    public func outline() -> [OutlineRow] {
        struct Key: Equatable {
            var section: String?
            var part: WorkoutPart?
            var phases: Bool
        }
        func key(_ b: Int) -> Key {
            let section = blocks[b].section?.trimmingCharacters(in: .whitespacesAndNewlines)
            return Key(section: (section?.isEmpty ?? true) ? nil : section, part: part(ofBlock: b), phases: blocks[b].isPhaseBlock)
        }
        var runs: [[Int]] = []
        for b in blocks.indices where !blocks[b].items.isEmpty {
            if let last = runs.last?.last, key(last) == key(b) {
                runs[runs.count - 1].append(b)
            } else {
                runs.append([b])
            }
        }
        return runs.compactMap { run in
            guard let first = run.first else { return nil }
            let k = key(first)
            let title = k.section ?? k.part.map { $0.displayName.uppercased() } ?? "EXERCISES"
            let row = run.map { blocks[$0] }
            let detail: String
            var roundCount: Int?
            if k.phases {
                detail = phaseDetail(of: row)
            } else if row.count == 1, let block = row.first, block.style.isGrouped, block.items.count > 1 {
                roundCount = block.roundCount
                detail = "\(block.style.displayName.lowercased()) \(block.items.count) × \(block.roundCount) round\(block.roundCount == 1 ? "" : "s")"
                    + Self.approximateMinutes(block.estimatedSeconds)
            } else {
                let exercises = row.reduce(0) { $0 + $1.items.count }
                let sets = row.reduce(0) { $0 + $1.items.reduce(0) { $0 + $1.sets.count } }
                detail = "\(exercises) exercise\(exercises == 1 ? "" : "s") · \(sets) set\(sets == 1 ? "" : "s")"
                    + Self.approximateMinutes(row.reduce(0) { $0 + $1.estimatedSeconds })
            }
            return OutlineRow(id: blocks[first].id.uuidString, title: title, detail: detail, part: k.part,
                              blockIndices: run, roundCount: roundCount)
        }
    }

    /// Whether the workout is worth an outline: it has parts, a superset/circuit, or 8+ exercises.
    public var wantsOutline: Bool {
        hasParts || blocks.contains { $0.style.isGrouped && $0.items.count > 1 } || exerciseItems.count >= 8
    }

    /// "4 × 4 · 38 min" for intervals (rounds × minutes of the main phase), "3 phases · 25 min" else.
    /// Phase times are exact, so no "~".
    private func phaseDetail(of row: [WorkoutBlock]) -> String {
        let total = row.reduce(0) { $0 + $1.estimatedSeconds }
        var parts: [String] = []
        let interval = row.first { $0.style.isGrouped && $0.items.count > 1 }
        if let interval, let main = interval.items.first(where: { $0.phase?.kind != .activeRecovery }),
           let seconds = main.sets.first?.targetSeconds {
            let minutes = seconds % 60 == 0 ? String(seconds / 60) : Format.clock(seconds)
            parts.append("\(main.sets.count) × \(minutes)")
        } else {
            let phases = row.reduce(0) { $0 + $1.items.reduce(0) { $0 + $1.sets.count } }
            parts.append("\(phases) phase\(phases == 1 ? "" : "s")")
        }
        parts.append(Format.minutes(Double(total)))
        return parts.joined(separator: " · ")
    }

    /// " · ~10 min", or nothing under half a minute.
    private static func approximateMinutes(_ seconds: Int) -> String {
        let minutes = Int((Double(seconds) / 60).rounded())
        return minutes > 0 ? " · ~\(minutes) min" : ""
    }
}
