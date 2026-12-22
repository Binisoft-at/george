import Foundation
import SwiftData
import BinisoftKit
import GeorgeCore

/// Planning, after-the-fact logging and Today's state: planned sessions that are reused instead of
/// duplicated, auto titles that follow the date, "done today" and rest days, the week plan, reminders.
extension GeorgeStore {
    // MARK: Planned sessions

    /// A planned session of `template` dated in the last two days or today. Starting the template starts
    /// that one, so starting UPPER doesn't put a second UPPER next to the planned one.
    func plannedSession(for template: WorkoutTemplate) -> WorkoutSession? {
        plannedSessionsToStart()[template.id]
    }

    /// Per template, the planned session a Start of it picks up (`plannedSession(for:)`): the latest
    /// one dated in the last two days or today – from one fetch, for lists that ask per row.
    func plannedSessionsToStart() -> [UUID: WorkoutSession] {
        let startOfToday = calendar.startOfDay(for: Date())
        let earliest = calendar.addingDays(-2, to: startOfToday)
        let end = calendar.addingDays(1, to: startOfToday)
        var result: [UUID: WorkoutSession] = [:]
        for session in plannedSessionsCached() {
            guard let templateID = session.templateID else { continue }
            let day = plannedDay(of: session)
            guard day >= earliest, day < end else { continue }
            if let kept = result[templateID], plannedDay(of: kept) >= day { continue }
            result[templateID] = session
        }
        return result
    }

    /// What a Start button for `template` starts: its planned session (see `plannedSession(for:)`) or a new one.
    func startTarget(for template: WorkoutTemplate) -> LiveWorkoutController.StartTarget {
        if let planned = plannedSession(for: template) { return .session(planned) }
        return .template(template)
    }

    /// Starts `template` through `live.requestStart` – its planned session when there is one
    /// ("Started your planned UPPER").
    func requestStart(_ template: WorkoutTemplate, live: LiveWorkoutController, toasts: ToastCenter? = nil) {
        guard let planned = plannedSession(for: template) else {
            live.requestStart(.template(template))
            return
        }
        live.requestStart(.session(planned))
        if live.session?.id == planned.id {
            toasts?.show("Started your planned \(template.name)", symbol: "calendar")
        }
    }

    /// The name a session goes by in lists and on Today (its template's name, else its title).
    func displayName(of session: WorkoutSession) -> String {
        session.templateName.isEmpty ? (session.title.isEmpty ? "Workout" : session.title) : session.templateName
    }

    // MARK: Auto titles

    /// The template name an automatic title was made from on `date` (nil when the title was typed).
    func autoTitleName(of session: WorkoutSession, on date: Date) -> String? {
        let names = session.templateName.isEmpty ? ["Workout", "Rescue"] : [session.templateName]
        return SessionNamer(pattern: settings.namingPattern, calendar: calendar)
            .generatedName(of: session.title, templateNames: names, date: date)
    }

    func isAutoTitle(_ session: WorkoutSession, on date: Date? = nil) -> Bool {
        autoTitleName(of: session, on: date ?? session.date) != nil
    }

    /// After a date change: an automatic title follows the new date ("W46: 2 UPPER - 10.11" →
    /// "W47: 1 UPPER - 16.11"). Typed titles are never touched. A session from a plan keeps its first
    /// planned day and the week it was planned for ("Week 5 plan · moved to Mon 4 Jan").
    func retitleIfAuto(_ session: WorkoutSession, previousDate: Date) {
        guard !calendar.isDate(previousDate, inSameDayAs: session.date) else { return }
        keepFirstPlannedDay(of: session, previousDate: previousDate)
        guard let name = autoTitleName(of: session, on: previousDate) else { return }
        session.title = title(for: name, on: session.date, excluding: session.id)
    }

    /// The first move of a session from a plan records the day it was planned for
    /// (`origin.originalDate`); its calendar week and stage stay. Plain workouts aren't even decoded.
    private func keepFirstPlannedDay(of session: WorkoutSession, previousDate: Date) {
        guard WorkoutContent.storedData(session.contentData, mayContain: .origin), session.contentReadState.isEditable,
              let moved = session.content.recordingMove(from: previousDate) else { return }
        session.storeContent(moved)
    }

    // MARK: Done, but not logged

    /// A sensible length for a session that's logged afterwards: what it took, else how long its
    /// template usually takes (median of the last times), else its planned length plus set-up time.
    func defaultMinutes(for session: WorkoutSession) -> Int {
        if session.durationSeconds > 0 { return Self.defaultMinutes(for: session) }
        let content = session.content
        return PastLog.defaultMinutes(recentDurations: recentDurations(ofTemplate: session.templateID, excluding: session.id),
                                      estimatedSeconds: content.estimatedSeconds(), exerciseCount: content.exerciseCount)
    }

    /// The same for a new workout from `template` (Log Past Workout).
    func defaultMinutes(for template: WorkoutTemplate) -> Int {
        let content = template.content
        return PastLog.defaultMinutes(recentDurations: recentDurations(ofTemplate: template.id),
                                      estimatedSeconds: content.estimatedSeconds(), exerciseCount: content.exerciseCount)
    }

    static func defaultMinutes(for session: WorkoutSession) -> Int {
        if session.durationSeconds > 0 { return max(5, Int((session.durationSeconds / 60).rounded())) }
        let content = session.content
        return PastLog.defaultMinutes(recentDurations: [], estimatedSeconds: content.estimatedSeconds(), exerciseCount: content.exerciseCount)
    }

    /// How long the template's last performed workouts took (seconds, the most recent first).
    func recentDurations(ofTemplate templateID: UUID?, excluding sessionID: UUID? = nil) -> [Double] {
        guard let templateID else { return [] }
        return fetchPerformedSessions(scalarsOnly: true)
            .filter { $0.templateID == templateID && $0.id != sessionID && $0.durationSeconds > 0 }
            .sorted { $0.date > $1.date }
            .prefix(5)
            .map(\.durationSeconds)
    }

    /// When the last performed workout started (its time of day becomes a bare day's start).
    func lastPerformedStart() -> Date? {
        let cal = calendar
        return fetchPerformedSessions(scalarsOnly: true)
            .compactMap(\.startedAt)
            .filter { !PastLog.isBareDay($0, calendar: cal) }
            .max()
    }

    /// The start for logging a workout of `minutes` afterwards on `planned`: a bare day (week plans
    /// sit at midnight) gets the usual time of day, and the workout ends by now.
    func pastLogStart(for planned: Date, minutes: Int) -> Date {
        PastLog.start(for: planned, minutes: minutes, usualStart: lastPerformedStart(), now: Date(), calendar: calendar)
    }

    /// "I did it but didn't log it": every set ticked with its planned numbers, the time and length set,
    /// energy estimated. `bodyMassKg`: Apple Health's latest value when there is one.
    /// `exactTime`: `date` is a start someone picked (the Log sheet) – otherwise a bare day (week plans
    /// sit at midnight) gets the usual time of day, and either way the workout ends by now.
    /// `parts`: for a workout with parts, the parts that were done ("Strength only"); the others are
    /// skipped and don't count. Nil: the parts its plan choice kept (`plannedParts`). A workout without
    /// parts ticks every set, as always.
    func markPerformed(_ session: WorkoutSession, date requested: Date, minutes: Int, bodyMassKg: Double? = nil, exactTime: Bool = false,
                       saving: Bool = true, parts: Set<WorkoutPart>? = nil) {
        let date = exactTime ? requested : pastLogStart(for: requested, minutes: minutes)
        let previousDate = session.date
        let seconds = Double(max(1, minutes) * 60)
        var content = session.content
        if content.hasParts {
            content.markPerformed(parts: parts ?? Set(content.plannedParts), at: date)
        } else {
            for item in content.allItems { content.setAllSets(of: item.id, done: true, at: date) }
            content.markAllDone(at: date)
        }
        session.content = content
        session.plannedDate = date
        session.startedAt = date
        session.resumedAt = nil
        session.endedAt = date.addingTimeInterval(seconds)
        session.accumulatedSeconds = seconds
        // The finish rule: a part left out on purpose still completes the workout.
        session.status = !content.hasParts || content.finishedCompletely() || content.totalSets == 0 ? .completed : .partial
        session.energyKcal = EnergyEstimator.kilocalories(
            kind: session.kind, durationSeconds: seconds, bodyMassKg: bodyMassKg ?? healthBodyMassKg ?? settings.bodyMassKg,
            effort: session.effort > 0 ? session.effort : nil
        )
        retitleIfAuto(session, previousDate: previousDate)
        if saving { save() }
    }

    /// Back to "planned": a performed session whose ticks were all taken back.
    func markNotDone(_ session: WorkoutSession) {
        if session.plannedDate == nil { session.plannedDate = session.date }
        session.status = .planned
        session.startedAt = nil
        session.endedAt = nil
        session.resumedAt = nil
        session.accumulatedSeconds = 0
        session.energyKcal = 0
        save()
    }

    /// Status after editing a performed session's sets: all done → completed, some → stopped early.
    /// Returns true when nothing is ticked any more (the view asks "Mark as not done?").
    @discardableResult
    func deriveStatus(of session: WorkoutSession, from content: WorkoutContent) -> Bool {
        guard session.status.isPerformed, content.totalSets > 0 else { return false }
        switch content.performedState {
        case .all:
            if session.status != .completed { session.status = .completed }
        case .some:
            if session.status != .partial { session.status = .partial }
        case .none:
            return true
        }
        return false
    }

    // MARK: Activities without a template

    /// Tennis, a run, a class: just the time, the kind and how hard it was.
    @discardableResult
    func logActivity(kind: WorkoutKind, name: String, start: Date, minutes: Int, effort: Int, notes: String = "", bodyMassKg: Double? = nil) -> WorkoutSession {
        let seconds = Double(max(1, minutes) * 60)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = trimmed.isEmpty ? kind.displayName : trimmed
        let session = WorkoutSession(title: title(for: base, on: start), kind: kind, status: .completed, plannedDate: start)
        session.templateName = base
        session.startedAt = start
        session.endedAt = start.addingTimeInterval(seconds)
        session.accumulatedSeconds = seconds
        session.effort = max(0, min(10, effort))
        session.notes = notes
        session.energyKcal = EnergyEstimator.kilocalories(
            kind: kind, durationSeconds: seconds, bodyMassKg: bodyMassKg ?? healthBodyMassKg ?? settings.bodyMassKg, effort: effort > 0 ? effort : nil
        )
        context.insert(session)
        save()
        AppLog.info("Activity logged (\(kind.rawValue), \(minutes) min)", category: "store")
        return session
    }

    // MARK: Today

    /// The active program's template for a day (its weekday's template, else the rotation) – e.g. to
    /// preselect the template when planning for that day.
    func suggestedTemplate(for date: Date) -> WorkoutTemplate? {
        suggestedTemplate(in: activeProgram, on: date)
    }

    /// Workouts done today, the latest first. Callers use `performedToday()` (GeorgeStore+Caches),
    /// which keeps the answer until the log or the day changes.
    func uncachedPerformedToday() -> [WorkoutSession] {
        let cal = calendar
        // Only today's workouts are fetched, not the whole log.
        return fetchSessions(datedFrom: cal.startOfDay(for: Date()))
            .filter { $0.status.isPerformed && cal.isDateInToday($0.date) }
            .sorted { ($0.endedAt ?? $0.date) > ($1.endedAt ?? $1.date) }
    }

    /// What comes after today: a planned session, a template scheduled on that weekday – or, without
    /// either in the next week, the program's rotation (no day).
    struct NextUp {
        var name: String
        var date: Date?
        var template: WorkoutTemplate?
        var session: WorkoutSession?
    }

    func nextUp(after day: Date = Date()) -> NextUp? {
        let cal = calendar
        let start = cal.startOfDay(for: day)
        let planned = plannedSessionsCached().filter { !isBlankPlan($0) }
        let program = activeProgram
        let templates = program?.orderedTemplates ?? []
        for offset in 1...7 {
            let date = cal.addingDays(offset, to: start)
            if let session = planned.filter({ cal.isDate(plannedDay(of: $0), inSameDayAs: date) }).min(by: { $0.createdAt < $1.createdAt }) {
                return NextUp(name: displayName(of: session), date: date, template: template(id: session.templateID), session: session)
            }
            let weekday = cal.component(.weekday, from: date)
            if let template = templates.first(where: { $0.scheduleDays.contains(weekday) }) {
                return NextUp(name: template.name, date: date, template: template, session: nil)
            }
        }
        guard let template = suggestedTemplate(in: program) else { return nil }
        return NextUp(name: template.name, date: nil, template: template, session: nil)
    }

    /// The program puts its templates on weekdays, and none is on `date`'s weekday.
    func isUnscheduledDay(_ date: Date = Date(), in program: Program?) -> Bool {
        let templates = program?.orderedTemplates ?? []
        guard templates.contains(where: { !$0.scheduleDays.isEmpty }) else { return false }
        let weekday = calendar.component(.weekday, from: date)
        return !templates.contains { $0.scheduleDays.contains(weekday) }
    }

    /// "Mon", "tomorrow", "today".
    func shortDay(_ date: Date) -> String {
        if calendar.isDateInToday(date) { return "today" }
        if calendar.isDateInTomorrow(date) { return "tomorrow" }
        return date.formatted(.dateTime.weekday(.abbreviated))
    }

    // MARK: Energy forecast

    /// The low day the energy rhythm expects within the next `days` days (start of day), if any.
    func expectedLowEnergyDay(within days: Int = 3) -> Date? {
        let today = calendar.startOfDay(for: Date())
        let low: Date?
        if let cache = lowEnergyCache, cache.revision == revision, cache.day == today {
            low = cache.value
        } else {
            let entries = fetchEnergy().map { EnergyEntry(date: $0.date, level: $0.level) }
            let insights = EnergyAnalysis.analyze(entries: entries, calendar: calendar)
            // Only a clear rhythm turns into advice on Today and in Plan Week (a weak one stays on Progress → Energy).
            let next: Date? = insights.cycle.flatMap { $0.strength >= 0.5 ? $0.nextLow : nil }
            low = next.map { calendar.startOfDay(for: $0) }
            lowEnergyCache = (revision: revision, day: today, value: low)
        }
        guard let low, low >= today, calendar.daysBetween(today, low) <= days else { return nil }
        return low
    }

    // MARK: Plan the week

    /// Workouts for the next `days` days: templates on their weekdays, the others spread over what's
    /// left of the weekly goal (days trained and days already planned count). Days that already have a
    /// workout are left free; the expected low-energy day is marked.
    func proposeWeek(from day: Date = Date(), days: Int = 7, healthEntries: [ActivityEntry] = []) -> [PlannedDay] {
        guard let program = activeProgram else { return [] }
        // Templates with nothing in them yet aren't planned.
        let templates = program.orderedTemplates.filter(\.isPlannable)
        guard !templates.isEmpty else { return [] }
        // Read once: the loops below use it for every workout and training day.
        let calendar = self.calendar
        let start = calendar.startOfDay(for: day)
        let end = calendar.addingDays(days, to: start)
        let weekStart = calendar.weekStart(for: start)
        // Busy days from the start of this week (and yesterday): the plan keeps rest days next to them.
        let busyFrom = min(weekStart, calendar.addingDays(-1, to: start))
        // Planned days count toward their week's goal – this week's and next week's in full.
        let plannedUntil = calendar.addingWeeks(1, to: calendar.weekStart(for: calendar.addingDays(-1, to: end)))
        // Only workouts from `busyFrom` on, without their content.
        let sessions = fetchSessions(datedFrom: busyFrom, scalarsOnly: true).filter { $0.status != .skipped }
        var busy = Set<Date>()
        var plannedDays = Set<Date>()
        for session in sessions {
            let date = calendar.startOfDay(for: session.status == .planned ? plannedDay(of: session) : session.date)
            if date >= busyFrom && date < end { busy.insert(date) }
            if session.status == .planned, !isBlankPlan(session), date >= start, date < plannedUntil { plannedDays.insert(date) }
        }
        // Days that count for the streak (a too-short routine doesn't, a counted Health workout does).
        let entries = trainingEntries(healthEntries: healthEntries)
        var trained = TrainingDays.days(inWeekStarting: weekStart, entries: entries, calendar: calendar)
        // A rescue workout counts double for the streak (once a week), so here too.
        if trained > 0, settings.rescueCountsDouble,
           entries.contains(where: { $0.isRescue && calendar.weekStart(for: $0.date) == weekStart }) {
            trained += 1
        }
        // A planned workout on a day that already counts adds no day.
        plannedDays.subtract(entries.map { calendar.startOfDay(for: $0.date) })
        // Nor does a new one: a day that counts (an Apple Health workout too) is taken, with rest next to it.
        for entry in entries {
            let date = calendar.startOfDay(for: entry.date)
            if date >= busyFrom && date < end { busy.insert(date) }
        }
        let suggestion = suggestedTemplate(in: program, on: start)
        let rotationStart = suggestion.flatMap { s in templates.firstIndex { $0.id == s.id } } ?? 0
        return WeekPlanner.propose(
            templates: templates.map { PlannableTemplate(id: $0.id, name: $0.name, scheduleDays: $0.scheduleDays) },
            rotationStart: rotationStart, weeklyGoal: settings.weeklyGoal, trainedThisWeek: trained, plannedDays: plannedDays,
            busyDays: busy, lowEnergyDay: expectedLowEnergyDay(within: days), from: start, days: days, calendar: calendar
        )
    }

    /// Creates the planned sessions in one go. Returns them (for the toast's Undo).
    @discardableResult
    func planWeek(_ entries: [(date: Date, template: WorkoutTemplate)]) -> [WorkoutSession] {
        let sessions = entries.sorted { $0.date < $1.date }.map { entry in
            makeSession(from: entry.template, date: calendar.startOfDay(for: entry.date), start: false)
        }
        AppLog.info("Week planned (\(sessions.count) workouts)", category: "store")
        return sessions
    }

    /// Removes planned sessions again (Undo after planning).
    func removePlanned(_ sessions: [WorkoutSession]) {
        for session in sessions where session.status == .planned { context.delete(session) }
        save()
    }

    /// A letter for the coming days on the week strip: the planned workout's initial, or the initial of
    /// the template scheduled on that weekday (`isPlanned` false).
    struct DayMark {
        var initial: String
        var isPlanned: Bool
        /// The template scheduled that day (not planned yet) – a tap on the dot plans it.
        var templateID: UUID? = nil
    }

    func dayMarks(for week: CurrentWeek) -> [Date: DayMark] {
        let cal = calendar
        let today = cal.startOfDay(for: Date())
        let planned = plannedSessionsCached().filter { !isBlankPlan($0) }
        let templates = activeProgram?.orderedTemplates ?? []
        func initial(_ name: String) -> String {
            name.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() } ?? "•"
        }
        var result: [Date: DayMark] = [:]
        for dot in week.dots where !dot.didWorkout && cal.startOfDay(for: dot.date) >= today {
            if let session = planned.first(where: { cal.isDate(plannedDay(of: $0), inSameDayAs: dot.date) }) {
                result[dot.date] = DayMark(initial: initial(displayName(of: session)), isPlanned: true)
            } else if let template = templates.first(where: { $0.scheduleDays.contains(cal.component(.weekday, from: dot.date)) }) {
                result[dot.date] = DayMark(initial: initial(template.name), isPlanned: false, templateID: template.id)
            }
        }
        return result
    }

    // MARK: Reminders

    /// Training days in the next `days` days (start of day → workout name): planned sessions, else the
    /// active program's template on that weekday. Days already trained are left out.
    func reminderWorkouts(days: Int = 7) -> [Date: String] {
        let cal = calendar
        let start = cal.startOfDay(for: Date())
        let end = cal.addingDays(days, to: start)
        let trainedToday = !performedToday().isEmpty
        var result: [Date: String] = [:]
        for session in fetchPlannedSessions().sorted(by: { $0.createdAt < $1.createdAt }) where !isBlankPlan(session) {
            let day = cal.startOfDay(for: plannedDay(of: session))
            guard day >= start, day < end, result[day] == nil else { continue }
            result[day] = displayName(of: session)
        }
        let templates = activeProgram?.orderedTemplates ?? []
        for offset in 0..<days {
            let day = cal.addingDays(offset, to: start)
            guard result[day] == nil else { continue }
            let weekday = cal.component(.weekday, from: day)
            if let template = templates.first(where: { $0.scheduleDays.contains(weekday) }) {
                result[day] = template.name
            }
        }
        if trainedToday { result[start] = nil }
        return result
    }

    // MARK: Adding exercises

    /// A new exercise for a workout or template: the library's defaults – or, when it was done before,
    /// last time's working sets as the new plan (warm-ups left out).
    func prefilledItem(from exercise: LibraryExercise, custom: UserExercise? = nil) -> WorkoutItem {
        var item = exercise.makeItem(defaultRest: nil)
        if exercise.id.hasPrefix("name:") { item.exerciseID = nil }
        if let custom {
            item.links = custom.links
            if !custom.imageURL.isEmpty { item.imageURL = custom.imageURL }
        }
        if let last = PreviousPerformanceCache.shared.sets(for: item.exerciseKey, store: self) {
            // Not the drop set of a "Can't finish" or other sets added just for that workout.
            let working = last.filter { $0.isDone && $0.kind != .warmup && $0.addedLive != true }.map { $0.promotedToTarget() }
            if !working.isEmpty { item.sets = working }
        }
        return item
    }

    /// Appends exercises to a template.
    func add(_ items: [WorkoutItem], to template: WorkoutTemplate) {
        var content = template.content
        content.append(items: items, asGroup: false)
        template.content = content
        template.program?.touch()
        save()
    }

    // MARK: Weeks of a plan on lists

    /// What a Start of a plan template would run, for lists, Up Next and the template page: the week
    /// (nil: the template's base) and its planned minutes ("W9 · FULL BODY C · ~110 min").
    struct WeekLine {
        var stage: Int?
        var seconds: Int
        var text: String
    }

    /// The week line of `template` for a new session on `date` (the default week, `stageChoice`); nil
    /// for a template without a plan in a program without one. Kept per revision and day
    /// (`PlanListCache`): lists ask per row.
    func weekLine(for template: WorkoutTemplate, on date: Date = Date()) -> WeekLine? {
        PlanListCache.shared.weekLine(for: template, on: date, store: self)
    }

    /// What a Start of `template` runs now: the planned session it picks up (`plannedSession(for:)`)
    /// with that session's week, else a new one for the default week (`weekLine`). Nil when that
    /// isn't from a plan. Kept per revision and day.
    func startLine(for template: WorkoutTemplate) -> WeekLine? {
        PlanListCache.shared.startLine(for: template, store: self)
    }

    /// The same as `weekLine`, worked out now. `lastStage`: the template's last performed stage – asked
    /// only for a template of a plan, as it looks through the history.
    func uncachedWeekLine(for template: WorkoutTemplate, on date: Date, lastStage: () -> Int?) -> WeekLine? {
        let plan = programPlan(for: template)
        // A plain template in a program without a plan isn't even decoded.
        guard plan != nil || WorkoutContent.storedData(template.contentData, mayContain: .plan) else { return nil }
        let content = template.content
        guard content.hasPlan || plan != nil else { return nil }
        let choice = content.stageChoice(position: plan?.position(on: date, calendar: calendar), plan: plan,
                                         lastStage: lastStage())
        let seconds = content.estimatedSeconds(forWeek: choice.selection.stage)
        return WeekLine(stage: choice.selection.stage, seconds: seconds,
                        text: PlanText.line(label: choice.label, name: template.name, seconds: seconds))
    }

    /// The stage of every template's latest performed plan session (template id → week), in one pass
    /// over the history – what `lastPerformedStage(of:before:)` gives for one template.
    func lastPerformedStages() -> [UUID: Int] {
        var templateOf: [UUID: UUID] = [:]
        for session in fetchPerformedSessions(scalarsOnly: true) {
            if let templateID = session.templateID { templateOf[session.id] = templateID }
        }
        guard !templateOf.isEmpty else { return [:] }
        var seen = Set<UUID>()
        var stages: [UUID: Int] = [:]
        // Oldest first: the newest session with an origin decides, as for one template.
        for record in SessionHistory.shared.records(self).reversed() {
            guard let templateID = templateOf[record.id], !seen.contains(templateID), let origin = record.content.origin else { continue }
            seen.insert(templateID)
            if let stage = origin.selection.stage { stages[templateID] = stage }
        }
        return stages
    }

    /// The latest performed plan session of `template`: its week and day (Start options: "last done:
    /// week 8 (Fri 22 Jan)"). Nil when none was performed from a plan.
    func lastPlanSession(of template: WorkoutTemplate) -> (stage: Int, date: Date)? {
        guard SessionHistory.shared.isReady(self) else {
            // At launch, before the shared history is in: this template's workouts only.
            guard let latest = latestPlanSessionReadingOwn(template, before: nil) else { return nil }
            return latest.origin.selection.stage.map { (stage: $0, date: latest.date) }
        }
        let ids = Set(fetchPerformedSessions(scalarsOnly: true).filter { $0.templateID == template.id }.map(\.id))
        guard !ids.isEmpty else { return nil }
        for record in SessionHistory.shared.records(self).reversed() where ids.contains(record.id) {
            guard let origin = record.content.origin else { continue }
            return origin.selection.stage.map { (stage: $0, date: record.date) }
        }
        return nil
    }

    /// What lists show about a session made from a plan: its week, planned minutes, part chips once
    /// performed, and where it was first planned.
    struct SessionPlanInfo {
        /// "W9", "W6 · calendar W8".
        var stageLabel: String?
        var seconds: Int
        /// "Strength ✓ · Cardio skipped" (performed, with parts).
        var chips: String?
        var stage: Int?
        /// The calendar week it was planned for, and its first planned day once moved.
        var programWeek: Int?
        var originalDate: Date?
    }

    /// The plan facts of `session` for its row; nil for a workout not made from a plan. Kept per
    /// session until it changes (`PlanListCache`).
    func planInfo(for session: WorkoutSession) -> SessionPlanInfo? {
        PlanListCache.shared.planInfo(for: session)
    }

    /// "W9 · FULL BODY C · ~110 min" for a planned session from a plan; nil for any other.
    func plannedLine(for session: WorkoutSession) -> String? {
        guard session.status == .planned, let info = planInfo(for: session), let label = info.stageLabel else { return nil }
        return PlanText.line(label: label, name: displayName(of: session), seconds: info.seconds)
    }

    /// "Week 9 · Gym 2 of 3 · Cardio 1 of 3" for the active program's week that `date` falls in: units
    /// done in that program week (it may start on any weekday) of the units its workouts prescribe.
    /// Nil when the program has no plan or `date` is in none of its weeks. Kept per revision and day.
    func programWeekUnitsLine(on date: Date = Date()) -> String? {
        PlanListCache.shared.unitsLine(on: date, store: self)
    }

    /// The same, worked out now.
    func uncachedProgramWeekUnitsLine(on date: Date) -> String? {
        guard let program = activeProgram, let plan = program.plan,
              case .week(let week)? = plan.position(on: date, calendar: calendar),
              let interval = plan.dates(ofWeek: week, calendar: calendar) else { return nil }
        let planned = program.orderedTemplates.filter(\.isPlannable).reduce(UnitCounts()) { total, template in
            total + template.content.plannedUnits(forWeek: week, kind: template.kind)
        }
        return PlanText.unitsLine(week: week, done: unitCounts(in: interval), planned: planned)
    }
}

/// Plan lines for lists, kept between redraws: a list asks per row, and a line decodes its template
/// and looks through the history. Template lines, start lines and the units line are kept per
/// revision and day; a session's facts until it changes (`updatedAt`).
@MainActor
final class PlanListCache {
    static let shared = PlanListCache()

    private struct Key: Equatable {
        var store: ObjectIdentifier
        var revision: Int
        var day: Date
    }

    private struct LineKey: Hashable {
        var template: UUID
        var day: Date
    }

    private var key: Key?
    private var lines: [LineKey: GeorgeStore.WeekLine?] = [:]
    private var lastStages: [UUID: Int]?
    /// Template id → the line of what its Start runs today, and the planned sessions a Start picks up.
    private var starts: [UUID: GeorgeStore.WeekLine?] = [:]
    private var plannedToStart: [UUID: WorkoutSession]?
    private var units: [Date: String?] = [:]
    private var sessions: [UUID: (updatedAt: Date, info: GeorgeStore.SessionPlanInfo?)] = [:]

    func weekLine(for template: WorkoutTemplate, on date: Date, store: GeorgeStore) -> GeorgeStore.WeekLine? {
        refresh(store)
        let lineKey = LineKey(template: template.id, day: store.calendar.startOfDay(for: date))
        if let kept = lines[lineKey] { return kept }
        // The history is read once, and only when a template of a plan asks – at launch, before it is
        // in, only this template's workouts.
        let line = store.uncachedWeekLine(for: template, on: date) {
            guard SessionHistory.shared.isReady(store) else { return store.lastPerformedStage(of: template, before: nil) }
            if self.lastStages == nil { self.lastStages = store.lastPerformedStages() }
            return self.lastStages?[template.id]
        }
        lines[lineKey] = line
        return line
    }

    func startLine(for template: WorkoutTemplate, store: GeorgeStore) -> GeorgeStore.WeekLine? {
        refresh(store)
        if let kept = starts[template.id] { return kept }
        // A template without a plan has no week to show: its lists don't fetch the planned sessions.
        var line = weekLine(for: template, on: Date(), store: store)
        if line != nil {
            if plannedToStart == nil { plannedToStart = store.plannedSessionsToStart() }
            if let planned = plannedToStart?[template.id] {
                // Start picks up this session: its own week, whatever the default week is now.
                line = planInfo(for: planned).flatMap { info in
                    info.stageLabel.map { label in
                        GeorgeStore.WeekLine(stage: info.stage, seconds: info.seconds,
                                             text: PlanText.line(label: label, name: template.name, seconds: info.seconds))
                    }
                }
            }
        }
        starts[template.id] = line
        return line
    }

    func unitsLine(on date: Date, store: GeorgeStore) -> String? {
        refresh(store)
        let day = store.calendar.startOfDay(for: date)
        if let kept = units[day] { return kept }
        let line = store.uncachedProgramWeekUnitsLine(on: date)
        units[day] = line
        return line
    }

    func planInfo(for session: WorkoutSession) -> GeorgeStore.SessionPlanInfo? {
        if let kept = sessions[session.id], kept.updatedAt == session.updatedAt { return kept.info }
        var info: GeorgeStore.SessionPlanInfo?
        // Plain workouts (most of the log) aren't decoded.
        if WorkoutContent.storedData(session.contentData, mayContain: .origin) {
            let content = session.content
            if let origin = content.origin {
                // The minutes of the parts it runs ("Strength only" leaves the cardio out).
                info = GeorgeStore.SessionPlanInfo(stageLabel: origin.stageLabel, seconds: content.chosenPartsSeconds,
                                                   chips: session.status.isPerformed ? content.partChipsLine() : nil,
                                                   stage: origin.selection.stage, programWeek: origin.programWeek,
                                                   originalDate: origin.originalDate)
            }
        }
        sessions[session.id] = (session.updatedAt, info)
        return info
    }

    /// Template lines and the units line start over when the data or the day changes (a new week).
    private func refresh(_ store: GeorgeStore) {
        let current = Key(store: ObjectIdentifier(store), revision: store.revision, day: store.calendar.startOfDay(for: Date()))
        guard current != key else { return }
        key = current
        lines = [:]
        lastStages = nil
        starts = [:]
        plannedToStart = nil
        units = [:]
    }
}
