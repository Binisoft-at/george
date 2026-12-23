import SwiftUI
import GeorgeCore

/// The live pages' floating bottom bar (Liquid Glass, as floating controls are): the page's one
/// primary action in the action colour, centred. Edit is a tap on the set; +15 and Skip are on the
/// controls page. George never appears on the live pages.
struct LiveActionBar: ToolbarContent {
    let live: WatchLiveState
    /// Double Tap presses the primary – on the metrics page only, so one control owns the gesture.
    var usesDoubleTap = false
    /// Opens the end sheet (Finish once every set is done).
    let onFinish: () -> Void

    /// Bottom padding for a page's content: the bar's footprint (about 62 pt) plus a little.
    static let clearance: CGFloat = 64

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .bottomBar) {
            // Empty slots either side keep the primary in the centre.
            Color.clear
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)
            LivePrimaryButton(live: live, usesDoubleTap: usesDoubleTap, onFinish: onFinish)
            Color.clear
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)
        }
    }
}

/// Resume while paused, Start while a set waits and the Start button is on, Finish once no set is
/// open, otherwise Done for the set that's due.
private struct LivePrimaryButton: View {
    let live: WatchLiveState
    let usesDoubleTap: Bool
    let onFinish: () -> Void
    @Environment(WatchConnector.self) private var connector

    private enum Action {
        case resume, start, finish, done
    }

    private var action: Action {
        if live.isPaused { return .resume }
        if live.primaryIsStart { return .start }
        if !live.hasOpenSet { return .finish }
        return .done
    }

    var body: some View {
        let next = action
        Button {
            perform(next)
        } label: {
            // Navy on the peach tint: the system's white wouldn't read on it.
            Label(Self.title(next), systemImage: Self.symbol(next))
                .labelStyle(.titleAndIcon)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(Color.onBrand)
        }
        .buttonStyle(.glassProminent)
        .tint(Color.brand)
        .handGestureShortcut(.primaryAction, isEnabled: usesDoubleTap)
        .accessibilityLabel(Text(Self.spoken(next)))
    }

    private func perform(_ tapped: Action) {
        switch tapped {
        case .finish:
            onFinish()
        case .resume, .start, .done:
            // The same logic as the Action button's Next Set; the state shown, so Done logs the set
            // on screen by id.
            connector.performPrimaryAction(shown: live)
        }
    }

    private static func title(_ action: Action) -> String {
        switch action {
        case .resume: "Resume"
        case .start: "Start"
        case .finish: "Finish"
        case .done: "Done"
        }
    }

    private static func symbol(_ action: Action) -> String {
        switch action {
        case .resume, .start: "play.fill"
        case .finish: "flag.checkered"
        case .done: "checkmark"
        }
    }

    private static func spoken(_ action: Action) -> String {
        switch action {
        case .resume: "Resume workout"
        case .start: "Start set"
        case .finish: "Finish workout"
        case .done: "Done set"
        }
    }
}
