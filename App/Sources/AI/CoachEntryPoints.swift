import SwiftUI
import BinisoftKit
import GeorgeCore

/// Today's way into the coach (iPhone and iPad; the Mac also has the sidebar's "George AI"): the invitation
/// while a chat is new, the chat to pick up again when one has words. George AI's sparkles in a tinted
/// tile, not George's figure – the hero already has him (one George per screen). Hidden without George
/// AI in the environment.
struct CoachTodayCard: View {
    @Environment(GeorgeAIModel.self) private var ai: GeorgeAIModel?

    var body: some View {
        if let ai {
            if ai.chat.items.isEmpty || ai.chat.route == .live {
                card(title: "Ask George",
                     message: ai.isReady
                        ? "About your week, a stuck lift or a workout to build – anything George suggests waits for your OK."
                        : "Use your own Anthropic key to chat with George about your training.",
                     primary: BuddyAction(ai.isReady ? "Ask George" : "Set Up", systemImage: "sparkles") { ai.present(.chat) },
                     secondary: ai.isReady ? BuddyAction("Build a Workout", systemImage: "hammer") { ai.present(.build) } : nil)
            } else {
                card(title: ai.chat.title.isEmpty ? "Your chat with George" : ai.chat.title,
                     message: ai.pendingCards > 0
                        ? (ai.pendingCards == 1 ? "1 card is waiting for you." : "\(ai.pendingCards) cards are waiting for you.")
                        : "Pick up where you left off.",
                     primary: BuddyAction("Continue", systemImage: "bubble.left.and.bubble.right") { ai.present(.chat) },
                     secondary: BuddyAction("New Chat", systemImage: "square.and.pencil") {
                         ai.newChat(route: .chat)
                         ai.present(.chat)
                     })
            }
        }
    }

    private func card(title: String, message: String, primary: BuddyAction, secondary: BuddyAction?) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .top, spacing: Space.s) {
                IconTile(symbol: "sparkles", tint: Tone.accent, size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Eyebrow(text: "George AI")
                    Text(title)
                        .font(.cardTitle)
                        .foregroundStyle(Ink.primary)
                        .lineLimit(2)
                        .accessibilityAddTraits(.isHeader)
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(Ink.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Space.xxs)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
            // Accent labels, not a fill: the hero's Start stays Today's one primary.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Space.xs) { buttons(primary: primary, secondary: secondary) }
                VStack(spacing: Space.xs) { buttons(primary: primary, secondary: secondary, shape: .rounded) }
            }
        }
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }

    @ViewBuilder
    private func buttons(primary: BuddyAction, secondary: BuddyAction?, shape: SecondaryButtonStyle.Shape = .capsule) -> some View {
        Button(action: primary.perform) { label(primary) }
            .buttonStyle(.georgeSecondary(shape, prominent: true))
        if let secondary {
            Button(action: secondary.perform) { label(secondary) }
                .buttonStyle(.georgeSecondary(shape))
        }
    }

    @ViewBuilder
    private func label(_ action: BuddyAction) -> some View {
        if let symbol = action.systemImage {
            Label(action.title, systemImage: symbol)
        } else {
            Text(action.title)
        }
    }
}

/// A toolbar button that opens the coach (Today on iPhone and iPad).
struct CoachToolbarButton: View {
    @Environment(GeorgeAIModel.self) private var ai: GeorgeAIModel?

    var body: some View {
        if let ai {
            Button {
                ai.present(.chat)
            } label: {
                Image(systemName: "sparkles")
            }
            .accessibilityLabel("Ask George")
            // ⌘J is the Go menu's Ask George… (GeorgeCommands) – one shortcut, not two.
            .help("Ask George (⌘J)")
        }
    }
}
