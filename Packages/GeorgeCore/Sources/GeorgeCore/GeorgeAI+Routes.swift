import Foundation
import BinisoftKitCore

// Routes: each kind of George AI conversation keeps its own effort, token limit, thinking display
// and retries for its whole life – a top-level effort change would miss the prompt cache. All
// routes share one system prompt and one tool list (the cached prefix); the context's "Mode:" line
// tells the model which rules apply. Live cues are the fast one: low effort, no retries and a 12 s
// deadline, after which nothing shows and George's own scripted cues stay.

extension GeorgeAI {
    public enum Route: String, CaseIterable, Codable, Sendable, Identifiable {
        /// Questions, tips and analyses.
        case chat
        /// A workout or a program.
        case build
        case weeklyReview = "weekly_review"
        /// The review after Finish.
        case postWorkout = "post_workout"
        /// How to do one exercise.
        case tutorial
        /// One-line cues during a workout.
        case live

        public var id: String { rawValue }

        /// The context's "Mode:" value.
        public var mode: String { rawValue }

        /// The chat list's name for it.
        public var title: String {
            switch self {
            case .chat: return "Chat"
            case .build: return "Workout Builder"
            case .weeklyReview: return "Weekly Review"
            case .postWorkout: return "Workout Review"
            case .tutorial: return "Tutorial"
            case .live: return "Live Coach"
            }
        }

        public var effort: AIEffort {
            switch self {
            case .live: return .low
            case .chat, .postWorkout, .tutorial: return .medium
            case .build, .weeklyReview: return .high
            }
        }

        /// `max_tokens` (thinking counts).
        public var maxTokens: Int {
            switch self {
            case .live: return 3_000
            case .postWorkout, .tutorial: return 8_000
            case .chat, .weeklyReview: return 16_000
            case .build: return 32_000
            }
        }

        /// A readable thinking summary where the person waits and watches; none where only the
        /// result shows.
        public var thinkingDisplay: AIThinkingDisplay {
            switch self {
            case .chat, .build, .weeklyReview: return .summarized
            case .postWorkout, .tutorial, .live: return .omitted
            }
        }

        public var retry: AIRetryPolicy {
            self == .live ? GeorgeAI.noRetries : .standard
        }

        /// Seconds after which the app cancels the turn and shows nothing (live only).
        public var deadline: TimeInterval? {
            self == .live ? GeorgeAI.liveDeadline : nil
        }

        /// Tool rounds per message: a live cue may look something up once or twice, no more.
        public var maxToolRounds: Int {
            self == .live ? 2 : 12
        }

        /// The longest answer the screen shows (live: one line).
        public var replyLimit: Int? {
            self == .live ? GeorgeAI.liveReplyLimit : nil
        }

        /// What George sends when the route starts without a message from the person: an
        /// `<app_note>`, so the model doesn't take George's English words for the person's and
        /// answers in the context's reply language. Not shown as the person's words in the chat;
        /// nil when the person writes first.
        public var openingMessage: String? {
            switch self {
            case .live: return GeorgeAI.note("The workout starts – one short opening line.")
            case .postWorkout: return GeorgeAI.note("The workout just finished – review it.")
            case .weeklyReview: return GeorgeAI.note("Review the past week.")
            case .chat, .build, .tutorial: return nil
            }
        }

        /// The conversation's settings for `model` (the id the person picked), fitted to what the
        /// model supports. `thinkHarder` (the person tapped it): extra-high effort and the most
        /// tokens – never for live cues.
        public func settings(model: String, info: AIModelInfo? = nil, thinkHarder: Bool = false) -> AIConversationSettings {
            let harder = thinkHarder && self != .live
            return AIConversationSettings(
                model: model, system: GeorgeAI.system, maxTokens: harder ? AIAPI.chatMaxTokens : maxTokens,
                effort: harder ? .xhigh : effort, thinkingDisplay: thinkingDisplay, useFallbacks: true,
                maxToolRounds: maxToolRounds, maxPauseResumes: self == .live ? 1 : 5, retry: retry
            ).adapted(to: info)
        }
    }

    /// Live cues: one try, no waiting.
    public static let noRetries = AIRetryPolicy(serverRetries: 0, connectionRetries: 0, rateLimitRetries: 0, baseDelay: 0,
                                                longestWait: 0)
    /// Seconds a live cue may take.
    public static let liveDeadline: TimeInterval = 12
}
