import SwiftUI
import BinisoftKit
import GeorgeCore

// MARK: - George's design language
//
// One system for every screen, so George reads like one product:
//
// * **Space** – a 4-point grid. Screens breathe with `Space.section` between groups.
// * **Radius** – four corner sizes, always continuous: small controls, tiles, cards, heroes.
// * **Surface** – content sits on plain cards (BinisoftKit rule: no glass for content). A surface
//   adds what a plain card lacks on a busy screen: a soft lift in light mode, a hairline in dark mode.
// * **Type** – one role per job (`Font.glanceNumber`, `.heroTitle`, `.tileValue`, `.cardTitle`,
//   `.meta`, `.fact`, `.coach`); numbers are SF Rounded, bold and tabular (`Metric`, `StatFigure`);
//   small uppercase eyebrows name what a card is about; sections open with a bold title (`SectionHeader`).
// * **Buttons** – the one primary of a state is BinisoftKit's `primaryActionStyle()`; every other
//   button is `.georgeSecondary` (capsule or rounded) or `.georgeIcon`. No glass on content.
// * **Motion** – springs, never linear; cards rise in once (`reveal`), buttons give way under the
//   finger (`.pressable`), counts roll (`.rolls`), a ticked set draws its check (`CheckGlyph`).
//   Reduce Motion turns movement into a plain fade or nothing.
// * **Colour** – the brand accent is the action and "done"; a workout's own colour is its identity
//   (hero wash, icon); status colours keep their meaning (see `Tone`).
// * **Grounds** – light mode stands on the system's greys; dark mode on George's own warm
//   "espresso" neutrals (`Ground`) with ember light instead of cold violet – like a room lit by a
//   lamp, never a photo negative. Lists and forms take them through `GroundedList`/`GroundedForm`.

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
    /// Small controls, chips with corners, inner tiles.
    static let small: CGFloat = 14
    /// Tiles in a grid (stats, quick actions).
    static let tile: CGFloat = 20
    /// Content cards.
    static let card: CGFloat = 24
    /// The one hero of a screen.
    static let hero: CGFloat = 30
}

// MARK: - Grounds

/// The backgrounds George stands on. Light mode: the system's grouped greys. Dark mode: warm
/// near-blacks with a hint of umber instead of the system's cool blue-black.
enum Ground {
    /// The page behind everything (grouped background).
    static let page = Color.dynamic(light: "#F2F2F7", dark: "#12100E")
    /// A content card or list row.
    static let card = Color.dynamic(light: "#FFFFFF", dark: "#1F1B18")
    /// A tile or control inside a card.
    static let raised = Color.dynamic(light: "#F2F2F7", dark: "#2A2521")
}

/// A list on George's grounds: in dark mode on iPhone and iPad its page and rows take the warm
/// grounds (light mode and the Mac keep the system look). A row's own `.listRowBackground` still wins.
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

/// The rows of a list or form on the warm card colour in dark mode – inside `GroundedList`, or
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
    /// A list's or form's page on the warm ground in dark mode. Apply to the list itself.
    func groundedListBackground() -> some View {
        modifier(GroundedListBackgroundModifier())
    }
}

private struct GroundedListBackgroundModifier: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        #if os(iOS)
        let dark = colorScheme == .dark
        content
            .scrollContentBackground(dark ? .hidden : .automatic)
            .background { if dark { Ground.page.ignoresSafeArea() } }
        #else
        content
        #endif
    }
}

// MARK: - Surface

extension View {
    /// A content card: the card background with continuous corners, a soft lift in light mode and a
    /// hairline in dark mode, so cards stay distinct on the grouped background and the brand glow.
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
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.06), radius: 16, x: 0, y: 6)
                    .shadow(color: .black.opacity(colorScheme == .dark ? 0 : 0.03), radius: 2, x: 0, y: 1)
            }
            .overlay {
                shape.strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.04), lineWidth: 0.75)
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
                            .foregroundStyle(tint.opacity(dark ? 0.045 : 0.06))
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
                    LinearGradient(colors: [tint.opacity(dark ? 0.32 : 0.25), Color.primary.opacity(dark ? 0.08 : 0.03)],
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
    var tint: Color = .secondary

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
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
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
    var tint: Color = .primary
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
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            if let label {
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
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
    /// Filled: the tint as a gradient with a white symbol – for the one action that leads.
    var filled = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
        Image(systemName: symbol)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(filled ? AnyShapeStyle(Color.white) : AnyShapeStyle(tint))
            .frame(width: size, height: size)
            .background {
                if filled {
                    shape.fill(tint.gradient)
                } else {
                    shape.fill(LinearGradient(colors: [tint.opacity(0.22), tint.opacity(0.12)], startPoint: .top, endPoint: .bottom))
                }
            }
            .overlay {
                shape.strokeBorder(filled ? Color.white.opacity(0.18) : tint.opacity(0.16), lineWidth: 0.75)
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
/// `primaryActionStyle()`): the label in the primary colour on the raised ground. `prominent` tints
/// it with the accent for a second action that still matters ("Plan Week" on a rest day) – never a
/// second accent fill.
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

        var body: some View {
            let fill = prominent ? Color.accentColor.opacity(0.14) : Ground.raised
            let hairline = Color.primary.opacity(0.06)
            let label = configuration.label
                .font(shape == .capsule ? Font.subheadline.weight(.semibold) : Font.headline)
                .foregroundStyle(prominent ? Color.accentColor : Color.primary)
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
    /// A capsule in the primary colour on the raised ground.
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
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
                .background(Circle().fill(Ground.raised))
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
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

/// Live mode's background: the workout's colour from the top, the brand accent low on the page and
/// a breath of light at the trailing edge – violet on the light page, ember on the warm dark one.
struct LiveBackdrop: View {
    let tint: Color
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        let glow = dark ? BrandPalette.ember : BrandPalette.violet
        ZStack {
            if dark { Ground.page } else { Rectangle().fill(.background) }
            LinearGradient(
                colors: [tint.opacity(dark ? 0.20 : 0.22), tint.opacity(dark ? 0.05 : 0.06), .clear],
                startPoint: .top,
                endPoint: UnitPoint(x: 0.5, y: 0.55)
            )
            RadialGradient(
                colors: [glow.opacity(dark ? 0.16 : 0.09), glow.opacity(0)],
                center: UnitPoint(x: 1, y: 0.18),
                startRadius: 10,
                endRadius: 340
            )
            LinearGradient(
                colors: [.clear, Color.accentColor.opacity(dark ? 0.07 : 0.06)],
                startPoint: UnitPoint(x: 0.5, y: 0.6),
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .animation(.easeInOut(duration: 0.6), value: dark)
    }
}
