import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// One meaning per colour, everywhere in George (and the same on the watch, widgets and Live Activity).
/// The values follow the Unison Buddy design system (docs/PLAN-1.6.md §2):
///
/// * `accent` – action and done (George's action orange, the AccentColor asset: #AE4018 light,
///   #FFB38C dark): the one primary control of a state, accent text and a done mark. Never a status.
/// * `onAccent` – the label on anything filled with the accent (white light, navy dark).
/// * George's body orange (the buddy figure, `BuddyAvatar`) is character, never a button or text.
/// * A workout's own colour – identity (hero wash, icon, ring around a planned day). Never an action.
/// * `rest` – teal: resting and recovering, on every device (rings only; words and clocks use
///   `restText`).
/// * `work` – green: a running set clock (rings only, never buttons; words and clocks use
///   `workText`).
/// * `warning`, then red – late (amber past the slack, red well past it). Amber, never orange, so
///   it can't be mistaken for an action. Never decoration.
/// * `flame` / `flameGlow` – the streak only: the flame, the streak dots, a done day.
/// * Red (`badText`, the system red) – destructive actions and too much.
/// * `record` – personal records (gold).
/// * `selected` / `selectedLabel` – a chosen filter or day: inverted ink, never the accent.
///
/// Never colour alone: a symbol or a word says the same. Fills (bars, maps, dots) may use the bright
/// system colours; words in a status colour use the `…Text` variants, which keep at least 4.5 : 1
/// contrast on the card and page grounds in light and dark (the handbook's success, attention,
/// error and info text).
enum Tone {
    static let accent = Color.accentColor
    /// The label (text and symbol) on an accent fill: white on the light action orange, navy on the
    /// dark mode's peach. Put it on the label content inside the button (`onAccentLabel()`).
    static let onAccent = Color.dynamic(light: "#FFFFFF", dark: "#17213B")
    /// The fill of a swipe action that is an action in the accent's sense ("Plan Today", "All
    /// Done"). The system draws a swipe action's label white in both modes, so this is the light
    /// action orange in dark mode too (#AE4018, 5.9 : 1 with white) – the dark mode's peach accent
    /// would leave the white label unreadable.
    static let swipeAction = Color(hex: "#AE4018")
    /// Late and attention as a fill or symbol: amber that reads on both card grounds (3 : 1 and up).
    /// Words use `cautionText`.
    static let warning = Color.dynamic(light: "#B7791F", dark: "#F1CD79")
    static let rest = Color.dynamic(light: "#16968D", dark: "#4FD1C5")
    /// The running work clock (a set or hold in progress) as a ring, never a button.
    static let work = Color.dynamic(light: "#1E9E4A", dark: "#4CD964")
    /// A selected chip or day: the ink as the fill, so the accent stays the action.
    static let selected = Ink.primary
    /// Text and symbols on a `selected` fill (the card ground, so it inverts with the mode).
    static let selectedLabel = Ground.card
    static let flame = Color(hex: "#FF6A1A")
    static let flameGlow = Color(hex: "#FFC23D")
    static let record = Color.dynamic(light: "#C98A00", dark: "#FFD15C")

    // MARK: Status words (contrast-safe)

    /// Rest words and the rest clock (teal); the bright `rest` stays for rings and bars.
    static let restText = Color.dynamic(light: "#0F6E68", dark: "#4FD1C5")
    /// The running work clock and its words (green); the bright `work` stays for rings.
    static let workText = Color.dynamic(light: "#17653F", dark: "#4CD964")
    /// "Recovered", "In target", "Productive".
    static let goodText = Color.dynamic(light: "#17653F", dark: "#8DDAB0")
    /// "Recovering", "Fatigued", "Detraining", late – take it a bit easier. Amber, never orange.
    static let cautionText = Color.dynamic(light: "#825500", dark: "#F1CD79")
    /// "Depleted", "Overtraining" – too much.
    static let badText = Color.dynamic(light: "#AD2636", dark: "#FFABB4")
    /// Neutral information in colour ("Peaking", "Below target").
    static let infoText = Color.dynamic(light: "#2459AE", dark: "#A8C8FF")
    /// "Maintaining".
    static let calmText = Color.dynamic(light: "#5B4BC4", dark: "#BDB4FF")
    /// Record words: a challenge's leader, "won", a new best in the partner feed (gold, readable on a card).
    static let recordText = Color.dynamic(light: "#825500", dark: "#FFD15C")

    // MARK: Target status fills (sets per week against the profile's target)

    /// Below the target: a light blue, deeper the closer it gets to the target.
    static let below = Color(hex: "#5AA9F5")
    static let inTarget = Color(hex: "#34C759")
    static let above = Color(hex: "#F5A524")
}

extension Color {
    /// A colour that follows light and dark mode ("#RRGGBB" each).
    static func dynamic(light: String, dark: String) -> Color {
        #if os(iOS)
        return Color(UIColor.dynamic(light: light, dark: dark))
        #elseif os(macOS)
        let lightColor = NSColor(rgbHex: light)
        let darkColor = NSColor(rgbHex: dark)
        return Color(NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? darkColor : lightColor
        })
        #else
        return Color(hex: light)
        #endif
    }
}

private func rgbComponents(_ hex: String) -> (red: CGFloat, green: CGFloat, blue: CGFloat) {
    var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
    if text.hasPrefix("#") { text.removeFirst() }
    var value: UInt64 = 0
    guard text.count == 6, Scanner(string: text).scanHexInt64(&value) else { return (0.5, 0.5, 0.5) }
    return (CGFloat((value >> 16) & 0xFF) / 255, CGFloat((value >> 8) & 0xFF) / 255, CGFloat(value & 0xFF) / 255)
}

#if os(iOS)
extension UIColor {
    /// A UIKit colour that follows light and dark mode ("#RRGGBB" each) – for UIKit appearance
    /// proxies (the navigation bar titles) and `Color.dynamic`.
    static func dynamic(light: String, dark: String) -> UIColor {
        let lightColor = UIColor(rgbHex: light)
        let darkColor = UIColor(rgbHex: dark)
        return UIColor { $0.userInterfaceStyle == .dark ? darkColor : lightColor }
    }
}

private extension UIColor {
    convenience init(rgbHex: String) {
        let c = rgbComponents(rgbHex)
        self.init(red: c.red, green: c.green, blue: c.blue, alpha: 1)
    }
}
#elseif os(macOS)
private extension NSColor {
    convenience init(rgbHex: String) {
        let c = rgbComponents(rgbHex)
        self.init(srgbRed: c.red, green: c.green, blue: c.blue, alpha: 1)
    }
}
#endif

/// Where a weekly value sits against a target range (sets per muscle and week).
enum TargetStatus: String, CaseIterable, Identifiable {
    case below, within, above
    var id: String { rawValue }

    init(_ value: Double, target: ClosedRange<Int>) {
        if value < Double(target.lowerBound) { self = .below }
        else if value <= Double(target.upperBound) { self = .within }
        else { self = .above }
    }

    var title: String {
        switch self {
        case .below: return "Below target"
        case .within: return "In target"
        case .above: return "Above target"
        }
    }

    /// A symbol, so the status never relies on colour alone.
    var symbol: String {
        switch self {
        case .below: return "arrow.down"
        case .within: return "checkmark"
        case .above: return "arrow.up"
        }
    }

    var color: Color {
        switch self {
        case .below: return Tone.below
        case .within: return Tone.inTarget
        case .above: return Tone.above
        }
    }

    var textColor: Color {
        switch self {
        case .below: return Tone.infoText
        case .within: return Tone.goodText
        case .above: return Tone.cautionText
        }
    }

    /// Fill for a value: below the target a light blue that deepens toward the lower bound.
    static func fill(_ value: Double, target: ClosedRange<Int>) -> Color {
        let status = TargetStatus(value, target: target)
        guard status == .below else { return status.color }
        guard value > 0 else { return MusclePalette.empty }
        let share = min(1, value / Double(max(1, target.lowerBound)))
        return Tone.below.opacity(0.3 + 0.6 * share)
    }
}
