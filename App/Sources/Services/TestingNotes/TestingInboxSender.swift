import Foundation
import Observation
import Security
import BinisoftKit
import BinisoftKitCore
import GeorgeCore
#if os(iOS)
import UIKit
#endif

/// Send to Claude (docs/TESTING_NOTES.md): the connection to the owner's private test-notes repository
/// (shared by all Binisoft apps) and one send at a time. The token lives only in the Keychain item all
/// Binisoft apps share (iCloud Keychain brings it to the owner's other devices) and only ever goes to
/// api.github.com. Logs hold counts and status codes only. Demo: a made-up connection, nothing sent.
@MainActor
@Observable
final class TestingInboxSender {
    static let shared = TestingInboxSender(demo: LaunchOptions.current.isDemo)

    enum State: Equatable {
        case idle
        case sending
        /// GitHub has them. `reachedChat`: the comment is on the inbox pull request the chat watches;
        /// else only the commit is there and the notes stay to send. `url`: the comment, or the folder.
        case sent(count: Int, url: URL?, reachedChat: Bool)
        case failed(String)
    }

    /// Where the notes go; nil: not connected (in any Binisoft app on this device).
    private(set) var repository: TestingInbox.Repository?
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
    /// The storage George opened at launch, for the log's header (as Settings → App Log copies it).
    @ObservationIgnored var storageMode: StorageMode?
    /// Lists showing the result: it is cleared once the last one closes.
    @ObservationIgnored private var openLists = 0

    init(demo: Bool) {
        isDemo = demo
        repository = demo ? .standard : TestNotesKeychain.read()?.repository
    }

    var isSending: Bool { state == .sending }

    /// Reads the Keychain again: connected or disconnected in another app or on another device meanwhile.
    func refresh() {
        guard !isDemo, !isSending else { return }
        repository = TestNotesKeychain.read()?.repository
    }

    func listAppeared() {
        openLists += 1
        refresh()
    }

    func listDisappeared() {
        openLists = max(0, openLists - 1)
        if openLists == 0, !isSending { state = .idle }
    }

    /// The Send to Claude row in Testing Notes: in test builds, and wherever it is connected – not in a
    /// build for App Review (`TestingNotesStore.onInTestBuilds` false) that nobody connected.
    var isOffered: Bool { isDemo || repository != nil || TestingNotesStore.onInTestBuilds }

    // MARK: Connecting

    /// Checks the token with GitHub (the repository must be readable and private), then keeps it for
    /// all Binisoft apps. A reason for the person when it didn't work.
    func connect(token entered: String) async -> String? {
        let key = entered.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return "Paste the token." }
        // Fine-grained tokens only: a classic token reaches all of the owner's repositories.
        guard key.hasPrefix("github_pat_") else {
            return "That isn't a fine-grained token (they start with github_pat_). Make one for the test-notes repository only – the steps are above."
        }
        // A new token for the repository already connected, else the standard one.
        let target = repository ?? .standard
        guard !isDemo else {
            repository = target
            return nil
        }
        do {
            try await TestingInbox.check(target, token: key, transport: transport)
        } catch TestingInbox.Failure.noAccess {
            return "GitHub doesn't show \(target.fullName) to this token. Make it with Resource owner \(target.owner) and Repository access: Only select repositories → \(target.name), and approve it if \(target.owner) asks."
        } catch TestingInbox.Failure.badToken {
            return "GitHub didn't accept this token. Check that you copied all of it, or make a new one (steps above)."
        } catch let failure as TestingInbox.Failure {
            return failure.message
        } catch {
            return TestingInbox.Failure.offline.message
        }
        do {
            try TestNotesKeychain.save(.init(repository: target.fullName, token: key))
        } catch {
            repository = TestNotesKeychain.read()?.repository
            return "The token couldn't be saved in the Keychain. Restart the device and try again."
        }
        repository = target
        if !isSending { state = .idle }
        AppLog.info("Test notes connected", category: "testing")
        return nil
    }

    /// Disconnects every Binisoft app (one Keychain item for all of them), here and, through iCloud
    /// Keychain, on the other devices.
    func disconnect() {
        guard !isSending else { return }
        if !isDemo { TestNotesKeychain.delete() }
        repository = nil
        state = .idle
        AppLog.notice("Test notes disconnected (all Binisoft apps)", category: "testing")
    }

    // MARK: Sending

    /// Sends the unsent notes (all of them with `includeSent`) and marks them as sent once GitHub has
    /// them. Keeps going for a while when George goes to the background.
    func send(includeSent: Bool) {
        guard !isSending, repository != nil else { return }
        let store = TestingNotesStore.shared
        guard let package = store.package(includeSent: includeSent) else { return }
        let sentNotes = package.notes
        if isDemo {
            state = .sent(count: sentNotes.count, url: nil, reachedChat: true)
            return
        }
        // The whole item, fresh: another app or device may have changed or removed it.
        guard let item = TestNotesKeychain.read(), let target = item.repository else {
            state = .failed("Send to Claude isn't connected anymore – it was disconnected in another Binisoft app or on another device. Connect it again.")
            repository = nil
            return
        }
        repository = target
        var pictures: [String: Data] = [:]
        for picture in package.pictures {
            pictures[picture.path] = store.imageData(picture.file)
        }
        let log = AppLog.exportText(appName: AppInfo.name, mode: storageMode)
        state = .sending
        let transport = transport
        let task = Task { [weak self] in
            do {
                let receipt = try await TestingInbox.send(package, pictures: pictures, log: log, to: target,
                                                          token: item.token, transport: transport)
                if receipt.reachedChat {
                    // Only the notes as they were sent: one edited meanwhile stays to send.
                    store.markSent(unchanged: sentNotes)
                    self?.state = .sent(count: sentNotes.count, url: receipt.commentURL, reachedChat: true)
                } else {
                    // No inbox pull request open: the commit is all, the chat gets no message. The notes
                    // stay to send, so a send once the inbox is open reaches the chat.
                    let folder = target.webURL?.appending(path: "tree/\(receipt.commit)/\(receipt.folder)")
                    self?.state = .sent(count: sentNotes.count, url: folder, reachedChat: false)
                }
                AppLog.info("Test notes sent: \(sentNotes.count) notes, \(pictures.count) pictures, comment \(receipt.reachedChat ? "yes" : "no")",
                            category: "testing")
            } catch is CancellationError {
                self?.state = .failed("Sending stopped when George went to the background. Nothing is marked as sent – try again.")
                AppLog.notice("Test notes not sent: cancelled", category: "testing")
            } catch let failure as TestingInbox.Failure {
                self?.state = .failed(failure.message)
                AppLog.error("Test notes not sent: \(failure.logCode)", category: "testing")
            } catch {
                self?.state = .failed(TestingInbox.Failure.offline.message)
                AppLog.error("Test notes not sent: other error", category: "testing")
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

/// The test-notes connection all Binisoft apps share (README.md of the test-notes repository): one
/// Keychain item – service `at.binisoft.test-notes`, account `github`, the shared keychain group,
/// synchronizable, readable after the first unlock – holding `{"repository": …, "token": …}`. Without
/// the shared group (unsigned builds) George's own group is used. Never logged, never shown.
enum TestNotesKeychain {
    struct Item: Codable {
        var repository: String
        var token: String
    }

    static let service = "at.binisoft.test-notes"
    static let account = "github"

    /// The shared item; George's own group only where the shared group can't be used (so an item left
    /// there never outlives a disconnect in another app).
    static func read(identifiers: AppIdentifiers = .main) -> (repository: TestingInbox.Repository?, token: String)? {
        if let group = identifiers.sharedKeychainGroup {
            let shared = copy(group: group)
            guard shared.status == errSecMissingEntitlement else {
                return shared.item.map { (TestingInbox.Repository($0.repository), $0.token) }
            }
        }
        return copy(group: nil).item.map { (TestingInbox.Repository($0.repository), $0.token) }
    }

    struct SaveError: Error {
        let status: OSStatus
    }

    /// Replaces the item in place (a failed save leaves the old one, here, in the other apps and on the
    /// other devices).
    static func save(_ item: Item, identifiers: AppIdentifiers = .main) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        let data = try encoder.encode(item)
        if let group = identifiers.sharedKeychainGroup {
            let status = write(data, group: group)
            if status == errSecSuccess { return }
            // Only a build without the shared group falls back to George's own (read() does the same).
            guard status == errSecMissingEntitlement else {
                AppLog.error("Test notes: Keychain save failed (\(status))", category: "testing")
                throw SaveError(status: status)
            }
            AppLog.notice("Test notes: shared keychain group unavailable, this app only", category: "testing")
        }
        let status = write(data, group: nil)
        guard status == errSecSuccess else {
            AppLog.error("Test notes: Keychain save failed (\(status))", category: "testing")
            throw SaveError(status: status)
        }
    }

    /// Removes the item from every group George can reach – for all Binisoft apps.
    static func delete() {
        var query = baseQuery(group: nil)
        query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess, status != errSecItemNotFound {
            AppLog.warning("Test notes: Keychain delete failed (\(status))", category: "testing")
        }
    }

    private static func copy(group: String?) -> (item: Item?, status: OSStatus) {
        var query = baseQuery(group: group)
        query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            if status != errSecItemNotFound, status != errSecMissingEntitlement, status != errSecSuccess {
                AppLog.warning("Test notes: Keychain read failed (\(status))", category: "testing")
            }
            return (nil, status)
        }
        return ((try? JSONDecoder().decode(Item.self, from: data)), status)
    }

    private static func write(_ data: Data, group: String?) -> OSStatus {
        var query = baseQuery(group: group)
        query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        guard status == errSecItemNotFound else { return status }
        var attributes = baseQuery(group: group)
        attributes[kSecValueData as String] = data
        attributes[kSecAttrSynchronizable as String] = true
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        attributes[kSecAttrLabel as String] = "Binisoft test notes (GitHub token)"
        return SecItemAdd(attributes as CFDictionary, nil)
    }

    private static func baseQuery(group: String?) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecUseDataProtectionKeychain as String: true,
        ]
        if let group { query[kSecAttrAccessGroup as String] = group }
        return query
    }
}
