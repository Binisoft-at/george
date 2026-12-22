import Foundation
import SwiftData
import BinisoftKit
import GeorgeCore

/// What Today shows, worked out from cached reads (GeorgeStore+Caches) and kept until what it is made
/// of changes – never worked out in a view body: the hero's state, facts, coach line and George's
/// line, the week agenda and its status line, the glance row, the recent workouts and the first-run
/// checklist.
extension GeorgeStore {
    // MARK: Types

    /// What Today's hero shows, in order of importance.
    enum TodayHero {
        case running(WorkoutSession)
        /// Running on another iPhone, iPad or Mac (synced).
        case otherDevice(WorkoutSession)
        case planned(WorkoutSession)
        case done(WorkoutSession)
        /// Goal met, nothing scheduled or tired muscles: the suggestion waits (`reason` in fragments).
        case rest(reason: String, suggestion: WorkoutTemplate)
        case suggestion(WorkoutTemplate)
        /// Nothing to start yet: the first-run checklist takes the hero's place.
        case start
    }

    /// How fresh the muscles a hero workout trains are, the tired ones and a fresher workout of the
    /// program.
    struct HeroReadiness {
        var score: Double
        var fatigued: [MuscleFreshness]
        var fresher: (template: WorkoutTemplate, score: Double)?
    }

    /// What the hero says about its workout. `readiness` and `coach` stay nil until the muscle engine
    /// is ready (read off the main thread at launch), so the line never flips from "all recovered".
    struct HeroNotes {
        var readiness: HeroReadiness?
        var coach: TodayCoachLine.Line?
        /// Why today is a rest day for this workout, in fragments ("Goal met · 3 of 3 days").
        var restReason: String?

        /// A fresher template deleted meanwhile is looked for again.
        var isAlive: Bool {
            guard let template = readiness?.fresher?.template else { return true }
            return template.modelContext != nil && !template.isDeleted
        }
    }

    /// This week on Today: the seven days (`WeekAgenda`), the workouts behind their entries and the
    /// template scheduled on each coming day that has no plan yet.
    struct TodayWeek {
        var days: [WeekAgenda.Day]
        var sessions: [UUID: WorkoutSession]
        /// Start of day → the program's template scheduled then (the day's "Plan" action).
        var scheduled: [Date: WorkoutTemplate]
    }

    /// The first-run checklist's steps that George can tell from the store.
    struct GettingStarted: Equatable {
        /// A program of your own (the "Stretch & Yoga" routines don't count).
        var hasProgram: Bool
        var programName: String?
        /// A weekly goal was chosen (Welcome, the checklist or Settings).
        var goalSet: Bool
        var goal: Int
        var hasPerformed: Bool
    }

    /// The Recovery tile: "3 recovering" over "ready by Thu".
    struct RecoveryGlance: Equatable {
        var value: String
        var meta: String
    }

    // MARK: Hero

    /// The hero's state: the running workout, one on another device, today's plan, what was done
    /// today, a rest day or the program's suggestion – else the checklist.
    func todayHero(live: LiveWorkoutController, muscles: MuscleAnalytics, healthEntries: [ActivityEntry]) -> TodayHero {
        if let session = live.session { return .running(session) }
        if let other = live.workoutOnOtherDevice { return .otherDevice(other) }
        if let planned = plannedToday().first { return .planned(planned) }
        if let done = performedToday().first { return .done(done) }
        if let suggestion = suggestedTemplate(in: cachedActiveProgram()) {
            if let reason = heroNotes(for: suggestion, muscles: muscles, healthEntries: healthEntries).restReason {
                return .rest(reason: reason, suggestion: suggestion)
            }
            return .suggestion(suggestion)
        }
        return .start
    }

    /// The notes on a template the hero offers.
    func heroNotes(for template: WorkoutTemplate, muscles: MuscleAnalytics, healthEntries: [ActivityEntry]) -> HeroNotes {
        heroNotes(id: template.id, kind: template.kind, templateID: template.id, muscles: muscles,
                  healthEntries: healthEntries) { template.content }
    }

    /// The notes on today's planned workout (its own content: a plan's week, edits made to it).
    func heroNotes(for session: WorkoutSession, muscles: MuscleAnalytics, healthEntries: [ActivityEntry]) -> HeroNotes {
        heroNotes(id: session.id, kind: session.kind, templateID: session.templateID, muscles: muscles,
                  healthEntries: healthEntries) { session.content }
    }

    /// Worked out once per workout, saved change, engine and quarter hour – not on every redraw (the
    /// fresher workout decodes every template of the program).
    private func heroNotes(id: UUID, kind: WorkoutKind, templateID: UUID?, muscles: MuscleAnalytics,
                           healthEntries: [ActivityEntry], content: () -> WorkoutContent) -> HeroNotes {
        // Asked first: it starts a build off the main thread when the engine's key moved on.
        let engine = muscles.engineIfReady()
        let key = StoreCaches.HeroKey(id: id, revision: revision, engine: engine == nil ? nil : muscles.readyEngineKey,
                                      quarterHour: Int(Date().timeIntervalSinceReferenceDate / 900), health: healthEntries)
        if let cached = caches.heroNotes[id], cached.key == key, cached.value.isAlive { return cached.value }
        let readiness = engine.map { heroReadiness(content: content(), kind: kind, excluding: templateID, engine: $0, muscles: muscles) }
        let week = streakSummary(healthEntries: healthEntries).thisWeek
        let notes = HeroNotes(
            readiness: readiness,
            coach: readiness.flatMap { coachLine(readiness: $0, templateID: templateID, week: week) },
            restReason: restReason(readiness: readiness, week: week)
        )
        if caches.heroNotes.count >= 8 { caches.heroNotes.removeAll() }
        caches.heroNotes[id] = (key: key, value: notes)
        return notes
    }

    /// The readiness of a workout on the engine that is ready (`MuscleAnalytics.readiness` and
    /// `fatiguedTargets` would build a new engine on the main thread after every saved change).
    private func heroReadiness(content: WorkoutContent, kind: WorkoutKind, excluding templateID: UUID?,
                               engine: MuscleEngine, muscles: MuscleAnalytics) -> HeroReadiness {
        let now = Date()
        let load = muscles.plannedLoad(content, kind: kind)
        let score = engine.readiness(for: load, at: now)
        let fatigued = Self.fatigued(load: load, engine: engine, at: now)
        // A fresher workout is only offered next to tired muscles – and only a clearly fresher one.
        var fresher: (template: WorkoutTemplate, score: Double)?
        if !fatigued.isEmpty {
            let others = (cachedActiveProgram()?.orderedTemplates ?? []).filter { $0.id != templateID && $0.isPlannable }
            let scored = others.compactMap { template -> (template: WorkoutTemplate, score: Double)? in
                let load = muscles.plannedLoad(template.content, kind: template.kind)
                guard !load.isEmpty else { return nil }
                return (template: template, score: engine.readiness(for: load, at: now))
            }
            if let best = scored.max(by: { $0.score < $1.score }), best.score >= score + 0.15 { fresher = best }
        }
        return HeroReadiness(score: score, fatigued: fatigued, fresher: fresher)
    }

    /// Muscles taking a tenth of the load or more that aren't recovered yet, most tired first.
    private static func fatigued(load: [MuscleGroup: Double], engine: MuscleEngine, at now: Date) -> [MuscleFreshness] {
        let total = load.values.reduce(0, +)
        guard total > 0 else { return [] }
        return load
            .filter { $0.value / total >= 0.1 }
            .map { engine.freshness(of: $0.key, at: now) }
            .filter { $0.status != .recovered }
            .sorted { $0.freshness < $1.freshness }
    }

    /// The hero's one coach sentence (`TodayCoachLine`): tired muscles, low energy, a goal with no day
    /// to spare, or when the workout was done last.
    private func coachLine(readiness: HeroReadiness, templateID: UUID?, week: CurrentWeek) -> TodayCoachLine.Line? {
        let today = calendar.startOfDay(for: Date())
        // Today's check-in wins over the rhythm's guess.
        let lowEnergy = energyTodayLevel().map { $0 <= 2 } ?? (expectedLowEnergyDay(within: 0) == today)
        // No goal talk in a break week, or on the Mac where Health workouts are missing.
        let goalCounts = week.status != .onBreak && week.goal > 0 && !MacHealth.streakMissesWorkouts(self)
        let available = week.remainingDays - (week.workedOutToday ? 1 : 0)
        let input = TodayCoachLine.Input(
            fatiguedMuscles: readiness.fatigued.map(\.group.displayName),
            readinessScore: readiness.score,
            fresherTemplate: readiness.fresher.map { (id: $0.template.id, title: $0.template.name) },
            lowEnergyToday: lowEnergy,
            daysLeftForGoal: goalCounts ? week.neededDays : nil,
            slackDays: goalCounts ? available - week.neededDays : nil,
            lastDoneText: templateID.flatMap { lastPerformedDate(of: $0) }.map(lastDoneText)
        )
        return TodayCoachLine.pick(input)
    }

    /// Today's rest day for the watch and the widgets (`WatchSnapshot.restDay`), as Today's hero has
    /// it: nothing planned or done today, the program's suggestion waits, and the week says rest –
    /// the goal is met, a break week or nothing scheduled today. Tired muscles, the hero's fourth
    /// reason, need the muscle engine, which the snapshot doesn't wait for: there the glances keep
    /// offering the workout. The caller leaves it out while a workout runs.
    func glanceRestReason(healthEntries: [ActivityEntry]) -> String? {
        guard plannedToday().isEmpty, performedToday().isEmpty,
              suggestedTemplate(in: cachedActiveProgram()) != nil else { return nil }
        return restReason(readiness: nil, week: streakSummary(healthEntries: healthEntries).thisWeek)
    }

    /// Why today is a rest day (nil: it isn't) – only when the week has room to spare.
    private func restReason(readiness: HeroReadiness?, week: CurrentWeek) -> String? {
        if week.status == .onBreak { return "Break week · rest as long as you need" }
        if week.neededDays == 0 { return "Goal met · \(week.effectiveDays) of \(week.goal) days" }
        let available = week.remainingDays - (week.workedOutToday ? 1 : 0)
        guard week.neededDays < available else { return nil }
        // The subtitle and This Week already carry the count; the hero says only why.
        if isUnscheduledDay(in: cachedActiveProgram()) { return "Nothing scheduled today" }
        // The fact only: George's line says that recovery is part of training (`BuddyCopy.restDay`).
        if let readiness, readiness.score < 0.7, !readiness.fatigued.isEmpty, readiness.fresher == nil {
            return "Muscles \(Int((readiness.score * 100).rounded()))% ready"
        }
        return nil
    }

    // MARK: George's line

    /// George's line on the hero (`BuddyCopy.today`), from what the hero shows: none while a workout
    /// runs (its card speaks); done today, a rest day, back after a longer break, ready for the next
    /// workout, or the way in. The hero keeps one sentence: it shows this only when no data-backed
    /// coach line applies (a way back in after a long break goes before a plain "everything's
    /// recovered"), and not in Quiet.
    ///
    /// The minutes are left out: the facts line above already says "~55 min".
    func todayBuddyLine(for hero: TodayHero, healthEntries: [ActivityEntry]) -> BuddyCopy.TodayLine? {
        var facts = BuddyCopy.TodayFacts()
        switch hero {
        case .running, .otherDevice:
            return nil
        case .done:
            facts.trainedToday = true
        case .rest(_, let suggestion):
            facts.isRestDay = true
            facts.nextWorkoutTitle = suggestion.name
        case .planned(let session):
            facts.nextWorkoutTitle = displayName(of: session)
        case .suggestion(let template):
            facts.nextWorkoutTitle = template.name
        case .start:
            // Nothing up next: with nothing at all George shows the way in.
            let state = gettingStarted()
            facts.hasAnyWorkout = state.hasPerformed || state.hasProgram
        }
        facts.daysSinceLastWorkout = daysSinceLastTraining(healthEntries: healthEntries)
        guard var line = BuddyCopy.today(facts) else { return nil }
        // No counted training day yet, but workouts were done (all shorter than the streak's
        // minimum): not "your first workout".
        if line.moment == .invitation, facts.daysSinceLastWorkout == nil, gettingStarted().hasPerformed {
            line.text = BuddyCopy.invitation(minutes: nil, firstWorkout: false)
        }
        return line
    }

    /// Whole days since the last training day – a George workout long enough to count, or an Apple
    /// Health one when they count (the streak's days, cached per saved change); nil without any.
    func daysSinceLastTraining(healthEntries: [ActivityEntry]) -> Int? {
        guard let last = trainingEntries(healthEntries: healthEntries).lazy.map(\.date).max() else { return nil }
        return max(0, calendar.daysBetween(last, Date()))
    }

    /// "W9 · 6 exercises · ~110 min · Last Mon": the week a Start runs (a plan), what's in it and when
    /// it was done last.
    func heroFacts(for template: WorkoutTemplate) -> String {
        var parts: [String] = []
        let line = startLine(for: template)
        if let line, let label = Self.planLabel(in: line.text, name: template.name) { parts.append(label) }
        if template.exerciseCount > 0 {
            parts.append("\(template.exerciseCount) exercise\(template.exerciseCount == 1 ? "" : "s")")
        }
        let minutes = line.map { Int((Double($0.seconds) / 60).rounded()) } ?? template.estimatedMinutes
        if minutes > 0 { parts.append("~\(minutes) min") }
        if let last = lastPerformedDate(of: template.id) { parts.append(lastDoneFact(last)) }
        return parts.joined(separator: " · ")
    }

    /// The same for today's planned workout.
    func heroFacts(for session: WorkoutSession) -> String {
        var parts: [String] = []
        let info = planInfo(for: session)
        if let label = info?.stageLabel { parts.append(label) }
        if session.exerciseCount > 0 {
            parts.append("\(session.exerciseCount) exercise\(session.exerciseCount == 1 ? "" : "s")")
        }
        if let seconds = info?.seconds, seconds > 0 {
            parts.append("~\(Int((Double(seconds) / 60).rounded())) min")
        } else if let minutes = template(id: session.templateID)?.estimatedMinutes, minutes > 0 {
            // Not from a plan: its template's estimate (sessions keep no minutes of their own).
            parts.append("~\(minutes) min")
        }
        if let templateID = session.templateID, let last = lastPerformedDate(of: templateID) { parts.append(lastDoneFact(last)) }
        return parts.joined(separator: " · ")
    }

    /// The plan's label in a start line ("W9" of "W9 · FULL BODY C · ~110 min"); nil without one.
    private static func planLabel(in text: String, name: String) -> String? {
        guard let first = text.components(separatedBy: " · ").first, !first.isEmpty,
              first != name, !first.hasPrefix("~") else { return nil }
        return first
    }

    /// When a template's workout was done last (its latest performed workout), kept per history.
    func lastPerformedDate(of templateID: UUID) -> Date? {
        if caches.lastPerformed?.history != historyRevision {
            var dates: [UUID: Date] = [:]
            // Only the fields: no workout's content is loaded.
            for session in fetchPerformedSessions(scalarsOnly: true) {
                guard let id = session.templateID else { continue }
                if let known = dates[id], known >= session.date { continue }
                dates[id] = session.date
            }
            caches.lastPerformed = (history: historyRevision, dates: dates)
        }
        return caches.lastPerformed?.dates[templateID]
    }

    /// "today", "yesterday", "Mon" within the week, else "12 Dec" – for "Last done Mon".
    func lastDoneText(_ date: Date) -> String {
        let days = calendar.daysBetween(date, Date())
        if days <= 0 { return "today" }
        if days == 1 { return "yesterday" }
        if days < 7 { return date.formatted(.dateTime.weekday(.abbreviated)) }
        return date.formatted(.dateTime.day().month(.abbreviated))
    }

    /// The hero's fact: "Done today", "Yesterday", "Last Mon", "Last 12 Dec".
    private func lastDoneFact(_ date: Date) -> String {
        let text = lastDoneText(date)
        switch text {
        case "today": return "Done today"
        case "yesterday": return "Yesterday"
        default: return "Last \(text)"
        }
    }

    // MARK: This week

    /// The week card's seven days: workouts done (the streak's flame on the days that count),
    /// planned (past ones missed), the program's templates on their weekdays and the energy dips.
    func weekAgenda(for week: CurrentWeek) -> [WeekAgenda.Day] {
        todayWeek(for: week).days
    }

    /// The week with the workouts and templates behind it, kept per revision, history, day and the
    /// days that count for the streak.
    func todayWeek(for week: CurrentWeek) -> TodayWeek {
        let cal = calendar
        let key = todayKey()
        let weekStart = cal.startOfDay(for: week.weekStart)
        // The flame goes where the streak's dots have it (a too-short routine doesn't count, an Apple
        // Health workout does).
        let counted = Set(week.dots.filter(\.didWorkout).map { cal.startOfDay(for: $0.date) })
        // Each workout still there and neither started nor skipped since: a Start or Skip may not have
        // moved the revision yet (as `plannedSessionsCached` checks).
        if let cached = caches.todayWeek, cached.key == key, cached.weekStart == weekStart, cached.counted == counted,
           cached.value.sessions.values.allSatisfy({ $0.modelContext != nil && !$0.isDeleted && $0.status != .active && $0.status != .skipped }),
           cached.value.scheduled.values.allSatisfy({ $0.modelContext != nil && !$0.isDeleted }) {
            return cached.value
        }
        let value = uncachedTodayWeek(weekStart: weekStart, counted: counted)
        caches.todayWeek = (key: key, weekStart: weekStart, counted: counted, value: value)
        return value
    }

    private func uncachedTodayWeek(weekStart: Date, counted: Set<Date>) -> TodayWeek {
        let cal = calendar
        let weekEnd = cal.addingDays(7, to: weekStart)
        func initial(_ name: String) -> String {
            name.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() } ?? "•"
        }
        var sessions: [UUID: WorkoutSession] = [:]
        var entries: [WeekAgenda.Entry] = []
        // Done, but on a day that doesn't count: listed on its day, without the flame.
        var uncounted: [Date: [WeekAgenda.Entry]] = [:]
        // This week's workouts only, without their content.
        let performed = fetchSessions(datedFrom: weekStart, scalarsOnly: true)
            .filter { $0.status.isPerformed && $0.date >= weekStart && $0.date < weekEnd }
            .sorted { $0.date < $1.date }
        for session in performed {
            let name = displayName(of: session)
            let day = cal.startOfDay(for: session.date)
            let entry = WeekAgenda.Entry(id: session.id, title: name, initial: initial(name), colorHex: session.displayColorHex,
                                         day: day, state: .done)
            sessions[session.id] = session
            if counted.contains(day) { entries.append(entry) } else { uncounted[day, default: []].append(entry) }
        }
        let planned = plannedSessionsCached()
            .filter { !isBlankPlan($0) && plannedDay(of: $0) >= weekStart && plannedDay(of: $0) < weekEnd }
            .sorted { $0.createdAt < $1.createdAt }
        for session in planned {
            let name = displayName(of: session)
            entries.append(WeekAgenda.Entry(id: session.id, title: name, initial: initial(name), colorHex: session.displayColorHex,
                                            day: cal.startOfDay(for: plannedDay(of: session)), state: .planned))
            sessions[session.id] = session
        }
        // The program's template on each weekday: the first one, as the week dots and reminders pick it.
        var byWeekday: [Int: WorkoutTemplate] = [:]
        for template in cachedActiveProgram()?.orderedTemplates ?? [] {
            for weekday in template.scheduleDays where byWeekday[weekday] == nil { byWeekday[weekday] = template }
        }
        let scheduled: [Int: (title: String, initial: String, colorHex: String?)] = byWeekday.mapValues { template in
            (title: template.name, initial: initial(template.name), colorHex: template.displayColorHex as String?)
        }
        var lowEnergy = Set<Int>()
        if let low = expectedLowEnergyDay(within: 6), low < weekEnd {
            lowEnergy.insert(cal.component(.weekday, from: low))
        }
        var days = WeekAgenda.build(weekStart: weekStart, today: Date(), entries: entries, scheduled: scheduled,
                                    lowEnergyWeekdays: lowEnergy, calendar: cal)
        var scheduledTemplates: [Date: WorkoutTemplate] = [:]
        for index in days.indices {
            let day = cal.startOfDay(for: days[index].date)
            if let extra = uncounted[day] {
                days[index].entries.insert(contentsOf: extra, at: 0)
                days[index].accessibilityText += ", done " + extra.map(\.title).joined(separator: " and ") + ", too short to count"
            }
            // An Apple Health workout counts too: the flame without a George workout behind it.
            if counted.contains(day), days[index].mark != .done {
                days[index].mark = .done
                days[index].accessibilityText += ", trained"
            }
            if case .scheduled = days[index].mark, let template = byWeekday[cal.component(.weekday, from: day)] {
                scheduledTemplates[day] = template
            }
        }
        return TodayWeek(days: days, sessions: sessions, scheduled: scheduledTemplates)
    }

    /// The week card's line and the short one for Today's subtitle: "2 of 3 days this week",
    /// "Goal met · 3 of 3 days", "Break week · streak safe", "Set a weekly goal to start a streak".
    func weekStatusLine(healthEntries: [ActivityEntry] = []) -> (long: String, short: String) {
        let key = todayKey()
        if let cached = caches.weekStatus, cached.key == key, cached.health == healthEntries { return cached.value }
        let summary = streakSummary(healthEntries: healthEntries)
        let week = summary.thisWeek
        let days = "\(week.effectiveDays) of \(week.goal) day\(week.goal == 1 ? "" : "s")"
        let value: (long: String, short: String)
        if week.status == .onBreak {
            value = summary.currentWeeks > 0 ? (long: "Break week · streak safe", short: "Break week")
                : (long: "Break week · no goal", short: "Break week")
        } else if week.goal == 0 || (settings.goalHistoryData == nil && summary.totalWorkoutDays == 0) {
            // A new user: no goal chosen and nothing trained yet.
            value = (long: "Set a weekly goal to start a streak", short: "No goal yet")
        } else if week.status == .goalMet {
            value = (long: "Goal met · \(days)", short: "Goal met")
        } else if MacHealth.streakMissesWorkouts(self) {
            // The Mac misses Apple Health workouts: no alarm the iPhone wouldn't raise.
            value = (long: "\(days) logged in George", short: days)
        } else {
            let note: String?
            switch week.status {
            // The streak's own words (`StreakSummary.headline`): a fact, no pressure.
            case .tight: note = "no day to spare"
            case .rescueAvailable: note = "a rescue saves it"
            case .creditWillCover: note = "a save covers it"
            case .atRisk: note = "streak at risk"
            default: note = nil
            }
            value = (long: ["\(days) this week", note].compactMap { $0 }.joined(separator: " · "), short: days)
        }
        caches.weekStatus = (key: key, health: healthEntries, value: value)
        return value
    }

    // MARK: Glance row, recent, checklist

    /// Today's energy check-in (1…5), nil before one.
    func energyTodayLevel() -> Int? {
        let key = todayKey()
        if let cached = caches.energyToday, cached.key == key { return cached.level }
        let start = calendar.startOfDay(for: Date())
        let descriptor = FetchDescriptor<EnergyCheckIn>(predicate: #Predicate { $0.date >= start },
                                                        sortBy: [SortDescriptor(\.date, order: .reverse)])
        // Apple Health's suggestion isn't an answer.
        let level = ((try? context.fetch(descriptor)) ?? []).first { $0.source != "health" }?.level
        caches.energyToday = (key: key, level: level)
        return level
    }

    /// The Recovery tile from the engine that is ready: muscles trained in the last two weeks that are
    /// still recovering, and when the last of them is ready. Nil until the engine is ready.
    func recoveryGlance(muscles: MuscleAnalytics) -> RecoveryGlance? {
        guard let engine = muscles.engineIfReady(), let engineKey = muscles.readyEngineKey else { return nil }
        let quarterHour = Int(Date().timeIntervalSinceReferenceDate / 900)
        if let cached = caches.recovery, cached.engine == engineKey, cached.quarterHour == quarterHour { return cached.value }
        let now = Date()
        let since = now.addingTimeInterval(-14 * 86_400)
        // Muscles not trained lately are fresh by definition – not news.
        let trained = engine.freshness(at: now).filter { ($0.lastTrained ?? .distantPast) >= since }
        let recovering = trained.filter { $0.status != .recovered }
        let value: RecoveryGlance
        if trained.isEmpty {
            value = RecoveryGlance(value: "Fresh", meta: "Nothing trained lately")
        } else if recovering.isEmpty {
            value = RecoveryGlance(value: "Recovered", meta: "All \(trained.count) trained muscles")
        } else {
            let hours = recovering.map(\.hoursUntilRecovered).max() ?? 0
            value = RecoveryGlance(value: "\(recovering.count) recovering", meta: readyText(now.addingTimeInterval(hours * 3600)))
        }
        caches.recovery = (engine: engineKey, quarterHour: quarterHour, value: value)
        return value
    }

    /// "ready later today", "ready tomorrow", "ready by Thu".
    private func readyText(_ date: Date) -> String {
        let days = calendar.daysBetween(Date(), date)
        if days <= 0 { return "ready later today" }
        if days == 1 { return "ready tomorrow" }
        if days < 7 { return "ready by \(date.formatted(.dateTime.weekday(.abbreviated)))" }
        return "ready by \(date.formatted(.dateTime.day().month(.abbreviated)))"
    }

    /// The last `limit` performed workouts (`recentPerformed`), fetched again only when the data or the
    /// day changes.
    func recentPerformedCached(limit: Int) -> [WorkoutSession] {
        let key = todayKey()
        if let cached = caches.recentPerformed, cached.key == key, cached.limit == limit,
           cached.sessions.allSatisfy({ $0.modelContext != nil && !$0.isDeleted && $0.status.isPerformed }) {
            return cached.sessions
        }
        let sessions = recentPerformed(limit: limit)
        caches.recentPerformed = (key: key, limit: limit, sessions: sessions)
        return sessions
    }

    /// What comes after today (`nextUp`), looked up again only when the data or the day changes: the
    /// done and rest heroes show it on every redraw.
    func nextUpCached() -> NextUp? {
        let key = todayKey()
        if let cached = caches.nextUp, cached.key == key {
            guard let next = cached.value else { return nil }
            let alive = (next.session.map { $0.modelContext != nil && !$0.isDeleted && $0.status == .planned } ?? true)
                && (next.template.map { $0.modelContext != nil && !$0.isDeleted } ?? true)
            if alive { return next }
        }
        let next = nextUp()
        caches.nextUp = (key: key, value: next)
        return next
    }

    /// The checklist's steps George can tell, per revision.
    func gettingStarted() -> GettingStarted {
        if let cached = caches.gettingStarted, cached.revision == revision { return cached.value }
        let program = fetchPrograms(includeArchived: false).first { !isRoutineProgram($0) }
        let completed = SessionStatus.completed.rawValue
        let partial = SessionStatus.partial.rawValue
        // A count, not the workouts.
        let performed = (try? context.fetchCount(FetchDescriptor<WorkoutSession>(
            predicate: #Predicate { $0.statusRaw == completed || $0.statusRaw == partial }))) ?? 0
        let value = GettingStarted(hasProgram: program != nil, programName: program?.name,
                                   goalSet: settings.goalHistoryData != nil, goal: settings.weeklyGoal,
                                   hasPerformed: performed > 0)
        caches.gettingStarted = (revision: revision, value: value)
        return value
    }

    private func todayKey() -> StoreCaches.TodayKey {
        StoreCaches.TodayKey(revision: revision, history: historyRevision, day: calendar.startOfDay(for: Date()))
    }
}
