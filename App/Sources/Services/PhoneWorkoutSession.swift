import Foundation
import BinisoftKit
import GeorgeCore
#if os(iOS)
import HealthKit
#endif

/// Keeps George running while the iPhone is locked, so the voice coach keeps talking: a HealthKit
/// workout session on the iPhone itself (iOS 26) when no Apple Watch records the workout. It has no
/// workout builder – it doesn't save anything to Apple Health; George saves the workout as before.
@MainActor
final class PhoneWorkoutSession: NSObject {
    static let shared = PhoneWorkoutSession()

    #if os(iOS)
    private let healthStore = HKHealthStore()
    private var session: HKWorkoutSession?
    /// Between `begin` and `end`: a session recovered after that is ended, not kept.
    private var isWanted = false
    private var isRecovering = false
    #endif

    /// Starts the session unless the watch records the workout, the voice is off, or coaching in the
    /// background is switched off.
    func begin(kind: WorkoutKind, watchWillRecord: Bool) {
        #if os(iOS)
        guard session == nil, !watchWillRecord, !LaunchOptions.current.isDemo, CoachPrefs.voice,
              VoiceSettings.speakInBackground, HKHealthStore.isHealthDataAvailable() else { return }
        isWanted = true
        do {
            let session = try HKWorkoutSession(healthStore: healthStore, configuration: kind.healthConfiguration())
            session.delegate = self
            session.startActivity(with: Date())
            self.session = session
            AppLog.info("iPhone workout session started (keeps the coach running when locked)", category: "voice")
        } catch {
            AppLog.warning("iPhone workout session: \(error.localizedDescription)", category: "voice")
            recover()
        }
        #endif
    }

    func end() {
        #if os(iOS)
        isWanted = false
        guard let session else { return }
        // Cleared first: the delegate then reads the end as asked for.
        self.session = nil
        session.end()
        #endif
    }

    #if os(iOS)
    /// One try at the session the system still runs (George ended while it ran, then started again) –
    /// creating a new one fails while it does. Never in a loop: a failure is logged and left.
    private func recover() {
        guard !isRecovering else { return }
        isRecovering = true
        Task { @MainActor in
            defer { isRecovering = false }
            do {
                guard let recovered = try await healthStore.recoverActiveWorkoutSession() else { return }
                guard isWanted, session == nil else {
                    recovered.end()
                    return
                }
                recovered.delegate = self
                switch recovered.state {
                case .notStarted, .prepared:
                    recovered.startActivity(with: Date())
                case .running, .paused:
                    break
                default:
                    // Stopped or ended: finished off, so it doesn't block the next start.
                    recovered.end()
                    AppLog.warning("iPhone workout session recovered already ended", category: "voice")
                    return
                }
                session = recovered
                AppLog.info("iPhone workout session recovered", category: "voice")
            } catch {
                AppLog.warning("iPhone workout session not recovered: \(error.localizedDescription)", category: "voice")
            }
        }
    }

    /// The system ended or failed the session (not `end()`): it is let go, never restarted.
    private func letGo(_ ended: ObjectIdentifier, because reason: String) {
        guard let session, ObjectIdentifier(session) == ended else { return }
        self.session = nil
        AppLog.warning("iPhone workout session \(reason) – the coach may pause when the iPhone locks", category: "voice")
    }

    fileprivate static func name(of state: HKWorkoutSessionState) -> String {
        switch state {
        case .notStarted: return "not started"
        case .prepared: return "prepared"
        case .running: return "running"
        case .paused: return "paused"
        case .stopped: return "stopped"
        case .ended: return "ended"
        @unknown default: return "state \(state.rawValue)"
        }
    }
    #endif
}

#if os(iOS)
extension PhoneWorkoutSession: HKWorkoutSessionDelegate {
    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                                    from fromState: HKWorkoutSessionState, date: Date) {
        let id = ObjectIdentifier(workoutSession)
        Task { @MainActor in
            AppLog.info("iPhone workout session: \(PhoneWorkoutSession.name(of: fromState)) → \(PhoneWorkoutSession.name(of: toState))",
                        category: "voice")
            if toState == .ended { self.letGo(id, because: "ended by the system") }
        }
    }

    nonisolated func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: any Error) {
        let id = ObjectIdentifier(workoutSession)
        let message = error.localizedDescription
        Task { @MainActor in
            self.letGo(id, because: "failed: \(message)")
        }
    }
}
#endif
