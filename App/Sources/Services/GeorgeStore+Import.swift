import Foundation
import SwiftData
import BinisoftKit
import GeorgeCore

/// GeorgeCore's import plan (BinisoftKitCore has a generic `ImportPlan` of its own).
typealias ImportPlan = GeorgeCore.ImportPlan

/// A program CSV into the store: what the import will do (GeorgeCore `ImportPlanner`, shown by the
/// preview) and doing it in one save – an update keeps the template (same id, so history, "last time"
/// and links stay), new programs and templates are inserted, untouched planned sessions are made
/// again. Nothing is saved before the end; a failure rolls everything back.
extension GeorgeStore {
    /// What an import did, with a way back (the toast's Undo).
    struct ImportOutcome {
        var programs: [Program]
        /// Templates added.
        var created: Int
        /// Templates updated in place.
        var updated: Int
        /// Planned sessions made again from the new plan.
        var refreshed: Int
        var undo: () -> Void
    }

    enum ImportFailure: LocalizedError {
        case notApplicable
        case missing(String)

        var errorDescription: String? {
            switch self {
            case .notApplicable: return "The file has problems to fix first."
            case .missing(let name): return "“\(name)” is no longer there."
            }
        }
    }

    /// The store as the import planner sees it: every program (archived ones too) with its templates
    /// – content this build can't write counts as unreadable – and the planned sessions, untouched
    /// when nothing was started, ticked, typed or edited by hand.
    func importSnapshot() -> (programs: [ExistingProgram], sessions: [ExistingPlannedSession]) {
        let programs = fetchPrograms().map { program in
            ExistingProgram(
                id: program.id, name: program.name, isArchived: program.isArchived, plan: program.plan, notes: program.notes,
                templates: program.orderedTemplates.map { template in
                    ExistingTemplate(id: template.id, name: template.name,
                                     content: template.contentReadState.isEditable ? template.content : nil)
                }
            )
        }
        let sessions = fetchPlannedSessions().compactMap { session -> ExistingPlannedSession? in
            guard let templateID = session.templateID else { return nil }
            let untouched = session.startedAt == nil && session.contentReadState.isEditable && session.content.isUntouchedPlan
            return ExistingPlannedSession(id: session.id, templateID: templateID, isUntouched: untouched)
        }
        return (programs, sessions)
    }

    /// What importing `result` would do, with a destination per imported program (missing = automatic).
    func importPlan(for result: CSVImportResult, destinations: [Int: ImportDestination] = [:]) -> ImportPlan {
        let snapshot = importSnapshot()
        return ImportPlanner.plan(result, existing: snapshot.programs, sessions: snapshot.sessions, destinations: destinations)
    }

    /// Applies `plan` (made by `importPlan(for:destinations:)` from `result`) in one save: inserts,
    /// deletes and property writes only, then a single `context.save()`; on any failure the context
    /// is rolled back and nothing is imported. When no program is active, the first one becomes
    /// active. The caller writes the automatic backup first.
    func applyImport(_ plan: ImportPlan, of result: CSVImportResult) throws -> ImportOutcome {
        guard plan.canApply else { throw ImportFailure.notApplicable }
        var log = ImportLog(previousActive: settings.activeProgramID)
        var programs: [Program] = []
        do {
            let existing = fetchPrograms()
            var nextSortIndex = (existing.map(\.sortIndex).max() ?? 0) + 1
            let dateText = Date().formatted(date: .abbreviated, time: .omitted)
            for action in plan.programs {
                let imported = result.programs[action.importedIndex]
                let program: Program
                switch action.target {
                case .update(let id, _):
                    guard let found = existing.first(where: { $0.id == id }) else { throw ImportFailure.missing(imported.name) }
                    program = found
                    log.programs.append((program, program.notes, program.planData))
                case .create(let name):
                    program = Program(name: name, kind: imported.workouts.first?.kind ?? .gym, colorHex: imported.colorHex)
                    program.sortIndex = nextSortIndex
                    nextSortIndex += 1
                    context.insert(program)
                    log.createdPrograms.append(program)
                }
                // Imported notes go below yours (unchanged when they are there already).
                let notes = ProgramCSV.mergedNotes(existing: program.notes, imported: imported.notes, replace: false, dateText: dateText)
                var changed = action.target.updatedID == nil
                if notes != program.notes {
                    program.notes = notes
                    changed = true
                }

                var keys: [String: UUID] = [:]
                for templateAction in action.templates {
                    let workout = imported.workouts[templateAction.importedIndex]
                    let template: WorkoutTemplate
                    switch templateAction.target {
                    case .update(let id, _):
                        guard let found = program.templates?.first(where: { $0.id == id }) else { throw ImportFailure.missing(workout.name) }
                        template = found
                        log.templates.append(TemplateBackup(template))
                        // An explicit update: even a workout this device can't read gets the imported one
                        // (the backup written before the import keeps the old). An unchanged one keeps its
                        // data as it is, so the same file twice changes nothing.
                        if templateAction.changesContent { template.storeContent(templateAction.content, force: true) }
                        log.updated += 1
                    case .create(let name):
                        template = WorkoutTemplate(name: name, subtitle: workout.subtitle, kind: workout.kind, program: program,
                                                   content: templateAction.content)
                        template.sortIndex = Double(workout.order)
                        context.insert(template)
                        log.createdTemplates.append(template)
                    }
                    if template.name != workout.name { template.name = workout.name }
                    if template.subtitle != workout.subtitle { template.subtitle = workout.subtitle }
                    if template.kind != workout.kind { template.kind = workout.kind }
                    if template.notes != workout.notes { template.notes = workout.notes }
                    if template.scheduleDays != workout.scheduleDays { template.scheduleDays = workout.scheduleDays }
                    if template.tags != workout.tags { template.tags = workout.tags }
                    if let key = templateAction.key { keys[key] = template.id }
                    changed = changed || templateAction.changesContent || templateAction.renamedFrom != nil
                }
                if var programPlan = action.plan {
                    for (key, id) in keys { programPlan.templateKeys[key] = id }
                    if programPlan != program.plan {
                        program.plan = programPlan
                        changed = true
                    }
                }
                if changed { program.touch() }
                programs.append(program)

                // Planned sessions nobody has touched follow the new plan (same week, date and title).
                for id in action.refreshSessions {
                    guard let session = session(id: id), let template = template(id: session.templateID) else { continue }
                    let before = session.contentData
                    if refreshPlannedContent(session, from: template) { log.sessions.append((session, before)) }
                }
            }
            if let first = programs.first, program(id: settings.activeProgramID) == nil {
                settings.activeProgramID = first.id
                settings.updatedAt = Date()
            }
            notePendingChanges()
            try context.save()
        } catch {
            context.rollback()
            AppLog.error("Import failed, nothing imported: \(error)", category: "import")
            throw error
        }
        bump(.data)
        return ImportOutcome(programs: programs, created: log.createdTemplates.count, updated: log.updated,
                             refreshed: log.sessions.count, undo: importUndo(log))
    }

    /// Imports parsed programs where they belong (by key, else by name; new when nothing matches) –
    /// the sample programs and the demo data. Nothing is imported when the file has errors.
    @discardableResult
    func importPrograms(_ imported: [ImportedProgram]) -> [Program] {
        let result = CSVImportResult(programs: imported, warnings: [], rowCount: 0)
        do {
            return try applyImport(importPlan(for: result), of: result).programs
        } catch {
            AppLog.error("Import not applied: \(error.localizedDescription)", category: "import")
            return []
        }
    }

    // MARK: Undo

    /// A template as it was before the import.
    struct TemplateBackup {
        let template: WorkoutTemplate
        let name: String, subtitle: String, kindRaw: String, notes: String, scheduleRaw: String, tagsRaw: String
        let contentData: Data?

        init(_ template: WorkoutTemplate) {
            self.template = template
            name = template.name
            subtitle = template.subtitle
            kindRaw = template.kindRaw
            notes = template.notes
            scheduleRaw = template.scheduleRaw
            tagsRaw = template.tagsRaw
            contentData = template.contentData
        }
    }

    /// Everything an import changed, for its Undo.
    struct ImportLog {
        let previousActive: UUID?
        var createdPrograms: [Program] = []
        var createdTemplates: [WorkoutTemplate] = []
        var templates: [TemplateBackup] = []
        /// Programs updated: their notes and plan bytes before.
        var programs: [(program: Program, notes: String, planData: Data?)] = []
        /// Planned sessions made again: their content bytes before.
        var sessions: [(session: WorkoutSession, contentData: Data?)] = []
        var updated = 0
    }

    /// Takes an import back: new programs and templates go, updated templates, program notes, plans
    /// and refreshed planned sessions get their bytes back (not re-encoded, so nothing a newer George
    /// added is lost), and the active program is the one before.
    private func importUndo(_ log: ImportLog) -> () -> Void {
        { [weak self] in
            guard let self else { return }
            for template in log.createdTemplates { self.context.delete(template) }
            for program in log.createdPrograms { self.context.delete(program) }
            // Newest first: a template updated twice (two imported programs into one) ends with its
            // first backup – how it was before the import. The same for programs.
            for backup in log.templates.reversed() {
                backup.template.name = backup.name
                backup.template.subtitle = backup.subtitle
                backup.template.kindRaw = backup.kindRaw
                backup.template.notes = backup.notes
                backup.template.scheduleRaw = backup.scheduleRaw
                backup.template.tagsRaw = backup.tagsRaw
                backup.template.restoreContentData(backup.contentData)
            }
            for backup in log.programs.reversed() {
                backup.program.notes = backup.notes
                backup.program.planData = backup.planData
                backup.program.touch()
            }
            for backup in log.sessions.reversed() { backup.session.restoreContentData(backup.contentData) }
            self.settings.activeProgramID = log.previousActive
            self.settings.updatedAt = Date()
            self.save()
            AppLog.info("Import undone", category: "import")
        }
    }
}
