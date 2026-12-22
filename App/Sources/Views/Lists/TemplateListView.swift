import SwiftUI
import BinisoftKit
import SwiftData
import UniformTypeIdentifiers
import GeorgeCore

struct TemplateListView: View {
    /// nil = templates from every program.
    let programID: UUID?
    var programHeader: AnyView? = nil

    @Environment(GeorgeStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toasts
    @Environment(LiveWorkoutController.self) private var live
    @Query private var templates: [WorkoutTemplate]
    @AppStorage("templateSort") private var sort: TemplateSort = .manual
    @State private var query = ""
    @State private var tokens: [SearchToken] = []
    @State private var logPastFor: WorkoutTemplate?
    /// Mac: rows ⌘-clicked or ⇧-clicked (the Delete key works on all of them).
    @State private var listSelection = Set<DetailItem>()

    var body: some View {
        NavList(selection: $listSelection) {
            if let programHeader {
                Section { programHeader }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            }
            if programID == nil {
                ForEach(groupedByProgram) { group in
                    Section {
                        ForEach(group.templates) { template in row(template) }
                    } header: {
                        Text(group.name)
                            .foregroundStyle(Ink.secondary)
                    }
                }
            } else {
                Section {
                    ForEach(sorted) { template in row(template) }
                        // Only the whole list: a filtered one would number its rows from 0 and pull
                        // them ahead of the hidden ones (the program's rotation order).
                        .onMove(perform: sort == .manual && query.isEmpty && tokens.isEmpty ? move : nil)
                } header: {
                    if !sorted.isEmpty { Text("Templates").foregroundStyle(Ink.secondary) }
                } footer: {
                    if !sorted.isEmpty {
                        Text("Tap ▶︎ to start a workout. It's named automatically (e.g. “W44: 3 UPPER - 29.10”) and saved under History.")
                            .foregroundStyle(Ink.secondary)
                    }
                }
            }
        }
        #if os(macOS)
        // The Delete key: the selected template(s) go, with Undo.
        .onDeleteCommand(perform: deleteSelected)
        #endif
        .groupedList()
        .navigationTitle(programID == nil ? "All Templates" : "Templates")
        .searchable(text: $query, tokens: $tokens, prompt: "Search templates and exercises") { token in
            Label(token.title, systemImage: token.symbol)
        }
        .searchSuggestions {
            if query.isEmpty {
                ForEach(Array(Set(scoped.map(\.kind))).sorted().map { SearchToken.kind($0) }.filter { !tokens.contains($0) }) { token in
                    Label(token.title, systemImage: token.symbol).searchCompletion(token)
                }
            }
        }
        .overlay {
            if filtered.isEmpty {
                // A search (words or a token) that finds nothing is the system's search state; only a
                // list with no templates at all gets George and the way in.
                if !query.isEmpty || !tokens.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    ListEmptyState(kind: .noTemplates, systemImage: "square.on.square", action: newTemplate,
                                   importTitle: "Import Plan", onImport: { router.showImport = true })
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .georgeTrailing) {
                Menu {
                    Picker("Sort By", selection: $sort) {
                        ForEach(TemplateSort.allCases) { Text($0.title).tag($0) }
                    }
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                }
                .help("Sort templates")
                // In a program: straight to a new template there. All Templates: the same + as History.
                Button {
                    if programID == nil { router.showCreate = true } else { newTemplate() }
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel(programID == nil ? "Create" : "New Template")
                .help(programID == nil ? "Create" : "New Template")
            }
        }
        .sheet(item: $logPastFor) { template in
            NavigationStack { LogPastWorkoutSheet(template: template) }
        }
    }

    private func row(_ template: WorkoutTemplate) -> some View {
        DetailLink(.template(template.id)) {
            // Grouped by program already – no program label on the rows.
            TemplateRow(template: template, isSelected: router.detail == .template(template.id)) {
                store.requestStart(template, live: live, toasts: toasts)
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button {
                store.requestStart(template, live: live, toasts: toasts)
            } label: {
                Label("Start", systemImage: "play.fill")
            }
            .tint(.green)
            Button {
                let session = store.makeSession(from: template, date: Date(), start: false)
                router.open(.session(session.id))
            } label: {
                Label("Plan Today", systemImage: "calendar.badge.plus")
            }
            // An action: the action orange (the 1.5 blue was the accent), on a fill that keeps the
            // swipe's white label readable in dark mode.
            .tint(Tone.swipeAction)
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                router.close(.template(template.id))
                store.trash(template, toasts: toasts)
            } label: {
                Label("Delete", systemImage: "trash")
            }
            Button {
                let copy = store.duplicate(template)
                router.open(.template(copy.id))
            } label: {
                Label("Duplicate", systemImage: "plus.square.on.square")
            }
            .tint(.indigo)
        }
        .contextMenu {
            TemplateMenuItems(template: template, logPastFor: $logPastFor)
        } preview: {
            WorkoutPreview(template: template)
        }
        .draggable("template:\(template.id.uuidString)")
    }

    private var scoped: [WorkoutTemplate] {
        guard let programID else { return templates }
        return templates.filter { $0.program?.id == programID }
    }

    private var filtered: [WorkoutTemplate] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        return scoped.filter { template in
            if !tokens.allSatisfy({ $0.matches(template) }) { return false }
            guard !words.isEmpty else { return true }
            let haystack = [template.name, template.subtitle, template.notes, template.exerciseNames, template.tagsRaw]
                .joined(separator: " ").lowercased()
            return words.allSatisfy { haystack.contains($0) }
        }
    }

    private var sorted: [WorkoutTemplate] {
        switch sort {
        case .manual:
            return filtered.sorted { $0.sortIndex != $1.sortIndex ? $0.sortIndex < $1.sortIndex : $0.createdAt < $1.createdAt }
        case .name:
            return filtered.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .lastUsed:
            return filtered.sorted { ($0.lastUsedAt ?? .distantPast) > ($1.lastUsedAt ?? .distantPast) }
        case .updated:
            return filtered.sorted { $0.updatedAt > $1.updatedAt }
        case .priority:
            return filtered.sorted { $0.priorityRaw > $1.priorityRaw }
        }
    }

    private struct ProgramGroup: Identifiable {
        var id: String { name }
        var name: String
        var templates: [WorkoutTemplate]
    }

    private var groupedByProgram: [ProgramGroup] {
        let dict = Dictionary(grouping: sorted) { $0.program?.name ?? "No Program" }
        return dict.keys.sorted().map { ProgramGroup(name: $0, templates: dict[$0] ?? []) }
    }

    private func move(from source: IndexSet, to destination: Int) {
        var ordered = sorted
        ordered.move(fromOffsets: source, toOffset: destination)
        store.reorder(ordered)
    }

    #if os(macOS)
    /// The Delete key: the ⌘-clicked templates, or the one shown. Their logged workouts stay.
    private func deleteSelected() {
        var ids = Set(listSelection.compactMap { item -> UUID? in
            if case .template(let id) = item { return id }
            return nil
        })
        if ids.count < 2 {
            guard case .template(let id) = router.detail else { return }
            ids = [id]
        }
        let chosen = templates.filter { ids.contains($0.id) }
        guard !chosen.isEmpty else { return }
        for template in chosen { router.close(.template(template.id)) }
        listSelection.removeAll()
        if chosen.count == 1, let template = chosen.first {
            store.trash(template, toasts: toasts)
        } else {
            // One change, one Undo.
            for template in chosen { store.delete(template) }
            toasts.show("Deleted \(chosen.count) templates", symbol: "trash.fill", undo: store.undoLastChange())
        }
    }
    #endif

    /// Name, type and program first (the create sheet's New Template) – backing out leaves no empty
    /// "New Workout" in the rotation.
    private func newTemplate() {
        router.newTemplateProgramID = programID
        router.createStep = .newTemplate
        router.showCreate = true
    }
}

/// A program folder: header with stats, a Templates / Workouts switch.
struct ProgramView: View {
    let programID: UUID
    @Environment(GeorgeStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(LiveWorkoutController.self) private var live
    @Query private var programs: [Program]
    @AppStorage("programMode") private var mode: ProgramMode = .templates
    @State private var editing = false
    @State private var exportText: String?

    enum ProgramMode: String, CaseIterable, Identifiable {
        case templates, workouts
        var id: String { rawValue }
        var title: String { self == .templates ? "Templates" : "Workouts" }
    }

    var body: some View {
        if let program = programs.first(where: { $0.id == programID }) {
            content(program)
                .navigationTitle(program.name)
                .toolbar {
                    ToolbarItem(placement: .georgeTrailing) {
                        Menu {
                            Button { editing = true } label: { Label("Edit Program…", systemImage: "pencil") }
                            Button { store.setActive(program) } label: { Label("Set as Active Program", systemImage: "star") }
                            Button { router.showImport = true } label: { Label("Import CSV…", systemImage: "square.and.arrow.down") }
                            Button { exportText = store.exportCSV(for: program) } label: { Label("Export as CSV…", systemImage: "square.and.arrow.up") }
                        } label: {
                            Image(systemName: "ellipsis")
                        }
                        .help("Program options")
                    }
                }
                .sheet(isPresented: $editing) {
                    NavigationStack { ProgramEditorSheet(program: program) }
                }
                .sheet(item: Binding(get: { exportText.map { ExportPayload(text: $0, name: program.name) } }, set: { if $0 == nil { exportText = nil } })) { payload in
                    ExportSheet(payload: payload)
                }
        } else {
            MessageView(title: "Program not found", systemImage: "folder")
        }
    }

    @ViewBuilder
    private func content(_ program: Program) -> some View {
        let header = AnyView(ProgramHeader(program: program, mode: $mode))
        switch mode {
        case .templates:
            TemplateListView(programID: program.id, programHeader: header)
        case .workouts:
            SessionListView(scope: .program(program.id), programHeader: header)
        }
    }
}

struct ProgramHeader: View {
    let program: Program
    @Binding var mode: ProgramView.ProgramMode
    @Environment(GeorgeStore.self) private var store
    @State private var showPlan = false

    var body: some View {
        let calendar = store.calendar
        let thisWeek = program.performedSessions.filter { calendar.weekStart(for: $0.date) == calendar.weekStart(for: Date()) }.count
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                IconTile(symbol: program.symbol, tint: Color(hex: program.colorHex), size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    if !program.subtitle.isEmpty {
                        Text(program.subtitle).font(.subheadline).foregroundStyle(Ink.secondary)
                    }
                    HStack(spacing: Space.xs) {
                        Label("\(program.templates?.count ?? 0)", systemImage: "square.on.square")
                        Label("\(program.performedSessions.count)", systemImage: "checkmark.circle")
                        Label("\(thisWeek) this week", systemImage: "calendar")
                    }
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
                }
                Spacer()
                if store.settings.activeProgramID == program.id {
                    // A quiet mark: the accent stays for actions and "done".
                    Chip(text: "Active", systemImage: "checkmark.circle.fill", tint: Ink.secondary)
                }
            }
            // A plan with only the import's keys has no weeks to show.
            if let plan = program.plan, plan.shapesSessions {
                planLine(plan)
            }
            Picker("Show", selection: $mode) {
                ForEach(ProgramView.ProgramMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .padding(.vertical, Space.xs)
        .padding(.horizontal, Space.xxs)
        .sheet(isPresented: $showPlan) {
            WeekPlanView(programID: program.id)
        }
    }

    /// A program with a multi-week plan: where it stands ("Week 9 of 12 · 25–31 Jan") and its Plan screen.
    private func planLine(_ plan: ProgramPlan) -> some View {
        HStack(spacing: Space.xs) {
            Label(PlanText.programLine(plan: plan, on: Date(), calendar: store.calendar), systemImage: "calendar")
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
            Spacer(minLength: Space.xxs)
            // Content sits on plain grounds: no glass in a list header.
            Button("Plan") { showPlan = true }
                .buttonStyle(.georgeSecondary)
        }
    }
}

struct ExportPayload: Identifiable {
    var id: String { name }
    var text: String
    var name: String
}

/// Shows exported CSV with share/copy options.
struct ExportSheet: View {
    let payload: ExportPayload
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(payload.text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .groundedListBackground()
            .navigationTitle("\(payload.name).csv")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    ShareLink(item: CSVDocument(text: payload.text, name: payload.name), preview: SharePreview("\(payload.name).csv"))
                }
            }
        }
        .macSheet(width: 640, height: 700)
    }
}

/// Transferable CSV file for ShareLink / Files export.
struct CSVDocument: Transferable {
    let text: String
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { document in
            let safeName = document.name.replacingOccurrences(of: "/", with: "-")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).csv")
            try document.text.write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
        }
    }
}
