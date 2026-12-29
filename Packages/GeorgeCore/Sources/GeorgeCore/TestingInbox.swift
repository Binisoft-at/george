import Foundation
import BinisoftKitCore

/// Send to Claude (docs/TESTING_NOTES.md): testing notes straight into the Claude chat that builds
/// George. The notes go to a **private** GitHub repository of the owner's – one commit on the branch of
/// an open "inbox" pull request (`sends/<date>-<time>-<id>/NOTES.md` and its `images/`) and a comment
/// on that pull request with the same words. The chat watches that pull request, so the comment
/// arrives there as a message. The owner's own fine-grained token (only that repository; Contents and
/// Pull requests: read and write) is the only credential; it is sent to api.github.com and nowhere
/// else. The app keeps it in its Keychain (one synchronizable item: iCloud Keychain brings it to the
/// owner's other devices).
public enum TestingInbox {
    public static let apiHost = "api.github.com"

    // MARK: Where

    /// The inbox pull request: `https://github.com/owner/repo/pull/12`, or `owner/repo#12`.
    public struct Address: Codable, Equatable, Sendable {
        public let owner: String
        public let repo: String
        public let pull: Int

        public init?(owner: String, repo: String, pull: Int) {
            guard Self.isName(owner), Self.isName(repo), pull > 0 else { return nil }
            self.owner = owner
            self.repo = repo
            self.pull = pull
        }

        /// "owner/repo #12".
        public var display: String { "\(owner)/\(repo) #\(pull)" }

        /// The pull request on github.com.
        public var webURL: URL? { URL(string: "https://github.com/\(owner)/\(repo)/pull/\(pull)") }

        /// Reads a pasted link or `owner/repo#12` (spaces and a trailing slash or fragment are fine).
        public static func parse(_ text: String) -> Address? {
            var rest = text.trimmingCharacters(in: .whitespacesAndNewlines)
            for prefix in ["https://", "http://"] where rest.lowercased().hasPrefix(prefix) {
                rest = String(rest.dropFirst(prefix.count))
            }
            if rest.lowercased().hasPrefix("www.") { rest = String(rest.dropFirst(4)) }
            if rest.lowercased().hasPrefix("github.com/") {
                rest = String(rest.dropFirst("github.com/".count))
                if let cut = rest.firstIndex(where: { $0 == "?" || $0 == "#" }) { rest = String(rest[..<cut]) }
                let parts = rest.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
                guard parts.count >= 4, parts[2] == "pull" || parts[2] == "pulls", let number = Int(parts[3]) else { return nil }
                return Address(owner: parts[0], repo: parts[1], pull: number)
            }
            let halves = rest.split(separator: "#", maxSplits: 1).map(String.init)
            guard halves.count == 2, let number = Int(halves[1].trimmingCharacters(in: .whitespaces)) else { return nil }
            let names = halves[0].trimmingCharacters(in: .whitespaces).split(separator: "/").map(String.init)
            guard names.count == 2 else { return nil }
            return Address(owner: names[0], repo: names[1], pull: number)
        }

        /// GitHub owner and repository names: letters, digits, `-`, `_`, `.` (not `.` or `..` alone).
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
        /// The pull request was closed or merged.
        case closed
        /// The pull request's branch is in another repository (a fork).
        case foreignBranch
        /// The inbox repository is public: notes and screenshots only go to a private one.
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
                return "GitHub didn't accept the token – it may have expired. Make a new one and paste it in Send to Claude."
            case .noAccess:
                return "The token can't write to that repository. It needs access to just that repository with Contents and Pull requests set to Read and write."
            case .closed:
                return "The inbox pull request is closed. Paste the link of an open one in Send to Claude."
            case .foreignBranch:
                return "The inbox pull request's branch is in another repository. Use a pull request from a branch of the inbox repository itself."
            case .notPrivate:
                return "The inbox repository is public. Testing notes and screenshots only go to a private repository – make it private on GitHub, or use another inbox."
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
    }

    // MARK: What arrives

    /// The folder of one send: `sends/2026-12-29-1432-1a2b3c`. `unique` (letters and digits, new for
    /// every send) keeps two sends of the same minute apart.
    public static func folder(for package: TestingNotesExport.Package, unique: String) -> String {
        let stamp = package.fileName
            .replacingOccurrences(of: "George-Testing-", with: "")
            .replacingOccurrences(of: ".zip", with: "")
        let suffix = String(unique.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(8))
        return "sends/\(stamp)-\(suffix.isEmpty ? "send" : suffix)"
    }

    /// GitHub's limit for a comment is 65,536 characters; a longer text is cut and points to NOTES.md.
    public static let commentLimit = 60_000

    /// The pull request comment: a line saying what came and where, then NOTES.md with each
    /// screenshot's path as a link to the picture in the commit.
    public static func comment(for package: TestingNotesExport.Package, folder: String, commit: String,
                               address: Address) -> String {
        let pictures = package.pictures.count
        let notes = package.notes.count == 1 ? "1 note" : "\(package.notes.count) notes"
        let shots = pictures == 0 ? "" : (pictures == 1 ? " · 1 screenshot" : " · \(pictures) screenshots")
        let short = String(commit.prefix(7))
        var head = "**Testing notes from George** · \(notes)\(shots) · `\(folder)/` (commit \(short))"
        if pictures > 0 { head += " – the screenshots are in that folder." }
        var markdown = package.markdown
        for picture in package.pictures {
            let url = "https://github.com/\(address.owner)/\(address.repo)/blob/\(commit)/\(folder)/\(picture.path)?raw=true"
            markdown = markdown.replacingOccurrences(of: picture.path, with: "[\(picture.path)](\(url))")
        }
        var body = head + "\n\n" + markdown
        if body.count > commentLimit {
            body = String(body.prefix(commentLimit)) + "\n\n… (cut here – the whole text is `\(folder)/NOTES.md`)\n"
        }
        return body
    }

    // MARK: Sending

    /// What a send left on GitHub.
    public struct Receipt: Equatable, Sendable {
        public let folder: String
        public let commit: String
        /// The comment on github.com.
        public let commentURL: URL?
    }

    /// Checks the address and token: the pull request is readable, open, in a private repository and
    /// has its branch in that repository. Writing is first tried by a send.
    public static func check(_ address: Address, token: String, transport: AITransport) async throws {
        let api = API(address: address, token: token, transport: transport)
        _ = try await api.pull()
    }

    /// Sends a package: its files as one commit on the pull request's branch, then the comment.
    /// `pictures`: the picture files by their path in the package (`images/01-1.jpg`).
    public static func send(_ package: TestingNotesExport.Package, pictures: [String: Data], to address: Address,
                            token: String, transport: AITransport,
                            unique: String = String(UUID().uuidString.prefix(6))) async throws -> Receipt {
        let api = API(address: address, token: token, transport: transport)
        let folder = folder(for: package, unique: unique)
        let branch = try await api.pull()
        var files: [(path: String, data: Data)] = [("\(folder)/\(TestingNotesExport.notesFileName)", Data(package.markdown.utf8))]
        for picture in package.pictures {
            if let data = pictures[picture.path] { files.append(("\(folder)/\(picture.path)", data)) }
        }
        var blobs: [(path: String, sha: String)] = []
        for file in files {
            blobs.append((file.path, try await api.blob(file.data)))
        }
        let message = "Testing notes: \(package.notes.count == 1 ? "1 note" : "\(package.notes.count) notes") (\(folder))"
        // Someone else's push in between (another device sending): build on the new tip, once.
        var commit = ""
        for attempt in 0..<2 {
            let parent = try await api.tip(of: branch)
            let tree = try await api.tree(base: parent.tree, blobs: blobs)
            commit = try await api.commit(message: message, tree: tree, parent: parent.commit)
            do {
                try await api.move(branch, to: commit)
                break
            } catch Failure.server(let status) where status == 422 && attempt == 0 {
                continue
            }
        }
        let url = try await api.comment(comment(for: package, folder: folder, commit: commit, address: address))
        return Receipt(folder: folder, commit: commit, commentURL: url)
    }

    // MARK: GitHub's REST API

    struct API {
        let address: Address
        let token: String
        let transport: AITransport

        private var base: String { "https://\(TestingInbox.apiHost)/repos/\(address.owner)/\(address.repo)" }

        /// The open pull request's branch (in this repository).
        func pull() async throws -> String {
            let json = try await call("GET", "/pulls/\(address.pull)")
            guard let state = json["state"] as? String, let head = json["head"] as? [String: Any],
                  let ref = head["ref"] as? String else { throw Failure.badResponse }
            guard state == "open" else { throw Failure.closed }
            let repo = (head["repo"] as? [String: Any])?["full_name"] as? String
            guard repo?.lowercased() == "\(address.owner)/\(address.repo)".lowercased() else { throw Failure.foreignBranch }
            // Checked before every send: a repository made public later gets nothing more.
            let base = (json["base"] as? [String: Any])?["repo"] as? [String: Any]
            guard base?["private"] as? Bool == true else { throw Failure.notPrivate }
            return ref
        }

        func tip(of branch: String) async throws -> (commit: String, tree: String) {
            let ref = try await call("GET", "/git/ref/heads/\(Self.escape(branch))")
            guard let commit = (ref["object"] as? [String: Any])?["sha"] as? String else { throw Failure.badResponse }
            let details = try await call("GET", "/git/commits/\(commit)")
            guard let tree = (details["tree"] as? [String: Any])?["sha"] as? String else { throw Failure.badResponse }
            return (commit, tree)
        }

        func blob(_ data: Data) async throws -> String {
            try await sha(call("POST", "/git/blobs", ["content": data.base64EncodedString(), "encoding": "base64"]))
        }

        func tree(base: String, blobs: [(path: String, sha: String)]) async throws -> String {
            let entries: [[String: Any]] = blobs.map { ["path": $0.path, "mode": "100644", "type": "blob", "sha": $0.sha] }
            return try await sha(call("POST", "/git/trees", ["base_tree": base, "tree": entries]))
        }

        func commit(message: String, tree: String, parent: String) async throws -> String {
            try await sha(call("POST", "/git/commits", ["message": message, "tree": tree, "parents": [parent]]))
        }

        func move(_ branch: String, to commit: String) async throws {
            _ = try await call("PATCH", "/git/refs/heads/\(Self.escape(branch))", ["sha": commit, "force": false])
        }

        func comment(_ body: String) async throws -> URL? {
            let json = try await call("POST", "/issues/\(address.pull)/comments", ["body": body])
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

        private func call(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> [String: Any] {
            guard let url = URL(string: base + path) else { throw Failure.badResponse }
            var headers = [
                "authorization": "Bearer \(token)",
                "accept": "application/vnd.github+json",
                "x-github-api-version": "2022-11-28",
                "user-agent": "George-TestingNotes",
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
                let json = (try? JSONSerialization.jsonObject(with: response.body)) as? [String: Any]
                guard let json else { throw Failure.badResponse }
                return json
            case 401:
                throw Failure.badToken
            case 403, 429:
                // GitHub's primary and secondary rate limits: 429, no requests left, a retry-after, or
                // a message that says so.
                let message = ((try? JSONSerialization.jsonObject(with: response.body)) as? [String: Any])?["message"] as? String
                if response.status == 429 || response.headers["x-ratelimit-remaining"] == "0"
                    || response.headers["retry-after"] != nil
                    || message?.lowercased().contains("rate limit") == true {
                    throw Failure.rateLimited
                }
                throw Failure.noAccess
            case 404:
                throw Failure.noAccess
            case 413:
                throw Failure.tooLarge
            default:
                throw Failure.server(status: response.status)
            }
        }
    }
}
