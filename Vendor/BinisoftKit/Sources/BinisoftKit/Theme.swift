import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// Brand theme rules (CONVENTIONS.md → Design):
// - One brand accent colour, taken from the app icon, in the AccentColor asset. It marks primary
//   actions only.
// - Liquid Glass only for floating controls and navigation (bottom accessory, toasts, the tour
//   coach, floating buttons). Content sits on plain cards.
// - Appearance: System / Light / Dark, chosen in Settings.

/// The brand accent (AccentColor asset, the colour of the icon).
public enum Brand {
    public static var accent: Color { Color.accentColor }
    /// The fill of a prominent button with a white label (the tour coach's main button, the primary
    /// action, the empty state's Create): the app's `BinisoftSurfaces.actionFill` if set, else the
    /// accent.
    public static var actionFill: Color { BinisoftSurfaces.actionFill ?? accent }
}

public enum Appearance: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark

    public static let storageKey = "binisoft.appearance"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    public var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Applies the appearance chosen in Settings.
public struct AppearanceModifier: ViewModifier {
    @AppStorage(Appearance.storageKey) private var raw = Appearance.system.rawValue

    public init() {}

    public func body(content: Content) -> some View {
        content.preferredColorScheme((Appearance(rawValue: raw) ?? .system).colorScheme)
    }
}

public extension View {
    /// System / Light / Dark from Settings. Put it on every window's root (and the Mac Settings scene).
    func appearanceFromSettings() -> some View {
        modifier(AppearanceModifier())
    }

    /// Content card: a plain rounded background, no glass.
    func card(padding: CGFloat = 16, cornerRadius: CGFloat = 22) -> some View {
        self
            .padding(padding)
            .background(Color.cardBackground, in: .rect(cornerRadius: cornerRadius, style: .continuous))
    }

    /// Liquid Glass for a floating control (toast, bottom bar, coach card). Not for content.
    @ViewBuilder
    func floatingGlass(cornerRadius: CGFloat = 22, tint: Color? = nil, interactive: Bool = false) -> some View {
        #if os(iOS) || os(macOS)
        let glass: Glass = tint.map { Glass.regular.tint($0.opacity(0.35)) } ?? .regular
        self.glassEffect(interactive ? glass.interactive() : glass, in: .rect(cornerRadius: cornerRadius, style: .continuous))
        #else
        self.background(.ultraThinMaterial, in: .rect(cornerRadius: cornerRadius, style: .continuous))
        #endif
    }

    /// The primary action of a screen: prominent, in the brand accent.
    @ViewBuilder
    func primaryActionStyle() -> some View {
        #if os(iOS) || os(macOS)
        self.buttonStyle(.glassProminent).tint(Brand.actionFill)
        #else
        self.buttonStyle(.borderedProminent).tint(Brand.actionFill)
        #endif
    }
}

/// An app's own surfaces in place of the system's grouped colours – e.g. Unison's paper white and
/// navy on iPhone and iPad. Set both once at launch, before the first view appears (only for the
/// platforms that should have them); nil, the default, keeps the system's colours. The kit's pages,
/// cards, Lists and Forms (Create sheet, App Log, Where Your Data Lives, the AI settings, consent
/// and model list) then sit on them, so they match the app's own screens.
public enum BinisoftSurfaces {
    /// The page behind cards and list rows.
    nonisolated(unsafe) public static var page: Color?
    /// A card or list row.
    nonisolated(unsafe) public static var card: Color?
    /// The fill behind white labels on the kit's prominent buttons (`Brand.actionFill`), for an
    /// accent too light for white text – e.g. a mint accent in dark mode. Nil keeps the accent.
    nonisolated(unsafe) public static var actionFill: Color?
}

public extension Color {
    /// Grouped screen background on every platform (the app's `BinisoftSurfaces.page` if set).
    static var groupedBackground: Color {
        if let page = BinisoftSurfaces.page { return page }
        #if os(iOS)
        return Color(uiColor: .systemGroupedBackground)
        #elseif os(macOS)
        return Color(nsColor: .windowBackgroundColor)
        #else
        return Color.black
        #endif
    }

    /// Background of a content card (the app's `BinisoftSurfaces.card` if set).
    static var cardBackground: Color {
        if let card = BinisoftSurfaces.card { return card }
        #if os(iOS)
        return Color(uiColor: .secondarySystemGroupedBackground)
        #elseif os(macOS)
        return Color(nsColor: .controlBackgroundColor)
        #else
        return Color.gray.opacity(0.2)
        #endif
    }
}

extension View {
    /// A kit List or Form on the app's surfaces (`BinisoftSurfaces`); as the system draws it when
    /// none are set.
    func kitListSurface() -> some View {
        modifier(KitListSurface())
    }

    /// A kit Section's rows on the app's card colour; unchanged when none is set.
    func kitRowSurface() -> some View {
        modifier(KitRowSurface())
    }

    /// A kit page that is not a List (a ScrollView sheet) on the app's page colour; unchanged when
    /// none is set.
    func kitPageSurface() -> some View {
        modifier(KitPageSurface())
    }
}

private struct KitListSurface: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS) || os(macOS)
        if let page = BinisoftSurfaces.page {
            content
                .scrollContentBackground(.hidden)
                .background(page.ignoresSafeArea())
        } else {
            content
        }
        #else
        content
        #endif
    }
}

private struct KitRowSurface: ViewModifier {
    func body(content: Content) -> some View {
        if let card = BinisoftSurfaces.card {
            content.listRowBackground(card)
        } else {
            content
        }
    }
}

private struct KitPageSurface: ViewModifier {
    func body(content: Content) -> some View {
        if let page = BinisoftSurfaces.page {
            content.background(page.ignoresSafeArea())
        } else {
            content
        }
    }
}

#if os(iOS) || os(macOS)
/// System / Light / Dark picker for Settings.
public struct AppearancePicker: View {
    @AppStorage(Appearance.storageKey) private var raw = Appearance.system.rawValue

    public init() {}

    public var body: some View {
        Picker("Appearance", selection: $raw) {
            ForEach(Appearance.allCases) { appearance in
                Text(appearance.title).tag(appearance.rawValue)
            }
        }
    }
}
#endif
