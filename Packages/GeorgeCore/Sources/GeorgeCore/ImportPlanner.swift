import Foundation

// What an import will do, worked out before anything is written: which program each imported program
// updates or creates, which template each workout updates (same id, so history and Thalia links stay)
// or creates, the loads kept from the templates, the planned sessions made again, and every ambiguity
// as an error. Pure, so the preview and the store apply the very same plan (DESIGN §3.9).

/// A program as the import sees it.
public struct ExistingProgram: Sendable {
    public var id: UUID
    public var name: String
    public var isArchived: Bool
    public var plan: ProgramPlan?
    public var notes: String
    public var templates: [ExistingTemplate]

    public init(id: UUID, name: String, isArchived: Bool = false, plan: ProgramPlan? = nil, notes: String = "",
                templates: [ExistingTemplate] = []) {
        self.id = id
        self.name = name
        self.isArchived = isArchived
        self.plan = plan
        self.notes = notes
        self.templates = templates
    }
}

/// A template as the import sees it. `content` is nil when this build can't read it (or a newer
/// George wrote it).
public struct ExistingTemplate: Sendable {
    public var id: UUID
    public var name: String
    public var content: WorkoutContent?

    public init(id: UUID, name: String, content: WorkoutContent?) {
        self.id = id
        self.name = name
        self.content = content
    }
}

/// A planned session of a template; `isUntouched` is the store's check (planned, not started,
/// `isUntouchedPlan`).
public struct ExistingPlannedSession: Sendable {
    public var id: UUID
    public var templateID: UUID
    public var isUntouched: Bool

    public init(id: UUID, templateID: UUID, isUntouched: Bool) {
        self.id = id
        self.templateID = templateID
        self.isUntouched = isUntouched
    }
}

/// Where an imported program goes (the preview's picker).
public enum ImportDestination: Hashable, Sendable {
    /// By `program_key`, a program id, else the name; a new program when nothing matches.
    case automatic
    /// Always a new program (its name made unique).
    case newProgram
    /// Into this program.
    case into(UUID)
}

public struct ImportPlan: Sendable {
    /// How an existing program or template was found.
    public enum Match: Hashable, Sendable {
        case key, id, name, chosen
    }

    public enum Target: Hashable, Sendable {
        case update(UUID, matchedBy: Match)
        case create(String)

        public var updatedID: UUID? {
            if case .update(let id, _) = self { return id }
            return nil
        }
    }

    public struct ProgramAction: Sendable {
        public var importedIndex: Int
        public var target: Target
        /// The matched program's name now (nil for a new program).
        public var existingName: String?
        public var templates: [TemplateAction]
        /// Templates of the program that the file doesn't have: they stay as they are.
        public var kept: [String]
        /// The plan to store: the imported one with the program's workout keys merged in (keys of
        /// new templates are added when they exist); for a file with workout keys but no program
        /// values, the program's own plan with the keys added. Nil keeps the program's own plan.
        public var plan: ProgramPlan?
        /// Untouched planned sessions of updated templates, made again from the new data.
        public var refreshSessions: [UUID]
        public var notes: ProgramCSV.NotesChange
        /// An archived program is updated but stays archived.
        public var staysArchived: Bool
    }

    public struct TemplateAction: Sendable {
        public var importedIndex: Int
        public var target: Target
        /// The template's name before (the file's name replaces it).
        public var renamedFrom: String?
        /// The imported content with your loads carried over (`carryingLoads`).
        public var content: WorkoutContent
        public var keptLoads: Int
        /// The exercises or targets differ from the template's (always true for a new one).
        public var changesContent: Bool
        /// The `workout_key` to store in the program plan (nil: none, or it is a template id).
        public var key: String?
    }

    public var programs: [ProgramAction]
    public var errors: [CSVWarning]
    public var warnings: [CSVWarning]

    public var canApply: Bool { errors.isEmpty }

    /// Templates change (or get renamed): Import asks once more.
    public var needsConfirmation: Bool {
        programs.contains { program in
            program.templates.contains { $0.target.updatedID != nil && ($0.changesContent || $0.renamedFrom != nil) }
        }
    }
}

public enum ImportPlanner {
    /// The import of `result` into the programs that exist (archived ones included), with
    /// `destinations` by imported program index (missing = `.automatic`). Matching, first hit wins,
    /// ambiguity is an error: a program by `program_key`, by its id written as the key, then by name;
    /// a workout inside it by `workout_key` (the plan's map, or a template id), then by name.
    public static func plan(_ result: CSVImportResult, existing: [ExistingProgram], sessions: [ExistingPlannedSession],
                            destinations: [Int: ImportDestination] = [:]) -> ImportPlan {
        var errors = result.errors
        var warnings = result.warnings
        var actions: [ImportPlan.ProgramAction] = []
        var newNames = existing.map(\.name)

        for (index, imported) in result.programs.enumerated() {
            let target = programTarget(for: imported, destination: destinations[index] ?? .automatic, existing: existing,
                                       newNames: &newNames, errors: &errors)
            let program = target.updatedID.flatMap { id in existing.first { $0.id == id } }
            if let program, program.plan?.isNewerFormat == true {
                errors.append(CSVWarning(line: 0, message: "“\(program.name)” has a plan from a newer George – update George first"))
            }
            var templates: [ImportPlan.TemplateAction] = []
            var claimed: [UUID: String] = [:]
            for (workoutIndex, workout) in imported.workouts.enumerated() {
                let storedKey = workout.key.flatMap { UUID(uuidString: $0) == nil ? $0 : nil }
                guard let program else {
                    templates.append(.init(importedIndex: workoutIndex, target: .create(workout.name), renamedFrom: nil,
                                           content: workout.content, keptLoads: 0, changesContent: true, key: storedKey))
                    continue
                }
                guard let match = templateMatch(for: workout, in: program, chosen: target == .update(program.id, matchedBy: .chosen),
                                                existing: existing, errors: &errors) else {
                    templates.append(.init(importedIndex: workoutIndex, target: .create(workout.name), renamedFrom: nil,
                                           content: workout.content, keptLoads: 0, changesContent: true, key: storedKey))
                    continue
                }
                guard let template = program.templates.first(where: { $0.id == match.id }) else { continue }
                if let other = claimed[template.id] {
                    errors.append(CSVWarning(line: 0, message: "\(other) and \(workout.name) both match “\(template.name)” in “\(program.name)” – give them different workout keys"))
                    continue
                }
                claimed[template.id] = workout.name
                var content = workout.content
                var kept = 0
                var changes = true
                if let old = template.content {
                    (content, kept) = workout.content.carryingLoads(from: old)
                    changes = !content.sameForImport(as: old)
                } else {
                    warnings.append(CSVWarning(line: 0, message: "“\(template.name)” was saved by a newer George (or can't be read here) – the import replaces it"))
                }
                templates.append(.init(importedIndex: workoutIndex, target: .update(template.id, matchedBy: match.by),
                                       renamedFrom: template.name == workout.name ? nil : template.name,
                                       content: content, keptLoads: kept, changesContent: changes, key: storedKey))
            }

            var plan: ProgramPlan?
            if var imported = imported.plan {
                if let key = imported.key, UUID(uuidString: key) != nil { imported.key = nil }
                // A copy ("New program") or another program chosen in the preview doesn't take a key
                // another program has: a re-import keeps updating the original (two programs with one
                // key would make the next import ambiguous).
                if let key = imported.key, existing.contains(where: { $0.id != target.updatedID && $0.plan?.key == key }) {
                    imported.key = nil
                }
                if let current = program?.plan {
                    imported.key = imported.key ?? current.key
                    imported.templateKeys = current.templateKeys
                }
                for action in templates {
                    if let key = action.key, let id = action.target.updatedID { imported.templateKeys[key] = id }
                }
                plan = imported
            } else if templates.contains(where: { $0.key != nil }) {
                // Workout keys without program values (a shared workout): the program's plan as it is,
                // with the keys added.
                var merged = program?.plan ?? ProgramPlan()
                for action in templates {
                    if let key = action.key, let id = action.target.updatedID { merged.templateKeys[key] = id }
                }
                plan = merged
            }
            if imported.plan == nil, (plan ?? program?.plan)?.start == nil, imported.workouts.contains(where: { $0.content.hasPlan }) {
                warnings.append(CSVWarning(line: 0, message: ProgramCSV.noStartWarning(imported.name)))
            }
            let planChanged = plan != nil && plan != program?.plan
            let changed = Set(templates.compactMap { action in
                (action.changesContent || planChanged) ? action.target.updatedID : nil
            })
            let refresh = sessions.filter { $0.isUntouched && changed.contains($0.templateID) }.map(\.id)
            let kept = (program?.templates ?? []).filter { claimed[$0.id] == nil }.map(\.name)
            let notes: ProgramCSV.NotesChange
            if let program {
                notes = ProgramCSV.notesChange(existing: program.notes, imported: imported.notes, replace: false)
            } else {
                notes = imported.notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .unchanged : .set
            }
            actions.append(.init(importedIndex: index, target: target, existingName: program?.name, templates: templates,
                                 kept: kept, plan: plan, refreshSessions: refresh, notes: notes,
                                 staysArchived: program?.isArchived ?? false))
        }
        return ImportPlan(programs: actions, errors: ProgramCSV.V2Reader.unique(errors),
                          warnings: ProgramCSV.V2Reader.unique(warnings))
    }

    /// The program an imported program updates, or the name of the new one.
    private static func programTarget(for imported: ImportedProgram, destination: ImportDestination,
                                      existing: [ExistingProgram], newNames: inout [String],
                                      errors: inout [CSVWarning]) -> ImportPlan.Target {
        func create(_ name: String) -> ImportPlan.Target {
            let unique = ImportNaming.uniqueName(name, taken: newNames)
            newNames.append(unique)
            return .create(unique)
        }
        switch destination {
        case .newProgram:
            return create(imported.name)
        case .into(let id):
            if existing.contains(where: { $0.id == id }) { return .update(id, matchedBy: .chosen) }
        case .automatic:
            break
        }
        if let key = imported.key {
            let keyed = existing.filter { $0.plan?.key == key }
            if keyed.count == 1 { return .update(keyed[0].id, matchedBy: .key) }
            if keyed.count > 1 {
                errors.append(CSVWarning(line: 0, message: "\(keyed.count) programs have the program_key “\(key)” – choose one"))
                return .create(imported.name)
            }
            if let id = UUID(uuidString: key), existing.contains(where: { $0.id == id }) {
                return .update(id, matchedBy: .id)
            }
        }
        let named = existing.filter { $0.name.caseInsensitiveCompare(imported.name) == .orderedSame }
        if named.count == 1 { return .update(named[0].id, matchedBy: .name) }
        if named.count > 1 {
            errors.append(CSVWarning(line: 0, message: "\(named.count) programs are named “\(imported.name)” – choose one"))
            return .create(imported.name)
        }
        return create(imported.name)
    }

    /// The template of `program` a workout updates; nil for a new one (or an error). `chosen`: the
    /// program was picked in the preview ("Into …"), so ids George exported from another program's
    /// workouts make copies there instead of an error (as importing a file into another program did).
    private static func templateMatch(for workout: ImportedWorkout, in program: ExistingProgram, chosen: Bool,
                                      existing: [ExistingProgram], errors: inout [CSVWarning]) -> (id: UUID, by: ImportPlan.Match)? {
        func owner(of id: UUID) -> (program: ExistingProgram, template: ExistingTemplate)? {
            for other in existing {
                if let template = other.templates.first(where: { $0.id == id }) { return (other, template) }
            }
            return nil
        }
        func elsewhere(_ id: UUID, key: String) -> Bool {
            guard let found = owner(of: id), found.program.id != program.id else { return false }
            errors.append(CSVWarning(line: 0, message: "workout_key “\(key)” of \(workout.name) belongs to “\(found.template.name)” in “\(found.program.name)” – move it back or give \(workout.name) another key"))
            return true
        }
        if let key = workout.key {
            if let id = program.plan?.templateKeys[key] {
                if program.templates.contains(where: { $0.id == id }) { return (id, .key) }
                if elsewhere(id, key: key) { return nil }
            }
            if let id = UUID(uuidString: key) {
                if program.templates.contains(where: { $0.id == id }) { return (id, .id) }
                if !chosen, elsewhere(id, key: key) { return nil }
            }
        }
        let named = program.templates.filter { $0.name.caseInsensitiveCompare(workout.name) == .orderedSame }
        if named.count > 1 {
            errors.append(CSVWarning(line: 0, message: "\(named.count) workouts are named “\(workout.name)” in “\(program.name)” – add workout_key or rename one"))
            return nil
        }
        return named.first.map { ($0.id, .name) }
    }
}

// MARK: - Loads you set survive a re-import

extension WorkoutContent {
    /// Empty imported target weights/loads take the existing value: same variant id (or the base),
    /// same slot, same occurrence of the exercise (`exerciseKey`) in that slot, same set index among
    /// sets of its kind (working sets with working sets, warm-ups with warm-ups). Returns the number
    /// of sets that kept something.
    public func carryingLoads(from existing: WorkoutContent) -> (content: WorkoutContent, kept: Int) {
        var copy = self
        var kept = 0
        let parts = planUsesParts || existing.planUsesParts
        copy.blocks = Self.carryingLoads(into: blocks, from: existing.blocks, parts: parts, kept: &kept)
        if var plan = copy.plan {
            for v in plan.variants.indices {
                guard let old = existing.plan?.variants.first(where: { $0.id == plan.variants[v].id }) else { continue }
                plan.variants[v].blocks = Self.carryingLoads(into: plan.variants[v].blocks, from: old.blocks, parts: parts, kept: &kept)
            }
            copy.plan = plan
        }
        return (copy, kept)
    }

    private struct LoadKey: Hashable {
        var slot: BlockSlot
        var exercise: String
        var occurrence: Int
    }

    private static func carryingLoads(into blocks: [WorkoutBlock], from old: [WorkoutBlock], parts: Bool,
                                      kept: inout Int) -> [WorkoutBlock] {
        func keyed(_ blocks: [WorkoutBlock]) -> [LoadKey: (block: Int, item: Int)] {
            var seen: [LoadKey: Int] = [:]
            var result: [LoadKey: (block: Int, item: Int)] = [:]
            for (b, block) in blocks.enumerated() {
                let slot = self.slot(of: block, parts: parts)
                for (i, item) in block.items.enumerated() {
                    let first = LoadKey(slot: slot, exercise: item.exerciseKey, occurrence: 0)
                    let occurrence = seen[first, default: 0]
                    seen[first] = occurrence + 1
                    result[LoadKey(slot: slot, exercise: item.exerciseKey, occurrence: occurrence)] = (b, i)
                }
            }
            return result
        }
        let previous = keyed(old)
        var result = blocks
        for (key, position) in keyed(blocks) {
            guard let match = previous[key] else { continue }
            let oldSets = old[match.block].items[match.item].sets
            var sets = result[position.block].items[position.item].sets
            var indexByKind: [SetKind: Int] = [:]
            for s in sets.indices {
                let kind = sets[s].kind
                let n = indexByKind[kind, default: 0]
                indexByKind[kind] = n + 1
                let sameKind = oldSets.filter { $0.kind == kind }
                guard n < sameKind.count else { continue }
                var took = false
                if sets[s].targetWeight == nil, let weight = sameKind[n].targetWeight {
                    sets[s].targetWeight = weight
                    took = true
                }
                if (sets[s].targetLoad ?? "").isEmpty, let load = sameKind[n].targetLoad, !load.isEmpty {
                    sets[s].targetLoad = load
                    took = true
                }
                if took { kept += 1 }
            }
            result[position.block].items[position.item].sets = sets
        }
        return result
    }

    /// The same exercises, sets and targets as `other`, whatever the ids (an import that changes
    /// nothing needs no confirmation).
    func sameForImport(as other: WorkoutContent) -> Bool {
        comparableForImport() == other.comparableForImport()
    }

    private func comparableForImport() -> WorkoutContent {
        let zero = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
        func plain(_ blocks: [WorkoutBlock]) -> [WorkoutBlock] {
            blocks.map { block in
                var block = block
                block.id = zero
                block.items = block.items.map { item in
                    var item = item
                    item.id = zero
                    item.sets = item.sets.map { set in
                        var set = set.clearedCopy(newID: false)
                        set.id = zero
                        return set
                    }
                    return item
                }
                return block
            }
        }
        var copy = WorkoutContent(blocks: plain(blocks), plan: plan)
        if var plan = copy.plan {
            for v in plan.variants.indices { plan.variants[v].blocks = plain(plan.variants[v].blocks) }
            copy.plan = plan
        }
        return copy
    }
}
