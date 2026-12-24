import Foundation
import BinisoftKitCore

// A saved George AI chat: device-only (Application Support, never iCloud – it can hold shared
// Health values and the person's own words). It keeps the API history exactly as sent, so a
// resumed chat sends the same prefix and hits the cache, and the items the screen shows: the
// person's words without George's context, the answers, proposal cards, review cards and errors.
//
// The fingerprint is a hash of the system prompt and the tool list. A chat saved under another
// prompt can't be continued (its history no longer matches what the model would get), so it opens
// read-only with "Continue in a new chat", which starts from `carryOver()`.

extension GeorgeAI {
    /// The hash of the system prompt and the tools a chat was started under. Worked out once: the
    /// chat list asks every chat whether it is read-only.
    public static let promptFingerprint: String = fingerprint(system: system, tools: toolSpecs)

    /// FNV-1a over the system blocks and every tool's name, description and schema.
    public static func fingerprint(system: [String], tools: [AIToolSpec]) -> String {
        let toolText = tools.map { "\($0.name)\n\($0.description)\n\($0.inputSchema.jsonString)" }
        return ExchangeHash.hex((["v\(promptVersion)"] + system + toolText).joined(separator: "\n\u{1F}\n"))
    }

    /// What the chat screen shows, in order.
    public enum ChatItem: Codable, Equatable, Sendable {
        /// What the person wrote (George's context left out).
        case user(String)
        /// An answer (Markdown); `thinking` is the readable thinking summary, when shown.
        case assistant(String, thinking: String?)
        /// A proposal card (`Chat.proposals` by id).
        case proposal(String)
        case review(Review)
        /// A request that failed, in words for the person.
        case error(String)
        /// What a tool call is doing ("Reading workouts 1–7 Dec").
        case activity(String)
    }

    /// One saved chat.
    public struct Chat: Codable, Equatable, Sendable, Identifiable {
        public static let maxTitleLength = 60

        public var id: UUID
        public var route: Route
        public var createdAt: Date
        public var updatedAt: Date
        public var title: String
        /// `promptFingerprint` when the chat started.
        public var fingerprint: String
        /// The model id the person picked (shown in the chat's info; never a default).
        public var model: String?
        /// The API history as sent and received.
        public var messages: [AIMessage]
        public var items: [ChatItem]
        public var proposals: [Proposal]
        /// Decisions on cards not told to the model yet – they go with the next message.
        public var pendingNotes: [String]
        /// When the context was last sent: "Since your last message" counts from here.
        public var contextSentAt: Date?
        /// Apple Health (or Hera) values may have gone out in this chat: a turn ran with "Share Apple Health
        /// values" on. Its history would send them again with every message, so the app keeps it read-only
        /// once the switch is off. Optional: chats saved before it read as nil.
        public var sharedHealth: Bool?

        public init(id: UUID = UUID(), route: Route, createdAt: Date = Date(), title: String = "", fingerprint: String = GeorgeAI.promptFingerprint,
                    model: String? = nil, messages: [AIMessage] = [], items: [ChatItem] = [], proposals: [Proposal] = [],
                    pendingNotes: [String] = [], contextSentAt: Date? = nil) {
            self.id = id
            self.route = route
            self.createdAt = createdAt
            updatedAt = createdAt
            self.title = title
            self.fingerprint = fingerprint
            self.model = model
            self.messages = messages
            self.items = items
            self.proposals = proposals
            self.pendingNotes = pendingNotes
            self.contextSentAt = contextSentAt
        }

        /// Saved under another system prompt or tool list: show it, don't continue it.
        public func isReadOnly(current: String = GeorgeAI.promptFingerprint) -> Bool {
            fingerprint != current
        }

        /// Records what the person wrote; the first question names the chat.
        public mutating func addUser(_ text: String, at date: Date = Date()) {
            items.append(.user(text))
            if title.isEmpty { title = Chat.title(from: text) ?? route.title }
            updatedAt = date
        }

        public mutating func addAssistant(_ text: String, thinking: String? = nil, at date: Date = Date()) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            items.append(.assistant(trimmed, thinking: thinking.flatMap { $0.isEmpty ? nil : $0 }))
            updatedAt = date
        }

        public mutating func addError(_ text: String, at date: Date = Date()) {
            items.append(.error(text))
            updatedAt = date
        }

        public mutating func addReview(_ review: Review, at date: Date = Date()) {
            items.append(.review(review))
            updatedAt = date
        }

        /// Keeps a proposal and its card's place (a proposal with the same id replaces it in place).
        public mutating func addProposal(_ proposal: Proposal, at date: Date = Date()) {
            if let index = proposals.firstIndex(where: { $0.id == proposal.id }) {
                proposals[index] = proposal
            } else {
                proposals.append(proposal)
            }
            if !items.contains(.proposal(proposal.id)) { items.append(.proposal(proposal.id)) }
            updatedAt = date
        }

        /// The id the next proposal gets ("p-4").
        public var nextProposalID: String {
            GeorgeAI.nextProposalID(after: proposals)
        }

        public func proposal(_ id: String) -> Proposal? {
            proposals.first { $0.id == id }
        }

        /// Records the person's decision on a card and queues the note for the next message.
        @discardableResult
        public mutating func decide(_ id: String, _ decision: Decision, at date: Date = Date()) -> String? {
            guard let index = proposals.firstIndex(where: { $0.id == id }) else { return nil }
            proposals[index].state = GeorgeAI.state(after: decision)
            let note = GeorgeAI.decisionNote(id, decision)
            pendingNotes.append(note)
            updatedAt = date
            return note
        }

        /// The notes for the next message, as `<app_note>` blocks; clears them.
        public mutating func takePendingNotes() -> [String] {
            defer { pendingNotes = [] }
            return pendingNotes.map(GeorgeAI.note)
        }

        /// Cards still waiting for Add or Discard.
        public var pendingProposals: [Proposal] {
            proposals.filter { $0.state == .pending }
        }

        /// The chat's first words as its title: the first line, cut at a word.
        public static func title(from text: String) -> String? {
            let line = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
            guard let line else { return nil }
            guard line.count > maxTitleLength else { return line }
            var cut = String(line.prefix(maxTitleLength - 1))
            if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) > maxTitleLength / 2 {
                cut = String(cut[..<space])
            }
            return cut + "…"
        }

        /// The start of "Continue in a new chat": what the old chat was about, as a note for the
        /// new chat's first message (the person's last questions and George's last answer).
        /// `includesAnswer: false` leaves George's last answer out (it may name Apple Health values the person
        /// no longer shares).
        public func carryOver(limit: Int = 1_500, includesAnswer: Bool = true) -> String {
            var questions: [String] = []
            var answer: String?
            for item in items.reversed() {
                switch item {
                case .user(let text) where questions.count < 3: questions.insert(cell(text), at: 0)
                case .assistant(let text, _) where answer == nil: answer = cell(text)
                default: break
                }
            }
            var lines = ["The person continues an earlier chat (\(title.isEmpty ? route.title : title))."]
            if !questions.isEmpty { lines.append("Their last questions: " + questions.map { "“\($0)”" }.joined(separator: " ")) }
            if includesAnswer, let answer { lines.append("Your last answer began: " + String(answer.prefix(600))) }
            let decided = proposals.filter { $0.state != .pending }.map { "\($0.id) \($0.title) (\($0.state.rawValue))" }
            if !decided.isEmpty { lines.append("Cards: " + decided.joined(separator: ", ")) }
            return String(lines.joined(separator: "\n").prefix(limit))
        }

        /// The list row.
        public var summary: ChatSummary {
            ChatSummary(id: id, route: route, title: title.isEmpty ? route.title : title, updatedAt: updatedAt,
                        isReadOnly: isReadOnly(), pendingCards: pendingProposals.count)
        }
    }

    /// A chat in the chat list.
    public struct ChatSummary: Equatable, Sendable, Identifiable {
        public var id: UUID
        public var route: Route
        public var title: String
        public var updatedAt: Date
        public var isReadOnly: Bool
        public var pendingCards: Int

        /// For the app's chat list kept on disk and its previews; `Chat.summary` makes the real one.
        public init(id: UUID, route: Route, title: String, updatedAt: Date, isReadOnly: Bool = false, pendingCards: Int = 0) {
            self.id = id
            self.route = route
            self.title = title
            self.updatedAt = updatedAt
            self.isReadOnly = isReadOnly
            self.pendingCards = pendingCards
        }
    }

    /// The chat file's encoder: stable key order, so an unchanged chat writes the same bytes.
    public static func encodeChat(_ chat: Chat) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        return try encoder.encode(chat)
    }

    public static func decodeChat(_ data: Data) throws -> Chat {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(Chat.self, from: data)
    }
}
