import SwiftUI
import BinisoftKit

// MARK: - George, your gym buddy
//
// The buddy of the Unison Buddy design system (docs/PLAN-1.6.md §3): George is the orange capsule
// with the cream headband and the dark violet dumbbell on the picture's right. Data and direct input
// come first; George adds at most a small figure and a short line, at about 5–12 % of a data page.
//
// * The figure (`BuddyAvatar`) is decorative: hidden from VoiceOver, never mirrored, recoloured or
//   looped. His body never changes with performance.
// * `BuddyCard` holds one or two sentences and at most one primary and one secondary action;
//   `BuddyEmptyState` is a small figure, a headline, one sentence and one action.
// * His one movement is `completionFeedback(trigger:)`: a short lift after a confirmed save.
// * Never on the live set entry, the rest timer, the keyboard, the watch live pages, the Live
//   Activity or the complications.
// * Quiet (`BuddyPresence.quiet`) removes the figure and George's own lines; the plain facts stay.

// MARK: - Presence

/// How present George is. Chosen in Settings → Appearance & George and kept on this device
/// (`Prefs.buddyPresence`). In a view read it with
/// `@AppStorage(Prefs.buddyPresence) private var presence: BuddyPresence = .standard`;
/// in other code with `BuddyPresence.current`.
enum BuddyPresence: String, CaseIterable, Identifiable {
    case full, compact, quiet

    /// Compact, as the handbook proposes.
    static let standard = BuddyPresence.compact

    var id: String { rawValue }

    var title: String {
        switch self {
        case .full: return "Full"
        case .compact: return "Compact"
        case .quiet: return "Quiet"
        }
    }

    var detail: String {
        switch self {
        case .full: return "George a little larger, with a short line where it helps."
        case .compact: return "A small George and a short line where it helps."
        case .quiet: return "No figure and no lines from George – just your training."
        }
    }

    /// Whether George's figure shows (`BuddyAvatar` in cards and empty states, the finish gesture).
    var showsFigure: Bool { self != .quiet }

    /// Whether George's own lines show (an invitation, a reflection, encouragement). Plain facts –
    /// "Your workout is saved.", "2 sets are missing a value." – show in every presence.
    var speaks: Bool { self != .quiet }

    /// The presence chosen on this device (for code outside a view).
    static var current: BuddyPresence {
        BuddyPresence(rawValue: UserDefaults.standard.string(forKey: Prefs.buddyPresence) ?? "") ?? .standard
    }
}

// MARK: - Avatar

/// George's figure: the approved family tile (`GeorgeBuddy` in the asset catalogs, 297 : 264).
/// Decorative and hidden from VoiceOver. Never mirrored (also not in right-to-left layouts), never
/// recoloured or tinted, never animated in a loop – the one movement is `completionFeedback`.
///
/// `height` is clamped to 24–120 pt; the interim asset is sharp up to 88 pt. At accessibility text
/// sizes the figure shrinks to at most 64 pt, so the words get the room.
struct BuddyAvatar: View {
    var height: CGFloat = 64

    /// Width : height of the tile.
    static let aspectRatio: CGFloat = 297.0 / 264.0

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let shown = shownHeight
        Image(decorative: "GeorgeBuddy")
            .renderingMode(.original)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: shown * Self.aspectRatio, height: shown)
            .flipsForRightToLeftLayoutDirection(false)
            .accessibilityHidden(true)
    }

    private var shownHeight: CGFloat {
        let clamped = min(max(height, 24), 120)
        return typeSize.isAccessibilitySize ? min(clamped, 64) : clamped
    }
}

// MARK: - Card

/// One of a `BuddyCard`'s actions: a verb and its object ("Start Workout", "Add Values").
struct BuddyAction {
    let title: String
    var systemImage: String?
    let perform: () -> Void

    init(_ title: String, systemImage: String? = nil, perform: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.perform = perform
    }
}

/// George next to a short line on a plain card: an optional eyebrow, a title, one or two sentences
/// and at most one primary and one secondary action. The figure sits leading (64 pt, 88 pt in Full,
/// 48 pt above the words at accessibility sizes) and goes in Quiet; the text grows, the card has no
/// fixed height. VoiceOver reads the eyebrow, title and message as one element, then the actions.
///
/// Whether George's line shows at all is the screen's call: an invitation or reflection only when
/// `presence.speaks`; a fact (a confirmed save, a missing value) in every presence.
struct BuddyCard: View {
    enum Variant {
        /// Before a start: a suggestion with its one action (Today's hero line).
        case invitation
        /// Looking back at what was logged (the finish screen, a week).
        case reflection
        /// A confirmed result – only after the save went through, never for an unconfirmed record.
        case celebration
        /// Something is missing; it can be added or left open.
        case needsInformation
    }

    let variant: Variant
    var eyebrow: String?
    let title: String
    var message: String?
    var primary: BuddyAction?
    var secondary: BuddyAction?
    /// The primary is the screen's one filled primary (nothing else on the screen leads). Otherwise
    /// it is an accent-tinted capsule, so the screen's own primary stays the one that stands out.
    var leadsScreen: Bool
    /// A confirmed save's id: George lifts once when it arrives (`completionFeedback`).
    var feedback: AnyHashable?

    @AppStorage(Prefs.buddyPresence) private var presence: BuddyPresence = .standard
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ variant: Variant = .invitation, eyebrow: String? = nil, title: String, message: String? = nil,
         primary: BuddyAction? = nil, secondary: BuddyAction? = nil, leadsScreen: Bool = false,
         feedback: AnyHashable? = nil) {
        self.variant = variant
        self.eyebrow = eyebrow
        self.title = title
        self.message = message
        self.primary = primary
        self.secondary = secondary
        self.leadsScreen = leadsScreen
        self.feedback = feedback
    }

    var body: some View {
        let large = typeSize.isAccessibilitySize
        VStack(alignment: .leading, spacing: Space.m) {
            if large {
                VStack(alignment: .leading, spacing: Space.s) {
                    figure
                    words
                }
            } else {
                HStack(alignment: .center, spacing: Space.m) {
                    figure
                    words
                }
            }
            if primary != nil || secondary != nil {
                actions(stacked: large)
            }
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }

    @ViewBuilder
    private var figure: some View {
        if presence.showsFigure {
            BuddyAvatar(height: figureHeight)
                .completionFeedback(trigger: feedback)
        }
    }

    private var figureHeight: CGFloat {
        if typeSize.isAccessibilitySize { return 48 }
        return presence == .full ? 88 : 64
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            if let eyebrow {
                Eyebrow(text: eyebrow, symbol: variant.symbol, tint: variant.tint)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                // Without an eyebrow the status symbol leads the title (never colour alone).
                if eyebrow == nil, let symbol = variant.symbol {
                    Image(systemName: symbol)
                        .foregroundStyle(variant.tint)
                        .accessibilityHidden(true)
                }
                Text(title)
                    .foregroundStyle(Ink.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.headline)
            if let message {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func actions(stacked: Bool) -> some View {
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
            : AnyLayout(HStackLayout(alignment: .center, spacing: Space.xs))
        return layout {
            if let primary {
                if leadsScreen {
                    Button(action: primary.perform) {
                        actionLabel(primary).onAccentLabel()
                    }
                    .primaryActionStyle()
                } else {
                    Button(action: primary.perform) {
                        actionLabel(primary)
                    }
                    .buttonStyle(.georgeSecondary(prominent: true))
                }
            }
            if let secondary {
                Button(action: secondary.perform) {
                    actionLabel(secondary)
                }
                .buttonStyle(.georgeSecondary)
            }
        }
    }

    @ViewBuilder
    private func actionLabel(_ action: BuddyAction) -> some View {
        if let symbol = action.systemImage {
            Label(action.title, systemImage: symbol)
        } else {
            Text(action.title)
        }
    }
}

private extension BuddyCard.Variant {
    /// The status symbol: a check for a confirmed result, an attention mark for a missing value.
    var symbol: String? {
        switch self {
        case .invitation, .reflection: return nil
        case .celebration: return "checkmark.circle.fill"
        case .needsInformation: return "exclamationmark.circle.fill"
        }
    }

    var tint: Color {
        switch self {
        case .invitation, .reflection: return Ink.secondary
        case .celebration: return Tone.goodText
        case .needsInformation: return Tone.cautionText
        }
    }
}

// MARK: - Empty state

/// An empty list where George helps you start: a small figure (72 pt, 48 at accessibility sizes), a
/// headline, one sentence and one action – the screen's one primary. In Quiet the figure goes
/// (`systemImage` shows instead, when given). Nothing is made up to fill the page.
///
/// "Pick a program or start a free workout." / "Start Workout".
struct BuddyEmptyState: View {
    let title: String
    let message: String
    var systemImage: String?
    var actionTitle: String?
    var action: (() -> Void)?

    @AppStorage(Prefs.buddyPresence) private var presence: BuddyPresence = .standard
    @Environment(\.dynamicTypeSize) private var typeSize

    init(title: String, message: String, systemImage: String? = nil, actionTitle: String? = nil,
         action: (() -> Void)? = nil) {
        self.title = title
        self.message = message
        self.systemImage = systemImage
        self.actionTitle = actionTitle
        self.action = action
    }

    var body: some View {
        VStack(spacing: Space.m) {
            if presence.showsFigure {
                // 48 pt at accessibility sizes (like `BuddyCard`): the words and the action get the room.
                BuddyAvatar(height: typeSize.isAccessibilitySize ? 48 : 72)
            } else if let systemImage {
                Image(systemName: systemImage)
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(Ink.tertiary)
                    .accessibilityHidden(true)
            }
            VStack(spacing: Space.xs) {
                Text(title)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(Ink.primary)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle).onAccentLabel()
                }
                .primaryActionStyle()
                .controlSize(.large)
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.section)
        .frame(maxWidth: 440)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Completion feedback

/// George's one gesture after a confirmed save: a short lift – up 6 pt and 4 % larger, then back,
/// 0.78 s in all (the handbook allows 0.9 s) – once per `token`. Nothing with Reduce Motion or in
/// Quiet, and nothing for a token it already played (a duplicate delivery, the view drawn again).
/// The saved state itself is always said in text by the screen; this only adds to it.
struct CompletionFeedback<Token: Equatable>: ViewModifier {
    /// The confirmed save's id (the saved workout's id); nil before the save went through.
    let token: Token?

    @AppStorage(Prefs.buddyPresence) private var presence: BuddyPresence = .standard
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var played: Token?
    @State private var plays = 0

    func body(content: Content) -> some View {
        content
            // Plain values only inside the animator's content (it may run off the main actor).
            .keyframeAnimator(initialValue: 0.0, trigger: plays) { view, lift in
                view
                    .scaleEffect(1 + 0.04 * lift, anchor: .bottom)
                    .offset(y: -6 * lift)
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(1.0, duration: 0.28)
                    CubicKeyframe(0.0, duration: 0.5)
                }
            }
            .task(id: token) {
                guard let token, token != played, presence.showsFigure, !reduceMotion else { return }
                // Lets the screen settle first (a sheet sliding in, a card appearing).
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled else { return }
                played = token
                plays += 1
            }
    }
}

extension View {
    /// George's lift after a confirmed save (`CompletionFeedback`): pass the save's id once it went
    /// through – `BuddyAvatar(height: 72).completionFeedback(trigger: savedSession?.id)`.
    func completionFeedback<Token: Equatable>(trigger token: Token?) -> some View {
        modifier(CompletionFeedback(token: token))
    }
}

#if DEBUG
#Preview("Buddy") {
    ScrollView {
        VStack(spacing: Space.m) {
            BuddyCard(.invitation, eyebrow: "Up next", title: "Upper Body",
                      message: "Pick a program or start a free workout.",
                      primary: BuddyAction("Start Workout", systemImage: "play.fill") {})
            BuddyCard(.celebration, title: "Your workout is saved.",
                      message: "6 exercises · 52 min", feedback: AnyHashable(1))
            BuddyCard(.needsInformation, title: "This set is missing a value.",
                      message: "You can add it or leave the set open.",
                      primary: BuddyAction("Add Value") {}, secondary: BuddyAction("Leave Open") {})
            BuddyEmptyState(title: "No workouts yet", message: "Pick a program or start a free workout.",
                            actionTitle: "Start Workout") {}
        }
        .padding(Space.l)
    }
    .background(Ground.page)
}
#endif
