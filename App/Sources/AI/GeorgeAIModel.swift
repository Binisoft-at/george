import Foundation
import Observation
import BinisoftKit
import GeorgeCore

// George AI (2.0, docs/PLAN-2.0.md §3): the coach chat on the person's own Anthropic key, built on
// the kit's BinisoftAI (`AIService`, `AIConversation`). One model per app – it outlives the chat
// screen, so an answer keeps coming while the sheet is closed. Chats are device-only files
// (`CoachChatFiles`), never iCloud. GeorgeCore (`GeorgeAI`) holds the prompt, the tools, the
// proposals and their checks; the app answers the tools (`GeorgeToolbox`) and applies cards
// (`CoachApply`). Nothing runs on the watch.
//
// Nothing is sent without a key, the consent on this device and a chosen model. Apple Health values
// go to Claude only with "Share Apple Health values" on (a device switch, off by default); Nina and
// Thalia data only with their own device switches.

/// The coach chat: the chat on screen, the answer streaming in, the chat list and the settings.
@MainActor
@Observable
final class GeorgeAIModel {
    /// What the answer that is coming is doing right now.
    enum Step: Equatable {
        case waiting
        case thinking
        case writing
        /// A tool runs ("Reading workouts 1–7 Dec").
        case tools(String)
    }

    /// The turn in progress: streamed text and thinking, the step, a retry notice.
    struct Turn: Equatable {
        var text = ""
        var thinking = ""
        var step: Step = .waiting
        var notice: String?
    }

    /// Settings → George AI → "Show token use" (device-only).
    static let showTokensKey = "george.ai.showTokens"

    let service: AIService
    /// Demo and screenshots: made-up chats, nothing sent, nothing saved.
    let isDemo: Bool
    /// The live coach (phone and the Mac's workout window).
    let live = LiveCoachAI()

    @ObservationIgnored let store: GeorgeStore
    @ObservationIgnored let library: ExerciseLibrary
    @ObservationIgnored let health: HealthKitManager
    @ObservationIgnored let scores: FitnessScoreModel
    @ObservationIgnored let sisters: SisterData
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let files: CoachChatFiles
    @ObservationIgnored let analyticsCache = CoachAnalyticsCache()

    // MARK: Device-only switches

    /// "Share Apple Health values" – off until turned on, on this device only.
    var shareHealth: Bool {
        didSet {
            if !isDemo { defaults.set(shareHealth, forKey: GeorgeAI.DeviceKey.shareHealth) }
            guard oldValue != shareHealth else { return }
            if shareHealth {
                // A turn under way reads the switch live: its tools may send Health values from now on.
                if isRunning { chat.sharedHealth = true }
            } else {
                healthSharingStopped()
            }
        }
    }
    /// "Share Nina data" – on this device only.
    var shareNina: Bool {
        didSet { if !isDemo { defaults.set(shareNina, forKey: GeorgeAI.DeviceKey.shareNina) } }
    }
    /// "Share Thalia goals and Planbasis" – on this device only.
    var shareThalia: Bool {
        didSet { if !isDemo { defaults.set(shareThalia, forKey: GeorgeAI.DeviceKey.shareThalia) } }
    }
    /// The token line under each answer.
    var showTokenUse: Bool {
        didSet { if !isDemo { defaults.set(showTokenUse, forKey: Self.showTokensKey) } }
    }

    var sharing: GeorgeAI.Sharing {
        GeorgeAI.Sharing(healthValues: shareHealth, nina: shareNina, thalia: shareThalia)
    }

    // MARK: Synced settings (settings extras: every device the same)

    var replyLanguage: GeorgeAI.ReplyLanguage {
        get { store.settings.extras.aiReplyLanguage }
        set { updateExtras { $0.aiReplyLanguage = newValue } }
    }

    /// The automatic live cues turned on – none unless chosen.
    var liveCueTriggers: Set<GeorgeAI.CueTrigger> {
        get { store.settings.extras.aiLiveCueTriggers }
        set { updateExtras { $0.aiLiveCueTriggers = newValue } }
    }

    /// Finish asks George for a review by itself.
    var postWorkoutReview: Bool {
        get { store.settings.extras.aiPostWorkoutReview }
        set { updateExtras { $0.aiPostWorkoutReview = newValue } }
    }

    /// What George remembers, oldest first.
    var memoryNotes: [GeorgeAI.MemoryNote] { store.settings.extras.aiMemoryNotes }

    func updateExtras(_ change: (inout SettingsExtras) -> Void) {
        store.updateSettings { settings in
            var extras = settings.extras
            change(&extras)
            settings.extras = extras
        }
    }

    // MARK: The chat

    private(set) var chat: GeorgeAI.Chat
    /// This device's chats, newest first (the chat on screen too once it has words).
    private(set) var chats: [GeorgeAI.ChatSummary] = []
    private(set) var isRunning = false
    private(set) var turn = Turn()
    /// How the last turn ended, when it needs saying (an error, cut off, stopped).
    private(set) var ending: AITurnEnding?
    /// The text field.
    var draft = ""
    /// Moves on every change the chat's scroll position follows.
    private(set) var revision = 0
    /// Tokens of the chat on screen since it was opened here.
    private(set) var chatUsage = AITokenCount()
    /// The finished workout the review chat is about (`requestReview`).
    private(set) var reviewSessionID: UUID?

    @ObservationIgnored private var conversation: AIConversation?
    @ObservationIgnored private var task: Task<Void, Never>?
    /// The last question and the notes sent with it – put back when nothing was answered.
    @ObservationIgnored private var sent: (question: String?, notes: [String], contextSentAt: Date?, since: Date)?

    init(store: GeorgeStore, library: ExerciseLibrary, health: HealthKitManager, scores: FitnessScoreModel, sisters: SisterData,
         demo: Bool = false) {
        self.store = store
        self.library = library
        self.health = health
        self.scores = scores
        self.sisters = sisters
        isDemo = demo
        if demo {
            // Its own defaults, no keychain group and a transport that never reaches the network.
            let demoDefaults = UserDefaults(suiteName: "at.binisoft.george.demo.ai") ?? .standard
            defaults = demoDefaults
            service = AIService(appName: GeorgeAI.appName, consentVersion: GeorgeAI.consentVersion, defaults: demoDefaults,
                                identifiers: AppIdentifiers(info: [:]), transport: CoachDemoTransport())
            files = .none
            shareHealth = false
            shareNina = true
            shareThalia = true
            showTokenUse = false
            let screen = LaunchOptions.current.screen
            if screen == "coach-empty" {
                chat = GeorgeAI.Chat(route: .chat, model: "demo")
            } else {
                var demoChat = GeorgeAI.demoChat()
                // The screenshot shows the card before Add.
                if !demoChat.proposals.isEmpty { demoChat.proposals[0].state = .pending }
                chat = demoChat
            }
        } else {
            defaults = .standard
            service = AIService(appName: GeorgeAI.appName, consentVersion: GeorgeAI.consentVersion)
            files = .device()
            shareHealth = defaults.bool(forKey: GeorgeAI.DeviceKey.shareHealth)
            shareNina = defaults.bool(forKey: GeorgeAI.DeviceKey.shareNina)
            shareThalia = defaults.bool(forKey: GeorgeAI.DeviceKey.shareThalia)
            showTokenUse = defaults.bool(forKey: Self.showTokensKey)
            chat = GeorgeAI.Chat(route: .chat)
        }
        live.attach(model: self)
        reloadChats()
    }

    /// Ready to send: a key, the consent on this device and a model (always in the demo).
    var isReady: Bool { isDemo || service.readiness == .ready }

    /// A chat saved under another prompt or tool list, or one that sent Apple Health values while
    /// "Share Apple Health values" is off now (`isHealthLocked`): read it, continue in a new chat.
    var isReadOnly: Bool { chat.isReadOnly() || isHealthLocked }

    /// The chat on screen sent Apple Health values, and the switch is off now: its history would send
    /// them again with every message, so it isn't continued (a new chat starts without them).
    var isHealthLocked: Bool { chat.sharedHealth == true && !shareHealth }

    /// "Share Apple Health values" turned off: a chat that sent them stops here, and the live coach starts
    /// over without them.
    private func healthSharingStopped() {
        live.healthSharingStopped()
        guard chat.sharedHealth == true else { return }
        if isRunning, let conversation { Task { await conversation.cancel() } }
        conversation = nil
        revision += 1
    }

    /// The cards still waiting for Add or Discard in the chat on screen.
    var pendingCards: Int { chat.pendingProposals.count }

    // MARK: Sending

    /// Sends what the person wrote (the text field unless `text` is given).
    func send(_ text: String? = nil) {
        let question = (text ?? draft).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isRunning, !isReadOnly else { return }
        if text == nil || text == draft { draft = "" }
        let since = lastExchangeAt ?? chat.updatedAt
        chat.addUser(question)
        revision += 1
        if isDemo {
            demoReply()
            return
        }
        begin(question: question, since: since)
    }

    /// A new chat on `route`; one that starts by itself (post-workout and weekly reviews) sends its
    /// opening note at once – never shown as the person's words.
    func start(_ route: GeorgeAI.Route) {
        newChat(route: route)
        guard route.openingMessage != nil else { return }
        if isDemo {
            demoReply()
            return
        }
        begin(question: nil, since: Date())
    }

    /// "Ask George for a review" on the finish screen: a new review chat about that workout.
    func requestReview(sessionID: UUID) {
        if reviewSessionID == sessionID, chat.route == .postWorkout, isRunning || !chat.items.isEmpty { return }
        if isDemo {
            newChat(route: .postWorkout)
            reviewSessionID = sessionID
            if let review = GeorgeAI.publishReview(GeorgeAI.demoReviewInput).review { chat.addReview(review) }
            chat.addAssistant(GeorgeAI.demoAnswer(for: .postWorkout))
            revision += 1
            return
        }
        newChat(route: .postWorkout)
        reviewSessionID = sessionID
        // Which workout: the opening note says "just finished"; this names it (no Apple Health values).
        if let record = store.session(id: sessionID)?.record() {
            chat.pendingNotes.append("The workout to review: \(ExchangeDate.day(record.date, timeZone: .current)), "
                                     + GeorgeAI.loggedEvent(record) + ".")
        }
        begin(question: nil, since: Date())
    }

    /// The review of `sessionID`, once George has written it.
    func review(for sessionID: UUID) -> GeorgeAI.Review? {
        guard reviewSessionID == sessionID, chat.route == .postWorkout else { return nil }
        for item in chat.items.reversed() {
            if case .review(let review) = item { return review }
        }
        return nil
    }

    func cancel() {
        guard isRunning, let conversation else { return }
        Task { await conversation.cancel() }
    }

    /// Try Again after an error: the question that wasn't answered – or, when it was kept (the
    /// tools had answered), the rest of the answer, without sending the question twice.
    func retry() {
        guard !isRunning, !isReadOnly else { return }
        guard let sent else {
            guard keptUnanswered, let conversation = prepare() else { return }
            if chat.messages.last?.role == .user {
                // The tools answered, the assistant didn't yet: ask for the answer.
                run(conversation, route: chat.route) { $0.send([AIJSON]()) }
            } else {
                run(conversation, route: chat.route) { $0.continueAnswer() }
            }
            return
        }
        if let question = sent.question {
            if draft == question { draft = "" }
            if case .user(let last)? = chat.items.last, last == question {
                begin(question: question, since: sent.since)
            } else {
                chat.addUser(question)
                begin(question: question, since: sent.since)
            }
        } else {
            begin(question: nil, since: sent.since)
        }
    }

    /// Continue after a cut-off answer or too many tool rounds.
    func continueAnswer() {
        guard !isRunning, !isReadOnly, ending?.canContinue == true, let conversation = prepare() else { return }
        sent = nil
        run(conversation, route: chat.route) { $0.continueAnswer() }
    }

    private func begin(question: String?, since: Date) {
        guard let conversation = prepare() else {
            if let question, case .user(let last)? = chat.items.last, last == question {
                chat.items.removeLast()
                if draft.isEmpty { draft = question }
            }
            return
        }
        let route = chat.route
        let first = chat.contextSentAt == nil
        sent = (question, chat.pendingNotes, chat.contextSentAt, since)
        let text = question ?? route.openingMessage ?? GeorgeAI.note("Go on.")
        let chatID = chat.id
        run(conversation, route: route) { [weak self] conversation in
            guard let self, self.chat.id == chatID else { return AsyncStream { $0.finish() } }
            var context: [String]
            if first {
                context = self.pendingFirstContext ?? []
                self.pendingFirstContext = nil
            } else {
                context = GeorgeAI.laterContext(now: AIPromptContext.now(), since: self.events(since: since),
                                                notes: self.chat.pendingNotes)
                self.chat.pendingNotes = []
            }
            if self.refusedLast {
                context.append(GeorgeAI.refusedNote)
                self.refusedLast = false
            }
            return conversation.send(text, context: context)
        } prepare: { [weak self] in
            // The brief is built before the first message goes out (it reads Thalia off the main thread).
            guard let self, first, self.chat.id == chatID else { return }
            let brief = await self.brief(for: route, lastMessage: question)
            guard self.chat.id == chatID else { return }
            self.pendingFirstContext = [GeorgeAI.context(brief, now: AIPromptContext.now(), sharing: self.sharing)]
                + self.chat.takePendingNotes()
            self.chat.contextSentAt = Date()
        }
    }

    @ObservationIgnored private var pendingFirstContext: [String]?
    /// The last turn failed after its question was kept (tools had answered): Try Again continues it.
    @ObservationIgnored private var keptUnanswered = false
    /// The last answer was stopped by a safety classifier: the next message says so.
    @ObservationIgnored private var refusedLast = false
    /// When the last answer came in this session (what was logged since goes with the next message).
    @ObservationIgnored private var lastExchangeAt: Date?

    /// What happened since the last message ("you logged Upper A (52 min, 18 sets)").
    private func events(since date: Date) -> [String] {
        history().filter { $0.isCompleted && $0.date > date }.suffix(3).map(GeorgeAI.loggedEvent)
    }

    /// The conversation of the chat on screen, or nil with the reason shown (`ending`).
    private func prepare() -> AIConversation? {
        // Never a history with Apple Health values once the switch is off (the chat is read-only then).
        guard !isHealthLocked else {
            conversation = nil
            return nil
        }
        // From this turn on, the tools may read Apple Health: the chat remembers it.
        if sharing.healthValues { chat.sharedHealth = true }
        if let conversation { return conversation }
        do {
            let toolbox = makeToolbox(route: chat.route)
            let made = try service.makeConversation(system: GeorgeAI.system, toolbox: toolbox.tools, history: chat.messages)
            conversation = made
            return made
        } catch {
            ending = .failed(error as? AIError ?? .noModel)
            revision += 1
            return nil
        }
    }

    /// The toolbox of the chat on screen: its cards go into this chat (and only while it's on screen).
    private func makeToolbox(route: GeorgeAI.Route) -> GeorgeToolbox {
        let chatID = chat.id
        return GeorgeToolbox(model: self, route: route, sink: CoachCardSink(
            nextID: { [weak self] in self?.chat.nextProposalID ?? GeorgeAI.nextProposalID(after: []) },
            addProposal: { [weak self] proposal in
                guard let self, self.chat.id == chatID else { return }
                self.chat.addProposal(proposal)
                self.revision += 1
                self.save()
            },
            addReview: { [weak self] review in
                guard let self, self.chat.id == chatID else { return }
                self.chat.addReview(review)
                self.revision += 1
                self.save()
            }
        ))
    }

    /// The route's settings for the chosen model (effort, tokens, retries per route).
    func settings(for route: GeorgeAI.Route) -> AIConversationSettings? {
        guard let model = service.selectedModelID else { return nil }
        return route.settings(model: model, info: service.selectedModel)
    }

    private func run(_ conversation: AIConversation, route: GeorgeAI.Route,
                     _ start: @escaping @MainActor (AIConversation) -> AsyncStream<AIEvent>,
                     prepare: (@MainActor () async -> Void)? = nil) {
        isRunning = true
        ending = nil
        keptUnanswered = false
        turn = Turn()
        revision += 1
        let chatID = chat.id
        let settings = self.settings(for: route)
        task = Task { [weak self] in
            if let prepare { await prepare() }
            if let settings { await conversation.update(from: settings) }
            guard let self else { return }
            for await event in start(conversation) {
                guard self.chat.id == chatID else { continue }
                self.handle(event)
            }
        }
    }

    private func handle(_ event: AIEvent) {
        switch event {
        case .requestStarted:
            turn.notice = nil
            if turn.text.isEmpty { turn.step = .waiting }
        case .answerStarted:
            turn.step = .thinking
        case .thinkingDelta(let text):
            turn.thinking += text
            turn.step = .thinking
        case .textDelta(let text):
            turn.text += text
            turn.step = .writing
            revision += 1
        case .toolUseStarted(_, let name):
            turn.step = .tools(GeorgeAI.activity(name: name, input: .emptyObject))
        case .toolStarted(let call):
            turn.step = .tools(GeorgeAI.activity(name: call.name, input: call.input,
                                                 today: ExchangeDate.day(Date(), timeZone: .current)))
        case .retrying(let error, let delay, let discardPartial):
            if discardPartial {
                turn.text = ""
                turn.thinking = ""
            }
            turn.notice = "\(error.title) – trying again in \(Int(delay.rounded(.up))) s…"
        case .messageAdded(let message):
            chat.messages.append(message)
            if chat.model == nil { chat.model = service.selectedModelID }
            if message.role == .assistant {
                let thinking = message.thinkingSummary
                chat.addAssistant(message.text, thinking: thinking.isEmpty ? nil : thinking)
                turn.text = ""
                turn.thinking = ""
            }
            revision += 1
            save()
        case .usage(_, let tokens):
            chatUsage = chatUsage + tokens
        case .finished(let result):
            finish(result)
        case .toolFinished, .fallback, .blockFinished:
            break
        }
    }

    private func finish(_ result: AITurnResult) {
        isRunning = false
        turn = Turn()
        task = nil
        if !result.keptUserMessage, let sent {
            // Nothing was answered: the question goes back into the field, the context and the
            // notes wait for the next try.
            if let question = sent.question {
                if case .user(let last)? = chat.items.last, last == question { chat.items.removeLast() }
                if draft.isEmpty { draft = question }
            }
            chat.pendingNotes = sent.notes + chat.pendingNotes
            chat.contextSentAt = sent.contextSentAt
        } else if result.keptUserMessage {
            // The question (and its notes) are part of the chat now: Try Again asks for the rest.
            sent = nil
        }
        keptUnanswered = result.keptUserMessage && result.ending != .completed
        switch result.ending {
        case .completed:
            ending = nil
            sent = nil
            lastExchangeAt = Date()
        case .failed(let error):
            service.handle(error)
            ending = result.ending
        case .refused:
            ending = result.ending
            refusedLast = true
        default:
            ending = result.ending
        }
        if result.ending == .contextFull { conversation = nil }
        revision += 1
        save()
    }

    // MARK: Opening the chat

    /// The coach chat sheet is up (`CoachChatPresenter` on the root view).
    var showsChat = false

    /// Opens the chat sheet on `route`: a new chat unless the one on screen is that route and still
    /// empty; `prompt` is sent at once (the person's words, shown as theirs).
    func present(_ route: GeorgeAI.Route = .chat, prompt: String? = nil) {
        // Plain "Coach" keeps the chat on screen; a route or a prompt starts its own.
        let keep = (prompt == nil && (route == .chat || chat.route == route)) || (chat.items.isEmpty && chat.route == route)
        if !keep { newChat(route: route) }
        showsChat = true
        if let prompt {
            if isReady { send(prompt) } else { draft = prompt }
        }
    }

    /// "Ask George for a tutorial": a tutorial chat about one exercise (its library id goes along
    /// as a note, so the card saves into the right exercise).
    func askTutorial(name: String, exerciseID: String?) {
        newChat(route: .tutorial)
        if let exerciseID { chat.pendingNotes.append("The tutorial is for the library exercise \(exerciseID) (\(name)).") }
        let words = "Teach me the \(name) – setup, steps, cues and the usual mistakes."
        if isReady { send(words) } else { draft = words }
    }

    // MARK: Cards

    /// The person's decision on a card: the card's state, and the note for the next message.
    func decide(_ proposalID: String, _ decision: GeorgeAI.Decision) {
        _ = chat.decide(proposalID, decision)
        revision += 1
        save()
    }

    func proposal(_ id: String) -> GeorgeAI.Proposal? { chat.proposal(id) }

    // MARK: Chats

    /// A new, empty chat (the current one stays in the list).
    func newChat(route: GeorgeAI.Route = .chat) {
        cancelRunning()
        chat = GeorgeAI.Chat(route: route, model: isDemo ? "demo" : nil)
        conversation = nil
        ending = nil
        sent = nil
        keptUnanswered = false
        refusedLast = false
        lastExchangeAt = nil
        chatUsage = AITokenCount()
        reviewSessionID = nil
        revision += 1
    }

    /// Opens a past chat (read-only when it was saved under another prompt).
    func open(_ id: UUID) {
        guard id != chat.id, let saved = files.chat(id) else { return }
        cancelRunning()
        chat = saved
        conversation = nil
        ending = nil
        sent = nil
        keptUnanswered = false
        refusedLast = false
        lastExchangeAt = nil
        chatUsage = AITokenCount()
        reviewSessionID = nil
        revision += 1
    }

    /// "Continue in a new chat": a new chat that starts from what the old one was about.
    func continueInNewChat() {
        // George's last answer may name Apple Health values the person doesn't share any more.
        let carry = chat.carryOver(includesAnswer: !isHealthLocked)
        let route = chat.route == .live ? GeorgeAI.Route.chat : chat.route
        newChat(route: route)
        // Goes with the first message as an <app_note> (`takePendingNotes` wraps it).
        chat.pendingNotes = [carry]
    }

    func delete(_ id: UUID) {
        if id == chat.id { newChat(route: .chat) }
        files.delete(id)
        chats.removeAll { $0.id == id }
        reloadChats()
    }

    /// Settings → George AI → Delete All Chats.
    func deleteAllChats() {
        newChat(route: .chat)
        files.deleteAll()
        chats = []
        reloadChats()
    }

    /// How many chats this device keeps and their size.
    func storedChats() -> (count: Int, bytes: Int) { files.usage() }

    private func cancelRunning() {
        if let conversation, isRunning { Task { await conversation.cancel() } }
        task?.cancel()
        task = nil
        isRunning = false
        turn = Turn()
    }

    private func save() {
        guard !isDemo else { return }
        files.save(chat)
        updateChatList()
    }

    /// The chat on screen in the list (newest first) – without reading every file again.
    private func updateChatList() {
        guard !chat.items.isEmpty else { return }
        let summary = chat.summary
        var rows = chats.filter { $0.id != summary.id }
        rows.append(summary)
        chats = rows.sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Reads the list from disk (off the main thread: every file is decoded) and keeps the chat on screen in it.
    private func reloadChats() {
        if isDemo {
            chats = chat.items.isEmpty ? [] : [chat.summary]
            return
        }
        chatListLoad += 1
        let load = chatListLoad
        let files = self.files
        Task { [weak self] in
            let rows = await Task.detached(priority: .utility) { files.summaries() }.value
            guard let self, self.chatListLoad == load else { return }
            self.chats = rows
            self.updateChatList()
        }
    }

    /// Moves with every read of the list, so an older read never replaces a newer one.
    @ObservationIgnored private var chatListLoad = 0

    // MARK: Demo

    /// A canned answer: the route's demo line, and the demo cards where they fit. Never the network.
    private func demoReply() {
        let route = chat.route
        if route == .build || route == .chat, chat.proposals.isEmpty,
           let proposal = GeorgeAI.proposeWorkout(GeorgeAI.demoWorkoutInput, id: chat.nextProposalID, toolUseID: "demo-tool").proposal {
            chat.addAssistant(GeorgeAI.demoAnswer(for: .build))
            chat.addProposal(proposal)
        } else if route == .postWorkout || route == .weeklyReview, let review = GeorgeAI.publishReview(GeorgeAI.demoReviewInput).review {
            chat.addReview(review)
            chat.addAssistant(GeorgeAI.demoAnswer(for: route))
        } else {
            chat.addAssistant(GeorgeAI.demoAnswer(for: route))
        }
        revision += 1
        reloadChats()
    }
}

/// The demo's transport: never reaches the network.
struct CoachDemoTransport: AITransport {
    func send(_ request: AIHTTPRequest) async throws -> AIHTTPResponse {
        throw AIError.offline
    }

    func stream(_ request: AIHTTPRequest) async throws -> AIStreamingResponse {
        throw AIError.offline
    }
}

// MARK: - Muscle analytics for the AI

extension GeorgeAIModel {
    /// George's own load (no Apple Health workouts), kept for the model's life.
    func georgeAnalytics() -> MuscleAnalytics {
        if let made = analyticsCache.george { return made }
        let made = MuscleAnalytics(store: store, library: library, health: nil)
        analyticsCache.george = made
        return made
    }

    /// The load with "Count other sports" from Apple Health (only asked for with Health sharing on).
    func healthAnalytics() -> MuscleAnalytics? {
        guard !isDemo else { return nil }
        if let made = analyticsCache.health { return made }
        let made = MuscleAnalytics(store: store, library: library, health: health)
        analyticsCache.health = made
        return made
    }
}

/// The two engines the AI reads (George-only and with Apple Health), made when first asked for.
@MainActor
final class CoachAnalyticsCache {
    var george: MuscleAnalytics?
    var health: MuscleAnalytics?
}
