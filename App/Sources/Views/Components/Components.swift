import SwiftUI
import BinisoftKit
import GeorgeCore

// MARK: - Color

extension Color {
    /// "#RRGGBB" or "RRGGBB"; falls back to gray.
    init(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        var value: UInt64 = 0
        guard text.count == 6, Scanner(string: text).scanHexInt64(&value) else {
            self = .gray
            return
        }
        self = Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }
}

extension View {
    /// The label of anything filled with the accent – the one primary of a state
    /// (`primaryActionStyle()`, `.glassProminent`, `.borderedProminent`) or an accent fill behind a
    /// label: `Tone.onAccent`, so dark mode reads navy on the peach accent instead of white.
    ///
    /// Put it on the label content inside the button – the innermost foreground style always wins
    /// over what a button style sets, whichever style it is:
    /// `Button { Text("Start Workout").onAccentLabel() } .primaryActionStyle()`, or
    /// `Button(action: start) { Label("Start", systemImage: "play.fill").onAccentLabel() }`.
    /// Don't rely on it outside the button: an outer foreground style is not guaranteed to reach
    /// the label of a glass button.
    func onAccentLabel() -> some View {
        foregroundStyle(Tone.onAccent)
    }
}

extension WorkoutKind {
    var color: Color { Color(hex: colorHex) }
}

extension Priority {
    var color: Color {
        switch self {
        case .none: return .secondary
        case .low: return .blue
        // Amber like every attention mark: orange is the action colour.
        case .medium: return Tone.warning
        case .high: return .red
        }
    }
}

let colorChoices: [String] = [
    "#FF453A", "#FF9F0A", "#FFD60A", "#30D158", "#63E6E2", "#30B0C7",
    "#0A84FF", "#5E5CE6", "#BF5AF2", "#FF375F", "#AC8E68", "#8E8E93",
]

/// Names of `colorChoices`: a menu shows its items' words, not their colour, and VoiceOver reads them.
let colorNames: [String: String] = [
    "#FF453A": "Red", "#FF9F0A": "Orange", "#FFD60A": "Yellow", "#30D158": "Green", "#63E6E2": "Mint", "#30B0C7": "Teal",
    "#0A84FF": "Blue", "#5E5CE6": "Indigo", "#BF5AF2": "Purple", "#FF375F": "Pink", "#AC8E68": "Brown", "#8E8E93": "Gray",
]

let programSymbols: [String] = [
    "folder.fill", "dumbbell.fill", "figure.strengthtraining.functional", "figure.strengthtraining.traditional",
    "figure.tennis", "figure.yoga", "figure.flexibility", "figure.run", "figure.core.training",
    "figure.highintensity.intervaltraining", "figure.cooldown", "figure.mind.and.body", "flame.fill",
    "bolt.heart.fill", "heart.fill", "star.fill", "house.fill", "building.2.fill", "suitcase.fill", "mountain.2.fill",
]

// MARK: - Badges

/// The kind as a small capsule: tinted icon and background, the word in the primary colour so it
/// stays readable for light kind colours (yellow-green tennis, mint mobility …).
struct KindBadge: View {
    let kind: WorkoutKind
    var compact = false

    var body: some View {
        Label {
            Text(compact ? kind.shortName : kind.displayName)
                .foregroundStyle(Ink.primary)
        } icon: {
            Image(systemName: kind.symbol)
                .foregroundStyle(kind.color)
        }
        .font(.caption.weight(.semibold))
        .labelStyle(.titleAndIcon)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(kind.color.opacity(0.14), in: Capsule())
    }
}

struct KindIcon: View {
    let kind: WorkoutKind
    var colorHex: String? = nil
    var size: CGFloat = 30

    var body: some View {
        IconTile(symbol: kind.symbol, tint: Color(hex: colorHex ?? kind.colorHex), size: size)
    }
}

/// A small capsule with an optional symbol. The tint colours the symbol and the background; the
/// text stays in the primary colour so light tints (yellow, user colours) remain readable.
struct Chip: View {
    let text: String
    var systemImage: String? = nil
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage).foregroundStyle(tint) }
            Text(text).foregroundStyle(Ink.primary)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(tint.opacity(0.12), in: Capsule())
    }
}

// MARK: - Cards and glances

/// A change under a figure ("+2 vs last week"): words, a symbol (never colour alone) and the
/// colour of its meaning (`Tone.goodText`, `.secondary` …).
typealias GlanceDelta = (text: String, symbol: String, tone: Color)

/// A card's title row: an optional eyebrow, the title, something small on the trailing side and a
/// quiet chevron when the card opens something.
struct CardHeader<Trailing: View>: View {
    let title: String
    var eyebrow: String?
    var chevron: Bool
    let trailing: Trailing

    init(title: String, eyebrow: String? = nil, chevron: Bool = false, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.eyebrow = eyebrow
        self.chevron = chevron
        self.trailing = trailing()
    }

    init(title: String, eyebrow: String? = nil, trailing: Trailing, chevron: Bool = false) {
        self.title = title
        self.eyebrow = eyebrow
        self.chevron = chevron
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: Space.xs) {
            VStack(alignment: .leading, spacing: 2) {
                if let eyebrow { Eyebrow(text: eyebrow) }
                Text(title)
                    .font(.cardTitle)
                    .foregroundStyle(Ink.primary)
                    .lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: Space.xs)
            trailing
            if chevron {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Ink.tertiary)
                    .accessibilityHidden(true)
            }
        }
    }
}

extension CardHeader where Trailing == EmptyView {
    init(title: String, eyebrow: String? = nil, chevron: Bool = false) {
        self.init(title: title, eyebrow: eyebrow, chevron: chevron) { EmptyView() }
    }
}

/// A filter that is on or off (a muscle bucket, an exercise kind). Selected: inverted in the ink
/// (`Tone.selected`), so the accent stays the action. Read-only tags stay `Chip`.
struct FilterChip: View {
    let title: String
    let isSelected: Bool
    /// A symbol before the title, in `tint` while not selected (a kind's own colour).
    var symbol: String?
    var tint: Color?
    /// A legend dot before the title (a map bucket's colour), kept in both states.
    var dot: Color?
    let action: () -> Void

    init(title: String, isSelected: Bool, symbol: String? = nil, tint: Color? = nil, dot: Color? = nil,
         action: @escaping () -> Void) {
        self.title = title
        self.isSelected = isSelected
        self.symbol = symbol
        self.tint = tint
        self.dot = dot
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let dot {
                    Circle().fill(dot).frame(width: 8, height: 8)
                }
                if let symbol {
                    Image(systemName: symbol)
                        .foregroundStyle(isSelected ? Tone.selectedLabel : (tint ?? Ink.secondary))
                }
                Text(title)
                    .lineLimit(1)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(isSelected ? Tone.selectedLabel : Ink.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(isSelected ? Tone.selected : Ground.raised))
            // A hairline keeps an unselected chip visible on the page (the raised ground is close to the page's tone in light mode).
            .overlay(Capsule().strokeBorder(Ink.primary.opacity(isSelected ? 0 : 0.08), lineWidth: 1))
            // The capsule stays compact; the hit area is a full 44 × 44 pt, a one-digit chip too.
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // On or off is shown by the fill: said for VoiceOver.
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A tile in a grid of glances (Progress, Today's glance row): what it is, one value and at most a
/// line or two under it. On a plain card, with a chevron when it opens something.
struct GlanceTile: View {
    let title: String
    let value: String
    var symbol: String? = nil
    /// One line under the value ("Gym 9 · Cardio 8").
    var meta: String? = nil
    /// The change against the period before.
    var delta: GlanceDelta? = nil
    var chevron = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: Space.xxs) {
                Group {
                    // Not a `Label`: inside a List row it takes the list's wide icon column.
                    if let symbol {
                        HStack(spacing: 6) {
                            Image(systemName: symbol)
                                .accessibilityHidden(true)
                            Text(title)
                        }
                    } else {
                        Text(title)
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Ink.secondary)
                .lineLimit(1)
                if chevron {
                    Spacer(minLength: Space.xxs)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Ink.tertiary)
                        .accessibilityHidden(true)
                }
            }
            Text(value)
                .font(.tileValue)
                .foregroundStyle(Ink.primary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            if let meta {
                Text(meta)
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if let delta {
                // On the first line's baseline when the words wrap to a second.
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: delta.symbol)
                        .accessibilityHidden(true)
                    Text(delta.text)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(delta.tone)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
            }
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
        .surface(Radius.tile)
        .accessibilityElement(children: .combine)
    }
}

/// A figure: its eyebrow, the rounded numeral with its unit on the baseline, and an optional change.
/// `.hero` is the one number of a screen, `.card` a card's number, `.tile` a tile's.
struct StatFigure: View {
    enum Size { case hero, card, tile }

    let caption: String
    let value: String
    var unit: String? = nil
    var delta: GlanceDelta? = nil
    var size: Size = .card

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Eyebrow(text: caption)
            // "89%": a percent sits close to its number, as English writes it.
            HStack(alignment: .firstTextBaseline, spacing: unit == "%" ? 1 : 4) {
                Text(value)
                    .font(numeral)
                    .foregroundStyle(Ink.primary)
                    // Large numerals (34 pt and up) set a little tighter, as the system's large titles do.
                    .tracking(size == .hero ? -0.5 : 0)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
                if let unit {
                    Text(unit)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Ink.secondary)
                        .lineLimit(1)
                }
            }
            if let delta {
                Label(delta.text, systemImage: delta.symbol)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(delta.tone)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption)
        .accessibilityValue(spokenValue)
    }

    private var numeral: Font {
        switch size {
        case .hero: return .glanceNumber
        case .card: return .metric(.title)
        case .tile: return .tileValue
        }
    }

    private var spokenValue: String {
        var parts = [unit.map { "\(value) \($0)" } ?? value]
        if let delta { parts.append(delta.text) }
        return parts.joined(separator: ", ")
    }
}

// MARK: - Week strip

/// One day of the week strip: weekday letter, date, and a mark for what the day holds.
struct DayCell: View {
    /// What a day holds, as the mark under its date.
    enum Mark: Hashable {
        /// Trained: the streak's flame colours with a white check.
        case done
        /// A planned workout: a ring in its colour around its initial.
        case planned(tint: Color, initial: String)
        /// A template scheduled on that weekday, not planned yet: a quiet grey ring around its initial.
        case scheduled(initial: String)
        /// A planned workout that wasn't done.
        case missed
        /// A rest day (a break week, a day off in the plan).
        case rest
        case none
    }

    /// Plain values, so the strip is mapped from GeorgeCore's week (`WeekAgenda`) by its screen.
    struct Model: Hashable {
        var weekdayLetter: String
        var dayNumber: Int
        var mark: Mark
        var isToday: Bool
        var isSelected: Bool
        /// The energy rhythm expects a low day.
        var lowEnergy: Bool
        /// The whole cell for VoiceOver ("Thursday 24, Upper planned").
        var accessibilityText: String

        init(weekdayLetter: String, dayNumber: Int, mark: Mark = .none, isToday: Bool = false, isSelected: Bool = false,
             lowEnergy: Bool = false, accessibilityText: String) {
            self.weekdayLetter = weekdayLetter
            self.dayNumber = dayNumber
            self.mark = mark
            self.isToday = isToday
            self.isSelected = isSelected
            self.lowEnergy = lowEnergy
            self.accessibilityText = accessibilityText
        }
    }

    let model: Model
    /// The strip's namespace: the selection capsule slides between its cells.
    var selectionNamespace: Namespace.ID? = nil
    let action: () -> Void

    @ScaledMetric(relativeTo: .callout) private var markSize: CGFloat = 24
    /// The selection pill's widest: slim in wide columns (Mac, iPad), growing with the date's text.
    @ScaledMetric(relativeTo: .callout) private var selectionWidth: CGFloat = 48

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(model.weekdayLetter)
                    .font(.caption2.weight(model.isToday ? .heavy : .semibold))
                    .foregroundStyle(model.isToday ? Ink.primary : Ink.secondary)
                Text("\(model.dayNumber)")
                    .font(.system(.callout, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(model.isToday ? Tone.selectedLabel : Ink.primary)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 28)
                    .background {
                        if model.isToday { Capsule().fill(Tone.selected) }
                    }
                mark
                    .frame(width: markSize, height: markSize)
                Image(systemName: "battery.25")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Ink.secondary)
                    // Always laid out, so the marks of every day stay on one line.
                    .opacity(model.lowEnergy ? 1 : 0)
            }
            .lineLimit(1)
            .padding(.vertical, 6)
            .frame(minWidth: 44, maxWidth: .infinity, minHeight: 64)
            .background {
                // Today's inverted date already marks it, so the capsule only shows when another day is picked.
                if model.isSelected && !model.isToday {
                    // A slim pill, centred: wide columns (Mac) don't turn it into a disc.
                    if let selectionNamespace {
                        Capsule().fill(Ground.raised)
                            .frame(maxWidth: selectionWidth)
                            .matchedGeometryEffect(id: "selectedDay", in: selectionNamespace)
                    } else {
                        Capsule().fill(Ground.raised)
                            .frame(maxWidth: selectionWidth)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(model.accessibilityText)
        .accessibilityAddTraits(model.isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var mark: some View {
        switch model.mark {
        case .done:
            ZStack {
                Circle().fill(LinearGradient(colors: [Tone.flameGlow, Tone.flame], startPoint: .top, endPoint: .bottom))
                Image(systemName: "checkmark")
                    .font(.system(size: markSize * 0.45, weight: .bold))
                    .foregroundStyle(.white)
            }
        case .planned(let tint, let initial):
            ZStack {
                Circle().strokeBorder(tint, lineWidth: 2)
                Text(initial)
                    .font(.system(size: markSize * 0.46, weight: .bold, design: .rounded))
                    .foregroundStyle(Ink.primary)
            }
        case .scheduled(let initial):
            // A quiet solid ring: something here, not planned yet (planned has a coloured ring, missed a dashed one).
            ZStack {
                Circle().strokeBorder(Ink.secondary.opacity(0.35), lineWidth: 1.5)
                Text(initial)
                    .font(.system(size: markSize * 0.46, weight: .semibold, design: .rounded))
                    .foregroundStyle(Ink.secondary)
            }
        case .missed:
            ZStack(alignment: .topTrailing) {
                Circle().strokeBorder(Ink.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                Circle().fill(Tone.cautionText)
                    .frame(width: markSize * 0.28, height: markSize * 0.28)
            }
        case .rest:
            Image(systemName: "bed.double")
                .font(.system(size: markSize * 0.5, weight: .medium))
                .foregroundStyle(Ink.secondary)
        case .none:
            Color.clear
        }
    }
}

/// The seven days of a week as `DayCell`s. The selected day's capsule slides to the next one
/// (instantly with Reduce Motion), with one selection haptic.
struct WeekStrip: View {
    let days: [DayCell.Model]
    /// The selected day's index in `days`.
    @Binding var selection: Int?
    var onSelect: (Int) -> Void = { _ in }

    @Namespace private var selectionSpace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let haptics = Haptics.enabled
        HStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                DayCell(model: cellModel(day, at: index), selectionNamespace: selectionSpace) {
                    selection = index
                    onSelect(index)
                }
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: selection)
        // A tap moving the selection, not the screen choosing its first day.
        .sensoryFeedback(.selection, trigger: selection) { old, new in haptics && old != nil && new != nil }
    }

    private func cellModel(_ day: DayCell.Model, at index: Int) -> DayCell.Model {
        var model = day
        model.isSelected = selection == index
        return model
    }
}

/// Small circular progress indicator used in rows.
struct ProgressRing: View {
    let progress: Double
    var tint: Color = .accentColor
    var lineWidth: CGFloat = 3

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.2), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, progress)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

// MARK: - Cross-platform helpers

extension View {
    @ViewBuilder
    func inlineTitle() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    @ViewBuilder
    func largeTitle() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.large)
        #else
        self
        #endif
    }

    @ViewBuilder
    func groupedList() -> some View {
        #if os(iOS)
        self.listStyle(.insetGrouped)
        #else
        self.listStyle(.inset)
        #endif
    }

    @ViewBuilder
    func numberKeyboard() -> some View {
        #if os(iOS)
        self.keyboardType(.decimalPad)
        #else
        self
        #endif
    }

    @ViewBuilder
    func urlKeyboard() -> some View {
        #if os(iOS)
        self.keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
        #else
        self
        #endif
    }

    @ViewBuilder
    func capitalizeCharacters() -> some View {
        #if os(iOS)
        self.textInputAutocapitalization(.characters)
        #else
        self
        #endif
    }

    /// Mac: a sheet opens at a usable size – sheets built on a List otherwise open tiny. Put it on
    /// the sheet's root view. No effect on iPhone/iPad.
    @ViewBuilder
    func macSheet(width: CGFloat = 560, height: CGFloat = 640) -> some View {
        #if os(macOS)
        self.frame(minWidth: width, idealWidth: width, minHeight: height, idealHeight: height)
        #else
        self
        #endif
    }
}

extension ToolbarItemPlacement {
    static var georgeTrailing: ToolbarItemPlacement {
        #if os(iOS)
        return .topBarTrailing
        #else
        return .primaryAction
        #endif
    }

    static var georgeLeading: ToolbarItemPlacement {
        #if os(iOS)
        return .topBarLeading
        #else
        return .navigation
        #endif
    }
}

// MARK: - Empty states

/// An informational empty state (not found, nothing selected). An empty list where George helps you
/// start uses `ListEmptyState` (Lists/ListOptions.swift), which wraps `BuddyEmptyState`.
struct MessageView: View {
    let title: String
    let systemImage: String
    var message: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            if let message { Text(message) }
        } actions: {
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle).onAccentLabel()
                }
                .buttonStyle(.glassProminent)
                .tint(Tone.accent)
            }
        }
    }
}

// MARK: - Date labels

enum DateLabel {
    /// Notes-style: "08:54" today, weekday within a week, otherwise "27.10.26".
    static func short(_ date: Date, now: Date = Date()) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        if calendar.isDateInTomorrow(date) { return "Tomorrow" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if abs(days) < 7 {
            return date.formatted(.dateTime.weekday(.wide))
        }
        return date.formatted(.dateTime.day(.twoDigits).month(.twoDigits).year(.twoDigits))
    }

    static func weekdayNames(_ days: [Int]) -> String {
        let names = ["", "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return days.filter { (1...7).contains($0) }.map { names[$0] }.joined(separator: " · ")
    }
}

// MARK: - Flow layout for chips

struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    /// A subview at its own width, or at the row's when it's wider (a long chip at a large text size
    /// wraps instead of running past the card's edge).
    private func measured(_ subview: LayoutSubview, maxWidth: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        guard maxWidth.isFinite, ideal.width > maxWidth else { return ideal }
        return subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = measured(subview, maxWidth: maxWidth)
            if x > 0 && x + size.width > maxWidth {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = measured(subview, maxWidth: bounds.width)
            if x > bounds.minX && x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
