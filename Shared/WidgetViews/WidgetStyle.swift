#if os(iOS)
import AppIntents
import GeorgeCore
import SwiftUI
import WidgetKit

// The widgets' building blocks. Compiled into the widget extension and the iPhone app, whose widget
// gallery (WidgetGalleryView) draws the same views without a Home Screen. They read no
// `widgetFamily` from the environment – the app can't set it – so views that differ per family take
// it as a parameter.

/// The widgets' colours, forwarded from `WidgetPalette` (Shared/WidgetPalette.swift). Each has one
/// meaning.
enum WidgetStyle {
    /// The action orange: Start, Done and Open – never decoration.
    static let accent = WidgetPalette.accent
    /// The label on an accent fill (white, navy on the dark mode's peach).
    static let onAccent = WidgetPalette.onAccent
    /// The streak.
    static let flame = WidgetPalette.flame
    /// A rest.
    static let rest = WidgetPalette.rest
    /// The plain widget ground (the app's card ground).
    static let ground = WidgetPalette.ground

    /// The streak's flame and done days, glow on top (as on Today's week strip).
    static var flameGradient: LinearGradient {
        LinearGradient(colors: [WidgetPalette.flameGlow, WidgetPalette.flame], startPoint: .top, endPoint: .bottom)
    }

    /// A workout's own colour ("#RRGGBB"): its identity. A quiet grey when it has none.
    static func kind(hex: String?) -> Color {
        WidgetPalette.tint(hex: hex, fallback: .gray)
    }

    /// The Lock Screen's small families (vibrant, one colour, no container).
    static func isAccessory(_ family: WidgetFamily?) -> Bool {
        switch family {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline: return true
        default: return false
        }
    }
}

/// A round badge with the workout's symbol on its own colour. On a tinted or clear Home Screen and on
/// the Lock Screen (accented, vibrant) the glyph stands on a quiet disc instead, so it stays visible;
/// only the glyph takes the tint. (The app's own `KindBadge` is the kind's capsule, hence the name.)
struct WidgetKindBadge: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let symbol: String
    var size: CGFloat = 36
    /// The workout's colour; nil for its kind's, found by the symbol.
    var tintHex: String? = nil
    /// The family it sits in: the Lock Screen's get the system's own disc. Nil in a Live Activity.
    var family: WidgetFamily? = nil

    var body: some View {
        let glyph = Image(systemName: symbol)
            .font(.system(size: size * 0.45, weight: .semibold))
            .frame(width: size, height: size)
        Group {
            if renderingMode == .fullColor {
                glyph
                    .foregroundStyle(.white)
                    .widgetAccentable()
                    .background(tint.gradient, in: Circle())
            } else {
                glyph
                    .widgetAccentable()
                    .background { quietDisc }
            }
        }
        .accessibilityHidden(true)
    }

    private var tint: Color {
        WidgetStyle.kind(hex: tintHex ?? WorkoutKind.presets.first(where: { $0.symbol == symbol })?.colorHex)
    }

    /// The system's own disc on the Lock Screen; elsewhere (an accessory background shows nothing
    /// there) a faint circle.
    @ViewBuilder
    private var quietDisc: some View {
        if WidgetStyle.isAccessory(family) {
            AccessoryWidgetBackground()
                .clipShape(Circle())
        } else {
            Circle().fill(.quaternary)
        }
    }
}

/// The streak's flame, in its gradient (the tint takes it on a tinted Home Screen).
struct FlameGlyph: View {
    var size: CGFloat = 20

    var body: some View {
        Image(systemName: "flame.fill")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(WidgetStyle.flameGradient)
            .widgetAccentable()
            .accessibilityHidden(true)
    }
}

/// A widget's small capitals ("TODAY", "UP NEXT").
struct WidgetEyebrow: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.caption2.weight(.bold))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}

/// Start: the one accent-filled control of Up Next. Runs `StartNextWorkoutIntent`, which brings George
/// to the front with the workout started.
struct StartWorkoutButton: View {
    var body: some View {
        Button(intent: StartNextWorkoutIntent()) {
            StartLabel()
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .tint(WidgetStyle.accent)
    }
}

/// "▶ Start", full width: the label of every widget's Start, always on the accent fill, so in its
/// label colour (navy on the dark mode's peach, where the system's white wouldn't read).
struct StartLabel: View {
    var body: some View {
        Label("Start", systemImage: "play.fill")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(WidgetStyle.onAccent)
            .lineLimit(1)
            .frame(maxWidth: .infinity)
    }
}

/// "Open" in the accent: the running workout's live mode. A small widget opens it with its one tap
/// (`widgetURL`); a medium one wraps this in a `Link`.
struct OpenWorkoutLabel: View {
    var body: some View {
        Label("Open", systemImage: "arrow.up.forward")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(WidgetStyle.onAccent)
            .frame(maxWidth: .infinity, minHeight: 34)
            // Accentable: on a tinted Home Screen the capsule takes the tint and the words stay light.
            .background { Capsule().fill(WidgetStyle.accent).widgetAccentable() }
    }
}

/// This week's days as dots (flame = trained), today ringed. One VoiceOver sentence per day.
struct StreakDots: View {
    let streak: WidgetSnapshot.Streak
    let date: Date
    var showsLetters = true
    var dotSize: CGFloat = 10

    var body: some View {
        let dots = streak.dots(on: date)
        let letters = streak.letters()
        // Today from the marks: it moves on into a new week too.
        let marks = streak.dayMarks(on: date)
        HStack(spacing: dotSize * 0.45) {
            ForEach(0..<7, id: \.self) { index in
                let done = index < dots.count && dots[index]
                VStack(spacing: 2) {
                    Circle()
                        .fill(done ? AnyShapeStyle(WidgetStyle.flameGradient) : AnyShapeStyle(.quaternary))
                        .frame(width: dotSize, height: dotSize)
                        .overlay {
                            if marks[index].isToday {
                                Circle()
                                    .strokeBorder(Color.secondary, lineWidth: 1.5)
                                    .padding(-3)
                            }
                        }
                        .widgetAccentable(done)
                    if showsLetters {
                        Text(letters[index])
                            .font(.system(size: max(8, dotSize * 0.85), weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(marks[index].label)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// This week as Today's strip draws it: the letter, the date (today in an inverted capsule) and the
/// day's mark. One VoiceOver sentence per day.
struct WeekStripView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let streak: WidgetSnapshot.Streak
    let date: Date
    var markSize: CGFloat = 20

    var body: some View {
        let calendar = Calendar.current
        let marks = streak.dayMarks(on: date, calendar: calendar)
        let letters = streak.letters(calendar: calendar)
        let start = streak.weekStart(on: date, calendar: calendar)
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { index in
                let mark = marks[index]
                let day = calendar.date(byAdding: .day, value: index, to: start) ?? start
                VStack(spacing: 3) {
                    Text(letters[index])
                        .font(.caption2.weight(mark.isToday ? .heavy : .semibold))
                        .foregroundStyle(mark.isToday ? Color.primary : Color.secondary)
                    Text("\(calendar.component(.day, from: day))")
                        .font(.system(.footnote, design: .rounded, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(mark.isToday && invertsToday ? WidgetStyle.ground : Color.primary)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 22)
                        .background {
                            if mark.isToday {
                                if invertsToday {
                                    Capsule().fill(Color.primary)
                                } else {
                                    Capsule().strokeBorder(Color.primary, lineWidth: 1.5)
                                }
                            }
                        }
                    DayMarkView(mark: mark, size: markSize)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(mark.label)
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// A tinted or clear Home Screen draws everything in one colour: a filled capsule would hide the
    /// date, so today gets a ring there.
    private var invertsToday: Bool { renderingMode == .fullColor }
}

/// A day's mark: a flame disc with a check when trained, a ring in the workout's colour around its
/// initial when planned, the initial alone when the program schedules it, a dashed ring when missed.
struct DayMarkView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let mark: WidgetSnapshot.DayMark
    var size: CGFloat = 20

    var body: some View {
        Group {
            switch mark.kind {
            case .done:
                if renderingMode == .fullColor {
                    ZStack {
                        Circle().fill(WidgetStyle.flameGradient)
                        // Navy, as white wouldn't read on the flame's light glow.
                        Image(systemName: "checkmark")
                            .font(.system(size: size * 0.45, weight: .bold))
                            .foregroundStyle(Color(red: 0x17 / 255.0, green: 0x21 / 255.0, blue: 0x3B / 255.0))
                    }
                } else {
                    // One tinted shape with the check cut out, so it reads in a single colour.
                    Image(systemName: "checkmark.circle.fill")
                        .resizable()
                        .widgetAccentable()
                }
            case .planned:
                ZStack {
                    Circle().strokeBorder(WidgetStyle.kind(hex: mark.tintHex), lineWidth: 2)
                    Text(mark.initial ?? "")
                        .font(.system(size: size * 0.46, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                }
            case .scheduled:
                Text(mark.initial ?? "")
                    .font(.system(size: size * 0.46, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
            case .missed:
                Circle().strokeBorder(Color.secondary, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
            case .none:
                Color.clear
            }
        }
        .frame(width: size, height: size)
    }
}
#endif
