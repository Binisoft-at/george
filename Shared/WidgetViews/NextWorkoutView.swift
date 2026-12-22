#if os(iOS)
import AppIntents
import GeorgeCore
import SwiftUI
import WidgetKit

/// Up Next: the running workout, today's done one, a rest day (no Start), or the next with a one-tap
/// Start.
struct NextWorkoutView: View {
    /// False in StandBy and CarPlay: no container, so the title grows.
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    /// George shows only in full colour: a tinted or clear Home Screen and StandBy would recolour him.
    @Environment(\.widgetRenderingMode) private var renderingMode
    /// Nil until the app has written its first snapshot.
    let snapshot: WidgetSnapshot?
    /// The timeline entry's date: "today" and the done state follow it.
    let date: Date
    let family: WidgetFamily

    private var showing: WidgetSnapshot.Showing { snapshot?.showing(on: date) ?? .empty }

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
        var isRest = false
    }

    private var face: Face {
        switch showing {
        case .live(let live):
            return Face(symbol: live.symbol, tintHex: live.tintHex, eyebrow: GlanceCopy.inProgress, title: live.title,
                        facts: live.progress ?? "Tap to continue")
        case .done(let done):
            return Face(symbol: done.symbol, tintHex: done.tintHex, eyebrow: GlanceCopy.doneToday, title: done.title,
                        facts: done.facts, note: done.nextLine(from: date), isDone: true)
        case .rest(let rest, let next):
            // As Today's hero: why it's a rest day, and what comes next – no Start.
            return Face(symbol: "moon.zzz.fill", tintHex: nil, eyebrow: "Today", title: "Rest day",
                        facts: rest.reason, note: next.map { "Next: \($0.title)" }, isRest: true)
        case .next(let next):
            let caption = next.caption(on: date, updatedAt: snapshot?.updatedAt ?? date)
            return Face(symbol: next.symbol, tintHex: next.tintHex, eyebrow: caption == "Up next" ? GlanceCopy.upNext : caption,
                        title: next.title, facts: next.facts)
        case .empty:
            return Face(symbol: "figure.strengthtraining.traditional", tintHex: nil, eyebrow: GlanceCopy.upNext,
                        title: snapshot == nil ? "Get started" : "Nothing planned",
                        facts: snapshot == nil ? "Open George to set up" : "Pick a program or start a free workout.")
        }
    }

    /// Two lines for the empty state's invitation and a rest day's reason (there's no Start below
    /// them); one line elsewhere.
    private var factsLineLimit: Int {
        switch showing {
        case .empty, .rest: return 2
        case .live, .done, .next: return 1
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
                    .lineLimit(factsLineLimit)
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
            case .done, .rest, .empty: EmptyView()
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
                        .lineLimit(factsLineLimit)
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
                case .live: Link(destination: AppLink.live.url) { OpenWorkoutLabel() }
                case .done, .rest, .empty: EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            side
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// The badge and the eyebrow. On a done day and a rest day George stands in for the badge – the
    /// only places the widgets show him (never on the Lock Screen or in the Live Activity) – or a
    /// check (done) or the moon (rest) where he'd be recoloured or the owner chose Quiet. The words
    /// say "done" or "rest day" either way.
    private var lead: some View {
        HStack(spacing: 8) {
            if face.isDone || face.isRest, renderingMode == .fullColor, snapshot?.buddyQuiet != true {
                // The approved tile as it is: never mirrored, recoloured or animated; decorative.
                Image("GeorgeBuddy")
                    .resizable()
                    .scaledToFit()
                    .frame(height: 30)
                    .accessibilityHidden(true)
            } else if face.isDone {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(WidgetStyle.accent)
                    .widgetAccentable()
                    .accessibilityHidden(true)
            } else if face.isRest {
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(WidgetStyle.rest)
                    .widgetAccentable()
                    .accessibilityHidden(true)
            } else {
                WidgetKindBadge(symbol: face.symbol, size: 28, tintHex: face.tintHex, family: family)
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
                            // A long name shrinks a little instead of ending in "…".
                            .minimumScaleFactor(0.75)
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
                    // No larger than the title: the workout's name stays the hero.
                    Text("\(done) of \(total)")
                        .font(.system(.title3, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    ProgressView(value: Double(min(done, total)), total: Double(total))
                        .tint(WidgetStyle.kind(hex: live.tintHex))
                }
            } else {
                week
            }
        case .done, .rest, .empty:
            week
        }
    }

    /// This week's days and count (or nothing before the first snapshot).
    @ViewBuilder
    private var week: some View {
        if let streak = snapshot?.streak {
            VStack(alignment: .leading, spacing: 6) {
                WidgetEyebrow(text: "This week")
                StreakDots(streak: streak, date: date, dotSize: 11)
                Text("\(streak.doneDays(on: date)) of \(streak.goal) days")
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
                .minimumScaleFactor(0.8)
                .widgetAccentable()
            Text(face.title)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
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
        case .rest(let rest, _): return rest.reason
        case .live: return face.facts
        // One short line here: the Home Screen's two-line invitation wouldn't fit.
        case .empty: return snapshot == nil ? face.facts : "Pick a program in George"
        }
    }

    /// "UPPER today · 2/3 days".
    private var inlineText: String {
        let lead: String
        switch showing {
        case .live(let live): lead = "\(live.title) in progress"
        case .done(let done): lead = "\(done.title) done"
        case .rest: lead = "Rest day"
        case .next(let next):
            let caption = next.caption(on: date, updatedAt: snapshot?.updatedAt ?? date)
            switch caption {
            case "Today": lead = "\(next.title) today"
            case "Up next": lead = "Next: \(next.title)"
            default: lead = "\(next.title) · \(caption)"
            }
        case .empty: lead = "No workout planned"
        }
        guard let streak = snapshot?.streak else { return lead }
        return "\(lead) · \(streak.doneDays(on: date))/\(streak.goal) days"
    }
}
#endif
