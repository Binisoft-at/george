import Foundation

// MARK: - Imported model

public struct ImportedWorkout: Sendable, Hashable {
    public var name: String
    public var subtitle: String
    public var kind: WorkoutKind
    public var notes: String
    public var order: Int
    /// Calendar weekdays (1 = Sunday ... 7 = Saturday).
    public var scheduleDays: [Int]
    public var estimatedMinutes: Int?
    public var tags: [String]
    public var content: WorkoutContent
    /// The file's `workout_key` (CSV v2): how a re-import finds this template again.
    public var key: String? = nil
}

public struct ImportedProgram: Sendable, Hashable {
    public var name: String
    public var notes: String
    public var colorHex: String?
    public var workouts: [ImportedWorkout]
    /// The file's `program_key` (CSV v2).
    public var key: String? = nil
    /// Start, weeks, special weeks and the intensity guide (CSV v2); its `templateKeys` are filled in
    /// when the import is applied. Nil for a v1 file.
    public var plan: ProgramPlan? = nil

    public var exerciseCount: Int { workouts.reduce(0) { $0 + $1.content.exerciseCount } }
}

public struct CSVWarning: Sendable, Hashable {
    public var line: Int
    public var message: String

    public init(line: Int, message: String) {
        self.line = line
        self.message = message
    }

    /// "Line 41: …", or the message alone when it belongs to no line.
    public var text: String { line > 0 ? "Line \(line): \(message)" : message }
}

public struct CSVImportResult: Sendable {
    public var programs: [ImportedProgram]
    public var warnings: [CSVWarning]
    public var rowCount: Int
    /// Problems that stop the import (CSV v2 only): nothing is imported while there is one.
    public var errors: [CSVWarning]
    /// Header cells George doesn't read, as written in the file – shown as information.
    public var ignoredColumns: [String]
    /// Read as George program CSV v2 (`# George program CSV v2`, or an unambiguous v2 column).
    public var isV2: Bool

    public init(programs: [ImportedProgram], warnings: [CSVWarning], rowCount: Int, errors: [CSVWarning] = [],
                ignoredColumns: [String] = [], isV2: Bool = false) {
        self.programs = programs
        self.warnings = warnings
        self.rowCount = rowCount
        self.errors = errors
        self.ignoredColumns = ignoredColumns
        self.isV2 = isV2
    }

    /// Why columns were ignored, when a v1 file has columns only a v2 file reads ("Week", "RIR").
    public var ignoredColumnsNote: String? {
        guard !isV2, ignoredColumns.contains(where: ProgramCSV.isV2Column) else { return nil }
        return "Columns like week, rir and role are read only in George CSV v2 files – add the line \(ProgramCSV.v2Marker) above the header."
    }
}

public enum CSVImportError: Error, LocalizedError, Sendable {
    case empty
    case missingColumn(String)

    public var errorDescription: String? {
        switch self {
        case .empty: return "The file is empty."
        case .missingColumn(let name): return "The CSV needs a “\(name)” column. See the George CSV format guide."
        }
    }
}

/// Reads and writes George program CSVs. See docs/CSV_FORMAT.md for the full spec.
public enum ProgramCSV {
    /// The newest format: v1 plus optional columns at the end for multi-week plans, parts and cardio
    /// phases (`ProgramCSV+V2.swift`). v1 files are read exactly as before.
    public static let formatVersion = 2
    /// The comment line that makes a file v2 (anywhere above the header, any case).
    public static let v2Marker = "# George program CSV v2"

    /// Canonical column -> accepted header spellings.
    static let columnAliases: [String: [String]] = [
        "program": ["program", "project", "plan", "program_name", "programme"],
        "program_notes": ["program_notes", "program_description"],
        "program_color": ["program_color", "color", "colour"],
        "workout": ["workout", "workout_name", "template", "routine", "day_name", "session"],
        "workout_subtitle": ["workout_subtitle", "subtitle", "focus", "description"],
        "workout_type": ["workout_type", "type", "kind", "category"],
        "workout_notes": ["workout_notes"],
        "workout_order": ["workout_order", "order", "day_number"],
        "schedule": ["schedule", "schedule_days", "days", "weekday", "weekdays"],
        "estimated_minutes": ["estimated_minutes", "minutes", "duration_min", "est_minutes"],
        "tags": ["tags", "tag", "labels"],
        "section": ["section", "part", "phase", "segment"],
        "group": ["group", "superset", "block", "superset_group", "group_id"],
        "group_style": ["group_style", "block_style", "style", "group_type"],
        "rounds": ["rounds", "round_count"],
        "rest_after_round": ["rest_after_round", "round_rest", "rest_between_rounds"],
        "exercise": ["exercise", "exercise_name", "name", "movement", "exercise_title"],
        "exercise_id": ["exercise_id", "library_id"],
        "exercise_type": ["exercise_type", "exercise_kind"],
        "mode": ["mode", "measure", "tracking"],
        "sets": ["sets", "set_count"],
        "reps": ["reps", "repetitions", "rep", "target_reps"],
        "weight": ["weight", "weight_kg", "kg", "load_kg"],
        "weight_lb": ["weight_lb", "weight_lbs", "lbs", "lb"],
        "unit": ["unit", "weight_unit", "units"],
        "load": ["load", "band", "resistance", "intensity", "band_color"],
        "duration": ["duration", "time", "hold", "duration_sec", "seconds", "duration_s", "hold_sec"],
        "distance": ["distance", "distance_m", "meters"],
        "rest": ["rest", "rest_sec", "rest_seconds", "rest_s"],
        "tempo": ["tempo"],
        "rpe": ["rpe", "target_rpe", "effort"],
        "per_side": ["per_side", "each_side", "unilateral", "per_leg", "per_arm"],
        "set_type": ["set_type", "settype"],
        "notes": ["notes", "note", "cue", "cues", "comment", "comments", "exercise_notes"],
        "tutorial_url": ["tutorial_url", "tutorial", "video", "video_url", "link", "url", "links", "youtube"],
        "image_url": ["image_url", "image", "gif", "gif_url"],
        "muscles": ["muscles", "primary_muscles", "target", "target_muscles", "muscle"],
        "equipment": ["equipment", "gear"],
    ]

    /// The v2 columns (canonical -> spellings). None of these spellings is a v1 spelling.
    static let v2ColumnAliases: [String: [String]] = [
        "program_key": ["program_key"],
        "program_start": ["program_start"],
        "program_weeks": ["program_weeks"],
        "program_end": ["program_end"],
        "workout_key": ["workout_key"],
        "week": ["week", "weeks", "program_week"],
        "week_kind": ["week_kind"],
        "week_label": ["week_label"],
        "variant": ["variant"],
        "variant_title": ["variant_title"],
        "training_part": ["training_part"],
        "role": ["role"],
        "cardio_phase": ["cardio_phase", "phase_type"],
        "zone": ["zone", "target_zone"],
        "hr_guide": ["hr_guide", "heart_rate_guide"],
        "recovery_placement": ["recovery_placement"],
        "rir": ["rir", "reps_in_reserve", "target_rir"],
    ]

    /// v2 columns no v1 spreadsheet would have: one of them makes a file v2 by itself. Generic names
    /// ("week", "rir", "role" …) never do.
    static let unambiguousV2Columns: Set<String> = [
        "program_key", "program_start", "program_weeks", "program_end", "workout_key", "week_kind",
        "training_part", "cardio_phase", "recovery_placement",
    ]

    static func normalizeHeader(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "_")
            .replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: "(", with: "")
            .replacingOccurrences(of: ")", with: "")
    }

    static func mapHeaders(_ headers: [String], aliases: [String: [String]] = columnAliases) -> [String: Int] {
        var lookup: [String: String] = [:]
        for (canonical, spellings) in aliases {
            for spelling in spellings { lookup[spelling] = canonical }
        }
        var result: [String: Int] = [:]
        for (index, header) in headers.enumerated() {
            let key = normalizeHeader(header)
            if let canonical = lookup[key], result[canonical] == nil {
                result[canonical] = index
            }
        }
        return result
    }

    /// Weeks are used but nothing says when week 1 starts.
    static func noStartWarning(_ program: String) -> String {
        "\(program) has weeks but no program_start – George can't show the current week; you choose the week before Start"
    }

    /// Whether a header cell names a v2 column.
    static func isV2Column(_ header: String) -> Bool {
        let key = normalizeHeader(header)
        return v2ColumnAliases.values.contains { $0.contains(key) }
    }

    /// A comment line that declares v2: "# George program CSV v2", any case and spacing, perhaps
    /// followed by more words ("# George program CSV v2 – sample").
    static func isV2Marker(_ fields: [String]) -> Bool {
        let words = (fields.first ?? "").lowercased().replacingOccurrences(of: "#", with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let marker = "george program csv v2"
        guard words.hasPrefix(marker) else { return false }
        return words.dropFirst(marker.count).first.map { !$0.isLetter && !$0.isNumber } ?? true
    }

    static func weekdays(from raw: String) -> [Int] {
        let map: [String: Int] = [
            "sun": 1, "sunday": 1, "so": 1, "mon": 2, "monday": 2, "mo": 2, "tue": 3, "tues": 3, "tuesday": 3, "di": 3,
            "wed": 4, "wednesday": 4, "mi": 4, "thu": 5, "thur": 5, "thurs": 5, "thursday": 5, "do": 5,
            "fri": 6, "friday": 6, "fr": 6, "sat": 7, "saturday": 7, "sa": 7,
        ]
        let parts = raw.lowercased().components(separatedBy: CharacterSet(charactersIn: ",;/| +&"))
        var days: [Int] = []
        for part in parts {
            let trimmed = part.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "."))
            if let day = map[trimmed], !days.contains(day) { days.append(day) }
        }
        return days.sorted()
    }

    // MARK: Import

    /// Heaviest target weight an import accepts (kg); more is clamped with a warning.
    static let maxWeightKg = 1000.0
    /// Cells that mean "no weight" – no warning when they aren't a number.
    static let noWeightWords: Set<String> = ["bw", "bodyweight", "body weight", "-", "–", "—", "n/a", "na", "none", "x"]

    public static func parse(_ text: String, defaultProgramName: String = "Imported Program") throws -> CSVImportResult {
        let delimiter = CSVReader.detectDelimiter(in: text)
        // Excel and Numbers in a comma locale (Austria, Germany …) write ";" files with "62,5": there a
        // comma in weight, distance and duration is a decimal point, and lists are written with "/".
        let decimalCommaFile = delimiter == ";"
        let allRows = CSVReader.parse(text, delimiter: delimiter)
        func isComment(_ row: (line: Int, fields: [String])) -> Bool {
            row.fields.first?.trimmingCharacters(in: .whitespaces).hasPrefix("#") ?? false
        }
        // Drop comment lines.
        let rows = allRows.filter { !isComment($0) }
        guard let header = rows.first else { throw CSVImportError.empty }
        let columns = mapHeaders(header.fields)
        guard columns["exercise"] != nil else { throw CSVImportError.missingColumn("exercise") }

        let v2Columns = mapHeaders(header.fields, aliases: v2ColumnAliases)
        let declared = allRows.contains { isComment($0) && $0.line < header.line && isV2Marker($0.fields) }
        let isV2 = declared || v2Columns.keys.contains { unambiguousV2Columns.contains($0) }
        // Read: the v1 columns, and the v2 ones in a v2 file. Everything else is listed as ignored.
        let readIndices = Set(columns.values).union(isV2 ? Set(v2Columns.values) : [])
        let ignored = header.fields.enumerated().compactMap { index, cell -> String? in
            let name = cell.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty || readIndices.contains(index) ? nil : name
        }
        let dataRows = Array(rows.dropFirst())
        if isV2 {
            var result = V2Reader(columns: columns.merging(v2Columns) { v1, _ in v1 }, headerCount: header.fields.count,
                                  decimalCommaFile: decimalCommaFile, defaultProgramName: defaultProgramName).read(dataRows)
            result.ignoredColumns = ignored
            return result
        }
        var result = parseV1(dataRows, columns: columns, decimalCommaFile: decimalCommaFile, defaultProgramName: defaultProgramName)
        result.ignoredColumns = ignored
        return result
    }

    /// The same exercise on consecutive rows merges (warm-up rows + working rows).
    struct ItemKey: Equatable {
        var group: String
        var name: String
        /// Rows of the same exercise merge only within one section (a MAIN row after WARM-UP is new).
        var section: String?
    }

    /// The blocks of one workout – in a v2 file of one of its week groups or alternatives – built
    /// row by row: sections, groups and merged rows exactly as v1 builds them.
    final class TargetBuilder {
        var blocks: [WorkoutBlock] = []
        var currentGroup: String? = nil
        var lastItemKey: ItemKey? = nil
        /// The CSV line each exercise started on (for warnings after the rows are read).
        var itemLines: [UUID: Int] = [:]
        /// v2: `recovery_placement` written on a row of a group, by block id (the first one counts).
        var placements: [UUID: RoundRestPlacement] = [:]
        var placementLines: [UUID: Int] = [:]

        /// Adds an exercise row's item. `slot` (v2 with parts or roles): rows merge and groups continue
        /// only within one slot; cardio phases never merge with the row above. Returns the block it went into.
        @discardableResult
        func add(_ item: WorkoutItem, line: Int, value: (String) -> String, slot: BlockSlot? = nil) -> Int {
            // Group handling: "A1"/"A2" -> "A"
            var groupKey = value("group").uppercased()
            while let last = groupKey.last, last.isNumber, groupKey.count > 1 { groupKey.removeLast() }
            let section = value("section").isEmpty ? nil : value("section")
            let key = ItemKey(group: groupKey, name: item.name.lowercased(), section: section ?? blocks.last?.section)
            let sameSlot = slot == nil || blocks.last?.slot == slot

            // Same exercise on consecutive rows of one section (e.g. warm-up row + working row) -> merge sets.
            if item.phase == nil, sameSlot, let lastKey = lastItemKey, lastKey == key, let lastBlock = blocks.indices.last,
               let lastItem = blocks[lastBlock].items.indices.last,
               blocks[lastBlock].items[lastItem].phase == nil,
               blocks[lastBlock].items[lastItem].name.lowercased() == key.name {
                blocks[lastBlock].items[lastItem].sets.append(contentsOf: item.sets)
                return lastBlock
            }

            if !groupKey.isEmpty, sameSlot, let current = currentGroup, current == groupKey, let lastBlock = blocks.indices.last {
                blocks[lastBlock].items.append(item)
                let count = blocks[lastBlock].items.count
                if !value("group_style").isEmpty {
                    blocks[lastBlock].style = BlockStyle(loose: value("group_style"), itemCount: count)
                } else if blocks[lastBlock].style == .single || blocks[lastBlock].style == .superset {
                    blocks[lastBlock].style = BlockStyle(loose: "", itemCount: count)
                }
                if let rounds = Int(value("rounds")) { blocks[lastBlock].rounds = rounds }
                if let rest = LooseParse.seconds(value("rest_after_round")) { blocks[lastBlock].restAfterRoundSeconds = rest }
            } else {
                var block = WorkoutBlock(section: section ?? blocks.last?.section, style: .single, items: [item])
                if !value("group_style").isEmpty && !groupKey.isEmpty {
                    block.style = BlockStyle(loose: value("group_style"), itemCount: 1)
                    if block.style == .superset { block.style = .single }
                }
                if let rounds = Int(value("rounds")) { block.rounds = rounds }
                if let rest = LooseParse.seconds(value("rest_after_round")) { block.restAfterRoundSeconds = rest }
                if let section, section != blocks.last?.section { block.section = section }
                if let slot {
                    block.part = slot.part
                    block.role = slot.role == .main ? nil : slot.role
                }
                blocks.append(block)
                currentGroup = groupKey.isEmpty ? nil : groupKey
            }
            itemLines[item.id] = line
            lastItemKey = key
            return blocks.count - 1
        }

        /// The finished blocks. A group with an active recovery phase rests only between rounds unless
        /// the file says otherwise, and a group of phases never rests (v2). Grouped blocks: every
        /// exercise gets the group's rounds. Only round sets count – warm-ups and drop sets stay – and
        /// a working set that doesn't fit is reported, not dropped silently.
        func finish(warnings: inout [CSVWarning]) -> [WorkoutBlock] {
            var content = WorkoutContent(blocks: blocks)
            for b in content.blocks.indices where content.blocks[b].style.isGrouped {
                let block = content.blocks[b]
                let hasRecovery = block.items.contains { $0.phase?.kind == .activeRecovery }
                if let placement = placements[block.id] {
                    content.blocks[b].roundRest = placement
                } else if hasRecovery {
                    content.blocks[b].roundRest = .betweenRounds
                }
                if block.items.contains(where: { $0.phase != nil }) { content.blocks[b].restAfterRoundSeconds = 0 }
            }
            // A phase on its own has no round to rest after: a rest_after_round written there is left
            // out (and reported), as the export writes none.
            for b in content.blocks.indices where !content.blocks[b].style.isGrouped
                && content.blocks[b].items.contains(where: { $0.phase != nil }) {
                content.blocks[b].restAfterRoundSeconds = nil
            }
            for block in content.blocks where block.style.isGrouped {
                guard let rounds = block.rounds, rounds > 0 else { continue }
                let removed = content.setRounds(blockID: block.id, to: rounds)
                for item in block.items {
                    guard let count = removed[item.id], count > 0 else { continue }
                    let sets = count == 1 ? "1 set" : "\(count) sets"
                    warnings.append(CSVWarning(line: itemLines[item.id] ?? 0,
                                               message: "\(item.name) has more sets than its group's \(rounds) rounds; left out \(sets)."))
                }
            }
            content.normalizeBlocks()
            return content.blocks
        }
    }

    /// One exercise row as an item with its sets (v1 rules). `defaultKind` decides a timed exercise
    /// when nothing else does. `phase`: a v2 cardio phase row – timed, its `rpe` is the phase's guide
    /// (read by the caller), so it isn't a target RPE here.
    static func exerciseItem(name exerciseName: String, line: Int, value: (String) -> String, defaultKind: WorkoutKind,
                             decimalCommaFile: Bool, isPhase: Bool = false, warnings: inout [CSVWarning]) -> WorkoutItem {
        // Units
        let unitRaw = value("unit").lowercased()
        let unit: WeightUnit = (unitRaw.hasPrefix("lb") || unitRaw.hasPrefix("pound")) ? .lb : .kg

        // Exercise kind
        let exerciseKind: WorkoutKind? = value("exercise_type").isEmpty ? nil : WorkoutKind(value("exercise_type"))
        let kindForDefaults = exerciseKind ?? defaultKind

        var setCount = Int(value("sets")) ?? 0
        if value("sets").isEmpty == false && Int(value("sets")) == nil {
            // "3-4" -> 3
            setCount = Int(value("sets").prefix { $0.isNumber }) ?? 0
            if setCount == 0 {
                warnings.append(CSVWarning(line: line, message: "Couldn't read sets “\(value("sets"))” for \(exerciseName); using 1."))
            }
        }
        let declaredSets = setCount

        // Per-set lists. A numeric cell with a decimal comma ("62,5") is one number, not two sets:
        // always in a ";" file; in a "," file when one digit follows the comma ("62,5"), or two
        // when `sets` is 1 ("61,25") – "20,25" with more sets stays a list, as the format guide says.
        func numberCells(_ key: String) -> [String] {
            let raw = value(key)
            // A list written with "/" (or "|") may hold decimal commas in any file: "60/62,5/65".
            if decimalCommaFile || raw.contains("/") || raw.contains("|") { return LooseParse.numberList(raw, decimalComma: true) }
            if let digits = LooseParse.decimalCommaFractionDigits(raw), digits == 1 || (digits == 2 && declaredSets == 1) {
                return [raw]
            }
            return LooseParse.list(raw)
        }
        let repsList = LooseParse.list(value("reps"))
        // Weights in kg; "nan", "inf" or "1e999" are no number, absurd ones are clamped.
        func weights(_ key: String, unit weightUnit: WeightUnit) -> [Double] {
            var result: [Double] = []
            for cell in numberCells(key) {
                guard let number = LooseParse.double(cell) else {
                    if !noWeightWords.contains(cell.lowercased()) {
                        warnings.append(CSVWarning(line: line, message: "Couldn't read weight “\(cell)” for \(exerciseName)."))
                    }
                    continue
                }
                let kg = weightUnit.toKilograms(number)
                let clamped = min(maxWeightKg, max(0, kg))
                if clamped != kg {
                    warnings.append(CSVWarning(line: line, message: "Weight “\(cell)” for \(exerciseName) is out of range; using \(Format.weight(clamped, unit: weightUnit))."))
                }
                result.append(clamped)
            }
            return result
        }
        var weightList = weights("weight", unit: unit)
        if weightList.isEmpty {
            weightList = weights("weight_lb", unit: .lb)
        }
        let durationList = numberCells("duration").compactMap { LooseParse.seconds($0) }
        let distanceList = numberCells("distance").compactMap { LooseParse.meters($0) }
        if !value("duration").isEmpty && durationList.isEmpty && !isPhase {
            warnings.append(CSVWarning(line: line, message: "Couldn't read duration “\(value("duration"))” for \(exerciseName)."))
        }
        if !value("distance").isEmpty && distanceList.isEmpty {
            warnings.append(CSVWarning(line: line, message: "Couldn't read distance “\(value("distance"))” for \(exerciseName)."))
        }

        let listCount = max(repsList.count, weightList.count, durationList.count, distanceList.count)
        if declaredSets > 0 && listCount > declaredSets {
            warnings.append(CSVWarning(line: line, message: "\(exerciseName): \(listCount) values for \(declaredSets) sets, so it gets \(listCount) sets."))
        }
        setCount = max(setCount, listCount, 1)
        if setCount > 50 {
            warnings.append(CSVWarning(line: line, message: "Capped \(setCount) sets to 50 for \(exerciseName)."))
            setCount = 50
        }

        // Mode
        let mode: ExerciseMode
        switch isPhase ? "time" : value("mode").lowercased() {
        case "time", "timed", "duration", "hold", "seconds": mode = .time
        case "distance", "dist", "meters": mode = .distance
        case "reps", "rep", "repetitions": mode = .reps
        default:
            if !distanceList.isEmpty { mode = .distance }
            else if !durationList.isEmpty && repsList.isEmpty { mode = .time }
            else if repsList.isEmpty && durationList.isEmpty && kindForDefaults.defaultMode == .time { mode = .time }
            else { mode = .reps }
        }

        let setKind = SetKind(loose: value("set_type"))
        let load = value("load").isEmpty ? nil : value("load")
        var rpe = isPhase ? nil : LooseParse.double(value("rpe"))
        if rpe == nil && !value("rpe").isEmpty && !isPhase {
            warnings.append(CSVWarning(line: line, message: "Couldn't read RPE “\(value("rpe"))” for \(exerciseName)."))
        }
        if let raw = rpe, !(1...10).contains(raw) {
            rpe = min(10, max(1, raw))
            warnings.append(CSVWarning(line: line, message: "RPE “\(value("rpe"))” for \(exerciseName) is outside 1–10; using \(Format.number(rpe ?? raw))."))
        }

        var sets: [WorkoutSet] = []
        for i in 0..<setCount {
            func pick<T>(_ list: [T]) -> T? { list.isEmpty ? nil : list[min(i, list.count - 1)] }
            var set = WorkoutSet(kind: setKind)
            set.targetLoad = load
            set.targetRPE = rpe
            switch mode {
            case .reps:
                set.targetReps = pick(repsList) ?? "10"
                set.targetWeight = pick(weightList)
                set.targetSeconds = pick(durationList)
            case .time:
                set.targetSeconds = pick(durationList) ?? 30
                set.targetWeight = pick(weightList)
                if let reps = pick(repsList) { set.targetReps = reps }
            case .distance:
                set.targetMeters = pick(distanceList) ?? 400
                set.targetSeconds = pick(durationList)
            }
            sets.append(set)
        }

        let links = value("tutorial_url")
            .components(separatedBy: CharacterSet(charactersIn: " |\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.lowercased().hasPrefix("http") }

        return WorkoutItem(
            exerciseID: value("exercise_id").isEmpty ? nil : value("exercise_id"),
            name: exerciseName,
            kind: exerciseKind,
            mode: mode,
            sets: sets,
            perSide: LooseParse.bool(value("per_side")),
            restSeconds: LooseParse.seconds(value("rest")),
            tempo: value("tempo").isEmpty ? nil : value("tempo"),
            notes: value("notes").isEmpty ? nil : value("notes"),
            links: links,
            equipment: value("equipment").isEmpty ? nil : value("equipment"),
            muscles: LooseParse.list(value("muscles")).map { $0.lowercased() },
            imageURL: value("image_url").isEmpty ? nil : value("image_url")
        )
    }

    /// A v1 file: every row of a workout goes into one list of blocks, as since v1.
    static func parseV1(_ rows: [(line: Int, fields: [String])], columns: [String: Int], decimalCommaFile: Bool,
                        defaultProgramName: String) -> CSVImportResult {
        var warnings: [CSVWarning] = []

        // Program name -> builder
        final class WorkoutBuilder {
            var name: String
            var subtitle = ""
            var kind: WorkoutKind = .gym
            var kindSet = false
            var notes = ""
            var order: Int
            var schedule: [Int] = []
            var minutes: Int?
            var tags: [String] = []
            let target = TargetBuilder()
            init(name: String, order: Int) {
                self.name = name
                self.order = order
            }
        }
        final class ProgramBuilder {
            var name: String
            var notes = ""
            var color: String?
            var workouts: [WorkoutBuilder] = []
            init(name: String) { self.name = name }
            func workout(named name: String) -> WorkoutBuilder {
                if let existing = workouts.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                    return existing
                }
                let w = WorkoutBuilder(name: name, order: workouts.count + 1)
                workouts.append(w)
                return w
            }
        }

        var programs: [ProgramBuilder] = []
        func program(named name: String) -> ProgramBuilder {
            if let existing = programs.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return existing }
            let p = ProgramBuilder(name: name)
            programs.append(p)
            return p
        }

        var lastProgramName = defaultProgramName
        var lastWorkoutName = "Workout"
        var dataRowCount = 0

        for row in rows {
            func value(_ key: String) -> String {
                guard let index = columns[key], index < row.fields.count else { return "" }
                return row.fields[index].trimmingCharacters(in: .whitespacesAndNewlines)
            }
            dataRowCount += 1

            let programName = value("program").isEmpty ? lastProgramName : value("program")
            lastProgramName = programName
            let workoutName = value("workout").isEmpty ? lastWorkoutName : value("workout")
            lastWorkoutName = workoutName

            let p = program(named: programName)
            if !value("program_notes").isEmpty { p.notes = value("program_notes") }
            if !value("program_color").isEmpty { p.color = value("program_color") }

            let w = p.workout(named: workoutName)
            if !value("workout_subtitle").isEmpty { w.subtitle = value("workout_subtitle") }
            if !value("workout_type").isEmpty, !w.kindSet {
                w.kind = WorkoutKind(value("workout_type"))
                w.kindSet = true
            }
            if !value("workout_notes").isEmpty { w.notes = value("workout_notes") }
            if let order = Int(value("workout_order")) { w.order = order }
            if !value("schedule").isEmpty { w.schedule = weekdays(from: value("schedule")) }
            if let minutes = Int(value("estimated_minutes")) { w.minutes = minutes }
            if !value("tags").isEmpty {
                for tag in LooseParse.list(value("tags")) where !w.tags.contains(tag) { w.tags.append(tag) }
            }

            let exerciseName = value("exercise")
            guard !exerciseName.isEmpty else { continue }
            let defaultKind = w.kindSet ? w.kind : WorkoutKind(value("workout_type").isEmpty ? "gym" : value("workout_type"))
            let item = exerciseItem(name: exerciseName, line: row.line, value: value, defaultKind: defaultKind,
                                    decimalCommaFile: decimalCommaFile, warnings: &warnings)
            w.target.add(item, line: row.line, value: value)
        }

        var result: [ImportedProgram] = []
        for p in programs {
            var workouts: [ImportedWorkout] = []
            for w in p.workouts.sorted(by: { $0.order < $1.order }) {
                let content = WorkoutContent(blocks: w.target.finish(warnings: &warnings))
                if content.isEmpty {
                    warnings.append(CSVWarning(line: 0, message: "Workout “\(w.name)” has no exercises."))
                }
                workouts.append(ImportedWorkout(
                    name: w.name, subtitle: w.subtitle, kind: w.kind, notes: w.notes, order: w.order,
                    scheduleDays: w.schedule, estimatedMinutes: w.minutes, tags: w.tags, content: content
                ))
            }
            result.append(ImportedProgram(name: p.name, notes: p.notes, colorHex: p.color, workouts: workouts))
        }
        return CSVImportResult(programs: result, warnings: warnings, rowCount: dataRowCount)
    }

    // MARK: Export

    /// The full header in its documented order: the 29 columns of v1, 7 more read since v1, and the
    /// v2 columns at the end.
    public static let exportHeader = [
        "program", "workout", "workout_subtitle", "workout_type", "workout_order", "schedule", "section", "group",
        "group_style", "rounds", "rest_after_round", "exercise", "exercise_type", "sets", "reps", "weight", "unit", "load",
        "duration", "distance", "rest", "tempo", "rpe", "per_side", "set_type", "notes", "tutorial_url", "muscles", "equipment",
        "program_notes", "program_color", "workout_notes", "tags", "exercise_id", "mode", "image_url",
        "program_key", "program_start", "program_weeks", "program_end", "workout_key", "week", "week_kind", "week_label",
        "variant", "variant_title", "training_part", "role", "cardio_phase", "zone", "hr_guide", "recovery_placement", "rir",
    ]

    public struct ExportWorkout: Sendable {
        public var name: String
        public var subtitle: String
        public var kind: WorkoutKind
        public var order: Int
        public var scheduleDays: [Int]
        public var notes: String
        public var tags: [String]
        public var content: WorkoutContent
        /// `workout_key`: the key the program plan maps to this template, else the template's id
        /// (empty: none).
        public var key: String
        public init(name: String, subtitle: String, kind: WorkoutKind, order: Int, scheduleDays: [Int], notes: String,
                    tags: [String] = [], content: WorkoutContent, key: String = "") {
            self.name = name
            self.subtitle = subtitle
            self.kind = kind
            self.order = order
            self.scheduleDays = scheduleDays
            self.notes = notes
            self.tags = tags
            self.content = content
            self.key = key
        }
    }

    public struct ExportProgram: Sendable {
        public var name: String
        public var notes: String
        public var color: String?
        /// `program_key`: the plan's key, else the program's id (nil: none, e.g. one shared template).
        public var key: String?
        /// Start, weeks, special weeks and the intensity guide (nil: no plan rows or zone rows).
        public var plan: ProgramPlan?
        public var workouts: [ExportWorkout]
        public init(name: String, notes: String = "", color: String? = nil, key: String? = nil, plan: ProgramPlan? = nil,
                    workouts: [ExportWorkout]) {
            self.name = name
            self.notes = notes
            self.color = color
            self.key = key
            self.plan = plan
            self.workouts = workouts
        }
    }

    /// A program as CSV that imports back the same: exercises, sets (warm-ups and drop sets as their
    /// own rows), groups with rounds, tags, pictures, the program's notes and color.
    public static func export(programName: String, workouts: [ExportWorkout], unit: WeightUnit = .kg,
                              programNotes: String = "", programColor: String? = nil) -> String {
        export(ExportProgram(name: programName, notes: programNotes, color: programColor, workouts: workouts), unit: unit)
    }

    /// A program as a George program CSV v2 that imports back the same (and updates the program it
    /// came from): the program's values on its first row, plan rows for the special weeks, zone rows,
    /// then per workout its base rows, a group of rows per week version (with a week-note row for its
    /// title and note) and per alternative. Times are whole seconds; phases rest 0.
    public static func export(_ program: ExportProgram, unit: WeightUnit = .kg) -> String {
        let dayNames = ["", "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        var rows: [[String]] = [exportHeader]
        // The program's own values go on its first row, whatever that row is (a plain program then
        // has no row without an exercise, which an older George would take for a workout).
        var programValues: [String: String]? = [
            "program_key": program.key ?? "",
            "program_start": program.plan?.start ?? "",
            "program_weeks": program.plan?.weekCount.map(String.init) ?? "",
            "program_end": program.plan?.end ?? "",
            "program_notes": program.notes,
            "program_color": program.color ?? "",
        ]
        func emit(_ cells: [String: String]) {
            var cells = cells
            cells["program"] = program.name
            if let values = programValues {
                cells.merge(values) { own, _ in own }
                programValues = nil
            }
            rows.append(exportHeader.map { cells[$0] ?? "" })
        }

        for week in program.plan?.specialWeeks.sorted(by: { $0.week < $1.week }) ?? [] {
            emit(["week": String(week.week), "week_kind": week.kind.rawValue, "week_label": week.label ?? ""])
        }
        for zone in program.plan?.zones ?? [] {
            emit(["cardio_phase": zone.kind.csvValue, "zone": zone.zone ?? "", "rpe": rangeText(zone.rpe),
                  "hr_guide": rangeText(zone.heartRate)])
        }

        for workout in program.workouts {
            var groupLetter = 0
            let schedule = workout.scheduleDays.compactMap { (1...7).contains($0) ? dayNames[$0] : nil }.joined(separator: ";")
            var first = true
            func emitRows(of blocks: [WorkoutBlock], version: [String: String]) {
                for block in blocks {
                    var groupLabel = ""
                    if block.items.count > 1 || block.style.isGrouped {
                        let scalar = UnicodeScalar(65 + (groupLetter % 26)) ?? "A"
                        groupLabel = String(Character(scalar))
                        groupLetter += 1
                    }
                    for item in block.items {
                        // Split runs of identical set kinds into separate rows – and, for an exercise,
                        // runs of one band, RPE and RIR (those cells hold one value) and runs where the
                        // same optional targets are set (a list can't hold a gap: "20//25" reads back as
                        // 20/25, shifting 25 to the second set). Only the targets an import reads as
                        // optional count: an empty reps, time or distance cell of its mode reads back as
                        // the default (10, 30 s, 400 m), so a set without it stays with its neighbours and
                        // takes theirs. The rows merge back into one exercise on import.
                        func sameFields(_ lhs: WorkoutSet, _ rhs: WorkoutSet) -> Bool {
                            let weight = (lhs.targetWeight == nil) == (rhs.targetWeight == nil)
                            let seconds = (lhs.targetSeconds == nil) == (rhs.targetSeconds == nil)
                            switch item.mode {
                            case .reps: return weight && seconds
                            case .time: return weight && (lhs.targetReps ?? "").isEmpty == (rhs.targetReps ?? "").isEmpty
                            case .distance: return seconds
                            }
                        }
                        var runs: [[WorkoutSet]] = []
                        for set in item.sets {
                            if let last = runs.last?.last, last.kind == set.kind,
                               item.phase != nil || (last.targetLoad == set.targetLoad && last.targetRPE == set.targetRPE
                                                     && last.targetRIR == set.targetRIR && sameFields(last, set)) {
                                runs[runs.count - 1].append(set)
                            } else {
                                runs.append([set])
                            }
                        }
                        if runs.isEmpty { runs = [[]] }
                        for run in runs {
                            // Numbers are listed with "/" so "60/5" can never read back as 60.5.
                            func joined(_ values: [String], separator: String = ",") -> String {
                                let nonEmpty = values.filter { !$0.isEmpty }
                                guard !nonEmpty.isEmpty else { return "" }
                                if Set(values).count == 1 { return values[0] }
                                return values.joined(separator: separator)
                            }
                            let weights = joined(run.map { $0.targetWeight.map { Format.number(unit.fromKilograms($0)) } ?? "" }, separator: "/")
                            var cells = version
                            cells["workout"] = workout.name
                            cells["section"] = block.section ?? ""
                            if !groupLabel.isEmpty {
                                cells["group"] = groupLabel
                                cells["group_style"] = block.style.rawValue
                                cells["rounds"] = block.rounds.map(String.init) ?? ""
                                cells["rest_after_round"] = block.restAfterRoundSeconds.map(String.init) ?? ""
                                cells["recovery_placement"] = csvValue(block.roundRest)
                            }
                            cells["exercise"] = item.name
                            cells["exercise_id"] = item.exerciseID ?? ""
                            cells["exercise_type"] = item.kind?.rawValue ?? ""
                            cells["mode"] = item.mode.rawValue
                            cells["sets"] = String(run.count)
                            cells["reps"] = joined(run.map { $0.targetReps ?? "" })
                            cells["weight"] = weights
                            cells["unit"] = weights.isEmpty ? "" : unit.rawValue
                            cells["load"] = run.first?.targetLoad ?? ""
                            cells["duration"] = joined(run.map { $0.targetSeconds.map(String.init) ?? "" }, separator: "/")
                            cells["distance"] = joined(run.map { $0.targetMeters.map { Format.number($0) } ?? "" }, separator: "/")
                            cells["rest"] = item.restSeconds.map(String.init) ?? ""
                            cells["tempo"] = item.tempo ?? ""
                            if let phase = item.phase {
                                cells["rpe"] = rangeText(phase.rpe)
                                cells["cardio_phase"] = phase.kind.csvValue
                                cells["zone"] = phase.zone ?? ""
                                cells["hr_guide"] = rangeText(phase.heartRate)
                            } else {
                                cells["rpe"] = run.first?.targetRPE.map { Format.number($0) } ?? ""
                            }
                            cells["per_side"] = item.perSide ? "yes" : ""
                            if let kind = run.first?.kind, kind != .working { cells["set_type"] = kind.rawValue }
                            cells["notes"] = item.notes ?? ""
                            cells["tutorial_url"] = item.links.joined(separator: " ")
                            cells["image_url"] = item.imageURL ?? ""
                            cells["muscles"] = item.muscles.joined(separator: ";")
                            cells["equipment"] = item.equipment ?? ""
                            cells["training_part"] = block.part?.rawValue ?? ""
                            cells["role"] = csvValue(block.role)
                            cells["rir"] = run.first?.targetRIR ?? ""
                            if first {
                                cells["workout_subtitle"] = workout.subtitle
                                cells["workout_type"] = workout.kind.rawValue
                                cells["workout_order"] = String(workout.order)
                                cells["schedule"] = schedule
                                cells["workout_notes"] = workout.notes
                                cells["tags"] = workout.tags.joined(separator: ";")
                                cells["workout_key"] = workout.key
                                first = false
                            }
                            emit(cells)
                        }
                    }
                }
            }

            emitRows(of: workout.content.blocks, version: [:])
            // A version without blocks has nothing to write (and a note row needs rows of its weeks).
            for variant in workout.content.plan?.variants ?? [] where !variant.blocks.isEmpty {
                let week = variant.weeks.isEmpty ? "" : Format.weekSpec(variant.weeks)
                var version = ["week": week]
                if let alternative = variant.alternativeID {
                    version["variant"] = alternative
                    version["variant_title"] = variant.title ?? ""
                }
                emitRows(of: variant.blocks, version: version)
                let title = variant.title ?? ""
                let note = variant.note ?? ""
                let needsNoteRow = variant.alternativeID == nil ? !(title.isEmpty && note.isEmpty) : !note.isEmpty
                if needsNoteRow {
                    var cells = version
                    cells["workout"] = workout.name
                    cells["variant_title"] = title
                    cells["notes"] = note
                    emit(cells)
                }
            }
        }
        return v2Marker + "\n" + CSVReader.write(rows: rows)
    }

    /// "7-8", "7" (a dash a spreadsheet keeps as text); empty for nil.
    static func rangeText(_ range: IntensityRange?) -> String {
        guard let range else { return "" }
        return range.low == range.high ? Format.number(range.low) : "\(Format.number(range.low))-\(Format.number(range.high))"
    }

    static func csvValue(_ placement: RoundRestPlacement?) -> String {
        switch placement {
        case .afterEachRound?: return "after_each_round"
        case .betweenRounds?: return "between_rounds"
        case nil: return ""
        }
    }

    /// The CSV spelling of a block's role; empty for main.
    static func csvValue(_ role: BlockRole?) -> String {
        switch role {
        case .warmUp?: return "warm_up"
        case .coolDown?: return "cool_down"
        case .main?, nil: return ""
        }
    }

    // MARK: Session log export

    public struct LogSession: Sendable {
        public var date: Date
        public var title: String
        public var program: String
        public var kind: WorkoutKind
        public var durationSeconds: Double
        public var status: String
        public var content: WorkoutContent
        /// When it started (nil: only the day is known).
        public var startedAt: Date?
        /// 1–10, 0 = not rated.
        public var effort: Int
        /// George's estimate (MET × body weight × time); measured values stay on the device.
        public var energyKcal: Double
        public var notes: String
        public init(date: Date, title: String, program: String, kind: WorkoutKind, durationSeconds: Double, status: String, content: WorkoutContent,
                    startedAt: Date? = nil, effort: Int = 0, energyKcal: Double = 0, notes: String = "") {
            self.date = date
            self.title = title
            self.program = program
            self.kind = kind
            self.durationSeconds = durationSeconds
            self.status = status
            self.content = content
            self.startedAt = startedAt
            self.effort = effort
            self.energyKcal = energyKcal
            self.notes = notes
        }
    }

    public static let logHeader = [
        "date", "session", "program", "type", "duration_min", "status", "exercise", "set", "set_type", "done", "reps", "weight", "unit",
        "duration", "distance", "rpe", "target_reps", "target_weight", "started_at", "effort", "kcal", "notes",
        "part", "phase", "outcome", "rir", "stage_week",
    ]

    /// One row per set — handy for spreadsheets or another AI to analyse progress. A session without
    /// sets (tennis, a run logged as an activity) gets one row of its own. Dates are local days in
    /// `timeZone` (the day you trained, not the UTC day); session columns repeat on every row. The last
    /// columns tell a workout's parts apart: a cardio part reads as its phases with their outcome
    /// (done, stopped, skipped) and seconds, and a plan session names the week it trained.
    public static func exportLog(_ sessions: [LogSession], unit: WeightUnit = .kg, timeZone: TimeZone = .current) -> String {
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.calendar = Calendar(identifier: .gregorian)
        day.timeZone = timeZone
        day.dateFormat = "yyyy-MM-dd"
        let dayAndTime = DateFormatter()
        dayAndTime.locale = Locale(identifier: "en_US_POSIX")
        dayAndTime.calendar = Calendar(identifier: .gregorian)
        dayAndTime.timeZone = timeZone
        dayAndTime.dateFormat = "yyyy-MM-dd'T'HH:mm"
        var rows: [[String]] = [logHeader]
        for session in sessions.sorted(by: { $0.date < $1.date }) {
            let sessionColumns: [String] = [
                day.string(from: session.date),
                session.title,
                session.program,
                session.kind.rawValue,
                String(Int((session.durationSeconds / 60).rounded())),
                session.status,
            ]
            let trailingColumns: [String] = [
                session.startedAt.map { dayAndTime.string(from: $0) } ?? "",
                session.effort > 0 ? String(session.effort) : "",
                session.energyKcal > 0 ? String(Int(session.energyKcal.rounded())) : "",
                session.notes,
            ]
            let content = session.content
            let stage = content.origin?.selection.stage.map(String.init) ?? ""
            if content.allItems.allSatisfy({ $0.sets.isEmpty }) {
                rows.append(sessionColumns + Array(repeating: "", count: 12) + trailingColumns + ["", "", "", "", stage])
                continue
            }
            for (blockIndex, block) in content.blocks.enumerated() {
                let part = content.hasParts ? (content.part(ofBlock: blockIndex)?.rawValue ?? "") : ""
                for item in block.items {
                    for (index, set) in item.sets.enumerated() {
                        let setColumns: [String] = [
                            item.name,
                            String(index + 1),
                            set.kind.rawValue,
                            set.isDone ? "yes" : "no",
                            set.reps.map(String.init) ?? "",
                            set.weight.map { Format.number(unit.fromKilograms($0)) } ?? "",
                            unit.rawValue,
                            set.seconds.map(String.init) ?? "",
                            set.meters.map { Format.number($0) } ?? "",
                            set.rpe.map { Format.number($0) } ?? "",
                            set.targetReps ?? "",
                            set.targetWeight.map { Format.number(unit.fromKilograms($0)) } ?? "",
                        ]
                        let outcome = set.isDone ? "done" : (set.outcome?.rawValue ?? "")
                        let partColumns = [part, item.phase?.kind.csvValue ?? "", outcome, set.rir.map(String.init) ?? "", stage]
                        rows.append(sessionColumns + setColumns + trailingColumns + partColumns)
                    }
                }
            }
        }
        return CSVReader.write(rows: rows)
    }
}

// MARK: - Program notes on import

public extension ProgramCSV {
    /// What happens to a program's notes when an import brings notes for it.
    enum NotesChange: Equatable, Sendable {
        /// Nothing changes (no notes in the file, or yours already hold them).
        case unchanged
        /// The program had no notes: they are set.
        case set
        /// Asked to replace (`replace`): the imported notes replace yours.
        case replace
        /// Yours stay; the imported ones are added below them.
        case append
    }

    static func notesChange(existing: String, imported: String, replace: Bool) -> NotesChange {
        let incoming = imported.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = existing.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !incoming.isEmpty, incoming != current else { return .unchanged }
        if current.isEmpty { return .set }
        if replace { return .replace }
        // A file exported from this program and imported again: its notes are already there.
        return current.contains(incoming) ? .unchanged : .append
    }

    /// The program's notes after an import: replaced only when asked (`replace`), otherwise the
    /// imported notes go below yours under "— Imported <date> —".
    static func mergedNotes(existing: String, imported: String, replace: Bool, dateText: String) -> String {
        let incoming = imported.trimmingCharacters(in: .whitespacesAndNewlines)
        switch notesChange(existing: existing, imported: imported, replace: replace) {
        case .unchanged: return existing
        case .set, .replace: return incoming
        case .append:
            let current = existing.trimmingCharacters(in: .whitespacesAndNewlines)
            return current + "\n\n— Imported \(dateText) —\n" + incoming
        }
    }
}

// MARK: - Rounds

public extension WorkoutContent {
    /// Gives a superset/circuit `rounds` rounds (the CSV import's `rounds` column, the editor's
    /// Rounds menu). Only round-starting sets count and are added or removed: warm-ups (the lead-in)
    /// and drop sets (they follow their set) stay; sets already done are never removed (see
    /// `WorkoutBlock.matchRounds`). Returns, per exercise, how many open sets were taken out.
    @discardableResult
    mutating func setRounds(blockID: UUID, to rounds: Int) -> [UUID: Int] {
        guard let b = blocks.firstIndex(where: { $0.id == blockID }) else { return [:] }
        let target = max(1, rounds)
        let before = blocks[b].items
        blocks[b].matchRounds(to: target)
        blocks[b].rounds = target
        var removed: [UUID: Int] = [:]
        for item in before {
            let kept = Set(blocks[b].items.first { $0.id == item.id }?.sets.map(\.id) ?? [])
            let gone = item.sets.filter { !kept.contains($0.id) && $0.kind != .drop }.count
            if gone > 0 { removed[item.id] = gone }
        }
        return removed
    }
}
