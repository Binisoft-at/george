import Foundation

// George program CSV v2 (docs/CSV_FORMAT.md): v1 plus optional columns for multi-week plans, workout
// parts, cardio phases and RIR. Every v1 column keeps its meaning; the rows of a workout are routed
// into its base, its week groups and its alternatives, and each of them is built with the v1 rules.
// Nothing is guessed from names, sections or notes: weeks, parts, roles and phases come from their
// own columns. Problems that would make a wrong plan are errors (the import is refused); the rest are
// warnings.

extension ProgramCSV {
    /// Where a row's blocks go: the base (no week, no variant), a week group (its weeks) or a group
    /// of an alternative (its id; nil weeks = every week).
    struct TargetKey: Hashable {
        var variant: String?
        var weeks: [Int]?
    }

    final class V2Target {
        let key: TargetKey
        /// The first row of the group (for messages).
        let line: Int
        let builder = TargetBuilder()
        var title: String?
        var note: String?
        /// The lines of its rows by slot (`training_part`, `role`), for messages about a whole slot.
        var slotLines: [BlockSlot: [Int]] = [:]

        init(key: TargetKey, line: Int) {
            self.key = key
            self.line = line
        }
    }

    final class V2Workout {
        let name: String
        var subtitle = ""
        var kind: WorkoutKind = .gym
        var kindSet = false
        var notes = ""
        var order: Int
        var schedule: [Int] = []
        var minutes: Int?
        var tags: [String] = []
        var key: (value: String, line: Int)?
        var targets: [TargetKey: V2Target] = [:]
        var targetOrder: [TargetKey] = []
        /// First exercise row with and without `training_part` (a workout uses parts on every row or none).
        var lineWithPart: Int?
        var lineWithoutPart: Int?
        /// Alternative id -> title (the first one written).
        var alternativeTitles: [String: String] = [:]

        init(name: String, order: Int) {
            self.name = name
            self.order = order
        }

        func target(_ key: TargetKey, line: Int) -> V2Target {
            if let existing = targets[key] { return existing }
            let target = V2Target(key: key, line: line)
            targets[key] = target
            targetOrder.append(key)
            return target
        }
    }

    final class V2Program {
        let name: String
        /// Program-level values with the line they were first written on.
        var values: [String: (value: String, line: Int)] = [:]
        var specialWeeks: [(week: PlanWeek, line: Int)] = []
        var zones: [(guide: ZoneGuide, line: Int)] = []
        var workouts: [V2Workout] = []
        /// Every row's weeks, checked against `program_weeks` once all rows are read.
        var weekRows: [(line: Int, weeks: [Int])] = []
        var noteRows: [(line: Int, workout: String, key: TargetKey, title: String, note: String)] = []

        init(name: String) { self.name = name }

        func workout(named name: String) -> V2Workout {
            if let existing = workouts.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return existing }
            let w = V2Workout(name: name, order: workouts.count + 1)
            workouts.append(w)
            return w
        }

        var weekCount: Int? { values["program_weeks"].flatMap { Int($0.value) } }
    }

    /// Reads the data rows of a v2 file.
    struct V2Reader {
        let columns: [String: Int]
        let headerCount: Int
        let decimalCommaFile: Bool
        let defaultProgramName: String

        /// Longest `program_key` / `workout_key`, `variant` id and `zone` label.
        static let maxKeyLength = 64
        static let maxVariantLength = 32
        static let maxZoneLength = 12

        func read(_ rows: [(line: Int, fields: [String])]) -> CSVImportResult {
            var warnings: [CSVWarning] = []
            var errors: [CSVWarning] = []
            func warn(_ line: Int, _ message: String) { warnings.append(CSVWarning(line: line, message: message)) }
            func fail(_ line: Int, _ message: String) { errors.append(CSVWarning(line: line, message: message)) }

            var programs: [V2Program] = []
            func program(named name: String) -> V2Program {
                if let existing = programs.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return existing }
                let p = V2Program(name: name)
                programs.append(p)
                return p
            }
            var lastProgramName = defaultProgramName
            var lastWorkoutName = "Workout"

            for row in rows {
                func value(_ key: String) -> String {
                    guard let index = columns[key], index < row.fields.count else { return "" }
                    return row.fields[index].trimmingCharacters(in: .whitespacesAndNewlines)
                }
                let line = row.line
                // A comma that should have been quoted shifts every later cell: nothing of the row is used.
                if let last = row.fields.lastIndex(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
                   last >= headerCount {
                    fail(line, "\(last + 1) cells, the header has \(headerCount) – a comma inside a cell needs quotes")
                    continue
                }

                let programName = value("program").isEmpty ? lastProgramName : value("program")
                lastProgramName = programName
                let p = program(named: programName)
                readProgramValues(of: p, line: line, value: value, fail: fail)

                let exercise = value("exercise")
                let workoutCell = value("workout")
                let weekCell = value("week")
                let hasWeekKind = !value("week_kind").isEmpty || !value("week_label").isEmpty

                // Plan row: a special week of the program.
                if exercise.isEmpty && workoutCell.isEmpty && hasWeekKind {
                    readPlanRow(of: p, line: line, value: value, fail: fail)
                    continue
                }
                // Zone row: the intensity guide of one phase kind.
                if exercise.isEmpty && workoutCell.isEmpty && !value("cardio_phase").isEmpty && weekCell.isEmpty {
                    readZoneRow(of: p, line: line, value: value, warn: warn, fail: fail)
                    continue
                }
                let isNoteRow = exercise.isEmpty && !hasWeekKind && (!weekCell.isEmpty || !value("variant").isEmpty)
                    && (!value("variant_title").isEmpty || !value("notes").isEmpty)
                // Program row: program values only (a phase with a week is no zone row: said, not lost silently).
                if exercise.isEmpty && workoutCell.isEmpty && !isNoteRow {
                    if !value("cardio_phase").isEmpty { warn(line, Self.loneCardioPhase) }
                    continue
                }

                let workoutName = workoutCell.isEmpty ? lastWorkoutName : workoutCell
                lastWorkoutName = workoutName
                let w = p.workout(named: workoutName)
                readWorkoutValues(of: w, in: p, line: line, value: value, warn: warn, fail: fail)

                if isNoteRow {
                    // Week-note row: title and note of the workout's version with exactly these weeks.
                    var weeks: [Int]?
                    if !weekCell.isEmpty {
                        guard let parsed = LooseParse.weeks(weekCell) else {
                            fail(line, Self.weekMessage(weekCell))
                            continue
                        }
                        weeks = parsed
                        p.weekRows.append((line, parsed))
                    }
                    guard let variant = readVariant(value("variant"), line: line, fail: fail) else { continue }
                    p.noteRows.append((line, w.name, TargetKey(variant: variant, weeks: weeks), value("variant_title"), value("notes")))
                    continue
                }
                // Plan and zone values on a workout or exercise row would be lost silently.
                if hasWeekKind {
                    warn(line, "week_kind and week_label are read only on plan rows (workout and exercise empty) – left out")
                }
                guard !exercise.isEmpty else {
                    if !value("cardio_phase").isEmpty { warn(line, Self.loneCardioPhase) }
                    continue
                }
                readExerciseRow(exercise, of: w, in: p, line: line, value: value, warn: warn, fail: fail)
            }

            var result: [ImportedProgram] = []
            for p in programs {
                result.append(finish(p, warn: warn, fail: fail))
            }
            return CSVImportResult(programs: result, warnings: Self.unique(warnings), rowCount: rows.count,
                                   errors: Self.unique(errors), isV2: true)
        }

        // MARK: Rows

        /// `program_key/start/weeks/end`, notes and color: on any row of the program; two different
        /// values are an error.
        private func readProgramValues(of p: V2Program, line: Int, value: (String) -> String,
                                       fail: (Int, String) -> Void) {
            for column in ["program_key", "program_start", "program_weeks", "program_end", "program_notes", "program_color"] {
                let raw = value(column)
                guard !raw.isEmpty else { continue }
                var normalized = raw
                switch column {
                case "program_key":
                    guard raw.count <= Self.maxKeyLength else {
                        fail(line, "program_key is longer than \(Self.maxKeyLength) characters")
                        continue
                    }
                case "program_start", "program_end":
                    guard let day = LooseParse.day(raw) else {
                        fail(line, "\(column) “\(raw)” is not a date – write 2027-03-01 or 01.03.2027")
                        continue
                    }
                    normalized = day
                case "program_weeks":
                    guard let weeks = Int(raw), (1...52).contains(weeks) else {
                        fail(line, "program_weeks “\(raw)” – write a number of weeks from 1 to 52")
                        continue
                    }
                    normalized = String(weeks)
                default:
                    break
                }
                if let first = p.values[column] {
                    if first.value != normalized {
                        fail(line, "\(column) is \(first.value) on line \(first.line) and \(normalized) on line \(line)")
                    }
                } else {
                    p.values[column] = (normalized, line)
                }
            }
        }

        private func readPlanRow(of p: V2Program, line: Int, value: (String) -> String, fail: (Int, String) -> Void) {
            guard let weeks = LooseParse.weeks(value("week")), weeks.count == 1 else {
                fail(line, "A plan row (week_kind, week_label) needs one week, e.g. 7")
                return
            }
            let kindCell = value("week_kind")
            var kind = WeekKind.normal
            if !kindCell.isEmpty {
                guard let parsed = WeekKind(rawValue: kindCell.lowercased()) else {
                    fail(line, "week_kind “\(kindCell)” – use normal, deload or test")
                    return
                }
                kind = parsed
            }
            if let other = p.specialWeeks.first(where: { $0.week.week == weeks[0] }) {
                fail(line, "Week \(weeks[0]) has two plan rows: lines \(other.line) and \(line)")
                return
            }
            let label = value("week_label")
            p.specialWeeks.append((PlanWeek(week: weeks[0], kind: kind, label: label.isEmpty ? nil : label), line))
            p.weekRows.append((line, weeks))
        }

        private func readZoneRow(of p: V2Program, line: Int, value: (String) -> String,
                                 warn: (Int, String) -> Void, fail: (Int, String) -> Void) {
            guard let kind = readPhaseKind(value("cardio_phase"), line: line, fail: fail) else { return }
            if let other = p.zones.first(where: { $0.guide.kind == kind }) {
                fail(line, "Two zone rows for \(kind.csvValue): lines \(other.line) and \(line)")
                return
            }
            let guide = ZoneGuide(kind: kind, zone: readZone(value("zone"), line: line, warn: warn),
                                  rpe: readRange(value("rpe"), column: "RPE", for: kind.displayName, line: line, warn: warn),
                                  heartRate: readRange(value("hr_guide"), column: "hr_guide", for: kind.displayName, line: line, warn: warn))
            p.zones.append((guide, line))
        }

        /// Workout values (v1: every row may set them) and `workout_key`.
        private func readWorkoutValues(of w: V2Workout, in p: V2Program, line: Int, value: (String) -> String,
                                       warn: (Int, String) -> Void, fail: (Int, String) -> Void) {
            if !value("workout_subtitle").isEmpty { w.subtitle = value("workout_subtitle") }
            if !value("workout_type").isEmpty, !w.kindSet {
                w.kind = WorkoutKind(value("workout_type"))
                w.kindSet = true
            }
            if !value("workout_notes").isEmpty { w.notes = value("workout_notes") }
            let order = value("workout_order")
            if let number = Int(order) {
                w.order = number
            } else if !order.isEmpty {
                warn(line, "Couldn't read workout_order “\(order)” for \(w.name).")
            }
            if !value("schedule").isEmpty { w.schedule = ProgramCSV.weekdays(from: value("schedule")) }
            if let minutes = Int(value("estimated_minutes")) { w.minutes = minutes }
            if !value("tags").isEmpty {
                for tag in LooseParse.list(value("tags")) where !w.tags.contains(tag) { w.tags.append(tag) }
            }
            let key = value("workout_key")
            guard !key.isEmpty else { return }
            guard key.count <= Self.maxKeyLength else {
                fail(line, "workout_key is longer than \(Self.maxKeyLength) characters")
                return
            }
            if let current = w.key {
                if current.value != key {
                    fail(line, "\(w.name) has two workout keys: “\(current.value)” on line \(current.line) and “\(key)” on line \(line)")
                }
                return
            }
            if let other = p.workouts.first(where: { $0 !== w && $0.key?.value == key }) {
                fail(line, "workout_key “\(key)” is on \(other.name) (line \(other.key?.line ?? 0)) and on \(w.name) (line \(line))")
                return
            }
            w.key = (key, line)
        }

        private func readExerciseRow(_ name: String, of w: V2Workout, in p: V2Program, line: Int, value: (String) -> String,
                                     warn: (Int, String) -> Void, fail: (Int, String) -> Void) {
            // Values that decide where the row goes: a wrong one is an error, and the row is left out.
            var part: WorkoutPart?
            let partCell = value("training_part")
            if !partCell.isEmpty {
                guard let parsed = WorkoutPart(rawValue: partCell.lowercased()) else {
                    fail(line, "training_part “\(partCell)” – use strength or cardio")
                    return
                }
                part = parsed
            }
            guard let role = readRole(value("role"), line: line, fail: fail) else { return }
            var phaseKind: PhaseKind?
            if !value("cardio_phase").isEmpty {
                guard let kind = readPhaseKind(value("cardio_phase"), line: line, fail: fail) else { return }
                phaseKind = kind
            }
            var weeks: [Int]?
            if !value("week").isEmpty {
                guard let parsed = LooseParse.weeks(value("week")) else {
                    fail(line, Self.weekMessage(value("week")))
                    return
                }
                weeks = parsed
                p.weekRows.append((line, parsed))
            }
            guard let variant = readVariant(value("variant"), line: line, fail: fail) else { return }
            var rir: RIRRange?
            let rirCell = value("rir")
            if !rirCell.isEmpty {
                guard let parsed = RIRRange(rirCell) else {
                    fail(line, "rir “\(rirCell)” – write a number from 0 to 10 or a range like 2-3")
                    return
                }
                rir = parsed
            }
            var placement: RoundRestPlacement?
            let placementCell = value("recovery_placement")
            if !placementCell.isEmpty {
                switch ProgramCSV.normalizeHeader(placementCell) {
                case "after_each_round": placement = .afterEachRound
                case "between_rounds": placement = .betweenRounds
                default:
                    fail(line, "recovery_placement “\(placementCell)” – use after_each_round or between_rounds")
                    return
                }
            }
            if part == nil {
                if w.lineWithoutPart == nil { w.lineWithoutPart = line }
            } else if w.lineWithPart == nil {
                w.lineWithPart = line
            }
            if let variant, !value("variant_title").isEmpty, w.alternativeTitles[variant] == nil {
                w.alternativeTitles[variant] = value("variant_title")
            }
            for column in ["rounds", "rest_after_round", "rest"] {
                let raw = value(column)
                let readable = column == "rounds" ? Int(raw) != nil : LooseParse.seconds(raw) != nil
                if !raw.isEmpty && !readable { warn(line, "Couldn't read \(column) “\(raw)” for \(name).") }
            }

            let defaultKind = w.kindSet ? w.kind : WorkoutKind(value("workout_type").isEmpty ? "gym" : value("workout_type"))
            var item: WorkoutItem
            var itemWarnings: [CSVWarning] = []
            if let phaseKind {
                // A cardio phase: timed, chains into the next one (rest 0), its intensity guide on the item.
                let mode = value("mode").lowercased()
                guard ["", "time", "timed", "duration"].contains(mode) else {
                    fail(line, "\(name) (\(phaseKind.csvValue)) has mode “\(value("mode"))” – a cardio phase is timed: leave mode empty")
                    return
                }
                guard let durations = Self.phaseDurations(value("duration")) else {
                    fail(line, value("duration").isEmpty
                         ? "\(name) (\(phaseKind.csvValue)) needs a duration, e.g. 4 min"
                         : "Couldn't read duration “\(value("duration"))” for \(name) (\(phaseKind.csvValue)) – write 4 min, 90 s or 4:00")
                    return
                }
                for seconds in Set(durations).sorted() where seconds < 60 {
                    warn(line, "\(phaseKind.displayName) is \(seconds) seconds – write \(seconds) min for minutes")
                }
                if (LooseParse.seconds(value("rest")) ?? 0) > 0 || (LooseParse.seconds(value("rest_after_round")) ?? 0) > 0 {
                    warn(line, "Rest on a cardio phase is left out: phases run back to back – add an active_recovery phase")
                }
                if !rirCell.isEmpty { warn(line, "rir is for strength exercises – left out for the \(phaseKind.csvValue) phase") }
                item = ProgramCSV.exerciseItem(name: name, line: line, value: value, defaultKind: .cardio,
                                               decimalCommaFile: decimalCommaFile, isPhase: true, warnings: &itemWarnings)
                item.kind = item.kind ?? .cardio
                item.restSeconds = 0
                item.phase = CardioPhase(kind: phaseKind, zone: readZone(value("zone"), line: line, warn: warn),
                                         rpe: readRange(value("rpe"), column: "RPE", for: name, line: line, warn: warn),
                                         heartRate: readRange(value("hr_guide"), column: "hr_guide", for: name, line: line, warn: warn))
            } else {
                item = ProgramCSV.exerciseItem(name: name, line: line, value: value, defaultKind: defaultKind,
                                               decimalCommaFile: decimalCommaFile, warnings: &itemWarnings)
                if let rir {
                    for s in item.sets.indices { item.sets[s].targetRIR = rir.normalized }
                }
                if !value("zone").isEmpty || !value("hr_guide").isEmpty {
                    warn(line, "zone and hr_guide are read only on cardio_phase rows – left out for \(name)")
                }
            }
            for warning in itemWarnings { warn(warning.line, warning.message) }

            let target = w.target(TargetKey(variant: variant, weeks: weeks), line: line)
            let slot = BlockSlot(part: part, role: role)
            target.slotLines[slot, default: []].append(line)
            let index = target.builder.add(item, line: line, value: value, slot: slot)
            if let placement {
                let id = target.builder.blocks[index].id
                if target.builder.placements[id] == nil {
                    target.builder.placements[id] = placement
                    target.builder.placementLines[id] = line
                }
            }
        }

        // MARK: Values

        private func readRole(_ raw: String, line: Int, fail: (Int, String) -> Void) -> BlockRole? {
            switch ProgramCSV.normalizeHeader(raw) {
            case "", "main": return .main
            case "warm_up", "warmup": return .warmUp
            case "cool_down", "cooldown": return .coolDown
            default:
                fail(line, "role “\(raw)” – use warm_up, main or cool_down")
                return nil
            }
        }

        private func readPhaseKind(_ raw: String, line: Int, fail: (Int, String) -> Void) -> PhaseKind? {
            guard let kind = PhaseKind(csv: raw) else {
                fail(line, "cardio_phase “\(raw)” – use warm_up, easy, zone2, tempo, hard, active_recovery or cool_down")
                return nil
            }
            return kind
        }

        /// `.some(nil)` for an empty cell, nil for an invalid id (reported).
        private func readVariant(_ raw: String, line: Int, fail: (Int, String) -> Void) -> String?? {
            guard !raw.isEmpty else { return .some(nil) }
            let id = raw.lowercased()
            let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789_-")
            guard id.count <= Self.maxVariantLength, id.unicodeScalars.allSatisfy(allowed.contains) else {
                fail(line, "variant “\(raw)” – use up to \(Self.maxVariantLength) letters, digits, - or _ (e.g. short)")
                return nil
            }
            // "w" and a digit name week versions ("w3").
            guard !(id.hasPrefix("w") && id.dropFirst().first?.isNumber == true) else {
                fail(line, "variant “\(raw)” looks like a week (w3) – use a name such as short or easy")
                return nil
            }
            return .some(id)
        }

        private func readZone(_ raw: String, line: Int, warn: (Int, String) -> Void) -> String? {
            guard !raw.isEmpty else { return nil }
            guard raw.count <= Self.maxZoneLength else {
                warn(line, "zone “\(raw)” is longer than \(Self.maxZoneLength) characters – shortened")
                return String(raw.prefix(Self.maxZoneLength))
            }
            return raw
        }

        /// An RPE or heart-rate range ("7-8", "120-135 bpm"); an unreadable one is left out with a warning.
        private func readRange(_ raw: String, column: String, for name: String, line: Int,
                               warn: (Int, String) -> Void) -> IntensityRange? {
            guard !raw.isEmpty else { return nil }
            let cleaned = raw.lowercased().replacingOccurrences(of: "bpm", with: "")
            guard let range = IntensityRange(parsing: cleaned), column != "RPE" || range.high <= 10 else {
                warn(line, "Couldn't read \(column) “\(raw)” for \(name).")
                return nil
            }
            return range
        }

        /// A phase's durations: one ("4 min", "2,5 min") or a per-set list ("4 min/3 min"); nil when
        /// empty or any part is unreadable.
        static func phaseDurations(_ raw: String) -> [Int]? {
            guard !raw.isEmpty else { return nil }
            if let seconds = LooseParse.seconds(raw) { return [seconds] }
            let parts = LooseParse.numberList(raw, decimalComma: true)
            let values = parts.compactMap { LooseParse.seconds($0) }
            return !values.isEmpty && values.count == parts.count ? values : nil
        }

        static let loneCardioPhase = "cardio_phase without an exercise is a zone row only when workout and week are empty – left out"

        static func weekMessage(_ raw: String) -> String {
            "week “\(raw)” – write 3, 3-6, 1/3 or 2-6/8-11"
        }

        /// Each message once (a row can't report the same problem twice).
        static func unique(_ messages: [CSVWarning]) -> [CSVWarning] {
            var seen = Set<CSVWarning>()
            return messages.filter { seen.insert($0).inserted }
        }

        // MARK: Building

        private func finish(_ p: V2Program, warn: (Int, String) -> Void, fail: (Int, String) -> Void) -> ImportedProgram {
            let weekCount = p.weekCount
            let start = p.values["program_start"]?.value
            // The end must not cut off the last week (the review days come after it).
            if let end = p.values["program_end"], let start, let weekCount,
               let lastDay = Self.day(start, plus: weekCount * 7 - 1), end.value < lastDay {
                fail(end.line, "program_end \(end.value) is before the end of week \(weekCount) (\(lastDay))")
            } else if let end = p.values["program_end"], let start, end.value < start {
                fail(end.line, "program_end \(end.value) is before program_start \(start)")
            }
            let limit = weekCount ?? 52
            for row in p.weekRows {
                if let week = row.weeks.first(where: { $0 > limit }) {
                    fail(row.line, "week \(week) is outside 1–\(limit)" + (weekCount == nil ? "" : " (program_weeks)"))
                }
            }
            // A file without program values (a shared workout) may go into a program that has a start:
            // the import planner says it when the program has none.
            let givesProgramValues = ["program_key", "program_weeks", "program_end"].contains { p.values[$0] != nil }
                || !p.specialWeeks.isEmpty || !p.zones.isEmpty
            if start == nil, givesProgramValues, let first = p.weekRows.map(\.line).min() {
                warn(first, ProgramCSV.noStartWarning(p.name))
            }
            for note in p.noteRows {
                guard let w = p.workouts.first(where: { $0.name == note.workout }), let target = w.targets[note.key] else {
                    let weeks = note.key.weeks.map { "week \(Format.weekSpec($0))" } ?? "every week"
                    let what = note.key.variant.map { "rows of the alternative “\($0)” for \(weeks)" } ?? "rows for \(weeks)"
                    fail(note.line, "\(note.workout) has no \(what) – a week note needs the week (and variant) of its rows")
                    continue
                }
                if target.title == nil, !note.title.isEmpty { target.title = note.title }
                if target.note == nil, !note.note.isEmpty { target.note = note.note }
                if let variant = note.key.variant, !note.title.isEmpty, w.alternativeTitles[variant] == nil {
                    w.alternativeTitles[variant] = note.title
                }
            }

            var workouts: [ImportedWorkout] = []
            for w in p.workouts.sorted(by: { $0.order < $1.order }) {
                workouts.append(build(w, weekCount: weekCount, warn: warn, fail: fail))
            }
            let key = p.values["program_key"]?.value
            var plan: ProgramPlan?
            // Only program values make a plan. A key George exported from an id identifies but makes no
            // plan (a plain program exported and imported again stays plain), and workout keys alone
            // (a shared workout) leave the program's calendar as it is.
            let isName = key.map { UUID(uuidString: $0) == nil } ?? false
            let hasPlanValues = isName || ["program_start", "program_weeks", "program_end"].contains { p.values[$0] != nil }
            if hasPlanValues || !p.specialWeeks.isEmpty || !p.zones.isEmpty {
                plan = ProgramPlan(key: key, start: start, weekCount: weekCount, end: p.values["program_end"]?.value,
                                   specialWeeks: p.specialWeeks.map(\.week).sorted { $0.week < $1.week },
                                   zones: p.zones.map(\.guide))
            }
            return ImportedProgram(name: p.name, notes: p.values["program_notes"]?.value ?? "", colorHex: p.values["program_color"]?.value,
                                   workouts: workouts, key: key, plan: plan)
        }

        /// A workout's content: the base blocks, a plan variant per week group and per group of an
        /// alternative, and for a slot that only week groups fill, a copy of its lowest week in the base.
        private func build(_ w: V2Workout, weekCount: Int?, warn: (Int, String) -> Void, fail: (Int, String) -> Void) -> ImportedWorkout {
            if let with = w.lineWithPart, let without = w.lineWithoutPart {
                fail(max(with, without), "\(w.name) mixes rows with and without training_part (line \(without) has none) – give every row of it a part")
            }
            var warnings: [CSVWarning] = []
            var finished: [TargetKey: [WorkoutBlock]] = [:]
            for key in w.targetOrder {
                finished[key] = w.targets[key]?.builder.finish(warnings: &warnings)
            }
            for warning in warnings { warn(warning.line, warning.message) }
            for key in w.targetOrder {
                guard let target = w.targets[key] else { continue }
                checkPlacements(of: target.builder, blocks: finished[key] ?? [], warn: warn)
            }

            let parts = w.lineWithPart != nil
            func slots(_ blocks: [WorkoutBlock]) -> [BlockSlot] {
                var result: [BlockSlot] = []
                for slot in blocks.map({ WorkoutContent.slot(of: $0, parts: parts) }) where !result.contains(slot) { result.append(slot) }
                return result
            }
            func slotText(_ slot: BlockSlot) -> String {
                slot.part == nil && slot.role == .main ? "" : " " + WorkoutContent.slotName(slot).lowercased()
            }

            // Week groups: one version per slot and week.
            let groups = w.targetOrder.compactMap { key -> V2Target? in
                key.variant == nil && key.weeks != nil ? w.targets[key] : nil
            }
            var owner: [BlockSlot: [Int: V2Target]] = [:]
            for group in groups {
                for slot in slots(finished[group.key] ?? []) {
                    for week in group.key.weeks ?? [] {
                        if let other = owner[slot]?[week] {
                            if other !== group {
                                fail(group.line, "Week \(week) of \(w.name)\(slotText(slot)) is in two week groups: lines \(other.line) and \(group.line)")
                            }
                            break
                        }
                        owner[slot, default: [:]][week] = group
                    }
                }
            }
            // Base rows of a slot that week groups fill in every week are never used – usually a file
            // that meant its groups to change single exercises. The lowest week written again as the
            // base (as George exports it) loses nothing and says nothing.
            let baseKey = TargetKey(variant: nil, weeks: nil)
            if let weekCount, let base = w.targets[baseKey] {
                let baseBlocks = finished[baseKey] ?? []
                func inSlot(_ slot: BlockSlot, _ blocks: [WorkoutBlock]) -> WorkoutContent {
                    WorkoutContent(blocks: blocks.filter { WorkoutContent.slot(of: $0, parts: parts) == slot })
                }
                for slot in slots(baseBlocks) {
                    guard let weeks = owner[slot], (1...weekCount).allSatisfy({ weeks[$0] != nil }),
                          let lines = base.slotLines[slot], let first = lines.min(), let last = lines.max() else { continue }
                    if let lowest = weeks[1], inSlot(slot, baseBlocks).sameForImport(as: inSlot(slot, finished[lowest.key] ?? [])) { continue }
                    let what = slotText(slot)
                    let rows = first == last ? "line \(first)" : "lines \(first)–\(last)"
                    let replaces = slot.part != nil && slot.role == .main ? "the whole part" : "all of them"
                    warn(first, "Base\(what) rows (\(rows)) of \(w.name) are never used: every week has its own\(what) rows – a week group replaces \(replaces)")
                }
            }
            // Alternatives: one group per slot and week; a group for every week is then the only one.
            let alternatives = w.targetOrder.compactMap(\.variant).reduce(into: [String]()) { ids, id in
                if !ids.contains(id) { ids.append(id) }
            }
            for alternative in alternatives {
                let mine = w.targetOrder.filter { $0.variant == alternative }.compactMap { w.targets[$0] }
                var seen: [BlockSlot: [V2Target]] = [:]
                var slotOrder: [BlockSlot] = []
                for group in mine {
                    for slot in slots(finished[group.key] ?? []) {
                        if seen[slot] == nil { slotOrder.append(slot) }
                        seen[slot, default: []].append(group)
                    }
                }
                for slot in slotOrder {
                    let list = seen[slot] ?? []
                    if let every = list.first(where: { $0.key.weeks == nil }), let other = list.first(where: { $0 !== every }) {
                        fail(max(every.line, other.line), "The alternative “\(alternative)” of \(w.name)\(slotText(slot)) has rows for every week (line \(every.line)) and for some weeks (line \(other.line)) – give all of its rows a week, or none")
                        continue
                    }
                    var byWeek: [Int: V2Target] = [:]
                    for group in list {
                        for week in group.key.weeks ?? [] {
                            if let other = byWeek[week] {
                                fail(group.line, "Week \(week) of \(w.name)\(slotText(slot)) is in two groups of the alternative “\(alternative)”: lines \(other.line) and \(group.line)")
                                break
                            }
                            byWeek[week] = group
                        }
                    }
                }
            }

            var base = finished[TargetKey(variant: nil, weeks: nil)] ?? []
            var variants: [PlanVariant] = []
            for key in w.targetOrder where key != TargetKey(variant: nil, weeks: nil) {
                guard let target = w.targets[key] else { continue }
                let blocks = finished[key] ?? []
                if let alternative = key.variant {
                    let id = key.weeks.map { alternative + "@w" + Format.weekSpec($0) } ?? alternative
                    variants.append(PlanVariant(id: id, alternative: alternative, title: w.alternativeTitles[alternative],
                                                note: target.note, weeks: key.weeks ?? [], slots: slots(blocks), blocks: blocks))
                } else if let weeks = key.weeks {
                    variants.append(PlanVariant(id: "w" + Format.weekSpec(weeks), title: target.title, note: target.note,
                                                weeks: weeks, slots: slots(blocks), blocks: blocks))
                }
            }
            // A slot only week groups fill gets its lowest week as the base (what an older George and
            // weeks without a version of their own show).
            let baseSlots = slots(base)
            for slot in variants.filter({ $0.alternative == nil }).flatMap(\.slots) where !baseSlots.contains(slot) {
                guard !slots(base).contains(slot),
                      let lowest = variants.filter({ $0.alternative == nil && $0.slots.contains(slot) })
                          .min(by: { ($0.weeks.first ?? 0) < ($1.weeks.first ?? 0) }) else { continue }
                let copies = WorkoutContent(blocks: lowest.blocks.filter { WorkoutContent.slot(of: $0, parts: parts) == slot })
                    .freshCopy().blocks
                base = WorkoutContent.replacing(slot, with: copies, in: base, parts: parts)
            }
            let content = WorkoutContent(blocks: base, plan: variants.isEmpty ? nil : TemplatePlan(variants: variants))
            if content.isEmpty {
                warn(0, "Workout “\(w.name)” has no exercises.")
            }
            return ImportedWorkout(name: w.name, subtitle: w.subtitle, kind: w.kind, notes: w.notes, order: w.order,
                                   scheduleDays: w.schedule, estimatedMinutes: w.minutes, tags: w.tags, content: content,
                                   key: w.key?.value)
        }

        /// Warnings for a `recovery_placement` that changes nothing or adds a recovery before the cool-down.
        private func checkPlacements(of builder: TargetBuilder, blocks: [WorkoutBlock], warn: (Int, String) -> Void) {
            for (index, block) in blocks.enumerated() {
                guard let placement = builder.placements[block.id], let line = builder.placementLines[block.id] else { continue }
                let hasRecovery = block.items.contains { $0.phase?.kind == .activeRecovery }
                switch placement {
                case .betweenRounds:
                    // Without rest_after_round a group rests the default time after each round, so
                    // between_rounds still drops the last one.
                    if !block.style.isGrouped || (!hasRecovery && block.restAfterRoundSeconds == 0) {
                        warn(line, "between_rounds changes nothing here: the group has no active_recovery phase and no rest_after_round")
                    }
                case .afterEachRound:
                    let next = blocks.indices.contains(index + 1) ? blocks[index + 1].items.first?.phase?.kind : nil
                    if hasRecovery && next == .coolDown {
                        warn(line, "after_each_round puts an active recovery right before the cool-down – leave recovery_placement empty for recovery only between rounds")
                    }
                }
            }
        }

        /// "2027-03-01" plus `days` days, as the same kind of text.
        static func day(_ text: String, plus days: Int) -> String? {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
            guard let date = ProgramPlan.day(text, calendar: calendar),
                  let later = calendar.date(byAdding: .day, value: days, to: date) else { return nil }
            let c = calendar.dateComponents([.year, .month, .day], from: later)
            return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        }
    }
}
