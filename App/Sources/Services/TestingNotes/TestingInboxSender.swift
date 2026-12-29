import Foundation
import Observation
import Security
import BinisoftKit
import BinisoftKitCore
import GeorgeCore
#if os(iOS)
import UIKit
#endif

/// Send to Claude (docs/TESTING_NOTES.md): the inbox pull request, the owner's GitHub token, and one
/// send at a time. The token lives only in this app's Keychain (iCloud Keychain brings it to the
/// owner's other devices) and is only ever sent to api.github.com. Demo: a made-up inbox, nothing sent.
@MainActor
@Observable
final class TestingInboxSender {
    static let shared = TestingInboxSender(demo: LaunchOptions.current.isDemo)

    enum State: Equatable {
        case idle
        case sending
        /// GitHub has them; the comment's page, when GitHub said.
        case sent(count: Int, url: URL?)
        case failed(String)
    }

    /// Where the notes go; nil: Send to Claude isn't set up on this device.
    private(set) var address: TestingInbox.Address?
    private(set) var state: State = .idle
    let isDemo: Bool
    /// GitHub answers in seconds: a short timeout, no cookies, no cache (the token is in the headers).
    @ObservationIgnored private let transport: AIHTTPTransport = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 300
        configuration.waitsForConnectivity = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return AIHTTPTransport(session: URLSession(configuration: configuration))
    }()
    @ObservationIgnored private var sending: Task<Void, Never>?
    /// Lists showing the result: it is cleared once the last one closes.
    @ObservationIgnored private var openLists = 0

    init(demo: Bool) {
        isDemo = demo
        address = demo ? TestingInbox.Address(owner: "Binisoft-at", repo: "george-inbox", pull: 1)
                       : TestingInboxKeychain.read()?.address
    }

    var isSending: Bool { state == .sending }

    /// Reads the Keychain again: set up or removed on another device meanwhile.
    func refresh() {
        guard !isDemo, !isSending else { return }
        address = TestingInboxKeychain.read()?.address
    }

    func listAppeared() {
        openLists += 1
        refresh()
    }

    func listDisappeared() {
        openLists = max(0, openLists - 1)
        if openLists == 0, !isSending { state = .idle }
    }

    /// The Send to Claude row in Testing Notes: in test builds, and wherever it is set up – not in a
    /// build for App Review (`TestingNotesStore.onInTestBuilds` false) that nobody set up.
    var isOffered: Bool { isDemo || address != nil || TestingNotesStore.onInTestBuilds }

    // MARK: Setting up

    /// Checks the link and the token with GitHub, then keeps them. A reason for the person when it
    /// didn't work.
    func setUp(link: String, token: String) async -> String? {
        guard let address = TestingInbox.Address.parse(link) else {
            return "That isn't a pull request link. Copy it from the inbox pull request on github.com – it looks like github.com/owner/repo/pull/1."
        }
        // Changing only the inbox: an empty field keeps the token already kept (GitHub shows a token once).
        let entered = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = entered.isEmpty && !isDemo ? (TestingInboxKeychain.read()?.token ?? "") : entered
        guard !key.isEmpty else { return "Paste the token too." }
        guard !isDemo else {
            self.address = address
            return nil
        }
        do {
            try await TestingInbox.check(address, token: key, transport: transport)
        } catch TestingInbox.Failure.noAccess {
            // Setting up, a 404 is mostly a wrong link.
            return "GitHub doesn't show that pull request to this token. Check the link (the inbox's open pull request), and that the token has access to the inbox repository with Contents and Pull requests set to Read and write."
        } catch let failure as TestingInbox.Failure {
            return failure.message
        } catch {
            return TestingInbox.Failure.offline.message
        }
        do {
            try TestingInboxKeychain.save(.init(address: address, token: key))
        } catch {
            self.address = TestingInboxKeychain.read()?.address
            return "The token couldn't be saved in the Keychain. Restart the device and try again."
        }
        self.address = address
        if !isSending { state = .idle }
        AppLog.info("Send to Claude set up: \(address.display)", category: "testing")
        return nil
    }

    /// Forgets the inbox and the token here (and, through iCloud Keychain, on the other devices).
    func remove() {
        guard !isSending else { return }
        if !isDemo { TestingInboxKeychain.delete() }
        address = nil
        state = .idle
        AppLog.notice("Send to Claude removed", category: "testing")
    }

    // MARK: Sending

    /// Sends the unsent notes (all of them with `includeSent`) and marks them as sent once GitHub has
    /// them. Keeps going for a while when George goes to the background.
    func send(includeSent: Bool) {
        guard !isSending, address != nil else { return }
        let store = TestingNotesStore.shared
        guard let package = store.package(includeSent: includeSent) else { return }
        let sentNotes = package.notes
        if isDemo {
            state = .sent(count: sentNotes.count, url: address?.webURL)
            return
        }
        // The whole item, fresh: another device may have changed the inbox or the token.
        guard let setup = TestingInboxKeychain.read() else {
            state = .failed("Send to Claude isn't set up on this device anymore (the token is gone from the Keychain). Set it up again.")
            self.address = nil
            return
        }
        self.address = setup.address
        let inbox = setup.address
        var pictures: [String: Data] = [:]
        for picture in package.pictures {
            pictures[picture.path] = store.imageData(picture.file)
        }
        state = .sending
        let transport = transport
        let task = Task { [weak self] in
            do {
                let receipt = try await TestingInbox.send(package, pictures: pictures, to: inbox, token: setup.token,
                                                          transport: transport)
                // Only the notes as they were sent: one edited meanwhile stays to send.
                store.markSent(unchanged: sentNotes)
                self?.state = .sent(count: sentNotes.count, url: receipt.commentURL)
                AppLog.info("Testing notes sent: \(sentNotes.count) to \(inbox.display), \(receipt.folder)", category: "testing")
            } catch is CancellationError {
                self?.state = .failed("Sending stopped when George went to the background. Nothing is marked as sent – try again.")
            } catch let failure as TestingInbox.Failure {
                self?.state = .failed(failure.message)
                AppLog.error("Testing notes not sent: \(failure)", category: "testing")
            } catch {
                self?.state = .failed(TestingInbox.Failure.offline.message)
                AppLog.error("Testing notes not sent: \(error.localizedDescription)", category: "testing")
            }
            self?.sending = nil
        }
        sending = task
        #if os(iOS)
        // A little time in the background; when it runs out, the send stops cleanly.
        let time = BackgroundTime(name: "Send testing notes") { task.cancel() }
        Task {
            await task.value
            time.end()
        }
        #endif
    }
}

#if os(iOS)
/// A little time in the background, so a send that has started finishes when George is left.
@MainActor
private final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init(name: String, expired: @escaping @MainActor @Sendable () -> Void) {
        id = UIApplication.shared.beginBackgroundTask(withName: name) { [weak self] in
            MainActor.assumeIsolated {
                expired()
                self?.end()
            }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
#endif

/// The inbox and the token as one Keychain item of this app (synchronizable: set up once for the
/// owner's iPhone, iPad and Mac). Never logged, never shown.
enum TestingInboxKeychain {
    struct Setup: Codable {
        var address: TestingInbox.Address
        var token: String
    }

    private static let service = "at.binisoft.george.testing-inbox"
    private static let account = "github"

    static func read() -> Setup? {
        var query = baseQuery
        query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            if status != errSecItemNotFound, status != errSecMissingEntitlement {
                AppLog.warning("Send to Claude: Keychain read failed (\(status))", category: "testing")
            }
            return nil
        }
        return try? JSONDecoder().decode(Setup.self, from: data)
    }

    struct SaveError: Error {
        let status: OSStatus
    }

    /// Replaces the item in place (a failed save leaves the old one, here and on the other devices).
    static func save(_ setup: Setup) throws {
        let data = try JSONEncoder().encode(setup)
        var query = baseQuery
        query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        var status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var attributes = baseQuery
            attributes[kSecValueData as String] = data
            attributes[kSecAttrSynchronizable as String] = true
            attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            attributes[kSecAttrLabel as String] = "George testing inbox (GitHub token)"
            status = SecItemAdd(attributes as CFDictionary, nil)
        }
        guard status == errSecSuccess else {
            AppLog.error("Send to Claude: Keychain save failed (\(status))", category: "testing")
            throw SaveError(status: status)
        }
    }

    static func delete() {
        var query = baseQuery
        query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess, status != errSecItemNotFound {
            AppLog.warning("Send to Claude: Keychain delete failed (\(status))", category: "testing")
        }
    }

    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecUseDataProtectionKeychain as String: true,
        ]
    }
}
