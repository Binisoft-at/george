import SwiftUI
import BinisoftKit
import GeorgeCore

/// The coach chat (George AI): what George says, the cards it proposes, the field at the bottom.
/// Needs a key, the consent and a model first – the kit's setup steps show in the chat until then.
/// iPhone and iPad as a sheet (`CoachChatSheet`), the Mac also in the main window's sidebar.
struct CoachChatView: View {
    var route: GeorgeAI.Route = .chat
    /// In a sheet: a Close button, and "Edit in preview" closes the sheet first.
    var inSheet = true

    @Environment(GeorgeAIModel.self) private var ai: GeorgeAIModel?
    @Environment(GeorgeStore.self) private var store
    @Environment(ExerciseLibrary.self) private var library
    @Environment(LiveWorkoutController.self) private var live
    @Environment(ToastCenter.self) private var toasts
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Prefs.buddyPresence) private var presence: BuddyPresence = .standard

    @State private var showChats = false
    @State private var showSettings = false
    @State private var problem: String?
    @FocusState private var fieldFocused: Bool

    static let starters = [
        "How was my week?",
        "Build me a 45-minute upper body workout",
        "Why is my bench stuck?",
        "Explain the Romanian deadlift",
    ]

    var body: some View {
        Group {
            if let ai {
                chat(ai)
                    .toolbar { toolbar(ai) }
                    .sheet(isPresented: $showChats) { CoachChatsSheet(ai: ai) }
                    .sheet(isPresented: $showSettings) { GeorgeAISettingsSheet() }
                    .onAppear {
                        // A key added or removed in another Binisoft app shows at once.
                        if !ai.isDemo { ai.service.reload() }
                        if ai.chat.items.isEmpty, ai.chat.route != route, !ai.isRunning { ai.newChat(route: route) }
                    }
            } else {
                MessageView(title: "George AI Isn't Ready", systemImage: "sparkles",
                            message: "Open George again to use the coach.")
            }
        }
        .navigationTitle(ai.map { $0.chat.route == .chat ? "George AI" : $0.chat.route.title } ?? "George AI")
        .inlineTitle()
        .background(Ground.page)
        .alert("Couldn't Add This", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    // MARK: The chat

    private func chat(_ ai: GeorgeAIModel) -> some View {
        let needsSetup = !ai.isReady
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    if ai.chat.items.isEmpty, !ai.isRunning {
                        CoachWelcome(route: ai.chat.route, showsFigure: presence.showsFigure && !needsSetup,
                                     isReady: !needsSetup) { text in ai.send(text) }
                    }
                    ForEach(Array(ai.chat.items.enumerated()), id: \.offset) { _, item in
                        row(item, ai: ai)
                    }
                    if ai.isRunning {
                        CoachLiveTurn(turn: ai.turn)
                    }
                    if let ending = ai.ending, !ai.isRunning {
                        endingCard(ending, ai: ai)
                    }
                    if ai.isReadOnly {
                        readOnlyCard(ai)
                    }
                    if needsSetup {
                        AISetupView(service: ai.service, appName: GeorgeAI.appName, sent: GeorgeAI.sent, notSent: GeorgeAI.notSent)
                    }
                    if ai.showTokenUse, ai.chatUsage.total > 0 {
                        Text("\(ai.chatUsage.total.formatted()) tokens in this chat")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(Ink.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    Color.clear
                        .frame(height: 1)
                        .id(Self.endID)
                }
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.m)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onAppear { proxy.scrollTo(Self.endID, anchor: .bottom) }
            .onChange(of: ai.revision) { _, _ in
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(Self.endID, anchor: .bottom) }
            }
            .modifier(CoachComposerPlacement(composer: CoachComposer(ai: ai, isDisabled: needsSetup || ai.isReadOnly,
                                                                     focus: $fieldFocused)))
        }
    }

    private static let endID = "george-coach-end"

    @ViewBuilder
    private func row(_ item: GeorgeAI.ChatItem, ai: GeorgeAIModel) -> some View {
        switch item {
        case .user(let text):
            CoachUserBubble(text: text)
        case .assistant(let text, _):
            if !text.isEmpty { CoachMarkdown(text: text) }
        case .proposal(let id):
            if let proposal = ai.proposal(id) {
                CoachProposalCard(proposal: proposal, unit: store.unit, isReadOnly: ai.isReadOnly,
                                  add: { add(proposal, ai: ai) },
                                  edit: { openPreview(proposal, ai: ai) },
                                  discard: { ai.decide(proposal.id, .discarded) })
            }
        case .review(let review):
            CoachReviewCard(review: review)
        case .error(let text):
            Label(text, systemImage: "exclamationmark.bubble")
                .font(.subheadline)
                .foregroundStyle(Tone.cautionText)
        case .activity(let text):
            Label(text, systemImage: "magnifyingglass")
                .font(.caption)
                .foregroundStyle(Ink.secondary)
        }
    }

    @ViewBuilder
    private func endingCard(_ ending: AITurnEnding, ai: GeorgeAIModel) -> some View {
        if let error = ending.error, ending != .refused {
            AIErrorCard(error, retry: { ai.retry() }, openSettings: { openSettings() }, newChat: { ai.newChat(route: ai.chat.route) })
        } else if ending.canContinue {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(ending.message ?? "George paused.")
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
                Button("Continue") { ai.continueAnswer() }
                    .buttonStyle(.georgeSecondary)
            }
        } else if let message = ending.message {
            Text(message)
                .font(.subheadline)
                .foregroundStyle(Ink.secondary)
        }
    }

    private func readOnlyCard(_ ai: GeorgeAIModel) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Label(ai.isHealthLocked ? "Apple Health values are off" : "From an earlier George",
                  systemImage: ai.isHealthLocked ? "heart.slash" : "clock.arrow.circlepath")
                .font(.cardTitle)
                .foregroundStyle(Ink.primary)
            Text(ai.isHealthLocked
                 ? "This chat has Apple Health values in it, and you've stopped sharing them – going on here would send them again. You can read it here; a new chat starts without them, and George gets the gist."
                 : "George has learned new things since this chat. You can read it here; to keep going, continue in a new chat – George gets the gist.")
                .font(.subheadline)
                .foregroundStyle(Ink.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Continue in a New Chat") { ai.continueInNewChat() }
                .buttonStyle(.georgeSecondary(.capsule, prominent: true))
        }
        .surface(Radius.tile, padding: Space.m)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private func toolbar(_ ai: GeorgeAIModel) -> some ToolbarContent {
        if inSheet {
            ToolbarItem(placement: .georgeLeading) {
                Button("Close") { dismiss() }
            }
        }
        ToolbarItem(placement: .georgeTrailing) {
            Menu {
                Button {
                    ai.newChat(route: .chat)
                    fieldFocused = true
                } label: {
                    Label("New Chat", systemImage: "square.and.pencil")
                }
                Button {
                    ai.newChat(route: .build)
                    fieldFocused = true
                } label: {
                    Label("Build a Workout", systemImage: "hammer")
                }
                Button {
                    ai.start(.weeklyReview)
                } label: {
                    Label("Review My Week", systemImage: "calendar")
                }
                .disabled(!ai.isReady || ai.isRunning)
                Divider()
                Button {
                    showChats = true
                } label: {
                    Label("Chats", systemImage: "clock")
                }
                Button {
                    openSettings()
                } label: {
                    Label("George AI Settings", systemImage: "gearshape")
                }
            } label: {
                Label("Chat Options", systemImage: "ellipsis.circle")
            }
        }
    }

    // MARK: Cards

    private func add(_ proposal: GeorgeAI.Proposal, ai: GeorgeAIModel) {
        switch proposal.payload {
        case .workout(let card):
            switch CoachApply.add(proposal, store: store, live: live) {
            case .success(let done):
                finish(done, proposal: proposal, ai: ai)
                if let start = done.start {
                    // Live mode opens once the sheet is gone (two presentations at once can fail on iOS).
                    if inSheet {
                        dismiss()
                        router.afterDismiss(start)
                    } else {
                        start()
                    }
                } else if card.saveAs == .todayOnly, inSheet {
                    dismiss()
                }
            case .failure(.needsPreview):
                openPreview(proposal, ai: ai)
            case .failure(.problem(let text)):
                problem = text
            }
        case .program:
            switch CoachApply.add(proposal, store: store, live: live) {
            case .success(let done):
                finish(done, proposal: proposal, ai: ai)
            case .failure(.needsPreview):
                openPreview(proposal, ai: ai)
            case .failure(.problem(let text)):
                problem = text
            }
        case .tutorial(let tutorial):
            finish(CoachApply.saveTutorial(tutorial, store: store, library: library), proposal: proposal, ai: ai)
        case .memoryNote(let note):
            finish(CoachApply.remember(note, model: ai), proposal: proposal, ai: ai)
        case .coachRules(let card):
            switch CoachApply.applyCoachRules(card, model: ai) {
            case .success(let done): finish(done, proposal: proposal, ai: ai)
            case .failure(.problem(let text)): problem = text
            case .failure(.needsPreview): break
            }
        case .setChange:
            // Set changes are live mode's chips only.
            break
        }
    }

    /// One toast with Undo; the decision goes back to George with the next message.
    private func finish(_ done: CoachApply.Done, proposal: GeorgeAI.Proposal, ai: GeorgeAIModel) {
        ai.decide(proposal.id, done.decision)
        let id = proposal.id
        let undo = done.undo
        toasts.show(done.message, symbol: done.symbol, undo: { [weak ai] in
            undo()
            ai?.decide(id, .undone)
        })
    }

    /// "Edit in preview": the card's CSV in George's import preview – pick the program, see every
    /// change, import from there.
    private func openPreview(_ proposal: GeorgeAI.Proposal, ai: GeorgeAIModel) {
        guard let url = CoachApply.previewFile(for: proposal) else {
            problem = "The preview couldn't be opened. Try Add, or ask George again."
            return
        }
        if inSheet {
            dismiss()
            router.afterDismiss {
                router.importURL = url
                router.showImport = true
            }
        } else {
            router.importURL = url
            router.showImport = true
        }
    }

    /// Settings → George AI over the chat (the key, the model, what George may read).
    private func openSettings() {
        showSettings = true
    }
}

// MARK: - Presenting

/// The chat in its own navigation stack (iPhone, iPad and Mac sheets).
struct CoachChatSheet: View {
    var route: GeorgeAI.Route = .chat
    @Environment(ToastCenter.self) private var toasts

    var body: some View {
        NavigationStack {
            CoachChatView(route: route, inSheet: true)
        }
        // Add, Start and the rest say so with Undo on the sheet itself (the root's toasts are behind it),
        // above the message field.
        .toasts(toasts, bottomPadding: 96)
        .macSheet(width: 640, height: 720)
    }
}

/// On the root view: shows the chat sheet whenever `GeorgeAIModel.present` asks for it, and the demo
/// screens `coach`, `coach-empty` and `ai-settings` (`-Demo -DemoScreen …`).
struct CoachChatPresenter: ViewModifier {
    @Environment(GeorgeAIModel.self) private var ai: GeorgeAIModel?
    @State private var showsDemoSettings = false

    func body(content: Content) -> some View {
        if let ai {
            content
                .sheet(isPresented: Binding(get: { ai.showsChat }, set: { ai.showsChat = $0 })) {
                    CoachChatSheet(route: ai.chat.route)
                }
                .sheet(isPresented: $showsDemoSettings) {
                    GeorgeAISettingsSheet()
                }
                .task { await openDemoScreen(ai) }
        } else {
            content
        }
    }

    private func openDemoScreen(_ ai: GeorgeAIModel) async {
        guard ai.isDemo, let screen = LaunchOptions.current.screen,
              ["coach", "coach-empty", "ai-settings"].contains(screen) else { return }
        // After the root view is up (a sheet asked for during launch doesn't show).
        try? await Task.sleep(nanoseconds: 800_000_000)
        if screen == "ai-settings" {
            showsDemoSettings = true
        } else {
            ai.showsChat = true
        }
    }
}

// MARK: - Rows

/// A new chat: George says hello, and four questions to start with.
private struct CoachWelcome: View {
    let route: GeorgeAI.Route
    let showsFigure: Bool
    let isReady: Bool
    let send: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .center, spacing: Space.s) {
                if showsFigure {
                    BuddyAvatar(height: 56)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.heroTitle)
                        .foregroundStyle(Ink.primary)
                        .accessibilityAddTraits(.isHeader)
                    Text(subtitle)
                        .font(.subheadline)
                        .foregroundStyle(Ink.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if isReady, route == .chat || route == .build {
                VStack(alignment: .leading, spacing: Space.xs) {
                    ForEach(CoachChatView.starters, id: \.self) { starter in
                        Button {
                            send(starter)
                        } label: {
                            HStack(spacing: Space.xs) {
                                Text(starter)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(Ink.primary)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: Space.xs)
                                Image(systemName: "arrow.up.circle")
                                    .foregroundStyle(Tone.accent)
                                    .accessibilityHidden(true)
                            }
                            .padding(.horizontal, Space.m)
                            .padding(.vertical, Space.s)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Ground.card, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.top, Space.s)
    }

    private var title: String {
        switch route {
        case .build: return "Let's build a workout"
        case .tutorial: return "Let's learn a lift"
        case .weeklyReview: return "Your week"
        case .postWorkout: return "Your workout"
        default: return "Hi, I'm George"
        }
    }

    private var subtitle: String {
        switch route {
        case .build: return "Say how long, what you want to train and what you have. I'll make a card you can add."
        case .tutorial: return "Name an exercise and I'll walk you through it."
        default: return "Ask me about your training. I read your workouts in George; anything I suggest waits for your OK."
        }
    }
}

private struct CoachUserBubble: View {
    let text: String

    var body: some View {
        HStack {
            Spacer(minLength: Space.xl)
            Text(text)
                .font(.body)
                .foregroundStyle(Ink.primary)
                .textSelection(.enabled)
                .padding(.horizontal, Space.s + 2)
                .padding(.vertical, Space.xs + 2)
                .background(Tone.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("You: \(text)")
    }
}

/// The answer that's coming: streamed text, or what George is doing.
private struct CoachLiveTurn: View {
    let turn: GeorgeAIModel.Turn

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if !turn.text.isEmpty {
                CoachMarkdown(text: turn.text)
            }
            HStack(spacing: Space.xs) {
                ProgressView()
                    .controlSize(.small)
                Text(stepText)
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
            }
            if let notice = turn.notice {
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(Tone.cautionText)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var stepText: String {
        switch turn.step {
        case .waiting: return "Asking George…"
        case .thinking: return "George is thinking…"
        case .writing: return "George is writing…"
        case .tools(let activity): return activity
        }
    }
}

/// Markdown-light: paragraphs, headings, bullets and numbered lines, with bold, italics and code
/// inline. Links stay text (George's answers don't need them).
struct CoachMarkdown: View {
    let text: String

    enum Block: Equatable {
        case heading(String)
        case bullet(String)
        case numbered(String, String)
        case paragraph(String)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(Array(Self.blocks(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let line):
                    Text(Self.inline(line))
                        .font(.cardTitle)
                        .padding(.top, 2)
                case .bullet(let line):
                    HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                        Text("•").foregroundStyle(Ink.secondary)
                        Text(Self.inline(line))
                    }
                case .numbered(let number, let line):
                    HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                        Text(number).monospacedDigit().foregroundStyle(Ink.secondary)
                        Text(Self.inline(line))
                    }
                case .paragraph(let line):
                    Text(Self.inline(line))
                }
            }
        }
        .font(.body)
        .foregroundStyle(Ink.primary)
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func blocks(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        func flush() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: " "))) }
            paragraph = []
        }
        for raw in text.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                flush()
            } else if line.hasPrefix("#") {
                flush()
                blocks.append(.heading(String(line.drop(while: { $0 == "#" })).trimmingCharacters(in: .whitespaces)))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                flush()
                blocks.append(.bullet(String(line.dropFirst(2))))
            } else if let dot = line.firstIndex(of: "."), line[..<dot].allSatisfy(\.isNumber), !line[..<dot].isEmpty,
                      line.index(after: dot) < line.endIndex, line[line.index(after: dot)] == " " {
                flush()
                blocks.append(.numbered(String(line[...dot]), String(line[line.index(dot, offsetBy: 2)...])))
            } else if line.hasPrefix("```") {
                continue
            } else {
                paragraph.append(line)
            }
        }
        flush()
        return blocks
    }

    static func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

// MARK: - Composer

private struct CoachComposer: View {
    let ai: GeorgeAIModel
    let isDisabled: Bool
    var focus: FocusState<Bool>.Binding

    var body: some View {
        @Bindable var ai = ai
        HStack(alignment: .bottom, spacing: Space.xs) {
            TextField(placeholder, text: $ai.draft, axis: .vertical)
                .lineLimit(1...5)
                .textFieldStyle(.plain)
                .focused(focus)
                // ⌘↩ below sends: the Workout menu's ⌘↩ gives way while this field has focus.
                .focusedValue(\.coachComposerFocused, true)
                .disabled(isDisabled)
                .onSubmit { send() }
                .padding(.horizontal, Space.s)
                .padding(.vertical, Space.xs + 2)
                .background(Ground.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            if ai.isRunning {
                Button {
                    ai.cancel()
                } label: {
                    Image(systemName: "stop.circle.fill")
                        .font(.title)
                        .foregroundStyle(Ink.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Stop")
            } else {
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title)
                        .foregroundStyle(canSend ? Tone.accent : Ink.tertiary)
                }
                .buttonStyle(.plain)
                .disabled(!canSend)
                .keyboardShortcut(.return, modifiers: .command)
                .accessibilityLabel("Send")
            }
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.xs)
    }

    private var placeholder: String {
        switch ai.chat.route {
        case .build: return "What should George build?"
        case .tutorial: return "Which exercise?"
        default: return "Ask George"
        }
    }

    private var canSend: Bool {
        !isDisabled && !ai.isRunning && !ai.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func send() {
        guard canSend else { return }
        ai.send()
    }
}

/// iOS: the field floats over the chat (the soft scroll edge); the Mac: a footer with its own bar.
private struct CoachComposerPlacement: ViewModifier {
    let composer: CoachComposer

    func body(content: Content) -> some View {
        #if os(macOS)
        content.safeAreaInset(edge: .bottom, spacing: 0) {
            composer
                .frame(maxWidth: .infinity)
                .background(.bar)
        }
        #else
        content.safeAreaBar(edge: .bottom) { composer }
        #endif
    }
}

// MARK: - Chats

/// This device's chats: open one, or swipe to delete.
struct CoachChatsSheet: View {
    let ai: GeorgeAIModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if ai.chats.isEmpty {
                    BuddyEmptyState(title: "No chats yet",
                                    message: "Chats stay on this device. Ask George something and it shows here.",
                                    systemImage: "bubble.left.and.bubble.right")
                } else {
                    List {
                        Section {
                            ForEach(ai.chats) { summary in
                                Button {
                                    ai.open(summary.id)
                                    dismiss()
                                } label: {
                                    CoachChatSummaryRow(summary: summary, isCurrent: summary.id == ai.chat.id)
                                }
                                .buttonStyle(.plain)
                                .swipeActions {
                                    Button(role: .destructive) {
                                        ai.delete(summary.id)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                                .contextMenu {
                                    Button(role: .destructive) {
                                        ai.delete(summary.id)
                                    } label: {
                                        Label("Delete Chat", systemImage: "trash")
                                    }
                                }
                            }
                        } footer: {
                            Text("Chats are kept on this device only – never in iCloud.")
                        }
                    }
                    .groundedListBackground()
                }
            }
            .navigationTitle("Chats")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .georgeTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .macSheet(width: 520, height: 560)
    }
}

private struct CoachChatSummaryRow: View {
    let summary: GeorgeAI.ChatSummary
    let isCurrent: Bool

    var body: some View {
        HStack(spacing: Space.s) {
            IconTile(symbol: symbol, tint: Tone.accent, size: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(summary.title.isEmpty ? summary.route.title : summary.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Ink.primary)
                    .lineLimit(2)
                HStack(spacing: Space.xs) {
                    Text(summary.updatedAt, format: .relative(presentation: .named))
                    if summary.pendingCards > 0 {
                        Text("· \(summary.pendingCards) waiting")
                    }
                    if summary.isReadOnly {
                        Text("· read only")
                    }
                }
                .font(.caption)
                .foregroundStyle(Ink.secondary)
            }
            Spacer(minLength: 0)
            if isCurrent {
                Image(systemName: "checkmark")
                    .foregroundStyle(Tone.accent)
                    .accessibilityLabel("Open now")
            }
        }
        .contentShape(Rectangle())
    }

    private var symbol: String {
        switch summary.route {
        case .build: return "hammer"
        case .weeklyReview: return "calendar"
        case .postWorkout: return "flag.checkered"
        case .tutorial: return "book.closed"
        case .live: return "figure.strengthtraining.traditional"
        case .chat: return "bubble.left.and.bubble.right"
        }
    }
}
