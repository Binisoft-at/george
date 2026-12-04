import SwiftUI
import BinisoftKit
import SwiftData
import GeorgeCore

/// Workouts tab: every logged and planned workout, filtered by a segmented control.
struct WorkoutsTabView: View {
    @Environment(Router.self) private var router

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
                .padding(.vertical, 4)
            ),
            title: "Workouts"
        )
    }
}

/// Plans tab: the active program up front, all programs, templates and the exercise library.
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
        List {
            // In the list, not over it: the Library rows below stay visible and tappable.
            if programs.isEmpty {
                Section {
                    EmptyStateView(
                        title: "No Programs Yet",
                        message: "Programs hold your templates, like “Gym – Hypertrophy” or “Bands – Tennis”.",
                        symbol: "square.stack.3d.up",
                        createTitle: "New Program",
                        onCreate: { router.showNewProgram = true },
                        onImport: { router.showImport = true }
                    )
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
                    Spacer()
                    if programs.contains(where: \.isArchived) {
                        Button(showArchived ? "Hide Archived" : "Show Archived") { showArchived.toggle() }
                            .font(.caption)
                            .buttonStyle(.borderless)
                    }
                }
            } footer: {
                Text("A program is a folder of templates (your reusable workouts). The active program drives “Up next”.")
            }

            Section("Library") {
                ScreenLink(.templates) {
                    HStack {
                        Label("All Templates", systemImage: "square.on.square")
                        Spacer()
                        Text("\(templates.count)").foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                ScreenLink(.library) {
                    Label("Exercise Library", systemImage: "books.vertical")
                }
                // A route like the other lists: on iPad the chosen routine shows next to the list.
                ScreenLink(.routines) {
                    Label("Stretch & Yoga Routines", systemImage: "figure.yoga")
                }
                Button {
                    router.showImport = true
                } label: {
                    Label("Import CSV…", systemImage: "square.and.arrow.down")
                }
            }
        }
        .groupedList()
        .navigationTitle("Plans")
        .toolbar {
            ToolbarItem(placement: .georgeTrailing) {
                Menu {
                    Button { router.request(.newTemplate) } label: { Label("New Template", systemImage: "square.on.square") }
                    Button { router.showNewProgram = true } label: { Label("New Program", systemImage: "folder.badge.plus") }
                    Divider()
                    Button { router.showImport = true } label: { Label("Import CSV…", systemImage: "square.and.arrow.down") }
                } label: {
                    Image(systemName: "plus")
                }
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
            Text("Templates are deleted. Logged workouts are kept under Workouts.")
        }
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
        HStack(spacing: 12) {
            IconTile(symbol: program.symbol, tint: Color(hex: program.colorHex), size: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(program.name).font(.headline).lineLimit(1)
                    if isActive {
                        Text("ACTIVE")
                            .font(.system(size: 9, weight: .heavy))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .foregroundStyle(Color.accentColor)
                            .background(Color.accentColor.opacity(0.15), in: Capsule())
                    }
                    if program.isPinned {
                        Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Text("\(program.templates?.count ?? 0) templates · \(program.performedSessions.count) workouts")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .opacity(program.isArchived ? 0.5 : 1)
        .padding(.vertical, 2)
    }
}

/// The active program with its templates as start-able cards, and "Plan this week".
struct ActiveProgramCard: View {
    let program: Program
    @Environment(GeorgeStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(LiveWorkoutController.self) private var live
    @Environment(HealthKitManager.self) private var health
    @State private var showPlanWeek = false

    var body: some View {
        let tint = Color(hex: program.colorHex)
        VStack(alignment: .leading, spacing: 14) {
            Button {
                router.show(.program(program.id))
            } label: {
                HStack(spacing: Space.s) {
                    IconTile(symbol: program.symbol, tint: tint, size: 48, filled: true)
                    VStack(alignment: .leading, spacing: 3) {
                        Eyebrow(text: "Active program")
                        Text(program.name)
                            .font(.title2.weight(.bold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text(weekLine)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 28, height: 28)
                        .background(Color.primary.opacity(0.06), in: Circle())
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
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            } else {
                // Two and a half cards fit: the half one says the row scrolls; nothing spills over
                // the card's edge.
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(templates) { template in
                            TemplateCard(template: template)
                                .containerRelativeFrame(.horizontal, count: 5, span: 2, spacing: 10)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.vertical, 2)
                }
                .scrollTargetBehavior(.viewAligned)
                Button {
                    showPlanWeek = true
                } label: {
                    Label("Plan This Week", systemImage: "calendar.badge.plus")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
            }
        }
        .padding(Space.l)
        .heroSurface(tint: tint, symbol: program.symbol)
        .sheet(isPresented: $showPlanWeek) {
            PlanWeekSheet()
        }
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

/// Small card: tap to open, ▶︎ to start.
struct TemplateCard: View {
    let template: WorkoutTemplate
    @Environment(GeorgeStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(LiveWorkoutController.self) private var live
    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        let tint = Color(hex: template.displayColorHex)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                IconTile(symbol: template.kind.symbol, tint: tint, size: 30)
                Spacer()
                Button {
                    store.requestStart(template, live: live, toasts: toasts)
                } label: {
                    Image(systemName: "play.fill")
                        .font(.caption.weight(.bold))
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .accessibilityLabel("Start \(template.name)")
            }
            Text(template.name.isEmpty ? "Untitled" : template.name)
                .font(.headline)
                .lineLimit(1)
            Text(template.subtitle.isEmpty ? template.summaryLine : template.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: true)
        }
        .padding(12)
        // The width comes from the row (two and a half cards per row).
        .frame(maxWidth: .infinity, alignment: .leading)
        // A card of its own on the program's tinted hero: the card colour with a breath of the tint.
        .background {
            ZStack {
                Color.cardBackground
                LinearGradient(colors: [tint.opacity(0.14), tint.opacity(0.03)], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .clipShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        }
        .overlay {
            RoundedRectangle(cornerRadius: Radius.tile, style: .continuous).strokeBorder(tint.opacity(0.18), lineWidth: 0.75)
        }
        .contentShape(RoundedRectangle(cornerRadius: Radius.tile, style: .continuous))
        .onTapGesture { router.open(.template(template.id)) }
    }
}

/// Insights tab: Muscles, Progress (stats & records) and Streak behind one segmented control.
struct InsightsView: View {
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var router = router
        Group {
            switch router.insights {
            case .muscles: MusclesView()
            case .progress: StatsView()
            case .energy: EnergyView()
            case .streak: StreakView()
            }
        }
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Insights", selection: $router.insights) {
                    ForEach(InsightsSection.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 360)
            }
        }
    }
}

/// Search tab: everything at once — workouts, templates, programs and exercises. Browses when empty.
/// On an iPad at regular width the results are a list with the chosen one next to it
/// (`SplitTabStack`), like Workouts and Plans.
struct SearchView: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(ExerciseLibrary.self) private var library
    /// Everything but workouts in progress: a running workout saves on every set, and the search isn't
    /// fetched again for that (those in progress come from the store, see `allSessions`).
    @Query(filter: #Predicate<WorkoutSession> { $0.statusRaw != "active" }) private var stored: [WorkoutSession]
    @Query private var templates: [WorkoutTemplate]
    @Query(sort: \Program.sortIndex) private var programs: [Program]
    @Query private var customExercises: [UserExercise]
    @State private var query = ""
    /// `query` once typing pauses: the whole history isn't searched again on every keystroke.
    @State private var searched = ""

    /// The stored workouts plus those in progress (fetched by status, 0–2 rows), as the Workouts list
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
            if found?.isEmpty == true {
                ContentUnavailableView.search(text: searched)
            }
        }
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
