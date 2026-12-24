import Foundation

// The conversation engine. It owns the history (append-only), sends requests, streams the answer,
// runs the app's tools and repeats until the model is done – with the API's rules for stop
// reasons, retries and fallbacks built in. It knows nothing about URLSession or SwiftUI: the
// transport is injected (BinisoftKit's `AIHTTPTransport`, or a fake in tests).
//
// Progress is reported as an `AsyncStream<AIEvent>` per turn; the last event is always
// `.finished(AITurnResult)`.

/// Settings of one conversation.
public struct AIConversationSettings: Sendable, Hashable {
    /// The model id the owner picked (from the Models API).
    public var model: String
    /// System prompt blocks. Byte-stable: no dates or times (see `AIPromptContext`).
    public var system: [String]
    public var maxTokens: Int
    /// nil leaves effort out.
    public var effort: AIEffort?
    /// nil leaves `thinking` out.
    public var thinkingDisplay: AIThinkingDisplay?
    /// Ask for server-side fallbacks on refusals (switched off per model when it rejects them).
    public var useFallbacks: Bool
    /// Tool rounds per user turn before the engine stops.
    public var maxToolRounds: Int
    /// `pause_turn` resumes per user turn.
    public var maxPauseResumes: Int
    public var retry: AIRetryPolicy

    public init(model: String, system: [String], maxTokens: Int = AIAPI.chatMaxTokens, effort: AIEffort? = .standard,
                thinkingDisplay: AIThinkingDisplay? = .summarized, useFallbacks: Bool = true, maxToolRounds: Int = 12,
                maxPauseResumes: Int = 5, retry: AIRetryPolicy = .standard) {
        self.model = model
        self.system = system
        self.maxTokens = maxTokens
        self.effort = effort
        self.thinkingDisplay = thinkingDisplay
        self.useFallbacks = useFallbacks
        self.maxToolRounds = maxToolRounds
        self.maxPauseResumes = maxPauseResumes
        self.retry = retry
    }

    /// These settings fitted to what the model says it supports (from the Models API): no
    /// adaptive thinking → no `thinking`; an effort level it lacks → the nearest lower one;
    /// `max_tokens` capped at the model's limit. Unknown capabilities change nothing.
    public func adapted(to model: AIModelInfo?) -> AIConversationSettings {
        guard let model else { return self }
        var copy = self
        if model.supportsAdaptiveThinking == false { copy.thinkingDisplay = nil }
        if let effort = copy.effort, model.supports(effort) == false {
            if model.supportsEffort == false {
                copy.effort = nil
            } else {
                let supported = (model.supportedEfforts ?? []).sorted { $0.rank < $1.rank }
                copy.effort = supported.last(where: { $0.rank < effort.rank }) ?? supported.first
            }
        }
        if let limit = model.maxOutputTokens, limit > 0 { copy.maxTokens = min(copy.maxTokens, limit) }
        return copy
    }
}

/// When a failed request is tried again.
public struct AIRetryPolicy: Sendable, Hashable {
    /// 5xx and overloaded (529 or a stream `overloaded_error`).
    public var serverRetries: Int
    /// Connection lost or timed out.
    public var connectionRetries: Int
    /// 429 (after `retry-after`).
    public var rateLimitRetries: Int
    /// Seconds before the first retry; doubled for each further one.
    public var baseDelay: Double
    /// A `retry-after` longer than this is reported instead of waited for.
    public var longestWait: Double

    public init(serverRetries: Int = 2, connectionRetries: Int = 1, rateLimitRetries: Int = 1,
                baseDelay: Double = 2, longestWait: Double = 60) {
        self.serverRetries = serverRetries
        self.connectionRetries = connectionRetries
        self.rateLimitRetries = rateLimitRetries
        self.baseDelay = baseDelay
        self.longestWait = longestWait
    }

    public static let standard = AIRetryPolicy()
}

/// Remembers which models reject the `fallbacks` parameter, so later requests leave it out.
public final class AIFallbackSupport: @unchecked Sendable {
    private let lock = NSLock()
    private var rejected: Set<String>
    private let onChange: (@Sendable (Set<String>) -> Void)?

    /// `onChange` persists the set (BinisoftKit keeps it in UserDefaults).
    public init(rejectedModels: Set<String> = [], onChange: (@Sendable (Set<String>) -> Void)? = nil) {
        rejected = rejectedModels
        self.onChange = onChange
    }

    public var rejectedModels: Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return rejected
    }

    public func allowsFallbacks(for model: String) -> Bool {
        !rejectedModels.contains(model)
    }

    public func markRejected(_ model: String) {
        lock.lock()
        let inserted = rejected.insert(model).inserted
        let snapshot = rejected
        lock.unlock()
        if inserted { onChange?(snapshot) }
    }
}

/// What the app hears during a turn.
public enum AIEvent: Sendable, Hashable {
    /// A request went out. Round 1 is the first answer of the turn; later rounds follow tool results.
    case requestStarted(round: Int)
    /// The model started answering (`model`: who answers).
    case answerStarted(model: String?)
    case textDelta(String)
    /// A piece of the readable thinking summary ("Thinking…" in the UI).
    case thinkingDelta(String)
    case toolUseStarted(id: String, name: String)
    case blockFinished(type: String)
    /// The requested model declined and another one continues.
    case fallback(from: String?, to: String?)
    /// A request failed and is sent again after `delay` seconds. `discardPartial`: drop what this
    /// round streamed so far – it streams again.
    case retrying(AIError, delay: Double, discardPartial: Bool)
    case toolStarted(AIToolCall)
    case toolFinished(AIToolCall, AIToolResult)
    /// The history grew by this message – save the transcript here.
    case messageAdded(AIMessage)
    /// Tokens of one answer (also passed to `onUsage`).
    case usage(model: String, tokens: AITokenCount)
    /// Always the last event of a turn.
    case finished(AITurnResult)
}

/// How a turn ended.
public enum AITurnEnding: Sendable, Hashable {
    case completed
    /// Cut off at `max_tokens` – offer "Continue".
    case cutOff
    /// Declined. Nothing of that answer was kept and none of its tools ran.
    case refused
    /// The conversation no longer fits – suggest a new chat.
    case contextFull
    /// Too many tool rounds in one turn – offer "Continue".
    case toolLimit
    /// The person stopped it.
    case cancelled
    case failed(AIError)

    /// The error to show (`AIErrorCard`), if the turn ended with one.
    public var error: AIError? {
        switch self {
        case .refused: .refused
        case .contextFull: .contextTooLong
        case .failed(let error): error
        default: nil
        }
    }

    /// A calm sentence for the chat; nil when the turn simply completed.
    public var message: String? {
        switch self {
        case .completed: nil
        case .cutOff: "The answer got very long and was cut off. Tap Continue for the rest."
        case .refused: AIError.refused.message
        case .contextFull: AIError.contextTooLong.message
        case .toolLimit: "Claude took many steps for this and paused. Tap Continue to let it finish."
        case .cancelled: "Stopped."
        case .failed(let error): error.message
        }
    }

    /// "Continue" makes sense.
    public var canContinue: Bool { self == .cutOff || self == .toolLimit }
}

/// The result of a turn.
public struct AITurnResult: Sendable, Hashable {
    public var ending: AITurnEnding
    /// False when the turn's user message was taken back because nothing was answered (error,
    /// refusal, stop): put the text back into the input field.
    public var keptUserMessage: Bool
    /// The model that answered last.
    public var model: String?
    /// Tokens of this turn.
    public var usage: AITokenCount

    public init(ending: AITurnEnding, keptUserMessage: Bool, model: String? = nil, usage: AITokenCount = AITokenCount()) {
        self.ending = ending
        self.keptUserMessage = keptUserMessage
        self.model = model
        self.usage = usage
    }
}

/// A conversation with the model: history, request loop, tools.
///
///     let conversation = AIConversation(settings: settings, toolbox: tools, transport: AIHTTPTransport(),
///                                       apiKey: { AIKeychain.read() })
///     for await event in conversation.send("How was my week?") {
///         switch event {
///         case .textDelta(let text): answer += text
///         case .finished(let result): …
///         default: break
///         }
///     }
///
/// The history is append-only: earlier messages are never edited, reordered or dropped (the API
/// checks this for thinking blocks). When nothing of a turn was answered, its user message is
/// taken back, so the history stays valid and the draft can be offered again.
public actor AIConversation {
    public private(set) var history: [AIMessage]
    public private(set) var settings: AIConversationSettings
    public private(set) var isRunning = false

    private let toolbox: (any AIToolbox)?
    private let toolSpecs: [AIToolSpec]
    private let transport: any AITransport
    private let apiKey: @Sendable () -> String?
    private let permission: @Sendable () -> AIError?
    private let fallbackSupport: AIFallbackSupport
    private let onUsage: (@Sendable (String, AITokenCount) -> Void)?
    private let sleep: @Sendable (Double) async throws -> Void

    private var runningTask: Task<Void, Never>?
    private var output: AsyncStream<AIEvent>.Continuation?
    private var pendingUserMessage: AIMessage?
    private var committedInTurn = false
    private var streamedThisAttempt = false
    private var turnModel: String?
    private var turnUsage = AITokenCount()

    public static let defaultSleep: @Sendable (Double) async throws -> Void = { seconds in
        try await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
    }

    /// - Parameters:
    ///   - apiKey: read for every request (from the Keychain); nil fails the turn with `.noKey`.
    ///   - permission: asked before every request; an error (`.noConsent` once the person turned
    ///     "Send data to Anthropic" off) fails the turn and nothing is sent. `AIService` passes the
    ///     stored consent here.
    ///   - onUsage: called with the model id and tokens of every answer.
    ///   - sleep: waits between retries (tests pass one that doesn't wait).
    public init(settings: AIConversationSettings, toolbox: (any AIToolbox)? = nil, transport: any AITransport,
                history: [AIMessage] = [], fallbackSupport: AIFallbackSupport = AIFallbackSupport(),
                apiKey: @escaping @Sendable () -> String?, permission: @escaping @Sendable () -> AIError? = { nil },
                onUsage: (@Sendable (String, AITokenCount) -> Void)? = nil,
                sleep: @escaping @Sendable (Double) async throws -> Void = AIConversation.defaultSleep) {
        self.settings = settings
        self.toolbox = toolbox
        toolSpecs = toolbox?.specs ?? []
        self.transport = transport
        self.history = history
        self.fallbackSupport = fallbackSupport
        self.apiKey = apiKey
        self.permission = permission
        self.onUsage = onUsage
        self.sleep = sleep
    }

    // MARK: Public

    /// Sends the person's message (content blocks) and runs the turn.
    /// Empty `blocks` continue after a turn that ended with tool results.
    public nonisolated func send(_ blocks: [AIJSON]) -> AsyncStream<AIEvent> {
        let (stream, continuation) = AsyncStream<AIEvent>.makeStream(bufferingPolicy: .unbounded)
        Task { await self.start(blocks, continuation) }
        return stream
    }

    /// Sends text. `context` lines (e.g. `AIPromptContext.now()`) go first in the same message.
    public nonisolated func send(_ text: String, context: [String] = []) -> AsyncStream<AIEvent> {
        var blocks = context.filter { !$0.isEmpty }.map(AIBlock.text)
        blocks.append(AIBlock.text(text))
        return send(blocks)
    }

    /// "Continue" after a cut-off answer or a paused tool loop.
    public nonisolated func continueAnswer() -> AsyncStream<AIEvent> {
        send("Please continue exactly where you stopped.")
    }

    /// Stops the running turn. What was answered so far stays; a half-streamed answer doesn't.
    public func cancel() {
        runningTask?.cancel()
    }

    /// Takes the model, effort and limits of `newSettings` for the next turns. The system prompt
    /// stays as it is: it is cached, and earlier thinking is bound to it.
    public func update(from newSettings: AIConversationSettings) {
        var next = newSettings
        next.system = settings.system
        settings = next
    }

    // MARK: Turn

    private enum Attempt: Sendable {
        case message(AIAssembledMessage)
        case failed(AIError)
        case cancelled
    }

    private struct FallbacksRejected: Error {}

    private func start(_ blocks: [AIJSON], _ continuation: AsyncStream<AIEvent>.Continuation) {
        guard !isRunning else {
            continuation.yield(.finished(AITurnResult(ending: .failed(.busy), keptUserMessage: false)))
            continuation.finish()
            return
        }
        isRunning = true
        output = continuation
        let task = Task { await self.runTurn(blocks) }
        runningTask = task
        continuation.onTermination = { termination in
            if case .cancelled = termination { task.cancel() }
        }
    }

    private func runTurn(_ blocks: [AIJSON]) async {
        let startCount = history.count
        pendingUserMessage = nil
        committedInTurn = false
        turnModel = nil
        turnUsage = AITokenCount()
        AppLog.info("AI turn: \(settings.model), \(history.count) messages, \(toolSpecs.count) tools", category: "ai")

        let ending = await perform(blocks)

        var kept = true
        if !blocks.isEmpty, !committedInTurn {
            if history.count > startCount { history.removeSubrange(startCount...) }
            kept = false
        }
        switch ending {
        case .completed: AppLog.info("AI turn finished", category: "ai")
        case .failed(let error): AppLog.warning("AI turn failed: \(error.logDescription)", category: "ai")
        default: AppLog.notice("AI turn ended: \(ending)", category: "ai")
        }
        output?.yield(.finished(AITurnResult(ending: ending, keptUserMessage: kept, model: turnModel, usage: turnUsage)))
        output?.finish()
        output = nil
        pendingUserMessage = nil
        isRunning = false
        runningTask = nil
    }

    private func perform(_ blocks: [AIJSON]) async -> AITurnEnding {
        if !blocks.isEmpty {
            let message = AIMessage(role: .user, content: blocks)
            pendingUserMessage = message
            history.append(message)
        } else if history.last?.role != .user {
            return .failed(.badRequest(detail: "nothing to send"))
        }
        guard !settings.model.isEmpty else { return .failed(.noModel) }

        var round = 0
        var toolRounds = 0
        var pauses = 0
        var schemaRetries = 0
        while true {
            if Task.isCancelled { return .cancelled }
            round += 1
            emit(.requestStarted(round: round))
            let message: AIAssembledMessage
            switch await requestWithRetries() {
            case .cancelled: return .cancelled
            case .failed(let error): return .failed(error)
            case .message(let answer): message = answer
            }
            recordUsage(of: message)
            let content = message.historyContent
            AppLog.info("AI answer \(round): \(message.stopReason.rawValue), \(message.toolCalls.count) tool calls", category: "ai")

            switch message.stopReason {
            case .refusal:
                return .refused
            case .contextWindowExceeded:
                return .contextFull
            case .schemaEnforcementFailed:
                guard schemaRetries < 1 else { return .failed(.badResponse(detail: "output never matched its schema")) }
                schemaRetries += 1
            case .pauseTurn:
                guard !content.isEmpty, pauses < settings.maxPauseResumes else {
                    return .failed(.badResponse(detail: "the answer stayed paused"))
                }
                pauses += 1
                commit(AIMessage(role: .assistant, content: content))
            case .toolUse where !message.toolCalls.isEmpty:
                commit(AIMessage(role: .assistant, content: content))
                guard toolRounds < settings.maxToolRounds else {
                    answerWithoutRunning(message.toolCalls, reason: "Not run: too many tool calls in one turn. Answer with what you have so far.")
                    return .toolLimit
                }
                toolRounds += 1
                let results = await runTools(message.toolCalls)
                commit(AIMessage(role: .user, content: results))
                if Task.isCancelled { return .cancelled }
            case .maxTokens:
                // A thinking block cut off before its signature can't be sent back.
                let kept = content.filter { $0.blockType != "thinking" || !($0["signature"]?.stringValue ?? "").isEmpty }
                guard !kept.isEmpty else { return committedInTurn ? .cutOff : .failed(.badResponse(detail: "cut off before any output")) }
                commit(AIMessage(role: .assistant, content: kept))
                answerWithoutRunning(message.toolCalls, reason: "Not run: the answer was cut off before this call was complete.")
                return .cutOff
            default:
                guard !content.isEmpty else {
                    return committedInTurn ? .completed : .failed(.badResponse(detail: "empty answer"))
                }
                commit(AIMessage(role: .assistant, content: content))
                answerWithoutRunning(message.toolCalls, reason: "Not run: the answer ended without waiting for tool results.")
                return .completed
            }
        }
    }

    // MARK: Requests

    private func requestWithRetries() async -> Attempt {
        var serverRetries = 0
        var connectionRetries = 0
        var rateLimitRetries = 0
        while true {
            if Task.isCancelled { return .cancelled }
            // Asked before every request, also mid-turn: turning sending off stops the next one.
            if let blocked = permission() { return .failed(blocked) }
            guard let key = apiKey(), !key.isEmpty else { return .failed(.noKey) }
            let fallbacks = settings.useFallbacks && fallbackSupport.allowsFallbacks(for: settings.model)
            let request = AIRequest(model: settings.model, maxTokens: settings.maxTokens, system: settings.system,
                                    messages: history, tools: toolSpecs, thinkingDisplay: settings.thinkingDisplay,
                                    effort: settings.effort, stream: true, fallbacks: fallbacks)
            streamedThisAttempt = false
            let failure: AIError
            do {
                return .message(try await streamOnce(request.httpRequest(apiKey: key), withFallbacks: fallbacks))
            } catch is FallbacksRejected {
                fallbackSupport.markRejected(settings.model)
                AppLog.notice("AI: this model doesn't take server-side fallbacks – sending without them", category: "ai")
                continue
            } catch let error as AIError {
                failure = error
            } catch {
                if Task.isCancelled || error is CancellationError { return .cancelled }
                failure = .transport(detail: String(describing: error))
            }
            if Task.isCancelled { return .cancelled }

            var delay: Double?
            switch failure {
            case .rateLimited(let retryAfter):
                let wait = retryAfter ?? settings.retry.baseDelay
                if rateLimitRetries < settings.retry.rateLimitRetries, wait <= settings.retry.longestWait {
                    rateLimitRetries += 1
                    delay = wait
                }
            case .overloaded, .server:
                if failure.isTransient, serverRetries < settings.retry.serverRetries {
                    delay = settings.retry.baseDelay * Double(1 << serverRetries)
                    serverRetries += 1
                }
            case .connectionLost, .timedOut:
                if connectionRetries < settings.retry.connectionRetries {
                    delay = settings.retry.baseDelay
                    connectionRetries += 1
                }
            default:
                break
            }
            guard let delay else { return .failed(failure) }
            AppLog.warning("AI: \(failure.logDescription) – trying again in \(Int(delay.rounded())) s", category: "ai")
            emit(.retrying(failure, delay: delay, discardPartial: streamedThisAttempt))
            do {
                try await sleep(delay)
            } catch {
                return .cancelled
            }
        }
    }

    private func streamOnce(_ request: AIHTTPRequest, withFallbacks: Bool) async throws -> AIAssembledMessage {
        let response = try await transport.stream(request)
        guard (200..<300).contains(response.status) else {
            var body = ""
            do {
                for try await line in response.lines {
                    body += line + "\n"
                    if body.utf8.count > 65_536 { break }
                }
            } catch {
                // The status alone still says what went wrong.
            }
            let errorBody = AIAPIErrorBody(status: response.status, body: Data(body.utf8))
            if withFallbacks, errorBody.rejectsFallbacks { throw FallbacksRejected() }
            throw AIError.from(errorBody, retryAfter: AIError.retryAfter(from: response.headers))
        }
        var parser = AISSEParser()
        var assembler = AIMessageAssembler()
        for try await line in response.lines {
            try Task.checkCancellation()
            guard let event = try parser.feed(line) else { continue }
            for update in assembler.apply(event) { forward(update) }
            if assembler.isComplete { break }
        }
        try Task.checkCancellation()
        return try assembler.finish()
    }

    private func forward(_ update: AIStreamUpdate) {
        switch update {
        case .started(let model):
            if let model { turnModel = model }
            emit(.answerStarted(model: model))
        case .textDelta(let text):
            streamedThisAttempt = true
            emit(.textDelta(text))
        case .thinkingDelta(let text):
            streamedThisAttempt = true
            emit(.thinkingDelta(text))
        case .toolUseStarted(let id, let name):
            streamedThisAttempt = true
            emit(.toolUseStarted(id: id, name: name))
        case .blockFinished(let type):
            emit(.blockFinished(type: type))
        case .fallback(let from, let to):
            if let to { turnModel = to }
            AppLog.notice("AI: another model continued after a decline", category: "ai")
            emit(.fallback(from: from, to: to))
        }
    }

    // MARK: Tools

    private func runTools(_ calls: [AIToolCall]) async -> [AIJSON] {
        guard let toolbox else {
            return calls.map { AIBlock.toolResult(id: $0.id, .error("No tools are available in this chat.")) }
        }
        var results: [String: AIToolResult] = [:]
        var concurrent: [AIToolCall] = []
        var ordered: [AIToolCall] = []
        for call in calls {
            emit(.toolStarted(call))
            if toolbox.tool(named: call.name)?.runsConcurrently ?? true {
                concurrent.append(call)
            } else {
                ordered.append(call)
            }
        }
        if !concurrent.isEmpty {
            await withTaskGroup(of: (AIToolCall, AIToolResult).self) { group in
                for call in concurrent {
                    group.addTask { (call, await toolbox.execute(call)) }
                }
                for await (call, result) in group {
                    results[call.id] = result
                    emit(.toolFinished(call, result))
                }
            }
        }
        for call in ordered {
            let result: AIToolResult
            if Task.isCancelled {
                result = .error("Not run: the person stopped the answer.")
            } else {
                result = await toolbox.execute(call)
            }
            results[call.id] = result
            emit(.toolFinished(call, result))
        }
        let failed = results.values.filter(\.isError).count
        AppLog.info("AI tools: \(calls.count) calls, \(failed) failed", category: "ai")
        return calls.map { AIBlock.toolResult(id: $0.id, results[$0.id] ?? .error("The tool didn't answer.")) }
    }

    /// Tool calls that won't run still need an answer, or the next request is invalid.
    private func answerWithoutRunning(_ calls: [AIToolCall], reason: String) {
        guard !calls.isEmpty else { return }
        commit(AIMessage(role: .user, content: calls.map { AIBlock.toolResult(id: $0.id, .error(reason)) }))
    }

    // MARK: Bookkeeping

    private func commit(_ message: AIMessage) {
        if !committedInTurn, let pending = pendingUserMessage { emit(.messageAdded(pending)) }
        committedInTurn = true
        history.append(message)
        emit(.messageAdded(message))
    }

    private func recordUsage(of message: AIAssembledMessage) {
        let model = message.model ?? settings.model
        turnUsage += message.usage
        let usage = message.usage
        AppLog.info("AI tokens: \(usage.input) in, \(usage.cacheRead) cached, \(usage.cacheWrite) cache-written, \(usage.output) out", category: "ai")
        onUsage?(model, usage)
        emit(.usage(model: model, tokens: usage))
    }

    private func emit(_ event: AIEvent) {
        guard let output else { return }
        if case .terminated = output.yield(event) { runningTask?.cancel() }
    }
}
