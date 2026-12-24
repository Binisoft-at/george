import Foundation
import SwiftData
import BinisoftKit
import GeorgeCore

/// What Add on a George AI card does – always through George's own paths: a workout or program
/// through the CSV importer (`ImportPlanner` → `store.applyImport`, into the program "George AI" by
/// default), a tutorial into the exercise's instructions, a memory note into "What George
/// remembers", coach rules into the Smart Trainer. Each Add comes back with ONE Undo (the toast's)
/// and the decision for the chat's next message.
@MainActor
enum CoachApply {
    /// An Add that went through.
    struct Done {
        var message: String
        var symbol: String
        var decision: GeorgeAI.Decision
        var undo: () -> Void
        /// The program the import went into (the card opens it).
        var programID: UUID?
        /// Starts what was added (a workout for today): the caller runs it once a sheet it closes is gone,
        /// so live mode doesn't open while the sheet is still going away.
        var start: (@MainActor () -> Void)? = nil
    }

    /// An Add that can't go through as it is: why, in plain words – or the preview has to decide.
    enum Failure: Error, Equatable {
        case problem(String)
        /// Templates would be updated in place: the import preview asks first.
        case needsPreview
    }

    // MARK: Workouts and programs

    /// Add on a workout or program card. A today-only workout is planned for today and started;
    /// anything else is imported (a new template, a replaced one, a program).
    static func add(_ proposal: GeorgeAI.Proposal, store: GeorgeStore, live: LiveWorkoutController) -> Result<Done, Failure> {
        switch proposal.payload {
        case .workout(let card):
            if card.saveAs == .todayOnly { return startToday(card, store: store, live: live) }
            return importCSV(proposal: proposal, result: { try card.importResult() }, replaces: card.saveAs == .replaceTemplate,
                             isProgram: false, store: store)
        case .program(let card):
            return importCSV(proposal: proposal, result: { try card.importResult() }, replaces: card.replacesProgramKey != nil,
                             isProgram: true, store: store)
        default:
            return .failure(.problem("This card has nothing to import."))
        }
    }

    /// The card's CSV as a file for the import preview ("Edit in preview" – the person can pick the
    /// program, see every change and import from there).
    static func previewFile(for proposal: GeorgeAI.Proposal) -> URL? {
        let csv: String
        switch proposal.payload {
        case .workout(let card): csv = card.csv
        case .program(let card): csv = card.csv
        default: return nil
        }
        let name = proposal.title.components(separatedBy: CharacterSet(charactersIn: "/:\\?%*|\"<>")).joined(separator: "-")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("George AI – \(name.isEmpty ? "Workout" : name).csv", isDirectory: false)
        do {
            try csv.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            AppLog.warning("George AI: preview file couldn't be written: \(error.localizedDescription)", category: "ai")
            return nil
        }
    }

    private static func importCSV(proposal: GeorgeAI.Proposal, result make: () throws -> CSVImportResult, replaces: Bool,
                                  isProgram: Bool, store: GeorgeStore) -> Result<Done, Failure> {
        let result: CSVImportResult
        do {
            result = try make()
        } catch {
            return .failure(.problem("George couldn't read this workout: \(error.localizedDescription)"))
        }
        let plan = store.importPlan(for: result)
        guard plan.canApply else {
            let first = result.errors.first.map { "Line \($0.line): \($0.message)" }
            return .failure(.problem(first ?? "This workout has problems to fix first – ask George to fix them."))
        }
        // An update in place (a replaced template): the preview shows what changes and asks.
        if plan.needsConfirmation && !replaces { return .failure(.needsPreview) }
        // Everything as it is now goes into the backups first, as with any import (not in the demo).
        if !LaunchOptions.current.isDemo { _ = store.writeAutomaticBackup(reason: .beforeImport) }
        let outcome: GeorgeStore.ImportOutcome
        do {
            outcome = try store.applyImport(plan, of: result)
        } catch {
            return .failure(.problem("Nothing was added: \(error.localizedDescription)"))
        }
        AppLog.info("George AI: imported \(outcome.created) new, \(outcome.updated) updated", category: "ai")
        Haptics.success()
        let program = outcome.programs.first?.name ?? GeorgeAI.defaultProgramName
        let decision: GeorgeAI.Decision
        let message: String
        if isProgram {
            decision = .addedProgram(program)
            message = "Added \u{201C}\(program)\u{201D}"
        } else if replaces || outcome.updated > 0 {
            decision = .replacedTemplate(proposal.title)
            message = "Updated \u{201C}\(proposal.title)\u{201D}"
        } else {
            decision = .addedAsTemplate(proposal.title)
            message = "Added \u{201C}\(proposal.title)\u{201D} to \(program)"
        }
        return .success(Done(message: message, symbol: "square.and.arrow.down.fill", decision: decision, undo: outcome.undo,
                             programID: outcome.programs.first?.id))
    }

    /// A workout for today only: planned for today (not a template) and started (`Done.start`). Not
    /// while a workout runs here or on another device – that start would only ask about the running one.
    private static func startToday(_ card: GeorgeAI.WorkoutCard, store: GeorgeStore, live: LiveWorkoutController) -> Result<Done, Failure> {
        if live.session != nil || live.workoutOnOtherDevice != nil {
            return .failure(.problem("A workout is running. Finish it first, then start this one."))
        }
        let workout: ImportedWorkout
        do {
            guard let first = try card.importResult().programs.first?.workouts.first else {
                return .failure(.problem("This workout has no exercises."))
            }
            workout = first
        } catch {
            return .failure(.problem("George couldn't read this workout: \(error.localizedDescription)"))
        }
        let session = store.makeEmptySession(program: nil, kind: workout.kind, title: workout.name, start: false)
        session.content = workout.content
        store.save()
        let id = session.id
        return .success(Done(
            message: "Started \u{201C}\(workout.name)\u{201D}", symbol: "play.fill", decision: .startedToday(workout.name),
            undo: { [weak store, weak live] in
                guard let store else { return }
                if let live, live.session?.id == id {
                    _ = live.discard(deleteSession: true)
                } else if let planned = store.session(id: id), planned.status == .planned {
                    store.delete(planned)
                }
            }, programID: nil,
            start: { [weak store, weak live] in
                // Undone (or deleted) in the moment before: nothing starts.
                guard let store, let live, let planned = store.session(id: id), planned.status == .planned else { return }
                live.requestStart(.session(planned))
            }
        ))
    }

    // MARK: Tutorials, memory, coach rules

    /// Keeps the tutorial in the exercise's instructions (a new own exercise when it isn't in the
    /// library). Undo puts the old instructions back.
    static func saveTutorial(_ tutorial: GeorgeAI.Tutorial, store: GeorgeStore, library: ExerciseLibrary) -> Done {
        let known = tutorial.exerciseID.flatMap { library.exercise(id: $0) } ?? library.catalog.exercise(named: tutorial.name)
        // The key live mode looks the exercise up by (`WorkoutItem.exerciseKey`): the library id, else
        // the name.
        let key = known?.id ?? tutorial.exerciseID
            ?? "name:" + tutorial.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var created = false
        let entry: UserExercise
        if let existing = store.userExercise(forKey: key) {
            entry = existing
        } else {
            entry = UserExercise(key: key, name: known?.name ?? tutorial.name,
                                 kind: known?.kind ?? .gym, isCustom: known == nil)
            if known == nil { entry.muscles = tutorial.muscles }
            store.context.insert(entry)
            created = true
        }
        let before = entry.instructions
        entry.instructions = tutorial.instructionsText
        entry.updatedAt = Date()
        store.save()
        Haptics.success()
        let name = entry.name
        return Done(message: "Saved the tutorial for \(name)", symbol: "book.closed.fill", decision: .savedTutorial(name),
                    undo: { [weak store] in
                        guard let store else { return }
                        if created {
                            store.context.delete(entry)
                        } else {
                            entry.instructions = before
                            entry.updatedAt = Date()
                        }
                        store.save()
                    }, programID: nil)
    }

    /// Adds the note to "What George remembers" (synced settings); Undo takes it out again.
    static func remember(_ note: GeorgeAI.MemoryNote, model: GeorgeAIModel) -> Done {
        model.updateExtras { $0.addMemoryNote(note) }
        Haptics.success()
        return Done(message: "George will remember that", symbol: "brain.head.profile", decision: .remembered,
                    undo: { [weak model] in model?.updateExtras { _ = $0.removeMemoryNote(id: note.id) } }, programID: nil)
    }

    /// Replaces the Smart Trainer's coach rules (and turns it on), as its own CSV import does.
    static func applyCoachRules(_ card: GeorgeAI.CoachRulesCard, model: GeorgeAIModel) -> Result<Done, Failure> {
        let rules: CoachRules
        do {
            rules = try card.rules()
        } catch {
            return .failure(.problem("George couldn't read these coach rules – ask George to write them again."))
        }
        let extras = model.store.settings.extras
        let before = (rules: extras.coachRules, importedAt: extras.coachRulesImportedAt, enabled: extras.smartTrainerEnabled)
        model.updateExtras { extras in
            extras.coachRules = rules
            extras.coachRulesImportedAt = Date()
            extras.smartTrainerEnabled = true
        }
        AppLog.info("George AI: \(rules.rules.count) coach rules added", category: "ai")
        Haptics.success()
        let count = rules.rules.count
        return .success(Done(
            message: "Smart Trainer: \(count) \(count == 1 ? "rule" : "rules") added", symbol: "sparkles",
            decision: .appliedCoachRules(count),
            undo: { [weak model] in
                model?.updateExtras { extras in
                    extras.coachRules = before.rules
                    extras.coachRulesImportedAt = before.importedAt
                    extras.smartTrainerEnabled = before.enabled
                }
            }, programID: nil
        ))
    }
}
