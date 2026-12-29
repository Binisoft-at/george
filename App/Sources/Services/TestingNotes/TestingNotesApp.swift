import SwiftUI
import BinisoftKit
import GeorgeCore
#if os(macOS)
import AppKit
#endif

/// Where a new testing note was written: "Live workout · Bench Press", "Settings", "Today › Workout".
/// Only a first guess – the note's editor lets the person change it.
@MainActor
enum TestingPlace {
    static func describe(router: Router, live: LiveWorkoutController) -> String? {
        if live.isActive && (live.isPresented || router.liveWindowIsOpen) {
            let name = (live.focusedItem ?? live.currentItem)?.name
            return ["Live workout", name].compactMap { $0 }.joined(separator: " · ")
        }
        if live.summary != nil { return "Finish screen" }
        if router.tour != nil { return "Tour" }
        if router.showSettings { return "Settings" }
        if router.showCreate { return "Create" }
        if router.showImport { return "Import" }
        #if os(macOS)
        let screen = router.sidebar.map(title) ?? "George"
        guard let detail = router.detailPath.last ?? router.detail else { return screen }
        return "\(screen) › \(title(detail))"
        #else
        let tab: String
        switch router.tab {
        case .today: tab = "Today"
        case .workouts: tab = "History"
        case .plans: tab = "Programs"
        case .insights: tab = "Progress"
        case .search: tab = "Search"
        case .program: tab = "Program"
        }
        guard let route = router.paths[router.tab]?.last else { return tab }
        switch route {
        case .screen(let item): return "\(tab) › \(title(item))"
        case .detail(let item): return "\(tab) › \(title(item))"
        }
        #endif
    }

    private static func title(_ item: SidebarItem) -> String {
        switch item {
        case .today: return "Today"
        case .coach: return "George AI"
        case .allSessions: return "Workouts"
        case .planned: return "Upcoming"
        case .favorites: return "Favorites"
        case .templates: return "Templates"
        case .program: return "Program"
        case .kind(let kind): return kind
        case .library: return "Exercise Library"
        case .stats: return "Stats & Records"
        case .streak: return "Streak"
        case .muscles: return "Muscles"
        case .energy: return "Energy"
        case .routines: return "Stretch & Yoga"
        case .fitness: return "Fitness Score"
        case .partners: return "Profile & Partners"
        }
    }

    private static func title(_ item: DetailItem) -> String {
        switch item {
        case .session: return "Workout"
        case .template: return "Template"
        case .exercise(let id): return "Exercise \(id)"
        case .muscle(let id): return "Muscle \(id)"
        case .muscularLoad: return "Muscular Load"
        case .routine(let id): return "Routine \(id)"
        }
    }
}

/// Help → New Testing Note… and Testing Notes (Mac, and iPad with a keyboard).
struct TestingNoteMenuItems: View {
    #if os(macOS)
    @Environment(\.openWindow) private var openWindow
    #endif

    var body: some View {
        Button("New Testing Note…") { newNote() }
            .keyboardShortcut("t", modifiers: [.command, .control])
        Button("Testing Notes") { showNotes() }
    }

    private func newNote() {
        #if os(macOS)
        let store = TestingNotesStore.shared
        store.pendingDraft = store.draft(screenshot: TestingMacCapture.appWindow())
        openWindow(id: TestingMacCapture.windowID)
        #else
        TestingOverlay.front?.newNote(withScreenshot: true)
        #endif
    }

    private func showNotes() {
        #if os(macOS)
        openWindow(id: TestingMacCapture.windowID)
        #else
        TestingOverlay.front?.showNotes()
        #endif
    }
}

#if os(macOS)
/// A picture of George's window in front (not the Testing Notes window), for a new note.
@MainActor
enum TestingMacCapture {
    static let windowID = "testing-notes"

    static func appWindow() -> Data? {
        let candidates = [NSApp.keyWindow, NSApp.mainWindow] + NSApp.orderedWindows.map(Optional.some)
        guard let window = candidates.compactMap({ $0 }).first(where: isAppWindow) else { return nil }
        guard let view = window.contentView?.superview ?? window.contentView else { return nil }
        let bounds = view.bounds
        guard bounds.width > 0, let rep = view.bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        view.cacheDisplay(in: bounds, to: rep)
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])
    }

    private static func isAppWindow(_ window: NSWindow) -> Bool {
        window.isVisible && !window.isSheet && window.level == .normal && window.contentView != nil
            && !(window.identifier?.rawValue.hasPrefix(windowID) ?? false)
            && !(window is NSPanel)
    }
}
#endif
