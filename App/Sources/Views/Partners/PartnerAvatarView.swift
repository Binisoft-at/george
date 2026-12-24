import SwiftUI
import GeorgeCore

/// A partner's avatar: George's figure or a symbol on a circle in the person's colour. The figure
/// is never recoloured – the colour is the circle behind it.
struct PartnerAvatarView: View {
    let avatar: ProfileAvatar
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            Circle().fill(avatar.tint.opacity(avatar.kind == .buddy ? 0.22 : 1))
            switch avatar.kind {
            case .buddy:
                Image(decorative: "GeorgeBuddy")
                    .renderingMode(.original)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .padding(size * 0.1)
            case .symbol:
                Image(systemName: avatar.name)
                    .font(.system(size: size * 0.44, weight: .semibold))
                    .foregroundStyle(.white)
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
