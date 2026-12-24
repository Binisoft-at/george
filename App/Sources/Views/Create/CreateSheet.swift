import SwiftUI
import BinisoftKit
import SwiftData
import GeorgeCore

/// Steps of the create sheet that can be opened directly (e.g. from Today's quick actions).
enum CreateStep: Hashable {
    case start
    case plan
    case logPast
    case logPastTemplate(UUID)
    case logActivity
    case newTemplate
}

/// One place to create anything, in four groups: start now, plan, log and build (templates,
/// programs, CSV import). Opens at half height; a step pushed from it takes the whole sheet.
struct WorkoutCreateSheet: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(LiveWorkoutController.self) private var live
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    /// George AI (optional): "Build with George" opens the builder chat.
    @Environment(GeorgeAIModel.self) private var ai: GeorgeAIModel?
    @State private var path: [CreateStep] = []
    @State private var showPlanWeek = false
    @State private var detent: PresentationDetent = .medium

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    startGroup
                    CreateGroup(title: "Plan") {
                        CreateRow(title: "Plan a Workout", subtitle: "Put a template on a day", symbol: "calendar.badge.clock", pushes: true) {
                            path.append(.plan)
                        }
                        CreateDivider()
                        CreateRow(title: "Plan Week", subtitle: "Your templates on the coming days", symbol: "calendar.badge.plus") {
                            showPlanWeek = true
                        }
                    }
                    CreateGroup(title: "Log") {
                        CreateRow(title: "Past Workout", subtitle: "Something you already did", symbol: "clock.arrow.circlepath", pushes: true) {
                            path.append(.logPast)
                        }
                        CreateDivider()
                        CreateRow(title: "Activity – just the time", subtitle: "Tennis, a run, a class", symbol: "figure.tennis", pushes: true) {
                            path.append(.logActivity)
                        }
                    }
                    CreateGroup(title: "Build") {
                        if let ai {
                            CreateRow(title: "Build with George", subtitle: "Say what you want – George drafts it, you add it", symbol: "sparkles") {
                                dismiss()
                                router.afterDismiss { ai.present(.build) }
                            }
                            CreateDivider()
                        }
                        CreateRow(title: "New Template", subtitle: "A reusable workout like UPPER", symbol: "square.on.square", pushes: true) {
                            path.append(.newTemplate)
                        }
                        CreateDivider()
                        CreateRow(title: "New Program", subtitle: "A folder of templates, e.g. a training block", symbol: "folder.badge.plus") {
                            dismiss()
                            router.afterDismiss { router.showNewProgram = true }
                        }
                        CreateDivider()
                        CreateRow(title: "Import CSV", subtitle: "A plan from a spreadsheet or an AI chat", symbol: "square.and.arrow.down") {
                            dismiss()
                            router.afterDismiss { router.showImport = true }
                        }
                    }

                    Label("Tip: templates live in programs. Start one and George names the workout for you, e.g. “W44: 3 UPPER - 31.10”.", systemImage: "lightbulb")
                        .font(.footnote)
                        .foregroundStyle(Ink.secondary)
                        .padding(.horizontal, 4)
                }
                .padding()
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(BrandBackdrop())
            .navigationTitle("Create")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .navigationDestination(for: CreateStep.self) { step in
                switch step {
                case .start:
                    TemplateChooser(title: "Start Workout", emptyTitle: "Empty Workout", onPick: { template in
                        let program = store.activeProgram
                        dismiss()
                        router.afterDismiss {
                            if let template {
                                store.requestStart(template, live: live, toasts: toasts)
                            } else {
                                live.requestStart(.empty(program: program, kind: nil, rescue: false))
                            }
                        }
                    })
                case .plan:
                    PlanWorkoutView()
                case .logPast:
                    TemplateChooser(title: "Log Past Workout", emptyTitle: nil, onJustTime: { path.append(.logActivity) }) { template in
                        if let template { path.append(.logPastTemplate(template.id)) }
                    }
                case .logPastTemplate(let id):
                    if let template = store.template(id: id) {
                        LogPastWorkoutSheet(template: template) { dismiss() }
                    }
                case .logActivity:
                    LogActivitySheet { dismiss() }
                case .newTemplate:
                    NewTemplateView { template in
                        dismiss()
                        router.afterDismiss {
                            router.pickExercisesFor = template.id
                            router.open(.template(template.id))
                        }
                    }
                }
            }
        }
        #if os(iOS)
        .presentationDetents([.medium, .large], selection: $detent)
        #endif
        // A step (a chooser, a form, a calendar) needs the whole height.
        .onChange(of: path) { _, steps in
            if !steps.isEmpty { detent = .large }
        }
        .toasts(toasts, bottomPadding: 24)
        .sheet(isPresented: $showPlanWeek) {
            PlanWeekSheet()
        }
        .onAppear {
            if let step = router.createStep {
                detent = .large
                path = [step]
                router.createStep = nil
            }
        }
    }

    /// Today's workout first – the same one, started the same way, as Today's Start – then an empty
    /// workout or any template.
    private var startGroup: some View {
        CreateGroup(title: "Start now") {
            if let next = store.nextWorkout() {
                CreateRow(title: "Start \(next.title)", subtitle: subtitle(of: next), symbol: "play.fill", leads: true) {
                    dismiss()
                    router.afterDismiss {
                        switch next {
                        case .planned(let session): live.requestStart(.session(session))
                        case .template(let template): store.requestStart(template, live: live, toasts: toasts)
                        }
                    }
                }
                CreateDivider()
            }
            CreateRow(title: "Empty Workout", subtitle: "Add exercises as you go", symbol: "bolt.fill") {
                let program = store.activeProgram
                dismiss()
                router.afterDismiss { live.requestStart(.empty(program: program, kind: nil, rescue: false)) }
            }
            CreateDivider()
            CreateRow(title: "From a Template", subtitle: "Any template, from any program", symbol: "square.stack.3d.up", pushes: true) {
                path.append(.start)
            }
        }
    }

    /// The workout's own subtitle, else what's in it.
    private func subtitle(of next: GeorgeStore.NextWorkout) -> String {
        switch next {
        case .planned(let session): return session.subtitle.isEmpty ? session.summaryLine : session.subtitle
        case .template(let template): return template.subtitle.isEmpty ? template.summaryLine : template.subtitle
        }
    }
}

/// A titled group of create actions on one card.
private struct CreateGroup<Rows: View>: View {
    let title: String
    @ViewBuilder let rows: () -> Rows

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Eyebrow(text: title)
                .padding(.leading, Space.xxs)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                rows()
            }
            .surface(Radius.card)
        }
    }
}

private struct CreateDivider: View {
    var body: some View {
        // Lined up with the titles, past the icon.
        Divider().padding(.leading, 56)
    }
}

/// One action: a 32-pt icon, a title and a one-line subtitle; a chevron when it opens a step in the
/// sheet. `leads` marks the one start that matters most (the accent icon).
private struct CreateRow: View {
    let title: String
    let subtitle: String
    let symbol: String
    var pushes = false
    var leads = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s) {
                IconTile(symbol: symbol, tint: leads ? Color.accentColor : Color.secondary, size: 32, filled: leads)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(Ink.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if pushes {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Ink.tertiary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, Space.s)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Pick a template (active program first). `emptyTitle` adds an "empty workout" choice on top,
/// `onJustTime` a "No template – just time" row (Log Activity).
struct TemplateChooser: View {
    let title: String
    let emptyTitle: String?
    var onJustTime: (() -> Void)? = nil
    let onPick: (WorkoutTemplate?) -> Void

    @Environment(GeorgeStore.self) private var store
    @Query private var templates: [WorkoutTemplate]
    @State private var query = ""

    var body: some View {
        GroundedList {
            if let onJustTime, query.isEmpty {
                Section {
                    Button(action: onJustTime) {
                        Label("No template – just time", systemImage: "stopwatch")
                            .font(.body.weight(.semibold))
                    }
                } footer: {
                    Text("Tennis, a run, a class: the kind, how long and how hard.")
                }
            }
            if let emptyTitle, query.isEmpty {
                Section {
                    Button {
                        onPick(nil)
                    } label: {
                        Label(emptyTitle, systemImage: "plus.square.dashed")
                            .font(.body.weight(.semibold))
                    }
                } footer: {
                    Text("Starts with nothing — add exercises as you go.")
                }
            }
            ForEach(groups, id: \.title) { group in
                Section(group.title) {
                    ForEach(group.templates) { template in
                        Button {
                            onPick(template)
                        } label: {
                            TemplateRow(template: template)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if templates.isEmpty {
                Section {
                    Text("No templates yet. Create one with “New Template”, or import a CSV.")
                        .foregroundStyle(Ink.secondary)
                }
            }
        }
        .groupedList()
        .navigationTitle(title)
        .inlineTitle()
        .searchable(text: $query, prompt: "Search templates")
    }

    private struct TemplateGroup {
        var title: String
        var templates: [WorkoutTemplate]
    }

    private var groups: [TemplateGroup] {
        let words = query.lowercased().split(separator: " ").map(String.init)
        let matching = templates.filter { template in
            guard !words.isEmpty else { return true }
            let haystack = [template.name, template.subtitle, template.exerciseNames, template.program?.name ?? ""].joined(separator: " ").lowercased()
            return words.allSatisfy { haystack.contains($0) }
        }
        let activeID = store.activeProgram?.id
        let byProgram = Dictionary(grouping: matching) { $0.program?.id }
        var result: [TemplateGroup] = []
        if let activeID, let active = byProgram[activeID], !active.isEmpty {
            result.append(TemplateGroup(title: "\(store.activeProgram?.name ?? "Active") · active", templates: sorted(active)))
        }
        let others = byProgram
            .filter { $0.key != activeID }
            .map { (name: $0.value.first?.program?.name ?? "No Program", templates: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        for other in others {
            result.append(TemplateGroup(title: other.name, templates: sorted(other.templates)))
        }
        return result
    }

    private func sorted(_ templates: [WorkoutTemplate]) -> [WorkoutTemplate] {
        templates.sorted { $0.sortIndex != $1.sortIndex ? $0.sortIndex < $1.sortIndex : $0.createdAt < $1.createdAt }
    }
}

/// Plan a template (or an empty workout) for a day. Stays open after "Plan" (with a toast), so several
/// days can be planned in a row; the template follows the chosen day until one is picked by hand.
struct PlanWorkoutView: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(ToastCenter.self) private var toasts
    @Query private var templates: [WorkoutTemplate]
    @State private var date = Date()
    @State private var templateID: UUID?
    @State private var pickedByHand = false
    @State private var didLoad = false

    var body: some View {
        GroundedForm {
            Section {
                DatePicker("Day", selection: $date, displayedComponents: [.date])
                    .datePickerStyle(.graphical)
            }
            Section {
                Picker("Template", selection: Binding(get: { templateID }, set: { templateID = $0; pickedByHand = true })) {
                    Text("Empty workout").tag(UUID?.none)
                    ForEach(groups, id: \.title) { group in
                        Section(group.title) {
                            ForEach(group.templates) { template in
                                Text(template.name).tag(Optional(template.id))
                            }
                        }
                    }
                }
                #if os(iOS)
                .pickerStyle(.navigationLink)
                #endif
            } header: {
                Text("Workout")
            } footer: {
                // A template of a plan: the week it runs that day.
                if let template = store.template(id: templateID), let line = store.weekLine(for: template, on: date) {
                    Text(line.text)
                }
            }
        }
        .navigationTitle("Plan Workout")
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Plan") { plan() }
                    .fontWeight(.semibold)
            }
        }
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            templateID = store.suggestedTemplate(in: store.activeProgram, on: date)?.id
        }
        .onChange(of: date) { _, newDate in
            guard !pickedByHand else { return }
            templateID = store.suggestedTemplate(in: store.activeProgram, on: newDate)?.id
        }
    }

    private struct TemplateGroup {
        var title: String
        var templates: [WorkoutTemplate]
    }

    /// The active program first, then the others by name.
    private var groups: [TemplateGroup] {
        let activeID = store.activeProgram?.id
        let sorted = templates.sorted { $0.sortIndex != $1.sortIndex ? $0.sortIndex < $1.sortIndex : $0.createdAt < $1.createdAt }
        let byProgram = Dictionary(grouping: sorted) { $0.program?.id }
        var result: [TemplateGroup] = []
        if let activeID, let active = byProgram[activeID], !active.isEmpty {
            result.append(TemplateGroup(title: "\(store.activeProgram?.name ?? "Active") · active", templates: active))
        }
        let others = byProgram
            .filter { $0.key != activeID }
            .map { (name: $0.value.first?.program?.name ?? "No Program", templates: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        for other in others { result.append(TemplateGroup(title: other.name, templates: other.templates)) }
        return result
    }

    private func plan() {
        let session: WorkoutSession
        if let template = store.template(id: templateID) {
            session = store.makeSession(from: template, date: date, start: false)
        } else {
            session = store.makeEmptySession(program: store.activeProgram, start: false, date: date)
        }
        Haptics.success()
        let day = store.calendar.isDateInToday(date) ? "today" : date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        toasts.show("Planned \(store.displayName(of: session)) for \(day)", symbol: "calendar.badge.checkmark") {
            store.removePlanned([session])
        }
        pickedByHand = false
    }
}

/// Name, type and program for a new template; exercises are picked right after.
struct NewTemplateView: View {
    let onCreate: (WorkoutTemplate) -> Void
    @Environment(GeorgeStore.self) private var store
    @Environment(Router.self) private var router
    @Query(sort: \Program.sortIndex) private var programs: [Program]
    @State private var name = ""
    @State private var focus = ""
    @State private var kind: WorkoutKind = .gym
    @State private var programID: UUID?
    @FocusState private var nameFocused: Bool

    var body: some View {
        GroundedForm {
            Section {
                TextField("Name, e.g. UPPER", text: $name)
                    .font(.title3.weight(.semibold))
                    .focused($nameFocused)
                    .capitalizeCharacters()
                TextField("Focus (optional), e.g. UPPER BODY + SHOULDER HEALTH", text: $focus, axis: .vertical)
            } footer: {
                Text("Workouts started from it are named automatically, e.g. “W44: 3 \(name.isEmpty ? "UPPER" : name) - 31.10”.")
            }
            Section("Type") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                    ForEach(WorkoutKind.presets) { option in
                        Button {
                            kind = option
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: option.symbol).font(.title3)
                                Text(option.shortName).font(.caption.weight(.semibold)).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .foregroundStyle(kind == option ? Color.white : option.color)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(kind == option ? option.color : option.color.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
            Section("Program") {
                Picker("Program", selection: $programID) {
                    Text("No Program").tag(UUID?.none)
                    ForEach(programs.filter { !$0.isArchived }) { program in
                        Label(program.name, systemImage: program.symbol).tag(Optional(program.id))
                    }
                }
            }
        }
        .navigationTitle("New Template")
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Next") {
                    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let template = store.createTemplate(in: store.program(id: programID), name: trimmed.isEmpty ? "New Workout" : trimmed, kind: kind)
                    template.subtitle = focus
                    store.save()
                    onCreate(template)
                }
                .fontWeight(.semibold)
            }
        }
        .onAppear {
            // The program it was asked from (a program's template list or card), else the active one.
            let preferred = store.program(id: router.newTemplateProgramID) ?? store.activeProgram
            router.newTemplateProgramID = nil
            if programID == nil { programID = preferred?.id }
            kind = preferred?.kind ?? .gym
            nameFocused = true
        }
    }
}
