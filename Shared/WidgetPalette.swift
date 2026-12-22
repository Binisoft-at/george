#if os(iOS)
import SwiftUI
import UIKit

/// The colours of the Home and Lock Screen widgets, the Live Activity and the app's widget gallery.
/// Compiled into the app and the widget extension, so both draw the same colours; the values match
/// the app's `Tone` and `Ground` tokens (docs/PLAN-1.6.md §2), which the extension can't see. Each
/// colour has one meaning.
enum WidgetPalette {
    /// The action orange (#AE4018 light, #FFB38C dark, the AccentColor asset): Start, Done, Open –
    /// never decoration, never a warning. George's own body orange is not this colour.
    static let accent = Color.accentColor
    /// The label on an accent fill: white on the light orange, navy on the dark mode's peach.
    static let onAccent = adaptive(light: 0xFFFFFF, dark: 0x17213B)
    /// The streak flame and its dots, glow on top.
    static let flame = Color(uiColor: rgb(0xFF6A1A))
    static let flameGlow = Color(uiColor: rgb(0xFFC23D))
    /// A rest, on every device (the app's `Tone.rest`): rings and bars; words use `restText`.
    static let rest = adaptive(light: 0x16968D, dark: 0x4FD1C5)
    /// A running hold or cardio phase – a work clock (rings and bars only, never a button).
    static let work = adaptive(light: 0x1E9E4A, dark: 0x4CD964)
    /// A rest in words and its countdown (the app's `Tone.restText`): 4.5 : 1 and up on the light grounds.
    static let restText = adaptive(light: 0x0F6E68, dark: 0x4FD1C5)
    /// A running hold or phase in words and its countdown (the app's `Tone.workText`).
    static let workText = adaptive(light: 0x17653F, dark: 0x4CD964)
    /// Good news in words – recovered, on target (the app's `Tone.goodText`, the success text token).
    /// A done mark stays the accent.
    static let good = adaptive(light: 0x17653F, dark: 0x8DDAB0)
    /// The card ground (the app's `Ground.card`): white, navy in the dark.
    static let ground = adaptive(light: 0xFFFFFF, dark: 0x1B2438)

    /// A workout's own colour ("#RRGGBB"), or `fallback` when it has none or it can't be read.
    static func tint(hex: String?, fallback: Color) -> Color {
        guard let value = hex.flatMap(rgbValue) else { return fallback }
        return Color(uiColor: rgb(value))
    }

    private static func rgbValue(_ hex: String) -> UInt32? {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, text.allSatisfy(\.isHexDigit) else { return nil }
        return UInt32(text, radix: 16)
    }

    private static func rgb(_ value: UInt32) -> UIColor {
        UIColor(red: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        let lightColor = rgb(light)
        let darkColor = rgb(dark)
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? darkColor : lightColor })
    }
}
#endif
