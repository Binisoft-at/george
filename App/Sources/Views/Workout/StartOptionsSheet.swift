import SwiftUI
import BinisoftKit
import GeorgeCore

/// Start options for a plan template: the week, the alternatives offered that week, tempo as zone 2,
/// one part only and a reason. Opened from Start, by itself when the default week needs a choice
/// (behind, review days), and from a planned session (`session`), which it makes again instead of
/// starting a new one.
struct StartOptionsSheet: View {
    let template: WorkoutTemplate
    let session: WorkoutSession?
    @Environment(GeorgeStore.self) private var store
    @Environment(LiveWorkoutController.self) private var live
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    /// Read once when the sheet opens.
    @State private var model: Model?
    @State private var stage: Int?
    @State private var alternatives: [String] = []
    @State private var easyTempo = false
    @State private var only: PartChoice = .both
    @State private var reason = ""
    /// The planned session was edited by hand: making it again replaces that.
    @State private var confirmReplace = false
    /// Start right after the planned session was made again ("Replace your changes?" answered).
    @State private var startAfterReplace = false

    init(template: WorkoutTemplate, session: WorkoutSession? = nil) {
        self.template = template
        self.session = session
    }

    /// What the sheet works from: the template, its program's plan, every week's prescription, the
    /// default week and the last week done – for today, or for the planned session's day and the
    /// calendar week it was planned for.
    private struct Model {
        var content: WorkoutContent
        var plan: ProgramPlan?
        var rows: [WeekOverviewRow]
        var choice: StageChoice
        var day: Date
        var calendarWeek: Int?
        var last: (stage: Int, date: Date)?
    }

    var body: some View {
        NavigationStack {
            Group {
                if let model {
                    form(model)
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle(template.name.isEmpty ? "Start Options" : template.name)
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                if session != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { saveToSession(thenStart: false) }
                            .fontWeight(.semibold)
                            .disabled(model == nil)
                    }
                }
            }
            .safeAreaInset(edge: .bottom) { startButton }
            .confirmationDialog("Replace your changes?", isPresented: $confirmReplace, titleVisibility: .visible) {
                Button("Replace Changes", role: .destructive) { replaceSession() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This workout was changed by hand. It's made again for the week you chose, with last time's loads.")
            }
        }
        .macSheet(width: 520, height: 680)
        .onAppear(perform: load)
    }

    // MARK: Form

    private func form(_ model: Model) -> some View {
        let offered = model.content.alternatives(forWeek: stage)
        let selection = currentSelection(offered: offered, model: model)
        return Form {
            if let plan = model.plan, let header = calendarHeader(model, plan: plan) {
                Section {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(header)
                            .font(.subheadline.weight(.semibold))
                        if let hint = hintText(model) {
                            Text(hint)
                                .font(.caption)
                                .foregroundStyle(Tone.cautionText)
                        }
                    }
                }
            }
            if !model.rows.isEmpty {
                Section("Week") {
                    ForEach(model.rows) { row in
                        weekRow(row, model: model)
                    }
                }
            }
            if !offered.isEmpty {
                Section {
                    ForEach(offered) { alternative in
                        Toggle(isOn: alternativeBinding(alternative.id)) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(alternative.title)
                                if let note = alternative.note {
                                    Text(note)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Alternatives this week")
                }
            }
            optionsSection(model, offered: offered)
            plannedSection(model, selection: selection)
        }
        .formStyle(.grouped)
    }

    /// One week: "Week 9 · Deload", its marks (calendar week, last done) and what it prescribes.
    private func weekRow(_ row: WeekOverviewRow, model: Model) -> some View {
        Button {
            stage = row.week
            // An alternative not offered in the new week drops out; one still offered stays chosen.
            let offered = Set(model.content.alternatives(forWeek: row.week).map(\.id))
            alternatives = alternatives.filter(offered.contains)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: stage == row.week ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(stage == row.week ? Color.accentColor : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Week \(row.week)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        if let badge = PlanText.weekBadge(week: row.week, plan: model.plan) {
                            Text(badge)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Tone.infoText)
                        }
                    }
                    let marks = weekMarks(row.week, model: model)
                    if !marks.isEmpty {
                        Text(marks)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.accentColor)
                    }
                    if !row.summaryLine.isEmpty {
                        Text(row.summaryLine)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 4)
                if row.seconds > 0 {
                    Text("~\(Int((Double(row.seconds) / 60).rounded())) min")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(stage == row.week ? .isSelected : [])
    }

    @ViewBuilder
    private func optionsSection(_ model: Model, offered: [PlanAlternative]) -> some View {
        let chosen = alternatives.filter { id in offered.contains { $0.id == id } }
        let hasTempo = model.content.hasTempoPhases(week: stage, alternatives: chosen)
        let hasParts = WorkoutContent(blocks: model.content.prescription(forWeek: stage)).presentParts.count > 1
        Section {
            if hasTempo {
                Toggle("Tempo as Zone 2", isOn: $easyTempo)
            }
            if hasParts {
                Picker("Parts", selection: $only) {
                    ForEach(PartChoice.allCases) { Text($0.title).tag($0) }
                }
            }
            TextField("Reason (optional)", text: $reason, axis: .vertical)
                .lineLimit(1...3)
        } header: {
            Text("This time")
        } footer: {
            Text("Only this workout changes – the template and the plan stay as they are.")
        }
    }

    /// What the choice adds up to: planned minutes per part.
    private func plannedSection(_ model: Model, selection: PlanSelection) -> some View {
        let resolved = model.content.resolved(selection, programWeek: model.calendarWeek, plan: model.plan)
        var parts: [String] = []
        if resolved.hasParts {
            for part in resolved.presentParts where !selection.skipParts.contains(part) {
                let seconds = resolved.plannedSeconds(part: part)
                if seconds > 0 { parts.append("\(part.displayName) ~\(Int((Double(seconds) / 60).rounded())) min") }
            }
        } else if resolved.estimatedSeconds() > 0 {
            parts.append("~\(Int((Double(resolved.estimatedSeconds()) / 60).rounded())) min")
        }
        return Section("Planned") {
            Text(parts.isEmpty ? "Nothing planned" : parts.joined(separator: " · "))
                .font(.subheadline)
            if let note = resolved.origin?.versionNote {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var startButton: some View {
        if model != nil {
            Button {
                if session != nil {
                    saveToSession(thenStart: true)
                } else {
                    start()
                }
            } label: {
                Label(startTitle, systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .padding(.horizontal)
            .padding(.bottom, 8)
            .frame(maxWidth: 560)
        }
    }

    private var startTitle: String {
        guard let stage else { return "Start" }
        return "Start Week \(stage)"
    }

    // MARK: Texts

    /// "Week 9 of 12 · 25–31 Jan" for today or the planned session's day, "Review days …", "Plan ended".
    private func calendarHeader(_ model: Model, plan: ProgramPlan) -> String? {
        guard plan.start != nil else { return nil }
        return PlanText.programLine(plan: plan, on: model.day, calendar: store.calendar)
    }

    /// Why the sheet opened by itself: behind the plan, or the plan is over.
    private func hintText(_ model: Model) -> String? {
        if model.choice.isBehind, let last = model.choice.lastStage {
            return "Behind the plan – last done week \(last). Pick up after it, or choose another week."
        }
        switch model.choice.position {
        case .review?: return "Review days: repeat a week you'd like to check."
        case .after?: return "The plan has ended: repeat any week."
        default: return nil
        }
    }

    /// "calendar week", "last done: week 8 (Fri 22 Jan)".
    private func weekMarks(_ week: Int, model: Model) -> String {
        var marks: [String] = []
        if model.calendarWeek == week { marks.append("calendar week") }
        if let last = model.last, last.stage == week {
            marks.append("last done: week \(week) (\(PlanText.day(last.date, calendar: store.calendar)))")
        }
        return marks.joined(separator: " · ")
    }

    // MARK: Actions

    private func load() {
        guard model == nil else { return }
        let content = template.content
        let plan = store.programPlan(for: template)
        // A planned session: its own day, and the calendar week it was planned for (kept when moved).
        let origin = session?.content.origin
        let day = session.map { store.plannedDay(of: $0) } ?? Date()
        let choice = store.stageChoice(for: template, on: day)
        model = Model(content: content, plan: plan, rows: content.weekOverview(plan: plan), choice: choice, day: day,
                      calendarWeek: origin?.programWeek ?? choice.calendarWeek, last: store.lastPlanSession(of: template))
        // A planned session opens with its own choice; a new Start with the default week.
        let selection = origin?.selection ?? choice.selection
        stage = selection.stage ?? choice.selection.stage
        alternatives = selection.alternatives
        easyTempo = selection.easyTempo
        only = PartChoice(skipParts: selection.skipParts)
        reason = selection.reason ?? ""
    }

    private func currentSelection(offered: [PlanAlternative], model: Model) -> PlanSelection {
        let chosen = alternatives.filter { id in offered.contains { $0.id == id } }
        let tempo = easyTempo && model.content.hasTempoPhases(week: stage, alternatives: chosen)
        let hasParts = WorkoutContent(blocks: model.content.prescription(forWeek: stage)).presentParts.count > 1
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        return PlanSelection(stage: stage, alternatives: chosen, easyTempo: tempo, skipParts: hasParts ? only.skipParts : [],
                             reason: trimmed.isEmpty ? nil : trimmed)
    }

    private var selection: PlanSelection? {
        guard let model else { return nil }
        return currentSelection(offered: model.content.alternatives(forWeek: stage), model: model)
    }

    private func alternativeBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { alternatives.contains(id) }, set: { on in
            alternatives.removeAll { $0 == id }
            if on { alternatives.append(id) }
        })
    }

    /// A new workout for the chosen week (live mode asks first when another one runs).
    private func start() {
        guard let selection else { return }
        let target = LiveWorkoutController.StartTarget.selected(template, selection)
        dismiss()
        router.afterDismiss { live.requestStart(target) }
    }

    /// The planned session made again for the choice (with last time's loads). Asks first when it was
    /// edited by hand; refuses once it has started.
    private func saveToSession(thenStart: Bool) {
        guard let session, let selection else { return }
        if session.content.origin?.selection == selection {
            finish(session, thenStart: thenStart)
        } else if store.reresolve(session, selection: selection) {
            store.save()
            finish(session, thenStart: thenStart)
        } else if session.status == .planned && session.startedAt == nil && session.contentReadState.isEditable {
            startAfterReplace = thenStart
            confirmReplace = true
        } else {
            toasts.show("This workout has started – its week can't change now", symbol: "exclamationmark.triangle")
            dismiss()
        }
    }

    private func replaceSession() {
        guard let session, let selection else { return }
        if store.reresolve(session, selection: selection, force: true) {
            store.save()
            finish(session, thenStart: startAfterReplace)
        } else {
            toasts.show("\u{201C}\(template.name)\u{201D} couldn't be made again here", symbol: "exclamationmark.triangle")
            dismiss()
        }
    }

    private func finish(_ session: WorkoutSession, thenStart: Bool) {
        dismiss()
        if thenStart { router.afterDismiss { live.requestStart(.session(session)) } }
    }
}

/// Which parts of a workout with strength and cardio: "Strength only" in Start options
/// (`PlanSelection.skipParts`), what was done when marking it done afterwards.
enum PartChoice: String, CaseIterable, Identifiable {
    case both, strength, cardio
    var id: String { rawValue }

    var title: String {
        switch self {
        case .both: return "Strength and cardio"
        case .strength: return "Strength only"
        case .cardio: return "Cardio only"
        }
    }

    /// The parts done.
    var parts: Set<WorkoutPart> {
        switch self {
        case .both: return [.strength, .cardio]
        case .strength: return [.strength]
        case .cardio: return [.cardio]
        }
    }

    /// The parts left out.
    var skipParts: [WorkoutPart] {
        switch self {
        case .both: return []
        case .strength: return [.cardio]
        case .cardio: return [.strength]
        }
    }

    init(skipParts: [WorkoutPart]) {
        switch Set(skipParts) {
        case [.cardio]: self = .strength
        case [.strength]: self = .cardio
        default: self = .both
        }
    }

    init(parts: [WorkoutPart]) {
        switch Set(parts) {
        case [.strength]: self = .strength
        case [.cardio]: self = .cardio
        default: self = .both
        }
    }
}
