import SwiftUI
import BinisoftKit
import SwiftData
import UniformTypeIdentifiers
import GeorgeCore
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Import a program CSV (from Files, a shared file, or pasted text from another AI). The preview says
/// what happens before anything is written: per program whether it updates one of yours or is new,
/// per workout Update / New / Rename, the loads kept, the planned workouts made again, and every
/// problem with its line. Errors keep Import off; changes to your workouts are confirmed once more.
struct ImportView: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Program.sortIndex) private var programs: [Program]

    @State private var showFilePicker = false
    @State private var fileName = ""
    @State private var result: CSVImportResult?
    @State private var errorMessage: String?
    /// Where each imported program goes (by its index in the file); missing = automatic.
    @State private var destinations: [Int: ImportDestination] = [:]
    /// What the import does with the chosen destinations.
    @State private var plan: ImportPlan?
    /// What it does with every program automatic (the picker's first entry says it).
    @State private var automatic: ImportPlan?
    @State private var copiedPrompt = false
    /// Import asks once more before your workouts change.
    @State private var confirmUpdate = false

    var body: some View {
        GroundedForm {
            Section {
                Button {
                    showFilePicker = true
                } label: {
                    Label("Choose CSV File…", systemImage: "doc.badge.plus")
                }
                Button {
                    pasteFromClipboard()
                } label: {
                    Label("Paste CSV Text", systemImage: "doc.on.clipboard")
                }
                if !fileName.isEmpty {
                    LabeledContent("Loaded", value: fileName)
                }
            } header: {
                Text("Source")
            } footer: {
                Text("Have another AI write your plan in George's CSV format, then paste it here.")
            }

            Section {
                NavigationLink {
                    PromptView()
                } label: {
                    Label("Show Prompt for Another AI", systemImage: "text.bubble")
                }
                Button {
                    copyPrompt()
                } label: {
                    Label(copiedPrompt ? "Copied!" : "Copy Prompt", systemImage: copiedPrompt ? "checkmark" : "sparkles")
                }
                NavigationLink {
                    FormatGuideView()
                } label: {
                    Label("CSV Format Guide", systemImage: "book")
                }
            } header: {
                Text("Let an AI build it")
            } footer: {
                Text("The prompt explains the format. Add your goals, equipment and schedule — or paste your plan (any language) and ask it to convert it.")
            }

            if let errorMessage {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(Tone.badText)
                }
            }

            if let result, let plan {
                ForEach(plan.programs, id: \.importedIndex) { action in
                    programSection(action, imported: result.programs[action.importedIndex])
                }
                problemSections(result, plan: plan)
                Section {
                    Button {
                        startImport()
                    } label: {
                        // The page's one primary, its label in the colour for the accent fill.
                        Label(importTitle(plan), systemImage: "square.and.arrow.down.fill")
                            .frame(maxWidth: .infinity)
                            .font(.headline)
                            .onAccentLabel()
                    }
                    .primaryActionStyle()
                    .disabled(!plan.canApply)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                } footer: {
                    Text(importFooter(result, plan: plan))
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Import CSV")
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
        }
        .fileImporter(isPresented: $showFilePicker, allowedContentTypes: [.commaSeparatedText, .plainText, .text, .data]) { outcome in
            switch outcome {
            case .success(let url): load(url: url)
            case .failure(let error): errorMessage = error.localizedDescription
            }
        }
        // Changing your workouts is never one tap: what changes is said once more.
        .confirmationDialog(confirmTitle, isPresented: $confirmUpdate, titleVisibility: .visible) {
            Button("Update and Import") { performImport() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Their exercises become the imported ones; history, Thalia links and your loads are kept. A backup is saved first, and you can undo right after.")
        }
        // A CSV opened from Finder or another app, or dropped on the window – also one that comes
        // while this sheet is open already.
        .onChange(of: router.importURL, initial: true) { _, url in
            guard let url else { return }
            router.importURL = nil
            load(url: url)
        }
    }

    // MARK: Preview

    @ViewBuilder
    private func programSection(_ action: ImportPlan.ProgramAction, imported: ImportedProgram) -> some View {
        Section {
            Picker("Import into", selection: destination(action.importedIndex)) {
                ForEach(destinationChoices(action.importedIndex, imported: imported), id: \.destination) { choice in
                    Text(choice.title).tag(choice.destination)
                }
            }
            if let line = planLine(imported.plan) {
                Label(line, systemImage: "calendar")
                    .font(.caption)
            }
            if let line = notesLine(action.notes) {
                Label(line, systemImage: "note.text")
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
            }
            if action.staysArchived {
                Label("The program stays archived", systemImage: "archivebox")
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
            }
            ForEach(action.templates, id: \.importedIndex) { template in
                workoutRow(template, workout: imported.workouts[template.importedIndex], weekCount: imported.plan?.weekCount)
            }
            if !action.kept.isEmpty {
                Label("Kept (not in the file): " + action.kept.joined(separator: ", "), systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
            }
            if !action.refreshSessions.isEmpty {
                let count = action.refreshSessions.count
                Label(count == 1 ? "1 planned workout gets the new plan" : "\(count) planned workouts get the new plan",
                      systemImage: "calendar.badge.clock")
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
            }
        } header: {
            Label(imported.name, systemImage: "folder.fill")
        }
    }

    private func workoutRow(_ action: ImportPlan.TemplateAction, workout: ImportedWorkout, weekCount: Int?) -> some View {
        HStack(alignment: .top) {
            KindIcon(kind: workout.kind, size: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(workout.name).font(.subheadline.weight(.semibold))
                let what = actionLine(action, workout: workout)
                Text(what.text)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(what.isNew ? Tone.goodText : Tone.cautionText)
                Text(contentLine(workout, weekCount: weekCount))
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
                if action.keptLoads > 0 {
                    Text(action.keptLoads == 1 ? "Kept 1 load you set" : "Kept \(action.keptLoads) loads you set")
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                }
            }
        }
    }

    /// Errors (Import stays off), warnings and ignored columns, each with its line.
    @ViewBuilder
    private func problemSections(_ result: CSVImportResult, plan: ImportPlan) -> some View {
        if !plan.errors.isEmpty {
            Section {
                ForEach(Array(plan.errors.enumerated()), id: \.offset) { _, error in
                    Label(error.text, systemImage: "xmark.octagon.fill")
                        .font(.caption)
                        .foregroundStyle(Tone.badText)
                }
            } header: {
                Text("Fix these first")
            } footer: {
                Text("Nothing is imported while the file has problems. Fix the lines (or ask the AI to) and load it again.")
            }
        }
        if !plan.warnings.isEmpty {
            Section("Warnings") {
                ForEach(Array(plan.warnings.enumerated()), id: \.offset) { _, warning in
                    // Attention is amber text, never orange (the action colour).
                    Label(warning.text, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(Tone.cautionText)
                }
            }
        }
        if !result.ignoredColumns.isEmpty {
            Section {
                Label("Ignored columns: " + result.ignoredColumns.joined(separator: ", "), systemImage: "info.circle")
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
            } footer: {
                if let note = result.ignoredColumnsNote { Text(note) }
            }
        }
    }

    // MARK: What the import does

    private struct DestinationChoice {
        let destination: ImportDestination
        let title: String
    }

    private func destination(_ index: Int) -> Binding<ImportDestination> {
        Binding(get: { destinations[index] ?? .automatic }, set: { newValue in
            destinations[index] = newValue
            replan()
        })
    }

    /// "Update “Block” (matched by key)", "New program “Block”", "Into “Other”" …
    private func destinationChoices(_ index: Int, imported: ImportedProgram) -> [DestinationChoice] {
        let target = automatic?.programs.first { $0.importedIndex == index }
        var choices: [DestinationChoice] = []
        if case .update(let id, let match)? = target?.target {
            let how: String
            switch match {
            case .key, .id: how = "key"
            case .name, .chosen: how = "name"
            }
            choices.append(DestinationChoice(destination: .automatic, title: "Update “\(target?.existingName ?? imported.name)” (matched by \(how))"))
            choices.append(DestinationChoice(destination: .newProgram, title: "New program “\(imported.name)”"))
            choices += programs.filter { $0.id != id }.map { DestinationChoice(destination: .into($0.id), title: "Into “\($0.name)”") }
        } else {
            choices.append(DestinationChoice(destination: .automatic, title: "New program “\(imported.name)”"))
            if automatic?.canApply == false {
                choices.append(DestinationChoice(destination: .newProgram, title: "New program “\(imported.name)” (a copy)"))
            }
            choices += programs.map { DestinationChoice(destination: .into($0.id), title: "Into “\($0.name)”") }
        }
        return choices
    }

    /// "12 weeks from Mon 4 Jan 2027 · week 7 Deload · week 12 Test week · review until 30 Mar ·
    /// intensity guide for 7 phases".
    private func planLine(_ plan: ProgramPlan?) -> String? {
        guard let plan else { return nil }
        let calendar = store.calendar
        var parts: [String] = []
        var head: [String] = []
        if let count = plan.weekCount { head.append(count == 1 ? "1 week" : "\(count) weeks") }
        if let start = plan.startDate(calendar: calendar) {
            head.append("from " + start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()))
        }
        if !head.isEmpty { parts.append(head.joined(separator: " ")) }
        for week in plan.specialWeeks {
            parts.append("week \(week.week) \(plan.label(ofWeek: week.week) ?? week.kind.displayName)")
        }
        if let end = plan.endDate(calendar: calendar), let count = plan.weekCount,
           let lastWeek = plan.dates(ofWeek: count, calendar: calendar), end >= lastWeek.end {
            parts.append("review until " + end.formatted(.dateTime.day().month(.abbreviated)))
        }
        if !plan.zones.isEmpty {
            parts.append(plan.zones.count == 1 ? "intensity guide for 1 phase" : "intensity guide for \(plan.zones.count) phases")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func notesLine(_ change: ProgramCSV.NotesChange) -> String? {
        switch change {
        case .append: return "Program notes are added below yours"
        case .set: return "Program notes from the file"
        case .replace, .unchanged: return nil
        }
    }

    /// "Update – same workout, history and Thalia link kept", "Rename FB-A → FULL BODY A …", "New".
    private func actionLine(_ action: ImportPlan.TemplateAction, workout: ImportedWorkout) -> (text: String, isNew: Bool) {
        guard action.target.updatedID != nil else { return ("New", true) }
        let kept = "same workout, history and Thalia link kept"
        if let old = action.renamedFrom { return ("Rename \(old) → \(workout.name) – \(kept)", false) }
        return (action.changesContent ? "Update – \(kept)" : "No changes", false)
    }

    /// "4 week versions · 2 alternatives · strength + cardio · cardio 25–38 min"; a plain workout's
    /// subtitle or summary.
    private func contentLine(_ workout: ImportedWorkout, weekCount: Int?) -> String {
        let content = workout.content
        guard content.hasPlan || content.hasParts else {
            return workout.subtitle.isEmpty ? content.summary(unit: store.unit) : workout.subtitle
        }
        var parts: [String] = []
        let variants = content.plan?.variants ?? []
        let versions = variants.filter { $0.alternative == nil }.count
        if versions > 0 { parts.append(versions == 1 ? "1 week version" : "\(versions) week versions") }
        let alternatives = Set(variants.compactMap(\.alternative)).count
        if alternatives > 0 { parts.append(alternatives == 1 ? "1 alternative" : "\(alternatives) alternatives") }
        let used = Set(content.blocks.compactMap(\.part) + variants.flatMap { $0.blocks.compactMap(\.part) })
        if !used.isEmpty {
            parts.append(WorkoutPart.allCases.filter(used.contains).map { $0.displayName.lowercased() }.joined(separator: " + "))
        }
        if used.contains(.cardio) {
            let weeks = weekCount.map { Array(1...max(1, $0)) } ?? (content.stageWeeks.isEmpty ? [1] : content.stageWeeks)
            let minutes = weeks.map { week in
                WorkoutContent(blocks: content.prescription(forWeek: week)).plannedSeconds(part: .cardio) / 60
            }.filter { $0 > 0 }
            if let low = minutes.min(), let high = minutes.max() {
                parts.append(low == high ? "cardio \(low) min" : "cardio \(low)–\(high) min")
            }
        }
        return parts.joined(separator: " · ")
    }

    /// "Import 3 Workouts", "Update 3 Workouts", "Import · update 2, add 1".
    private func importTitle(_ plan: ImportPlan) -> String {
        let templates = plan.programs.flatMap(\.templates)
        let updated = templates.filter { $0.target.updatedID != nil }.count
        let added = templates.count - updated
        if updated == 0 { return added == 1 ? "Import 1 Workout" : "Import \(added) Workouts" }
        if added == 0 { return updated == 1 ? "Update 1 Workout" : "Update \(updated) Workouts" }
        return "Import · update \(updated), add \(added)"
    }

    private func importFooter(_ result: CSVImportResult, plan: ImportPlan) -> String {
        var text = plan.canApply ? "A backup is saved first, and you can undo right after." : "Fix the problems above to import."
        if result.isV2 { text += " Update George on every device before using this plan." }
        return text
    }

    /// "Update “FULL BODY A” and “FULL BODY B”?", "Update 3 workouts?".
    private var confirmTitle: String {
        let names = (plan?.programs ?? []).flatMap { action -> [String] in
            guard let imported = result?.programs[action.importedIndex] else { return [] }
            return action.templates.filter { $0.target.updatedID != nil && ($0.changesContent || $0.renamedFrom != nil) }
                .map { imported.workouts[$0.importedIndex].name }
        }
        switch names.count {
        case 0: return "Update your workouts?"
        case 1: return "Update “\(names[0])”?"
        case 2: return "Update “\(names[0])” and “\(names[1])”?"
        default: return "Update \(names.count) workouts?"
        }
    }

    // MARK: Actions

    private func load(url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            guard let string = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                errorMessage = "Couldn't read the file as text."
                return
            }
            fileName = url.lastPathComponent
            parse(string, defaultName: url.deletingPathExtension().lastPathComponent)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func pasteFromClipboard() {
        #if os(iOS)
        let pasted = UIPasteboard.general.string ?? ""
        #else
        let pasted = NSPasteboard.general.string(forType: .string) ?? ""
        #endif
        guard !pasted.isEmpty else {
            errorMessage = "The clipboard is empty."
            return
        }
        // AIs often wrap CSV in ``` fences.
        let cleaned = pasted
            .replacingOccurrences(of: "```csv", with: "")
            .replacingOccurrences(of: "```", with: "")
        fileName = "Pasted text"
        parse(cleaned, defaultName: "Imported Program")
    }

    private func parse(_ string: String, defaultName: String) {
        do {
            result = try ProgramCSV.parse(string, defaultProgramName: defaultName)
            errorMessage = nil
        } catch {
            result = nil
            errorMessage = error.localizedDescription
        }
        destinations = [:]
        replan()
    }

    /// What the import does now (the store may have changed since the file was loaded).
    private func replan() {
        guard let result else {
            plan = nil
            automatic = nil
            return
        }
        automatic = store.importPlan(for: result)
        plan = destinations.isEmpty ? automatic : store.importPlan(for: result, destinations: destinations)
    }

    private func startImport() {
        replan()
        guard let plan, plan.canApply else { return }
        if plan.needsConfirmation {
            confirmUpdate = true
        } else {
            performImport()
        }
    }

    private func performImport() {
        guard let result, let plan, plan.canApply else { return }
        // Everything as it is now goes into Documents/Backups first (Settings → iCloud & Backups → Import & Export).
        store.writeAutomaticBackup(reason: .beforeImport)
        let outcome: GeorgeStore.ImportOutcome
        do {
            outcome = try store.applyImport(plan, of: result)
        } catch {
            errorMessage = "Nothing was imported: \(error.localizedDescription)"
            replan()
            return
        }
        AppLog.info("Imported \(outcome.programs.count) program(s), \(outcome.created) new, \(outcome.updated) updated, \(outcome.refreshed) planned refreshed",
                    category: "import")
        if let first = outcome.programs.first { router.show(.program(first.id)) }
        Haptics.success()
        var message: String
        if outcome.updated > 0 {
            message = outcome.created > 0 ? "Imported \(outcome.created) · updated \(outcome.updated)"
                : (outcome.updated == 1 ? "Updated 1 workout" : "Updated \(outcome.updated) workouts")
        } else {
            message = outcome.created == 1 ? "Imported 1 workout" : "Imported \(outcome.created) workouts"
        }
        if outcome.refreshed > 0 { message += " · \(outcome.refreshed) planned" }
        toasts.show(message, symbol: "square.and.arrow.down.fill", undo: outcome.undo)
        dismiss()
    }

    private func copyPrompt() {
        PromptView.copy()
        copiedPrompt = true
        Haptics.success()
    }
}
