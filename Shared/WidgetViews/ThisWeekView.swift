#if os(iOS)
import GeorgeCore
import SwiftUI
import WidgetKit

/// This Week: the streak, the week strip and what's coming.
struct ThisWeekView: View {
    /// Nil until the app has written its first snapshot.
    let snapshot: WidgetSnapshot?
    /// The timeline entry's date: today and the week's count follow it.
    let date: Date
    let family: WidgetFamily

    private var streak: WidgetSnapshot.Streak? { snapshot?.streak }
    private var weeks: Int { streak?.weeks ?? 0 }
    private var goal: Int { streak?.goal ?? 0 }

    /// Days done this week (0 once the snapshot's week is over).
    private var doneDays: Int {
        streak?.doneDays(on: date) ?? 0
    }

    private var weeksText: String {
        guard streak != nil else { return "No streak yet" }
        return weeks == 1 ? "1-week streak" : "\(weeks)-week streak"
    }

    /// "2 of 3 days".
    private var daysText: String {
        guard streak != nil else { return snapshot == nil ? "Open George to get started" : "Train to start a streak" }
        return "\(doneDays) of \(goal) days"
    }

    /// "Next: LOWER · Fri": the first coming day still ahead of this entry.
    private var nextLine: String? {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: date)
        if let row = snapshot?.upcoming?.first(where: { calendar.startOfDay(for: $0.day) >= today }) {
            return "Next: \(row.title) · \(WidgetWords.day(row.day, from: date, calendar: calendar))"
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
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .widgetAccentable()
                if let streak {
                    StreakDots(streak: streak, date: date, showsLetters: false, dotSize: 8)
                }
                Text(streak == nil ? daysText : "\(daysText) this week")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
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
                        .minimumScaleFactor(0.8)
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
                StreakDots(streak: streak, date: date)
            }
            Text(daysText)
                .font(.caption.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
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
                .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var strip: some View {
        if let streak {
            WeekStripView(streak: streak, date: date)
        }
    }

    // MARK: Large

    /// This week's totals, only while their week runs.
    private var totals: WidgetSnapshot.WeekTotals? {
        guard let week = snapshot?.week, let streak else { return nil }
        let calendar = Calendar.current
        guard calendar.isDate(week.weekStart, inSameDayAs: streak.weekStart(on: date, calendar: calendar)) else { return nil }
        return week
    }

    private func totalsRow(_ week: WidgetSnapshot.WeekTotals) -> some View {
        HStack(alignment: .top, spacing: 8) {
            WeekFigure(caption: "Workouts", value: "\(week.workouts)", delta: week.workoutsDelta.map { Self.delta($0) })
            WeekFigure(caption: "Sets", value: "\(week.sets)", delta: week.setsDelta.map { Self.delta($0) })
            WeekFigure(caption: "Volume", value: Self.volumeText(week.volumeKg, unit: week.unit),
                       delta: week.volumeDeltaKg.map { Self.volumeDelta($0, unit: week.unit) })
        }
    }

    @ViewBuilder
    private var comingUp: some View {
        let calendar = Calendar.current
        let rows = (snapshot?.upcoming ?? []).filter { calendar.startOfDay(for: $0.day) >= calendar.startOfDay(for: date) }
        VStack(alignment: .leading, spacing: 8) {
            WidgetEyebrow(text: "Coming up")
            if rows.isEmpty {
                Text("Nothing planned yet")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            ForEach(Array(rows.prefix(3).enumerated()), id: \.offset) { _, row in
                UpcomingRow(row: row, now: date)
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
        let text = volumeText(abs(kilograms), unit: unit)
        if kilograms >= 0.5 { return WeekFigure.Delta(text: "+\(text)", symbol: "arrow.up", isUp: true) }
        if kilograms <= -0.5 { return WeekFigure.Delta(text: "−\(text)", symbol: "arrow.down", isUp: false) }
        return WeekFigure.Delta(text: "±0", symbol: "equal", isUp: false)
    }

    /// "850 kg", "3.2 t", "9.3k lb" – the volume as the app's lists write it (`RowFormat.volume`).
    private static func volumeText(_ kilograms: Double, unit: WeightUnit) -> String {
        let value = unit.fromKilograms(kilograms)
        // Int(_:) traps on NaN and infinity (bad stored data): such a total reads as nothing lifted.
        guard value.isFinite else { return "0 \(unit.rawValue)" }
        guard value >= 1000 else { return "\(Int(value.rounded())) \(unit.rawValue)" }
        let thousands = Format.number((value / 100).rounded() / 10)
        return unit == .kg ? "\(thousands) t" : "\(thousands)k \(unit.rawValue)"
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
            WidgetKindBadge(symbol: row.symbol, size: 26, tintHex: row.tintHex)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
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
#endif
