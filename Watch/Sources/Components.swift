import SwiftUI
import WatchKit
import GeorgeCore

// MARK: - Colors

extension Color {
    /// Creates a color from `#RRGGBB`, `RRGGBB` or `#RRGGBBAA`. Invalid input falls back to system gray.
    init(georgeHex hex: String) {
        let rgba = GeorgeHex.components(of: hex) ?? GeorgeHex.fallback
        self.init(.sRGB, red: rgba.red, green: rgba.green, blue: rgba.blue, opacity: rgba.alpha)
    }
}

// The watch is always dark: every colour is the dark value of the iPhone's token (docs/PLAN-1.6.md §2).
extension Color {
    /// The action colour (the AccentColor asset, the dark mode's peach #FFB38C): the one primary
    /// action of a page and "done" – never decoration, never a warning. George's body orange is not
    /// this colour.
    static let brand = Color.accentColor
    /// The label on a `brand` fill: navy, as white wouldn't read on the peach.
    static let onBrand = Color(georgeHex: "#17213B")
    /// Rest, as on the iPhone (`Tone.rest`): the watch is always dark, so its dark value.
    static let rest = Color(georgeHex: "#4FD1C5")
    /// A running work clock, as on the iPhone (`Tone.work`): rings and clocks only, never buttons.
    static let work = Color(georgeHex: "#4CD964")
    /// Attention in words – a start that didn't happen, late (the attention token): amber, never
    /// orange, so it can't pass for an action.
    static let attention = Color(georgeHex: "#F1CD79")
    /// Records, as on the iPhone (`Tone.record`): gold.
    static let record = Color(georgeHex: "#FFD15C")
    /// The streak's flame, as on the iPhone (`Tone.flame`).
    static let flame = Color(georgeHex: "#FF6A1A")
}

enum GeorgeHex {
    typealias RGBA = (red: Double, green: Double, blue: Double, alpha: Double)

    static let fallback: RGBA = (red: 142.0 / 255, green: 142.0 / 255, blue: 147.0 / 255, alpha: 1)

    static func components(of hex: String) -> RGBA? {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6 || text.count == 8, let value = UInt64(text, radix: 16) else { return nil }
        let hasAlpha = text.count == 8
        let rgb = hasAlpha ? value >> 8 : value
        return (
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255,
            alpha: hasAlpha ? Double(value & 0xFF) / 255 : 1
        )
    }

    /// Relative luminance (0...1, WCAG), to pick black or white text on top of a color.
    static func brightness(of hex: String) -> Double {
        let c = components(of: hex) ?? fallback
        func linear(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(c.red) + 0.7152 * linear(c.green) + 0.0722 * linear(c.blue)
    }
}

extension WorkoutKind {
    /// Accent color for workouts of this kind.
    var tint: Color { Color(georgeHex: colorHex) }

    /// Readable foreground on top of `tint`: black above 0.179, where black and white have equal contrast.
    var onTint: Color { GeorgeHex.brightness(of: colorHex) > 0.179 ? .black : .white }

    /// Background for the live workout pages.
    var pageBackground: LinearGradient {
        LinearGradient(colors: [tint.opacity(0.45), Color.black], startPoint: .top, endPoint: .bottom)
    }
}

// MARK: - Views

/// The workout kind's SF Symbol in a filled circle.
struct KindIcon: View {
    let kind: WorkoutKind
    var size: CGFloat = 30

    var body: some View {
        Image(systemName: kind.symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(kind.onTint)
            .frame(width: size, height: size)
            .background(Circle().fill(kind.tint))
            .accessibilityHidden(true)
    }
}

/// George: the approved buddy tile ("GeorgeBuddy", 297 × 264), small and still. Decorative, so
/// hidden from VoiceOver; never mirrored, recoloured or animated. Home's next-workout card, Home's
/// empty state and a confirmed finish only – never on the live pages or in the complications.
/// Nothing when the owner chose Quiet on the iPhone (`WatchSnapshot.buddyQuiet`); a third smaller at
/// accessibility text sizes, so the words keep the room.
struct WatchBuddy: View {
    var height: CGFloat = 32

    @Environment(WatchConnector.self) private var connector
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if connector.snapshot?.buddyQuiet != true {
            Image("GeorgeBuddy")
                .resizable()
                .scaledToFit()
                .frame(height: typeSize.isAccessibilitySize ? (height * 0.66).rounded() : height)
                .accessibilityHidden(true)
        }
    }
}

/// The rest ring: a countdown with the time left in the middle (rest in the workout's tint,
/// a running hold in green).
struct CountdownRing: View {
    let remaining: TimeInterval
    let total: Double
    let tint: Color
    let caption: String
    var lineWidth: CGFloat = 8
    var fontSize: CGFloat = 28

    var body: some View {
        let fraction = min(1, max(0, remaining / max(total, remaining, 1)))
        let clock = Format.clock(Int(remaining.rounded(.up)))
        // Inset by half the line so the stroke stays inside the frame (a ring at a screen edge is
        // never clipped).
        ZStack {
            Circle()
                .inset(by: lineWidth / 2)
                .stroke(tint.opacity(0.25), lineWidth: lineWidth)
            Circle()
                .inset(by: lineWidth / 2)
                .trim(from: 0, to: CGFloat(fraction))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(clock)
                    .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if !caption.isEmpty {
                    Text(caption)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(lineWidth)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(caption.isEmpty ? "\(clock) left" : "\(caption.capitalized), \(clock) left"))
    }
}

/// Small rounded chip for quick answers (energy, fatigue, reps left).
struct ChipButtonStyle: ButtonStyle {
    var fill: Color = Color.white.opacity(0.18)
    var foreground: Color = .white

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.footnote.weight(.semibold))
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, minHeight: 30)
            .padding(.horizontal, 2)
            .foregroundStyle(foreground)
            .background(Capsule().fill(fill.opacity(configuration.isPressed ? 0.6 : 1)))
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .contentShape(Capsule())
    }
}

/// Compact, full-width capsule button used on the workout pages. On the `brand` fill the label is
/// always `onBrand` (navy), whatever `foreground` says: white on the peach wouldn't read.
struct CapsuleButtonStyle: ButtonStyle {
    var fill: Color
    var foreground: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .padding(.horizontal, 6)
            // The handbook's 44 pt touch target: max(44, label + 18), never 44 + 18.
            .frame(minHeight: 44)
            .foregroundStyle(fill == .brand ? Color.onBrand : foreground)
            .background(Capsule().fill(fill.opacity(configuration.isPressed ? 0.7 : 1)))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .contentShape(Capsule())
    }
}

// MARK: - Type

/// The watch's number sizes, one per job: they follow Dynamic Type and the screen (0.92× on the
/// smallest watches, 1.12× on the largest), always rounded with tabular digits.
enum WatchType {
    /// A set label or the workout's one fact ("8 × 60 kg"): 28 pt.
    case hero
    /// A number in a metrics row: 20 pt.
    case metric
    /// The heart rate in a cardio phase: 44 pt.
    case heartHero
    /// The rest countdown: 40 pt.
    case rest
    /// The set that's due on the glance page ("10 × 90 kg"): 40 pt, scaled down to fit the width.
    case set

    /// Screen width in points: 176 and below are the small watches, 205 and up the largest.
    @MainActor static let screenFactor: CGFloat = {
        let width = WKInterfaceDevice.current().screenBounds.width
        if width <= 176 { return 0.92 }
        if width >= 205 { return 1.12 }
        return 1
    }()
}

extension View {
    /// A number in one of the watch's sizes (`WatchType`), rounded and with tabular digits.
    func watchFont(_ role: WatchType, weight: Font.Weight = .bold, design: Font.Design = .rounded) -> some View {
        modifier(WatchTypeModifier(role: role, weight: weight, design: design))
    }
}

private struct WatchTypeModifier: ViewModifier {
    let role: WatchType
    let weight: Font.Weight
    let design: Font.Design
    @ScaledMetric(relativeTo: .title) private var hero: CGFloat = 28
    @ScaledMetric(relativeTo: .title3) private var metric: CGFloat = 20
    @ScaledMetric(relativeTo: .largeTitle) private var heartHero: CGFloat = 44
    @ScaledMetric(relativeTo: .largeTitle) private var rest: CGFloat = 40
    @ScaledMetric(relativeTo: .largeTitle) private var set: CGFloat = 40

    func body(content: Content) -> some View {
        content
            .font(.system(size: size * WatchType.screenFactor, weight: weight, design: design))
            .monospacedDigit()
    }

    private var size: CGFloat {
        switch role {
        case .hero: return hero
        case .metric: return metric
        case .heartHero: return heartHero
        case .rest: return rest
        case .set: return set
        }
    }
}

// MARK: - Haptics

@MainActor
enum Haptics {
    /// A set was completed.
    static func success() { play(.success) }
    /// Small confirmation (undo, rest adjustments, discard).
    static func click() { play(.click) }
    /// Rest is over.
    static func notify() { play(.notification) }
    static func start() { play(.start) }
    static func stop() { play(.stop) }
    /// Something didn't happen (e.g. the iPhone never started the workout).
    static func failure() { play(.failure) }

    private static func play(_ type: WKHapticType) {
        WKInterfaceDevice.current().play(type)
    }
}

// MARK: - Text helpers

enum EffortScale {
    static let range = 1...10

    static func label(for value: Int) -> String {
        switch value {
        case ...3: return "Easy"
        case 4...6: return "Moderate"
        case 7...8: return "Hard"
        default: return "All out"
        }
    }
}

enum DayLabel {
    /// "Today", "Tomorrow", "Yesterday" or e.g. "Fri 31 Oct".
    static func text(for date: Date, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInTomorrow(date) { return "Tomorrow" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}
