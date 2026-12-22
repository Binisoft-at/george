#if os(iOS)
import SwiftUI
import UIKit

/// The colours of the Home and Lock Screen widgets, the Live Activity and the app's widget gallery.
/// Compiled into the app and the widget extension, so both draw the same colours; the values match
/// the app's `Tone` and `Ground` tokens, which the extension can't see. Each colour has one meaning.
enum WidgetPalette {
    /// The brand blue: Start, Done, Open – never decoration.
    static let accent = Color.accentColor
    /// The streak flame and its dots, glow on top.
    static let flame = Color(uiColor: rgb(0xFF6A1A))
    static let flameGlow = Color(uiColor: rgb(0xFFC23D))
    /// A rest, on every device (the app's `Tone.rest`).
    static let rest = adaptive(light: 0x16968D, dark: 0x4FD1C5)
    /// A running hold or cardio phase – a work clock (rings and clocks only, never a button).
    static let work = adaptive(light: 0x1E9E4A, dark: 0x4CD964)
    /// Good news in words – recovered, on target (the app's `Tone.goodText`). A done mark stays the
    /// accent.
    static let good = adaptive(light: 0x1E7A34, dark: 0x5FD27A)
    /// The warm card ground (the app's `Ground.card`).
    static let ground = adaptive(light: 0xFFFFFF, dark: 0x1F1B18)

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
