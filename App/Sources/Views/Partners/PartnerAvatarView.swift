import SwiftUI
import GeorgeCore

/// A partner's avatar: George's figure or a symbol on a circle in the person's colour. The figure
/// is never recoloured: George's tile fills the circle and the colour is a ring around it.
struct PartnerAvatarView: View {
    let avatar: ProfileAvatar
    var size: CGFloat = 40
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            switch avatar.kind {
            case .buddy:
                // The tile's transparent rounded corners fall outside the circle, so it reads as one
                // round avatar like the symbol ones.
                Image(decorative: "GeorgeBuddy")
                    .renderingMode(.original)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: size, height: size)
                Circle().strokeBorder(avatar.tint, lineWidth: min(3, max(1.5, size * 0.05)))
            case .symbol:
                Circle().fill(avatar.tint)
                Image(systemName: avatar.name)
                    .font(.system(size: size * 0.44, weight: .semibold))
                    .foregroundStyle(avatar.ink(colorScheme))
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

extension ProfileAvatar {
    /// The colour token as one of the system's colours (no raw hex).
    var tint: Color { Self.tint(for: color) }

    /// The glyph on this avatar's colour (see `ink(for:_:)`).
    func ink(_ scheme: ColorScheme) -> Color { Self.ink(for: color, scheme) }

    static func tint(for token: String) -> Color {
        switch token {
        case "gold": return .yellow
        case "green": return .green
        case "teal": return .teal
        case "blue": return .blue
        case "violet": return .purple
        case "rose": return .pink
        case "slate": return .gray
        default: return .orange
        }
    }

    /// A symbol or check on a colour, at least 3 : 1 in light and dark: navy on the bright ember,
    /// gold, green and teal (6.9 : 1 and up), white on the deeper blue, violet, rose and slate
    /// (3.2 : 1 and up).
    static func ink(for token: String, _ scheme: ColorScheme) -> Color {
        switch token {
        case "blue", "violet", "rose", "slate": return .white
        // George's navy in both modes: the light mode's ink is the dark mode's label on the accent.
        default: return scheme == .dark ? Tone.onAccent : Ink.primary
        }
    }

    static func colorName(_ token: String) -> String {
        switch token {
        case "gold": return "Gold"
        case "green": return "Green"
        case "teal": return "Teal"
        case "blue": return "Blue"
        case "violet": return "Violet"
        case "rose": return "Rose"
        case "slate": return "Slate"
        default: return "Ember"
        }
    }
}

/// A member's avatar and name in one line ("You" for the viewer).
struct PartnerNameLabel: View {
    let content: PartnerCircleContent
    let user: String
    let me: String
    var size: CGFloat = 32

    var body: some View {
        HStack(spacing: Space.xs) {
            PartnerAvatarView(avatar: content.members[user]?.avatar ?? .default, size: size)
            Text(content.name(of: user, me: me))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Ink.primary)
                .lineLimit(1)
        }
    }
}
