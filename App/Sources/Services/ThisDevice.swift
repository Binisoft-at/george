import Foundation
import Security
import SwiftData
import GeorgeCore
#if os(iOS)
import UIKit
#endif

/// This install as the owner of a running workout (`WorkoutSession.liveDeviceID`, GeorgeCore
/// `LiveOwner`): an id made once and kept on this device, plus the kind of device – never the
/// device's name, which often holds a person's name.
enum ThisDevice {
    /// Made on first use and kept in UserDefaults (device-local). On iPhone and iPad also in the
    /// Keychain for this device only: UserDefaults moved to a new device (a backup restored, Quick
    /// Start) come without it, and that device makes an id of its own – two devices never pass for
    /// one (a running workout's owner, the merge lease). Reinstalled, the device keeps its id.
    static let installID: String = {
        let defaults = UserDefaults.standard
        let stored = defaults.string(forKey: Prefs.installID).flatMap { $0.isEmpty ? nil : $0 }
        var id = stored
        #if os(iOS)
        let kept = DeviceKeychain.read()
        if id != nil, kept == .missing, defaults.bool(forKey: Prefs.installIDOnDevice) {
            // Its Keychain copy was written here before: this is another device.
            id = nil
        } else if id == nil, case .found(let earlier) = kept {
            id = earlier
        }
        #endif
        let result = id ?? UUID().uuidString
        if result != stored { defaults.set(result, forKey: Prefs.installID) }
        #if os(iOS)
        // Not while the Keychain can't be read (before the first unlock): it may hold it already.
        if kept != .unreadable, kept != .found(result), DeviceKeychain.write(result) {
            defaults.set(true, forKey: Prefs.installIDOnDevice)
        } else if kept == .found(result), !defaults.bool(forKey: Prefs.installIDOnDevice) {
            defaults.set(true, forKey: Prefs.installIDOnDevice)
        }
        #endif
        return result
    }()

    @MainActor
    static var kind: LiveOwner.Kind {
        #if os(macOS)
        return .mac
        #else
        return UIDevice.current.userInterfaceIdiom == .pad ? .pad : .phone
        #endif
    }

    @MainActor
    static var owner: LiveOwner { LiveOwner(id: installID, kind: kind) }

    /// "Running on your Mac" for a workout in progress elsewhere ("Running on another device" when
    /// nobody claims it – older builds).
    @MainActor
    static func runningTitle(for session: WorkoutSession) -> String {
        LiveOwnership.runningTitle(owner: LiveOwner(raw: session.liveDeviceID), localID: installID, localKind: kind)
    }

    /// "your Mac", "your other iPhone", "another device" – where a workout in progress runs.
    @MainActor
    static func ownerName(of session: WorkoutSession) -> String {
        LiveOwnership.deviceName(of: LiveOwner(raw: session.liveDeviceID), localID: installID, localKind: kind)
    }
}

#if os(iOS)
/// The install id in this device's Keychain, never synced and never moved to another device.
private enum DeviceKeychain {
    enum Read: Equatable {
        case found(String)
        case missing
        case unreadable
    }

    private static var base: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "george.installID",
         kSecAttrAccount as String: "install"]
    }

    static func read() -> Read {
        var query = base
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound { return .missing }
        guard status == errSecSuccess, let data = item as? Data, let id = String(data: data, encoding: .utf8), !id.isEmpty else {
            return .unreadable
        }
        return .found(id)
    }

    static func write(_ id: String) -> Bool {
        SecItemDelete(base as CFDictionary)
        var item = base
        item[kSecValueData as String] = Data(id.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}
#endif
