import SwiftUI
import BinisoftKit
import SwiftData
import GeorgeCore

private struct OpensExerciseDetailsKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// Off in live mode's own editor: "Open Exercise Details" would open the page in the main
    /// window's navigation behind live mode, where it can't be seen.
    var opensExerciseDetails: Bool {
        get { self[OpensExerciseDetailsKey.self] }
        set { self[OpensExerciseDetailsKey.self] = newValue }
    }
}

/// Full editor for one exercise inside a workout.
struct ItemEditorSheet: View {
    @Binding var content: WorkoutContent
    let itemID: UUID
    let mode: EditorMode
    /// The live tick (live mode): Done counts like a tick there. Nil: the set is ticked in the content.
    var onToggleDone: ((UUID) -> Void)? = nil
    /// The workout's kind: an exercise without its own kind is a band exercise in a band workout.
    var workoutKind: WorkoutKind? = nil
    /// The template page while it edits one version of a plan template ("Apply to all weeks").
    var planVersion: PlanVersionEditing? = nil

    @Environment(GeorgeStore.self) private var store
    @Environment(ExerciseLibrary.self) private var library
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.opensExerciseDetails) private var opensExerciseDetails
    @State private var newLink = ""
    @State private var showSwap = false
    @State private var playing: URL?
    /// The exercise as it was when the sheet opened (or last applied to all weeks): what changed since.
    @State private var original: WorkoutItem?

    private var item: Binding<WorkoutItem> {
        Binding(
            get: { content.item(id: itemID) ?? WorkoutItem(name: "") },
            set: { newValue in content.updateItem(id: itemID) { $0 = newValue } }
        )
    }

    /// Shown with a band picker instead of kilograms (owner correction 1).
    private var usesBand: Bool { item.wrappedValue.usesBand(workoutKind: workoutKind) }

    /// A phase, or a timed cardio exercise that could become one (its kind or its part is cardio).
    private var offersPhase: Bool {
        let current = item.wrappedValue
        guard current.phase == nil else { return true }
        guard current.mode == .time else { return false }
        if (current.kind ?? workoutKind) == .cardio { return true }
        return content.locate(itemID: itemID).map { content.part(ofBlock: $0.block) == .cardio } ?? false
    }

    var body: some View {
        GroundedForm {
            exerciseSection
            if offersPhase {
                PhaseEditorSection(content: $content, itemID: itemID)
            }
            setsSection
            Section(item.wrappedValue.phase == nil ? "Notes" : "Cue") {
                TextField(item.wrappedValue.phase == nil ? "Cues, band color, setup…" : "What to focus on in this phase",
                          text: Binding(get: { item.wrappedValue.notes ?? "" }, set: { item.wrappedValue.notes = $0.isEmpty ? nil : $0 }), axis: .vertical)
                    .lineLimit(2...8)
            }
            // Exercises only: the phases of one machine share its name, and the weeks' cardio parts
            // differ in their phases, so "the same exercise in every week" would be another phase.
            if !mode.isSession, let planVersion, item.wrappedValue.phase == nil {
                applyToAllWeeksSection(planVersion)
            }
            tutorialSection
            if let exercise = library.exercise(for: item.wrappedValue) {
                Section("From the Library") {
                    if !exercise.primary.isEmpty {
                        LabeledContent("Muscles", value: exercise.primary.map(\.capitalized).joined(separator: ", "))
                    }
                    if let equipment = exercise.equipment {
                        LabeledContent("Equipment", value: equipment.capitalized)
                    }
                    if opensExerciseDetails {
                        Button {
                            dismiss()
                            // On top of the workout or template (with Back on the Mac).
                            router.push(.exercise(exercise.id))
                        } label: {
                            Label("Open Exercise Details", systemImage: "info.circle")
                        }
                    }
                }
            }
            Section {
                Button(role: .destructive) {
                    let before = content
                    let name = item.wrappedValue.name
                    content.removeItem(id: itemID)
                    dismiss()
                    toasts.show("Removed \u{201C}\(name)\u{201D}", symbol: "trash.fill") { content = before }
                } label: {
                    Label("Remove Exercise", systemImage: "trash")
                }
            }
        }
        .formStyle(.grouped)
        .toasts(toasts, bottomPadding: 16)
        .navigationTitle(item.wrappedValue.name.isEmpty ? "Exercise" : item.wrappedValue.name)
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .sheet(isPresented: $showSwap) {
            ExercisePickerSheet(defaultKind: item.wrappedValue.kind ?? .gym, singleSelection: true) { items, _ in
                guard let replacement = items.first else { return }
                content.replaceExercise(
                    itemID: itemID, exerciseID: replacement.exerciseID, name: replacement.name, kind: replacement.kind,
                    mode: replacement.mode, muscles: replacement.muscles, equipment: replacement.equipment, imageURL: replacement.imageURL
                )
            }
        }
        .sheet(item: Binding(get: { playing.map { URLItem(url: $0) } }, set: { playing = $0?.url })) { link in
            LinkPlayerView(url: link.url)
        }
        .onAppear {
            if original == nil { original = content.item(id: itemID) }
        }
    }

    /// "Apply to all weeks": the exercise's name, notes, rest, equipment, tempo, each-side and band as
    /// changed here go into the same exercise of every week version, so a machine swap or a new cue
    /// is one edit, not twelve.
    private func applyToAllWeeksSection(_ planVersion: PlanVersionEditing) -> some View {
        let fields = original.map { changedFields(from: $0, to: item.wrappedValue) } ?? []
        return Section {
            Button {
                guard let original else { return }
                planVersion.applyToAllVersions(original, item.wrappedValue, fields)
                self.original = item.wrappedValue
                Haptics.success()
                toasts.show("Applied to all weeks", symbol: "calendar.badge.checkmark")
            } label: {
                Label("Apply Changes to All Weeks", systemImage: "calendar.badge.checkmark")
            }
            .disabled(fields.isEmpty)
        } footer: {
            Text(fields.isEmpty
                 ? "Changes to the name, notes, rest, equipment, tempo, each side or band can be copied into this exercise in every week."
                 : "Copies \(Self.names(of: fields)) into this exercise in every week. Sets and reps stay as each week plans them.")
        }
    }

    private func changedFields(from old: WorkoutItem, to new: WorkoutItem) -> ItemFields {
        var fields: ItemFields = []
        if old.name != new.name || old.exerciseID != new.exerciseID || old.kind != new.kind || old.muscles != new.muscles {
            fields.insert(.name)
        }
        if old.notes != new.notes { fields.insert(.notes) }
        if old.restSeconds != new.restSeconds { fields.insert(.rest) }
        if old.equipment != new.equipment { fields.insert(.equipment) }
        if old.tempo != new.tempo { fields.insert(.tempo) }
        if old.perSide != new.perSide { fields.insert(.perSide) }
        // Only a band goes to every week; other loads are planned week by week.
        if usesBand, old.sets.map(\.targetLoad) != new.sets.map(\.targetLoad) { fields.insert(.bandLoad) }
        return fields
    }

    /// "the name, notes and band".
    private static func names(of fields: ItemFields) -> String {
        let all: [(ItemFields, String)] = [(.name, "the name"), (.notes, "notes"), (.rest, "rest"), (.equipment, "equipment"),
                                           (.tempo, "tempo"), (.perSide, "each side"), (.bandLoad, "band")]
        let names = all.filter { fields.contains($0.0) }.map(\.1)
        guard let last = names.last else { return "" }
        return names.count == 1 ? last : names.dropLast().joined(separator: ", ") + " and " + last
    }

    private var exerciseSection: some View {
        Section {
            TextField("Exercise name", text: item.name)
                .font(.headline)
            Button {
                showSwap = true
            } label: {
                Label("Swap from Library…", systemImage: "arrow.triangle.swap")
            }
            Picker("Type", selection: Binding(get: { item.wrappedValue.kind?.rawValue ?? "" }, set: { item.wrappedValue.kind = $0.isEmpty ? nil : WorkoutKind($0) })) {
                Text("Same as workout").tag("")
                ForEach(WorkoutKind.presets) { kind in
                    Label(kind.displayName, systemImage: kind.symbol).tag(kind.rawValue)
                }
            }
            Picker("Measure", selection: item.mode) {
                ForEach(ExerciseMode.allCases) { Text($0.displayName).tag($0) }
            }
            .pickerStyle(.segmented)
            Toggle("Each side (unilateral)", isOn: item.perSide)
            // Phases chain without rest (their rest is always 0).
            if item.wrappedValue.phase == nil {
                Picker("Rest", selection: Binding(get: { item.wrappedValue.restSeconds ?? -1 }, set: { item.wrappedValue.restSeconds = $0 < 0 ? nil : $0 })) {
                    Text("Default (\(Format.shortDuration(store.settings.defaultRestSeconds)))").tag(-1)
                    ForEach([0, 15, 30, 45, 60, 75, 90, 120, 150, 180, 240, 300], id: \.self) { seconds in
                        Text(seconds == 0 ? "None" : Format.shortDuration(seconds)).tag(seconds)
                    }
                }
            }
            TextField("Tempo (e.g. 3-1-1)", text: Binding(get: { item.wrappedValue.tempo ?? "" }, set: { item.wrappedValue.tempo = $0.isEmpty ? nil : $0 }))
            TextField("Equipment (e.g. red band, 2×12 kg)", text: Binding(get: { item.wrappedValue.equipment ?? "" }, set: { item.wrappedValue.equipment = $0.isEmpty ? nil : $0 }))
        }
    }

    /// Done on a set (workouts only): the live tick in live mode, otherwise a tick in the content
    /// (with the time it was done and the planned numbers as logged ones).
    private var toggleDone: ((UUID) -> Void)? {
        guard mode.isSession else { return nil }
        if let onToggleDone { return onToggleDone }
        return { id in _ = content.toggleSet(id: id) }
    }

    private var setsSection: some View {
        Section {
            if item.wrappedValue.sets.count > 1 {
                AllSetsRow(content: $content, itemID: itemID, inSession: mode.isSession, unit: store.unit, usesBand: usesBand)
            }
            ForEach(Array(item.wrappedValue.sets.enumerated()), id: \.element.id) { index, set in
                SetEditRow(
                    set: Binding(
                        get: { content.set(id: set.id) ?? set },
                        set: { newValue in content.updateSet(id: set.id) { $0 = newValue } }
                    ),
                    index: item.wrappedValue.displayIndex(of: set),
                    mode: item.wrappedValue.mode,
                    inSession: mode.isSession,
                    unit: store.unit,
                    onToggleDone: toggleDone,
                    band: usesBand ? BandEdit(content: $content, setID: set.id, inSession: mode.isSession) : nil
                )
            }
            .onDelete { offsets in
                let before = content
                item.wrappedValue.sets.remove(atOffsets: offsets)
                toasts.show(offsets.count == 1 ? "Deleted set" : "Deleted \(offsets.count) sets", symbol: "trash.fill") { content = before }
            }
            .onMove { source, destination in
                item.wrappedValue.sets.move(fromOffsets: source, toOffset: destination)
            }
            Button {
                content.addSet(to: itemID)
            } label: {
                Label("Add Set", systemImage: "plus")
            }
            if item.wrappedValue.sets.count > 1 {
                Button {
                    if let first = item.wrappedValue.sets.first {
                        content.applyToFollowingSets(from: first.id, inSession: mode.isSession)
                    }
                } label: {
                    Label("Copy First Set to All", systemImage: "square.on.square.dashed")
                }
            }
        } header: {
            Text("Sets")
        } footer: {
            if usesBand {
                Text(mode.isSession ? "Each set shows what you did – or will do, while it's open – and the band you used." : "Reps can be a range (8-12) or AMRAP. Pick a band level or colour, or type your own.")
            } else {
                Text(mode.isSession ? "Each set shows what you did – or will do, while it's open. Type 62,5 or 62.5." : "Reps can be a range (8-12) or AMRAP. Load is free text, e.g. a band color.")
            }
        }
    }

    private var tutorialSection: some View {
        Section {
            ForEach(item.wrappedValue.links, id: \.self) { link in
                HStack {
                    if let url = URL(string: link), let thumb = TutorialLinks.youtubeThumbnail(for: url) {
                        AsyncImage(url: thumb) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Color.secondary.opacity(0.1)
                        }
                        .frame(width: 64, height: 36)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    Text(link)
                        .font(.caption)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button {
                        playing = URL(string: link)
                    } label: {
                        Image(systemName: "play.circle.fill").font(.title3)
                    }
                    .buttonStyle(.borderless)
                }
            }
            .onDelete { offsets in
                item.wrappedValue.links.remove(atOffsets: offsets)
            }
            HStack {
                TextField("Paste a YouTube or video link", text: $newLink)
                    .urlKeyboard()
                Button("Add") {
                    let trimmed = newLink.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard trimmed.lowercased().hasPrefix("http") else { return }
                    item.wrappedValue.links.append(trimmed)
                    newLink = ""
                }
                .disabled(!newLink.lowercased().hasPrefix("http"))
            }
            Button {
                playing = TutorialLinks.youtubeSearch(for: item.wrappedValue.name, kind: item.wrappedValue.kind)
            } label: {
                Label("Find Tutorial on YouTube", systemImage: "magnifyingglass")
            }
        } header: {
            Text("Tutorials")
        }
    }
}

/// "All sets": the number of sets, reps and weight (or time / distance) for every open working set
/// at once – e.g. all Deadlift sets +2.5 kg with one tap. Done sets and warm-ups stay as they are.
struct AllSetsRow: View {
    @Binding var content: WorkoutContent
    let itemID: UUID
    let inSession: Bool
    let unit: WeightUnit
    /// A band exercise: one band for the open sets instead of the ±2.5 kg stepper.
    var usesBand = false

    var body: some View {
        let item = content.item(id: itemID)
        let open = content.openSetIDs(of: itemID).count
        let total = item?.sets.count ?? 0
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("All sets", systemImage: "square.stack.3d.up")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(open == total ? "every set" : "the \(open) open sets")
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    stepper("\(total) sets", minus: total > 1 ? { content.setSetCount(of: itemID, to: total - 1) } : nil) {
                        content.setSetCount(of: itemID, to: total + 1)
                    }
                    switch item?.mode ?? .reps {
                    case .reps:
                        stepper(repsText, minus: { adjust(.reps, by: -1) }) { adjust(.reps, by: 1) }
                        if usesBand {
                            bandMenu
                        } else {
                            stepper(weightText, minus: { adjust(.weight, by: -weightStep) }) { adjust(.weight, by: weightStep) }
                        }
                    case .time:
                        stepper(secondsText, minus: { adjust(.seconds, by: -5) }) { adjust(.seconds, by: 5) }
                        if usesBand { bandMenu }
                    case .distance:
                        stepper(metersText, minus: { adjust(.meters, by: -50) }) { adjust(.meters, by: 50) }
                    }
                }
            }
            .disabled(open == 0)
        }
        .padding(.vertical, 2)
    }

    /// 2.5 kg, or 5 lb.
    private var weightStep: Double { unit == .kg ? 2.5 : unit.toKilograms(5) }

    /// The band of the open working sets. A template changes its plan (`targetLoad`); a workout logs
    /// the band really used (`setLoad`: format-3 content keeps the plan, a plain one changes it as
    /// before).
    private var bandMenu: some View {
        let openIDs = content.openSetIDs(of: itemID)
        let open = content.item(id: itemID)?.sets.filter { openIDs.contains($0.id) } ?? []
        let current = (open.first ?? content.item(id: itemID)?.sets.last).flatMap { inSession ? $0.effectiveLoad : $0.targetLoad }
        return BandPicker(selection: current) { band in
            Haptics.tap()
            for id in openIDs {
                if inSession {
                    content.setLoad(band, setID: id)
                } else {
                    content.updateSet(id: id) { $0.targetLoad = band }
                }
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 28)
        .background(Color.accentColor.opacity(0.1), in: Capsule())
    }

    private func value(_ field: SetField) -> Double? {
        content.allSetsValue(field, of: itemID, inSession: inSession)
    }

    private var repsText: String { value(.reps).map { "\(Int($0)) reps" } ?? "– reps" }
    private var weightText: String {
        guard let kg = value(.weight), kg > 0 else { return "no weight" }
        return Format.weight(kg, unit: unit)
    }
    private var secondsText: String { value(.seconds).map { Format.shortDuration(Int($0)) } ?? "– s" }
    private var metersText: String { value(.meters).map { Format.distance($0) } ?? "– m" }

    private func adjust(_ field: SetField, by delta: Double) {
        Haptics.tap()
        content.adjustOpenSets(of: itemID, field, by: delta, inSession: inSession)
    }

    private func stepper(_ title: String, minus: (() -> Void)?, plus: @escaping () -> Void) -> some View {
        HStack(spacing: 2) {
            Button {
                minus?()
            } label: {
                Image(systemName: "minus")
                    .font(.caption.weight(.bold))
                    .frame(width: 28, height: 28)
            }
            .disabled(minus == nil)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
            Button(action: plus) {
                Image(systemName: "plus")
                    .font(.caption.weight(.bold))
                    .frame(width: 28, height: 28)
            }
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 4)
        .background(Color.accentColor.opacity(0.1), in: Capsule())
    }
}

/// One set. In a workout: the numbers of this set – what you did, or will do while it's open
/// (one field each, so an edit always shows up). In a template: the plan.
struct SetEditRow: View {
    @Binding var set: WorkoutSet
    let index: String
    let mode: ExerciseMode
    let inSession: Bool
    let unit: WeightUnit
    /// Done as a real tick (live: time, rest, pace, undo, records). Nil: the toggle only flips the flag.
    var onToggleDone: ((UUID) -> Void)? = nil
    /// A band exercise: a band picker replaces the kilograms (and the free load text).
    var band: BandEdit? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Menu {
                    Picker("Set Type", selection: $set.kind) {
                        ForEach(SetKind.allCases) { Text($0.displayName).tag($0) }
                    }
                } label: {
                    Text(index)
                        .font(.caption.weight(.bold))
                        .frame(width: 26, height: 26)
                        .background(Color.accentColor.opacity(0.15), in: Circle())
                }
                fields
                if inSession {
                    Spacer(minLength: 0)
                    // Done is the accent everywhere (green is a running clock).
                    Toggle("Done", isOn: doneBinding)
                        .labelsHidden()
                        .toggleStyle(.button)
                        .tint(Tone.accent)
                }
            }
            if let planText {
                Text("Plan was \(planText)")
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
            }
        }
    }

    @ViewBuilder
    private var fields: some View {
        switch mode {
        case .reps:
            if inSession {
                NumberField(placeholder: "reps", value: field(.reps), allowsDecimal: false, width: 56)
            } else {
                TextField("Reps", text: Binding(get: { set.targetReps ?? "" }, set: { set.targetReps = $0.isEmpty ? nil : $0 }))
                    .frame(maxWidth: 70)
            }
            if let band {
                BandPicker(selection: band.text, onChange: band.set)
            } else {
                NumberField(placeholder: unit.rawValue, value: weight, width: 70)
            }
            if inSession {
                NumberField(placeholder: "RPE", value: field(.rpe), width: 48)
            } else if band == nil {
                TextField("Load", text: Binding(get: { set.targetLoad ?? "" }, set: { set.targetLoad = $0.isEmpty ? nil : $0 }))
            }
        case .time:
            NumberField(placeholder: "sec", value: field(.seconds), allowsDecimal: false, width: 60)
            if let band {
                BandPicker(selection: band.text, onChange: band.set)
            } else {
                NumberField(placeholder: unit.rawValue, value: weight, width: 70)
                if !inSession {
                    TextField("Load", text: Binding(get: { set.targetLoad ?? "" }, set: { set.targetLoad = $0.isEmpty ? nil : $0 }))
                }
            }
        case .distance:
            NumberField(placeholder: "m", value: field(.meters), width: 70)
            NumberField(placeholder: "sec", value: field(.seconds), allowsDecimal: false, width: 60)
        }
    }

    private func field(_ field: SetField) -> Binding<Double?> {
        Binding(get: { set.value(field, inSession: inSession) }, set: { set.setValue(field, $0, inSession: inSession) })
    }

    /// The Done toggle: a tick through `onToggleDone` when there is one.
    private var doneBinding: Binding<Bool> {
        guard let onToggleDone else { return $set.isDone }
        let id = set.id
        return Binding(get: { set.isDone }, set: { newValue in
            if newValue != set.isDone { onToggleDone(id) }
        })
    }

    /// Weight in the person's unit (stored in kilograms).
    private var weight: Binding<Double?> {
        Binding(
            get: { set.value(.weight, inSession: inSession).map { (unit.fromKilograms($0) * 100).rounded() / 100 } },
            set: { set.setValue(.weight, $0.map { unit.toKilograms($0) }, inSession: inSession) }
        )
    }

    /// For a finished set whose numbers differ from the plan: the plan, for comparison.
    private var planText: String? {
        guard inSession, set.isDone else { return nil }
        let plan = set.label(mode: mode, unit: unit, preferActual: false)
        return plan != set.label(mode: mode, unit: unit) && plan != "—" ? plan : nil
    }
}

/// Quick editor for a single set (long-press on a chip).
struct SetEditorSheet: View {
    @Binding var content: WorkoutContent
    let itemID: UUID
    let setID: UUID
    let mode: EditorMode
    /// The live tick (live mode): Done counts like a tick there. Nil: the set is ticked in the content.
    var onToggleDone: ((UUID) -> Void)? = nil
    /// The workout's kind: an exercise without its own kind is a band exercise in a band workout.
    var workoutKind: WorkoutKind? = nil

    @Environment(GeorgeStore.self) private var store
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss

    /// Done on the set (workouts only): the live tick, or a tick in the content (time and numbers).
    private var toggleDone: ((UUID) -> Void)? {
        guard mode.isSession else { return nil }
        if let onToggleDone { return onToggleDone }
        return { id in _ = content.toggleSet(id: id) }
    }

    var body: some View {
        if let item = content.item(id: itemID), let set = content.set(id: setID) {
            GroundedForm {
                Section {
                    SetEditRow(
                        set: Binding(get: { content.set(id: setID) ?? set }, set: { newValue in content.updateSet(id: setID) { $0 = newValue } }),
                        index: item.displayIndex(of: set),
                        mode: item.mode,
                        inSession: mode.isSession,
                        unit: store.unit,
                        onToggleDone: toggleDone,
                        band: item.usesBand(workoutKind: workoutKind) ? BandEdit(content: $content, setID: setID, inSession: mode.isSession) : nil
                    )
                } header: {
                    Text(item.name)
                } footer: {
                    Text("Type 62,5 or 62.5 – both work. Changes save as you type.")
                }
                Section {
                    if item.sets.last?.id != setID {
                        Button {
                            content.applyToFollowingSets(from: setID, inSession: mode.isSession)
                            Haptics.success()
                        } label: {
                            Label("Same for the Remaining Sets", systemImage: "arrow.down.to.line")
                        }
                    }
                    Button {
                        content.duplicateSet(id: setID)
                    } label: {
                        Label("Duplicate Set", systemImage: "plus.square.on.square")
                    }
                    Button(role: .destructive) {
                        let before = content
                        content.removeSet(id: setID)
                        dismiss()
                        toasts.show("Deleted set", symbol: "trash.fill") { content = before }
                    } label: {
                        Label("Delete Set", systemImage: "trash")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Set \(item.displayIndex(of: set))")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        } else {
            MessageView(title: "Set removed", systemImage: "xmark.circle")
        }
    }
}

/// One set's band in the editors. A template plans it (`targetLoad` – never `setLoad`, which would
/// store a band "really used" in a plan template, as those are format 3); a workout logs the band
/// really used (`setLoad`: format-3 content keeps the plan in `targetLoad`, plain content changes it
/// exactly as before).
struct BandEdit {
    let text: String?
    let set: (String?) -> Void

    init(content: Binding<WorkoutContent>, setID: UUID, inSession: Bool) {
        let current = content.wrappedValue.set(id: setID)
        text = inSession ? current?.effectiveLoad : current?.targetLoad
        set = { band in
            if inSession {
                content.wrappedValue.setLoad(band, setID: setID)
            } else {
                content.wrappedValue.updateSet(id: setID) { $0.targetLoad = band }
            }
        }
    }
}

/// The band of a set: a level of the named scale, a colour, your own text, or none. Stores the text
/// ("Medium band"); `BandLevel` gives it its meaning (order on the named scale only).
struct BandPicker: View {
    let selection: String?
    let onChange: (String?) -> Void
    @State private var askingCustom = false
    @State private var customText = ""

    var body: some View {
        let current = BandLevel.parse(selection)
        Menu {
            Section("Level") {
                ForEach(BandLevel.named, id: \.label) { level in
                    option(level, isSelected: current == level)
                }
            }
            Section("Colour") {
                ForEach(BandLevel.colours, id: \.label) { level in
                    option(level, isSelected: current == level)
                }
            }
            Button("Other Band…", systemImage: "pencil") {
                customText = selection ?? ""
                askingCustom = true
            }
            if selection != nil {
                Button("No Band", systemImage: "xmark") { onChange(nil) }
            }
        } label: {
            Label(current?.text ?? selection ?? "Band", systemImage: "circle.dashed")
                .lineLimit(1)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .accessibilityLabel("Band")
        .accessibilityValue(current?.text ?? selection ?? "none")
        .alert("Band", isPresented: $askingCustom) {
            TextField("e.g. mini band, #3", text: $customText)
            Button("Save") {
                let text = customText.trimmingCharacters(in: .whitespacesAndNewlines)
                onChange(text.isEmpty ? nil : text)
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func option(_ level: BandLevel, isSelected: Bool) -> some View {
        if isSelected {
            Button(level.text, systemImage: "checkmark") { onChange(level.text) }
        } else {
            Button(level.text) { onChange(level.text) }
        }
    }
}

/// A cardio phase in the exercise editor: its kind, its duration and per-phase overrides of the
/// program's intensity guide (zone, RPE, HR guide); the cue is the exercise's note. A phase chains
/// into the next one without rest, so making a timed exercise a phase sets its rest to 0.
struct PhaseEditorSection: View {
    @Binding var content: WorkoutContent
    let itemID: UUID

    private var phase: CardioPhase? { content.item(id: itemID)?.phase }

    var body: some View {
        Section {
            Picker("Cardio phase", selection: kindBinding) {
                Text("None").tag(PhaseKind?.none)
                ForEach(PhaseKind.allCases, id: \.self) { kind in
                    Text(kind.displayName).tag(PhaseKind?.some(kind))
                }
            }
            if let phase {
                LabeledContent("Duration (min)") {
                    NumberField(placeholder: "min", value: minutes, width: 70)
                }
                TextField("Zone (e.g. Z2)", text: Binding(
                    get: { phase.zone ?? "" },
                    set: { text in update { $0.zone = text.trimmingCharacters(in: .whitespaces).isEmpty ? nil : text } }
                ))
                RangeField(title: "RPE (e.g. 7-8)", range: phase.rpe) { range in update { $0.rpe = range } }
                RangeField(title: "HR guide (e.g. 120-135)", range: phase.heartRate) { range in update { $0.heartRate = range } }
            }
        } header: {
            Text("Cardio Phase")
        } footer: {
            Text(phase == nil
                 ? "Make this a phase of a cardio part: phases run back to back, without rest."
                 : "Empty fields follow the program's intensity guide. The heart rate is a guide only, never a goal.")
        }
    }

    private var kindBinding: Binding<PhaseKind?> {
        Binding(
            get: { phase?.kind },
            set: { kind in
                content.updateItem(id: itemID) { item in
                    guard let kind else {
                        item.phase = nil
                        return
                    }
                    if item.phase == nil {
                        item.phase = CardioPhase(kind: kind)
                    } else {
                        item.phase?.kind = kind
                    }
                    // Phases never rest (an older George then runs them back to back too).
                    item.restSeconds = 0
                    item.mode = .time
                    if item.kind == nil { item.kind = .cardio }
                }
            }
        )
    }

    /// The planned minutes of the open sets (each interval of a phase has its own set).
    private var minutes: Binding<Double?> {
        Binding(
            get: {
                let sets = content.item(id: itemID)?.sets ?? []
                return (sets.first { !$0.isClosed } ?? sets.first)?.targetSeconds.map { Double($0) / 60 }
            },
            set: { value in
                let seconds = value.map { max(0, Int(($0 * 60).rounded())) }
                content.updateItem(id: itemID) { item in
                    for i in item.sets.indices where !item.sets[i].isClosed {
                        item.sets[i].targetSeconds = seconds
                    }
                }
            }
        )
    }

    private func update(_ body: (inout CardioPhase) -> Void) {
        content.updateItem(id: itemID) { item in
            guard var phase = item.phase else { return }
            body(&phase)
            item.phase = phase
        }
    }
}

/// A range typed as "7-8", "7–8" or "7": stored once it reads as one, cleared when empty.
struct RangeField: View {
    let title: String
    let range: IntensityRange?
    let onChange: (IntensityRange?) -> Void
    @State private var text = ""

    var body: some View {
        TextField(title, text: $text)
            .onAppear { text = range?.text ?? "" }
            .onChange(of: text) { _, newText in
                let trimmed = newText.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty {
                    if range != nil { onChange(nil) }
                } else if let parsed = IntensityRange(parsing: trimmed), parsed != range {
                    onChange(parsed)
                }
            }
    }
}
