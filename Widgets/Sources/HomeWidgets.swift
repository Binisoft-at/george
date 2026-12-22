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
            NextWorkoutEntryView(entry: entry)
                .containerBackground(for: .widget) { WidgetStyle.ground }
        }
        .configurationDisplayName("Up Next")
        .description("Your next workout with a one-tap Start, today's done workout, or the one running.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

/// Hands the family to the shared view (Shared/WidgetViews), which the app's gallery draws too.
struct NextWorkoutEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        NextWorkoutView(snapshot: entry.snapshot, date: entry.date, family: family)
    }
}

// MARK: - This Week

/// This Week: the streak, the week strip and what's coming. Keeps the kind "Streak", so widgets placed
/// before stay.
struct StreakWidget: Widget {
    static let kind = WidgetKinds.streak

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: SnapshotProvider()) { entry in
            ThisWeekEntryView(entry: entry)
                .containerBackground(for: .widget) { WidgetStyle.ground }
        }
        .configurationDisplayName("This Week")
        .description("Your streak, this week's training days and what's coming.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct ThisWeekEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        ThisWeekView(snapshot: entry.snapshot, date: entry.date, family: family)
    }
}

// MARK: - Previews

// Every family of both widgets, each with the four sample states (idle, today, done today, live).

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

#Preview("Up Next", as: .accessoryInline) {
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

#Preview("This Week", as: .accessoryCircular) {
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

#Preview("This Week", as: .accessoryInline) {
    StreakWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample(.idle))
    SnapshotEntry(date: .now, snapshot: .sample(.today))
    SnapshotEntry(date: .now, snapshot: .sample(.doneToday))
    SnapshotEntry(date: .now, snapshot: .sample(.live))
}
