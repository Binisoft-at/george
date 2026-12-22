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
    @State private var cache = ResolutionCache()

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

    /// What the week and the options resolve to: the alternatives the week offers, whether tempo and
    /// parts can be chosen, the choice (without the reason) and its planned minutes.
    private struct Resolution {
        var offered: [PlanAlternative]
        var hasTempo: Bool
        var hasParts: Bool
        var selection: PlanSelection
        /// "Strength ~65 min · Cardio ~38 min".
        var planned: String
        var versionNote: String?
    }

    private struct ResolutionKey: Equatable {
        var stage: Int?
        var alternatives: [String]
        var easyTempo: Bool
        var only: PartChoice
    }

    /// The last resolution, kept between redraws: the reason field redraws the sheet on every
    /// keystroke, but only the week, the alternatives, tempo and the parts change it. A class, so
    /// filling it while the sheet draws doesn't redraw it.
    private final class ResolutionCache {
        var key: ResolutionKey?
        var value: Resolution?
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
                    ToolbarItem(placement: savePlacement) {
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
        let resolved = resolution(model)
        let offered = resolved.offered
        return GroundedForm {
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
                                        .foregroundStyle(Ink.secondary)
                                }
                            }
                        }
                    }
                } header: {
                    Text("Alternatives this week")
                }
            }
            optionsSection(resolved)
            plannedSection(resolved)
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
                // A choice, not an action: the chosen week in the primary colour (`Tone.selected`).
                Image(systemName: stage == row.week ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(stage == row.week ? Tone.selected : Ink.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Week \(row.week)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Ink.primary)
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
                            .foregroundStyle(Tone.infoText)
                    }
                    if !row.summaryLine.isEmpty {
                        Text(row.summaryLine)
                            .font(.caption)
                            .foregroundStyle(Ink.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 4)
                if row.seconds > 0 {
                    Text("~\(Int((Double(row.seconds) / 60).rounded())) min")
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                        .monospacedDigit()
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(stage == row.week ? .isSelected : [])
    }

    private func optionsSection(_ resolution: Resolution) -> some View {
        Section {
            if resolution.hasTempo {
                Toggle("Tempo as Zone 2", isOn: $easyTempo)
            }
            if resolution.hasParts {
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
    private func plannedSection(_ resolution: Resolution) -> some View {
        Section("Planned") {
            Text(resolution.planned)
                .font(.subheadline)
            if let note = resolution.versionNote {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
            }
        }
    }

    /// Save beside Cancel, plain: the Start bar below is the sheet's one accent fill (iOS draws a
    /// confirmation action as a prominent button). The Mac keeps Return on Save.
    private var savePlacement: ToolbarItemPlacement {
        #if os(iOS)
        return .topBarTrailing
        #else
        return .confirmationAction
        #endif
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
                    .onAccentLabel()
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            // Floating at the bottom (safe-area inset): glass is right here.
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

    /// The choice resolved, once per week, alternatives, tempo and parts (see `ResolutionCache`).
    private func resolution(_ model: Model) -> Resolution {
        let key = ResolutionKey(stage: stage, alternatives: alternatives, easyTempo: easyTempo, only: only)
        if cache.key == key, let kept = cache.value { return kept }
        let offered = model.content.alternatives(forWeek: stage)
        let chosen = alternatives.filter { id in offered.contains { $0.id == id } }
        let hasTempo = model.content.hasTempoPhases(week: stage, alternatives: chosen)
        let hasParts = WorkoutContent(blocks: model.content.prescription(forWeek: stage)).presentParts.count > 1
        let selection = PlanSelection(stage: stage, alternatives: chosen, easyTempo: easyTempo && hasTempo,
                                      skipParts: hasParts ? only.skipParts : [])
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
        let value = Resolution(offered: offered, hasTempo: hasTempo, hasParts: hasParts, selection: selection,
                               planned: parts.isEmpty ? "Nothing planned" : parts.joined(separator: " · "),
                               versionNote: resolved.origin?.versionNote)
        cache.key = key
        cache.value = value
        return value
    }

    /// The choice with the reason typed.
    private var selection: PlanSelection? {
        guard let model else { return nil }
        var selection = resolution(model).selection
        let trimmed = reason.trimmingCharacters(in: .whitespacesAndNewlines)
        selection.reason = trimmed.isEmpty ? nil : trimmed
        return selection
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
