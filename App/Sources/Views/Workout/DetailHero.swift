import SwiftUI
import BinisoftKit
import GeorgeCore

/// The first row of a template's or a workout's page: what it is, readable in a second. Eyebrow
/// (kind and program), the name, its focus, three figures side by side, one fact line and – for a
/// template – the usual days. Read-only: a template opens its details from the title, a finished
/// workout changes only after Edit. Put it in a `Section` of its own; it brings its own row styling.
struct DetailHero: View {
    /// One figure of the spec row ("18 sets", "~55 min").
    struct Figure: Hashable {
        var caption: String
        var value: String
        var unit: String?

        init(caption: String, value: String, unit: String? = nil) {
            self.caption = caption
            self.value = value
            self.unit = unit
        }
    }

    let title: String
    var eyebrow: String?
    var focus: String?
    var figures: [Figure]
    var factLine: String?
    /// The workout's (or template's) own colour: identity, never an action.
    let tint: Color
    var symbol: String?
    /// Calendar weekdays (1 = Sunday … 7 = Saturday) shown as read-only chips; nil or empty hides them.
    var weekdays: Set<Int>?
    /// Set: the title is a button (a template's details sheet).
    var onTitleTap: (() -> Void)?

    @Environment(\.dynamicTypeSize) private var typeSize

    init(title: String, eyebrow: String? = nil, focus: String? = nil, figures: [Figure] = [], factLine: String? = nil,
         tint: Color, symbol: String? = nil, weekdays: Set<Int>? = nil, onTitleTap: (() -> Void)? = nil) {
        self.title = title
        self.eyebrow = eyebrow
        self.focus = focus
        self.figures = figures
        self.factLine = factLine
        self.tint = tint
        self.symbol = symbol
        self.weekdays = weekdays
        self.onTitleTap = onTitleTap
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                if let eyebrow, !eyebrow.isEmpty {
                    // The kind's colour lives in its small symbol only: the card itself stays plain.
                    HStack(spacing: 5) {
                        if let symbol {
                            Image(systemName: symbol)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(tint)
                                .accessibilityHidden(true)
                        }
                        Eyebrow(text: eyebrow)
                    }
                }
                titleView
                if let focus, !focus.isEmpty {
                    Text(focus)
                        .font(.subheadline)
                        .foregroundStyle(Ink.secondary)
                        .lineLimit(2)
                }
            }
            if !figures.isEmpty {
                figureRow
            }
            if let factLine, !factLine.isEmpty {
                Text(factLine)
                    .font(.fact)
                    .foregroundStyle(Ink.secondary)
                    .monospacedDigit()
                    .lineLimit(2)
            }
            if let weekdays, !weekdays.isEmpty {
                WeekdayChips(days: weekdays)
            }
        }
        .padding(Space.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .heroSurface(tint: tint, symbol: symbol)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets())
    }

    @ViewBuilder
    private var titleView: some View {
        let text = Text(title)
            .font(.heroTitle)
            .foregroundStyle(Ink.primary)
            .lineLimit(2)
            .multilineTextAlignment(.leading)
        if let onTitleTap {
            Button(action: onTitleTap) {
                text
                    // A one-line title still gets a 44-pt target.
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(.isHeader)
            .accessibilityHint("Edits the name, focus, kind and usual days")
        } else {
            text.accessibilityAddTraits(.isHeader)
        }
    }

    /// Three figures split by hairlines; stacked at accessibility sizes, where three don't fit a row.
    @ViewBuilder
    private var figureRow: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(figures, id: \.self) { figure in
                    StatFigure(caption: figure.caption, value: figure.value, unit: figure.unit, size: .tile)
                }
            }
        } else {
            HStack(alignment: .top, spacing: Space.s) {
                ForEach(Array(figures.enumerated()), id: \.offset) { index, figure in
                    if index > 0 {
                        Divider()
                    }
                    StatFigure(caption: figure.caption, value: figure.value, unit: figure.unit, size: .tile)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            // The rules take the figures' height, not the row's.
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A template's usual days as seven small read-only chips, Monday first like `WeekdayPicker`:
/// chosen days inverted (`Tone.selected`), the others quiet.
private struct WeekdayChips: View {
    let days: Set<Int>
    private let order = [2, 3, 4, 5, 6, 7, 1]
    private let letters = ["", "S", "M", "T", "W", "T", "F", "S"]
    @ScaledMetric(relativeTo: .caption2) private var size: CGFloat = 24

    var body: some View {
        // Capped, so seven chips still fit the card at the largest text sizes.
        let side = min(size, 36)
        // Read-only: named, so the chips read as the usual days rather than a picker. Beside the
        // chips while they fit the card; above them at large text sizes, never cut to "U…".
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                label.padding(.trailing, 2)
                chips(side: side)
            }
            VStack(alignment: .leading, spacing: 4) {
                label
                chips(side: side)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Usual training days")
        .accessibilityValue(spokenDays)
    }

    private var label: some View {
        Text("Usually")
            .font(.caption)
            .foregroundStyle(Ink.secondary)
            .lineLimit(1)
    }

    private func chips(side: CGFloat) -> some View {
        HStack(spacing: 6) {
            ForEach(order, id: \.self) { day in
                let isOn = days.contains(day)
                Text(letters[day])
                    .font(.caption2.weight(.bold))
                    .minimumScaleFactor(0.6)
                    .foregroundStyle(isOn ? Tone.selectedLabel : Color.primary.opacity(0.62))
                    .frame(width: side, height: side)
                    .background(Circle().fill(isOn ? Tone.selected : Color.primary.opacity(0.07)))
            }
        }
    }

    private var spokenDays: String {
        let names = Calendar.current.weekdaySymbols
        return order.filter { days.contains($0) && names.indices.contains($0 - 1) }.map { names[$0 - 1] }.joined(separator: ", ")
    }
}

// MARK: - Texts

extension DetailHero {
    /// "GYM · STRENGTH BLOCK" (the Eyebrow sets it in capitals): the kind and program as one
    /// (`HeaderSummary`), a status first when it matters ("Stopped early"). No "No program".
    static func eyebrow(kind: String, program: String?, status: String? = nil) -> String {
        var parts: [String] = []
        if let status, !status.isEmpty { parts.append(status) }
        if let program, !program.isEmpty {
            parts += HeaderSummary.kindAndProgram(kind: kind, program: program)
        } else {
            parts.append(kind)
        }
        return parts.joined(separator: " · ")
    }

    /// A duration as a figure: "52 min", from an hour on "1h 5m" like every other screen
    /// (`Format.minutes`); `approximate` marks a plan's estimate ("~55 min", "~1h 5m").
    static func durationFigure(seconds: Double, caption: String = "Time", approximate: Bool = false) -> Figure {
        let minutes = max(0, Int((seconds / 60).rounded()))
        let mark = approximate ? "~" : ""
        if minutes < 60 { return Figure(caption: caption, value: "\(mark)\(minutes)", unit: "min") }
        return Figure(caption: caption, value: mark + Format.minutes(seconds), unit: nil)
    }

    /// Working volume as a figure: "4.2 t" from a tonne on, "850 kg" below; pounds as "9.3k lb" from
    /// a thousand on – like the lists (`RowFormat.volume`).
    static func volumeFigure(kilograms: Double, unit: WeightUnit) -> Figure {
        let value = unit.fromKilograms(kilograms)
        if unit == .kg, value >= 1000 {
            return Figure(caption: "Volume", value: Format.number((value / 100).rounded() / 10), unit: "t")
        }
        if value >= 1000 {
            return Figure(caption: "Volume", value: Format.number((value / 100).rounded() / 10) + "k", unit: unit.rawValue)
        }
        return Figure(caption: "Volume", value: "\(Int(value.rounded()))", unit: unit.rawValue)
    }

    /// "Last done today", "… yesterday", "… Mon" within the week, else "… Mon 4 Jan".
    static func lastDone(_ date: Date, now: Date = Date(), calendar: Calendar) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        switch days {
        case 0:
            return "Last done today"
        case 1:
            return "Last done yesterday"
        case 2...6:
            let symbols = calendar.shortStandaloneWeekdaySymbols
            let weekday = calendar.component(.weekday, from: date)
            if symbols.indices.contains(weekday - 1) { return "Last done \(symbols[weekday - 1])" }
            return "Last done \(PlanText.day(date, calendar: calendar))"
        default:
            return "Last done \(PlanText.day(date, calendar: calendar))"
        }
    }
}
