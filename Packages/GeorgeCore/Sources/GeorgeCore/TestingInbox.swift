import Foundation
import BinisoftKitCore

/// Send to Claude (docs/TESTING_NOTES.md): testing notes straight into the Claude chat that builds
/// George, by the test-notes protocol all Binisoft apps share (version 1, README.md of the owner's
/// private repository `Binisoft-at/test-notes`):
///
/// - one send is one commit on the branch `inbox-george`: `george/<yyyy-MM-dd-HHmmss>/` with
///   `notes.md`, the pictures (`images/`) and `log.txt`;
/// - then one comment on the open pull request from `inbox-george` (the inbox the George chat
///   watches): the header line, the notes' text (`@` made harmless, 60,000 characters at most) and
///   the folder. Without such a pull request the commit is all; the app says that the chat doesn't
///   see it yet.
///
/// The repository must be private – GitHub is asked before every send. The owner's fine-grained token
/// (that repository only; Contents and Pull requests read and write) is the only credential and goes
/// to api.github.com only; the app keeps it in the Keychain item all Binisoft apps share.
public enum TestingInbox {
    public static let apiHost = "api.github.com"
    /// The app's name in the protocol (folder, branch, header line).
    public static let app = "george"
    public static let branch = "inbox-\(app)"
    public static let header = "<!-- binisoft-test-notes v1 app=\(app) -->"
    public static let notesFile = "notes.md"
    public static let logFile = "log.txt"

    // MARK: Where

    /// `owner/name` on GitHub.
    public struct Repository: Codable, Equatable, Sendable {
        public let owner: String
        public let name: String

        /// The one repository for all Binisoft apps' test notes.
        public static let standard = Repository("Binisoft-at/test-notes")!

        /// `Binisoft-at/test-notes` (a github.com link to it works too).
        public init?(_ text: String) {
            var rest = text.trimmingCharacters(in: .whitespacesAndNewlines)
            for prefix in ["https://", "http://", "www.", "github.com/"] where rest.lowercased().hasPrefix(prefix) {
                rest = String(rest.dropFirst(prefix.count))
            }
            if rest.hasSuffix(".git") { rest = String(rest.dropLast(4)) }
            let parts = rest.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
            guard parts.count == 2, Self.isOwner(parts[0]), Self.isName(parts[1]) else { return nil }
            owner = parts[0]
            name = parts[1]
        }

        public var fullName: String { "\(owner)/\(name)" }
        public var webURL: URL? { URL(string: "https://github.com/\(owner)/\(name)") }

        /// GitHub account and organization names: letters, digits and `-` (so no host name either).
        static func isOwner(_ name: String) -> Bool {
            guard !name.isEmpty, name.count <= 39 else { return false }
            return name.unicodeScalars.allSatisfy {
                ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || $0 == "-"
            }
        }

        /// Repository names: letters, digits, `-`, `_`, `.` (not `.` or `..` alone).
        static func isName(_ name: String) -> Bool {
            guard !name.isEmpty, name.count <= 100, name != ".", name != ".." else { return false }
            return name.unicodeScalars.allSatisfy {
                ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || "-_.".unicodeScalars.contains($0)
            }
        }
    }

    // MARK: What went wrong

    public enum Failure: Error, Equatable, Sendable {
        /// 401: the token is wrong, revoked or expired.
        case badToken
        /// 403/404: the token can't see the repository or may not write to it.
        case noAccess
        /// The repository is public: notes and screenshots only go to a private one.
        case notPrivate
        /// GitHub's rate limit for this token.
        case rateLimited
        /// A file GitHub won't take.
        case tooLarge
        case offline
        case server(status: Int)
        case badResponse

        /// For the person, with what to do.
        public var message: String {
            switch self {
            case .badToken:
                return "GitHub didn't accept the token – it may have expired. Make a new one and use Change Token in Send to Claude."
            case .noAccess:
                return "The token can't write to the test-notes repository. It needs access to just that repository, with Contents and Pull requests set to Read and write."
            case .notPrivate:
                return "The test-notes repository is public. Testing notes and screenshots only go to a private repository – nothing was sent."
            case .rateLimited:
                return "GitHub asks to wait a little. Try again in a few minutes."
            case .tooLarge:
                return "GitHub didn't take a screenshot (too large). Remove it from the note and try again."
            case .offline:
                return "No connection to GitHub. Try again when you're online – the notes stay here."
            case .server(let status):
                return "GitHub answered with an error (\(status)). Try again in a moment."
            case .badResponse:
                return "GitHub's answer wasn't readable. Try again in a moment."
            }
        }

        /// For the log: a case name or a status code, nothing else.
        public var logCode: String {
            switch self {
            case .badToken: return "401"
            case .noAccess: return "no access"
            case .notPrivate: return "not private"
            case .rateLimited: return "rate limited"
            case .tooLarge: return "413"
            case .offline: return "offline"
            case .server(let status): return "\(status)"
            case .badResponse: return "bad response"
            }
        }
    }

    // MARK: What arrives

    /// The folder of one send: `george/2026-12-29-143200` (local time).
    public static func folder(at date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        func two(_ value: Int?) -> String {
            let value = value ?? 0
            return value < 10 ? "0\(value)" : "\(value)"
        }
        return "\(app)/\(c.year ?? 0)-\(two(c.month))-\(two(c.day))-\(two(c.hour))\(two(c.minute))\(two(c.second))"
    }

    /// `@name` would notify someone on GitHub: a zero-width space after every `@` stops that and
    /// reads the same.
    public static func defused(_ text: String) -> String {
        text.replacingOccurrences(of: "@", with: "@\u{200B}")
    }

    /// GitHub takes 65,536 characters in a comment; the protocol says 60,000 – counted in UTF-16 units,
    /// so no way of counting (characters, code points) gets past GitHub's limit.
    public static let commentLimit = 60_000

    /// The pull request comment: the header line, the notes' text with each screenshot's path linked
    /// to its file in the commit, and the folder.
    public static func comment(for package: TestingNotesExport.Package, folder: String, commit: String,
                               repository: Repository) -> String {
        var text = defused(package.markdown)
        for picture in package.pictures {
            let url = "https://github.com/\(repository.fullName)/blob/\(commit)/\(folder)/\(picture.path)?raw=true"
            text = text.replacingOccurrences(of: picture.path, with: "[\(picture.path)](\(url))")
        }
        let notes = package.notes.count == 1 ? "1 note" : "\(package.notes.count) notes"
        let pictures = package.pictures.count
        let shots = pictures == 0 ? "" : (pictures == 1 ? ", 1 screenshot" : ", \(pictures) screenshots")
        let footer = "\n\n---\nFolder `\(folder)/` (\(notes)\(shots), commit \(commit.prefix(7)))\n"
        var body = header + "\n\n" + text.trimmingCharacters(in: .newlines)
        let room = commentLimit - footer.utf16.count
        if body.utf16.count > room {
            let cut = "\n\n… (cut here – the whole text is in `\(folder)/\(notesFile)`)"
            // Whole characters only: an emoji is never split.
            let limit = room - cut.utf16.count
            var used = 0
            var end = body.startIndex
            for index in body.indices {
                let size = body[index].utf16.count
                if used + size > limit { break }
                used += size
                end = body.index(after: index)
            }
            body = String(body[..<end]) + cut
        }
        return body + footer
    }

    // MARK: Sending

    /// What a send left on GitHub.
    public struct Receipt: Equatable, Sendable {
        public let folder: String
        public let commit: String
        /// The comment on github.com; nil when no inbox pull request is open (the commit is all).
        public let commentURL: URL?
        /// The comment was posted: the chat has it.
        public let reachedChat: Bool
    }

    /// Checks the token: the repository is readable and private. Writing is first tried by a send.
    public static func check(_ repository: Repository, token: String, transport: AITransport) async throws {
        _ = try await API(repository: repository, token: token, transport: transport).privateRepository()
    }

    /// Sends a package: its files as one commit on `inbox-george` (made from the default branch when it
    /// isn't there yet), then the comment on the open inbox pull request, if there is one. Text files go
    /// into the tree as they are, pictures as blobs first.
    /// `pictures`: the picture files by their path in the package (`images/01-1.jpg`).
    public static func send(_ package: TestingNotesExport.Package, pictures: [String: Data], log: String?,
                            to repository: Repository, token: String, transport: AITransport,
                            at date: Date = Date(), timeZone: TimeZone = .current) async throws -> Receipt {
        let api = API(repository: repository, token: token, transport: transport)
        // Asked before every send: a repository made public later gets nothing more.
        let defaultBranch = try await api.privateRepository()
        let pull = try await api.inboxPull()
        let folder = folder(at: date, timeZone: timeZone)
        var entries: [API.Entry] = [.init(path: "\(folder)/\(notesFile)", content: .text(package.markdown))]
        for picture in package.pictures {
            guard let data = pictures[picture.path] else { continue }
            entries.append(.init(path: "\(folder)/\(picture.path)", content: .blob(try await api.blob(data))))
        }
        if let log, !log.isEmpty { entries.append(.init(path: "\(folder)/\(logFile)", content: .text(log))) }
        let notes = package.notes.count == 1 ? "1 note" : "\(package.notes.count) notes"
        let message = "George: \(notes) (\(folder))"
        // Another device sending in between: built again on the new tip, once.
        var commit = ""
        for attempt in 0..<2 {
            let parent = try await api.inboxTip(defaultBranch: defaultBranch)
            let tree = try await api.tree(base: parent.tree, entries: entries)
            commit = try await api.commit(message: message, tree: tree, parent: parent.commit)
            do {
                try await api.move(to: commit)
                break
            } catch Failure.server(let status) where status == 422 && attempt == 0 {
                continue
            }
        }
        guard let pull else {
            return Receipt(folder: folder, commit: commit, commentURL: nil, reachedChat: false)
        }
        let url = try await api.comment(on: pull, comment(for: package, folder: folder, commit: commit, repository: repository))
        return Receipt(folder: folder, commit: commit, commentURL: url, reachedChat: true)
    }

    // MARK: GitHub's REST API

    struct API {
        let repository: Repository
        let token: String
        let transport: AITransport

        private var base: String { "https://\(TestingInbox.apiHost)/repos/\(repository.owner)/\(repository.name)" }

        /// A file of the commit: a text as it is, or a blob made before.
        struct Entry {
            enum Content {
                case text(String)
                case blob(String)
            }
            let path: String
            let content: Content
        }

        /// The default branch, once GitHub said the repository is private.
        func privateRepository() async throws -> String {
            let json = try await call("GET", "")
            guard json["private"] as? Bool == true else { throw Failure.notPrivate }
            return (json["default_branch"] as? String) ?? "main"
        }

        /// The number of the open pull request from `inbox-george`, if there is one.
        func inboxPull() async throws -> Int? {
            let head = "\(repository.owner):\(TestingInbox.branch)"
            let list = try await callList("GET", "/pulls?state=open&head=\(Self.escapeQuery(head))")
            return list.compactMap { $0["number"] as? Int }.first
        }

        /// The inbox branch's commit and tree; the branch is made from the default branch first when
        /// it isn't there.
        func inboxTip(defaultBranch: String, again: Bool = true) async throws -> (commit: String, tree: String) {
            let commit: String
            if let ref = try await callIfThere("GET", "/git/ref/heads/\(Self.escape(TestingInbox.branch))") {
                guard let sha = (ref["object"] as? [String: Any])?["sha"] as? String else { throw Failure.badResponse }
                commit = sha
            } else {
                let main = try await call("GET", "/git/ref/heads/\(Self.escape(defaultBranch))")
                guard let sha = (main["object"] as? [String: Any])?["sha"] as? String else { throw Failure.badResponse }
                do {
                    _ = try await call("POST", "/git/refs", ["ref": "refs/heads/\(TestingInbox.branch)", "sha": sha])
                } catch Failure.server(let status) where status == 422 && again {
                    // Made by another device a moment ago: build on that one.
                    return try await inboxTip(defaultBranch: defaultBranch, again: false)
                }
                commit = sha
            }
            let details = try await call("GET", "/git/commits/\(commit)")
            guard let tree = (details["tree"] as? [String: Any])?["sha"] as? String else { throw Failure.badResponse }
            return (commit, tree)
        }

        func blob(_ data: Data) async throws -> String {
            try await sha(call("POST", "/git/blobs", ["content": data.base64EncodedString(), "encoding": "base64"]))
        }

        func tree(base: String, entries: [Entry]) async throws -> String {
            let tree: [[String: Any]] = entries.map { entry in
                var item: [String: Any] = ["path": entry.path, "mode": "100644", "type": "blob"]
                switch entry.content {
                case .text(let text): item["content"] = text
                case .blob(let sha): item["sha"] = sha
                }
                return item
            }
            return try await sha(call("POST", "/git/trees", ["base_tree": base, "tree": tree]))
        }

        func commit(message: String, tree: String, parent: String) async throws -> String {
            try await sha(call("POST", "/git/commits", ["message": message, "tree": tree, "parents": [parent]]))
        }

        func move(to commit: String) async throws {
            _ = try await call("PATCH", "/git/refs/heads/\(Self.escape(TestingInbox.branch))", ["sha": commit, "force": false])
        }

        func comment(on pull: Int, _ body: String) async throws -> URL? {
            let json = try await call("POST", "/issues/\(pull)/comments", ["body": body])
            return (json["html_url"] as? String).flatMap(URL.init(string:))
        }

        private func sha(_ json: [String: Any]) throws -> String {
            guard let sha = json["sha"] as? String, !sha.isEmpty else { throw Failure.badResponse }
            return sha
        }

        /// Each part of a branch name percent-encoded, the slashes kept.
        static func escape(_ branch: String) -> String {
            var allowed = CharacterSet.urlPathAllowed
            allowed.remove(charactersIn: "?#%")
            return branch.split(separator: "/", omittingEmptySubsequences: false)
                .map { $0.addingPercentEncoding(withAllowedCharacters: allowed) ?? String($0) }
                .joined(separator: "/")
        }

        static func escapeQuery(_ value: String) -> String {
            var allowed = CharacterSet.urlQueryAllowed
            allowed.remove(charactersIn: "&=+?#")
            return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
        }

        /// A JSON object. A 404 is `noAccess` (GitHub answers 404 for what the token may not see).
        private func call(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> [String: Any] {
            guard let json = try await callIfThere(method, path, body, missingIsNil: false) else { throw Failure.noAccess }
            return json
        }

        /// A JSON object; nil for 404 – only where "not there" is an answer (the inbox branch).
        private func callIfThere(_ method: String, _ path: String, _ body: [String: Any]? = nil,
                                 missingIsNil: Bool = true) async throws -> [String: Any]? {
            guard let data = try await raw(method, path, body, missingIsNil: missingIsNil) else { return nil }
            guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw Failure.badResponse }
            return json
        }

        /// A JSON array.
        private func callList(_ method: String, _ path: String) async throws -> [[String: Any]] {
            guard let data = try await raw(method, path, nil, missingIsNil: false),
                  let list = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] else { throw Failure.badResponse }
            return list
        }

        private func raw(_ method: String, _ path: String, _ body: [String: Any]?, missingIsNil: Bool) async throws -> Data? {
            guard let url = URL(string: base + path), url.host == TestingInbox.apiHost else { throw Failure.badResponse }
            var headers = [
                "authorization": "Bearer \(token)",
                "accept": "application/vnd.github+json",
                "x-github-api-version": "2022-11-28",
                "user-agent": "Binisoft-TestNotes",
            ]
            var data: Data?
            if let body {
                headers["content-type"] = "application/json"
                data = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
            }
            let response: AIHTTPResponse
            do {
                response = try await transport.send(AIHTTPRequest(method: method, url: url, headers: headers, body: data))
            } catch let error as AIError {
                switch error {
                case .offline, .connectionLost, .timedOut: throw Failure.offline
                default: throw Failure.server(status: 0)
                }
            }
            switch response.status {
            case 200..<300:
                return response.body
            case 401:
                throw Failure.badToken
            case 403, 429:
                // GitHub's primary and secondary rate limits: 429, no requests left, a retry-after, or a
                // message that says so.
                let message = ((try? JSONSerialization.jsonObject(with: response.body)) as? [String: Any])?["message"] as? String
                if response.status == 429 || response.headers["x-ratelimit-remaining"] == "0"
                    || response.headers["retry-after"] != nil
                    || message?.lowercased().contains("rate limit") == true {
                    throw Failure.rateLimited
                }
                throw Failure.noAccess
            case 404:
                if missingIsNil { return nil }
                throw Failure.noAccess
            case 413:
                throw Failure.tooLarge
            default:
                throw Failure.server(status: response.status)
            }
        }
    }
}
