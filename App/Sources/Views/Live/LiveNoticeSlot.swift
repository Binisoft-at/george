import SwiftUI
import Accessibility
import BinisoftKit
import TipKit
import GeorgeCore

/// What live mode's notice slot above the coach bar can show. One at a time, the first that applies
/// wins: a set done off plan (or the "just looking" pill), the question after an exercise, the
/// energy check-in, the voice coach's introduction, the watch that stopped recording, a celebration.
/// George AI's line goes right after the off-plan card when it answers a question, and before the
/// celebration when it's an automatic cue.
enum LiveNotice: Equatable {
    case offPlan(LiveWorkoutController.OffPlanNotice)
    case coach(LiveCoachAI.Line)
    case viewing
    case feedback(LiveWorkoutController.EffortRequest)
    case energy
    case voiceIntro
    case watchStop(String)
    case celebration(LiveWorkoutController.Celebration)

    /// Which notice it is: a new key is a new notice (it slides in, VoiceOver announces it); an
    /// answer on the same card keeps its key.
    var key: String {
        switch self {
        case .offPlan(let notice): return "offPlan-\(notice.id)"
        case .coach(let line): return "coach-\(line.id)"
        case .viewing: return "viewing"
        case .feedback(let request): return "feedback-\(request.id)"
        case .energy: return "energy"
        case .voiceIntro: return "voiceIntro"
        case .watchStop(let text): return "watchStop-\(text)"
        case .celebration(let celebration): return "celebration-\(celebration.id)"
        }
    }
}

/// The one notice above the coach bar, and the Undo for the last tick. Notices used to stack (and
/// two floated over the page at a fixed height); now the most important one shows and the rest wait.
/// The Undo goes where it can be reached: in the header of the card that tick caused (the question
/// after an exercise's last set, the off-plan card), as the pill when nothing else shows, and as a
/// compact second row under any other notice.
struct LiveNoticeSlot: View {
    let motivation: MotivationStyle
    @Environment(LiveWorkoutController.self) private var live
    @Environment(HealthKitManager.self) private var health
    @Environment(GeorgeAIModel.self) private var ai: GeorgeAIModel?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Prefs.voiceBannerSeen) private var voiceBannerSeen = false
    @AppStorage(Prefs.voiceCoach) private var voiceOn = true

    var body: some View {
        let notice = currentNotice
        let tick = live.undoableTick
        let undoInCard = tick != nil && notice.map { carriesUndo($0, tick: tick) } == true
        VStack(spacing: 8) {
            if let notice {
                card(notice, undo: undoInCard ? tick : nil)
                    .id(notice.key)
                    .transition(transition)
            }
            if let tick, !undoInCard {
                UndoTickPill(tick: tick)
                    .transition(transition)
            }
        }
        .animation(.snappy, value: notice?.key)
        .animation(.snappy, value: tick?.id)
        .onChange(of: notice != nil || tick != nil, initial: true) { _, showing in
            live.noticeShowing = showing
            // Live mode's tips wait while a card shows: one thing to read at a time.
            GeorgeTips.liveNoticeShowing = showing
        }
        .onChange(of: notice?.key) { old, new in
            guard new != nil, new != old, let current = currentNotice else { return }
            announce(current)
        }
    }

    private var transition: AnyTransition {
        reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity)
    }

    /// The notice that shows, in order of what matters most.
    private var currentNotice: LiveNotice? {
        if let notice = live.offPlanNotice { return .offPlan(notice) }
        let coachLine = ai?.live.line
        if let coachLine, coachLine.asked || coachLine.change != nil { return .coach(coachLine) }
        if live.isViewingElsewhere { return .viewing }
        if let request = live.effortRequest { return .feedback(request) }
        if live.needsEnergyCheckIn { return .energy }
        if !voiceBannerSeen && voiceOn && !LaunchOptions.current.isDemo { return .voiceIntro }
        if let text = live.watchStopNotice { return .watchStop(text) }
        if let coachLine { return .coach(coachLine) }
        if let celebration = live.celebration { return .celebration(celebration) }
        return nil
    }

    /// The card is about that tick: its Undo goes in the card's header.
    private func carriesUndo(_ notice: LiveNotice, tick: LiveWorkoutController.UndoableTick?) -> Bool {
        guard let tick else { return false }
        switch notice {
        case .feedback(let request): return request.setID == tick.setID
        case .offPlan: return true
        default: return false
        }
    }

    @ViewBuilder
    private func card(_ notice: LiveNotice, undo tick: LiveWorkoutController.UndoableTick?) -> some View {
        let onUndo: (() -> Void)? = tick == nil ? nil : { live.undoLastTick() }
        switch notice {
        case .offPlan(let offPlan):
            OffPlanCard(notice: offPlan, onUndo: onUndo, undoText: tick?.text ?? "")
        case .coach(let line):
            LiveCoachLineCard(line: line)
        case .viewing:
            ViewingPill()
        case .feedback(let request):
            FeedbackCard(request: request, onUndo: onUndo, undoText: tick?.text ?? "")
        case .energy:
            EnergyCheckInCard(readiness: CoachPrefs.healthSignals ? health.readiness : nil) { live.recordEnergy($0) }
        case .voiceIntro:
            VoiceIntroBanner()
        case .watchStop:
            WatchStopNotice()
        case .celebration(let celebration):
            CelebrationBanner(celebration: celebration, motivation: motivation)
        }
    }

    /// VoiceOver hears a new notice as it appears – it shows away from where the focus is.
    private func announce(_ notice: LiveNotice) {
        let text: String
        switch notice {
        case .offPlan(let offPlan):
            text = "Off plan: \(offPlan.itemName). \(offPlan.setText) counted."
        case .coach(let line):
            text = "George: \(line.text)"
        case .viewing:
            text = live.currentItem.map { "Just looking. Due now: \($0.name)." } ?? "Just looking."
        case .feedback(let request):
            text = "\(request.itemName) done. " + (request.asksFatigue ? "How fatigued are the muscles?" : "Reps left in the tank on the last set?")
        case .energy:
            text = "How's your energy today?"
        case .voiceIntro:
            text = "The voice coach speaks out loud. Keep it, headphones only, or off."
        case .watchStop(let message):
            text = message
        case .celebration(let celebration):
            text = celebration.subtitle.isEmpty ? celebration.title : "\(celebration.title). \(celebration.subtitle)"
        }
        AccessibilityNotification.Announcement(text).post()
    }
}
