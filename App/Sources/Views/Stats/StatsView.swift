import SwiftUI
import BinisoftKit
import SwiftData
import Charts
import GeorgeCore

/// Progress → Stats & Records: "am I getting stronger?" – one calendar-week window for every tile
/// and chart, each tile compared with the period before, the lifts with their trend, the records of
/// the range. Muscular load and freshness live on the Progress overview and on Muscles.
struct StatsView: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(MuscleAnalytics.self) private var muscleAnalytics
    @Environment(HealthKitManager.self) private var health
    @Environment(Router.self) private var router
    /// Break weeks (Streak → Take a break): grey in the days chart, as in the streak's history.
    @Query private var excused: [ExcusedWeek]
    @State private var range: StatsRange = .twelveWeeks
    @State private var selectedWeek: Date?
    /// Built off the main thread whenever the inputs change (see `ModelKey`).
    @State private var model: ProgressModel?
    /// The history read off the main thread at launch (`SessionHistory.prewarm`) is in: the redraw
    /// that sets it puts the history's version into the key.
    @State private var historyLoaded = false

    enum StatsRange: String, CaseIterable, Identifiable {
        case fourWeeks, twelveWeeks, sixMonths, year
        var id: String { rawValue }
        var weeks: Int {
            switch self {
            case .fourWeeks: return 4
            case .twelveWeeks: return 12
            case .sixMonths: return 26
            case .year: return 52
            }
        }
        var title: String {
            switch self {
            case .fourWeeks: return "4W"
            case .twelveWeeks: return "12W"
            case .sixMonths: return "6M"
            case .year: return "1Y"
            }
        }
        /// The range in words, for sentences and headers ("12 weeks"); `title` stays for the picker.
        var spokenTitle: String {
            switch self {
            case .fourWeeks: return "4 weeks"
            case .twelveWeeks: return "12 weeks"
            case .sixMonths: return "6 months"
            case .year: return "12 months"
            }
        }
    }

    private struct ModelKey: Hashable {
        var range: StatsRange
        /// Nil while the history is still being read (`SessionHistory.isReady`): asking the muscle
        /// engine would read it here, on the main thread.
        var engine: MuscleAnalytics.EngineKey?
        var sessionCount: Int
        var healthVersion: Int
        var weekStartsOn: Int
        /// What counts as a training day (Settings → Streak).
        var weeklyGoal: Int
        var minimumMinutes: Int
        var countHealthWorkouts: Bool
        /// A rescue workout counts double (Settings → Streak): the bars' days and colours.
        var rescueCountsDouble: Bool
        /// The break weeks as stored (any day of the week; read like the streak reads them).
        var breakWeeks: Set<Date>
    }

    var body: some View {
        // Performed workouts move `historyRevision` (not a running workout's sets: no refetch per tick).
        let historyReady = historyLoaded || SessionHistory.shared.isReady(store)
        let key = ModelKey(range: range, engine: historyReady ? muscleAnalytics.engineKey : nil, sessionCount: store.historyRevision,
                           healthVersion: health.workoutsVersion, weekStartsOn: store.calendar.firstWeekday,
                           weeklyGoal: store.settings.weeklyGoal, minimumMinutes: store.settings.minimumMinutes,
                           countHealthWorkouts: store.settings.countHealthWorkouts,
                           rescueCountsDouble: store.settings.rescueCountsDouble, breakWeeks: Set(excused.map(\.weekStart)))
        let unit = store.unit
        let target = store.profile.weeklySets

        GroundedList {
            Section {
                Picker("Range", selection: $range) {
                    ForEach(StatsRange.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }

            if let model, !model.isEmpty {
                tiles(model, unit: unit)
                liftsSection(model, unit: unit)
                recordsSection(model, unit: unit)

                Section {
                    WorkoutDaysChart(weeks: model.weeks, goals: model.goals, showsUnits: model.current.hasParts, selection: $selectedWeek)
                        .frame(height: 200)
                        .padding(.vertical, Space.xs)
                } header: {
                    Text("Workout days per week").foregroundStyle(Ink.secondary)
                } footer: {
                    daysFooter(model).foregroundStyle(Ink.secondary)
                }

                Section {
                    MinutesChart(weeks: model.weeks)
                        .frame(height: 180)
                        .padding(.vertical, Space.xs)
                } header: {
                    Text("Active minutes per week").foregroundStyle(Ink.secondary)
                } footer: {
                    Text("George workouts only – Apple Health time is in Time by type.").foregroundStyle(Ink.secondary)
                }

                if !model.muscles.isEmpty {
                    let rows = model.muscles.prefix(12).map { MuscleChart.Row(muscle: $0.group.displayName, sets: $0.sets, perWeek: $0.setsPerWeek) }
                    Section {
                        MuscleChart(rows: Array(rows), target: target)
                            .frame(height: CGFloat(rows.count) * 28 + 20)
                            .padding(.vertical, Space.xs)
                    } header: {
                        Text("Hard sets per muscle and week").foregroundStyle(Ink.secondary)
                    } footer: {
                        Text("\(model.muscleAverageText). Dashed lines: your target \(target.lowerBound)–\(target.upperBound) (\(store.profile.headline)) – ↓ below, ✓ in target, ↑ above. Secondary muscles count half a set; stretching, yoga and other sports don't count.")
                            .foregroundStyle(Ink.secondary)
                    }
                }

                if !model.types.isEmpty {
                    Section {
                        KindChart(rows: model.types)
                            .frame(height: CGFloat(model.types.count) * 30 + 20)
                            .padding(.vertical, Space.xs)
                    } header: {
                        Text("Time by type").foregroundStyle(Ink.secondary)
                    } footer: {
                        if model.types.contains(where: \.includesHealth) {
                            Label("Includes workouts from Apple Health (other apps and devices).", systemImage: "heart.fill")
                                .foregroundStyle(Ink.secondary)
                        }
                    }
                }
            }
        }
        .groupedList()
        .navigationTitle("Stats & Records")
        .overlay {
            if model?.isEmpty == true {
                MessageView(title: "No data yet", systemImage: "chart.xyaxis.line", message: "Finish a workout to see your progress here.")
            } else if model == nil {
                if key.engine == nil { ProgressView("Loading history…") } else { ProgressView() }
            }
        }
        .task(id: key) {
            guard key.engine != nil else {
                // At launch the history may still be read off the main thread: wait for it, then the
                // redraw builds the model (it reads the history itself if the build was given up).
                await SessionHistory.shared.prewarm(store).value
                historyLoaded = true
                return
            }
            let records = SessionHistory.shared.records(store)
            let input = ProgressModel.Input(
                records: records, external: health.healthWorkouts, engine: muscleAnalytics.engine,
                calendar: store.calendar, weeks: range.weeks, now: Date(),
                trainingDays: store.trainingEntries(healthEntries: health.externalWorkouts),
                streakConfig: store.settings.streakConfig, breakWeeks: key.breakWeeks
            )
            let built = await Task.detached(priority: .userInitiated) { ProgressModel.build(input) }.value
            guard !Task.isCancelled else { return }
            model = built
        }
    }

    // MARK: Sections

    private func daysFooter(_ model: ProgressModel) -> Text {
        let mac = MacHealth.streakMissesWorkouts(store)
        let healthNote = store.settings.countHealthWorkouts && !mac ? ", Apple Health workouts included" : ""
        let grey = model.weeks.contains { $0.effectiveDays > 0 && model.goals[$0.weekStart]?.state == .onBreak }
        let breaks = grey ? " Gray bars: break weeks." : ""
        return Text("Days that count for your streak (at least \(store.settings.minimumMinutes) min\(healthNote)). Dashed line: your weekly goal of that week." + breaks + (mac ? " " + MacHealth.note : ""))
    }

    private func tiles(_ model: ProgressModel, unit: WeightUnit) -> some View {
        let now = model.current
        let before = model.previous
        // No "vs prev." against a period with no history; one that was only partly logged is marked.
        let coverage = model.previousCoverage
        let compares = coverage != .noHistory
        let partial = coverage == .partial
        return Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: Space.s)], spacing: Space.s) {
                // Workouts with a strength and a cardio part count once here, and once in each unit.
                StatTile(title: "Workouts", value: "\(now.workouts)", symbol: "figure.strengthtraining.functional",
                         detail: now.hasParts ? now.units.breakdownText : nil,
                         delta: compares ? StatDelta(Double(now.workouts - before.workouts), partial: partial, format: { "\(Int($0))" }) : nil)
                StatTile(title: "Active time", value: Format.minutes(now.seconds), symbol: "clock",
                         delta: compares ? StatDelta(now.seconds - before.seconds, partial: partial, threshold: 60, format: { Format.minutes($0) }) : nil)
                // Done sets without warm-ups (stretches and holds included) – not the hard sets of Muscles.
                StatTile(title: "Working sets", value: "\(now.sets)", symbol: "checklist",
                         delta: compares ? StatDelta(Double(now.sets - before.sets), partial: partial, format: { "\(Int($0))" }) : nil)
                StatTile(title: "Volume", value: RowFormat.volume(now.volumeKg, unit: unit), symbol: "scalemass",
                         delta: compares ? StatDelta(now.volumeKg - before.volumeKg, partial: partial, threshold: 1, format: { RowFormat.volume($0, unit: unit) }) : nil)
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        } footer: {
            Group {
                switch coverage {
                case .noHistory:
                    Text("First \(range.spokenTitle) – comparisons start next period.")
                case .partial:
                    Text("Compared with the \(range.spokenTitle) before, which is only partly logged. Working sets leave out warm-ups.")
                case .complete:
                    Text("Compared with the \(range.spokenTitle) before. Working sets leave out warm-ups.")
                }
            }
            .foregroundStyle(Ink.secondary)
        }
    }

    @ViewBuilder
    private func liftsSection(_ model: ProgressModel, unit: WeightUnit) -> some View {
        Section {
            if model.lifts.isEmpty {
                Text("Do an exercise at least twice in this range to see whether it's going up.")
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
            }
            ForEach(model.lifts) { trend in
                Button {
                    if !trend.exerciseKey.hasPrefix("name:") { router.push(.exercise(trend.exerciseKey)) }
                } label: {
                    LiftTrendRow(trend: trend, unit: unit)
                }
                .buttonStyle(.plain)
            }
        } header: {
            Text("Lifts · \(range.spokenTitle)").foregroundStyle(Ink.secondary)
        } footer: {
            if !model.lifts.isEmpty {
                Text("Your most-done exercises, first session of the range against the last: estimated one-rep max for lifts with weight, total reps without, the longest hold for timed moves.")
                    .foregroundStyle(Ink.secondary)
            }
        }
    }

    @ViewBuilder
    private func recordsSection(_ model: ProgressModel, unit: WeightUnit) -> some View {
        if !model.records.isEmpty {
            Section {
                ForEach(Array(model.records.prefix(15))) { record in
                    Button {
                        if !record.exerciseKey.hasPrefix("name:") {
                            router.push(.exercise(record.exerciseKey))
                        }
                    } label: {
                        HStack {
                            Image(systemName: "trophy.fill")
                                .foregroundStyle(Tone.record)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading) {
                                Text(record.exerciseName).foregroundStyle(Ink.primary)
                                Text(record.date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption)
                                    .foregroundStyle(Ink.secondary)
                            }
                            Spacer()
                            Text(record.detail(unit: unit))
                                .font(.headline)
                                .monospacedDigit()
                                .foregroundStyle(Ink.primary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Records · \(range.spokenTitle)").foregroundStyle(Ink.secondary)
            }
        }
    }
}

/// Everything the Progress tab shows, computed in one go off the main thread.
struct ProgressModel: Sendable {
    struct Input: Sendable {
        var records: [SessionRecord]
        var external: [ExternalWorkout]
        var engine: MuscleEngine
        var calendar: Calendar
        var weeks: Int
        var now: Date
        /// The streak's training days (`GeorgeStore.trainingEntries`), so the days chart matches it.
        var trainingDays: [ActivityEntry]
        var streakConfig: StreakConfig
        /// The break weeks as stored (`ExcusedWeek.weekStart`) – neutral, as in the streak.
        var breakWeeks: Set<Date>
    }

    var weeks: [WeekStat]
    /// Each week's goal (it can change over time) and how the week did: reached, below or a break.
    var goals: [Date: WeekGoal]
    var current: PeriodTotals
    var previous: PeriodTotals
    /// How much of the period before has history – no "vs prev." against nothing.
    var previousCoverage: PeriodCoverage
    var muscles: [MuscleTotal]
    /// "Average per week in this range" – or "… of the last 8 weeks with data" while history is shorter.
    var muscleAverageText: String
    var types: [TypeTime]
    var records: [PersonalRecord]
    var lifts: [ExerciseTrend]
    var isEmpty: Bool

    static func build(_ input: Input) -> ProgressModel {
        let calendar = input.calendar
        let now = input.now
        // One window for everything: whole calendar weeks, the current one included.
        let start = calendar.addingWeeks(-(max(1, input.weeks) - 1), to: calendar.weekStart(for: now))
        let end = max(start, now).addingTimeInterval(1)
        let window = DateInterval(start: start, end: end)
        // The period before, just as long (so a half-finished week compares fairly).
        let previous = DateInterval(start: calendar.addingWeeks(-input.weeks, to: start),
                                    end: calendar.addingWeeks(-input.weeks, to: end))
        let weeks = StatsEngine.weekly(input.records, calendar: calendar, weeks: input.weeks, now: now, trainingDays: input.trainingDays,
                                       rescueCountsDouble: input.streakConfig.rescueCountsDouble)
        return ProgressModel(
            weeks: weeks,
            goals: StatsEngine.weekGoals(weeks, config: input.streakConfig, breakWeeks: input.breakWeeks, calendar: calendar),
            current: StatsEngine.totals(of: input.records, in: window),
            previous: StatsEngine.totals(of: input.records, in: previous),
            previousCoverage: StatsEngine.coverage(of: input.records, in: previous),
            muscles: input.engine.totals(in: window, now: now).filter { $0.sets > 0 }.sorted { $0.setsPerWeek > $1.setsPerWeek },
            muscleAverageText: MuscleEngine.averageCaption(weeksCovered: input.engine.weeksCovered(in: window, now: now),
                                                           rangeWeeks: max(1, window.duration / (7 * 86_400))),
            types: StatsEngine.timeByType(input.records, external: input.external, in: window),
            records: StatsEngine.recordsSet(in: input.records, since: start),
            lifts: StatsEngine.topTrends(in: input.records, since: start, limit: 6),
            isEmpty: input.records.isEmpty
        )
    }
}

/// "+3 vs prev." under a tile ("(partial)" when the period before was only partly logged).
struct StatDelta {
    let text: String
    /// 1 more, -1 less, 0 about the same.
    let sign: Int
    /// The period before was only partly logged: shown in secondary colour, never as a win.
    let isPartial: Bool

    init(_ change: Double, partial: Bool = false, threshold: Double = 0.5, format: (Double) -> String) {
        isPartial = partial
        let suffix = partial ? " (partial)" : ""
        if abs(change) < threshold {
            text = "Same as prev." + suffix
            sign = 0
        } else {
            text = (change > 0 ? "+" : "−") + format(abs(change)) + " vs prev." + suffix
            sign = change > 0 ? 1 : -1
        }
    }
}

/// The Progress tiles are the shared `GlanceTile` (Components.swift).
typealias StatTile = GlanceTile

extension GlanceTile {
    /// A Progress tile: the change against the period before in the good colour when it went up (a
    /// partly logged period never reads as a win).
    init(title: String, value: String, symbol: String, detail: String? = nil, delta: StatDelta? = nil) {
        var change: GlanceDelta?
        if let delta {
            let arrow = delta.sign > 0 ? "arrow.up.right" : (delta.sign < 0 ? "arrow.down.right" : "equal")
            let tone: Color = delta.sign > 0 && !delta.isPartial ? Tone.goodText : Ink.secondary
            change = (text: delta.text, symbol: arrow, tone: tone)
        }
        self.init(title: title, value: value, symbol: symbol, meta: detail, delta: change)
    }
}

/// One lift: name, latest value, a sparkline and the change over the range.
struct LiftTrendRow: View {
    let trend: ExerciseTrend
    let unit: WeightUnit
    @ScaledMetric(relativeTo: .body) private var sparkWidth: CGFloat = 64
    @ScaledMetric(relativeTo: .body) private var sparkHeight: CGFloat = 28

    var body: some View {
        let change = deltaText
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(trend.exerciseName)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Ink.primary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(measureTitle) \(format(trend.last)) · \(trend.sessions)×")
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            // The name and the change share the room before the spacer gets any: one line where it
            // fits, and the change is never cut to make it.
            .layoutPriority(1)
            Spacer(minLength: 8)
            Sparkline(points: trend.points)
                .frame(width: sparkWidth, height: sparkHeight)
            // "Same" says it in words: no "=" glyph next to it.
            Group {
                if change.sign == 0 {
                    Text(change.text)
                } else {
                    Label(change.text, systemImage: change.sign > 0 ? "arrow.up.right" : "arrow.down.right")
                }
            }
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(change.sign > 0 ? Tone.goodText : Ink.secondary)
            .lineLimit(1)
            .frame(minWidth: 56, alignment: .trailing)
            .layoutPriority(1)
        }
        // The separator runs from the row's leading edge, not from the first text the list finds.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(trend.exerciseName): \(measureTitle) \(format(trend.last)), \(change.sign == 0 ? "about the same" : change.text) over \(trend.sessions) sessions")
    }

    private var measureTitle: String {
        switch trend.measure {
        case .oneRepMax: return "e1RM"
        case .reps: return "Reps"
        case .seconds: return "Hold"
        }
    }

    private func format(_ value: Double) -> String {
        switch trend.measure {
        case .oneRepMax: return Format.estimate(value, unit: unit)
        case .reps: return "\(Int(value.rounded()))"
        case .seconds: return Format.clock(Int(value.rounded()))
        }
    }

    private var deltaText: (text: String, sign: Int) {
        if trend.measure == .oneRepMax {
            // The difference of the two numbers as shown (rounded in the display unit).
            let shown = Format.estimateValue(trend.last, unit: unit) - Format.estimateValue(trend.first, unit: unit)
            guard abs(shown) >= 0.25 else { return ("Same", 0) }
            return ((shown > 0 ? "+" : "−") + "\(Format.number(abs(shown))) \(unit.rawValue)", shown > 0 ? 1 : -1)
        }
        let delta = trend.delta
        let threshold: Double = 1
        guard abs(delta) >= threshold else { return ("Same", 0) }
        let sign = delta > 0 ? "+" : "−"
        switch trend.measure {
        case .oneRepMax:
            return (sign + Format.estimate(abs(delta), unit: unit), delta > 0 ? 1 : -1)
        case .reps:
            return (sign + "\(Int(abs(delta).rounded())) reps", delta > 0 ? 1 : -1)
        case .seconds:
            return (sign + Format.shortDuration(Int(abs(delta).rounded())), delta > 0 ? 1 : -1)
        }
    }
}

/// A tiny line of a trend, last point marked.
struct Sparkline: View {
    let points: [TrendPoint]

    var body: some View {
        let values = points.map(\.value)
        let low = values.min() ?? 0
        let high = values.max() ?? 1
        let pad = max(0.5, (high - low) * 0.15)
        Chart {
            ForEach(points) { point in
                LineMark(x: .value("Date", point.date), y: .value("Value", point.value))
                    .foregroundStyle(Ink.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.monotone)
            }
            if let last = points.last {
                PointMark(x: .value("Date", last.date), y: .value("Value", last.value))
                    .foregroundStyle(Ink.secondary)
                    .symbolSize(24)
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
        .chartYScale(domain: (low - pad)...(high + pad))
        .accessibilityHidden(true)
    }
}

/// Bars of workout days per week with the goal as a dashed rule. Tap/drag to read a week.
struct WorkoutDaysChart: View {
    let weeks: [WeekStat]
    /// Each week's own goal (`StreakConfig.goal(forWeekStarting:)`) – a week is measured against the
    /// goal it had, like the streak history – and its state (`StatsEngine.weekGoals`).
    let goals: [Date: WeekGoal]
    /// Some workout in the range has parts: the tooltip shows the week's gym and cardio units.
    var showsUnits = false
    @Binding var selection: Date?
    /// The Progress overview's mini chart: bars and the goal only, no axes.
    var compact = false

    private func info(of week: WeekStat) -> WeekGoal {
        goals[week.weekStart] ?? WeekGoal(goal: 0, isBreak: false, effectiveDays: week.effectiveDays)
    }

    private func goal(of week: WeekStat) -> Int { info(of: week).goal }

    /// Full for a reached goal, light below it, grey for a break week (the streak's grey).
    private func fill(_ state: WeekGoalState) -> Color {
        switch state {
        case .reached: return Tone.accent
        // A lighter step of the action orange below the goal: 3 : 1 on the white card and on the navy
        // card in dark mode. The dashed goal rule, not the colour alone, says whether a week reached it.
        case .below: return Color.dynamic(light: "#DC7A4A", dark: "#A8653F")
        case .onBreak: return Color.gray.opacity(0.5)
        }
    }

    private func barValue(_ week: WeekStat) -> String {
        let info = info(of: week)
        switch info.state {
        case .reached: return "\(week.effectiveDays) of \(info.goal) days, goal reached"
        case .below: return "\(week.effectiveDays) of \(info.goal) days"
        case .onBreak: return "\(week.effectiveDays) day\(week.effectiveDays == 1 ? "" : "s"), break week"
        }
    }

    var body: some View {
        let distinctGoals = Set(weeks.map { goal(of: $0) })
        // The mini chart scales to its weeks, so the bars fill the card instead of a 7-day scale's empty top.
        let top = compact ? max(weeks.map(\.effectiveDays).max() ?? 0, distinctGoals.max() ?? 0) + 1 : 7
        Chart {
            ForEach(weeks) { week in
                // Days as the streak counts them (a rescue workout counts double).
                BarMark(
                    x: .value("Week", week.weekStart, unit: .weekOfYear),
                    y: .value("Days", week.effectiveDays)
                )
                .foregroundStyle(fill(info(of: week).state))
                .cornerRadius(4)
                .accessibilityValue(barValue(week))
            }
            if distinctGoals.count > 1 {
                // The goal changed in this range: a step line, each week at its own goal.
                ForEach(weeks) { week in
                    LineMark(
                        x: .value("Week", week.weekStart, unit: .weekOfYear),
                        y: .value("Goal", goal(of: week)),
                        series: .value("Series", "Goal")
                    )
                    .interpolationMethod(.stepCenter)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundStyle(Ink.secondary)
                }
            } else if let goal = distinctGoals.first {
                RuleMark(y: .value("Goal", goal))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundStyle(Ink.secondary)
            }
            if let selection, let week = weeks.first(where: { Calendar.current.isDate($0.weekStart, equalTo: selection, toGranularity: .weekOfYear) }) {
                RuleMark(x: .value("Selected", week.weekStart, unit: .weekOfYear))
                    .foregroundStyle(Color.secondary.opacity(0.3))
                    .annotation(position: .top, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        tooltip(week)
                    }
            }
        }
        .chartYScale(domain: 0...top)
        .chartYAxis {
            AxisMarks(values: [0, 2, 4, 6]) { _ in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.2))
                AxisValueLabel()
            }
        }
        .chartYAxis(compact ? .hidden : .automatic)
        .chartXAxis(compact ? .hidden : .automatic)
        .chartXSelection(value: $selection)
    }

    /// The selected week: its date ("· Break week" when it's a grey bar), days and workouts.
    private func tooltip(_ week: WeekStat) -> some View {
        let date = week.weekStart.formatted(.dateTime.day().month(.abbreviated))
        let onBreak = info(of: week).state == .onBreak
        return VStack(alignment: .leading, spacing: 2) {
            Text(onBreak ? date + " · Break week" : date)
                .font(.caption2)
                .foregroundStyle(Ink.secondary)
            Text("\(week.effectiveDays) days\(week.effectiveDays > week.workoutDays ? " (rescue counts double)" : "") · \(week.sessions) workouts")
                .font(.caption.weight(.semibold))
            if showsUnits {
                Text(week.units.breakdownText)
                    .font(.caption2)
                    .foregroundStyle(Ink.secondary)
            }
        }
        .padding(Space.xs)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

struct MinutesChart: View {
    let weeks: [WeekStat]

    var body: some View {
        Chart(weeks) { week in
            BarMark(
                x: .value("Week", week.weekStart, unit: .weekOfYear),
                y: .value("Minutes", week.minutes)
            )
            .foregroundStyle(Tone.accent)
            .cornerRadius(4)
        }
        .chartYAxis {
            AxisMarks { _ in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.2))
                AxisValueLabel()
            }
        }
    }
}

/// Hard sets per week for each muscle, coloured against the profile's weekly target (band behind).
struct MuscleChart: View {
    struct Row: Identifiable {
        var id: String { muscle }
        let muscle: String
        let sets: Double
        let perWeek: Double
    }
    let rows: [Row]
    var target: ClosedRange<Int> = 10...20

    var body: some View {
        Chart {
            // The target range as two dashed rules behind the bars.
            ForEach([target.lowerBound, target.upperBound], id: \.self) { bound in
                RuleMark(x: .value("Target", Double(bound)))
                    .foregroundStyle(Tone.inTarget.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            ForEach(rows) { row in
                let status = TargetStatus(row.perWeek, target: target)
                BarMark(
                    x: .value("Sets per week", row.perWeek),
                    y: .value("Muscle", row.muscle)
                )
                .foregroundStyle(TargetStatus.fill(row.perWeek, target: target))
                .cornerRadius(4)
                .annotation(position: .trailing) {
                    HStack(spacing: 2) {
                        Image(systemName: status.symbol)
                        Text(Format.number((row.perWeek * 10).rounded() / 10))
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(status.textColor)
                }
                .accessibilityValue("\(Format.number((row.perWeek * 10).rounded() / 10)) sets per week, \(status.title.lowercased())")
            }
        }
        .chartXAxis(.hidden)
    }
}

/// Minutes per type (George workouts and Apple Health workouts).
struct KindChart: View {
    let rows: [TypeTime]

    var body: some View {
        Chart(rows) { row in
            BarMark(
                x: .value("Minutes", row.minutes),
                y: .value("Type", row.title)
            )
            .foregroundStyle(row.kind.color)
            .cornerRadius(4)
            .annotation(position: .trailing) {
                HStack(spacing: 3) {
                    if row.includesHealth {
                        Image(systemName: "heart.fill").accessibilityLabel("Apple Health")
                    }
                    Text(Format.minutes(row.minutes * 60))
                }
                .font(.caption2)
                .foregroundStyle(Ink.secondary)
            }
        }
        .chartXAxis(.hidden)
    }
}
