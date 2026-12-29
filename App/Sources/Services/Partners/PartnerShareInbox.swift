#if !os(watchOS)
import Foundation
import CloudKit
#if os(iOS)
import UIKit
#else
import AppKit
import BinisoftKit
#endif

/// Circle invitations the system accepted for George (a tapped invite link): the app and scene
/// delegates put them here, `PartnerStore` takes them out – also when one arrives before the store
/// is ready (a cold launch from the link).
@MainActor
final class PartnerShareInbox {
    static let shared = PartnerShareInbox()

    private var waiting: [CKShare.Metadata] = []
    /// Set by `PartnerStore`: something arrived.
    var onArrival: (@MainActor () -> Void)?

    func deliver(_ metadata: CKShare.Metadata) {
        waiting.append(metadata)
        onArrival?()
    }

    /// Everything that arrived since the last call.
    func take() -> [CKShare.Metadata] {
        let all = waiting
        waiting = []
        return all
    }
}

#if os(iOS)
/// iOS: George's app delegate (`@UIApplicationDelegateAdaptor`). It only names the scene delegate,
/// which is where iOS hands over an accepted CloudKit share. SwiftUI keeps managing the windows;
/// `.onOpenURL` and `.onContinueUserActivity` in `RootView` stay as they are.
final class GeorgeAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = GeorgeSceneDelegate.self
        return configuration
    }
}

/// Receives a circle invitation the person tapped: while George runs, and on a launch from the link.
/// Also puts the testing button's window on each app window (`TestingOverlay`, TestFlight builds).
final class GeorgeSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let windowScene = scene as? UIWindowScene, session.role == .windowApplication {
            MainActor.assumeIsolated { TestingOverlay.attach(to: windowScene) }
        }
        guard let metadata = connectionOptions.cloudKitShareMetadata else { return }
        MainActor.assumeIsolated { PartnerShareInbox.shared.deliver(metadata) }
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        guard let windowScene = scene as? UIWindowScene else { return }
        MainActor.assumeIsolated { TestingOverlay.detach(windowScene) }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        MainActor.assumeIsolated { PartnerShareInbox.shared.deliver(cloudKitShareMetadata) }
    }
}
#endif

#if os(macOS)
/// macOS: George's app delegate (`@NSApplicationDelegateAdaptor`, in place of the kit's
/// `MainWindowGuard`, which it keeps and forwards to) – it also receives accepted CloudKit shares.
final class GeorgeMacAppDelegate: NSObject, NSApplicationDelegate {
    private let windowGuard = MainWindowGuard()

    func applicationDidFinishLaunching(_ notification: Notification) {
        windowGuard.applicationDidFinishLaunching(notification)
    }

    func application(_ application: NSApplication, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        MainActor.assumeIsolated { PartnerShareInbox.shared.deliver(metadata) }
    }
}
#endif
#endif
