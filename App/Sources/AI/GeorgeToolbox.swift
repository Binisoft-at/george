import Foundation
import BinisoftKit
import GeorgeCore

/// Where a conversation's cards go: the chat on screen, the live coach's line, the finish screen's
/// review. Each owner hands the toolbox its own.
struct CoachCardSink {
    /// The id the next proposal gets ("p-4").
    var nextID: @MainActor () -> String
    var addProposal: @MainActor (GeorgeAI.Proposal) -> Void
    var addReview: @MainActor (GeorgeAI.Review) -> Void
}

/// George AI's tools, answered from this device: the read tools from George's own store, library,
/// history, score and – only with the device switches – Nina, Thalia and Apple Health; the
/// propose tools check their input in GeorgeCore and hand a card to the chat. Nothing is saved
/// here: the person taps Add on the card (`CoachApply`).
///
/// Health rule: every value that comes from Apple Health or Hera goes in as `HealthDerived`, and
/// GeorgeCore leaves it out unless "Share Apple Health values" is on (`GeorgeAI.Sharing`).
@MainActor
final class GeorgeToolbox {
    let route: GeorgeAI.Route
    private weak var model: GeorgeAIModel?
    private let sink: CoachCardSink

    init(model: GeorgeAIModel, route: GeorgeAI.Route, sink: CoachCardSink) {
        self.model = model
        self.route = route
        self.sink = sink
    }

    /// Every tool in GeorgeCore's fixed order (the order is part of the cached prompt). The
    /// conversation keeps this toolbox alive; the toolbox only points weakly back to the model.
    var tools: AIToolList {
        GeorgeAI.toolbox { tool, call in
            await self.run(tool, call)
        }
    }

    // MARK: Running a tool

    func run(_ tool: GeorgeAI.Tool, _ call: AIToolCall) async -> AIToolResult {
        guard let model else { return GeorgeAI.notAvailable("This chat was closed.") }
        let sharing = model.sharing
        let input = call.input
        let timeZone = TimeZone.current
        let today = ExchangeDate.day(Date(), timeZone: timeZone)
        let store = model.store

        switch tool {
        case .getWorkouts:
            switch GeorgeAI.WorkoutsQuery.parse(from: input, today: today) {
            case .failure(let problems): return problems.result
            case .success(let query):
                return .json(GeorgeAI.workoutsResult(model.history(), query: query, sharing: sharing,
                                                     workoutKeys: workoutKeys(store), timeZone: timeZone))
            }

        case .getExerciseStats:
            switch GeorgeAI.ExerciseStatsQuery.parse(from: input) {
            case .failure(let problems): return problems.result
            case .success(let query):
                let sessions = model.history()
                let catalog = model.library.catalog
                let key = GeorgeAI.exerciseKey(for: query, sessions: sessions, catalog: catalog)
                let name = key.flatMap { model.library.exercise(id: $0)?.name } ?? query.exercise
                let rule = coachRule(exerciseID: key, name: name, in: store.settings.extras.coachRules)
                return .json(GeorgeAI.exerciseStatsResult(query, sessions: sessions, catalog: catalog, rule: rule,
                                                          now: Date(), timeZone: timeZone))
            }

        case .getTrainingSummary:
            switch GeorgeAI.TrainingSummaryQuery.parse(from: input) {
            case .failure(let problems): return problems.result
            case .success(let query):
                let healthEntries = sharing.healthValues ? model.health.externalWorkouts : []
                let week = store.streakSummary(healthEntries: healthEntries).thisWeek
                return .json(GeorgeAI.trainingSummaryResult(
                    query, sessions: model.history(), weekGoal: week.goal, load: model.georgeLoad(),
                    healthLoad: sharing.healthValues ? model.healthLoad() : nil,
                    trainingDays: store.trainingEntries(healthEntries: healthEntries), sharing: sharing,
                    now: Date(), calendar: store.calendar, timeZone: timeZone
                ))
            }

        case .getFitnessScore:
            switch GeorgeAI.DaysQuery.parse(from: input, tool: .getFitnessScore) {
            case .failure(let problems): return problems.result
            case .success:
                if model.isDemo { return .json(GeorgeAI.fitnessScoreResult(full: nil, georgeOnly: nil, sharing: sharing)) }
                if model.scores.georgeOnly == nil { await model.scores.refresh() }
                let full = sharing.healthValues ? GeorgeAI.HealthDerived(model.scores.aiSummary(includeHealth: true)) : nil
                return .json(GeorgeAI.fitnessScoreResult(full: full, georgeOnly: model.scores.aiSummary(includeHealth: false),
                                                         sharing: sharing))
            }

        case .getRecovery:
            switch GeorgeAI.DaysQuery.parse(from: input, tool: .getRecovery) {
            case .failure(let problems): return problems.result
            case .success(let query):
                let energy = store.fetchEnergy().map { EnergyEntry(date: $0.date, level: $0.level) }
                let body = sharing.healthValues ? model.health.readiness.map { GeorgeAI.HealthDerived(Self.bodySignals($0)) } : nil
                let hera = sharing.healthValues ? model.sisters.heraAISummary().map { GeorgeAI.HealthDerived($0) } : nil
                return .json(GeorgeAI.recoveryResult(energy: energy, days: query.days(endingOn: today), body: body, hera: hera,
                                                     sharing: sharing, timeZone: timeZone))
            }

        case .getNutrition:
            switch GeorgeAI.DaysQuery.parse(from: input, tool: .getNutrition) {
            case .failure(let problems): return problems.result
            case .success(let query):
                let summary = sharing.nina ? model.sisters.ninaAISummary(days: query.days) : nil
                return .json(GeorgeAI.nutritionResult(summary, sharing: sharing))
            }

        case .getGoals:
            let healthEntries = sharing.healthValues ? model.health.externalWorkouts : []
            let week = store.streakSummary(healthEntries: healthEntries).thisWeek
            let thalia = sharing.thalia ? await model.thaliaGoals() : nil
            return .json(GeorgeAI.goalsResult(profile: model.ownProfile(), weekGoal: (goal: week.goal, done: week.effectiveDays),
                                              thalia: thalia, sharing: sharing))

        case .searchExercises:
            switch GeorgeAI.ExerciseSearchQuery.parse(from: input) {
            case .failure(let problems): return problems.result
            case .success(let query):
                return .json(GeorgeAI.searchResult(query.run(in: model.library.catalog), query: query))
            }

        case .getMemory:
            return .json(GeorgeAI.memoryResult(store.settings.extras.aiMemoryNotes, at: Date(), timeZone: timeZone))

        case .proposeWorkout:
            guard route != .live else { return Self.notLive }
            let snapshot = store.importSnapshot()
            let outcome = GeorgeAI.proposeWorkout(input, id: sink.nextID(), toolUseID: call.id, catalog: model.library.catalog,
                                                  existing: snapshot.programs, sessions: snapshot.sessions)
            return deliver(outcome)

        case .proposeProgramCSV:
            guard route != .live else { return Self.notLive }
            let snapshot = store.importSnapshot()
            let outcome = GeorgeAI.proposeProgramCSV(input, id: sink.nextID(), toolUseID: call.id,
                                                     existing: snapshot.programs, sessions: snapshot.sessions)
            return deliver(outcome)

        case .proposeTutorial:
            guard route != .live else { return Self.notLive }
            return deliver(GeorgeAI.proposeTutorial(input, id: sink.nextID(), toolUseID: call.id, catalog: model.library.catalog))

        case .proposeMemoryNote:
            guard route != .live else { return Self.notLive }
            return deliver(GeorgeAI.proposeMemoryNote(input, id: sink.nextID(), toolUseID: call.id, now: Date(),
                                                      remembered: store.settings.extras.aiMemoryNotes, timeZone: timeZone))

        case .proposeCoachRules:
            guard route != .live else { return Self.notLive }
            return deliver(GeorgeAI.proposeCoachRules(input, id: sink.nextID(), toolUseID: call.id))

        case .proposeSetChange:
            return deliver(GeorgeAI.proposeSetChange(input, id: sink.nextID(), toolUseID: call.id, isLive: route == .live))

        case .publishReview:
            guard route != .live else { return Self.notLive }
            let published = GeorgeAI.publishReview(input)
            if let review = published.review { sink.addReview(review) }
            return published.result
        }
    }

    /// The card goes to the chat; the model gets the outcome at once.
    private func deliver(_ outcome: GeorgeAI.ProposalOutcome) -> AIToolResult {
        if let proposal = outcome.proposal { sink.addProposal(proposal) }
        return outcome.result
    }

    private static let notLive = GeorgeAI.notAvailable("Not during a live workout – keep to one short line and propose_set_change.")

    /// A performed session's template key (for get_workouts' workout_key filter and rows).
    private func workoutKeys(_ store: GeorgeStore) -> [UUID: String] {
        var keys: [UUID: String] = [:]
        var templateKeys: [UUID: String] = [:]
        for template in store.fetchTemplates() {
            templateKeys[template.id] = GeorgeStore.workoutKey(of: template, in: template.program?.plan)
        }
        for (session, template) in store.performedTemplateIDs() {
            if let key = templateKeys[template] { keys[session] = key }
        }
        return keys
    }

    /// The Smart Trainer's general rule for an exercise (not one limited to a workout).
    private func coachRule(exerciseID: String?, name: String, in rules: CoachRules) -> CoachRule? {
        rules.rules.first { rule in
            guard rule.workoutKey == nil else { return false }
            if let exerciseID, let id = rule.exerciseID, !id.isEmpty { return id == exerciseID }
            return rule.exercise.caseInsensitiveCompare(name) == .orderedSame
        }
    }

    /// Today's body signals from Apple Health, as the recovery tool shows them.
    static func bodySignals(_ readiness: BodyReadiness) -> AIJSON {
        var members: [String: AIJSON] = ["readiness_score": .number(Double(readiness.score))]
        if let hrv = readiness.hrvChange { members["hrv_change_percent"] = .number((hrv * 1000).rounded() / 10) }
        if let resting = readiness.restingHeartRateChange { members["resting_hr_change_bpm"] = .number((resting * 10).rounded() / 10) }
        if let sleep = readiness.sleepHours { members["sleep_hours"] = .number((sleep * 10).rounded() / 10) }
        return .object(members)
    }

    /// The Thalia measures linked to George (`app:george:…`), with their categories and goals – what
    /// "Share Thalia goals" sends. Nil when none is linked.
    nonisolated static func thaliaGoals(in catalog: ExchangeCatalog) -> AIJSON? {
        let linked = catalog.measures.filter { $0.link.hasPrefix("app:george:") }
        guard !linked.isEmpty else { return nil }
        var categories: [String: ExchangeCatalog.CategoryEntry] = [:]
        for category in catalog.categories where categories[category.key] == nil { categories[category.key] = category }
        var goals: [String: String] = [:]
        for goal in catalog.goals where goals[goal.key] == nil { goals[goal.key] = goal.title }
        let rows: [AIJSON] = linked.prefix(30).map { measure in
            let category = categories[measure.category]
            return .object([
                "measure": .string(measure.title),
                "unit": .string(measure.unit),
                "category": category.map { .string($0.title) } ?? .null,
                "goal": category.flatMap { goals[$0.goal] }.map { .string($0) } ?? .null,
            ])
        }
        return .object([
            "week": catalog.week.map { .string($0) } ?? .null,
            "linked_to_george": .array(rows),
        ])
    }
}

// MARK: - What the toolbox reads

extension GeorgeAIModel {
    /// George's performed workouts as records (the shared history index, oldest first).
    func history() -> [SessionRecord] {
        isDemo ? store.performedRecords() : SessionHistory.shared.records(store)
    }

    /// The profile as set in George: an age only from the birth year typed in Settings – one read
    /// from Apple Health goes in `healthAge` (`Brief.healthAge`).
    func ownProfile() -> TrainingProfile {
        let settings = store.settings
        return TrainingProfile(birthYear: settings.birthYear, experienceRaw: settings.experienceRaw, goalRaw: settings.goalRaw,
                               calendar: store.calendar)
    }

    /// The age from Apple Health's birth date, for a profile without one (Health-derived).
    func healthAge() -> GeorgeAI.HealthDerived<Int>? {
        guard store.settings.birthYear == 0 else { return nil }
        let year = UserDefaults.standard.integer(forKey: Prefs.healthBirthYear)
        guard year > 1900 else { return nil }
        let age = store.calendar.component(.year, from: Date()) - year
        return (10...110).contains(age) ? GeorgeAI.HealthDerived(age) : nil
    }

    /// Muscular load from George's own workouts only (other sports from Apple Health left out).
    func georgeLoad() -> GeorgeAI.MuscleLoad {
        Self.load(of: georgeAnalytics())
    }

    /// The load that counts other sports from Apple Health ("Count other sports") – Health-derived.
    func healthLoad() -> GeorgeAI.HealthDerived<GeorgeAI.MuscleLoad>? {
        guard let analytics = healthAnalytics(), analytics.countsOtherSports else { return nil }
        return GeorgeAI.HealthDerived(Self.load(of: analytics))
    }

    private static func load(of analytics: MuscleAnalytics) -> GeorgeAI.MuscleLoad {
        let whole = analytics.loadSummary(days: 1).current
        var muscles: [(group: MuscleGroup, point: LoadPoint)] = []
        for group in MuscleGroup.allCases {
            let point = analytics.loadSummary(group: group, days: 1).current
            if point.acuteSets >= 0.5 || point.usualSets >= 0.5 { muscles.append((group: group, point: point)) }
        }
        return GeorgeAI.MuscleLoad(whole: whole.status != .calibrating || whole.acuteSets > 0 ? whole : nil, muscles: muscles)
    }

    /// Thalia's catalog on this device, read off the main thread; nil in the demo and without one.
    func thaliaGoals() async -> AIJSON? {
        guard !isDemo else { return nil }
        let catalog = await Task.detached(priority: .userInitiated) { () -> ExchangeCatalog? in
            guard let folder = ThaliaExchange.appFolder() else { return nil }
            return ThaliaExchange.catalog(appFolder: folder)
        }.value
        return catalog.flatMap { GeorgeToolbox.thaliaGoals(in: $0) }
    }

    // MARK: The brief

    /// The first message's context for `route`: the athlete, the program, the week, records, what
    /// George remembers – and, only with their switches, Nina, Thalia and Apple Health.
    func brief(for route: GeorgeAI.Route, lastMessage: String?, energy: GeorgeAI.EnergyToday? = nil) async -> GeorgeAI.Brief {
        let sharing = self.sharing
        let records = history()
        let healthEntries = sharing.healthValues ? health.externalWorkouts : []
        let week = store.streakSummary(healthEntries: healthEntries).thisWeek
        let load = sharing.healthValues ? (healthLoad()?.value(sharing) ?? georgeLoad()) : georgeLoad()
        let status = GeorgeAI.statusLines(energy: energy ?? energyToday(), whole: load.whole, muscles: load.muscles)
        let recent = StatsEngine.personalRecords(in: records).sorted { $0.date > $1.date }

        var sections: [GeorgeAI.Brief.Section] = []
        if sharing.nina, let nina = sisters.ninaAISummary(days: 7) {
            sections.append(GeorgeAI.Brief.Section(title: "Nutrition from Nina (last 7 days)", json: nina, source: .nina))
        }
        if sharing.thalia {
            if let basis = sisters.planBasisAISummary() {
                sections.append(GeorgeAI.Brief.Section(title: "Goal basis from Thalia (Planbasis)", json: basis, source: .thalia))
            }
            if let goals = await thaliaGoals() {
                sections.append(GeorgeAI.Brief.Section(title: "Thalia goals linked to George", json: goals, source: .thalia))
            }
        }
        var healthSections: [GeorgeAI.HealthDerived<GeorgeAI.Brief.Section>] = []
        if sharing.healthValues {
            if let readiness = health.readiness {
                healthSections.append(GeorgeAI.HealthDerived(GeorgeAI.Brief.Section(title: "Body signals today",
                                                                                     json: GeorgeToolbox.bodySignals(readiness))))
            }
            if let hera = sisters.heraAISummary() {
                healthSections.append(GeorgeAI.HealthDerived(GeorgeAI.Brief.Section(title: "Hera", json: hera)))
            }
        }
        return GeorgeAI.Brief(
            route: route, replyLanguage: replyLanguage.resolved(lastMessage: lastMessage), unit: store.unit,
            profile: ownProfile(), status: status, program: programBrief(),
            weekGoal: (goal: week.goal, done: week.effectiveDays), lastWorkout: lastWorkoutLine(records),
            records: Array(recent.prefix(GeorgeAI.briefRecords * 3)), memory: store.settings.extras.activeMemoryNotes(at: Date()),
            sections: sections, healthSections: healthSections, healthAge: healthAge()
        )
    }

    /// Today's energy as George knows it: the check-in, else the energy rhythm (never Health).
    func energyToday() -> GeorgeAI.EnergyToday {
        let calendar = Calendar.current
        if let checkIn = store.fetchEnergy().last(where: { calendar.isDateInToday($0.date) }) { return .checkIn(checkIn.level) }
        if store.expectedLowEnergyDay(within: 0) != nil { return .lowExpected }
        return .unknown
    }

    /// The active program as the brief names it.
    func programBrief() -> GeorgeAI.ProgramBrief? {
        guard let program = store.activeProgram else { return nil }
        let plan = program.plan
        var week: Int?
        if case .week(let number)? = plan?.position(on: Date(), calendar: store.calendar) { week = number }
        let workouts = program.orderedTemplates.prefix(14).map { template in
            GeorgeAI.ProgramBrief.Workout(
                name: template.name, key: GeorgeStore.workoutKey(of: template, in: plan), scheduleDays: template.scheduleDays,
                exerciseCount: template.content.exerciseCount, minutes: template.estimatedMinutes > 0 ? template.estimatedMinutes : nil
            )
        }
        return GeorgeAI.ProgramBrief(name: program.name, key: plan?.key, week: week, weekCount: plan?.weekCount,
                                     workouts: Array(workouts), nextWorkout: store.nextWorkout()?.title)
    }

    /// "2026-12-22: Upper A, 52 min, 18 sets".
    private func lastWorkoutLine(_ records: [SessionRecord]) -> String? {
        guard let last = records.filter(\.isCompleted).max(by: { $0.date < $1.date }) else { return nil }
        let minutes = Int((last.durationSeconds / 60).rounded())
        var parts = [last.title]
        if minutes > 0 { parts.append("\(minutes) min") }
        let sets = last.content.workingSets
        if sets > 0 { parts.append("\(sets) sets") }
        return ExchangeDate.day(last.date, timeZone: .current) + ": " + parts.joined(separator: ", ")
    }
}
