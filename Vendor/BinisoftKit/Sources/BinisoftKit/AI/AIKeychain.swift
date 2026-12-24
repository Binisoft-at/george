#if os(iOS) || os(macOS)
import Foundation
import Security
import BinisoftKitCore

/// The owner's Anthropic API key in the Keychain – the only place it is ever stored.
///
/// One generic password (service `at.binisoft.ai.anthropic`, account `api-key`) in the keychain
/// access group every Binisoft app shares (Info.plist `BinisoftSharedKeychainGroup` =
/// `$(SHARED_KEYCHAIN_GROUP)`), synchronizable through iCloud Keychain: pasted once in any app's
/// Settings → AI, it works in all Binisoft apps on all the owner's devices.
///
/// Without the shared group (unsigned builds, a missing entitlement) the key is kept in the app's
/// own group and a notice is logged. The key itself is never logged or shown – only `AIKey.hint`.
public enum AIKeychain {
    public static let service = "at.binisoft.ai.anthropic"
    public static let account = "api-key"

    /// Where the key was saved.
    public enum Location: Sendable, Equatable {
        /// Shared by every Binisoft app.
        case shared
        /// Only this app (the shared group wasn't available).
        case thisApp
    }

    /// The Keychain refused to save the key.
    public struct SaveError: Error, Sendable, Equatable {
        public let status: OSStatus

        /// For the person.
        public var message: String {
            "The key couldn't be saved in the Keychain (error \(status)). Restart the device and try again."
        }
    }

    // MARK: Read

    /// The saved key, or nil.
    public static func read(identifiers: AppIdentifiers = .main) -> String? {
        if let group = identifiers.sharedKeychainGroup, let key = copy(group: group) { return key }
        return copy(group: nil)
    }

    /// Whether a key is saved (without handing it out).
    public static func hasKey(identifiers: AppIdentifiers = .main) -> Bool {
        read(identifiers: identifiers) != nil
    }

    private static func copy(group: String?) -> String? {
        var query = baseQuery(group: group)
        query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data,
              let key = String(data: data, encoding: .utf8), !key.isEmpty else {
            if status != errSecSuccess, status != errSecItemNotFound, status != errSecMissingEntitlement {
                AppLog.warning("AI key: Keychain read failed (\(status))", category: "ai")
            }
            return nil
        }
        return key
    }

    // MARK: Save and delete

    /// Saves the key, replacing any earlier one. Returns where it went.
    @discardableResult
    public static func save(_ key: String, identifiers: AppIdentifiers = .main) throws -> Location {
        let data = Data(key.utf8)
        deleteAll()
        if let group = identifiers.sharedKeychainGroup {
            let status = add(data, group: group)
            if status == errSecSuccess {
                AppLog.info("AI key saved (\(AIKey.hint(for: key)), shared by all Binisoft apps)", category: "ai")
                return .shared
            }
            AppLog.notice("AI key: shared keychain group unavailable (\(status)) – saving for this app only", category: "ai")
        } else {
            AppLog.notice("AI key: no shared keychain group in Info.plist – saving for this app only", category: "ai")
        }
        let status = add(data, group: nil)
        guard status == errSecSuccess else {
            AppLog.error("AI key: Keychain save failed (\(status))", category: "ai")
            throw SaveError(status: status)
        }
        AppLog.info("AI key saved (\(AIKey.hint(for: key)), this app only)", category: "ai")
        return .thisApp
    }

    /// Removes the key everywhere this app can reach: from every Binisoft app on every device of
    /// the owner (iCloud Keychain syncs the deletion).
    public static func delete() {
        deleteAll()
        AppLog.notice("AI key removed", category: "ai")
    }

    private static func add(_ data: Data, group: String?) -> OSStatus {
        var attributes = baseQuery(group: group)
        attributes[kSecValueData as String] = data
        attributes[kSecAttrSynchronizable as String] = true
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        attributes[kSecAttrLabel as String] = "Anthropic API key (Binisoft apps)"
        attributes[kSecAttrDescription as String] = "Used by the AI features of Binisoft apps"
        return SecItemAdd(attributes as CFDictionary, nil)
    }

    private static func deleteAll() {
        // No access group: every group this app may use (the shared one and its own).
        var query = baseQuery(group: nil)
        query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess, status != errSecItemNotFound {
            AppLog.warning("AI key: Keychain delete failed (\(status))", category: "ai")
        }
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
#endif
