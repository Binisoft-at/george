import SwiftUI
import GeorgeCore

// The one anatomy of a list row (History, Programs, Search, Today, a template's history): a 40-pt
// kind icon in the workout's own colour with a status badge, at most three lines of text (title, a
// meta line, one secondary line) and a short date on the trailing edge of the title.

/// What a row's icon badge says about a workout. A planned one has none.
enum RowBadge: Equatable {
    case none, completed, partial, active, skipped

    init(_ status: SessionStatus) {
        switch status {
        case .completed: self = .completed
        case .partial: self = .partial
        case .active: self = .active
        case .skipped: self = .skipped
        case .planned: self = .none
        }
    }
}

/// The kind's icon in the workout's colour – a finished workout keeps its colour, the badge says it
/// is done – with a 16-pt status badge on its corner.
struct RowIcon: View {
    let kind: WorkoutKind
    var colorHex: String? = nil
    var badge: RowBadge = .none
    var size: CGFloat = 40

    var body: some View {
        KindIcon(kind: kind, colorHex: colorHex, size: size)
            .overlay(alignment: .bottomTrailing) {
                if badge != .none {
                    RowBadgeMark(badge: badge, tint: Color(hex: colorHex ?? kind.colorHex))
                        .offset(x: Space.xxs, y: Space.xxs)
                }
            }
            .accessibilityHidden(true)
    }
}

/// The badge: a small disc on the card's ground, so it reads as cut out of the icon.
private struct RowBadgeMark: View {
    let badge: RowBadge
    let tint: Color

    var body: some View {
        ZStack {
            Circle().fill(Ground.card)
            Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
            switch badge {
            case .completed:
                // Done is the accent everywhere (live, lists, recap).
                Image(systemName: "checkmark")
                    .font(.system(size: 8, weight: .heavy))
                    .foregroundStyle(Tone.accent)
            case .partial:
                // Half a ring: started, not finished.
                ZStack {
                    Circle().stroke(tint.opacity(0.25), lineWidth: 2)
                    Circle()
                        .trim(from: 0, to: 0.5)
                        .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .padding(3.5)
            case .active:
                Image(systemName: "play.fill")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(tint)
            case .skipped:
                Image(systemName: "forward.fill")
                    .font(.system(size: 6, weight: .bold))
                    .foregroundStyle(.secondary)
            case .none:
                EmptyView()
            }
        }
        .frame(width: 16, height: 16)
    }
}

/// A row's text: the title on one line (small marks after it, the date on the trailing edge), the
/// meta line and an optional secondary line – three lines at most.
struct RowLines<Marks: View>: View {
    let title: String
    let meta: String
    var secondary: String? = nil
    var date: String? = nil
    @ViewBuilder var marks: Marks

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xxs) {
                Text(title)
                    .font(.headline)
                    .lineLimit(1)
                marks
                    .font(.caption2.weight(.bold))
                Spacer(minLength: Space.xs)
                if let date {
                    Text(date)
                        .font(.subheadline)
                        .rowSecondaryStyle()
                        .monospacedDigit()
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            if !meta.isEmpty {
                Text(meta)
                    .font(.subheadline)
                    .rowSecondaryStyle()
                    .lineLimit(1)
            }
            if let secondary, !secondary.isEmpty {
                Text(secondary)
                    .font(.footnote)
                    .rowSecondaryStyle()
                    .lineLimit(1)
            }
        }
    }
}

extension View {
    /// Secondary text in a row that can be selected (History, Templates, the library): the
    /// handbook's secondary ink (`Ink.secondary`, 4.5 : 1 and up) on a plain row, the system's
    /// secondary on a selected one – it turns light on the selection's fill, a fixed colour wouldn't.
    func rowSecondaryStyle() -> some View {
        modifier(RowSecondaryStyle())
    }
}

private struct RowSecondaryStyle: ViewModifier {
    @Environment(\.backgroundProminence) private var prominence

    func body(content: Content) -> some View {
        content.foregroundStyle(prominence == .increased
                                ? AnyShapeStyle(HierarchicalShapeStyle.secondary)
                                : AnyShapeStyle(Ink.secondary))
    }
}

extension RowLines where Marks == EmptyView {
    init(title: String, meta: String, secondary: String? = nil, date: String? = nil) {
        self.init(title: title, meta: meta, secondary: secondary, date: date) { EmptyView() }
    }
}

/// The words of a row, kept short so three lines say it all.
enum RowFormat {
    private static let shortWeekdays = ["", "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    private static let longWeekdays = ["", "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    private static let shortMonths = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    private static let longMonths = ["January", "February", "March", "April", "May", "June", "July",
                                     "August", "September", "October", "November", "December"]

    /// "Today", "Yesterday", "Tomorrow", the weekday within a week ("Mon"), else "12 Dec", with the
    /// year when it isn't this one ("12 Dec 25"). `spoken` spells names out for VoiceOver.
    static func date(_ date: Date, calendar: Calendar, now: Date = Date(), spoken: Bool = false) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        switch days {
        case 0: return "Today"
        case -1: return "Yesterday"
        case 1: return "Tomorrow"
        default: break
        }
        if abs(days) < 7 {
            let weekday = calendar.component(.weekday, from: date)
            return (spoken ? longWeekdays : shortWeekdays)[min(7, max(1, weekday))]
        }
        let day = calendar.component(.day, from: date)
        let month = (spoken ? longMonths : shortMonths)[min(12, max(1, calendar.component(.month, from: date))) - 1]
        let year = calendar.component(.year, from: date)
        guard year != calendar.component(.year, from: now) else { return "\(day) \(month)" }
        return spoken ? "\(day) \(month) \(year)" : "\(day) \(month) \(String(format: "%02d", year % 100))"
    }

    /// Weekdays (1 = Sunday) as "Mon Thu".
    static func weekdays(_ days: [Int]) -> String {
        days.filter { (1...7).contains($0) }.map { shortWeekdays[$0] }.joined(separator: " ")
    }

    /// Lifted weight in a row: "850 kg", "4.2 t", "9.3k lb".
    static func volume(_ kg: Double, unit: WeightUnit) -> String {
        let value = unit.fromKilograms(kg)
        // Int(_:) traps on NaN and infinity (bad stored data): such a total reads as nothing lifted.
        guard value.isFinite else { return "0 \(unit.rawValue)" }
        guard value >= 1000 else { return "\(Int(value.rounded())) \(unit.rawValue)" }
        let thousands = Format.number((value / 100).rounded() / 10)
        return unit == .kg ? "\(thousands) t" : "\(thousands)k \(unit.rawValue)"
    }

    static func count(_ n: Int, _ noun: String) -> String {
        n == 1 ? "1 \(noun)" : "\(n) \(noun)s"
    }

    /// The parts that have something, joined with " · ".
    static func join(_ parts: [String?]) -> String {
        parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    static func nonEmpty(_ text: String?) -> String? {
        guard let text, !text.isEmpty else { return nil }
        return text
    }

    /// One VoiceOver label from the row's parts, in reading order.
    static func spoken(_ parts: [String?]) -> String {
        parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}
