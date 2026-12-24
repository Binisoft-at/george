import Foundation

/// Everything that can go wrong with an AI request, with plain-English texts for the person.
/// Raw API JSON is never shown; `logDescription` (for AppLog) carries the technical detail with
/// any key-like text removed.
public enum AIError: Error, Sendable, Hashable {
    /// No API key saved yet.
    case noKey
    /// No model chosen yet.
    case noModel
    /// The person hasn't agreed to send data to the AI.
    case noConsent
    /// 401: the key is wrong, revoked or deleted.
    case invalidKey
    /// No credit left on the Claude Console account (402, or the "credit balance" 400).
    case noCredit
    /// The account's monthly spend limit is reached (429 `enforced_spend_limit_reached`).
    case spendLimitReached
    /// 403: the key may not do this (workspace or organization settings).
    case permissionDenied
    /// 429: too many requests right now.
    case rateLimited(retryAfter: Double?)
    /// 529 or an overloaded stream: the API is busy.
    case overloaded
    /// 5xx: a problem on Anthropic's side.
    case server(status: Int)
    /// 404: the chosen model doesn't exist (any more) for this key.
    case badModel
    /// 413: the request is too large.
    case requestTooLarge
    /// The conversation no longer fits into the model's context.
    case contextTooLong
    /// Claude declined to answer (a `refusal` stop).
    case refused
    /// Another 400. `detail` is the API's message (log only).
    case badRequest(detail: String?)
    /// No internet connection.
    case offline
    /// The connection broke during the answer.
    case connectionLost
    /// No answer in time.
    case timedOut
    /// The answer couldn't be read (broken stream, unexpected data).
    case badResponse(detail: String?)
    /// A turn is already running in this conversation.
    case busy
    /// Another network problem (detail for the log).
    case transport(detail: String)

    /// What the person can do about it.
    public enum Action: Sendable, Hashable {
        case none
        /// Settings → AI (key, consent).
        case openSettings
        /// Pick another model.
        case chooseModel
        /// Add credit or raise the limit in the Claude Console.
        case openConsole
        /// Try again (same draft).
        case retry
        /// Start a new chat.
        case newChat
    }

    public var title: String {
        switch self {
        case .noKey: "No API key yet"
        case .noModel: "Choose a model"
        case .noConsent: "AI is off"
        case .invalidKey: "The API key isn't valid"
        case .noCredit: "No credit left"
        case .spendLimitReached: "Monthly limit reached"
        case .permissionDenied: "Not allowed for this key"
        case .rateLimited: "Too many requests"
        case .overloaded: "Claude is busy"
        case .server: "Claude had a problem"
        case .badModel: "Model not available"
        case .requestTooLarge: "Too much at once"
        case .contextTooLong: "This chat is full"
        case .refused: "Claude can't help with that"
        case .badRequest: "The request didn't work"
        case .offline: "You're offline"
        case .connectionLost: "Connection lost"
        case .timedOut: "No answer in time"
        case .badResponse: "Unreadable answer"
        case .busy: "Still working"
        case .transport: "Network problem"
        }
    }

    /// One or two plain sentences.
    public var message: String {
        switch self {
        case .noKey:
            "Add your Anthropic API key in Settings → AI to use the assistant."
        case .noModel:
            "Pick the model the assistant should use."
        case .noConsent:
            "Nothing is sent until you allow it in Settings → AI."
        case .invalidKey:
            "Anthropic didn't accept the key. Check it in Settings → AI, or create a new one in the Claude Console."
        case .noCredit:
            "Your Claude Console account has no credit left. Add credit under Billing in the Claude Console, then try again."
        case .spendLimitReached:
            "Your Claude Console account reached its monthly spend limit. Raise it in the Console or wait until next month."
        case .permissionDenied:
            "This key isn't allowed to do that. Check the key's workspace in the Claude Console."
        case .rateLimited(let retryAfter):
            if let retryAfter, retryAfter >= 1 {
                "Anthropic asks to wait a moment. Try again in about \(Int(retryAfter.rounded(.up))) seconds."
            } else {
                "Anthropic asks to wait a moment. Try again shortly."
            }
        case .overloaded:
            "Claude is very busy right now. Try again in a minute – your message is kept."
        case .server:
            "Something went wrong on Anthropic's side. Try again in a minute – your message is kept."
        case .badModel:
            "The chosen model isn't available for your key any more. Pick another one."
        case .requestTooLarge:
            "That was too much to send in one go. Try a shorter message."
        case .contextTooLong:
            "This chat has become too long for the model. Start a new chat to continue."
        case .refused:
            "Claude can't help with this request. Try asking in a different way."
        case .badRequest:
            "Anthropic couldn't process this request. Try again; if it keeps happening, start a new chat."
        case .offline:
            "There's no internet connection. Your message is kept – send it again when you're online."
        case .connectionLost:
            "The connection broke while Claude was answering. Try again – your message is kept."
        case .timedOut:
            "Claude took too long to answer. Try again – your message is kept."
        case .badResponse:
            "The answer couldn't be read. Try again."
        case .busy:
            "Wait until the current answer is finished."
        case .transport:
            "The request couldn't be sent. Check the connection and try again."
        }
    }

    public var action: Action {
        switch self {
        case .noKey, .noConsent, .invalidKey, .permissionDenied: .openSettings
        case .noModel, .badModel: .chooseModel
        case .noCredit, .spendLimitReached: .openConsole
        case .contextTooLong: .newChat
        case .busy, .refused: .none
        default: .retry
        }
    }

    /// Worth repeating the same request automatically.
    public var isTransient: Bool {
        switch self {
        case .rateLimited, .overloaded, .connectionLost, .timedOut: true
        case .server(let status): status >= 500
        default: false
        }
    }

    /// For AppLog: the case and detail, never content or keys.
    public var logDescription: String {
        switch self {
        case .rateLimited(let retryAfter): "rate limited (retry after \(retryAfter.map { String($0) } ?? "–"))"
        case .server(let status): "server error \(status)"
        case .badRequest(let detail): "bad request: \(AIKey.redacted(detail ?? "–"))"
        case .badResponse(let detail): "bad response: \(AIKey.redacted(detail ?? "–"))"
        case .transport(let detail): "transport: \(AIKey.redacted(detail))"
        default: title
        }
    }
}

/// The error body the API sends: `{"type":"error","error":{"type":…,"message":…,"details":{"error_code":…}},"request_id":…}`.
public struct AIAPIErrorBody: Sendable, Hashable {
    public var status: Int
    public var type: String?
    public var message: String?
    public var code: String?
    public var requestID: String?

    public init(status: Int, type: String? = nil, message: String? = nil, code: String? = nil, requestID: String? = nil) {
        self.status = status
        self.type = type
        self.message = message
        self.code = code
        self.requestID = requestID
    }

    /// Reads whatever is there; a body that isn't the error JSON still gives the status.
    public init(status: Int, body: Data) {
        self.init(status: status)
        guard let json = try? AIJSON.parse(body) else { return }
        let error = json["error"] ?? json
        type = error["type"]?.stringValue
        message = error["message"]?.stringValue
        code = error["details"]?["error_code"]?.stringValue
        requestID = json["request_id"]?.stringValue
    }

    /// A 400 about the `fallbacks` parameter or its beta header (some models don't take it).
    public var rejectsFallbacks: Bool {
        status == 400 && (message ?? "").lowercased().contains("fallback")
    }
}

public extension AIError {
    /// The error for an HTTP status and its body.
    ///
    /// Branches on the status, the error type and code. Two 400s are recognised by their message
    /// only to pick a friendlier text (nothing else depends on it): "credit balance is too low" and
    /// "prompt is too long".
    static func from(_ body: AIAPIErrorBody, retryAfter: Double? = nil) -> AIError {
        let message = (body.message ?? "").lowercased()
        switch (body.status, body.type ?? "") {
        case (401, _), (_, "authentication_error"): return .invalidKey
        case (402, _), (_, "billing_error"): return .noCredit
        case (403, _), (_, "permission_error"): return .permissionDenied
        case (404, _), (_, "not_found_error"): return .badModel
        case (413, _), (_, "request_too_large"): return .requestTooLarge
        case (429, _), (_, "rate_limit_error"):
            return body.code == "enforced_spend_limit_reached" ? .spendLimitReached : .rateLimited(retryAfter: retryAfter)
        case (529, _), (_, "overloaded_error"): return .overloaded
        case (_, "api_error"): return .server(status: body.status >= 500 ? body.status : 500)
        case (_, "timeout_error"): return .server(status: body.status >= 500 ? body.status : 504)
        default:
            if body.status >= 500 { return .server(status: body.status) }
            if message.contains("credit balance") { return .noCredit }
            if message.contains("prompt is too long") { return .contextTooLong }
            let detail = [body.type, body.code, body.message, body.requestID.map { "request \($0)" }]
                .compactMap { $0 }.joined(separator: " · ")
            return .badRequest(detail: detail.isEmpty ? "HTTP \(body.status)" : detail)
        }
    }

    /// The `retry-after` header in seconds (a number or an HTTP date).
    static func retryAfter(from headers: [String: String], now: Date = Date()) -> Double? {
        guard let raw = headers["retry-after"]?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        if let seconds = Double(raw) { return max(0, seconds) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        guard let date = formatter.date(from: raw) else { return nil }
        return max(0, date.timeIntervalSince(now))
    }
}
