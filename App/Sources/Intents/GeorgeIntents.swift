import Foundation
import AppIntents
import BinisoftKit
import CoreSpotlight
import GeorgeCore

/// Where App Intents (Siri, Shortcuts, the Action Button, Control Center, Live Activity and widget
/// buttons) reach the running app. GeorgeApp registers its store and live controller at launch –
/// also when the system launches George in the background just to run an intent.
@MainActor
enum GeorgeIntents {
    private(set) static var store: GeorgeStore?
    private(set) static var live: LiveWorkoutController?

    static func register(store: GeorgeStore, live: LiveWorkoutController) {
        self.store = store
        self.live = live
        WorkoutIntentRelay.handler = { action in try GeorgeIntents.handle(action) }
        // Siri learns the template names for "Start <template> in George" (refreshed again when
        // they change, see WidgetBridge.write).
        GeorgeShortcuts.updateAppShortcutParameters()
    }

    /// The controller, with a workout that was running when the app was closed attached again.
    static func liveController() throws -> (LiveWorkoutController, GeorgeStore) {
        guard let store, let live else { throw GeorgeIntentError.notReady }
        if !live.isActive { live.restore() }
        // Woken from the Lock Screen while cardio phases ran: they are caught up before the action
        // (a Pause then stops the phase that is really running, with its real time left).
        live.catchUpPhases()
        return (live, store)
    }

    private static func handle(_ action: WorkoutIntentAction) throws -> String {
        let (live, store) = try liveController()
        switch action {
        case .startNext:
            if live.isActive {
                live.isPresented = true
                return "Your workout is already running."
            }
            guard let next = store.nextWorkout() else {
                // Nothing planned: an empty workout, like "Start Suggested Workout" in the menu.
                live.requestStart(.empty(program: store.activeProgram, kind: nil, rescue: false))
                return "Starting an empty workout."
            }
            let target: LiveWorkoutController.StartTarget
            switch next {
            case .planned(let session): target = .session(session)
            case .template(let template): target = .template(template)
            }
            // The default week, said aloud ("Starting FULL BODY C, week 9."): no start options from Siri.
            let week = live.startWeek(of: target)
            live.requestStart(target, askStage: false)
            return startingLine(next.title, week: week)

        case .startTemplate(let id):
            return try startTemplate(id: id, live: live, store: store)

        case .primary:
            guard live.isActive else { throw GeorgeIntentError.noWorkout }
            // Paused: the big button carries on (as in the app) – it never logs a set then.
            if live.isPaused {
                live.primaryAction()
                return "Workout resumed."
            }
            guard live.currentSet != nil || live.content.nextPendingSet() != nil else {
                return "Every set is done. Finish the workout in George."
            }
            let wasStart = live.primaryIsStart
            live.primaryAction()
            return wasStart ? startedMessage(live) : loggedMessage(live)

        case .addRest(let seconds):
            guard live.isActive else { throw GeorgeIntentError.noWorkout }
            // Paused: no rest starts – only one stopped by Pause gets longer (it runs on with Resume).
            if live.isPaused && !live.hasPausedRest { return "Your workout is paused." }
            live.perform(.addRest(seconds))
            return "Rest is \(seconds) seconds longer."

        case .skipRest:
            guard live.isActive else { throw GeorgeIntentError.noWorkout }
            guard live.restEndsAt != nil || live.hasPausedRest else { return "You're not resting right now." }
            live.perform(.skipRest)
            return live.currentItem.map { "Rest skipped. Up now: \($0.displayName)." } ?? "Rest skipped."

        case .pause:
            guard live.isActive else { throw GeorgeIntentError.noWorkout }
            guard !live.isPaused else { return "Your workout is already paused." }
            live.perform(.pause)
            return "Workout paused."

        case .resume:
            guard live.isActive else { throw GeorgeIntentError.noWorkout }
            guard live.isPaused else { return "Your workout is already running." }
            live.perform(.resume)
            return "Workout resumed."
        }
    }

    /// Starts one template – "Start <template> in George" and the Workout widget's Start. Another
    /// workout running isn't replaced: George asks what to do with it.
    static func startTemplate(id: UUID?) throws -> String {
        let (live, store) = try liveController()
        return try startTemplate(id: id, live: live, store: store)
    }

    private static func startTemplate(id: UUID?, live: LiveWorkoutController, store: GeorgeStore) throws -> String {
        guard let found = store.template(id: id) else { throw GeorgeIntentError.templateNotFound }
        let wasActive = live.isActive
        let target = store.startTarget(for: found)
        let week = live.startWeek(of: target)
        // The default week (said in the dialog): Siri and the widget don't open the start options.
        live.requestStart(target, askStage: false)
        if wasActive { return "Another workout is running. Choose in George what to do with it." }
        return startingLine(found.name, week: week)
    }

    /// "Starting FULL BODY C, week 9." – the week only for a plan workout.
    static func startingLine(_ name: String, week: Int?) -> String {
        guard let week else { return "Starting \(name)." }
        return "Starting \(name), week \(week)."
    }

    private static func startedMessage(_ live: LiveWorkoutController) -> String {
        guard let item = live.currentItem else { return "Go." }
        return "Go: \(item.displayName)."
    }

    private static func loggedMessage(_ live: LiveWorkoutController) -> String {
        guard let item = live.currentItem, live.currentSet?.isDone == false else {
            return "Set done. That was the last one – finish the workout in George."
        }
        let rest = live.restRemaining()
        if rest > 0 { return "Set done. Rest \(rest) seconds, then \(item.displayName)." }
        return "Set done. Next: \(item.displayName)."
    }
}

// MARK: - Templates

/// A workout template, for "Start <template> in George", the Shortcuts app and Spotlight (which
/// opens it with OpenTemplateIntent).
struct TemplateEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Workout"
    static let defaultQuery = TemplateQuery()

    var id: UUID
    var name: String
    var detail: String
    /// "Gym" – Shortcuts can filter by it, Spotlight finds it.
    @Property(title: "Kind")
    var kind: String
    /// The program the template belongs to; nil for one on its own.
    @Property(title: "Program")
    var program: String?
    /// Spotlight's line and keywords, from the stored names (the content isn't decoded).
    var exerciseNames: [String]
    var exerciseCount: Int
    var minutes: Int

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(detail)")
    }

    @MainActor
    init(_ template: WorkoutTemplate) {
        id = template.id
        name = template.name
        detail = TemplateEntity.detail(exercises: template.exerciseCount, minutes: template.estimatedMinutes, program: template.program?.name)
        exerciseNames = template.exerciseNames.components(separatedBy: " · ").filter { !$0.isEmpty }
        exerciseCount = template.exerciseCount
        minutes = template.estimatedMinutes
        kind = template.kind.displayName
        let programName = template.program?.name ?? ""
        program = programName.isEmpty ? nil : programName
    }

    /// "Gym · 6 exercises · ~55 min" (Spotlight); without the kind, the Workout widget's line.
    static func summary(kind: String?, exercises: Int, minutes: Int) -> String {
        var parts: [String] = []
        if let kind, !kind.isEmpty { parts.append(kind) }
        if exercises > 0 { parts.append("\(exercises) exercise\(exercises == 1 ? "" : "s")") }
        if minutes > 0 { parts.append("~\(minutes) min") }
        return parts.joined(separator: " · ")
    }

    /// "Week 9 · 6 exercises · 110 min · Program".
    static func detail(exercises: Int, minutes: Int, program: String?, week: Int? = nil) -> String {
        var parts: [String] = []
        if let week { parts.append("Week \(week)") }
        if exercises > 0 { parts.append("\(exercises) exercise\(exercises == 1 ? "" : "s")") }
        if minutes > 0 { parts.append("\(minutes) min") }
        if let program, !program.isEmpty { parts.append(program) }
        return parts.joined(separator: " · ")
    }
}

/// Spotlight lists every template (WidgetBridge.write indexes them when one changes): the name,
/// "Gym · 6 exercises · ~55 min", and its exercises, program and kind as keywords.
extension TemplateEntity: IndexedEntity {
    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = defaultAttributeSet
        attributes.title = name
        attributes.contentDescription = TemplateEntity.summary(kind: kind, exercises: exerciseCount, minutes: minutes)
        attributes.keywords = exerciseNames + [program, kind].compactMap { $0 }
        return attributes
    }
}

struct TemplateQuery: EntityStringQuery {
    init() {}

    func entities(for identifiers: [UUID]) async throws -> [TemplateEntity] {
        await MainActor.run {
            identifiers.compactMap { id in GeorgeIntents.store?.template(id: id).map(TemplateEntity.init) }
        }
    }

    /// Every template, not only the suggested 30: by name or program, ignoring case and accents
    /// ("cafe" finds "Café").
    func entities(matching string: String) async throws -> [TemplateEntity] {
        await MainActor.run {
            guard let store = GeorgeIntents.store else { return [] }
            let needle = string.trimmingCharacters(in: .whitespacesAndNewlines)
            let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive]
            return TemplateQuery.ordered(in: store)
                .filter { template in
                    needle.isEmpty || template.name.range(of: needle, options: options) != nil
                        || (template.program?.name.range(of: needle, options: options) != nil)
                }
                .map(TemplateEntity.init)
        }
    }

    func suggestedEntities() async throws -> [TemplateEntity] {
        await MainActor.run { TemplateQuery.all() }
    }

    /// The first 30 (Siri's and Shortcuts' suggestions).
    @MainActor
    static func all() -> [TemplateEntity] {
        guard let store = GeorgeIntents.store else { return [] }
        return ordered(in: store).prefix(WidgetSnapshot.templateLimit).map(TemplateEntity.init)
    }

    /// Every template outside archived programs: the active program's first (in its order), then the
    /// others by last use.
    @MainActor
    static func ordered(in store: GeorgeStore) -> [WorkoutTemplate] {
        let program = store.activeProgram
        let ordered = program?.orderedTemplates ?? []
        // Without an active program, loose templates count too (a nil program id would drop them).
        let others = store.fetchTemplates()
            .filter { (program == nil || $0.program?.id != program?.id) && $0.program?.isArchived != true }
            .sorted { ($0.lastUsedAt ?? .distantPast) > ($1.lastUsedAt ?? .distantPast) }
        return ordered + others
    }
}

/// Opens a template's page – a Spotlight result, or "Open <template>" in Shortcuts.
struct OpenTemplateIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Workout"
    static let description = IntentDescription("Shows one of your workout templates in George.")
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "Workout")
    var target: TemplateEntity

    init() {}

    init(target: TemplateEntity) {
        self.target = target
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let store = GeorgeIntents.store else { throw GeorgeIntentError.notReady }
        guard store.template(id: target.id) != nil else { throw GeorgeIntentError.templateNotFound }
        Router.current?.open(.template(target.id), in: .templates)
        return .result()
    }
}

/// "Start UPPER in George".
struct StartTemplateIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Workout"
    static let description = IntentDescription("Starts one of your workout templates.")
    /// George comes to the front first: the workout starts in live mode there.
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "Workout")
    var template: TemplateEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Start \(\.$template)")
    }

    init() {}

    init(template: TemplateEntity) {
        self.template = template
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        // The same start as the Workout widget's (StartTemplateByIDIntent).
        let message = try GeorgeIntents.startTemplate(id: template.id)
        return .result(dialog: "\(message)")
    }
}

// MARK: - Siri and Shortcuts

/// Phrases for Siri, Spotlight and the Action Button (English only: the project has no
/// localized string catalogs yet).
struct GeorgeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartNextWorkoutIntent(),
            phrases: [
                "Start my workout in \(.applicationName)",
                "Start my next workout in \(.applicationName)",
                "Start a workout with \(.applicationName)",
                "Let's train with \(.applicationName)",
            ],
            shortTitle: "Start Workout",
            systemImageName: "figure.strengthtraining.traditional"
        )
        AppShortcut(
            intent: StartTemplateIntent(),
            phrases: [
                "Start \(\.$template) in \(.applicationName)",
                "Start \(\.$template) with \(.applicationName)",
            ],
            shortTitle: "Start a Template",
            systemImageName: "list.bullet.rectangle"
        )
        AppShortcut(
            intent: SetActionIntent(),
            phrases: [
                "Next set in \(.applicationName)",
                "Set done in \(.applicationName)",
                "Start my set in \(.applicationName)",
            ],
            shortTitle: "Next Set",
            systemImageName: "checkmark.circle"
        )
        AppShortcut(
            intent: AddRestIntent(),
            phrases: [
                "More rest in \(.applicationName)",
                "Add rest in \(.applicationName)",
            ],
            shortTitle: "Add Rest",
            systemImageName: "plus.circle"
        )
        AppShortcut(
            intent: SkipRestIntent(),
            phrases: [
                "Skip rest in \(.applicationName)",
                "Skip my rest in \(.applicationName)",
            ],
            shortTitle: "Skip Rest",
            systemImageName: "forward.end"
        )
        AppShortcut(
            intent: PauseWorkoutIntent(),
            phrases: [
                "Pause my workout in \(.applicationName)",
                "Pause \(.applicationName)",
            ],
            shortTitle: "Pause Workout",
            systemImageName: "pause.circle"
        )
        AppShortcut(
            intent: ResumeWorkoutIntent(),
            phrases: [
                "Resume my workout in \(.applicationName)",
                "Continue my workout in \(.applicationName)",
            ],
            shortTitle: "Resume Workout",
            systemImageName: "play.circle"
        )
        AppShortcut(
            intent: WorkoutStatusIntent(),
            phrases: [
                "How's my workout in \(.applicationName)",
                "Workout status in \(.applicationName)",
                "What's next in \(.applicationName)",
            ],
            shortTitle: "Workout Status",
            systemImageName: "text.bubble"
        )
        AppShortcut(
            intent: LogSetIntent(),
            phrases: [
                "Log a set in \(.applicationName)",
                "Log my set in \(.applicationName)",
            ],
            shortTitle: "Log Set",
            systemImageName: "square.and.pencil"
        )
        AppShortcut(
            intent: FinishWorkoutIntent(),
            phrases: [
                "Finish my workout in \(.applicationName)",
                "End my workout in \(.applicationName)",
            ],
            shortTitle: "Finish Workout",
            systemImageName: "flag.checkered"
        )
        // Ten App Shortcuts: Apple's limit – no 11th. A new one has to replace one of these.
    }
}

// MARK: - Widgets

extension WidgetBridge {
    @MainActor private static var shortcutTemplatesKey: [String] = []

    /// What the widgets show from the store, kept until the data, the history, the streak's days or
    /// the day change. Never rebuilt while a workout runs: its sets save without moving the revisions,
    /// and a logged set must not cost a fetch (the live view shows the workout, not these).
    private struct StoreParts {
        struct Key: Equatable {
            var store: ObjectIdentifier
            var revision: Int
            var historyRevision: Int
            var historyReady: Bool
            var day: Date
            var streakDots: [Bool]
        }

        var key: Key
        var next: WidgetSnapshot.Workout?
        var doneToday: WidgetSnapshot.Done?
        var marks: [WidgetSnapshot.DayMark]?
        var week: WidgetSnapshot.WeekTotals?
        var upcoming: [WidgetSnapshot.Upcoming]
    }

    @MainActor private static var lastParts: StoreParts?

    /// The Workout widget's templates (`WidgetSnapshot.templates`) and what they were built from: every
    /// template's id, name and edit time in list order. Checked only after the store's revision moved.
    @MainActor private static var templateRevision: (store: ObjectIdentifier, revision: Int)?
    @MainActor private static var templateKey: [String]?
    @MainActor private static var widgetTemplates: [WidgetSnapshot.Template]?
    /// The list on disk was read (a relaunch into a running workout): once, not on every live sync.
    @MainActor private static var templatesReadFromDisk = false
    /// The running Spotlight update: the next one waits for it, so they never interleave.
    @MainActor private static var spotlightUpdate: Task<Void, Never>?
    /// The next workout's exercise lines, per workout, edit, plan week and unit.
    @MainActor private static var exerciseLinesCache: (key: String, lines: [String]?)?

    /// Writes the Home Screen widgets' snapshot from the controller's snapshot (`makeSnapshot()`) plus
    /// what the store says about today and this week, reloading the widgets only when something
    /// changed. Also refreshes Siri's list of template names and Spotlight's templates when templates
    /// changed, and clears a Live Activity left over from an earlier run when no workout is running.
    /// Cheap enough to call on every `syncWatch()`: while a workout runs it reads nothing from the store.
    @MainActor
    static func write(snapshot: WatchSnapshot) {
        // Screenshot and demo runs keep the real widgets as they are.
        guard !LaunchOptions.current.isDemo else { return }
        // On the Mac too: Spotlight's templates follow the store there as well.
        let templates = GeorgeIntents.store.flatMap { templateList(in: $0, isLive: snapshot.live != nil) }
        #if os(iOS)
        publish(widgetSnapshot(from: snapshot, templates: templates))
        #else
        _ = templates
        #endif

        LiveActivityBridge.shared.reconcile(hasLiveWorkout: snapshot.live != nil)

        let templatesKey = snapshot.templates.map { "\($0.id)\($0.name)" }
        if templatesKey != shortcutTemplatesKey {
            shortcutTemplatesKey = templatesKey
            GeorgeShortcuts.updateAppShortcutParameters()
        }
    }

    @MainActor
    private static func widgetSnapshot(from snapshot: WatchSnapshot, templates: [WidgetSnapshot.Template]?) -> WidgetSnapshot {
        let store = GeorgeIntents.store
        let now = Date()
        let calendar = store?.calendar ?? .current
        let parts = store.flatMap { storeParts(in: $0, streak: snapshot.streak, isLive: snapshot.live != nil, now: now) }
        let streak = snapshot.streak.map { streak in
            WidgetSnapshot.Streak(
                weeks: streak.weeks, doneDays: streak.doneDays, goal: streak.goal, headline: streak.headline,
                dots: streak.dots, weekStart: streak.weekStart ?? calendar.weekStart(for: now), marks: parts?.marks
            )
        }
        let live = snapshot.live.map { state in
            WidgetSnapshot.Live(title: state.title, symbol: state.kind.symbol, tintHex: liveColorHex(state),
                                completedSets: state.completedSets, totalSets: state.totalSets)
        }
        return WidgetSnapshot(
            next: parts?.next ?? nextWorkout(from: snapshot), streak: streak, live: live, updatedAt: snapshot.generatedAt,
            doneToday: parts?.doneToday, week: parts?.week, upcoming: parts?.upcoming,
            // Only a time the owner chose ranks the widgets by the hour.
            trainingMinutes: ReminderScheduler.isEnabled ? ReminderScheduler.minutesAfterMidnight : nil,
            templates: templates,
            buddyQuiet: snapshot.buddyQuiet,
            restDay: snapshot.restDay
        )
    }

    /// The Workout widget's templates, rebuilt – and Spotlight's index with them – only when a
    /// template was added, renamed, edited, deleted or used (the order follows the last use). While a
    /// workout runs nothing is read: the last list stays (after a relaunch, the one on disk).
    @MainActor
    private static func templateList(in store: GeorgeStore, isLive: Bool) -> [WidgetSnapshot.Template]? {
        if isLive {
            if widgetTemplates == nil, !templatesReadFromDisk {
                templatesReadFromDisk = true
                widgetTemplates = read()?.templates
            }
            return widgetTemplates
        }
        let revision = (store: ObjectIdentifier(store), revision: store.revision)
        if let last = templateRevision, last.store == revision.store, last.revision == revision.revision { return widgetTemplates }
        templateRevision = revision
        let all = TemplateQuery.ordered(in: store)
        let key = all.map { "\($0.id.uuidString)|\($0.name)|\($0.updatedAt.timeIntervalSinceReferenceDate)" }
        guard key != templateKey else { return widgetTemplates }
        templateKey = key
        widgetTemplates = all.prefix(WidgetSnapshot.templateLimit).map { template in
            WidgetSnapshot.Template(
                id: template.id, name: template.name, symbol: template.kind.symbol, tintHex: template.displayColorHex,
                detail: TemplateEntity.summary(kind: nil, exercises: template.exerciseCount, minutes: template.estimatedMinutes),
                lastUsedAt: template.lastUsedAt
            )
        }
        updateSpotlight(all.map(TemplateEntity.init))
        return widgetTemplates
    }

    /// Replaces the templates in George's Spotlight index: removing them all first drops the deleted
    /// ones, which nothing else would.
    @MainActor
    private static func updateSpotlight(_ entities: [TemplateEntity]) {
        let previous = spotlightUpdate
        spotlightUpdate = Task { @MainActor in
            await previous?.value
            let index = CSSearchableIndex(name: "George.templates")
            do {
                try await index.deleteAppEntities(ofType: TemplateEntity.self)
                try await index.indexAppEntities(entities)
            } catch {
                AppLog.warning("Spotlight not updated: \(error.localizedDescription)", category: "intents")
            }
        }
    }

    /// The store's part of the snapshot (`StoreParts`): the last one while a workout runs (none before
    /// the first build), else rebuilt when its key moved.
    @MainActor
    private static func storeParts(in store: GeorgeStore, streak: WatchStreak?, isLive: Bool, now: Date) -> StoreParts? {
        if isLive { return lastParts }
        let calendar = store.calendar
        let key = StoreParts.Key(
            store: ObjectIdentifier(store), revision: store.revision, historyRevision: store.historyRevision,
            historyReady: SessionHistory.shared.isReady(store), day: calendar.startOfDay(for: now), streakDots: streak?.dots ?? []
        )
        if let cached = lastParts, cached.key == key { return cached }
        let templates = store.activeProgram?.orderedTemplates ?? []
        let planned = store.plannedSessionsCached()
            .filter { !store.isBlankPlan($0) }
            .sorted { $0.createdAt < $1.createdAt }
        let built = StoreParts(
            key: key,
            next: nextWorkout(in: store),
            doneToday: doneToday(in: store, now: now),
            marks: weekMarks(in: store, streak: streak, planned: planned, templates: templates, now: now),
            // Week totals read the history index: only once it is built (never a build on the main thread here).
            week: key.historyReady ? weekTotals(in: store, now: now) : nil,
            upcoming: upcoming(in: store, planned: planned, templates: templates, now: now)
        )
        lastParts = built
        return built
    }

    /// Same as "Start my workout": today's planned session, otherwise the program's suggestion.
    @MainActor
    private static func nextWorkout(in store: GeorgeStore) -> WidgetSnapshot.Workout? {
        guard let next = store.nextWorkout() else { return nil }
        switch next {
        case .planned(let session):
            let content = session.content
            let minutes = Int((WorkoutPace.plannedSeconds(of: content, defaultRest: store.settings.defaultRestSeconds) / 60).rounded())
            // "Week 9 · 6 exercises · 110 min" for a session of a plan week.
            let week = session.contentReadState.isEditable ? content.origin?.selection.stage : nil
            let exercises = week == nil ? session.exerciseCount : content.exerciseItems.count
            let lines = exerciseLines(key: "s\(session.id)-\(session.updatedAt.timeIntervalSinceReferenceDate)",
                                      items: content.allItems, unit: store.unit)
            return WidgetSnapshot.Workout(
                title: next.title,
                detail: TemplateEntity.detail(exercises: exercises, minutes: minutes, program: nil, week: week),
                symbol: session.kind.symbol, isPlanned: true, programName: session.program?.name ?? "",
                plannedDay: store.calendar.startOfDay(for: store.plannedDay(of: session)),
                id: session.id, isSession: true, exercises: lines, tintHex: session.displayColorHex,
                minutes: minutes, exerciseCount: exercises
            )
        case .template(let template):
            let start = templateStart(template, store: store)
            return WidgetSnapshot.Workout(
                title: template.name,
                detail: TemplateEntity.detail(exercises: start.exercises, minutes: start.minutes, program: nil, week: start.week),
                symbol: template.kind.symbol, isPlanned: false, programName: template.program?.name ?? "",
                id: template.id, isSession: false, exercises: start.lines, tintHex: template.displayColorHex,
                minutes: start.minutes, exerciseCount: start.exercises
            )
        }
    }

    /// What a Start of `template` runs: the week it uses (the default stage) with its numbers and
    /// exercises; a template without a plan as it is.
    @MainActor
    private static func templateStart(_ template: WorkoutTemplate, store: GeorgeStore) -> (week: Int?, exercises: Int, minutes: Int, lines: [String]?) {
        let edited = template.updatedAt.timeIntervalSinceReferenceDate
        if store.programPlan(for: template) != nil, template.contentReadState.isEditable {
            let choice = store.stageChoice(for: template)
            if choice.label != nil, let week = choice.selection.stage {
                let content = template.content
                let items = content.prescription(forWeek: week).flatMap(\.items)
                let exercises = items.filter(\.isExerciseItem).count
                let minutes = Int((Double(content.estimatedSeconds(forWeek: week)) / 60).rounded())
                let lines = exerciseLines(key: "t\(template.id)-\(edited)-w\(week)", items: items, unit: store.unit)
                return (week: week, exercises: exercises, minutes: minutes, lines: lines)
            }
        }
        let lines = exerciseLines(key: "t\(template.id)-\(edited)", items: template.content.allItems, unit: store.unit)
        return (week: nil, exercises: template.exerciseCount, minutes: template.estimatedMinutes, lines: lines)
    }

    /// Up to four lines of what a Start runs ("Bench Press 3 × 8 · 60 kg"; a cardio phase reads "Hard ·
    /// 4 × 4:00"). The content is decoded again only for another workout, an edit of it, another plan
    /// week or unit.
    @MainActor
    private static func exerciseLines(key: String, items: @autoclosure () -> [WorkoutItem], unit: WeightUnit) -> [String]? {
        let key = key + "-" + unit.rawValue
        if let cached = exerciseLinesCache, cached.key == key { return cached.lines }
        let lines = items().prefix(4).map { item in
            item.isExerciseItem ? "\(item.displayName) \(item.prescription(unit: unit))" : item.prescription(unit: unit)
        }
        let result: [String]? = lines.isEmpty ? nil : lines
        exerciseLinesCache = (key: key, lines: result)
        return result
    }

    /// The workout done today (the latest), with what comes after today.
    @MainActor
    private static func doneToday(in store: GeorgeStore, now: Date) -> WidgetSnapshot.Done? {
        guard let session = store.performedToday().first else { return nil }
        let next = store.nextUp(after: now)
        return WidgetSnapshot.Done(
            title: store.displayName(of: session), symbol: session.kind.symbol, tintHex: session.displayColorHex,
            minutes: Int((session.durationSeconds / 60).rounded()), sets: session.doneSetCount,
            finishedAt: session.endedAt ?? session.date, nextTitle: next?.name, nextDay: next?.date
        )
    }

    /// This week's strip as Today draws it (GeorgeCore `WeekAgenda`): the streak's done days (an
    /// Apple Health workout counts, a too-short routine doesn't), planned, missed and scheduled days.
    @MainActor
    private static func weekMarks(in store: GeorgeStore, streak: WatchStreak?, planned: [WorkoutSession], templates: [WorkoutTemplate],
                                  now: Date) -> [WidgetSnapshot.DayMark]? {
        guard let streak, streak.dots.count == 7 else { return nil }
        let calendar = store.calendar
        let weekStart = calendar.startOfDay(for: streak.weekStart ?? calendar.weekStart(for: now))
        let weekEnd = calendar.addingDays(7, to: weekStart)
        // This week's workouts without their content, for the names of the done days.
        let performed = store.fetchSessions(datedFrom: weekStart, scalarsOnly: true)
            .filter { $0.status.isPerformed && $0.date < weekEnd }
        var entries: [WeekAgenda.Entry] = []
        for (index, didWorkout) in streak.dots.enumerated() where didWorkout {
            let day = calendar.addingDays(index, to: weekStart)
            let ofDay = performed.filter { calendar.isDate($0.date, inSameDayAs: day) }
            if ofDay.isEmpty {
                entries.append(WeekAgenda.Entry(id: UUID(), title: "workout", initial: "", colorHex: nil, day: day, state: .done))
            }
            for session in ofDay {
                let name = store.displayName(of: session)
                entries.append(WeekAgenda.Entry(id: session.id, title: name, initial: WidgetWords.initial(name),
                                                colorHex: session.displayColorHex, day: day, state: .done))
            }
        }
        for session in planned {
            let day = store.plannedDay(of: session)
            guard day >= weekStart, day < weekEnd else { continue }
            let name = store.displayName(of: session)
            entries.append(WeekAgenda.Entry(id: session.id, title: name, initial: WidgetWords.initial(name),
                                            colorHex: session.displayColorHex, day: day, state: .planned))
        }
        var scheduled: [Int: (title: String, initial: String, colorHex: String?)] = [:]
        for template in templates {
            for weekday in template.scheduleDays where scheduled[weekday] == nil {
                scheduled[weekday] = (title: template.name, initial: WidgetWords.initial(template.name), colorHex: template.displayColorHex)
            }
        }
        let days = WeekAgenda.build(weekStart: weekStart, today: now, entries: entries, scheduled: scheduled,
                                    lowEnergyWeekdays: [], calendar: calendar)
        return days.map { day in
            switch day.mark {
            case .done:
                return WidgetSnapshot.DayMark(kind: .done, isToday: day.isToday, label: day.accessibilityText)
            case .planned(colorHex: let colorHex, initial: let initial):
                return WidgetSnapshot.DayMark(kind: .planned, initial: initial, tintHex: colorHex, isToday: day.isToday, label: day.accessibilityText)
            case .missed:
                return WidgetSnapshot.DayMark(kind: .missed, isToday: day.isToday, label: day.accessibilityText)
            case .scheduled(initial: let initial):
                return WidgetSnapshot.DayMark(kind: .scheduled, initial: initial, isToday: day.isToday, label: day.accessibilityText)
            case .none:
                return WidgetSnapshot.DayMark(kind: .none, isToday: day.isToday, label: day.accessibilityText)
            }
        }
    }

    /// This week so far against last week up to the same weekday (a Tuesday isn't measured against a
    /// whole week). Callers ask only once the history index is built.
    @MainActor
    private static func weekTotals(in store: GeorgeStore, now: Date) -> WidgetSnapshot.WeekTotals {
        let calendar = store.calendar
        let records = SessionHistory.shared.records(store)
        let start = calendar.weekStart(for: now)
        let current = StatsEngine.totals(of: records, in: DateInterval(start: start, end: calendar.addingDays(7, to: start)))
        let lastStart = calendar.addingWeeks(-1, to: start)
        let sameDays = calendar.daysBetween(start, now) + 1
        let last = StatsEngine.totals(of: records, in: DateInterval(start: lastStart, end: calendar.addingDays(sameDays, to: lastStart)))
        let compares = last.workouts > 0
        return WidgetSnapshot.WeekTotals(
            weekStart: start, workouts: current.workouts, sets: current.sets, volumeKg: current.volumeKg,
            workoutsDelta: compares ? current.workouts - last.workouts : nil,
            setsDelta: compares ? current.sets - last.sets : nil,
            volumeDeltaKg: compares ? current.volumeKg - last.volumeKg : nil,
            unit: store.unit
        )
    }

    /// The next three training days from today (today only while nothing is done yet): planned
    /// workouts, else the program's template for that weekday.
    @MainActor
    private static func upcoming(in store: GeorgeStore, planned: [WorkoutSession], templates: [WorkoutTemplate], now: Date,
                                 limit: Int = 3) -> [WidgetSnapshot.Upcoming] {
        let calendar = store.calendar
        let today = calendar.startOfDay(for: now)
        let trainedToday = !store.performedToday().isEmpty
        var rows: [WidgetSnapshot.Upcoming] = []
        for offset in 0..<8 where rows.count < limit {
            if offset == 0 && trainedToday { continue }
            let day = calendar.addingDays(offset, to: today)
            let ofDay = planned.filter { calendar.isDate(store.plannedDay(of: $0), inSameDayAs: day) }
            for session in ofDay where rows.count < limit {
                rows.append(WidgetSnapshot.Upcoming(title: store.displayName(of: session), day: day, symbol: session.kind.symbol,
                                                    tintHex: session.displayColorHex, isPlanned: true))
            }
            let weekday = calendar.component(.weekday, from: day)
            if ofDay.isEmpty, let template = templates.first(where: { $0.scheduleDays.contains(weekday) }) {
                rows.append(WidgetSnapshot.Upcoming(title: template.name, day: day, symbol: template.kind.symbol,
                                                    tintHex: template.displayColorHex, isPlanned: false))
            }
        }
        return rows
    }

    /// The running workout's colour: what the watch gets, else the session's own, else its kind's.
    @MainActor
    private static func liveColorHex(_ state: WatchLiveState) -> String {
        if let hex = state.colorHex { return hex }
        if let session = GeorgeIntents.live?.session, session.id == state.sessionID,
           session.modelContext != nil, !session.isDeleted, let hex = session.colorHex {
            return hex
        }
        return state.kind.colorHex
    }

    /// Without the store (never in practice): the suggested template of the snapshot.
    private static func nextWorkout(from snapshot: WatchSnapshot) -> WidgetSnapshot.Workout? {
        guard let template = snapshot.templates.first(where: \.isSuggested) ?? snapshot.templates.first else { return nil }
        return WidgetSnapshot.Workout(
            title: template.name,
            detail: TemplateEntity.detail(exercises: template.exerciseCount, minutes: template.estimatedMinutes, program: nil),
            symbol: template.kind.symbol, isPlanned: false, programName: template.programName,
            id: template.id, isSession: false, tintHex: template.kind.colorHex,
            minutes: template.estimatedMinutes, exerciseCount: template.exerciseCount
        )
    }
}
