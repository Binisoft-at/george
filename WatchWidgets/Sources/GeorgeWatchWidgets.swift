import AppIntents
import GeorgeCore
import RelevanceKit
import SwiftUI
import WidgetKit

/// The watch-face complications (and Smart Stack cards): George – the running countdown (rest, hold
/// or cardio phase) and the due set during a workout, otherwise the next workout – and This Week –
/// the training days and the streak. Both read what the watch app writes (ComplicationBridge), as
/// does the Start Workout control (GeorgeWatchControls.swift).
@main
struct GeorgeWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        GeorgeComplication()
        GeorgeWeekComplication()
        WatchStartControl()
    }
}

/// The complications' colours. WidgetPalette is iOS-only; these are its dark values (the watch is
/// always dark), the same as the watch app's `Color.rest` / `.work` / `.attention`. One meaning each:
/// teal is a rest, green a running hold or phase, amber paused (the attention token), the flame the
/// streak; the workout's own colour is its identity. George himself never appears here.
enum ComplicationPalette {
    static let rest = rgb(0x4FD1C5)
    static let work = rgb(0x4CD964)
    static let paused = rgb(0xF1CD79)
    static let flame = rgb(0xFF6A1A)
    /// George's grey when there's no workout colour.
    static let neutral = rgb(0x8E8E93)

    /// A workout's colour ("#RRGGBB"), or the neutral grey.
    static func tint(hex: String?) -> Color {
        guard var text = hex?.trimmingCharacters(in: .whitespacesAndNewlines) else { return neutral }
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return neutral }
        return rgb(value)
    }

    /// The countdown's colour: teal for a rest, green for a hold or phase.
    static func countdown(_ kind: LiveGlance.Countdown.Kind) -> Color {
        kind == .rest ? rest : work
    }

    private static func rgb(_ value: UInt32) -> Color {
        Color(.sRGB, red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
              blue: Double(value & 0xFF) / 255, opacity: 1)
    }
}

struct ComplicationEntry: TimelineEntry {
    let date: Date
    let data: ComplicationData?

    /// The countdown still running at this entry's date: a rest, a hold or a cardio phase.
    var countdown: (range: ClosedRange<Date>, kind: LiveGlance.Countdown.Kind)? {
        guard let live = data?.live, !live.isPaused else { return nil }
        if let end = live.countdownEnd {
            guard end > date else { return nil }
            let kind = live.countdownKind.flatMap(LiveGlance.Countdown.Kind.init(rawValue:)) ?? .rest
            return (min(live.countdownStart ?? end, end)...end, kind)
        }
        // Written before countdowns had a kind: only rests counted down.
        guard let interval = live.restInterval, interval.upperBound > date else { return nil }
        return (interval, .rest)
    }

    /// The running workout's colour, else the next workout's.
    var tint: Color {
        ComplicationPalette.tint(hex: data?.live?.tintHex ?? data?.next?.tintHex)
    }
}

struct ComplicationProvider: TimelineProvider {
    /// False for This Week: no countdown entries and no Smart Stack window of its own (George's
    /// complication has them).
    var followsWorkout = true

    func placeholder(in context: Context) -> ComplicationEntry {
        ComplicationEntry(date: Date(), data: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (ComplicationEntry) -> Void) {
        let data: ComplicationData = context.isPreview ? .placeholder : (ComplicationBridge.read() ?? .placeholder)
        completion(ComplicationEntry(date: Date(), data: data))
    }

    /// Now, the moment the countdown ends (a rest is over: the set is due), and midnight (a new day
    /// for the plan and the week). The watch app reloads the timeline whenever the workout changes.
    func getTimeline(in context: Context, completion: @escaping (Timeline<ComplicationEntry>) -> Void) {
        let now = Date()
        let data = ComplicationBridge.read()
        var entries = [ComplicationEntry(date: now, data: data)]
        if followsWorkout, let live = data?.live, !live.isPaused, let end = live.countdownEnd ?? live.restEndsAt, end > now {
            entries.append(ComplicationEntry(date: end, data: data))
        }
        let calendar = Calendar.current
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
           tomorrow > (entries.last?.date ?? now) {
            entries.append(ComplicationEntry(date: tomorrow, data: data))
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    /// When the Smart Stack should show George: a running workout, and today's workout around the
    /// time the owner trains (GeorgeCore `WidgetRelevanceRule`). Time only – no location clues.
    func relevance() async -> WidgetRelevance<Void> {
        guard followsWorkout, let data = ComplicationBridge.read() else { return WidgetRelevance<Void>([]) }
        let now = Date()
        let calendar = Calendar.current
        let plannedToday = data.isPlannedToday(on: now, calendar: calendar)
        let windows = WidgetRelevanceRule.windows(
            now: now, isLive: data.live != nil, plannedToday: plannedToday,
            hasSuggestion: data.next != nil && !plannedToday,
            doneTodayAt: data.trainedToday(on: now, calendar: calendar) ? now : nil,
            trainingMinutes: data.trainingMinutes, calendar: calendar
        )
        let attributes: [WidgetRelevanceAttribute<Void>] = windows.map { window in
            // A running workout and a planned one ask for attention; a suggestion only informs.
            let kind: RelevantContext.DateKind = window.kind == .informational ? .informational : .scheduled
            return WidgetRelevanceAttribute<Void>(context: .date(interval: window.interval, kind: kind))
        }
        return WidgetRelevance<Void>(attributes)
    }
}

// MARK: - George

struct GeorgeComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: ComplicationBridge.kind, provider: ComplicationProvider()) { entry in
            ComplicationView(entry: entry)
                // The watch app opens live mode or Home (it reads AppLink).
                .widgetURL(entry.data?.live != nil ? AppLink.live.url : AppLink.today.url)
                // The workout's colour in the Smart Stack; watch faces remove it.
                .containerBackground(for: .widget) {
                    LinearGradient(colors: [entry.tint.opacity(0.45), .black], startPoint: .top, endPoint: .bottom)
                }
        }
        .configurationDisplayName("George")
        .description("Your rest, hold and phase countdowns during a workout, otherwise your next workout.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

struct ComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ComplicationEntry

    private var live: ComplicationData.Live? { entry.data?.live }
    private var next: ComplicationData.Next? { entry.data?.next }
    private var countdown: (range: ClosedRange<Date>, kind: LiveGlance.Countdown.Kind)? { entry.countdown }

    private var symbol: String {
        live?.symbol ?? next?.symbol ?? "figure.strengthtraining.traditional"
    }

    /// What's due in a running workout ("Squat"), else its title.
    private var liveLine: String {
        guard let live else { return "" }
        return live.exercise.isEmpty ? live.title : live.exercise
    }

    /// The live state in one word or two: "REST", "HOLD", "HARD 2/4", "PAUSED", "NOW · SET 2 OF 4".
    private var liveEyebrow: String {
        guard let live else { return "" }
        if live.isPaused { return GlanceCopy.paused }
        if let countdown {
            if let eyebrow = live.eyebrow, !eyebrow.isEmpty { return eyebrow }
            switch countdown.kind {
            case .rest: return GlanceCopy.rest
            case .hold: return GlanceCopy.hold
            case .phase: return live.caption?.uppercased() ?? GlanceCopy.hold
            }
        }
        // At the countdown's end: a rest is over and the set is due.
        if live.countdownKind == LiveGlance.Countdown.Kind.rest.rawValue || (live.countdownKind == nil && live.restEndsAt != nil) {
            return GlanceCopy.now(set: live.setNumber ?? 0, of: live.setCount ?? 0)
        }
        return live.eyebrow ?? (live.exercise.isEmpty ? GlanceCopy.allSetsDone : GlanceCopy.inProgress)
    }

    /// Teal for a rest, green for a hold or phase, amber paused, else the workout's colour.
    private var liveColor: Color {
        if live?.isPaused == true { return ComplicationPalette.paused }
        if let countdown { return ComplicationPalette.countdown(countdown.kind) }
        return entry.tint
    }

    /// "8 × 60 kg · 2/4", else the sets done.
    private var liveDetail: String {
        guard let live else { return "" }
        if let line = live.setLine, !line.isEmpty { return line }
        return "\(live.completedSets) of \(live.totalSets) sets"
    }

    private var nextEyebrow: String {
        guard let next, let data = entry.data else { return "GEORGE" }
        return next.eyebrow(on: entry.date, updatedAt: data.updatedAt)
    }

    /// "2 of 3 days · 3-wk streak" (nil without a weekly goal).
    private var weekLine: String? {
        guard let data = entry.data, data.goal > 0 else { return nil }
        let days = "\(data.doneDays(on: entry.date)) of \(data.goal) days"
        return data.streakWeeks > 0 ? "\(days) · \(data.streakWeeks)-wk streak" : days
    }

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .accessoryCorner: corner
        default: inline
        }
    }

    // MARK: Circular

    @ViewBuilder private var circular: some View {
        if let countdown {
            ProgressView(timerInterval: countdown.range, countsDown: true) {
                Image(systemName: Self.countdownSymbol(countdown.kind))
            } currentValueLabel: {
                VStack(spacing: 0) {
                    Image(systemName: Self.countdownSymbol(countdown.kind))
                        .font(.system(size: 10, weight: .bold))
                    Text(timerInterval: countdown.range, countsDown: true)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                        .minimumScaleFactor(0.6)
                }
            }
            .progressViewStyle(.circular)
            .tint(liveColor)
            .widgetAccentable()
        } else if let live {
            Gauge(value: Double(live.completedSets), in: 0...Double(max(1, live.totalSets))) {
                Image(systemName: symbol)
            } currentValueLabel: {
                Image(systemName: live.isPaused ? "pause.fill" : symbol)
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(liveColor)
            .widgetAccentable()
        } else {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 1) {
                    Image(systemName: symbol)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(entry.tint)
                        .widgetAccentable()
                    if let next {
                        Text(next.dayLabel(on: entry.date))
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
            }
        }
    }

    // MARK: Rectangular

    @ViewBuilder private var rectangular: some View {
        if let live {
            VStack(alignment: .leading, spacing: 0) {
                Text(liveEyebrow)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(liveColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .widgetAccentable()
                if let countdown {
                    Text(timerInterval: countdown.range, countsDown: true)
                        .font(.system(.title3, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(liveColor)
                        .lineLimit(1)
                } else {
                    Text(live.exercise.isEmpty ? live.title : live.exercise)
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Text(liveDetail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Text(nextEyebrow)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(entry.tint)
                    .lineLimit(1)
                    .widgetAccentable()
                Text(next?.title ?? "Open George on your iPhone")
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let weekLine {
                    Text(weekLine)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else if let detail = next?.detail, !detail.isEmpty, next?.plannedDay == nil {
                    // A planned session's "Planned today" would go stale after midnight; the eyebrow says it.
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: Inline and corner

    @ViewBuilder private var inline: some View {
        if let countdown {
            Label {
                Text(timerInterval: countdown.range, countsDown: true)
            } icon: {
                Image(systemName: Self.countdownSymbol(countdown.kind))
            }
        } else if let live {
            Label(live.isPaused ? "Paused" : liveLine, systemImage: live.isPaused ? "pause.fill" : symbol)
        } else {
            Label(next?.title ?? "George", systemImage: symbol)
        }
    }

    @ViewBuilder private var corner: some View {
        if let countdown {
            Image(systemName: Self.countdownSymbol(countdown.kind))
                .font(.title3)
                .foregroundStyle(liveColor)
                .widgetAccentable()
                .widgetLabel {
                    Text(timerInterval: countdown.range, countsDown: true)
                        .monospacedDigit()
                        .foregroundStyle(liveColor)
                }
        } else if let live {
            Image(systemName: live.isPaused ? "pause.fill" : symbol)
                .font(.title3)
                .foregroundStyle(liveColor)
                .widgetAccentable()
                .widgetLabel {
                    Text(liveLine)
                }
        } else {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(entry.tint)
                .widgetAccentable()
                .widgetLabel {
                    Text(next?.title ?? "George")
                }
        }
    }

    /// The countdown's symbol: a timer for a rest, a stopwatch for a hold, a runner for a phase.
    static func countdownSymbol(_ kind: LiveGlance.Countdown.Kind) -> String {
        switch kind {
        case .rest: return "timer"
        case .hold: return "stopwatch"
        case .phase: return "figure.run"
        }
    }
}

// MARK: - This Week

struct GeorgeWeekComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: ComplicationBridge.weekKind, provider: ComplicationProvider(followsWorkout: false)) { entry in
            WeekComplicationView(entry: entry)
                .widgetURL(AppLink.streak.url)
                .containerBackground(for: .widget) {
                    LinearGradient(colors: [ComplicationPalette.flame.opacity(0.45), .black], startPoint: .top, endPoint: .bottom)
                }
        }
        .configurationDisplayName("This Week")
        .description("Training days this week and your streak.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

struct WeekComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ComplicationEntry

    private var weeks: Int { entry.data?.streakWeeks ?? 0 }
    private var goal: Int { entry.data?.goal ?? 0 }
    private var done: Int { entry.data?.doneDays(on: entry.date) ?? 0 }
    /// The gauge's top: the goal, at least 1 (no goal set yet).
    private var gaugeTop: Double { Double(max(1, goal)) }
    private var gaugeValue: Double { min(Double(done), gaugeTop) }
    private var streakTitle: String { weeks == 1 ? "1-week streak" : "\(weeks)-week streak" }
    /// "2 of 3 days"; without a weekly goal (nothing from the phone yet) just the days, never "of 0".
    private var daysLine: String { goal > 0 ? "\(done) of \(goal) days" : (done == 1 ? "1 day" : "\(done) days") }
    /// "3 wk streak · 2/3".
    private var inlineText: String { goal > 0 ? "\(weeks) wk streak · \(done)/\(goal)" : "\(weeks) wk streak" }

    var body: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .accessoryCorner: corner
        default: inline
        }
    }

    private var circular: some View {
        Gauge(value: gaugeValue, in: 0...gaugeTop) {
            Image(systemName: "flame.fill")
        } currentValueLabel: {
            VStack(spacing: -1) {
                Image(systemName: "flame.fill")
                    .font(.system(size: 11, weight: .semibold))
                Text("\(weeks)")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
            }
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(ComplicationPalette.flame)
        .widgetAccentable()
        .accessibilityLabel("\(weeks)-week streak, \(daysLine) this week")
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 3) {
            Label {
                Text(streakTitle)
            } icon: {
                Image(systemName: "flame.fill")
                    .foregroundStyle(ComplicationPalette.flame)
            }
            .font(.headline)
            .lineLimit(1)
            .widgetAccentable()
            if let dots = entry.data?.dots(on: entry.date) {
                WeekDots(dots: dots, today: entry.data?.dayIndex(of: entry.date))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(daysLine) this week")
            }
            Text(daysLine)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var corner: some View {
        Image(systemName: "flame.fill")
            .font(.title3)
            .foregroundStyle(ComplicationPalette.flame)
            .widgetAccentable()
            .widgetLabel {
                Gauge(value: gaugeValue, in: 0...gaugeTop) {
                    Text("Days")
                } currentValueLabel: {
                    Text("\(done)")
                } minimumValueLabel: {
                    Text("0")
                } maximumValueLabel: {
                    Text("\(Int(gaugeTop))")
                }
                .tint(ComplicationPalette.flame)
            }
    }

    private var inline: some View {
        Label(inlineText, systemImage: "flame.fill")
    }
}

/// The week as seven dots: trained filled in the flame's orange, today ringed.
private struct WeekDots: View {
    let dots: [Bool]
    let today: Int?

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<7, id: \.self) { index in
                let trained = index < dots.count && dots[index]
                Circle()
                    .fill(trained ? ComplicationPalette.flame : Color.white.opacity(0.25))
                    .frame(width: 9, height: 9)
                    .overlay {
                        if today == index {
                            Circle()
                                .strokeBorder(Color.white, lineWidth: 1.5)
                                .padding(-3)
                        }
                    }
                    .widgetAccentable(trained)
            }
        }
        .padding(.leading, 3)
    }
}

// MARK: - Previews

extension ComplicationData {
    /// 90 s of rest, 30 s gone.
    static var previewRest: ComplicationData {
        let now = Date()
        var data = previewLive(exercise: "Bench Press", setLine: "8 × 60 kg · 3/4", eyebrow: GlanceCopy.rest)
        data.live?.restStartedAt = now.addingTimeInterval(-30)
        data.live?.restEndsAt = now.addingTimeInterval(60)
        data.live?.countdownStart = now.addingTimeInterval(-30)
        data.live?.countdownEnd = now.addingTimeInterval(60)
        data.live?.countdownKind = LiveGlance.Countdown.Kind.rest.rawValue
        return data
    }

    /// A 30 s plank, 10 s gone.
    static var previewHold: ComplicationData {
        let now = Date()
        var data = previewLive(exercise: "Plank", setLine: "30 s · 1/3", eyebrow: GlanceCopy.hold)
        data.live?.countdownStart = now.addingTimeInterval(-10)
        data.live?.countdownEnd = now.addingTimeInterval(20)
        data.live?.countdownKind = LiveGlance.Countdown.Kind.hold.rawValue
        return data
    }

    /// Set 2 of 4 is due.
    static var previewWorking: ComplicationData {
        previewLive(exercise: "Bench Press", setLine: "8 × 60 kg · 2/4", eyebrow: GlanceCopy.now(set: 2, of: 4))
    }

    /// Today's planned workout.
    static var previewNext: ComplicationData {
        var data = ComplicationData.placeholder
        data.next?.isToday = true
        data.next?.plannedDay = Calendar.current.startOfDay(for: Date())
        data.weekStart = Calendar.current.date(byAdding: .day, value: -2, to: Calendar.current.startOfDay(for: Date()))
        return data
    }

    private static func previewLive(exercise: String, setLine: String, eyebrow: String) -> ComplicationData {
        var data = ComplicationData.placeholder
        data.live = Live(title: "Upper", exercise: exercise, symbol: WorkoutKind.gym.symbol, completedSets: 5, totalSets: 17,
                         restStartedAt: nil, restEndsAt: nil, isPaused: false, setLine: setLine, setNumber: 2, setCount: 4,
                         eyebrow: eyebrow, tintHex: WorkoutKind.gym.colorHex)
        return data
    }
}

#Preview("Rectangular", as: .accessoryRectangular) {
    GeorgeComplication()
} timeline: {
    ComplicationEntry(date: .now, data: .previewRest)
    ComplicationEntry(date: .now, data: .previewHold)
    ComplicationEntry(date: .now, data: .previewWorking)
    ComplicationEntry(date: .now, data: .previewNext)
}

#Preview("Circular", as: .accessoryCircular) {
    GeorgeComplication()
} timeline: {
    ComplicationEntry(date: .now, data: .previewRest)
    ComplicationEntry(date: .now, data: .previewHold)
    ComplicationEntry(date: .now, data: .previewWorking)
    ComplicationEntry(date: .now, data: .previewNext)
}

#Preview("This Week", as: .accessoryRectangular) {
    GeorgeWeekComplication()
} timeline: {
    ComplicationEntry(date: .now, data: .previewNext)
}
