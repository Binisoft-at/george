import SwiftUI
import BinisoftKit
import GeorgeCore
#if os(iOS)
import UIKit
#endif

// MARK: - George's design language
//
// One system for every screen, so George reads like one product:
//
// * **Space** – a 4-point grid. Screens breathe with `Space.section` between groups.
// * **Radius** – four corner sizes, always continuous: small controls, tiles, cards, heroes.
// * **Surface** – content sits on plain cards (BinisoftKit rule: no glass for content). A surface
//   adds what a plain card lacks on a busy screen: a hairline, and in light mode a faint contact shadow.
// * **Type** – one role per job (`Font.glanceNumber`, `.heroTitle`, `.tileValue`, `.cardTitle`,
//   `.meta`, `.fact`, `.coach`); numbers are SF Rounded, bold and tabular (`Metric`, `StatFigure`);
//   small uppercase eyebrows name what a card is about; sections open with a bold title (`SectionHeader`).
// * **Buttons** – the one primary of a state is BinisoftKit's `primaryActionStyle()`; every other
//   button is `.georgeSecondary` (capsule or rounded) or `.georgeIcon`. No glass on content.
// * **Motion** – springs, never linear; cards rise in once (`reveal`), buttons give way under the
//   finger (`.pressable`), counts roll (`.rolls`), a ticked set draws its check (`CheckGlyph`).
//   Reduce Motion turns movement into a plain fade or nothing.
// * **Colour** – the action orange (the accent) is the action and "done", with `Tone.onAccent` on
//   its fills; a workout's own colour is its identity (hero wash, icon); status colours keep their
//   meaning (see `Tone`). George's body orange is character only – never a button or text.
// * **Ink** – text in navy on light grounds and near-white on dark ones (`Ink`), the navigation
//   titles too. Secondary text is `Ink.secondary` (4.5 : 1 and up on every ground).
// * **Grounds** – the Unison Buddy grounds (docs/PLAN-1.6.md §2): a warm off-white page with white
//   cards in light mode, George's navy in dark mode (`Ground`). Calm, large surfaces; gradients stay
//   with a workout's identity and the buddy. Lists and forms take them through
//   `GroundedList`/`GroundedForm`.
// * **Buddy** – George himself (`Buddy.swift`): a small figure and at most a short line, at about
//   5–12 % of a data page, never on live set entry, the rest timer or the keyboard. Quiet removes him.

enum Space {
    static let xxs: CGFloat = 4
    static let xs: CGFloat = 8
    static let s: CGFloat = 12
    static let m: CGFloat = 16
    static let l: CGFloat = 20
    static let xl: CGFloat = 28
    /// Between the groups of a screen (hero, status, sections).
    static let section: CGFloat = 24
}

enum Radius {
    /// Small controls, buttons, chips with corners, inner tiles (the handbook's small surface: 16).
    static let small: CGFloat = 16
    /// Tiles in a grid (stats, quick actions).
    static let tile: CGFloat = 20
    /// Content cards.
    static let card: CGFloat = 24
    /// The one hero of a screen.
    static let hero: CGFloat = 30
}

// MARK: - Ink

/// George's text colours (the handbook's ink): navy on the light grounds, near-white on the navy
/// ones. Use them for text and symbols that would otherwise be `Color.primary`/`.secondary`.
///
/// Not set as the app's root foreground style on purpose: an explicit foreground style in the
/// environment also overrides the tint of every default and borderless button below it (they
/// would lose the action colour) and the white label of the prominent ones. Shared components use
/// `Ink` directly; navigation titles take it through `Ink.applyToNavigationBars()`.
enum Ink {
    /// Titles, values, body text: #17213B on light, #F5F7FC on dark.
    static let primary = Color.dynamic(light: "#17213B", dark: "#F5F7FC")
    /// Secondary text (meta lines, units, captions): #526078 on light, #B8C2D6 on dark – at least
    /// 5.9 : 1 on every ground, unlike the system's secondary grey.
    static let secondary = Color.dynamic(light: "#526078", dark: "#B8C2D6")
    /// Quiet marks that aren't text (chevrons, placeholders): 3 : 1 and up on cards.
    static let tertiary = Color.dynamic(light: "#8A93A6", dark: "#7D88A0")

    #if os(iOS)
    /// Navigation bar titles (inline and large) in the ink. Only the legacy title attributes of the
    /// appearance proxy: a `UINavigationBarAppearance` would replace the system's glass bars.
    /// Call once at launch, before the first window (`GeorgeApp.init`).
    @MainActor
    static func applyToNavigationBars() {
        let ink = UIColor.dynamic(light: "#17213B", dark: "#F5F7FC")
        let bar = UINavigationBar.appearance()
        bar.titleTextAttributes = [.foregroundColor: ink]
        bar.largeTitleTextAttributes = [.foregroundColor: ink]
    }
    #endif
}

// MARK: - Grounds

/// The backgrounds George stands on (the Unison Buddy grounds): a warm off-white page with white
/// cards in light mode, George's navy in dark mode.
enum Ground {
    /// The page behind everything (grouped background).
    static let page = Color.dynamic(light: "#F8F7F4", dark: "#111727")
    /// A content card or list row.
    static let card = Color.dynamic(light: "#FFFFFF", dark: "#1B2438")
    /// A tile or control inside a card.
    static let raised = Color.dynamic(light: "#EFEEE9", dark: "#25314A")
}

/// A list on George's grounds: on iPhone and iPad its page takes `Ground.page` (both modes) and, in
/// dark mode, its rows the navy card (light rows stay the system's white, which is `Ground.card`, so
/// selection highlights keep working). The Mac keeps the system look. A row's own
/// `.listRowBackground` still wins.
struct GroundedList<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        List { GroundedRows { content } }
            .groundedListBackground()
    }
}

/// A form on George's grounds (see `GroundedList`).
struct GroundedForm<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        Form { GroundedRows { content } }
            .groundedListBackground()
    }
}

/// The rows of a list or form on the navy card colour in dark mode – inside `GroundedList`, or
/// around the content of a list built without it (a selection list).
struct GroundedRows<Content: View>: View {
    @ViewBuilder var content: Content
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        #if os(iOS)
        Group { content }
            .listRowBackground(colorScheme == .dark ? Ground.card : nil)
        #else
        content
        #endif
    }
}

extension View {
    /// A list's or form's page on George's page ground (iPhone, iPad). Apply to the list itself.
    func groundedListBackground() -> some View {
        modifier(GroundedListBackgroundModifier())
    }
}

private struct GroundedListBackgroundModifier: ViewModifier {
    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .scrollContentBackground(.hidden)
            .background { Ground.page.ignoresSafeArea() }
        #else
        content
        #endif
    }
}

// MARK: - Surface

extension View {
    /// A content card: the card background with continuous corners, a contact shadow in light mode
    /// and a hairline, so white cards stay distinct on the warm page (they are close in tone). No
    /// wide soft shadow: a List row clips it into a grey box around tile grids.
    func surface(_ cornerRadius: CGFloat = Radius.card, padding: CGFloat = 0) -> some View {
        modifier(SurfaceModifier(cornerRadius: cornerRadius, padding: padding))
    }

    /// The hero card of a screen: a surface with the workout's colour washed in from the top and its
    /// symbol as a large, quiet watermark.
    func heroSurface(tint: Color, symbol: String? = nil, cornerRadius: CGFloat = Radius.hero) -> some View {
        modifier(HeroSurfaceModifier(tint: tint, symbol: symbol, cornerRadius: cornerRadius))
    }
}

private struct SurfaceModifier: ViewModifier {
    let cornerRadius: CGFloat
    let padding: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .padding(padding)
            .background {
                shape
                    .fill(Ground.card)
                    .shadow(color: Ink.primary.opacity(colorScheme == .dark ? 0 : 0.05), radius: 2, x: 0, y: 1)
            }
            .overlay {
                shape.strokeBorder(Ink.primary.opacity(colorScheme == .dark ? 0.10 : 0.07), lineWidth: 0.75)
            }
    }
}

private struct HeroSurfaceModifier: ViewModifier {
    let tint: Color
    let symbol: String?
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let dark = colorScheme == .dark
        content
            .background {
                ZStack(alignment: .bottomTrailing) {
                    Ground.card
                    LinearGradient(
                        colors: [tint.opacity(dark ? 0.20 : 0.16), tint.opacity(dark ? 0.05 : 0.04), .clear],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    if let symbol {
                        Image(systemName: symbol)
                            .font(.system(size: 150, weight: .bold))
                            .foregroundStyle(tint.opacity(dark ? 0.045 : 0.035))
                            .rotationEffect(.degrees(-12))
                            .offset(x: 34, y: 30)
                            .accessibilityHidden(true)
                    }
                }
                .clipShape(shape)
                .shadow(color: tint.opacity(dark ? 0 : 0.14), radius: 22, x: 0, y: 10)
                .shadow(color: .black.opacity(dark ? 0 : 0.04), radius: 2, x: 0, y: 1)
            }
            .overlay {
                shape.strokeBorder(
                    LinearGradient(colors: [tint.opacity(dark ? 0.32 : 0.25), Ink.primary.opacity(dark ? 0.10 : 0.05)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    lineWidth: 1
                )
            }
    }
}

// MARK: - Type

extension Font {
    /// Numbers that matter: SF Rounded, bold. Pair with `.monospacedDigit()` when they change.
    static func metric(_ style: Font.TextStyle = .title2) -> Font {
        .system(style, design: .rounded, weight: .bold)
    }

    /// George's voice for the few big moments (welcome pages, setup): bold and a little wide.
    static var display: Font {
        Font.largeTitle.weight(.bold).width(.expanded)
    }

    // MARK: Roles – one per job, so every screen reads the same way

    /// The one number a glance is about (a streak, a countdown): the largest text on its screen.
    static var glanceNumber: Font { .system(.largeTitle, design: .rounded, weight: .bold) }
    /// The one name a screen is about (the hero's workout).
    static var heroTitle: Font { Font.title.weight(.bold) }
    /// The value in a tile (`GlanceTile`).
    static var tileValue: Font { .metric(.title2) }
    /// A card's title (`CardHeader`).
    static var cardTitle: Font { .headline }
    /// The facts line under a title ("6 exercises · ~55 min"), in secondary.
    static var meta: Font { .subheadline }
    /// One supporting line (the exercises a workout starts with, "Last 60 kg").
    static var fact: Font { Font.footnote.weight(.medium) }
    /// The coach's one sentence: with `.secondary` and `lineLimit(2)`, never a card of its own.
    static var coach: Font { .subheadline }
}

/// The small uppercase line above a title ("PLANNED TODAY", "THIS WEEK").
struct Eyebrow: View {
    let text: String
    var symbol: String? = nil
    var tint: Color = Ink.secondary

    var body: some View {
        HStack(spacing: 5) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.caption2.weight(.bold))
                    .accessibilityHidden(true)
            }
            Text(text)
                .textCase(.uppercase)
                .tracking(0.7)
        }
        .font(.caption.weight(.bold))
        .foregroundStyle(tint)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

/// A section's title: bold, with an optional line under it and a trailing "See All".
struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .lastTextBaseline, spacing: Space.xs) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Ink.primary)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Ink.secondary)
                }
            }
            Spacer(minLength: Space.xs)
            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: 3) {
                        Text(actionTitle)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                            .accessibilityHidden(true)
                    }
                    .font(.subheadline.weight(.semibold))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .tint(.accentColor)
            }
        }
        .padding(.horizontal, Space.xxs)
        .padding(.top, Space.xs)
    }
}

/// A number with its unit and a label under it: "42 min / Active".
struct Metric: View {
    let value: String
    var unit: String? = nil
    var label: String? = nil
    var style: Font.TextStyle = .title2
    var tint: Color = Ink.primary
    var alignment: HorizontalAlignment = .leading

    var body: some View {
        VStack(alignment: alignment, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.metric(style))
                    .monospacedDigit()
                    .foregroundStyle(tint)
                    .contentTransition(.numericText())
                if let unit {
                    Text(unit)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Ink.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            if let label {
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Ink.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Icons

/// A symbol on a soft squircle in its tint: the one icon shape of George (kinds, actions, rows).
struct IconTile: View {
    let symbol: String
    var tint: Color = .accentColor
    var size: CGFloat = 36
    /// Filled: the tint as a gradient with a white symbol – for the one action that leads. On the
    /// accent the symbol takes `Tone.onAccent` (navy on the dark mode's peach).
    var filled = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
        let onFill = tint == Color.accentColor ? Tone.onAccent : Color.white
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(filled ? AnyShapeStyle(onFill) : AnyShapeStyle(tint))
            .frame(width: size, height: size)
            .background {
                if filled {
                    shape.fill(tint.gradient)
                } else {
                    shape.fill(LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.12)], startPoint: .top, endPoint: .bottom))
                }
            }
            .overlay {
                shape.strokeBorder(filled ? onFill.opacity(0.18) : tint.opacity(0.16), lineWidth: 0.75)
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Motion

/// Card-like buttons give way under the finger and spring back.
struct PressableButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        PressableBody(configuration: configuration, scale: scale)
    }

    private struct PressableBody: View {
        let configuration: ButtonStyleConfiguration
        let scale: CGFloat
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1)
                .opacity(configuration.isPressed ? 0.88 : 1)
                .animation(.spring(response: 0.28, dampingFraction: 0.72), value: configuration.isPressed)
        }
    }
}

extension ButtonStyle where Self == PressableButtonStyle {
    static var pressable: PressableButtonStyle { PressableButtonStyle() }
}

// MARK: - Buttons

/// Every button that isn't the one primary of a state (that one stays BinisoftKit's
/// `primaryActionStyle()`, its label in `Tone.onAccent`): the label in the ink on the raised ground.
/// `prominent` tints it with the accent for a second action that still matters ("Plan Week" on a
/// rest day) – never a second accent fill.
struct SecondaryButtonStyle: ButtonStyle {
    enum Shape { case capsule, rounded }

    /// A capsule hugging its label, or a full-width rounded bar (sheets, card footers).
    var shape: Shape = .capsule
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        SecondaryBody(configuration: configuration, shape: shape, prominent: prominent)
    }

    private struct SecondaryBody: View {
        let configuration: ButtonStyleConfiguration
        let shape: SecondaryButtonStyle.Shape
        let prominent: Bool
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.colorScheme) private var colorScheme

        var body: some View {
            // The prominent tint stays light in light mode, so the orange label keeps 4.5 : 1 on the
            // card, the page and the raised ground alike (0.14 would drop it under 4.5 off the card).
            let fill = prominent ? Color.accentColor.opacity(colorScheme == .dark ? 0.14 : 0.08) : Ground.raised
            let hairline = Ink.primary.opacity(0.07)
            let label = configuration.label
                .font(shape == .capsule ? Font.subheadline.weight(.semibold) : Font.headline)
                .foregroundStyle(prominent ? Color.accentColor : Ink.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Group {
                if shape == .capsule {
                    label
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(fill))
                        .overlay(Capsule().strokeBorder(hairline, lineWidth: 1))
                        .contentShape(Capsule())
                } else {
                    let corners = RoundedRectangle(cornerRadius: Radius.small, style: .continuous)
                    label
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(corners.fill(fill))
                        .overlay(corners.strokeBorder(hairline, lineWidth: 1))
                        .contentShape(corners)
                }
            }
            // The label's colour is set here, so a disabled button fades instead of greying out.
            .opacity(isEnabled ? (configuration.isPressed ? 0.88 : 1) : 0.45)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.72), value: configuration.isPressed)
        }
    }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    /// A capsule in the ink on the raised ground.
    static var georgeSecondary: SecondaryButtonStyle { SecondaryButtonStyle() }

    /// `.georgeSecondary(.rounded)` for a full-width bar, `prominent: true` for an accent label.
    static func georgeSecondary(_ shape: SecondaryButtonStyle.Shape = .capsule, prominent: Bool = false) -> SecondaryButtonStyle {
        SecondaryButtonStyle(shape: shape, prominent: prominent)
    }
}

/// A symbol-only button on a raised circle (⋯, close, ±15 s): quiet, so the primary stays the one
/// that stands out. A `Label` shows only its icon (VoiceOver still reads the title).
struct IconButtonStyle: ButtonStyle {
    /// The circle's diameter – 44 pt keeps the hit target.
    var size: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        IconBody(configuration: configuration, size: size)
    }

    private struct IconBody: View {
        let configuration: ButtonStyleConfiguration
        let size: CGFloat
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .labelStyle(.iconOnly)
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(Ink.secondary)
                .frame(width: size, height: size)
                .background(Circle().fill(Ground.raised))
                .overlay(Circle().strokeBorder(Ink.primary.opacity(0.07), lineWidth: 1))
                .contentShape(Circle())
                .opacity(isEnabled ? (configuration.isPressed ? 0.88 : 1) : 0.45)
                .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
                .animation(.spring(response: 0.28, dampingFraction: 0.72), value: configuration.isPressed)
        }
    }
}

extension ButtonStyle where Self == IconButtonStyle {
    static var georgeIcon: IconButtonStyle { IconButtonStyle() }

    static func georgeIcon(size: CGFloat) -> IconButtonStyle {
        IconButtonStyle(size: size)
    }
}

extension View {
    /// Rises in once when the screen first shows – `order` staggers cards from top to bottom, at most
    /// three steps (later cards come with the third, so a long screen isn't kept waiting). With
    /// Reduce Motion it only fades.
    func reveal(_ order: Int = 0) -> some View {
        modifier(RevealModifier(order: order))
    }
}

private struct RevealModifier: ViewModifier {
    let order: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 16)
            .onAppear {
                guard !shown else { return }
                let delay = Double(min(max(order, 0), 3)) * 0.05
                withAnimation(reduceMotion ? Animation.easeOut(duration: 0.2) : Animation.spring(response: 0.55, dampingFraction: 0.86).delay(delay)) {
                    shown = true
                }
            }
    }
}

extension View {
    /// A count that rolls to its new value (digits slide like an odometer) when it changes. Reduce
    /// Motion: the new value just shows.
    func rolls<Value: BinaryInteger>(_ value: Value) -> some View {
        modifier(RollingNumberModifier(value: Double(value)))
    }

    /// A measured number (kilograms, kilometres) that rolls to its new value; see the integer version.
    func rolls<Value: BinaryFloatingPoint>(_ value: Value) -> some View {
        modifier(RollingNumberModifier(value: Double(value)))
    }
}

private struct RollingNumberModifier: ViewModifier {
    let value: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .contentTransition(reduceMotion ? .identity : .numericText(value: value))
            .animation(reduceMotion ? nil : .snappy, value: value)
    }
}

/// The check of a done set: drawn on stroke by stroke when it appears (SF Symbols draw), gone when
/// the set is undone. Reduce Motion: it just appears.
struct CheckGlyph: View {
    let done: Bool
    var size: CGFloat = 15
    var tint: Color = .accentColor
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if done {
                if reduceMotion {
                    glyph
                } else {
                    glyph.transition(.symbolEffect(.drawOn))
                }
            }
        }
        .frame(width: size * 1.3, height: size * 1.3)
        .animation(reduceMotion ? nil : .smooth(duration: 0.35), value: done)
        .accessibilityHidden(true)
    }

    private var glyph: some View {
        Image(systemName: "checkmark")
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(tint)
    }
}

// MARK: - Backdrops

/// Live mode's background: the page ground with the workout's colour washed in from the top (its
/// identity) – calm, so the set, the numbers and the rest timer stay what stands out. No brand glow:
/// the handbook keeps gradients to identity and the buddy, and the accent to actions.
struct LiveBackdrop: View {
    let tint: Color
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        ZStack {
            Ground.page
            LinearGradient(
                colors: [tint.opacity(dark ? 0.18 : 0.16), tint.opacity(dark ? 0.05 : 0.04), .clear],
                startPoint: .top,
                endPoint: UnitPoint(x: 0.5, y: 0.55)
            )
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .animation(.easeInOut(duration: 0.6), value: dark)
    }
}
