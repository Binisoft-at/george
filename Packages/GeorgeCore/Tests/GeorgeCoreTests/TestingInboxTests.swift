import XCTest
import BinisoftKitCore
@testable import GeorgeCore

/// Send to Claude by the shared test-notes protocol (v1): the repository name, the folder, the
/// comment, and the GitHub calls of one send (against a fake GitHub).
final class TestingInboxTests: XCTestCase {
    static let vienna = TimeZone(identifier: "Europe/Vienna") ?? TimeZone(secondsFromGMT: 3600)!
    /// 2026-12-29 13:32:00 UTC = 14:32 in Vienna.
    static let now = Date(timeIntervalSince1970: 1_798_551_120)
    static let context = TestingNote.Context(appVersion: "2.0.0 (120)", platform: "iPhone", device: "iPhone17,1",
                                             system: "iOS 26.2", appearance: "Light", textSize: "Large", language: "de-AT")
    static let repository = TestingInbox.Repository("o/r")!

    private func package(images: [String] = ["A1.jpg"], text: String = "The timer jumps.") throws -> TestingNotesExport.Package {
        let note = TestingNote(createdAt: Self.now.addingTimeInterval(-600), kind: .bug, text: text, place: "Today",
                               context: Self.context, images: images)
        return try XCTUnwrap(TestingNotesExport.package([note], includeSent: false, current: Self.context,
                                                        at: Self.now, timeZone: Self.vienna))
    }

    // MARK: Where and what

    func testTheRepositoryReadsAsNameOrLink() {
        XCTAssertEqual(TestingInbox.Repository.standard.fullName, "Binisoft-at/test-notes")
        for text in ["Binisoft-at/test-notes", " https://github.com/Binisoft-at/test-notes ", "github.com/Binisoft-at/test-notes.git"] {
            XCTAssertEqual(TestingInbox.Repository(text), TestingInbox.Repository.standard, text)
        }
        for text in ["", "test-notes", "a/b/c", "../x", "a b/c", "https://gitlab.com/a"] {
            XCTAssertNil(TestingInbox.Repository(text), text)
        }
        XCTAssertEqual(TestingInbox.branch, "inbox-george")
        XCTAssertEqual(TestingInbox.header, "<!-- binisoft-test-notes v1 app=george -->")
    }

    func testTheFolderIsTheAppAndTheLocalSecond() {
        XCTAssertEqual(TestingInbox.folder(at: Self.now.addingTimeInterval(5), timeZone: Self.vienna), "george/2026-12-29-143205")
    }

    func testTheCommentStartsWithTheHeaderAndDefusesMentions() throws {
        let package = try package(text: "Ask @octocat about it.")
        let body = TestingInbox.comment(for: package, folder: "george/2026-12-29-143200", commit: "abcdef1234567",
                                        repository: Self.repository)
        XCTAssertTrue(body.hasPrefix("<!-- binisoft-test-notes v1 app=george -->\n\n# George testing notes"))
        XCTAssertFalse(body.contains("@octocat"))
        XCTAssertTrue(body.contains("@\u{200B}octocat"))
        XCTAssertTrue(body.contains("[images/01-1.jpg](https://github.com/o/r/blob/abcdef1234567/george/2026-12-29-143200/images/01-1.jpg?raw=true)"))
        XCTAssertTrue(body.hasSuffix("Folder `george/2026-12-29-143200/` (1 note, 1 screenshot, commit abcdef1)\n"))

        let long = TestingNote(createdAt: Self.now, kind: .note, text: String(repeating: "x", count: 70_000),
                               place: nil, context: Self.context)
        let big = try XCTUnwrap(TestingNotesExport.package([long], includeSent: false, current: Self.context, at: Self.now))
        let cut = TestingInbox.comment(for: big, folder: "george/f", commit: "c", repository: Self.repository)
        XCTAssertLessThanOrEqual(cut.count, TestingInbox.commentLimit)
        XCTAssertTrue(cut.contains("… (cut here – the whole text is in `george/f/notes.md`)"))
        XCTAssertTrue(cut.hasSuffix("Folder `george/f/` (1 note, commit c)\n"))

        // Counted in UTF-16 units: 40,000 emoji are 160,000 of them. None is split.
        let emoji = TestingNote(createdAt: Self.now, kind: .note, text: String(repeating: "👍🏽", count: 40_000),
                                place: nil, context: Self.context)
        let wide = try XCTUnwrap(TestingNotesExport.package([emoji], includeSent: false, current: Self.context, at: Self.now))
        let short = TestingInbox.comment(for: wide, folder: "george/f", commit: "c", repository: Self.repository)
        XCTAssertLessThanOrEqual(short.utf16.count, TestingInbox.commentLimit)
        XCTAssertGreaterThan(short.utf16.count, TestingInbox.commentLimit - 200)
        XCTAssertTrue(short.contains("👍🏽\n\n… (cut here"))
    }

    // MARK: Sending

    func testASendIsOneCommitOnTheInboxBranchAndOneComment() async throws {
        let github = FakeGitHub()
        let receipt = try await TestingInbox.send(try package(), pictures: ["images/01-1.jpg": Data([1, 2, 3])], log: "Launch",
                                                  to: Self.repository, token: "secret", transport: github,
                                                  at: Self.now, timeZone: Self.vienna)
        XCTAssertEqual(receipt.folder, "george/2026-12-29-143200")
        XCTAssertEqual(receipt.commit, "commit-1")
        XCTAssertTrue(receipt.reachedChat)
        XCTAssertEqual(receipt.commentURL?.absoluteString, "https://github.com/o/r/pull/7#issuecomment-9")

        let calls = await github.calls
        XCTAssertEqual(calls.map(\.line), [
            "GET /repos/o/r",
            "GET /repos/o/r/pulls?state=open&head=o:inbox-george",
            "POST /repos/o/r/git/blobs",
            "GET /repos/o/r/git/ref/heads/inbox-george",
            "GET /repos/o/r/git/commits/tip-1",
            "POST /repos/o/r/git/trees",
            "POST /repos/o/r/git/commits",
            "PATCH /repos/o/r/git/refs/heads/inbox-george",
            "POST /repos/o/r/issues/7/comments",
        ])
        for call in calls {
            XCTAssertEqual(call.request.url.host, "api.github.com")
            XCTAssertEqual(call.request.headers["authorization"], "Bearer secret")
        }
        let tree = try XCTUnwrap(calls[5].json)
        XCTAssertEqual(tree["base_tree"] as? String, "tree-1")
        let entries = try XCTUnwrap(tree["tree"] as? [[String: Any]])
        XCTAssertEqual(entries.compactMap { $0["path"] as? String },
                       ["george/2026-12-29-143200/notes.md", "george/2026-12-29-143200/images/01-1.jpg",
                        "george/2026-12-29-143200/log.txt"])
        XCTAssertTrue((entries[0]["content"] as? String)?.hasPrefix("# George testing notes") == true)
        XCTAssertEqual(entries[1]["sha"] as? String, "blob-1")
        XCTAssertEqual(entries[2]["content"] as? String, "Launch")
        XCTAssertEqual(calls[2].json?["content"] as? String, Data([1, 2, 3]).base64EncodedString())
        XCTAssertEqual(calls[7].json?["force"] as? Bool, false)
        let comment = try XCTUnwrap(calls[8].json?["body"] as? String)
        XCTAssertTrue(comment.hasPrefix(TestingInbox.header))
    }

    func testWithoutAnInboxPullRequestTheCommitIsAllAndTheBranchIsMade() async throws {
        let github = FakeGitHub(pullOpen: false, branchExists: false)
        let receipt = try await TestingInbox.send(try package(images: []), pictures: [:], log: nil, to: Self.repository,
                                                  token: "t", transport: github, at: Self.now, timeZone: Self.vienna)
        XCTAssertFalse(receipt.reachedChat)
        XCTAssertNil(receipt.commentURL)
        let lines = await github.calls.map(\.line)
        XCTAssertEqual(lines, [
            "GET /repos/o/r",
            "GET /repos/o/r/pulls?state=open&head=o:inbox-george",
            "GET /repos/o/r/git/ref/heads/inbox-george",
            "GET /repos/o/r/git/ref/heads/main",
            "POST /repos/o/r/git/refs",
            "GET /repos/o/r/git/commits/main-tip",
            "POST /repos/o/r/git/trees",
            "POST /repos/o/r/git/commits",
            "PATCH /repos/o/r/git/refs/heads/inbox-george",
        ])
        let made = await github.calls[4].json
        XCTAssertEqual(made?["ref"] as? String, "refs/heads/inbox-george")
        XCTAssertEqual(made?["sha"] as? String, "main-tip")
    }

    func testAPushInBetweenIsBuiltOnOnce() async throws {
        let github = FakeGitHub()
        await github.failMoves(1)
        let receipt = try await TestingInbox.send(try package(images: []), pictures: [:], log: nil, to: Self.repository,
                                                  token: "t", transport: github)
        XCTAssertEqual(receipt.commit, "commit-2")
        let moves = await github.calls.filter { $0.request.method == "PATCH" }.count
        XCTAssertEqual(moves, 2)
    }

    func testA404WhileWritingIsNoAccess() async throws {
        let github = FakeGitHub(refusesBlobs: true)
        do {
            _ = try await TestingInbox.send(try package(), pictures: ["images/01-1.jpg": Data([1])], log: nil,
                                            to: Self.repository, token: "t", transport: github)
            XCTFail("a refused write must fail")
        } catch let failure as TestingInbox.Failure {
            XCTAssertEqual(failure, .noAccess)
        }
    }

    func testAPublicRepositoryGetsNothing() async throws {
        let github = FakeGitHub(repository: .public)
        do {
            _ = try await TestingInbox.send(try package(), pictures: [:], log: "x", to: Self.repository, token: "t",
                                            transport: github)
            XCTFail("a public repository must get nothing")
        } catch let failure as TestingInbox.Failure {
            XCTAssertEqual(failure, .notPrivate)
        }
        let lines = await github.calls.map(\.line)
        XCTAssertEqual(lines, ["GET /repos/o/r"], "nothing written")
    }

    func testGitHubsAnswersBecomeClearReasons() async throws {
        let cases: [(FakeGitHub.Repo, TestingInbox.Failure)] = [
            (.status(401), .badToken), (.status(404), .noAccess), (.status(403), .noAccess),
            (.status(422), .server(status: 422)),
            (.rateLimited, .rateLimited), (.secondaryLimit, .rateLimited), (.secondaryLimitMessage, .rateLimited),
            (.status(502), .server(status: 502)), (.public, .notPrivate), (.offline, .offline),
        ]
        for (repo, failure) in cases {
            do {
                try await TestingInbox.check(Self.repository, token: "t", transport: FakeGitHub(repository: repo))
                XCTFail("\(repo) should fail")
            } catch let error as TestingInbox.Failure {
                XCTAssertEqual(error, failure)
                XCTAssertFalse(error.message.isEmpty)
                XCTAssertFalse(error.logCode.isEmpty)
            }
        }
        try await TestingInbox.check(Self.repository, token: "t", transport: FakeGitHub())
        XCTAssertEqual(TestingInbox.API.escape("inbox/a b#c"), "inbox/a%20b%23c")
        XCTAssertEqual(TestingInbox.API.escapeQuery("o:inbox-george"), "o:inbox-george")
        XCTAssertEqual(TestingInbox.API.escapeQuery("a&b=c"), "a%26b%3Dc")
    }
}

/// GitHub's REST API as far as a send uses it.
private actor FakeGitHub: AITransport {
    enum Repo: Sendable { case `private`, `public`, status(Int), rateLimited, secondaryLimit, secondaryLimitMessage, offline }

    struct Call: Sendable {
        let request: AIHTTPRequest
        var line: String {
            let query = request.url.query.map { "?\($0)" } ?? ""
            return "\(request.method) \(request.url.path)\(query)"
        }
        var json: [String: Any]? {
            request.body.flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }
        }
    }

    private(set) var calls: [Call] = []
    private let repository: Repo
    private let pullOpen: Bool
    private let refusesBlobs: Bool
    private var branchExists: Bool
    private var movesToFail = 0
    private var blobs = 0, commits = 0, tips = 0

    init(repository: Repo = .private, pullOpen: Bool = true, branchExists: Bool = true, refusesBlobs: Bool = false) {
        self.repository = repository
        self.pullOpen = pullOpen
        self.refusesBlobs = refusesBlobs
        self.branchExists = branchExists
    }

    func failMoves(_ count: Int) { movesToFail = count }

    nonisolated func stream(_ request: AIHTTPRequest) async throws -> AIStreamingResponse {
        throw AIError.badResponse(detail: "no streaming here")
    }

    private func ok(_ json: Any, status: Int = 200) -> AIHTTPResponse {
        AIHTTPResponse(status: status, body: (try? JSONSerialization.data(withJSONObject: json)) ?? Data())
    }

    func send(_ request: AIHTTPRequest) async throws -> AIHTTPResponse {
        calls.append(Call(request: request))
        let path = request.url.path
        switch (request.method, path) {
        case ("GET", "/repos/o/r"):
            switch repository {
            case .private: return ok(["full_name": "o/r", "private": true, "default_branch": "main"])
            case .public: return ok(["full_name": "o/r", "private": false, "default_branch": "main"])
            case .status(let status): return AIHTTPResponse(status: status)
            case .rateLimited: return AIHTTPResponse(status: 403, headers: ["x-ratelimit-remaining": "0"])
            case .secondaryLimit: return AIHTTPResponse(status: 403, headers: ["retry-after": "60", "x-ratelimit-remaining": "4000"])
            case .secondaryLimitMessage:
                return AIHTTPResponse(status: 403, body: Data(#"{"message":"You have exceeded a secondary rate limit."}"#.utf8))
            case .offline: throw AIError.offline
            }
        case ("GET", "/repos/o/r/pulls"):
            return ok(pullOpen ? [["number": 7, "head": ["ref": "inbox-george"]]] : [[String: Any]]())
        case ("POST", "/repos/o/r/git/blobs"):
            if refusesBlobs { return AIHTTPResponse(status: 404) }
            blobs += 1
            return ok(["sha": "blob-\(blobs)"], status: 201)
        case ("GET", "/repos/o/r/git/ref/heads/inbox-george"):
            guard branchExists else { return AIHTTPResponse(status: 404) }
            tips += 1
            return ok(["object": ["sha": "tip-\(tips)"]])
        case ("GET", "/repos/o/r/git/ref/heads/main"):
            return ok(["object": ["sha": "main-tip"]])
        case ("POST", "/repos/o/r/git/refs"):
            branchExists = true
            return ok(["ref": "refs/heads/inbox-george"], status: 201)
        case ("GET", _) where path.hasPrefix("/repos/o/r/git/commits/"):
            return ok(["tree": ["sha": "tree-\(max(tips, 1))"]])
        case ("POST", "/repos/o/r/git/trees"):
            return ok(["sha": "newtree-\(tips)"], status: 201)
        case ("POST", "/repos/o/r/git/commits"):
            commits += 1
            return ok(["sha": "commit-\(commits)"], status: 201)
        case ("PATCH", "/repos/o/r/git/refs/heads/inbox-george"):
            if movesToFail > 0 {
                movesToFail -= 1
                return AIHTTPResponse(status: 422)
            }
            return ok(["ref": "refs/heads/inbox-george"])
        case ("POST", "/repos/o/r/issues/7/comments"):
            return ok(["html_url": "https://github.com/o/r/pull/7#issuecomment-9"], status: 201)
        default:
            return AIHTTPResponse(status: 404)
        }
    }
}
