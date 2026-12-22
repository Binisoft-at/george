import SwiftUI
import BinisoftKit
import GeorgeCore

/// Where live mode zooms out of on iPhone and iPad (`LiveWorkoutController.zoomSource`).
enum LiveZoomSource: Hashable {
    /// The Today hero's Start or Continue.
    case todayHero
    /// The minimised workout bar under the tabs (`NowPlayingAccessory`).
    case accessory
}

private struct LiveZoomNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    /// RootView's namespace for live mode's zoom: the sources and the cover match in it.
    var liveZoomNamespace: Namespace.ID? {
        get { self[LiveZoomNamespaceKey.self] }
        set { self[LiveZoomNamespaceKey.self] = newValue }
    }
}

extension View {
    /// Marks this view as a place live mode zooms out of (iPhone, iPad); nothing on the Mac.
    func liveZoomSource(_ source: LiveZoomSource) -> some View {
        modifier(LiveZoomSourceModifier(source: source))
    }
}

private struct LiveZoomSourceModifier: ViewModifier {
    let source: LiveZoomSource
    @Environment(\.liveZoomNamespace) private var namespace

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS)
        if let namespace {
            content.matchedTransitionSource(id: source, in: namespace)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

#if os(iOS)
/// Live mode's one full-screen cover on iPhone and iPad: the workout, and once it is finished the
/// celebration in the same place – a crossfade instead of a dismiss and a second cover. The finish
/// sheet opens over it (`showFinishSheet`), from the coach bar, the menu, the panel, the watch or
/// the Live Activity alike.
struct LiveCoverRoot: View {
    @Environment(LiveWorkoutController.self) private var live
    @Environment(\.liveZoomNamespace) private var zoomNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The summary on screen: it stays while the cover slides away (Done clears the controller's).
    @State private var shownSummary: LiveWorkoutController.FinishSummary?

    var body: some View {
        @Bindable var live = live
        ZStack {
            if let summary = celebrated {
                FinishCelebrationView(summary: summary)
                    .transition(transition)
            } else {
                LiveWorkoutView()
                    .transition(transition)
            }
        }
        .onChange(of: live.summary?.id, initial: true) { _, _ in
            if let summary = live.summary { shownSummary = summary }
        }
        // A workout started under the celebration (from the watch, a link) takes over: the old
        // summary goes, or it would hold the cover up after that workout is minimised.
        .onChange(of: live.isActive) { _, active in
            if active, live.summary != nil { live.summary = nil }
        }
        .sheet(isPresented: $live.showFinishSheet) {
            FinishWorkoutSheet()
                .presentationDetents([.medium])
        }
        .modifier(LiveZoomTransition(source: live.zoomSource, namespace: zoomNamespace))
    }

    /// The finished workout's summary once nothing runs any more (`finish` sets both at once).
    private var celebrated: LiveWorkoutController.FinishSummary? {
        guard !live.isActive else { return nil }
        return live.summary ?? shownSummary
    }

    private var transition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 1.02))
    }
}

/// The cover zooms out of the view that opened it; without one (a notification, Siri, a link) it
/// slides up as usual. The source never changes while the cover is up.
private struct LiveZoomTransition: ViewModifier {
    let source: LiveZoomSource?
    let namespace: Namespace.ID?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let source, let namespace {
            content.navigationTransition(.zoom(sourceID: source, in: namespace))
        } else {
            content
        }
    }
}
#endif

extension LiveWorkoutController {
    /// Runs `action` (a Start, Continue or Open) so that live mode zooms out of `source` if it opens
    /// now. A start that asks first (a running workout, the week to train) opens later or not at all
    /// – then nothing zooms, as the card it came from may be gone by then.
    func open(zoomingFrom source: LiveZoomSource, _ action: () -> Void) {
        #if os(iOS)
        // The cover is up already: its way back stays as it is.
        guard !isPresented, summary == nil else { return action() }
        zoomSource = source
        action()
        if !isPresented { zoomSource = nil }
        #else
        action()
        #endif
    }
}
