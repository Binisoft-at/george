import Foundation

// What the planning screens say about a plan and its sessions – the week header, the list lines
// ("W9 · FULL BODY C · ~110 min"), the week's units ("Gym 2 of 3"), a moved session, the session's
// Plan section and part chips – and the small rules behind them (a hand edit of a planned session,
// a move). Kept here, apart from the views, so the wording is tested.

public enum PlanText {
    /// "W9 · FULL BODY C · ~110 min": a week label, a name and that week's planned minutes. Empty
    /// parts are left out.
    public static func line(label: String?, name: String, seconds: Int) -> String {
        var parts: [String] = []
        if let label = nonEmpty(label) { parts.append(label) }
        if let name = nonEmpty(name) { parts.append(name) }
        if seconds > 0 { parts.append("~\(minutes(seconds)) min") }
        return parts.joined(separator: " · ")
    }

    /// The days of a week (the interval ends with the next week's first day): "25–31 Jan",
    /// "28 Jan – 3 Feb", a single day "22 Feb". Month names come from `calendar`'s locale.
    public static func dayRange(_ interval: DateInterval, calendar: Calendar) -> String {
        let first = calendar.startOfDay(for: interval.start)
        let lastDay = max(first, calendar.addingDays(-1, to: calendar.startOfDay(for: interval.end)))
        let d1 = calendar.component(.day, from: first)
        let d2 = calendar.component(.day, from: lastDay)
        let m1 = month(of: first, calendar: calendar)
        let m2 = month(of: lastDay, calendar: calendar)
        if calendar.isDate(first, inSameDayAs: lastDay) { return "\(d1) \(m1)" }
        if m1 == m2 && calendar.component(.year, from: first) == calendar.component(.year, from: lastDay) {
            return "\(d1)–\(d2) \(m1)"
        }
        return "\(d1) \(m1) – \(d2) \(m2)"
    }

    /// "Mon 4 Jan".
    public static func day(_ date: Date, calendar: Calendar) -> String {
        let weekday = calendar.component(.weekday, from: date)
        let symbols = calendar.shortStandaloneWeekdaySymbols
        let name = symbols.indices.contains(weekday - 1) ? symbols[weekday - 1] : ""
        let text = "\(calendar.component(.day, from: date)) \(month(of: date, calendar: calendar))"
        return name.isEmpty ? text : "\(name) \(text)"
    }

    /// "Week 9 of 12 · 25–31 Jan" – the week count when the plan has one, the days when it has a
    /// start.
    public static func weekHeader(week: Int, plan: ProgramPlan, calendar: Calendar) -> String {
        var text = "Week \(week)"
        if let count = plan.weekCount, count > 0 { text += " of \(count)" }
        if let dates = plan.dates(ofWeek: week, calendar: calendar) { text += " · " + dayRange(dates, calendar: calendar) }
        return text
    }

    /// The badge next to a week: its label ("Test week") or its kind ("Deload"); nil for a plain
    /// normal week.
    public static func weekBadge(week: Int, plan: ProgramPlan?) -> String? {
        guard let plan else { return nil }
        if let label = plan.label(ofWeek: week) { return label }
        let kind = plan.kind(ofWeek: week)
        return kind == .normal ? nil : kind.displayName
    }

    /// "behind: last done week 7" when the template's last stage lags the calendar; nil otherwise.
    public static func behindHint(_ choice: StageChoice) -> String? {
        guard choice.isBehind, let last = choice.lastStage else { return nil }
        return "behind: last done week \(last)"
    }

    /// The template page's line on what Start runs, when that needs saying: the default week when the
    /// template is behind ("Start runs W6 · calendar W8 – behind: last done week 5"), or – when Start
    /// picks up a planned session (`plannedLabel`, its week) – that week, if the template is behind or
    /// it isn't the default ("Start runs your planned W8 – behind: last done week 5"). Nil otherwise.
    public static func startHint(_ choice: StageChoice, plannedLabel: String? = nil) -> String? {
        let behind = behindHint(choice)
        if let planned = nonEmpty(plannedLabel) {
            guard behind != nil || planned != choice.label else { return nil }
            return ["Start runs your planned \(planned)", behind].compactMap { $0 }.joined(separator: " – ")
        }
        guard let behind, let label = choice.label else { return nil }
        return "Start runs \(label) – \(behind)"
    }

    /// The program page's plan line for `date`: "Week 9 of 12 · 25–31 Jan", "Starts Mon 1 Mar · in
    /// 3 days", "Review days · until Tue 25 May", "Plan ended", or "12 weeks" without a start day.
    public static func programLine(plan: ProgramPlan, on date: Date, calendar: Calendar) -> String {
        switch plan.position(on: date, calendar: calendar) {
        case .week(let week)?:
            return weekHeader(week: week, plan: plan, calendar: calendar)
        case .before(let days)?:
            let start = plan.startDate(calendar: calendar).map { day($0, calendar: calendar) }
            let when = days == 1 ? "tomorrow" : "in \(days) days"
            return start.map { "Starts \($0) · \(when)" } ?? "Starts \(when)"
        case .review?:
            if let end = plan.endDate(calendar: calendar) { return "Review days · until \(day(end, calendar: calendar))" }
            return "Review days"
        case .after?:
            return "Plan ended"
        case nil:
            if let count = plan.weekCount, count > 0 { return count == 1 ? "1 week" : "\(count) weeks" }
            return "No start day"
        }
    }

    /// The review days after the last week (from the day after it to `end`); nil without them.
    public static func reviewDays(of plan: ProgramPlan, calendar: Calendar) -> DateInterval? {
        guard let count = plan.weekCount, count > 0, let last = plan.dates(ofWeek: count, calendar: calendar),
              let end = plan.endDate(calendar: calendar), end >= last.end else { return nil }
        return DateInterval(start: last.end, end: calendar.addingDays(1, to: end))
    }

    /// "Week 9 · Gym 2 of 3 · Cardio 1 of 3": performed units (`done`) of what the program's
    /// workouts prescribe that week (`planned`). A kind with nothing planned shows only what was done
    /// ("Cardio 1"); one with neither is left out, and so are other activities.
    public static func unitsLine(week: Int?, done: UnitCounts, planned: UnitCounts) -> String {
        var parts: [String] = []
        if let week { parts.append("Week \(week)") }
        for (name, did, of) in [("Gym", done.gym, planned.gym), ("Cardio", done.cardio, planned.cardio)] {
            if of > 0 {
                parts.append("\(name) \(did) of \(of)")
            } else if did > 0 {
                parts.append("\(name) \(did)")
            }
        }
        return parts.joined(separator: " · ")
    }

    /// The Plan screen's cardio line of a week: "FULL BODY A 45 · FULL BODY B 42 · FULL BODY C 38
    /// · 125 min cardio" (minutes per workout, then the week's total); nil without cardio.
    public static func cardioLine(_ workouts: [(name: String, seconds: Int)]) -> String? {
        let withCardio = workouts.filter { $0.seconds > 0 }
        guard !withCardio.isEmpty else { return nil }
        var parts = withCardio.map { "\($0.name) \(minutes($0.seconds))" }
        parts.append("\(minutes(withCardio.reduce(0) { $0 + $1.seconds })) min cardio")
        return parts.joined(separator: " · ")
    }

    /// "Week 5 plan · moved to Mon 4 Jan (week 6)"; without a calendar week "Moved from Mon 28 Dec
    /// to Mon 4 Jan". Nil when the session wasn't moved (no first day kept, or it is back on it).
    public static func movedLine(origin: SessionOrigin, plannedDay: Date, plan: ProgramPlan?, calendar: Calendar) -> String? {
        guard let original = origin.originalDate, !calendar.isDate(original, inSameDayAs: plannedDay) else { return nil }
        let to = day(plannedDay, calendar: calendar)
        guard let week = origin.programWeek else { return "Moved from \(day(original, calendar: calendar)) to \(to)" }
        var text = "Week \(week) plan · moved to \(to)"
        switch plan?.position(on: plannedDay, calendar: calendar) {
        case .week(let now)?: text += " (week \(now))"
        case .review?: text += " (review days)"
        default: break
        }
        return text
    }

    /// Whole minutes, rounded.
    static func minutes(_ seconds: Int) -> Int {
        Int((Double(seconds) / 60).rounded())
    }

    static func month(of date: Date, calendar: Calendar) -> String {
        let symbols = calendar.shortStandaloneMonthSymbols
        let index = calendar.component(.month, from: date) - 1
        return symbols.indices.contains(index) ? symbols[index] : "\(index + 1)"
    }

    static func nonEmpty(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }
}

// MARK: - Sessions

extension SessionOrigin {
    /// "W9", "W7 · Deload", "W6 · calendar W8" – the week a session runs, like `StageChoice.label`;
    /// nil without a stage.
    public var stageLabel: String? {
        guard let stage = selection.stage else { return nil }
        var text = "W\(stage)"
        if let kind = weekKind, kind != .normal { text += " · \(kind.displayName)" }
        if isRepeat, let programWeek { text += " · calendar W\(programWeek)" }
        return text
    }

    /// The hand edit changed what the plan prescribes: `editedParts` names the parts (nil: the
    /// whole workout). An edit of loads, notes or other numbers the plan leaves open (`[]`) doesn't
    /// count – such a session still runs the plan, keeps its progression suggestions and isn't
    /// "adapted"; it is only no longer replaced by a re-import without asking (`userEdited`).
    public var changedByHand: Bool {
        userEdited == true && editedParts?.isEmpty != true
    }
}

/// The Plan section of a session made from a plan: what the calendar week planned (Soll), what was
/// chosen, what was done (Ist), and one chip per part.
public struct SessionPlanSummary: Hashable, Sendable {
    /// "Planned (week 9)".
    public var plannedTitle: String
    /// One line per part of the planned prescription: "Strength: 8 exercises · 16 sets · RIR 3–4",
    /// "Cardio: 8 warm-up · 4 × 4 hard, 3 recovery between · 5 cool-down · 38 min".
    public var planned: [String]
    /// The week versions' titles and notes ("Interval benchmark").
    public var versionNote: String?
    /// "Week 8 again · Easy aerobic instead of intervals · Strength only · busy week · edited by
    /// hand"; nil when the session runs the plan as it was.
    public var chosen: String?
    /// Per performed part: "Strength: 18 of 20 sets", "Cardio: 30:05 · 7 of 7 phases".
    public var done: [String]
    /// "Strength ✓", "Cardio adapted ✓", "Cardio skipped" (sessions with parts).
    public var chips: [String]

    public init(plannedTitle: String, planned: [String], versionNote: String? = nil, chosen: String? = nil, done: [String] = [],
                chips: [String] = []) {
        self.plannedTitle = plannedTitle
        self.planned = planned
        self.versionNote = versionNote
        self.chosen = chosen
        self.done = done
        self.chips = chips
    }
}

extension PartSummary {
    /// "Strength ✓", "Cardio adapted ✓", "Cardio stopped early", "Cardio skipped", "Cardio not
    /// started".
    public var chipText: String {
        let name = part.displayName
        switch outcome {
        case .completed: return isAdapted ? "\(name) adapted ✓" : "\(name) ✓"
        case .partial: return "\(name) stopped early"
        case .skipped: return "\(name) skipped"
        case .notStarted: return "\(name) not started"
        }
    }
}

extension WorkoutContent {
    /// The session's Plan section; nil for a session not made from a plan. `isPerformed`: done
    /// lines and chips only once it was done.
    public func planSummary(isPerformed: Bool) -> SessionPlanSummary? {
        guard let origin else { return nil }
        let soll = WorkoutContent(blocks: origin.planned)
        var planned: [String] = []
        if soll.hasParts {
            if let line = soll.strengthLine() { planned.append("Strength: " + line) }
            if let line = soll.cardioSummary(part: .cardio) { planned.append("Cardio: " + line) }
        } else {
            planned += [soll.strengthLine(), soll.cardioSummary()].compactMap { $0 }
        }
        let week = origin.programWeek ?? origin.selection.stage
        let title = week.map { "Planned (week \($0))" } ?? "Planned"

        var chosen: [String] = []
        if origin.isRepeat, let stage = origin.selection.stage { chosen.append("Week \(stage) again") }
        chosen += origin.alternativeTitles.isEmpty ? origin.selection.alternatives : origin.alternativeTitles
        if origin.selection.easyTempo { chosen.append("Tempo as Zone 2") }
        let skipped = Set(origin.selection.skipParts)
        if skipped == [.cardio] { chosen.append("Strength only") }
        if skipped == [.strength] { chosen.append("Cardio only") }
        if let reason = PlanText.nonEmpty(origin.selection.reason) { chosen.append(reason) }
        if origin.changedByHand { chosen.append("edited by hand") }

        var done: [String] = []
        var chips: [String] = []
        if isPerformed {
            for summary in partSummaries() {
                chips.append(summary.chipText)
                guard summary.isPerformed else { continue }
                var line = "\(summary.part.displayName): "
                let phases = phaseSets(in: summary.part)
                if summary.part == .cardio && !phases.isEmpty {
                    // Every phase counts here, warm-up and cool-down too: "30:05 · 3 of 3 phases".
                    if summary.doneSeconds > 0 { line += Format.clock(summary.doneSeconds) + " · " }
                    line += "\(phases.filter(\.isDone).count) of \(phases.count) phases"
                } else {
                    line += "\(summary.countedDone) of \(summary.countedTotal) sets"
                }
                done.append(line)
            }
        }
        return SessionPlanSummary(plannedTitle: title, planned: planned, versionNote: origin.versionNote,
                                  chosen: chosen.isEmpty ? nil : chosen.joined(separator: " · "), done: done, chips: chips)
    }

    /// The compact chips of a performed session's row ("Strength ✓ · Cardio skipped"); nil without
    /// parts.
    public func partChipsLine() -> String? {
        let chips = partSummaries().map(\.chipText)
        return chips.isEmpty ? nil : chips.joined(separator: " · ")
    }

    /// The sets of the phase items of a part.
    private func phaseSets(in part: WorkoutPart) -> [WorkoutSet] {
        blocks.indices.filter { self.part(ofBlock: $0) == part }
            .flatMap { blocks[$0].items.filter { $0.phase != nil }.flatMap(\.sets) }
    }

    /// The units a template's workout stands for in `week`: a gym unit when that week prescribes
    /// strength work, a cardio unit when it prescribes cardio – what a performed session would count
    /// (`units(sessionKind:isPerformed:)`). Without parts one unit of `kind`'s category; an empty
    /// workout none.
    public func plannedUnits(forWeek week: Int?, kind: WorkoutKind) -> UnitCounts {
        let content = WorkoutContent(blocks: prescription(forWeek: week))
        guard !content.allItems.isEmpty else { return UnitCounts() }
        guard content.hasParts else {
            switch kind.unitCategory {
            case .gym: return UnitCounts(gym: 1)
            case .cardio: return UnitCounts(cardio: 1)
            case .other: return UnitCounts(other: 1)
            }
        }
        return UnitCounts(gym: content.countingSets(of: .strength).isEmpty ? 0 : 1,
                          cardio: content.countingSets(of: .cardio).isEmpty ? 0 : 1)
    }

    /// The parts the workout has, strength first; [] without parts.
    public var presentParts: [WorkoutPart] {
        WorkoutPart.allCases.filter { part in blocks.indices.contains { self.part(ofBlock: $0) == part } }
    }

    /// The parts "Mark as done" ticks unless asked otherwise: those the workout has, minus the ones
    /// its plan choice left out ("Strength only") – all of them when that would leave none.
    public var plannedParts: [WorkoutPart] {
        let present = presentParts
        let skipped = Set(origin?.selection.skipParts ?? [])
        let chosen = present.filter { !skipped.contains($0) }
        return chosen.isEmpty ? present : chosen
    }

    /// The planned seconds of what the session runs: the parts its plan choice kept (`plannedParts`),
    /// so "Strength only" leaves the cardio minutes out of its list line; without parts, everything.
    public var chosenPartsSeconds: Int {
        guard hasParts else { return estimatedSeconds() }
        return plannedParts.reduce(0) { $0 + plannedSeconds(part: $1) }
    }

    /// Whether `week` (its prescription with these alternatives) has tempo phases – "Tempo as
    /// Zone 2" is offered only then.
    public func hasTempoPhases(week: Int?, alternatives: [String]) -> Bool {
        composedBlocks(stage: week, alternatives: alternatives).contains { $0.items.contains { $0.phase?.kind == .tempo } }
    }

    /// The editable version (`editableVersions`) that runs in `week`: the group of weeks with the
    /// same versions, else the base.
    public func versionKey(forWeek week: Int, among versions: [VersionRef]) -> VersionKey {
        let blocks = prescription(forWeek: week)
        for version in versions {
            guard case .week(let first) = version.key else { continue }
            if first == week || prescription(forWeek: first) == blocks { return version.key }
        }
        return .base
    }
}

// MARK: - Changing a planned session

extension WorkoutContent {
    /// A planned session from a plan after an edit by hand, compared with `before` (how it was):
    /// - any change of what it prescribes (exercises, sets, targets, loads, notes – ticks and logged
    ///   numbers aside) sets `origin.userEdited`: a re-import or another week no longer replaces it
    ///   without asking, so loads typed into it are kept;
    /// - `editedParts` gets the parts whose `prescriptionSignature` changed. Loads and notes aren't
    ///   part of it, so typing a load never makes a part "adapted" (it keeps its progression
    ///   suggestions). Without parts: nil once the prescription changed (the whole workout), else [].
    /// `origin.planned` never changes. Content without an origin, or with nothing changed, comes back
    /// as it is.
    public func recordingHandEdit(from before: WorkoutContent) -> WorkoutContent {
        guard var origin, Self.prescribedShape(blocks) != Self.prescribedShape(before.blocks) else { return self }
        let wasEdited = origin.userEdited == true
        if hasParts || before.hasParts {
            var parts = Set(origin.editedParts ?? [])
            for part in WorkoutPart.allCases where before.prescriptionSignature(part: part) != prescriptionSignature(part: part) {
                parts.insert(part)
            }
            origin.editedParts = WorkoutPart.allCases.filter(parts.contains)
        } else {
            let changed = before.prescriptionSignature() != prescriptionSignature()
            let changedBefore = wasEdited && origin.editedParts?.isEmpty != true
            origin.editedParts = changed || changedBefore ? nil : []
        }
        origin.userEdited = true
        origin.updateFlags()
        var result = self
        result.origin = origin
        return result
    }

    /// A planned session from a plan moved away from `day` (its planned day before the move): the
    /// first planned day goes into `origin.originalDate` – the first time only. The calendar week
    /// and the stage stay, so it still runs the week it was planned for. Nil when there is nothing
    /// to record (no origin, or moved before).
    public func recordingMove(from day: Date) -> WorkoutContent? {
        guard var origin, origin.originalDate == nil else { return nil }
        origin.originalDate = day
        var result = self
        result.origin = origin
        return result
    }

    /// The blocks as planned: ids kept, ticks and logged numbers left out.
    static func prescribedShape(_ blocks: [WorkoutBlock]) -> [WorkoutBlock] {
        blocks.map { block in
            var copy = block
            for i in copy.items.indices {
                copy.items[i].sets = copy.items[i].sets.map { $0.clearedCopy(newID: false) }
            }
            return copy
        }
    }

    /// Whether stored content may hold a plan (`"plan"`) or an origin (`"origin"`), from its bytes
    /// without decoding: false only when the key is certainly absent, so lists can skip decoding
    /// every plain workout. (In JSON text a quote inside a string is escaped, so a note can't fake it.)
    public static func storedData(_ data: Data?, mayContain key: PlanKey) -> Bool {
        guard let data, !data.isEmpty else { return false }
        return data.range(of: Data("\"\(key.rawValue)\":".utf8)) != nil
    }

    /// The content keys `storedData(_:mayContain:)` looks for.
    public enum PlanKey: String, Sendable {
        case plan, origin
    }
}

extension ProgramPlan {
    /// The plan with the intensity guide of `kinds` replaced by `guides` – what the Plan screen's
    /// editor changed; a kind without a guide in `guides` loses its row. Rows of other kinds stay as
    /// stored (order, numbers), so a save never rewrites what wasn't edited, nor a table that synced
    /// in while the screen was open.
    public func replacingGuides(of kinds: Set<PhaseKind>, with guides: [ZoneGuide]) -> ProgramPlan {
        var copy = self
        for kind in PhaseKind.allCases where kinds.contains(kind) {
            let guide = guides.first { $0.kind == kind }
            if let index = copy.zones.firstIndex(where: { $0.kind == kind }) {
                if let guide { copy.zones[index] = guide } else { copy.zones.remove(at: index) }
            } else if let guide {
                copy.zones.append(guide)
            }
        }
        return copy
    }
}

extension WeekOverviewRow {
    /// One line for the week picker: "Interval benchmark · 8 exercises · 16 sets · RIR 3–4 · cardio
    /// 38 min".
    public var summaryLine: String {
        var parts = versionTitles
        if let strengthLine { parts.append(strengthLine) }
        if cardioSeconds > 0 { parts.append("cardio \(PlanText.minutes(cardioSeconds)) min") }
        return parts.joined(separator: " · ")
    }
}
