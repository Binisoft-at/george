import SwiftUI
import BinisoftKit
import SwiftData
import Charts
import GeorgeCore

extension GeorgeStore {
    func fetchEnergy() -> [EnergyCheckIn] {
        (try? context.fetch(FetchDescriptor<EnergyCheckIn>(sortBy: [SortDescriptor(\.date)]))) ?? []
    }

    /// Today's "how's your energy" answer – one per day, a new answer replaces it.
    func logEnergyToday(_ level: Int) {
        let calendar = Calendar.current
        if let existing = fetchEnergy().last(where: { $0.source == "today" && calendar.isDateInToday($0.date) }) {
            existing.level = level
            existing.date = Date()
        } else {
            context.insert(EnergyCheckIn(level: level, source: "today"))
        }
        save()
        AppLog.info("Energy logged: \(level)", category: "energy")
    }

    /// Comparable workouts for the energy ↔ performance link. The volume is the working volume of the
    /// content in the history index, as every screen shows it – the stored number counted warm-ups
    /// when v7 wrote it.
    func performanceSamples() -> [PerformanceSample] {
        var volumes: [UUID: Double] = [:]
        for record in SessionHistory.shared.records(self) { volumes[record.id] = record.workingVolumeKg }
        // The other numbers are fields: the workouts' content isn't loaded again.
        return fetchPerformedSessions(scalarsOnly: true).filter { $0.setCount > 0 }.compactMap { session in
            // One the index hasn't taken in yet comes with the next refresh.
            guard let volume = volumes[session.id] else { return nil }
            return PerformanceSample(date: session.date, group: session.templateID?.uuidString ?? session.title,
                                     volumeKg: volume, completion: Double(session.doneSetCount) / Double(max(1, session.setCount)))
        }
    }
}

/// Progress → Energy: how energy goes over the weeks, the best and worst weekdays, a rhythm if
/// there is one, and how energy goes with your workouts, sleep and HRV.
struct EnergyView: View {
    @Environment(GeorgeStore.self) private var store
    @Environment(HealthKitManager.self) private var health
    @Query(sort: \EnergyCheckIn.date) private var checkIns: [EnergyCheckIn]
    @AppStorage(Prefs.healthSignals) private var healthSignals = true
    @AppStorage(Prefs.useStateOfMind) private var useStateOfMind = false
    /// State of Mind entries from Apple Health – in memory only, never stored or synced.
    @State private var moods: [EnergyEntry] = []
    @State private var moodMessage: String?
    @State private var isLoadingMoods = false
    /// Weekly averages, rhythm and patterns – worked out when check-ins or workouts change, not on every render.
    @State private var insights: EnergyInsights?

    private struct InsightsKey: Hashable {
        var revision: Int
        var checkIns: Int
        var latest: Date?
        var moods: Int
        var useStateOfMind: Bool
        var firstWeekday: Int
    }

    var body: some View {
        let calendar = store.calendar
        let entries = mergedEntries(calendar: calendar)
        let key = InsightsKey(revision: store.revision, checkIns: checkIns.count, latest: checkIns.last?.date,
                              moods: moods.count, useStateOfMind: useStateOfMind, firstWeekday: calendar.firstWeekday)

        GroundedList {
            Section {
                EnergyTodayCard(compact: false)
                    .listRowInsets(EdgeInsets(top: Space.xs, leading: Space.s, bottom: Space.xs, trailing: Space.s))
            }

            if entries.isEmpty {
                Section {
                    MessageView(title: "No check-ins yet", systemImage: "battery.50percent",
                                message: "Tap how you feel above – once a day, or answer the question before a workout. After a few weeks George shows your patterns and looks for a rhythm.")
                }
            } else if let insights {
                Section {
                    EnergyWeeksChart(weeks: Array(insights.weeks.suffix(12)))
                        .frame(height: 170)
                        .padding(.vertical, Space.xs)
                    if let trend = insights.trendPerWeek, abs(trend) >= 0.1 {
                        Label(trend > 0 ? "Trending up over the last weeks" : "Trending down over the last weeks",
                              systemImage: trend > 0 ? "arrow.up.right" : "arrow.down.right")
                            .font(.subheadline)
                            .foregroundStyle(trend > 0 ? Tone.goodText : Tone.cautionText)
                    }
                } header: {
                    Text("Weekly average")
                } footer: {
                    Text("\(insights.daysLogged) days with a check-in in the last 6 months.")
                }

                rhythmSection(insights)
                patternSection(insights, entries: entries)
            }

            healthSection(entries: entries)
        }
        .groupedList()
        .navigationTitle("Energy")
        .task(id: key) {
            // At launch the history may still be read off the main thread: wait for it.
            if !SessionHistory.shared.isReady(store) { await SessionHistory.shared.prewarm(store).value }
            guard !Task.isCancelled else { return }
            let calendar = store.calendar
            let performance = EnergyAnalysis.relativePerformance(store.performanceSamples())
            insights = EnergyAnalysis.analyze(entries: mergedEntries(calendar: calendar), performance: performance, calendar: calendar)
        }
        .task {
            guard !LaunchOptions.current.isDemo else { return }
            if healthSignals, health.healthSignals.isEmpty {
                await health.loadSignals()
            }
            if useStateOfMind { await loadMoods() }
        }
    }

    // MARK: Sections

    @ViewBuilder
    private func rhythmSection(_ insights: EnergyInsights) -> some View {
        Section {
            if let cycle = insights.cycle {
                HStack(spacing: Space.s) {
                    // Information, not an action: no accent.
                    Image(systemName: "waveform.path.ecg")
                        .font(.title)
                        .foregroundStyle(Tone.calmText)
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        Text("About every \(cycle.periodDays) days")
                            .font(.headline)
                        Text("A \(cycle.strengthText) rhythm in your energy.")
                            .font(.subheadline)
                            .foregroundStyle(Ink.secondary)
                        if let low = cycle.nextLow, low > Date() {
                            Text("Next low expected around \(low.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))) – a good time for a lighter week.")
                                .font(.subheadline)
                        }
                    }
                }
                .padding(.vertical, Space.xxs)
            } else if let needMore = insights.needMoreData {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(needMore)
                        .font(.subheadline)
                    ProgressBar(progress: Double(insights.daysLogged) / Double(EnergyAnalysis.minimumDays))
                }
                .padding(.vertical, Space.xxs)
            } else {
                Label {
                    Text("No repeating rhythm so far – your energy doesn't follow a fixed cycle.")
                } icon: {
                    Image(systemName: "waveform.path").foregroundStyle(Ink.secondary)
                }
                .font(.subheadline)
            }
        } header: {
            Text("Rhythm")
        } footer: {
            // Wraps on the Mac too, where a footer otherwise stops at one line.
            Text("George compares your daily energy with itself shifted by 5–40 days. Only a clear match over at least two full cycles counts as a rhythm.")
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func patternSection(_ insights: EnergyInsights, entries: [EnergyEntry]) -> some View {
        let symbols = Calendar.current.weekdaySymbols
        Section("Patterns") {
            if let best = insights.bestWeekday, let lowest = insights.lowestWeekday {
                LabeledContent {
                    Text(symbols[best - 1])
                } label: {
                    Label { Text("Best day") } icon: { Image(systemName: "sun.max.fill").foregroundStyle(Ink.secondary) }
                }
                LabeledContent {
                    Text(symbols[lowest - 1])
                } label: {
                    Label { Text("Lowest day") } icon: { Image(systemName: "moon.zzz.fill").foregroundStyle(Ink.secondary) }
                }
                WeekdayEnergyChart(averages: insights.weekdayAverages, firstWeekday: store.calendar.firstWeekday)
                    .frame(height: 110)
            } else {
                Text("No clear weekday pattern yet.")
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
            }
            if let r = insights.performanceCorrelation {
                correlationRow(r, symbol: "dumbbell.fill",
                               positive: "On high-energy days your workouts go better than usual.",
                               negative: "Interesting: your workouts go well even on low-energy days.",
                               none: "Your workouts go about the same whatever your energy – consistency wins.")
            } else {
                Text("After 8 workouts with a check-in George shows how energy and performance go together.")
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
            }
        }
    }

    @ViewBuilder
    private func healthSection(entries: [EnergyEntry]) -> some View {
        Section {
            Toggle(isOn: $healthSignals) {
                Label { Text("Use Health signals") } icon: { Image(systemName: "heart.text.square.fill").foregroundStyle(Ink.secondary) }
            }
            .onChange(of: healthSignals) { _, on in
                Task { await health.loadSignals() }
                if !on { health.readiness = nil }
            }
            if healthSignals {
                if let readiness = health.readiness {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(readiness.headline).font(.subheadline.weight(.semibold))
                        Text(readiness.summary).font(.caption).foregroundStyle(Ink.secondary)
                    }
                }
                let calendar = store.calendar
                let sleep = health.healthSignals.compactMap { s in s.sleepHours.map { (date: s.day, value: $0) } }
                let hrv = health.healthSignals.compactMap { s in s.hrvMs.map { (date: s.day, value: $0) } }
                if let r = EnergyAnalysis.correlation(entries: entries, series: sleep, calendar: calendar) {
                    correlationRow(r, symbol: "bed.double.fill",
                                   positive: "More sleep, more energy – your check-ins follow your sleep.",
                                   negative: "Your energy doesn't follow your sleep the way you'd expect.",
                                   none: "Sleep and energy don't line up much for you.")
                }
                if let r = EnergyAnalysis.correlation(entries: entries, series: hrv, calendar: calendar) {
                    correlationRow(r, symbol: "waveform.path.ecg",
                                   positive: "Higher HRV mornings come with more energy – HRV is a good early hint for you.",
                                   negative: "Your energy moves against your HRV – it's not a reliable hint for you.",
                                   none: "HRV and energy don't line up much for you.")
                }
                if health.isAvailable {
                    Toggle(isOn: $useStateOfMind) {
                        Label {
                            Text(isLoadingMoods ? "Reading moods…" : "Include moods from Health (State of Mind)")
                        } icon: {
                            Image(systemName: "face.smiling").foregroundStyle(Ink.secondary)
                        }
                    }
                    .onChange(of: useStateOfMind) { _, on in
                        if on { Task { await loadMoods() } } else { moods = []; moodMessage = nil }
                    }
                    Button {
                        Task {
                            await health.requestAuthorization()
                            await health.loadSignals()
                        }
                    } label: {
                        Label("Review Apple Health Access", systemImage: "lock.shield")
                    }
                }
                if let moodMessage {
                    Text(moodMessage).font(.caption).foregroundStyle(Ink.secondary)
                }
            }
        } header: {
            Text("Apple Health")
        } footer: {
            Text("HRV, resting heart rate and sleep from your Apple Watch say how recovered you are – George shows it in the check-in and compares it with your answers. Moods you logged in the Health app (State of Mind) can fill in days without a check-in – read when you open this page, never stored. Health data never goes to iCloud.")
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func correlationRow(_ r: Double, symbol: String, positive: String, negative: String, none: String) -> some View {
        let word = EnergyAnalysis.strengthWord(r)
        return Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(word == nil ? none : (r > 0 ? positive : negative))
                    .font(.subheadline)
                if let word {
                    Text("\(word.capitalized) link (r = \(Format.number((r * 100).rounded() / 100)))")
                        .font(.caption)
                        .foregroundStyle(Ink.secondary)
                }
            }
        } icon: {
            Image(systemName: symbol).foregroundStyle(Ink.secondary)
        }
    }

    /// Check-ins, plus Health moods for days without a check-in.
    private func mergedEntries(calendar: Calendar) -> [EnergyEntry] {
        let own = checkIns.map { EnergyEntry(date: $0.date, level: $0.level) }
        guard useStateOfMind, !moods.isEmpty else { return own }
        let ownDays = Set(own.map { calendar.startOfDay(for: $0.date) })
        return own + moods.filter { !ownDays.contains(calendar.startOfDay(for: $0.date)) }
    }

    private func loadMoods() async {
        isLoadingMoods = true
        defer { isLoadingMoods = false }
        moods = await health.moodHistory()
        moodMessage = moods.isEmpty
            ? "No State of Mind entries in Apple Health (or access not allowed – see Review Apple Health Access)."
            : "\(moods.count) moods from Apple Health included."
        AppLog.info("State of Mind: \(moods.count) entries read", category: "energy")
    }
}

/// Today: how's your energy? One tap, changeable all day. Shows the Health hint when there is one.
struct EnergyTodayCard: View {
    var compact = true
    @Environment(GeorgeStore.self) private var store
    @Environment(HealthKitManager.self) private var health
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query(sort: \EnergyCheckIn.date, order: .reverse) private var recent: [EnergyCheckIn]

    var body: some View {
        let today = recent.first { $0.source != "health" && Calendar.current.isDateInToday($0.date) }
        VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                // The words in the primary colour (readable), the battery in the level's colour.
                Label {
                    Text(today.map { "Energy today: \(EnergyEntry.label(for: $0.level))" } ?? "How's your energy today?")
                        .foregroundStyle(Ink.primary)
                } icon: {
                    Image(systemName: EnergyEntry.symbol(for: today?.level ?? 3))
                        .foregroundStyle(today.map { EnergyPicker.color(for: $0.level) } ?? Ink.secondary)
                }
                .font(.headline)
                Spacer()
                if compact {
                    // Content sits on a plain card: a quiet capsule, no glass.
                    Button {
                        router.show(.energy)
                    } label: {
                        Label("Trends", systemImage: "chart.line.uptrend.xyaxis")
                    }
                    .buttonStyle(.georgeSecondary)
                    .accessibilityLabel("Energy trends")
                }
            }
            if let readiness = health.readiness, CoachPrefs.healthSignals {
                Label("\(readiness.headline) – \(readiness.summary)", systemImage: "heart.text.square")
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
            }
            EnergyPicker(selected: today?.level) { level in
                if reduceMotion {
                    store.logEnergyToday(level)
                } else {
                    withAnimation(.snappy) { store.logEnergyToday(level) }
                }
                Haptics.success()
            }
        }
        .padding(compact ? Space.m + 2 : Space.xxs)
        .modifier(CardIf(enabled: compact))
    }
}

private struct CardIf: ViewModifier {
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled { content.surface(Radius.card) } else { content }
    }
}

/// Weekly average energy (1–5) as bars coloured by level.
struct EnergyWeeksChart: View {
    let weeks: [EnergyWeek]

    var body: some View {
        Chart(weeks) { week in
            BarMark(
                x: .value("Week", week.weekStart, unit: .weekOfYear),
                y: .value("Energy", week.average)
            )
            .foregroundStyle(EnergyPicker.color(for: Int(week.average.rounded())).gradient)
            .cornerRadius(4)
        }
        .chartYScale(domain: 0...5)
        .chartYAxis {
            AxisMarks(values: [1.0, 3.0, 5.0]) { value in
                AxisGridLine().foregroundStyle(Color.secondary.opacity(0.2))
                AxisValueLabel {
                    if let level = value.as(Double.self) { Text(EnergyEntry.label(for: Int(level.rounded()))) }
                }
            }
        }
    }
}

/// Average energy per weekday, in the order the week starts.
struct WeekdayEnergyChart: View {
    let averages: [Int: Double]
    let firstWeekday: Int

    var body: some View {
        let symbols = Calendar.current.veryShortWeekdaySymbols
        let order = (0..<7).map { (firstWeekday - 1 + $0) % 7 + 1 }
        Chart(order, id: \.self) { weekday in
            BarMark(
                x: .value("Day", "\(order.firstIndex(of: weekday) ?? 0)\(symbols[weekday - 1])"),
                y: .value("Energy", averages[weekday] ?? 0)
            )
            .foregroundStyle(EnergyPicker.color(for: Int((averages[weekday] ?? 0).rounded())).opacity(averages[weekday] == nil ? 0.2 : 1))
            .cornerRadius(3)
        }
        .chartYScale(domain: 0...5)
        .chartYAxis(.hidden)
        .chartXAxis {
            AxisMarks { value in
                AxisValueLabel {
                    if let text = value.as(String.self) { Text(String(text.dropFirst())) }
                }
            }
        }
    }
}
