import AppIntents
import GeorgeCore
import SwiftUI
import WidgetKit

// MARK: - Timeline

struct SnapshotEntry: TimelineEntry {
    let date: Date
    /// Nil until the app has written its first snapshot.
    let snapshot: WidgetSnapshot?
    /// How high the widget ranks in a Smart Stack from this entry on (GeorgeCore
    /// `WidgetRelevanceRule`); nil for previews and the placeholder.
    var relevance: TimelineEntryRelevance? = nil
}

/// Reads the app's snapshot. The app reloads the timelines when it changes; the entries the rule adds
/// rank the widget through the day, and the one at midnight moves "today" on and ends a done day
/// without the app.
struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: .sample(.today))
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        let snapshot: WidgetSnapshot = context.isPreview ? .sample(.today) : (WidgetBridge.read() ?? .sample(.today))
        completion(SnapshotEntry(date: Date(), snapshot: snapshot))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let snapshot = WidgetBridge.read()
        completion(Timeline(entries: Self.entries(for: snapshot, now: Date()), policy: .atEnd))
    }

    /// Now, each change of the Smart Stack rank (a running workout first, today's plan around the
    /// training time, a done day low) and midnight.
    static func entries(for snapshot: WidgetSnapshot?, now: Date, calendar: Calendar = .current) -> [SnapshotEntry] {
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86_400)
        var plannedToday = false
        if let snapshot, let next = snapshot.next {
            plannedToday = next.isPlannedToday(on: now, updatedAt: snapshot.updatedAt, calendar: calendar)
        }
        let points = WidgetRelevanceRule.entries(
            now: now, isLive: snapshot?.live != nil, plannedToday: plannedToday,
            hasSuggestion: snapshot?.next != nil && !plannedToday, doneTodayAt: snapshot?.doneToday?.finishedAt,
            trainingMinutes: snapshot?.trainingMinutes, calendar: calendar
        )
        var entries = points.map { point in
            SnapshotEntry(date: point.date, snapshot: snapshot,
                          relevance: TimelineEntryRelevance(score: point.score, duration: point.duration))
        }
        // A running workout ranks from now on; midnight still has to move today on.
        if !entries.contains(where: { $0.date >= midnight }) {
            entries.append(SnapshotEntry(date: midnight, snapshot: snapshot))
        }
        return entries
    }
}

// MARK: - Up Next

/// Up Next: the running workout, today's done one, or the next with a one-tap Start.
struct NextWorkoutWidget: Widget {
    static let kind = WidgetKinds.nextWorkout

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: SnapshotProvider()) { entry in
            NextWorkoutView(entry: entry)
                .containerBackground(for: .widget) { WidgetStyle.ground }
        }
        .configurationDisplayName("Up Next")
        .description("Your next workout with a one-tap Start, today's done workout, or the one running.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct NextWorkoutView: View {
    @Environment(\.widgetFamily) private var family
    /// False in StandBy and CarPlay: no container, so the title grows.
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    let entry: SnapshotEntry

    private var snapshot: WidgetSnapshot? { entry.snapshot }
    private var showing: WidgetSnapshot.Showing { snapshot?.showing(on: entry.date) ?? .empty }

    /// The lines every family draws from, per state.
    private struct Face {
        var symbol: String
        var tintHex: String?
        var eyebrow: String
        var title: String
        /// "~55 min · 6 ex", "3 of 17 sets", "52 min · 17 sets".
        var facts: String?
        /// "Next: LOWER · Sat" on a done day.
        var note: String?
        var isDone = false
    }

    private var face: Face {
        switch showing {
        case .live(let live):
            return Face(symbol: live.symbol, tintHex: live.tintHex, eyebrow: GlanceCopy.inProgress, title: live.title,
                        facts: live.progress ?? "Tap to continue")
        case .done(let done):
            return Face(symbol: done.symbol, tintHex: done.tintHex, eyebrow: GlanceCopy.doneToday, title: done.title,
                        facts: done.facts, note: done.nextLine(from: entry.date), isDone: true)
        case .next(let next):
            let caption = next.caption(on: entry.date, updatedAt: snapshot?.updatedAt ?? entry.date)
            return Face(symbol: next.symbol, tintHex: next.tintHex, eyebrow: caption == "Up next" ? GlanceCopy.upNext : caption,
                        title: next.title, facts: next.facts)
        case .empty:
            return Face(symbol: "figure.strengthtraining.traditional", tintHex: nil, eyebrow: GlanceCopy.upNext,
                        title: snapshot == nil ? "Get started" : "Nothing planned",
                        facts: snapshot == nil ? "Open George to set up" : "Plan a workout in George")
        }
    }

    private var isLive: Bool { snapshot?.live != nil }

    var body: some View {
        content
            // The one link of the whole widget: the running workout, else Today.
            .widgetURL(isLive ? AppLink.live.url : AppLink.today.url)
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryInline:
            Label(inlineText, systemImage: face.symbol)
        case .accessoryRectangular:
            rectangular
        case .systemMedium:
            medium
        default:
            small
        }
    }

    // MARK: Home Screen

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            lead
            title
            if let facts = face.facts {
                Text(facts)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if let note = face.note {
                Text(note)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 4)
            switch showing {
            case .next: StartWorkoutButton()
            // The whole small widget is the link (`widgetURL`).
            case .live: OpenWorkoutLabel()
            case .done, .empty: EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var medium: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                lead
                title
                if !isLive, let facts = face.facts {
                    Text(facts)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let note = face.note {
                    Text(note)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                switch showing {
                case .next: StartWorkoutButton()
                case .live: Link(destination: AppLink.live.url) { OpenWorkoutLabel() }
                case .done, .empty: EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            side
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// The badge (a check on a done day) and the eyebrow.
    private var lead: some View {
        HStack(spacing: 8) {
            if face.isDone {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(WidgetStyle.accent)
                    .widgetAccentable()
                    .accessibilityHidden(true)
            } else {
                KindBadge(symbol: face.symbol, size: 28, tintHex: face.tintHex)
            }
            WidgetEyebrow(text: face.eyebrow)
        }
    }

    private var title: some View {
        let font: Font = showsBackground ? .title3.bold() : .title2.bold()
        return Text(face.title)
            .font(font)
            .lineLimit(2)
            .minimumScaleFactor(0.75)
    }

    /// Medium's right side: what a Start runs, the running workout's sets, or this week.
    @ViewBuilder
    private var side: some View {
        switch showing {
        case .next(let next):
            if let lines = next.exercises, !lines.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.caption)
                            .lineLimit(1)
                    }
                    if let count = next.exerciseCount, count > lines.count {
                        Text("+\(count - lines.count) more")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                week
            }
        case .live(let live):
            if let done = live.completedSets, let total = live.totalSets, total > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    WidgetEyebrow(text: "Sets done")
                    Text("\(done) of \(total)")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    ProgressView(value: Double(min(done, total)), total: Double(total))
                        .tint(WidgetStyle.kind(hex: live.tintHex))
                }
            } else {
                week
            }
        case .done, .empty:
            week
        }
    }

    /// This week's days and count (or nothing before the first snapshot).
    @ViewBuilder
    private var week: some View {
        if let streak = snapshot?.streak {
            VStack(alignment: .leading, spacing: 6) {
                WidgetEyebrow(text: "This week")
                StreakDots(streak: streak, date: entry.date, dotSize: 11)
                Text("\(streak.doneDays(on: entry.date)) of \(streak.goal) days")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Lock Screen

    /// "TODAY / UPPER / ~55 min".
    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(face.eyebrow.uppercased(), systemImage: face.isDone ? "checkmark.circle.fill" : face.symbol)
                .font(.caption.weight(.bold))
                .lineLimit(1)
                .widgetAccentable()
            Text(face.title)
                .font(.headline)
                .lineLimit(1)
            if let line = lockLine {
                Text(line)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var lockLine: String? {
        switch showing {
        case .next(let next): return next.minutes.map { "~\($0) min" } ?? face.facts
        case .done: return face.note ?? face.facts
        case .live, .empty: return face.facts
        }
    }

    /// "UPPER today · 2/3 days".
    private var inlineText: String {
        let lead: String
        switch showing {
        case .live(let live): lead = "\(live.title) in progress"
        case .done(let done): lead = "\(done.title) done"
        case .next(let next):
            let caption = next.caption(on: entry.date, updatedAt: snapshot?.updatedAt ?? entry.date)
            switch caption {
            case "Today": lead = "\(next.title) today"
            case "Up next": lead = "Next: \(next.title)"
            default: lead = "\(next.title) · \(caption)"
            }
        case .empty: lead = "No workout planned"
        }
        guard let streak = snapshot?.streak else { return lead }
        return "\(lead) · \(streak.doneDays(on: entry.date))/\(streak.goal) days"
    }
}

// MARK: - This Week

/// This Week: the streak, the week strip and what's coming. Keeps the kind "Streak", so widgets placed
/// before stay.
struct StreakWidget: Widget {
    static let kind = WidgetKinds.streak

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: SnapshotProvider()) { entry in
            ThisWeekView(entry: entry)
                .containerBackground(for: .widget) { WidgetStyle.ground }
        }
        .configurationDisplayName("This Week")
        .description("Your streak, this week's training days and what's coming.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct ThisWeekView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    private var snapshot: WidgetSnapshot? { entry.snapshot }
    private var streak: WidgetSnapshot.Streak? { snapshot?.streak }
    private var weeks: Int { streak?.weeks ?? 0 }
    private var goal: Int { streak?.goal ?? 0 }

    /// Days done this week (0 once the snapshot's week is over).
    private var doneDays: Int {
        streak?.doneDays(on: entry.date) ?? 0
    }

    private var weeksText: String {
        guard streak != nil else { return "No streak yet" }
        return weeks == 1 ? "1-week streak" : "\(weeks)-week streak"
    }

    /// "2 of 3 days".
    private var daysText: String {
        guard streak != nil else { return entry.snapshot == nil ? "Open George to get started" : "Train to start a streak" }
        return "\(doneDays) of \(goal) days"
    }

    /// "Next: LOWER · Fri": the first coming day still ahead of this entry.
    private var nextLine: String? {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: entry.date)
        if let row = snapshot?.upcoming?.first(where: { calendar.startOfDay(for: $0.day) >= today }) {
            return "Next: \(row.title) · \(WidgetWords.day(row.day, from: entry.date, calendar: calendar))"
        }
        return snapshot?.next.map { "Next: \($0.title)" }
    }

    var body: some View {
        content
            // The one link of the whole widget.
            .widgetURL(AppLink.streak.url)
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryInline:
            Label(streak == nil ? weeksText : "\(doneDays)/\(goal) days · \(weeksText)", systemImage: "flame.fill")
        case .accessoryCircular:
            Gauge(value: Double(min(doneDays, max(1, goal))), in: 0...Double(max(1, goal))) {
                Image(systemName: "flame.fill")
            } currentValueLabel: {
                Text("\(doneDays)")
            }
            .gaugeStyle(.accessoryCircular)
            .widgetAccentable()
            .accessibilityLabel("\(doneDays) of \(goal) training days this week, \(weeksText)")
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 3) {
                Label(weeksText, systemImage: "flame.fill")
                    .font(.headline)
                    .widgetAccentable()
                if let streak {
                    StreakDots(streak: streak, date: entry.date, showsLetters: false, dotSize: 8)
                }
                Text(streak == nil ? daysText : "\(daysText) this week")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .systemMedium:
            VStack(alignment: .leading, spacing: 8) {
                header(heroSize: 28)
                strip
                Spacer(minLength: 0)
                if let nextLine {
                    Text(nextLine)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
            }
        case .systemLarge:
            VStack(alignment: .leading, spacing: 10) {
                header(heroSize: 34)
                strip
                if let totals {
                    Divider()
                    totalsRow(totals)
                }
                Divider()
                comingUp
                Spacer(minLength: 0)
            }
        default:
            small
        }
    }

    /// Flame and weeks as the hero, the dots, "2 of 3 days".
    private var small: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                FlameGlyph(size: 22)
                Text("\(weeks)")
                    .font(.system(size: 44, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            Text("week streak")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            if let streak {
                StreakDots(streak: streak, date: entry.date)
            }
            Text(daysText)
                .font(.caption.weight(.semibold))
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
    }

    private func header(heroSize: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            FlameGlyph(size: heroSize * 0.6)
            Text("\(weeks)")
                .font(.system(size: heroSize, weight: .bold, design: .rounded))
                .monospacedDigit()
            Text(weeks == 1 ? "week" : "weeks")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(daysText)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var strip: some View {
        if let streak {
            WeekStripView(streak: streak, date: entry.date)
        }
    }

    // MARK: Large

    /// This week's totals, only while their week runs.
    private var totals: WidgetSnapshot.WeekTotals? {
        guard let week = snapshot?.week, let streak else { return nil }
        let calendar = Calendar.current
        guard calendar.isDate(week.weekStart, inSameDayAs: streak.weekStart(on: entry.date, calendar: calendar)) else { return nil }
        return week
    }

    private func totalsRow(_ week: WidgetSnapshot.WeekTotals) -> some View {
        HStack(alignment: .top, spacing: 8) {
            WeekFigure(caption: "Workouts", value: "\(week.workouts)", delta: week.workoutsDelta.map { Self.delta($0) })
            WeekFigure(caption: "Sets", value: "\(week.sets)", delta: week.setsDelta.map { Self.delta($0) })
            WeekFigure(caption: "Volume", value: Format.volume(week.volumeKg, unit: week.unit),
                       delta: week.volumeDeltaKg.map { Self.volumeDelta($0, unit: week.unit) })
        }
    }

    @ViewBuilder
    private var comingUp: some View {
        let rows = (snapshot?.upcoming ?? []).filter { Calendar.current.startOfDay(for: $0.day) >= Calendar.current.startOfDay(for: entry.date) }
        VStack(alignment: .leading, spacing: 8) {
            WidgetEyebrow(text: "Coming up")
            if rows.isEmpty {
                Text("Nothing planned yet")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(rows.prefix(3).enumerated()), id: \.offset) { _, row in
                UpcomingRow(row: row, now: entry.date)
            }
        }
    }

    /// "+2" / "−1" / "±0" – words and an arrow, never colour alone.
    private static func delta(_ value: Int) -> WeekFigure.Delta {
        if value > 0 { return WeekFigure.Delta(text: "+\(value)", symbol: "arrow.up", isUp: true) }
        if value < 0 { return WeekFigure.Delta(text: "−\(-value)", symbol: "arrow.down", isUp: false) }
        return WeekFigure.Delta(text: "±0", symbol: "equal", isUp: false)
    }

    private static func volumeDelta(_ kilograms: Double, unit: WeightUnit) -> WeekFigure.Delta {
        let text = Format.volume(abs(kilograms), unit: unit)
        if kilograms >= 0.5 { return WeekFigure.Delta(text: "+\(text)", symbol: "arrow.up", isUp: true) }
        if kilograms <= -0.5 { return WeekFigure.Delta(text: "−\(text)", symbol: "arrow.down", isUp: false) }
        return WeekFigure.Delta(text: "±0", symbol: "equal", isUp: false)
    }
}

/// A week total as the app's figures show it: caption, a large rounded number and the change against
/// last week up to the same day.
struct WeekFigure: View {
    struct Delta {
        var text: String
        var symbol: String
        var isUp: Bool
    }

    let caption: String
    let value: String
    var delta: Delta? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            WidgetEyebrow(text: caption)
            Text(value)
                .font(.system(.title2, design: .rounded, weight: .bold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if let delta {
                Label(delta.text, systemImage: delta.symbol)
                    .labelStyle(.titleAndIcon)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(delta.isUp ? WidgetPalette.good : Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A coming training day: the workout's badge, its name and the day.
struct UpcomingRow: View {
    let row: WidgetSnapshot.Upcoming
    let now: Date

    var body: some View {
        HStack(spacing: 10) {
            KindBadge(symbol: row.symbol, size: 26, tintHex: row.tintHex)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(row.isPlanned ? "Planned" : "On the program")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(WidgetWords.day(row.day, from: now))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Previews

#Preview("Up Next", as: .systemSmall) {
    NextWorkoutWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample(.idle))
    SnapshotEntry(date: .now, snapshot: .sample(.today))
    SnapshotEntry(date: .now, snapshot: .sample(.doneToday))
    SnapshotEntry(date: .now, snapshot: .sample(.live))
}

#Preview("Up Next", as: .systemMedium) {
    NextWorkoutWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample(.idle))
    SnapshotEntry(date: .now, snapshot: .sample(.today))
    SnapshotEntry(date: .now, snapshot: .sample(.doneToday))
    SnapshotEntry(date: .now, snapshot: .sample(.live))
}

#Preview("Up Next", as: .accessoryRectangular) {
    NextWorkoutWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample(.idle))
    SnapshotEntry(date: .now, snapshot: .sample(.today))
    SnapshotEntry(date: .now, snapshot: .sample(.doneToday))
    SnapshotEntry(date: .now, snapshot: .sample(.live))
}

#Preview("This Week", as: .systemSmall) {
    StreakWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample(.idle))
    SnapshotEntry(date: .now, snapshot: .sample(.today))
    SnapshotEntry(date: .now, snapshot: .sample(.doneToday))
    SnapshotEntry(date: .now, snapshot: .sample(.live))
}

#Preview("This Week", as: .systemMedium) {
    StreakWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample(.idle))
    SnapshotEntry(date: .now, snapshot: .sample(.today))
    SnapshotEntry(date: .now, snapshot: .sample(.doneToday))
    SnapshotEntry(date: .now, snapshot: .sample(.live))
}

#Preview("This Week", as: .systemLarge) {
    StreakWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample(.idle))
    SnapshotEntry(date: .now, snapshot: .sample(.today))
    SnapshotEntry(date: .now, snapshot: .sample(.doneToday))
    SnapshotEntry(date: .now, snapshot: .sample(.live))
}

#Preview("This Week", as: .accessoryRectangular) {
    StreakWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample(.idle))
    SnapshotEntry(date: .now, snapshot: .sample(.today))
    SnapshotEntry(date: .now, snapshot: .sample(.doneToday))
    SnapshotEntry(date: .now, snapshot: .sample(.live))
}
