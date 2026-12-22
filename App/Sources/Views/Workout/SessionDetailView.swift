import SwiftUI
import BinisoftKit
import SwiftData
import GeorgeCore

struct SessionDetailView: View {
    let sessionID: UUID
    @Query private var matches: [WorkoutSession]

    init(sessionID: UUID) {
        self.sessionID = sessionID
        _matches = Query(filter: #Predicate<WorkoutSession> { $0.id == sessionID })
    }

    var body: some View {
        if let session = matches.first {
            SessionDocument(session: session)
        } else {
            MessageView(title: "Workout not found", systemImage: "questionmark.square.dashed", message: "It may have been deleted on another device.")
        }
    }
}

/// "Add Values" on the finish screen: the workout's page opens in Edit once, so the missing values
/// can be typed straight in. Asked for just before the page opens; a request the page doesn't take
/// within a few seconds (it was on screen already and didn't appear again) is dropped – the page's
/// own "Add Values" line is there then.
@MainActor
enum SessionEditRequest {
    private static var pending: (id: UUID, at: Date)?

    static func request(_ id: UUID) {
        pending = (id, Date())
    }

    /// Whether the page of `id` opens in Edit (true once per request).
    static func take(_ id: UUID) -> Bool {
        guard let request = pending else { return false }
        if Date().timeIntervalSince(request.at) > 5 {
            pending = nil
            return false
        }
        guard request.id == id else { return false }
        pending = nil
        return true
    }
}

private struct SessionDocument: View {
    @Bindable var session: WorkoutSession
    @Environment(GeorgeStore.self) private var store
    @Environment(LiveWorkoutController.self) private var live
    @Environment(Router.self) private var router
    @Environment(ToastCenter.self) private var toasts
    @Environment(MuscleAnalytics.self) private var muscles
    @Environment(HealthKitManager.self) private var health
    @Query(sort: \Program.sortIndex) private var programs: [Program]
    @State private var content = WorkoutContent()
    @State private var loadedData: Data?
    @State private var editor = EditorState()
    @State private var newTag = ""
    @State private var confirmDelete = false
    @State private var showDetails = false
    @State private var showReorder = false
    @State private var confirmReset = false
    @State private var confirmNotDone = false
    @State private var logSession: WorkoutSession?
    /// A finished workout opens read-only (a stray tap or swipe doesn't change history); Edit unlocks it.
    @State private var isEditingPast = false
    /// On screen (not covered by a pushed screen): only then it's what ⌘↩ starts.
    @State private var isShown = false
    /// "Update Template" is offered only when saving would change the template.
    @State private var templateDiffers = false
    /// What "Update Template" would write, shown for confirmation.
    @State private var templateOffer: TemplateOffer?
    /// Whether this device can read and edit the stored workout (see `StoredContent`).
    @State private var readState: StoredContent.ReadState = .readable
    /// The workout as last loaded or written: an edit is compared with it, not with a fresh decode.
    @State private var lastSaved = WorkoutContent()
    /// Typed numbers not written yet: they're written once typing pauses (`editCount`), not per keystroke.
    @State private var pendingEdit: PendingEdit?
    /// Counts edits; the debounce task restarts with each one.
    @State private var editCount = 0
    /// Written without a revision bump: Today, the streak and stats refresh once editing ends.
    @State private var needsRefresh = false
    /// Start options for this planned session (another week, an alternative, one part only).
    @State private var weekOptionsFor: WorkoutTemplate?
    /// The share card of a finished workout (toolbar Share).
    @State private var shareRecap: WorkoutRecap?
    @Environment(\.scenePhase) private var scenePhase

    /// An edit waiting to be written, with the workout it belongs to (the list may switch to another).
    private struct PendingEdit {
        let session: WorkoutSession
        let content: WorkoutContent
    }

    private struct TemplateOffer {
        /// Heavier loads only (empty: none).
        var loads: [String]
        /// Everything: sets, exercises and numbers.
        var all: [String]
    }

    private var isLive: Bool { live.session?.id == session.id }

    /// A performed workout that isn't running (opened from history).
    private var isPastWorkout: Bool { session.status.isPerformed && !isLive }

    /// In progress but not live here: another device runs it (synced). Read-only – its next save
    /// would overwrite any change made here.
    private var runsElsewhere: Bool { session.status == .active && !isLive }

    /// "Running on your iPhone" when another device runs it (Delete stops it there too).
    private var deleteTitle: String {
        runsElsewhere ? ThisDevice.runningTitle(for: session) : "Delete this workout?"
    }

    /// Ticks, swipes and "+" are off for a finished workout until Edit.
    private var isLocked: Bool { (session.status.isPerformed && !isLive && !isEditingPast) || !canEditContent || runsElsewhere }

    /// The header reads as a hero, without fields, date or chips: a finished workout until Edit (its
    /// title, date and status are history too), and one another device runs. Planned and live
    /// sessions keep the editable header.
    private var headerIsLocked: Bool { (isPastWorkout && !isEditingPast) || runsElsewhere }

    /// Off when the stored workout can't be read here or a newer George wrote it: it is shown
    /// read-only, never saved over, and Start refuses (instead of an empty editor).
    private var canEditContent: Bool { isLive || readState.isEditable }

    /// While this session is running, edits go through the live controller.
    private var contentBinding: Binding<WorkoutContent> {
        if isLive {
            return Binding(get: { live.content }, set: { live.replaceContent($0) })
        }
        return $content
    }

    // Split in four so the compiler type-checks it in time.
    var body: some View {
        withTemplateOffer(withDialogs(withSaving(mainList)))
    }

    private var mainList: some View {
        GroundedList {
            if runsElsewhere {
                runningElsewhereBanner
            }
            if headerIsLocked {
                heroSection
            }
            if session.status.isPerformed && !isLive {
                // Under the hero: no second ring and headline.
                RecapOverviewSection(session: session, belowHero: headerIsLocked)
            }
            if !headerIsLocked {
                headerSection
            }
            missingValuesSection
            if contentBinding.wrappedValue.origin != nil {
                SessionPlanSection(session: session, content: contentBinding.wrappedValue,
                                   onChangeWeek: canChangeWeek ? { changeWeek() } : nil)
            }
            if session.status.isPerformed {
                // The hero holds time, sets, volume and effort: the tiles add what it doesn't.
                StatsTilesSection(session: session, omitsHeroFigures: headerIsLocked)
            }
            if canEditContent {
                WorkoutEditorSections(
                    content: contentBinding,
                    mode: .session(isLive: isLive),
                    defaultKind: session.kind,
                    onToggleSet: isLive ? { (setID: UUID) in live.toggleSet(setID) } : nil,
                    isEditing: !isLocked,
                    state: editor,
                    // A finished workout compares with the one before it, not with itself or a later one.
                    previousBefore: isPastWorkout ? session.date : nil,
                    excludingSessionID: isPastWorkout ? session.id : nil,
                    tint: Color(hex: session.displayColorHex)
                )
                // Running on another device: read-only, like the header and notes – an exercise
                // added or a number changed here would never be saved.
                .disabled(runsElsewhere)
            } else {
                // "Can't read this workout" / "Update George on this device to edit" – never an empty editor.
                ReadOnlyContentSection(state: readState, content: content)
            }
            MuscleTargetsSection(content: contentBinding.wrappedValue, kind: session.kind, performed: session.status.isPerformed)
            notesSection
                .disabled(runsElsewhere)
        }
        .groupedList()
        // A bar, not an inset: content scrolls under it with the system scroll-edge effect.
        .safeAreaBar(edge: .bottom) { actionBar }
        .workoutEditorSheets(content: contentBinding, mode: .session(isLive: isLive), defaultKind: session.kind, state: editor,
                             onToggleSet: isLive ? { (setID: UUID) in live.toggleSet(setID) } : nil)
        .onChange(of: session.id) { _, _ in isEditingPast = false }
        // "New Empty Workout" left without adding anything goes again (no empty "Missed" tomorrow).
        // Edits still waiting are written first, so a just-added exercise counts.
        .onChange(of: session.id) { oldID, _ in
            commitEdits()
            discardDraftIfEmpty(oldID)
        }
        .onDisappear {
            commitEdits()
            discardDraftIfEmpty(session.id)
        }
        .navigationTitle(session.title.isEmpty ? "Workout" : session.title)
        .inlineTitle()
        .toolbar { toolbarItems }
        // ⌘↩ (Workout menu) starts or continues this workout while it's shown.
        .focusedSceneValue(\.startTarget, isShown ? startCommand : nil)
        .onAppear { isShown = true }
        .onDisappear { isShown = false }
        .onAppear(perform: load)
        // "Add Values" on the finish screen: straight into Edit.
        .onAppear {
            if SessionEditRequest.take(session.id) && isPastWorkout && canEditContent { isEditingPast = true }
        }
    }

    /// Edits are written once typing pauses (not on every keystroke) and saved without a revision
    /// bump; the bump comes once, when editing ends (leaving the screen or the app, Done, Start …).
    private func withSaving(_ base: some View) -> some View {
        base
        .onChange(of: session.contentData) { _, newData in externalChange(newData) }
        // Live mode ended (Finish, Discard, continued elsewhere) while this page stayed open: its
        // saves were skipped while it ran, so the page reloads – the copy from before Start would
        // otherwise show, and the next edit would write it over the logged sets.
        .onChange(of: isLive) { _, nowLive in
            guard !nowLive, session.modelContext != nil, !session.isDeleted else { return }
            if let edit = pendingEdit, edit.session !== session { writePendingEdit() }
            pendingEdit = nil
            load()
        }
        .onChange(of: content) { _, newContent in contentEdited(newContent) }
        .task(id: editCount) {
            guard pendingEdit != nil else { return }
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            writePendingEdit()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { commitEdits() }
        }
    }

    /// External change (sync, watch, live view): reload unless it's our own write.
    private func externalChange(_ newData: Data?) {
        guard newData != loadedData, !isLive else { return }
        if let edit = pendingEdit, edit.session !== session {
            // The list switched to another workout: the one before keeps what was typed into it.
            writePendingEdit()
        } else {
            // This workout changed elsewhere: that change wins, as it did when each keystroke was saved.
            pendingEdit = nil
        }
        load()
    }

    private func contentEdited(_ newContent: WorkoutContent) {
        guard !isLive, !runsElsewhere, canEditContent else { return }
        guard newContent != lastSaved else {
            // Typed back to what's stored: nothing to write.
            pendingEdit = nil
            return
        }
        pendingEdit = PendingEdit(session: session, content: newContent)
        if newContent.completedSets != lastSaved.completedSets {
            // A tick (or one taken back) is written at once: the status follows it.
            writePendingEdit()
        } else {
            editCount &+= 1
        }
    }

    /// Writes the waiting edit. A finished workout's status follows its ticks: all done → completed,
    /// some → stopped early, the last tick taken back → ask.
    private func writePendingEdit() {
        guard let edit = pendingEdit else { return }
        pendingEdit = nil
        let target = edit.session
        // Deleted meanwhile, or started (a running workout is written by live mode, not here).
        guard target.modelContext != nil, !target.isDeleted, target.status != .active else { return }
        let isShownOne = target === session
        let doneBefore = lastSaved.completedSets
        var written = edit.content
        if target.status == .planned, written.origin != nil {
            // A planned session from a plan, changed by hand before Start: a re-import or another week
            // no longer replaces it without asking, and a part whose prescription changed counts as
            // adapted (typed loads don't).
            written = written.recordingHandEdit(from: lastSaved)
        }
        guard target.storeContent(written) else {
            // Kept as stored (a newer George wrote it meanwhile): show what's there.
            if isShownOne { load() }
            return
        }
        if isShownOne {
            lastSaved = written
            loadedData = target.contentData
            // The page shows the recorded edit too (the next one compares with it).
            if content.origin != written.origin { content.origin = written.origin }
        }
        let nothingDone = store.deriveStatus(of: target, from: written)
        if nothingDone && doneBefore > 0 && isShownOne { confirmNotDone = true }
        store.save(bumping: false)
        needsRefresh = true
    }

    /// Writes what's waiting and lets Today, the streak and stats catch up (one revision bump).
    private func commitEdits() {
        writePendingEdit()
        guard needsRefresh else { return }
        needsRefresh = false
        store.save()
    }

    private func withDialogs(_ base: some View) -> some View {
        base
        .confirmationDialog(deleteTitle, isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                // Nothing typed is written into a deleted workout.
                pendingEdit = nil
                router.close(.session(session.id))
                if isLive {
                    // The running workout itself is deleted (not just what was done since Start).
                    let title = session.title
                    let undo = live.discard(deleteSession: true)
                    toasts.show("Deleted \u{201C}\(title)\u{201D}", symbol: "trash.fill", undo: undo)
                } else {
                    // Running on another device too (`SessionDelete`): it stops there once this syncs.
                    store.trash(session, toasts: toasts)
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if runsElsewhere { Text(SessionDelete.stopsThereToo) }
        }
        .confirmationDialog("Reset all sets?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset All Sets", role: .destructive) {
                if session.status.isPerformed { store.markNotDone(session) }
                content.resetProgress()
            }
        } message: {
            Text(session.status.isPerformed
                 ? "Every tick and logged number is cleared, and the workout no longer counts as done."
                 : "Every tick and logged number is cleared.")
        }
        .confirmationDialog("Mark as not done?", isPresented: $confirmNotDone, titleVisibility: .visible) {
            Button("Mark as Not Done", role: .destructive) { store.markNotDone(session) }
            Button("Keep as Done", role: .cancel) {}
        } message: {
            Text("No set is ticked any more. As not done, it doesn't count for your streak and stats.")
        }
    }

    private func withTemplateOffer(_ base: some View) -> some View {
        base
        .confirmationDialog("Update “\(session.templateName)”?", isPresented: showsTemplateOffer, titleVisibility: .visible, presenting: templateOffer) { offer in
            if !offer.loads.isEmpty {
                // A plan template takes loads only, into every week (`templateUpdateModes`).
                Button(offer.all.isEmpty ? "Save Loads to Plan" : "Heavier Loads Only") { applyTemplateUpdate(.loads) }
            }
            if !offer.all.isEmpty {
                Button(offer.loads.isEmpty ? "Update Template" : "Save All Changes") { applyTemplateUpdate(.everything) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { offer in
            Text(templateOfferMessage(offer))
        }
        // Whether "Update Template" would change anything, refreshed when the workout changes.
        .task(id: session.contentData) {
            templateDiffers = templateWouldChange()
        }
        .sheet(item: $logSession) { session in
            NavigationStack { LogPastWorkoutSheet(session: session) }
        }
        .sheet(item: $weekOptionsFor) { template in
            StartOptionsSheet(template: template, session: session)
        }
        .sheet(isPresented: $showReorder) {
            ReorderBlocksSheet(content: contentBinding)
        }
        .sheet(item: $shareRecap) { recap in
            ShareCardSheet(recap: recap)
                .presentationDetents([.large])
        }
    }

    private func load() {
        content = session.content
        lastSaved = content
        loadedData = session.contentData
        readState = session.contentReadState
    }

    // MARK: Update Template

    private var showsTemplateOffer: Binding<Bool> {
        Binding(get: { templateOffer != nil }, set: { if !$0 { templateOffer = nil } })
    }

    /// Whether an update the template takes (`templateUpdateModes`: a plan template loads only)
    /// would change it.
    private func templateWouldChange() -> Bool {
        guard session.templateID != nil else { return false }
        return store.templateUpdateModes(for: session).contains { !store.templateChanges(from: session, mode: $0).isEmpty }
    }

    /// Works out what the update would write, then asks with those lines.
    private func offerTemplateUpdate() {
        commitEdits()
        let modes = store.templateUpdateModes(for: session)
        let all = modes.contains(.everything) ? store.templateChanges(from: session, mode: .everything) : []
        let loads = modes.contains(.loads) ? store.templateChanges(from: session, mode: .loads) : []
        guard !all.isEmpty || !loads.isEmpty else {
            templateDiffers = false
            toasts.show("\u{201C}\(session.templateName)\u{201D} already matches", symbol: "checkmark.circle.fill")
            return
        }
        templateOffer = TemplateOffer(loads: loads, all: all)
    }

    private func templateOfferMessage(_ offer: TemplateOffer) -> String {
        let shown = offer.all.isEmpty ? offer.loads : offer.all
        var lines = Array(shown.prefix(6))
        if shown.count > 6 { lines.append("and \(shown.count - 6) more") }
        if offer.all.isEmpty {
            lines.append("Heavier loads go into every week of the plan; deload and test weeks stay as planned.")
        } else {
            lines.append(offer.loads.isEmpty
                         ? "Drop sets and warm-ups added during the workout stay out."
                         : "“Heavier Loads Only” keeps the sets and reps as planned.")
        }
        return lines.joined(separator: "\n")
    }

    private func applyTemplateUpdate(_ mode: TemplateUpdateMode) {
        let name = session.templateName
        let restore = store.updateTemplate(from: session, mode: mode)
        templateOffer = nil
        guard restore != nil else {
            toasts.show("\u{201C}\(name)\u{201D} wasn't changed – it was saved by a newer George", symbol: "exclamationmark.triangle")
            return
        }
        templateDiffers = templateWouldChange()
        let undo: (() -> Void)? = restore.map { restore in
            {
                restore()
                templateDiffers = true
            }
        }
        toasts.show("Updated \u{201C}\(name)\u{201D}", symbol: "arrow.triangle.2.circlepath", undo: undo)
    }

    private func discardDraftIfEmpty(_ id: UUID) {
        // Covered by a page opened on top of it (Back returns to it): not left yet.
        guard router.draftSessionID == id, !router.isCovered(.session(id)) else { return }
        router.draftSessionID = nil
        // Gone: no list or tab keeps it, to show it again as "Workout not found".
        if store.discardIfEmptyDraft(sessionID: id) { router.close(.session(id)) }
    }

    // MARK: Missing values

    /// "2 sets are missing a value. You can add them or leave them open." – a finished workout's
    /// done sets without their main value (reps, a time or a distance; a weight is never missing).
    private var missingValuesLine: String? {
        guard isPastWorkout, canEditContent, !runsElsewhere else { return nil }
        return BuddyCopy.missingValues(count: BuddyCopy.setsMissingAValue(in: content))
    }

    /// One calm line, no figure: the values can be added (Add Values unlocks Edit) or left open,
    /// which needs nothing. It goes once the last value is in.
    @ViewBuilder
    private var missingValuesSection: some View {
        if let line = missingValuesLine {
            missingValuesRow(line)
        }
    }

    private func missingValuesRow(_ line: String) -> some View {
        Section {
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(Tone.cautionText)
                        .accessibilityHidden(true)
                    Text(line)
                        .foregroundStyle(Ink.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
                if !isEditingPast {
                    Button {
                        withAnimation(.snappy) { isEditingPast = true }
                    } label: {
                        Label(BuddyCopy.addMissingValues, systemImage: "square.and.pencil")
                    }
                    .buttonStyle(.georgeSecondary(prominent: true))
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: Header

    /// The read-only header: what was done, when and how hard, at a glance.
    private var heroSection: some View {
        Section {
            DetailHero(
                title: session.title.isEmpty ? "Workout" : session.title,
                eyebrow: DetailHero.eyebrow(kind: session.kind.displayName, program: session.program?.name, status: heroStatus),
                focus: session.subtitle,
                figures: heroFigures,
                factLine: heroFactLine,
                tint: Color(hex: session.displayColorHex),
                symbol: session.kind.symbol
            )
        }
    }

    /// Said in the eyebrow when it isn't simply done: "Stopped early", "In progress".
    private var heroStatus: String? {
        session.status == .completed ? nil : session.status.displayName
    }

    /// "52 min | 18/18 sets | 4.2 t" – energy in place of volume for a workout without weights.
    private var heroFigures: [DetailHero.Figure] {
        var figures: [DetailHero.Figure] = []
        let duration = session.durationSeconds
        if duration >= 30 { figures.append(DetailHero.durationFigure(seconds: duration)) }
        figures.append(DetailHero.Figure(caption: "Sets", value: "\(session.doneSetCount)/\(session.setCount)"))
        // Working volume from the workout as loaded (the stored number is v7's total for older ones).
        let volume = content.workingVolumeKg(workoutKind: session.kind)
        if volume > 0 {
            figures.append(DetailHero.volumeFigure(kilograms: volume, unit: store.unit))
        } else if let energy = store.displayEnergy(for: session) {
            // "≈318" marks an estimate, as everywhere else.
            // "Calories", not "Energy": that's the daily check-in.
            figures.append(DetailHero.Figure(caption: "Calories", value: energy.number, unit: "kcal"))
        }
        return figures
    }

    /// "Tue, Nov 12 · 6:04 PM · Effort 8/10", the date in the locale's order as on Today and Finish
    /// (the energy has its own card below).
    private var heroFactLine: String {
        var parts = [session.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))]
        if let started = session.startedAt { parts.append(started.formatted(date: .omitted, time: .shortened)) }
        if session.effort > 0 { parts.append("Effort \(session.effort)/10") }
        return parts.joined(separator: " · ")
    }

    /// Title, subtitle, date and the detail chips: planned and live sessions, and a finished one after Edit.
    private var headerSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Title", text: $session.title, axis: .vertical)
                    .font(.title2.weight(.bold))
                    .onSubmit { store.save() }
                TextField("Subtitle (e.g. UPPER BODY + SHOULDER/WRIST HEALTH)", text: $session.subtitle, axis: .vertical)
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
                DatePicker(
                    session.status == .planned ? "Planned for" : "Date",
                    selection: Binding<Date>(
                        get: { session.status == .planned ? (session.plannedDate ?? Date()) : (session.startedAt ?? session.plannedDate ?? session.createdAt) },
                        set: { newDate in
                            // What was just typed is written first: the move rewrites the stored workout
                            // of a plan session (its first planned day).
                            commitEdits()
                            let previousDate = session.date
                            if session.status == .planned {
                                session.plannedDate = newDate
                            } else {
                                // The end moves along (same duration): heart rate from Health, Thalia and
                                // "today" read the workout's own time, not hours up to its old end. Numbers
                                // kept here move too, so they still count as kept once it had ended.
                                let shift = newDate.timeIntervalSince(previousDate)
                                if let end = session.endedAt, shift != 0 {
                                    session.endedAt = end.addingTimeInterval(shift)
                                    if let kept = store.healthMetrics(for: session.id) { kept.updatedAt = kept.updatedAt.addingTimeInterval(shift) }
                                }
                                session.startedAt = newDate
                                session.plannedDate = newDate
                            }
                            // "W46: 2 UPPER - 10.11" follows the new day; a typed title stays.
                            store.retitleIfAuto(session, previousDate: previousDate)
                            store.save()
                        }
                    ),
                    displayedComponents: session.status == .planned ? [.date] : [.date, .hourAndMinute]
                )
                .font(.subheadline)
                DisclosureGroup(isExpanded: $showDetails) {
                    VStack(alignment: .leading, spacing: 10) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                statusMenu
                                kindMenu
                                programMenu
                                priorityMenu
                                Button {
                                    session.isFavorite.toggle()
                                    store.save()
                                } label: {
                                    Chip(text: "Favorite", systemImage: session.isFavorite ? "star.fill" : "star", tint: session.isFavorite ? .yellow : Ink.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        TagEditor(tags: Binding(get: { session.tags }, set: { session.tags = $0; store.save() }))
                    }
                    .padding(.top, 6)
                } label: {
                    Text(detailsSummary)
                        .font(.subheadline)
                        .foregroundStyle(Ink.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var detailsSummary: String {
        var parts = [session.status.displayName, session.kind.displayName]
        if let program = session.program { parts.append(program.name) }
        if session.priority != .none { parts.append(session.priority.displayName) }
        return parts.joined(separator: " · ")
    }

    /// A planned session from a plan whose template is here: Start options can change its week,
    /// alternatives or parts (`store.reresolve`).
    private var canChangeWeek: Bool {
        session.status == .planned && !isLive && !runsElsewhere && canEditContent && session.templateID != nil
    }

    /// Opens Start options for this session (what was typed is written first).
    private func changeWeek() {
        commitEdits()
        guard let template = store.template(id: session.templateID), template.contentReadState.isEditable else {
            toasts.show("Its template isn't on this device – the week can't change", symbol: "exclamationmark.triangle")
            return
        }
        weekOptionsFor = template
    }

    /// "Repeat Week 8 Today" for a session from a plan (Do again makes the same week again).
    private var doAgainTitle: String {
        content.origin?.selection.stage.map { "Repeat Week \($0) Today" } ?? "Do Again Today"
    }

    private var startButtonTitle: String {
        if isLive { return "Open Live Workout" }
        if runsElsewhere { return "Continue Here" }
        return session.status == .partial ? "Continue Workout" : "Start Workout"
    }

    /// Start, continue – or take over a workout another device runs (asks first while one runs here).
    private func startOrContinue() {
        // Live mode starts from the stored workout: what was just typed goes with it.
        commitEdits()
        if runsElsewhere && !live.isActive {
            live.continueHere(session)
        } else {
            live.requestStart(.session(session))
        }
    }

    /// What ⌘↩ does on this screen (nil: a finished or skipped workout – the menu then starts the
    /// suggested one).
    private var startCommand: StartCommand? {
        guard session.status != .completed && session.status != .skipped else { return nil }
        let title = session.title.isEmpty ? "Workout" : session.title
        let verb: String
        if isLive {
            verb = "Show"
        } else if runsElsewhere || session.status == .partial {
            verb = "Continue"
        } else {
            verb = "Start"
        }
        return StartCommand(title: "\(verb) \(title)", isEnabled: canEditContent) { startOrContinue() }
    }

    /// Shown while another device runs this workout.
    private var runningElsewhereBanner: some View {
        Section {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(ThisDevice.runningTitle(for: session))
                        .font(.subheadline.weight(.semibold))
                    Text("Read-only here – changes would be overwritten. Continue Here to take it over.")
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                }
            } icon: {
                Image(systemName: "iphone.and.arrow.forward")
                    .foregroundStyle(.green)
            }
        }
    }

    /// Start / continue, always reachable at the bottom.
    @ViewBuilder
    private var actionBar: some View {
        if session.status != .completed && session.status != .skipped {
            Button {
                startOrContinue()
            } label: {
                Label(startButtonTitle, systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .onAccentLabel()
            }
            .buttonStyle(.glassProminent)
            .tint(.accentColor)
            // ⌘↩ is the Workout menu's item (it follows this screen), not a second shortcut here.
            .disabled(!canEditContent)
            .padding(.horizontal)
            .padding(.bottom, 8)
            .frame(maxWidth: 560)
        }
    }

    private var statusMenu: some View {
        Menu {
            ForEach(SessionStatus.allCases.filter { $0 != .active }) { status in
                Button {
                    commitEdits()
                    if status == .completed && !session.status.isPerformed && !isLive {
                        logSession = session
                    } else {
                        store.setStatus(status, for: [session])
                    }
                } label: {
                    Label(status.displayName, systemImage: status.symbol)
                }
            }
            .disabled(isLive)
        } label: {
            // Done is the accent; the other statuses stay neutral (green means a running clock).
            Chip(text: session.status.displayName, systemImage: session.status.symbol,
                 tint: session.status == .completed ? Tone.accent : Ink.secondary)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
    }

    private var kindMenu: some View {
        Menu {
            ForEach(WorkoutKind.presets) { kind in
                Button {
                    session.kind = kind
                    store.save()
                } label: {
                    Label(kind.displayName, systemImage: kind.symbol)
                }
            }
        } label: {
            KindBadge(kind: session.kind, compact: true)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
    }

    private var programMenu: some View {
        Menu {
            Button("No Program") { store.move([session], to: nil) }
            ForEach(programs) { program in
                Button {
                    store.move([session], to: program)
                } label: {
                    Label(program.name, systemImage: program.symbol)
                }
            }
        } label: {
            Chip(text: session.program?.name ?? "No Program", systemImage: "folder", tint: session.program.map { Color(hex: $0.colorHex) } ?? Ink.secondary)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
    }

    private var priorityMenu: some View {
        Menu {
            ForEach(Priority.allCases) { priority in
                Button {
                    session.priority = priority
                    store.save()
                } label: {
                    Label(priority.displayName, systemImage: priority.symbol)
                }
            }
        } label: {
            Chip(text: session.priority == .none ? "Priority" : session.priority.displayName, systemImage: session.priority.symbol, tint: session.priority.color)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
    }

    private var notesSection: some View {
        Section("Notes") {
            TextField("How did it feel? Anything to change next time?", text: $session.notes, axis: .vertical)
                .lineLimit(3...12)
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        #if os(iOS)
        // The hero below names the workout in full: no truncated second copy in the bar. The
        // navigation title stays for the back button's menu and VoiceOver. No shared glass: an
        // empty item must not leave an empty capsule in the bar.
        ToolbarItem(placement: .principal) { Text(verbatim: "").accessibilityHidden(true) }
            .sharedBackgroundVisibility(.hidden)
        #endif
        ToolbarItemGroup(placement: .georgeTrailing) {
            if isPastWorkout {
                // Share and Edit up here: a finished workout's page has no accent fill of its own.
                Button {
                    commitEdits()
                    shareRecap = WorkoutRecap.make(session: session, store: store, muscles: muscles, health: health)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Share workout")
                .help("Share workout")
                // A finished workout is read-only until Edit (its header, ticks, swipes and "+" change history).
                Button(isEditingPast ? "Done" : "Edit") {
                    if isEditingPast { commitEdits() }
                    withAnimation(.snappy) { isEditingPast.toggle() }
                }
                .fontWeight(isEditingPast ? .semibold : .regular)
            }
            Menu {
                // Copies of a workout this device can't fully read would come out empty or stripped.
                if canEditContent {
                    // Opens on top (with Back on the Mac); the list keeps this workout selected.
                    Button {
                        commitEdits()
                        let copy = store.duplicate(session, asPlannedOn: Date())
                        router.push(.session(copy.id))
                    } label: { Label(doAgainTitle, systemImage: "arrow.clockwise") }
                    Button {
                        commitEdits()
                        let template = store.saveAsTemplate(session, into: session.program)
                        router.push(.template(template.id))
                    } label: { Label("Save as New Template", systemImage: "square.on.square") }
                }
                if canEditContent && session.templateID != nil && templateDiffers {
                    Button {
                        offerTemplateUpdate()
                    } label: { Label("Update “\(session.templateName)” Template…", systemImage: "arrow.triangle.2.circlepath") }
                }
                Button {
                    session.isPinned.toggle()
                    store.save()
                } label: { Label(session.isPinned ? "Unpin" : "Pin", systemImage: "pin") }
                if canEditContent && !runsElsewhere && contentBinding.wrappedValue.blocks.count > 1 {
                    Button {
                        showReorder = true
                    } label: { Label("Reorder Exercises", systemImage: "arrow.up.arrow.down") }
                }
                if session.status.isPerformed && !isLive && canEditContent {
                    Button {
                        confirmReset = true
                    } label: { Label("Reset All Sets", systemImage: "arrow.uturn.backward") }
                }
                Divider()
                Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis")
            }
            .help("More")
        }
    }
}

/// Where a session from a plan came from: what its calendar week planned, what was chosen instead,
/// what was done and one chip per part – plus a move ("Week 5 plan · moved to Tue 4 Jan (week 6)")
/// and, before Start, a way to pick another week.
private struct SessionPlanSection: View {
    let session: WorkoutSession
    let content: WorkoutContent
    var onChangeWeek: (() -> Void)?
    @Environment(GeorgeStore.self) private var store

    var body: some View {
        if let origin = content.origin, let summary = content.planSummary(isPerformed: session.status.isPerformed) {
            Section {
                if let moved = PlanText.movedLine(origin: origin, plannedDay: store.plannedDay(of: session), plan: session.program?.plan,
                                                  calendar: store.calendar) {
                    Label(moved, systemImage: "calendar.badge.clock")
                        .font(.subheadline)
                }
                if !summary.planned.isEmpty {
                    block(summary.plannedTitle, lines: summary.planned, note: summary.versionNote)
                }
                block("Chosen", lines: [summary.chosen ?? "As planned"], note: nil)
                if !summary.done.isEmpty {
                    block("Done", lines: summary.done, note: nil)
                }
                if !summary.chips.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(summary.chips, id: \.self) { chip in
                            Chip(text: chip, tint: chip.hasSuffix("✓") ? Tone.goodText : Tone.cautionText)
                        }
                    }
                }
                if let onChangeWeek {
                    Button(action: onChangeWeek) {
                        Label("Change Week or Version…", systemImage: "slider.horizontal.3")
                    }
                }
            } header: {
                Text(title(origin))
            }
        }
    }

    /// "Week 9 of 12 · Deload", "Week 6 · calendar week 8"; the week count as it was then.
    private func title(_ origin: SessionOrigin) -> String {
        guard let stage = origin.selection.stage else { return "Plan" }
        var text = "Week \(stage)"
        if let count = origin.weekCount, count > 0 { text += " of \(count)" }
        if let kind = origin.weekKind, kind != .normal { text += " · \(origin.weekLabel ?? kind.displayName)" }
        if origin.isRepeat, let week = origin.programWeek { text += " · calendar week \(week)" }
        return text
    }

    private func block(_ title: String, lines: [String], note: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Ink.secondary)
            ForEach(lines, id: \.self) { line in
                Text(line)
                    .font(.subheadline)
            }
            if let note {
                Text(note)
                    .font(.caption)
                    .italic()
                    .foregroundStyle(Ink.secondary)
            }
        }
    }
}

/// Summary tiles for a finished workout – or, under its hero, plain rows for what the hero leaves out.
private struct StatsTilesSection: View {
    let session: WorkoutSession
    /// The hero above shows time, sets, volume (or energy without weights) and effort.
    var omitsHeroFigures = false
    @Environment(GeorgeStore.self) private var store
    @Environment(HealthKitManager.self) private var health
    @State private var metrics: HealthMetrics?

    var body: some View {
        // Measured (Watch, this device) or George's estimate – marked, so the two are never mixed up.
        let energy = EnergyDisplay.choose(measured: shown?.activeEnergy, estimated: session.energyKcal)
        let heartRate = shown?.averageHeartRate ?? 0
        // Working volume (no warm-ups, both sides) – the same number as the share card and Progress.
        let volume = session.content.workingVolumeKg(workoutKind: session.kind)
        let full = !omitsHeroFigures
        // Without weights the hero shows the energy instead of the volume.
        let showsEnergy = energy != nil && (full || volume > 0)
        Section {
            if full || showsEnergy || heartRate > 0 {
                if full {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
                        tile("Time", Format.minutes(session.durationSeconds), "clock")
                        tile("Sets", "\(session.doneSetCount)/\(session.setCount)", "checklist")
                        if volume > 0 { tile("Volume", RowFormat.volume(volume, unit: store.unit), "scalemass") }
                        if showsEnergy, let energy { tile("Calories", energy.text, "bolt.heart", note: energy.isMeasured ? nil : "estimated") }
                        if heartRate > 0 { tile("Avg HR", "\(Int(heartRate)) bpm", "heart") }
                        if session.effort > 0 { tile("Effort", "\(session.effort)/10", "gauge.with.dots.needle.67percent") }
                    }
                    .padding(.vertical, 4)
                } else {
                    // Under the hero only one or two figures are left: plain rows, not a lone tile in
                    // a card. "≈" in the energy already says it's an estimate.
                    if showsEnergy, let energy {
                        LabeledContent {
                            Text(energy.text).monospacedDigit()
                        } label: {
                            Label { Text("Calories") } icon: { Image(systemName: "bolt.heart").foregroundStyle(Ink.secondary) }
                        }
                    }
                    if heartRate > 0 {
                        LabeledContent {
                            Text("\(Int(heartRate)) bpm").monospacedDigit()
                        } label: {
                            Label { Text("Avg heart rate") } icon: { Image(systemName: "heart").foregroundStyle(Ink.secondary) }
                        }
                    }
                }
            }
            if session.healthWorkoutID != nil {
                // The words in the ink (pink text would fall under 4.5 : 1), the symbol pink.
                Label {
                    Text(session.recordedOnWatch ? "Recorded on Apple Watch · in Apple Health" : "Saved to Apple Health")
                        .foregroundStyle(Ink.secondary)
                } icon: {
                    Image(systemName: "heart.text.square.fill").foregroundStyle(.pink)
                }
                .font(.caption)
            }
        }
        .task(id: session.id) { await loadMetrics() }
    }

    /// The numbers kept here as this workout shows them: none for one part of a continued workout
    /// (the estimate then, and no heart rate).
    private var shown: MeasuredNumbers? {
        metrics.map { store.measuredNumbers($0, for: session) }
    }

    /// Heart rate is kept on-device; on another iPhone/iPad it's read back from Apple Health – over
    /// the times of George's Health workouts for it, never the time between two parts of a workout
    /// continued later (`MeasuredNumbers.heartRateWindows`). Numbers kept here that don't reach the
    /// workout's end are its own still when they were kept once it was recorded (it was moved to
    /// another date on another device); else they are one part's, and Health's heart rate of the
    /// whole workout replaces them.
    private func loadMetrics() async {
        let id = session.id
        let kept = store.healthMetrics(for: id)
        metrics = kept
        guard health.isAvailable, session.status.isPerformed, let end = session.endedAt else { return }
        if let kept, MeasuredNumbers.keptNumbersCover(workoutEnd: end, keptAt: kept.updatedAt) { return }
        let recorded = await health.workoutWindows(forSessionID: id)
        guard !Task.isCancelled, session.endedAt == end else { return }
        let active = session.accumulatedSeconds
        if let kept, kept.modelContext != nil,
           MeasuredNumbers.keptNumbersCover(healthWorkouts: recorded, activeSeconds: active, keptAt: kept.updatedAt) {
            kept.updatedAt = max(kept.updatedAt, end)
            store.save()
            return
        }
        let windows = MeasuredNumbers.heartRateWindows(healthWorkouts: recorded, start: session.startedAt, end: end, activeSeconds: active)
        guard !windows.isEmpty, let hr = await health.heartRate(in: windows), !Task.isCancelled, session.endedAt == end else { return }
        // Kept meanwhile (Finish, the watch's numbers): those stay.
        if let now = store.healthMetrics(for: id), now !== kept || MeasuredNumbers.keptNumbersCover(workoutEnd: end, keptAt: now.updatedAt) {
            metrics = now
            return
        }
        if kept == nil {
            store.recordHealthMetrics(sessionID: id, averageHeartRate: hr.average, maxHeartRate: hr.max, activeEnergy: nil)
        } else {
            // One part's calories never stand for the whole workout: George's estimate then.
            store.replaceHealthMetrics(sessionID: id, with: MeasuredNumbers(averageHeartRate: hr.average, maxHeartRate: hr.max))
        }
        metrics = store.healthMetrics(for: id)
    }

    private func tile(_ title: String, _ value: String, _ symbol: String, note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Ink.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(value)
                .font(.metric(.title3))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            if let note {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(Ink.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Ground.raised, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// Editable tag chips.
struct TagEditor: View {
    @Binding var tags: [String]
    @State private var draft = ""

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(tags, id: \.self) { tag in
                Button {
                    tags.removeAll { $0 == tag }
                } label: {
                    HStack(spacing: 3) {
                        Text("#" + tag)
                        Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                    }
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    // A tag, not an action: neutral, so the accent stays the action.
                    .background(Ink.primary.opacity(0.08), in: Capsule())
                    // The capsule stays small; the tap that removes it gets a 44-pt-high target.
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove tag \(tag)")
            }
            TextField("+ tag", text: $draft)
                .font(.caption)
                // As tall as a tag's target, so the flow's rows line up.
                .frame(width: 80)
                .frame(minHeight: 44)
                .onSubmit {
                    let cleaned = draft.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "").replacingOccurrences(of: ",", with: "")
                    if !cleaned.isEmpty && !tags.contains(cleaned) { tags.append(cleaned) }
                    draft = ""
                }
        }
    }
}
