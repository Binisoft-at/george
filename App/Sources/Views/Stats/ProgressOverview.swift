import SwiftUI
import SwiftData
import GeorgeCore

/// The Progress tab: five cards – Muscles, Training, Streak, Energy, Fitness Score – each with one
/// figure, one line and a small picture, and the muscular load below. A card pushes its full screen
/// (with Back and its own title and controls); nothing here is a control of its own.
struct ProgressOverview: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(Router.self) private var router
    /// 700 pt or wider (iPad): the cards in two columns.
    @State private var isWide = false

    var body: some View {
        // Saved workouts move the revision; a running workout's sets don't (no redraw per tick).
        let _ = store.revision
        let columns = Array(repeating: GridItem(.flexible(), spacing: Space.m, alignment: .top), count: isWide ? 2 : 1)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                LazyVGrid(columns: columns, alignment: .leading, spacing: Space.m) {
                    MusclesGlanceCard().reveal(0)
                    TrainingGlanceCard().reveal(1)
                    StreakGlanceCard().reveal(2)
                    EnergyGlanceCard().reveal(3)
                    FitnessScoreCard(onOpen: { router.show(.fitness) }).reveal(3)
                }
                MuscularLoadCard().reveal(3)
            }
            .padding(.horizontal)
            .padding(.top, Space.xxs)
            .padding(.bottom, Space.xl)
            .frame(maxWidth: isWide ? 1100 : 720)
            .frame(maxWidth: .infinity)
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 700 } action: { isWide = $0 }
        .background(BrandBackdrop())
        .navigationTitle("Progress")
    }
}

// MARK: - Card frame

/// A Progress card: the header with its chevron, then the content, on a plain surface; the whole
/// card opens `item`.
private struct GlanceCard<Content: View>: View {
    let title: String
    let item: SidebarItem
    var onOpen: (() -> Void)? = nil
    @ViewBuilder var content: Content
    @Environment(Router.self) private var router

    var body: some View {
        Button {
            onOpen?()
            router.show(item)
        } label: {
            VStack(alignment: .leading, spacing: Space.s) {
                CardHeader(title: title, chevron: true)
                content
            }
            .padding(Space.m)
            .frame(maxWidth: .infinity, alignment: .leading)
            .surface(Radius.card)
            .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}

/// The one line under a card's figure.
private struct GlanceMeta: View {
    let text: String
    var lines = 2

    var body: some View {
        Text(text)
            .font(.meta)
            .foregroundStyle(Ink.secondary)
            .lineLimit(lines)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
    }
}

// MARK: - Muscles

/// How fresh the trained muscles are, on a small body map. The engine is built off the main thread:
/// a placeholder until it's in.
private struct MusclesGlanceCard: View {
    @Environment(MuscleAnalytics.self) private var analytics
    @Environment(GeorgeStore.self) private var store
    @AppStorage("muscleMetric") private var metric: MuscleMetric = .freshness

    var body: some View {
        let now = Date()
        let engine = analytics.engineIfReady()
        let all = engine?.freshness(at: now) ?? []
        let trained = all.filter { $0.lastTrained != nil }
        let recovering = trained.filter { $0.status != .recovered }
        let colors = Dictionary(uniqueKeysWithValues: trained.map { ($0.group, $0.status.color) })
        // The card shows freshness, so the screen it opens does too.
        GlanceCard(title: "Muscles", item: .muscles, onOpen: { metric = .freshness }) {
            // Top-aligned, so the figure starts where the Training card's do.
            HStack(alignment: .top, spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    if engine == nil {
                        StatFigure(caption: "Freshness", value: "100", unit: "%")
                        GlanceMeta(text: "Loading history…")
                    } else if trained.isEmpty {
                        StatFigure(caption: "Freshness", value: "–")
                        GlanceMeta(text: "Log a workout to see how recovered each muscle is.")
                    } else {
                        let average = trained.map(\.freshness).reduce(0, +) / Double(trained.count)
                        StatFigure(caption: "Freshness", value: "\(Int((average * 100).rounded()))", unit: "%")
                        // Two lines, and room for a third when "Ready later today" wraps in the
                        // narrow column beside the figures.
                        GlanceMeta(text: line(recovering: recovering, now: now), lines: 3)
                    }
                }
                .redacted(reason: engine == nil ? .placeholder : [])
                Spacer(minLength: 0)
                BodyMapPair(fill: { colors[$0] ?? MusclePalette.empty }, spacing: Space.xxs)
                    .frame(height: 150)
                    .accessibilityHidden(true)
            }
        }
    }

    /// "3 recovering" over "Ready by Thu" (two lines, so a narrow column never leaves a "·" hanging),
    /// or "All recovered".
    private func line(recovering: [MuscleFreshness], now: Date) -> String {
        guard let slowest = recovering.map(\.hoursUntilRecovered).max(), slowest > 0.5 else { return "All recovered" }
        let calendar = store.calendar
        let ready = now.addingTimeInterval(slowest * 3600)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: ready)).day ?? 0
        let when: String
        switch days {
        case ...0: when = "Ready later today"
        case 1: when = "Ready tomorrow"
        case 2...6: when = "Ready by \(RowFormat.date(ready, calendar: calendar, now: now))"
        default: when = "Ready in \(days) days"
        }
        return "\(recovering.count) recovering\n\(when)"
    }
}

// MARK: - Training

/// This week against last week (to the same moment), and workout days of the last 8 weeks. Built
/// off the main thread, like Stats & Records.
private struct TrainingGlanceCard: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(HealthKitManager.self) private var health
    /// Break weeks: grey in the days chart, as in the streak's history.
    @Query private var excused: [ExcusedWeek]
    @State private var glance: TrainingGlance?
    /// The history read off the main thread at launch is in.
    @State private var historyLoaded = false

    private struct Key: Hashable {
        var ready: Bool
        var history: Int
        var healthVersion: Int
        var weekStartsOn: Int
        var weeklyGoal: Int
        var minimumMinutes: Int
        var countHealthWorkouts: Bool
        var rescueCountsDouble: Bool
        var breakWeeks: Set<Date>
        /// A new day starts a new comparison.
        var day: Date
    }

    var body: some View {
        let settings = store.settings
        let key = Key(ready: historyLoaded || SessionHistory.shared.isReady(store), history: store.historyRevision,
                      healthVersion: health.workoutsVersion, weekStartsOn: store.calendar.firstWeekday,
                      weeklyGoal: settings.weeklyGoal, minimumMinutes: settings.minimumMinutes,
                      countHealthWorkouts: settings.countHealthWorkouts, rescueCountsDouble: settings.rescueCountsDouble,
                      breakWeeks: Set(excused.map(\.weekStart)), day: store.calendar.startOfDay(for: Date()))
        let unit = store.unit
        GlanceCard(title: "Training", item: .stats) {
            let shown = glance ?? .placeholder
            let workoutsDelta = delta(Double(shown.current.workouts - shown.previous.workouts), shown) { "\(Int($0))" }
            let timeDelta = delta(shown.current.seconds - shown.previous.seconds, shown, threshold: 60) { Format.minutes($0) }
            let volumeDelta = delta(shown.current.volumeKg - shown.previous.volumeKg, shown, threshold: 1) { RowFormat.volume($0, unit: unit) }
            // Value and unit apart, so the unit is set small like the other figures.
            let time = DetailHero.durationFigure(seconds: shown.current.seconds, caption: "Active time")
            let volume = DetailHero.volumeFigure(kilograms: shown.current.volumeKg, unit: unit)
            // Only the numbers wait for the history; the card's title stays readable.
            Group {
                HStack(alignment: .top, spacing: Space.s) {
                    StatFigure(caption: "Workouts", value: "\(shown.current.workouts)", delta: workoutsDelta, size: .tile)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    StatFigure(caption: time.caption, value: time.value, unit: time.unit, delta: timeDelta, size: .tile)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    StatFigure(caption: volume.caption, value: volume.value, unit: volume.unit, delta: volumeDelta, size: .tile)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                GlanceMeta(text: metaLine(shown))
                WorkoutDaysChart(weeks: shown.weeks, goals: shown.goals, selection: .constant(nil), compact: true)
                    .frame(height: 80)
                    // The card is the button: no week selection here.
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                Text("Workout days · last 8 weeks")
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
            }
            .redacted(reason: glance == nil ? .placeholder : [])
        }
        .task(id: key) {
            guard key.ready else {
                // At launch the history may still be read off the main thread: wait, then redraw.
                await SessionHistory.shared.prewarm(store).value
                historyLoaded = true
                return
            }
            let input = TrainingGlance.Input(
                records: SessionHistory.shared.records(store),
                trainingDays: store.trainingEntries(healthEntries: health.externalWorkouts),
                streakConfig: store.settings.streakConfig, breakWeeks: key.breakWeeks,
                calendar: store.calendar, now: Date()
            )
            let built = await Task.detached(priority: .userInitiated) { TrainingGlance.build(input) }.value
            guard !Task.isCancelled else { return }
            glance = built
        }
    }

    /// "+2", "−15 min", "Same" – in the good colour when it went up (never against a partly logged week).
    private func delta(_ change: Double, _ glance: TrainingGlance, threshold: Double = 0.5,
                       format: (Double) -> String) -> GlanceDelta? {
        guard glance.coverage != .noHistory else { return nil }
        if abs(change) < threshold { return (text: "Same", symbol: "equal", tone: Ink.secondary) }
        let up = change > 0
        let tone: Color = up && glance.coverage == .complete ? Tone.goodText : Ink.secondary
        return (text: (up ? "+" : "−") + format(abs(change)), symbol: up ? "arrow.up.right" : "arrow.down.right", tone: tone)
    }

    private func metaLine(_ glance: TrainingGlance) -> String {
        switch glance.coverage {
        case .noHistory: return "This week – comparisons start next week"
        case .partial: return "This week vs last week (only partly logged)"
        case .complete: return "This week vs last week, to the same day"
        }
    }
}

/// The Training card's numbers, computed in one go off the main thread.
struct TrainingGlance: Sendable {
    struct Input: Sendable {
        var records: [SessionRecord]
        /// The streak's training days, so the bars match the streak.
        var trainingDays: [ActivityEntry]
        var streakConfig: StreakConfig
        var breakWeeks: Set<Date>
        var calendar: Calendar
        var now: Date
    }

    var weeks: [WeekStat]
    var goals: [Date: WeekGoal]
    var current: PeriodTotals
    var previous: PeriodTotals
    var coverage: PeriodCoverage

    /// Zeros to lay out the card while the history is read.
    static let placeholder = TrainingGlance(weeks: [], goals: [:], current: PeriodTotals(), previous: PeriodTotals(), coverage: .noHistory)

    static func build(_ input: Input) -> TrainingGlance {
        let calendar = input.calendar
        let start = calendar.weekStart(for: input.now)
        let end = max(start, input.now).addingTimeInterval(1)
        // Last week up to the same moment, so a half-finished week compares fairly.
        let lastWeek = DateInterval(start: calendar.addingWeeks(-1, to: start), end: calendar.addingWeeks(-1, to: end))
        let weeks = StatsEngine.weekly(input.records, calendar: calendar, weeks: 8, now: input.now, trainingDays: input.trainingDays,
                                       rescueCountsDouble: input.streakConfig.rescueCountsDouble)
        return TrainingGlance(
            weeks: weeks,
            goals: StatsEngine.weekGoals(weeks, config: input.streakConfig, breakWeeks: input.breakWeeks, calendar: calendar),
            current: StatsEngine.totals(of: input.records, in: DateInterval(start: start, end: end)),
            previous: StatsEngine.totals(of: input.records, in: lastWeek),
            coverage: StatsEngine.coverage(of: input.records, in: lastWeek)
        )
    }
}

// MARK: - Streak

/// The streak in weeks with the flame, the saves, and the last 8 weeks.
private struct StreakGlanceCard: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(HealthKitManager.self) private var health
    @Query private var excused: [ExcusedWeek]

    var body: some View {
        let _ = excused.count
        let summary = store.streakSummary(healthEntries: health.externalWorkouts)
        let burning = summary.currentWeeks > 0
        GlanceCard(title: "Streak", item: .streak) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Image(systemName: "flame.fill")
                    .font(.title)
                    .foregroundStyle(burning
                        ? AnyShapeStyle(LinearGradient(colors: [Tone.flameGlow, Tone.flame], startPoint: .top, endPoint: .bottom))
                        : AnyShapeStyle(Color.secondary))
                    .accessibilityHidden(true)
                Text("\(summary.currentWeeks)")
                    .font(.glanceNumber)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(summary.currentWeeks == 1 ? "week" : "weeks")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Ink.secondary)
                Spacer(minLength: Space.xs)
                SavesBadge(credits: summary.credits, max: summary.maxCredits)
            }
            .accessibilityElement(children: .combine)
            GlanceMeta(text: MacHealth.headline(summary, store: store))
            StreakHeatmap(history: summary.history, current: summary.thisWeek, weeks: 8, columns: 8)
        }
    }
}

// MARK: - Energy

/// The last 7 days of check-ins: their average with the trend of the weeks, or a nudge to check in.
private struct EnergyGlanceCard: View {
    @Environment(GeorgeStore.self) private var store
    @Query(sort: \EnergyCheckIn.date) private var checkIns: [EnergyCheckIn]
    /// The weekly trend (`EnergyInsights.trendPerWeek`), worked out when the check-ins change.
    @State private var trend: Double?

    private struct Key: Hashable {
        var count: Int
        var latest: Date?
        var firstWeekday: Int
    }

    var body: some View {
        let calendar = store.calendar
        let today = calendar.startOfDay(for: Date())
        let days = (0..<7).map { calendar.addingDays($0 - 6, to: today) }
        let weekStart = days[0]
        let recent = checkIns.filter { $0.date >= weekStart }
        // One value per day (the average of that day's check-ins).
        let byDay = Dictionary(grouping: recent) { calendar.startOfDay(for: $0.date) }
            .mapValues { entries in Double(entries.map(\.level).reduce(0, +)) / Double(entries.count) }
        GlanceCard(title: "Energy", item: .energy) {
            if byDay.isEmpty {
                Label("Check in", systemImage: "battery.50percent")
                    .font(.tileValue)
                    .foregroundStyle(Ink.primary)
                GlanceMeta(text: "No check-in in the last 7 days. One tap tells George how you feel.")
            } else {
                let average = byDay.values.reduce(0, +) / Double(byDay.count)
                StatFigure(caption: "7-day average", value: Format.number((average * 10).rounded() / 10), unit: "of 5",
                           delta: trendDelta, size: .card)
                GlanceMeta(text: "Mostly \(EnergyEntry.label(for: Int(average.rounded())).lowercased()) · \(byDay.count) of 7 days checked in")
            }
            DayBars(days: days, levels: byDay)
                .frame(height: 36)
                .accessibilityHidden(true)
        }
        .task(id: Key(count: checkIns.count, latest: checkIns.last?.date, firstWeekday: calendar.firstWeekday)) {
            let entries = checkIns.map { EnergyEntry(date: $0.date, level: $0.level) }
            trend = EnergyAnalysis.analyze(entries: entries, calendar: store.calendar).trendPerWeek
        }
    }

    /// Up or down over the last weeks, or steady (words and a symbol, never colour alone).
    private var trendDelta: GlanceDelta? {
        guard let trend else { return nil }
        if abs(trend) < 0.1 { return (text: "Steady", symbol: "equal", tone: Ink.secondary) }
        return trend > 0
            ? (text: "Trending up", symbol: "arrow.up.right", tone: Tone.goodText)
            : (text: "Trending down", symbol: "arrow.down.right", tone: Tone.cautionText)
    }
}

/// Seven small bars, one per day, in the level's colour; a dot for a day without a check-in.
private struct DayBars: View {
    let days: [Date]
    let levels: [Date: Double]

    var body: some View {
        HStack(alignment: .bottom, spacing: Space.xxs) {
            ForEach(days, id: \.self) { day in
                if let level = levels[day] {
                    Capsule()
                        .fill(EnergyPicker.color(for: Int(level.rounded())))
                        .frame(maxWidth: .infinity)
                        .frame(height: max(6, 36 * level / 5))
                } else {
                    Capsule()
                        .fill(Color.secondary.opacity(0.2))
                        .frame(maxWidth: .infinity)
                        .frame(height: 6)
                }
            }
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
    }
}
