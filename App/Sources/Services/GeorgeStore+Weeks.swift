import Foundation
import SwiftData
import GeorgeCore

/// Multi-week plans in the store: which week a template's next session uses, sessions resolved for a
/// week and the alternatives chosen, planned sessions made again after a re-import or another choice,
/// and how a finished session may update a plan template. Thin wrappers of GeorgeCore (`ProgramPlan`,
/// `PlanResolution`); none of them saves – the callers do.
extension GeorgeStore {
    // MARK: Plan and week

    /// The plan of the program `template` belongs to; nil without one, and for a plan with only the
    /// import's keys (`ProgramPlan.shapesSessions`): its workouts have no weeks and stay plain.
    func programPlan(for template: WorkoutTemplate) -> ProgramPlan? {
        guard let plan = template.program?.plan, plan.shapesSessions else { return nil }
        return plan
    }

    /// The stage (the week whose prescription was used) of this template's latest performed plan
    /// session before `date` (nil: any day); nil when none was performed from a plan.
    func lastPerformedStage(of template: WorkoutTemplate, before date: Date?) -> Int? {
        let isBefore = { (day: Date) in date.map { day < $0 } ?? true }
        guard SessionHistory.shared.isReady(self) else {
            return latestPlanSessionReadingOwn(template, before: date)?.origin.selection.stage
        }
        let ids = Set(fetchPerformedSessions(scalarsOnly: true)
            .filter { $0.templateID == template.id && isBefore($0.date) }
            .map(\.id))
        guard !ids.isEmpty else { return nil }
        // The shared history has the content decoded already, oldest first.
        for record in SessionHistory.shared.records(self).reversed() where ids.contains(record.id) {
            guard let origin = record.content.origin else { continue }
            return origin.selection.stage
        }
        return nil
    }

    /// This template's latest performed plan session before `date` (nil: any day), its origin and day,
    /// without the shared history: at launch that is still read off the main thread
    /// (`SessionHistory.prewarm`), so only this template's workouts are read, newest first (the
    /// history's order), until one was made from a plan.
    func latestPlanSessionReadingOwn(_ template: WorkoutTemplate, before date: Date?) -> (origin: SessionOrigin, date: Date)? {
        let sessions = fetchPerformedSessions(of: template.id).filter { session in date.map { session.date < $0 } ?? true }
        for session in sessions.sorted(by: { $0.date != $1.date ? $0.date > $1.date : $0.id.uuidString > $1.id.uuidString })
        where WorkoutContent.storedData(session.contentData, mayContain: .origin) {
            if let origin = session.content.origin { return (origin, session.date) }
        }
        return nil
    }

    /// The default week for starting `template` on `date`, with what the start surfaces show about it
    /// (GeorgeCore `stageChoice`): the calendar week, or the next normal week after the last one done
    /// when this template is behind.
    func stageChoice(for template: WorkoutTemplate, on date: Date = Date()) -> StageChoice {
        stageChoice(for: template, content: template.content, plan: programPlan(for: template), on: date)
    }

    private func stageChoice(for template: WorkoutTemplate, content: WorkoutContent, plan: ProgramPlan?, on date: Date) -> StageChoice {
        // Without a plan (in the template or its program) there are no weeks, so no stage – parts alone
        // don't need a look through the history.
        let lastStage = content.hasPlan || plan != nil ? lastPerformedStage(of: template, before: date) : nil
        return content.stageChoice(position: plan?.position(on: date, calendar: calendar), plan: plan, lastStage: lastStage)
    }

    /// The program week `date` falls in; nil before the start, in the review days, after the end and
    /// without a start day.
    private func programWeek(in plan: ProgramPlan?, on date: Date) -> Int? {
        guard case .week(let week)? = plan?.position(on: date, calendar: calendar) else { return nil }
        return week
    }

    /// Whether sessions of `content` are made by resolving it (with an `origin`): a plan template, a
    /// template in a program with a plan, or a workout with parts. Any other workout stays a plain
    /// copy as before, so it keeps format 2.
    private static func resolves(_ content: WorkoutContent, plan: ProgramPlan?) -> Bool {
        content.hasPlan || plan != nil || content.hasParts
    }

    // MARK: Session content

    /// A new session's content from `template` for `date`: resolved for the chosen week and
    /// alternatives (nil = the default, `stageChoice`) when the template has a plan, its program has
    /// one or the workout has parts; otherwise a plain copy, and `selection` doesn't apply. Last
    /// time's loads are filled in either way.
    func resolvedContent(from template: WorkoutTemplate, selection: PlanSelection?, date: Date) -> WorkoutContent {
        let content = template.content
        let plan = programPlan(for: template)
        var result: WorkoutContent
        if Self.resolves(content, plan: plan) {
            let chosen = selection ?? stageChoice(for: template, content: content, plan: plan, on: date).selection
            result = content.resolved(chosen, programWeek: programWeek(in: plan, on: date), plan: plan)
        } else {
            result = content.sessionCopy()
        }
        result.applyPrevious { self.previousSets(for: $0, before: date) }
        return result
    }

    /// Last time's sets of an exercise for prefill: nil for cardio phases and with "Prefill from last
    /// time" off.
    private func previousSets(for item: WorkoutItem, before date: Date) -> [WorkoutSet]? {
        guard settings.prefillFromLastTime, item.isExerciseItem else { return nil }
        // The shared index of last performances (built once per change of the log).
        return PreviousPerformanceCache.shared.sets(for: item.exerciseKey, store: self, before: date)
    }

    // MARK: Planned sessions made again

    /// After a re-import: a planned session nobody has touched (not started, nothing ticked or typed,
    /// made from the plan, not edited by hand) is made again from the template's new data – same week
    /// and alternatives, its id, date and title kept, last time's loads filled in again. False when it
    /// isn't untouched or its stored workout can't be replaced here. Doesn't save.
    @discardableResult
    func refreshPlannedContent(_ session: WorkoutSession, from template: WorkoutTemplate) -> Bool {
        remake(session, from: template, selection: nil, force: false)
    }

    /// A planned session made again for another week or other alternatives (Start options on a planned
    /// session). Without `force` only while it is untouched; `force` (after "Replace your changes?")
    /// replaces hand edits too. Never once it has started. Doesn't save.
    @discardableResult
    func reresolve(_ session: WorkoutSession, selection: PlanSelection, force: Bool = false) -> Bool {
        guard let template = template(id: session.templateID) else { return false }
        return remake(session, from: template, selection: selection, force: force)
    }

    private func remake(_ session: WorkoutSession, from template: WorkoutTemplate, selection: PlanSelection?, force: Bool) -> Bool {
        // Data this build can't read (or a newer George wrote) is neither replaced nor used.
        guard session.status == .planned, session.startedAt == nil,
              session.contentReadState.isEditable, template.contentReadState.isEditable else { return false }
        let current = session.content
        let plan = programPlan(for: template)
        let day = plannedDay(of: session)
        // The calendar week stays the one it was planned for, wherever the session was moved since.
        let calendarWeek = current.origin?.programWeek ?? programWeek(in: plan, on: current.origin?.originalDate ?? day)
        guard let remade = PlanResolution.refreshed(
            session: current, template: template.content, selection: selection, programWeek: calendarWeek,
            plan: plan, force: force, prefill: { self.previousSets(for: $0, before: day) }
        ) else { return false }
        return session.storeContent(remade)
    }

    // MARK: Template updates

    /// How a finished session may update its template: a plan template takes loads only ("Save loads
    /// to plan", into every week version), any other loads or everything as before. Empty without a
    /// template, or when this build can't write it (a newer George wrote it).
    func templateUpdateModes(for session: WorkoutSession) -> [TemplateUpdateMode] {
        guard let template = template(id: session.templateID), template.contentReadState.isEditable else { return [] }
        return WorkoutContent.templateUpdateModes(template: template.content)
    }
}
