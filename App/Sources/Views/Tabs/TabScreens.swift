import SwiftUI
import BinisoftKit
import SwiftData
import GeorgeCore

/// History tab: every logged and planned workout, filtered by a segmented control. It opens on Done
/// and keeps the chosen filter for the scene.
struct WorkoutsTabView: View {
    @Environment(Router.self) private var router
    @SceneStorage("history.filter") private var storedFilter = WorkoutsFilter.done.rawValue
    @State private var restored = false

    var body: some View {
        @Bindable var router = router
        SessionListView(
            scope: router.workoutsFilter.scope,
            programHeader: AnyView(
                Picker("Show", selection: $router.workoutsFilter) {
                    ForEach(WorkoutsFilter.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.vertical, Space.xxs)
            ),
            title: "History"
        )
        .onAppear(perform: restoreFilter)
        .onChange(of: router.workoutsFilter) { _, filter in
            storedFilter = filter.rawValue
        }
    }

    /// Once per scene: the router starts on Done, so the stored filter comes back – unless another
    /// screen already asked for one ("Planned Workouts" in Search), which then is the one kept.
    private func restoreFilter() {
        guard !restored else { return }
        restored = true
        if router.workoutsFilter == .done, let stored = WorkoutsFilter(rawValue: storedFilter) {
            router.workoutsFilter = stored
        } else {
            storedFilter = router.workoutsFilter.rawValue
        }
    }
}

/// Programs tab: the active program's rotation up front, all programs, templates and the exercise library.
struct PlansView: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toasts
    @Query(sort: \Program.sortIndex) private var programs: [Program]
    @Query private var templates: [WorkoutTemplate]
    @State private var showArchived = false
    @State private var editingProgram: Program?
    @State private var programToDelete: Program?

    var body: some View {
        let _ = store.revision
        GroundedList {
            // In the list, not over it: the Library rows below stay visible and tappable.
            if programs.isEmpty {
                Section {
                    noProgramsYet
                        .listRowBackground(Color.clear)
                }
            }
            if let active = store.activeProgram {
                Section {
                    ActiveProgramCard(program: active)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
            }

            Section {
                ForEach(visiblePrograms) { program in
                    ScreenLink(.program(program.id)) {
                        ProgramRow(program: program, isActive: store.settings.activeProgramID == program.id)
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { programToDelete = program } label: { Label("Delete", systemImage: "trash") }
                        Button { editingProgram = program } label: { Label("Edit", systemImage: "pencil") }
                            .tint(.indigo)
                    }
                    .swipeActions(edge: .leading) {
                        Button { store.setActive(program) } label: { Label("Set Active", systemImage: "star") }
                            .tint(.orange)
                    }
                    .contextMenu { menu(for: program) }
                }
                Button {
                    router.showNewProgram = true
                } label: {
                    Label("New Program", systemImage: "folder.badge.plus")
                }
            } header: {
                HStack {
                    Text("Programs")
                        .foregroundStyle(Ink.secondary)
                    Spacer()
                    if programs.contains(where: \.isArchived) {
                        Button(showArchived ? "Hide Archived" : "Show Archived") { showArchived.toggle() }
                            .font(.caption)
                            .buttonStyle(.borderless)
                    }
                }
            } footer: {
                Text("A program is a folder of templates (your reusable workouts). The active program decides what Today suggests next.")
                    .foregroundStyle(Ink.secondary)
            }

            Section {
                // Navigation rows: neutral icons (the accent stays for actions, like Import below).
                ScreenLink(.templates) {
                    HStack {
                        Label {
                            Text("All Templates")
                        } icon: {
                            Image(systemName: "square.on.square").foregroundStyle(Ink.secondary)
                        }
                        Spacer()
                        Text("\(templates.count)").foregroundStyle(Ink.secondary).monospacedDigit()
                    }
                }
                ScreenLink(.library) {
                    Label {
                        Text("Exercise Library")
                    } icon: {
                        Image(systemName: "books.vertical").foregroundStyle(Ink.secondary)
                    }
                }
                // A route like the other lists: on iPad the chosen routine shows next to the list.
                ScreenLink(.routines) {
                    Label {
                        Text("Stretch & Yoga Routines")
                    } icon: {
                        Image(systemName: "figure.yoga").foregroundStyle(Ink.secondary)
                    }
                }
                Button {
                    router.showImport = true
                } label: {
                    Label("Import CSV…", systemImage: "square.and.arrow.down")
                }
            } header: {
                Text("Library")
                    .foregroundStyle(Ink.secondary)
            }
        }
        .groupedList()
        .navigationTitle("Programs")
        .toolbar {
            // The same + as History: the Create sheet holds New Template, New Program and Import CSV.
            ToolbarItem(placement: .georgeTrailing) {
                Button {
                    router.showCreate = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Create")
            }
        }
        .sheet(item: $editingProgram) { program in
            NavigationStack { ProgramEditorSheet(program: program) }
        }
        .confirmationDialog(
            "Delete “\(programToDelete?.name ?? "")”?",
            isPresented: Binding(get: { programToDelete != nil }, set: { if !$0 { programToDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete Program and Templates", role: .destructive) {
                if let programToDelete { store.trash(programToDelete, toasts: toasts) }
                programToDelete = nil
            }
        } message: {
            Text("Templates are deleted. Logged workouts are kept under History.")
        }
    }

    /// George helps you start: New Program is the screen's one primary, and Import stays next to
    /// it (every empty screen offers to bring your own data).
    private var noProgramsYet: some View {
        let copy = BuddyCopy.emptyState(.noPrograms)
        return VStack(spacing: Space.xs) {
            BuddyEmptyState(title: copy.title, message: copy.message, systemImage: "square.stack.3d.up",
                            actionTitle: copy.actionTitle) {
                router.showNewProgram = true
            }
            Button {
                router.showImport = true
            } label: {
                Label("Import My Plan", systemImage: "square.and.arrow.down")
            }
            .buttonStyle(.georgeSecondary)
            // Under the primary, inside the empty state's bottom margin.
            .padding(.top, -Space.m)
            .padding(.bottom, Space.m)
        }
        .frame(maxWidth: .infinity)
    }

    private var visiblePrograms: [Program] {
        programs
            .filter { showArchived || !$0.isArchived }
            .sorted { lhs, rhs in
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
                return lhs.sortIndex < rhs.sortIndex
            }
    }

    @ViewBuilder
    private func menu(for program: Program) -> some View {
        Button { store.setActive(program) } label: { Label("Set as Active Program", systemImage: "star") }
        Button { editingProgram = program } label: { Label("Edit…", systemImage: "pencil") }
        Button {
            program.isPinned.toggle()
            store.save()
        } label: { Label(program.isPinned ? "Unpin" : "Pin", systemImage: "pin") }
        Button {
            let copy = store.duplicate(program)
            router.show(.program(copy.id))
        } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
        Button {
            program.isArchived.toggle()
            store.save()
        } label: { Label(program.isArchived ? "Unarchive" : "Archive", systemImage: "archivebox") }
        Divider()
        Button(role: .destructive) { programToDelete = program } label: { Label("Delete…", systemImage: "trash") }
    }
}

struct ProgramRow: View {
    let program: Program
    var isActive = false

    var body: some View {
        HStack(spacing: Space.s) {
            IconTile(symbol: program.symbol, tint: Color(hex: program.colorHex), size: 40)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Space.xxs) {
                    Text(program.name).font(.headline).lineLimit(1)
                    // A quiet mark, not a badge: the accent stays for actions and "done".
                    if isActive {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(Ink.secondary)
                            .accessibilityLabel("Active")
                    }
                    if program.isPinned {
                        Image(systemName: "pin.fill").font(.caption2).foregroundStyle(Ink.secondary)
                            .accessibilityLabel("Pinned")
                    }
                }
                Text("\(program.templates?.count ?? 0) templates · \(program.performedSessions.count) workouts")
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
                    .lineLimit(1)
            }
        }
        .opacity(program.isArchived ? 0.5 : 1)
        .padding(.vertical, Space.xxs)
        .accessibilityElement(children: .combine)
    }
}

/// The active program: its whole rotation in order with the next one marked, a ▶︎ on each, and
/// "Plan Week".
struct ActiveProgramCard: View {
    let program: Program
    @Environment(GeorgeStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(HealthKitManager.self) private var health
    @State private var showPlanWeek = false

    /// Rows before "All n templates": a long rotation stays a card, not a second list.
    private static let maxRows = 6

    var body: some View {
        let tint = Color(hex: program.colorHex)
        VStack(alignment: .leading, spacing: Space.m) {
            Button {
                router.show(.program(program.id))
            } label: {
                HStack(spacing: Space.s) {
                    IconTile(symbol: program.symbol, tint: tint, size: 48, filled: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Eyebrow(text: "Active program")
                        Text(program.name)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(Ink.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text(weekLine)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Ink.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Ink.secondary)
                        .frame(width: 28, height: 28)
                        .background(Ink.primary.opacity(0.06), in: Circle())
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)

            let templates = program.orderedTemplates
            if templates.isEmpty {
                Button {
                    router.newTemplateProgramID = program.id
                    router.request(.newTemplate)
                } label: {
                    Label("Add the first template", systemImage: "plus")
                }
                .buttonStyle(.georgeSecondary(.rounded))
            } else {
                rotation(templates)
                Button {
                    showPlanWeek = true
                } label: {
                    Label("Plan Week", systemImage: "calendar.badge.plus")
                }
                .buttonStyle(.georgeSecondary(.rounded))
            }
        }
        .padding(Space.l)
        .heroSurface(tint: tint, symbol: program.symbol)
        .sheet(isPresented: $showPlanWeek) {
            PlanWeekSheet()
        }
    }

    /// The rotation in order. With more than `maxRows`, the window keeps the next template in view
    /// (one before it for context) and ends with "All n templates".
    @ViewBuilder
    private func rotation(_ templates: [WorkoutTemplate]) -> some View {
        let next = store.suggestedTemplate(in: program)
        let nextIndex = next.flatMap { next in templates.firstIndex { $0.id == next.id } }
        let start = Self.windowStart(count: templates.count, next: nextIndex)
        let shown = Array(Array(templates.enumerated()).dropFirst(start).prefix(Self.maxRows))
        VStack(spacing: 0) {
            ForEach(shown, id: \.element.id) { index, template in
                if index > start {
                    Divider().padding(.leading, RotationRow.textInset)
                }
                RotationRow(template: template, order: index + 1, isNext: template.id == next?.id)
            }
            if templates.count > Self.maxRows {
                Divider().padding(.leading, RotationRow.textInset)
                // A Button, not a ScreenLink: a link inside a list row would take over the whole row.
                Button {
                    router.show(.program(program.id))
                } label: {
                    HStack(spacing: Space.xs) {
                        Text("All \(templates.count) templates")
                        Spacer(minLength: Space.xs)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Ink.tertiary)
                            .accessibilityHidden(true)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Ink.primary)
                    .padding(.leading, RotationRow.textInset)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
            }
        }
    }

    private static func windowStart(count: Int, next: Int?) -> Int {
        guard count > maxRows, let next, next >= maxRows else { return 0 }
        return min(next - 1, count - maxRows)
    }

    /// The plan's units for its week, else the weekly goal as the streak counts it (days, not
    /// workouts – two workouts on one day are one day, and so are Health workouts).
    private var weekLine: String {
        if let units = store.programWeekUnitsLine() { return units }
        let week = store.streakSummary(healthEntries: health.externalWorkouts).thisWeek
        if week.status == .onBreak { return "Break week" }
        return "\(week.effectiveDays) of \(week.goal) days this week"
    }
}

/// One template of the active rotation: its place (or "Next"), the name over its meta, when it was
/// last done, and a quiet ▶︎. Tapping the row opens the template.
private struct RotationRow: View {
    let template: WorkoutTemplate
    let order: Int
    let isNext: Bool
    @Environment(GeorgeStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(LiveWorkoutController.self) private var live
    @Environment(ToastCenter.self) private var toasts

    /// Where the name starts (the place badge or the "Next" pill, and its gap); the dividers start here too.
    static let textInset: CGFloat = 48

    var body: some View {
        let name = template.name.isEmpty ? "Untitled" : template.name
        let meta = metaLine
        let last = lastLine
        HStack(spacing: Space.xs) {
            Button {
                router.open(.template(template.id))
            } label: {
                HStack(spacing: 0) {
                    marker
                        .frame(width: Self.textInset, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name)
                            .font(.headline)
                            .foregroundStyle(Ink.primary)
                            .lineLimit(1)
                        Text(meta)
                            .font(.footnote)
                            .foregroundStyle(Ink.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: Space.xs)
                    Text(last)
                        .font(.footnote)
                        .foregroundStyle(Ink.secondary)
                        .lineLimit(1)
                        .fixedSize()
                }
                .frame(minHeight: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(RowFormat.spoken([isNext ? "Next" : "Number \(order)", name, meta, last]))

            Button {
                store.requestStart(template, live: live, toasts: toasts)
            } label: {
                Label("Start \(name)", systemImage: "play.fill")
            }
            .buttonStyle(.georgeIcon)
        }
    }

    /// The place in the rotation on the raised ground, or "Next" in the template's colour.
    @ViewBuilder
    private var marker: some View {
        if isNext {
            let tint = Color(hex: template.displayColorHex)
            Text("Next")
                .font(.caption2.weight(.bold))
                .foregroundStyle(Ink.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, Space.xxs + 2)
                .frame(minHeight: 20)
                .background(tint.opacity(0.22), in: Capsule())
                .overlay(Capsule().strokeBorder(tint.opacity(0.55), lineWidth: 1))
        } else {
            Text("\(order)")
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(Ink.secondary)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Ground.raised))
        }
    }

    /// "W9 · FULL BODY C · ~110 min" for a template of a plan, else "6 exercises · ~55 min".
    private var metaLine: String {
        if let line = store.startLine(for: template)?.text { return line }
        return RowFormat.nonEmpty(RowFormat.join([
            template.exerciseCount > 0 ? RowFormat.count(template.exerciseCount, "exercise") : nil,
            template.estimatedMinutes > 0 ? "~\(template.estimatedMinutes) min" : nil,
        ])) ?? "Empty"
    }

    /// From the latest performed workout: planning one also moves `lastUsedAt`, even to a day ahead.
    private var lastLine: String {
        guard let last = store.lastPerformedDate(of: template.id) else { return "New" }
        return "Last: \(RowFormat.date(last, calendar: store.calendar))"
    }
}

/// Progress tab: the overview of muscles, training, streak and energy. Each card pushes its full
/// screen, which keeps its own title and controls.
struct InsightsView: View {
    @Environment(Router.self) private var router

    var body: some View {
        ProgressOverview()
            #if os(iOS)
            // The same + as History and Programs (the Mac sidebar has its own Create menu).
            .toolbar {
                ToolbarItem(placement: .georgeTrailing) {
                    Button {
                        router.showCreate = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Create")
                    .help("Create")
                }
            }
            #endif
    }
}

/// Search tab: everything at once — workouts, templates, programs and exercises. Browses when empty.
/// On an iPad at regular width the results are a list with the chosen one next to it
/// (`SplitTabStack`), like History and Programs.
struct SearchView: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(ExerciseLibrary.self) private var library
    @Environment(Router.self) private var router
    /// Everything but workouts in progress: a running workout saves on every set, and the search isn't
    /// fetched again for that (those in progress come from the store, see `allSessions`).
    @Query(GeorgeStore.listDescriptor) private var stored: [WorkoutSession]
    @Query private var templates: [WorkoutTemplate]
    @Query(sort: \Program.sortIndex) private var programs: [Program]
    @Query private var customExercises: [UserExercise]
    @State private var query = ""
    /// `query` once typing pauses: the whole history isn't searched again on every keystroke.
    @State private var searched = ""

    /// The stored workouts plus those in progress (fetched by status, 0–2 rows), as the History list
    /// has them: a workout started or ended elsewhere comes through the revision.
    private var allSessions: [WorkoutSession] {
        let _ = store.revision
        return stored + store.activeSessions
    }

    var body: some View {
        let sessions = allSessions
        let words = searched.lowercased().split(separator: " ").map(String.init)
        // The program label only helps with more than one program.
        let showProgram = programs.filter { !$0.isArchived }.count > 1
        // Worked out once per keystroke, for the list and its "No Results".
        let found = words.isEmpty ? nil : results(for: words, sessions: sessions)
        NavList {
            if let found {
                if !found.templates.isEmpty {
                    Section("Templates") {
                        ForEach(found.templates) { template in
                            DetailLink(.template(template.id)) { TemplateRow(template: template, showProgram: showProgram) }
                        }
                    }
                }
                if !found.sessions.isEmpty {
                    Section("Workouts") {
                        ForEach(found.sessions) { session in
                            DetailLink(.session(session.id)) { SessionRow(session: session, showProgram: showProgram) }
                        }
                    }
                }
                if !found.programs.isEmpty {
                    Section("Programs") {
                        ForEach(found.programs) { program in
                            ScreenLink(.program(program.id)) { ProgramRow(program: program) }
                        }
                    }
                }
                if !found.exercises.isEmpty {
                    Section("Exercises") {
                        ForEach(found.exercises) { exercise in
                            DetailLink(.exercise(exercise.id)) {
                                HStack(spacing: 12) {
                                    ExerciseThumb(urls: library.imageURLs(for: exercise), symbol: exercise.displaySymbol, tint: exercise.kind.color, size: 40)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(exercise.name).font(.body.weight(.medium)).lineLimit(1)
                                        Text([exercise.kind.shortName, exercise.primary.first?.capitalized].compactMap { $0 }.joined(separator: " · "))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            } else {
                Section("Browse") {
                    ScreenLink(.library) { Label("Exercise Library", systemImage: "books.vertical.fill") }
                    ScreenLink(.templates) { Label("All Templates", systemImage: "square.on.square.fill") }
                    ScreenLink(.planned) { Label("Planned Workouts", systemImage: "calendar") }
                    ScreenLink(.favorites) { Label("Favorites", systemImage: "star.fill") }
                }
                let kinds = Array(Set(sessions.map(\.kind))).sorted()
                if !kinds.isEmpty {
                    Section("Workouts by Type") {
                        ForEach(kinds) { kind in
                            ScreenLink(.kind(kind.rawValue)) {
                                Label {
                                    Text(kind.displayName)
                                } icon: {
                                    Image(systemName: kind.symbol).foregroundStyle(kind.color)
                                }
                            }
                        }
                    }
                }
            }
        }
        .groupedList()
        .navigationTitle("Search")
        .searchable(text: $query, prompt: "Workouts, templates, exercises")
        .task(id: query) {
            // Cleared at once; typed text after a short pause (a newer keystroke cancels this one).
            if !query.isEmpty {
                try? await Task.sleep(for: .milliseconds(200))
                guard !Task.isCancelled else { return }
            }
            searched = query
        }
        .overlay {
            // No figure here: George stays off the keyboard (it's up while you search) – the
            // plain words and a symbol.
            if found?.isEmpty == true {
                let copy = BuddyCopy.emptyState(.noSearchResults)
                MessageView(title: "\(copy.title) for \u{201C}\(searched)\u{201D}", systemImage: "magnifyingglass",
                            message: copy.message)
            }
        }
        #if os(iOS)
        // The same + as History and Programs (the Mac sidebar has its own Create menu).
        .toolbar {
            ToolbarItem(placement: .georgeTrailing) {
                Button {
                    router.showCreate = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Create")
                .help("Create")
            }
        }
        #endif
    }

    private struct Results {
        var sessions: [WorkoutSession]
        var templates: [WorkoutTemplate]
        var programs: [Program]
        var exercises: [LibraryExercise]
        var isEmpty: Bool { sessions.isEmpty && templates.isEmpty && programs.isEmpty && exercises.isEmpty }
    }

    private func results(for words: [String], sessions: [WorkoutSession]) -> Results {
        Results(
            sessions: Array(sessions
                .filter { matches([$0.title, $0.subtitle, $0.notes, $0.exerciseNames, $0.tagsRaw], words) }
                .sorted { $0.date > $1.date }
                .prefix(8)),
            templates: Array(templates.filter { matches([$0.name, $0.subtitle, $0.notes, $0.exerciseNames, $0.tagsRaw], words) }.prefix(8)),
            programs: Array(programs.filter { matches([$0.name, $0.subtitle, $0.notes], words) }.prefix(5)),
            exercises: Array(library.search(searched, kind: nil, muscle: nil, equipment: nil, custom: customExercises).prefix(15))
        )
    }

    private func matches(_ fields: [String], _ words: [String]) -> Bool {
        let haystack = fields.joined(separator: " ").lowercased()
        return words.allSatisfy { haystack.contains($0) }
    }
}
