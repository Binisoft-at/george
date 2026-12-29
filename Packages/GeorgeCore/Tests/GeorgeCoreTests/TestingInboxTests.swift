import XCTest
import BinisoftKitCore
@testable import GeorgeCore

/// Send to Claude: reading the inbox link, the comment, and the GitHub calls of one send
/// (against a fake GitHub).
final class TestingInboxTests: XCTestCase {
    static let vienna = TimeZone(identifier: "Europe/Vienna") ?? TimeZone(secondsFromGMT: 3600)!
    static let now = Date(timeIntervalSince1970: 1_798_551_120)
    static let context = TestingNote.Context(appVersion: "2.0.0 (120)", platform: "iPhone", device: "iPhone17,1",
                                             system: "iOS 26.2", appearance: "Light", textSize: "Large", language: "de-AT")
    static let id = UUID(uuidString: "1A2B3C4D-0000-4000-8000-000000000000")!

    private func package(images: [String] = ["A1.jpg"]) throws -> TestingNotesExport.Package {
        let note = TestingNote(id: Self.id, createdAt: Self.now.addingTimeInterval(-600), kind: .bug,
                               text: "The timer jumps.", place: "Today", context: Self.context, images: images)
        return try XCTUnwrap(TestingNotesExport.package([note], includeSent: false, current: Self.context,
                                                        at: Self.now, timeZone: Self.vienna))
    }

    // MARK: The link

    func testTheInboxLinkReadsInEveryUsualForm() {
        let expected = TestingInbox.Address(owner: "Binisoft-at", repo: "george-inbox", pull: 1)
        XCTAssertNotNil(expected)
        for text in ["https://github.com/Binisoft-at/george-inbox/pull/1",
                     "  github.com/Binisoft-at/george-inbox/pull/1/files  ",
                     "https://www.github.com/Binisoft-at/george-inbox/pull/1#issuecomment-5",
                     "http://github.com/Binisoft-at/george-inbox/pull/1?notification=1",
                     "Binisoft-at/george-inbox#1",
                     "Binisoft-at/george-inbox #1"] {
            XCTAssertEqual(TestingInbox.Address.parse(text), expected, text)
        }
        for text in ["", "github.com/Binisoft-at/george-inbox", "github.com/Binisoft-at/george-inbox/issues/1",
                     "https://gitlab.com/a/b/pull/1", "a/b#0", "a/b#x", "a b/c#1", "../x#1", "a/b/c#1"] {
            XCTAssertNil(TestingInbox.Address.parse(text), text)
        }
        XCTAssertEqual(expected?.display, "Binisoft-at/george-inbox #1")
        XCTAssertEqual(expected?.webURL?.absoluteString, "https://github.com/Binisoft-at/george-inbox/pull/1")
    }

    // MARK: What arrives

    func testTheCommentIsTheNotesWithLinkedScreenshots() throws {
        let package = try package()
        let folder = TestingInbox.folder(for: package, unique: "1A2B3C")
        XCTAssertEqual(folder, "sends/2026-12-29-1432-1a2b3c")
        XCTAssertEqual(TestingInbox.folder(for: package, unique: "../x y"), "sends/2026-12-29-1432-xy")
        XCTAssertEqual(TestingInbox.folder(for: package, unique: "/"), "sends/2026-12-29-1432-send")
        let address = try XCTUnwrap(TestingInbox.Address(owner: "o", repo: "r", pull: 3))
        let body = TestingInbox.comment(for: package, folder: folder, commit: "abcdef1234567", address: address)
        XCTAssertTrue(body.hasPrefix("**Testing notes from George** · 1 note · 1 screenshot · `sends/2026-12-29-1432-1a2b3c/` (commit abcdef1)"))
        XCTAssertTrue(body.contains("[images/01-1.jpg](https://github.com/o/r/blob/abcdef1234567/sends/2026-12-29-1432-1a2b3c/images/01-1.jpg?raw=true)"))
        XCTAssertTrue(body.contains("The timer jumps."))

        let long = TestingNote(createdAt: Self.now, kind: .note, text: String(repeating: "x", count: 70_000),
                               place: nil, context: Self.context)
        let big = try XCTUnwrap(TestingNotesExport.package([long], includeSent: false, current: Self.context, at: Self.now))
        let cut = TestingInbox.comment(for: big, folder: "sends/f", commit: "c", address: address)
        XCTAssertLessThan(cut.count, 65_536)
        XCTAssertTrue(cut.hasSuffix("… (cut here – the whole text is `sends/f/NOTES.md`)\n"))
    }

    // MARK: Sending

    func testASendIsOneCommitOnTheInboxBranchAndOneComment() async throws {
        let github = FakeGitHub()
        let address = try XCTUnwrap(TestingInbox.Address(owner: "o", repo: "r", pull: 3))
        let receipt = try await TestingInbox.send(try package(), pictures: ["images/01-1.jpg": Data([1, 2, 3])],
                                                  to: address, token: "secret", transport: github, unique: "1a2b3c")
        XCTAssertEqual(receipt.folder, "sends/2026-12-29-1432-1a2b3c")
        XCTAssertEqual(receipt.commit, "commit-1")
        XCTAssertEqual(receipt.commentURL?.absoluteString, "https://github.com/o/r/pull/3#issuecomment-9")

        let calls = await github.calls
        XCTAssertEqual(calls.map(\.line), [
            "GET /repos/o/r/pulls/3",
            "POST /repos/o/r/git/blobs",
            "POST /repos/o/r/git/blobs",
            "GET /repos/o/r/git/ref/heads/inbox/notes",
            "GET /repos/o/r/git/commits/tip-1",
            "POST /repos/o/r/git/trees",
            "POST /repos/o/r/git/commits",
            "PATCH /repos/o/r/git/refs/heads/inbox/notes",
            "POST /repos/o/r/issues/3/comments",
        ])
        for call in calls {
            XCTAssertEqual(call.request.url.host, "api.github.com")
            XCTAssertEqual(call.request.headers["authorization"], "Bearer secret")
        }
        let tree = try XCTUnwrap(calls[5].json)
        XCTAssertEqual(tree["base_tree"] as? String, "tree-1")
        let paths = (tree["tree"] as? [[String: Any]])?.compactMap { $0["path"] as? String }
        XCTAssertEqual(paths, ["sends/2026-12-29-1432-1a2b3c/NOTES.md", "sends/2026-12-29-1432-1a2b3c/images/01-1.jpg"])
        let picture = try XCTUnwrap(calls[2].json)
        XCTAssertEqual(picture["content"] as? String, Data([1, 2, 3]).base64EncodedString())
        XCTAssertEqual(calls[7].json?["force"] as? Bool, false)
        XCTAssertTrue((calls[8].json?["body"] as? String)?.contains("commit-1") == true)
    }

    func testAPushInBetweenIsBuiltOnOnce() async throws {
        let github = FakeGitHub()
        await github.failMoves(1)
        let address = try XCTUnwrap(TestingInbox.Address(owner: "o", repo: "r", pull: 3))
        let receipt = try await TestingInbox.send(try package(images: []), pictures: [:], to: address,
                                                  token: "t", transport: github, unique: "a")
        XCTAssertEqual(receipt.commit, "commit-2")
        let moves = await github.calls.filter { $0.request.method == "PATCH" }.count
        XCTAssertEqual(moves, 2)
    }

    func testGitHubsAnswersBecomeClearReasons() async throws {
        let address = try XCTUnwrap(TestingInbox.Address(owner: "o", repo: "r", pull: 3))
        let cases: [(FakeGitHub.Pull, TestingInbox.Failure)] = [
            (.status(401), .badToken), (.status(404), .noAccess), (.status(403), .noAccess),
            (.rateLimited, .rateLimited), (.status(502), .server(status: 502)), (.closed, .closed),
            (.fork, .foreignBranch), (.offline, .offline), (.public, .notPrivate),
            (.secondaryLimit, .rateLimited), (.secondaryLimitMessage, .rateLimited),
        ]
        for (pull, failure) in cases {
            let github = FakeGitHub(pull: pull)
            do {
                try await TestingInbox.check(address, token: "t", transport: github)
                XCTFail("\(pull) should fail")
            } catch let error as TestingInbox.Failure {
                XCTAssertEqual(error, failure)
                XCTAssertFalse(error.message.isEmpty)
            }
        }
        try await TestingInbox.check(address, token: "t", transport: FakeGitHub())
        XCTAssertEqual(TestingInbox.API.escape("inbox/a b#c"), "inbox/a%20b%23c")
    }
}

/// GitHub's REST API as far as a send uses it.
private actor FakeGitHub: AITransport {
    enum Pull: Sendable { case open, closed, fork, `public`, status(Int), rateLimited, secondaryLimit, secondaryLimitMessage, offline }

    struct Call: Sendable {
        let request: AIHTTPRequest
        var line: String { "\(request.method) \(request.url.path)" }
        var json: [String: Any]? {
            request.body.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
        }
    }

    private(set) var calls: [Call] = []
    private let pull: Pull
    private var movesToFail = 0
    private var blobs = 0, commits = 0, tips = 0

    init(pull: Pull = .open) { self.pull = pull }

    func failMoves(_ count: Int) { movesToFail = count }

    nonisolated func stream(_ request: AIHTTPRequest) async throws -> AIStreamingResponse {
        throw AIError.badResponse(detail: "no streaming here")
    }

    private let privateRepo: [String: Any] = ["repo": ["full_name": "o/r", "private": true]]

    func send(_ request: AIHTTPRequest) async throws -> AIHTTPResponse {
        calls.append(Call(request: request))
        let path = request.url.path
        func ok(_ json: [String: Any]) -> AIHTTPResponse {
            AIHTTPResponse(status: 200, body: (try? JSONSerialization.data(withJSONObject: json)) ?? Data())
        }
        switch (request.method, path) {
        case ("GET", "/repos/o/r/pulls/3"):
            switch pull {
            case .open: return ok(["state": "open", "head": ["ref": "inbox/notes", "repo": ["full_name": "o/r"]], "base": privateRepo])
            case .closed: return ok(["state": "closed", "head": ["ref": "inbox/notes", "repo": ["full_name": "o/r"]], "base": privateRepo])
            case .fork: return ok(["state": "open", "head": ["ref": "main", "repo": ["full_name": "someone/r"]], "base": privateRepo])
            case .public: return ok(["state": "open", "head": ["ref": "inbox/notes", "repo": ["full_name": "o/r"]],
                                     "base": ["repo": ["full_name": "o/r", "private": false]]])
            case .status(let status): return AIHTTPResponse(status: status)
            case .rateLimited: return AIHTTPResponse(status: 403, headers: ["x-ratelimit-remaining": "0"])
            case .secondaryLimit: return AIHTTPResponse(status: 403, headers: ["retry-after": "60", "x-ratelimit-remaining": "4000"])
            case .secondaryLimitMessage:
                return AIHTTPResponse(status: 403, body: Data(#"{"message":"You have exceeded a secondary rate limit."}"#.utf8))
            case .offline: throw AIError.offline
            }
        case ("POST", "/repos/o/r/git/blobs"):
            blobs += 1
            return ok(["sha": "blob-\(blobs)"])
        case ("GET", "/repos/o/r/git/ref/heads/inbox/notes"):
            tips += 1
            return ok(["object": ["sha": "tip-\(tips)"]])
        case ("GET", _) where path.hasPrefix("/repos/o/r/git/commits/"):
            return ok(["tree": ["sha": "tree-\(tips)"]])
        case ("POST", "/repos/o/r/git/trees"):
            return ok(["sha": "newtree-\(tips)"])
        case ("POST", "/repos/o/r/git/commits"):
            commits += 1
            return ok(["sha": "commit-\(commits)"])
        case ("PATCH", "/repos/o/r/git/refs/heads/inbox/notes"):
            if movesToFail > 0 {
                movesToFail -= 1
                return AIHTTPResponse(status: 422)
            }
            return ok(["ref": "refs/heads/inbox/notes"])
        case ("POST", "/repos/o/r/issues/3/comments"):
            return AIHTTPResponse(status: 201, body: Data(#"{"html_url":"https://github.com/o/r/pull/3#issuecomment-9"}"#.utf8))
        default:
            return AIHTTPResponse(status: 404)
        }
    }
}
