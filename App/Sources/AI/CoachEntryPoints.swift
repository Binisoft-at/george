import SwiftUI
import BinisoftKit
import GeorgeCore

/// Today's way into the coach (iPhone and iPad; the Mac also has the sidebar's "Coach"): George's
/// invitation while a chat is new, the chat to pick up again when one has words. Hidden without
/// George AI in the environment.
struct CoachTodayCard: View {
    @Environment(GeorgeAIModel.self) private var ai: GeorgeAIModel?

    var body: some View {
        if let ai {
            if ai.chat.items.isEmpty || ai.chat.route == .live {
                BuddyCard(.invitation, eyebrow: "Coach", title: "Ask George",
                          message: ai.isReady
                            ? "About your week, a stuck lift or a workout to build – anything George suggests waits for your OK."
                            : "Use your own Anthropic key to chat with George about your training.",
                          primary: BuddyAction(ai.isReady ? "Ask George" : "Set Up", systemImage: "sparkles") { ai.present(.chat) },
                          secondary: ai.isReady ? BuddyAction("Build a Workout", systemImage: "hammer") { ai.present(.build) } : nil)
            } else {
                BuddyCard(.reflection, eyebrow: "Coach", title: ai.chat.title.isEmpty ? "Your chat with George" : ai.chat.title,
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
