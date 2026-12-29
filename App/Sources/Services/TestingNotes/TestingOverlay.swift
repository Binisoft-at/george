#if os(iOS)
import SwiftUI
import UIKit
import BinisoftKit
import GeorgeCore

/// The testing button on iPhone and iPad: a small glass button in its own window above everything –
/// sheets, live mode, the tour – that only takes the touches on itself. Tap: a new note with a
/// screenshot of the app; hold: the menu; drag: it rests on the nearer edge. One per window scene,
/// made by `GeorgeSceneDelegate`. Its own window is never in the screenshot.
@MainActor
final class TestingOverlay {
    private static var overlays: [ObjectIdentifier: TestingOverlay] = [:]

    let window: TestingOverlayWindow
    private let controller: TestingOverlayController
    private weak var scene: UIWindowScene?
    /// Demo screens show the button (and what it opens) by themselves.
    private var demoShowsButton = false

    static func attach(to scene: UIWindowScene) {
        let key = ObjectIdentifier(scene)
        guard overlays[key] == nil else { return }
        overlays[key] = TestingOverlay(scene: scene)
    }

    static func detach(_ scene: UIWindowScene) {
        overlays[ObjectIdentifier(scene)] = nil
    }

    /// The overlay of the scene in front (menus and demo screens).
    static var front: TestingOverlay? {
        let active = overlays.values.first { $0.scene?.activationState == .foregroundActive }
        return active ?? overlays.values.first
    }

    private init(scene: UIWindowScene) {
        self.scene = scene
        window = TestingOverlayWindow(windowScene: scene)
        controller = TestingOverlayController()
        controller.overlay = self
        window.rootViewController = controller
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 1)
        window.backgroundColor = .clear
        window.isHidden = true
        observe()
        NotificationCenter.default.addObserver(forName: UIApplication.userDidTakeScreenshotNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.systemScreenshotTaken() }
        }
    }

    // MARK: Showing

    private var store: TestingNotesStore { .shared }

    private var wantsButton: Bool { store.showsButton || demoShowsButton }

    /// Follows the store: the switch, Hide for Now, the unsent count on the badge.
    private func observe() {
        withObservationTracking {
            _ = wantsButton
            _ = store.unsent.count
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.refresh()
                self?.observe()
            }
        }
        refresh()
    }

    private func refresh() {
        let presenting = controller.presentedViewController != nil
        window.isHidden = !(wantsButton || presenting)
        controller.followApp(!window.isHidden)
        controller.update(count: store.unsent.count, showsButton: wantsButton && !presenting)
    }

    /// The app's own window in this scene (what a screenshot shows).
    var mainWindow: UIWindow? {
        let windows = scene?.windows.filter { !($0 is TestingOverlayWindow) && !$0.isHidden } ?? []
        return windows.first(where: \.isKeyWindow) ?? windows.first { $0.windowLevel == .normal } ?? windows.first
    }

    /// A picture of the app as it is now: sheets and live mode included, the testing button not.
    func screenshot() -> Data? {
        guard let window = mainWindow, window.bounds.width > 0 else { return nil }
        let format = UIGraphicsImageRendererFormat(for: window.traitCollection)
        format.scale = min(window.traitCollection.displayScale, 2)
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        return image.jpegData(compressionQuality: 0.8)
    }

    // MARK: Actions

    func newNote(withScreenshot: Bool) {
        newNote(screenshot: withScreenshot ? screenshot() : nil)
    }

    private func newNote(screenshot: Data?) {
        guard controller.presentedViewController == nil else { return }
        let draft = store.draft(screenshot: screenshot)
        present(TestingNoteSheet(note: draft, isNew: true) { [weak self] in self?.dismiss() }, modal: true)
    }

    func showNotes() {
        guard controller.presentedViewController == nil else { return }
        present(NavigationStack {
            TestingNotesView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { [weak self] in self?.dismiss() }
                    }
                }
        })
    }

    func hideForNow() {
        store.hiddenForNow = true
    }

    /// `modal`: a note being written closes with Cancel or Save only, never by a swipe that would lose it.
    private func present<Content: View>(_ content: Content, modal: Bool = false) {
        let host = UIHostingController(rootView: content.tint(Tone.accent).appearanceFromSettings())
        host.modalPresentationStyle = .pageSheet
        host.isModalInPresentation = modal
        host.presentationController?.delegate = controller
        window.isHidden = false
        window.makeKey()
        controller.present(host, animated: true)
        refresh()
    }

    func dismiss() {
        controller.dismiss(animated: true) { [weak self] in self?.didDismiss() }
    }

    /// The sheet is gone (Done, Cancel or swiped down): the app's window gets the keyboard back.
    func didDismiss() {
        mainWindow?.makeKey()
        refresh()
    }

    // MARK: A system screenshot

    /// Side button + volume up: offer to put this screen into a note, with George's own picture of it
    /// (the system's screenshot isn't George's to read).
    private func systemScreenshotTaken() {
        guard store.showsButton, controller.presentedViewController == nil, scene?.activationState == .foregroundActive,
              let picture = screenshot() else { return }
        controller.offerScreenshot { [weak self] in self?.newNote(screenshot: picture) }
    }

    // MARK: Demo screens

    /// `testing-button`, `testing-notes`, `testing-note`: the button over Today, the notes list, a
    /// note being written.
    func showDemo(_ screen: String) {
        demoShowsButton = true
        refresh()
        switch screen {
        case "testing-notes":
            showNotes()
        case "testing-note":
            guard let note = store.notes.first(where: { !$0.images.isEmpty }) else { return }
            present(TestingNoteSheet(note: note, isNew: false) { [weak self] in self?.dismiss() }, modal: true)
        default:
            break
        }
    }
}

/// Takes only the touches on the button (or everything while it shows a sheet).
final class TestingOverlayWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        if rootViewController?.presentedViewController != nil { return hit }
        return hit === self || hit === rootViewController?.view ? nil : hit
    }
}

/// The button, its badge and the screenshot offer. Status bar and rotation follow the app's window.
final class TestingOverlayController: UIViewController, UIAdaptivePresentationControllerDelegate {
    weak var overlay: TestingOverlay?
    private let button = UIButton(configuration: .glass())
    private let badge = UILabel()
    private let offer = UIButton(configuration: .prominentGlass())
    private var offerAction: (() -> Void)?
    private var offerTimer: Timer?
    private var dragStart: CGPoint = .zero
    private var isDragging = false
    private static let size: CGFloat = 46

    private var store: TestingNotesStore { .shared }

    override func loadView() {
        view = UIView()
        view.backgroundColor = .clear
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        var config = button.configuration
        config?.image = UIImage(systemName: "ladybug.fill",
                                withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold))
        config?.baseForegroundColor = .label
        config?.cornerStyle = .capsule
        button.configuration = config
        button.frame = CGRect(x: 0, y: 0, width: Self.size, height: Self.size)
        button.alpha = 0.9
        button.accessibilityLabel = "Testing note"
        button.accessibilityHint = "Writes a testing note with a screenshot. Touch and hold for more."
        button.addAction(UIAction { [weak self] _ in
            guard let self, !self.isDragging else { return }
            self.overlay?.newNote(withScreenshot: true)
        }, for: .primaryActionTriggered)
        button.menu = menu()
        button.showsMenuAsPrimaryAction = false
        button.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(drag(_:))))
        view.addSubview(button)

        badge.font = .systemFont(ofSize: 11, weight: .bold)
        badge.textColor = .white
        badge.textAlignment = .center
        badge.backgroundColor = UIColor(Tone.swipeAction)
        badge.layer.cornerRadius = 9
        badge.layer.masksToBounds = true
        badge.isUserInteractionEnabled = false
        badge.isHidden = true
        button.addSubview(badge)

        var offerConfig = offer.configuration
        offerConfig?.title = "Add to Testing Note"
        offerConfig?.image = UIImage(systemName: "camera.viewfinder")
        offerConfig?.imagePadding = 6
        offerConfig?.cornerStyle = .capsule
        offer.configuration = offerConfig
        offer.isHidden = true
        offer.addAction(UIAction { [weak self] _ in
            let action = self?.offerAction
            self?.hideOffer()
            action?()
        }, for: .primaryActionTriggered)
        view.addSubview(offer)
    }

    /// Built each time it opens, so the count is current.
    private func menu() -> UIMenu {
        UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] completion in
            let count = TestingNotesStore.shared.unsent.count
            let all = UIAction(title: "All Notes", subtitle: count == 0 ? nil : (count == 1 ? "1 to send" : "\(count) to send"),
                               image: UIImage(systemName: "list.bullet")) { _ in self?.overlay?.showNotes() }
            completion([
                UIAction(title: "New Note", image: UIImage(systemName: "camera.viewfinder")) { _ in
                    self?.overlay?.newNote(withScreenshot: true)
                },
                UIAction(title: "New Note Without Screenshot", image: UIImage(systemName: "square.and.pencil")) { _ in
                    self?.overlay?.newNote(withScreenshot: false)
                },
                all,
                UIMenu(options: .displayInline, children: [
                    UIAction(title: "Hide for Now", subtitle: "Settings → Testing Notes turns it off",
                             image: UIImage(systemName: "eye.slash")) { _ in self?.overlay?.hideForNow() },
                ]),
            ])
        }])
    }

    func update(count: Int, showsButton: Bool) {
        loadViewIfNeeded()
        button.isHidden = !showsButton
        badge.isHidden = count == 0
        badge.text = count > 99 ? "99+" : "\(count)"
        button.accessibilityValue = count == 0 ? nil : "\(count) to send"
        if !showsButton { hideOffer() }
        view.setNeedsLayout()
    }

    // MARK: Layout

    /// The usable band: below the navigation bar, above the tab bar.
    private var band: (top: CGFloat, bottom: CGFloat) {
        let safe = view.safeAreaInsets
        let top = safe.top + 56
        let bottom = view.bounds.height - safe.bottom - 84
        return (top, max(top, bottom))
    }

    private func center(for spot: TestingButtonSpot) -> CGPoint {
        let safe = view.safeAreaInsets
        let band = band
        let inset = Self.size / 2 + 8
        let width = view.bounds.width
        let x = spot.side == .leading ? safe.left + inset : width - safe.right - inset
        return CGPoint(x: x, y: band.top + (band.bottom - band.top) * spot.height)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if !isDragging { button.center = center(for: store.buttonSpot) }
        let label = badge.intrinsicContentSize
        let width = max(18, label.width + 8)
        badge.frame = CGRect(x: Self.size - width + 4, y: -4, width: width, height: 18)
        layoutOffer()
    }

    private func layoutOffer() {
        let size = offer.sizeThatFits(CGSize(width: view.bounds.width - 40, height: 48))
        let onLeft = store.buttonSpot.side == .trailing
        let x = onLeft ? button.frame.minX - 10 - size.width : button.frame.maxX + 10
        offer.frame = CGRect(x: x, y: button.center.y - size.height / 2, width: size.width, height: size.height)
    }

    @objc private func drag(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            isDragging = true
            dragStart = button.center
            hideOffer()
        case .changed:
            let move = pan.translation(in: view)
            button.center = CGPoint(x: dragStart.x + move.x, y: dragStart.y + move.y)
        case .ended, .cancelled, .failed:
            let band = band
            store.buttonSpot = TestingButtonSpot.dropped(x: button.center.x, y: button.center.y, width: view.bounds.width,
                                                         top: band.top, bottom: band.bottom)
            let target = center(for: store.buttonSpot)
            UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.8, initialSpringVelocity: 0.4) {
                self.button.center = target
            } completion: { _ in
                self.isDragging = false
            }
        default:
            break
        }
    }

    // MARK: The screenshot offer

    func offerScreenshot(_ action: @escaping () -> Void) {
        offerAction = action
        layoutOffer()
        offer.isHidden = false
        offer.alpha = 0
        UIView.animate(withDuration: 0.25) { self.offer.alpha = 1 }
        UIAccessibility.post(notification: .announcement, argument: "Add this screen to a testing note?")
        offerTimer?.invalidate()
        offerTimer = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.hideOffer() }
        }
    }

    private func hideOffer() {
        offerTimer?.invalidate()
        offerTimer = nil
        offerAction = nil
        offer.isHidden = true
    }

    // MARK: Following the app's window

    // A full-screen window above the app's own can take over the status bar, the home indicator and
    // the rotation. This one hands them back: it answers with what the app's window shows now and,
    // while it is on screen, checks twice a second whether that changed (live mode's full screen).

    private struct SystemLook: Equatable {
        var style: UIStatusBarStyle
        var hidden: Bool
        var homeIndicatorHidden: Bool
        var orientations: UIInterfaceOrientationMask
    }

    private var lastLook: SystemLook?
    private var lookTimer: Timer?

    /// The app's controller that decides the status bar: the topmost full-screen one.
    private func appController(for child: (UIViewController) -> UIViewController?) -> UIViewController? {
        guard var top = overlay?.mainWindow?.rootViewController else { return nil }
        var source = top
        while let presented = top.presentedViewController, !presented.isBeingDismissed {
            top = presented
            if [.fullScreen, .overFullScreen].contains(presented.modalPresentationStyle)
                || presented.modalPresentationCapturesStatusBarAppearance {
                source = presented
            }
        }
        var depth = 0
        while let next = child(source), depth < 8 {
            source = next
            depth += 1
        }
        return source
    }

    private var appLook: SystemLook {
        let root = overlay?.mainWindow?.rootViewController
        return SystemLook(
            style: appController { $0.childForStatusBarStyle }?.preferredStatusBarStyle ?? .default,
            hidden: appController { $0.childForStatusBarHidden }?.prefersStatusBarHidden ?? false,
            homeIndicatorHidden: appController { $0.childForHomeIndicatorAutoHidden }?.prefersHomeIndicatorAutoHidden ?? false,
            orientations: root?.supportedInterfaceOrientations ?? .all)
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { lastLook?.style ?? appLook.style }
    override var prefersStatusBarHidden: Bool { presentedViewController == nil ? (lastLook?.hidden ?? appLook.hidden) : false }
    override var prefersHomeIndicatorAutoHidden: Bool { lastLook?.homeIndicatorHidden ?? appLook.homeIndicatorHidden }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { lastLook?.orientations ?? appLook.orientations }

    /// On while the window is on screen.
    func followApp(_ on: Bool) {
        guard on else {
            lookTimer?.invalidate()
            lookTimer = nil
            return
        }
        syncLook()
        guard lookTimer == nil else { return }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncLook() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        lookTimer = timer
    }

    private func syncLook() {
        let look = appLook
        guard look != lastLook else { return }
        let orientationsChanged = look.orientations != lastLook?.orientations
        lastLook = look
        setNeedsStatusBarAppearanceUpdate()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        if orientationsChanged { setNeedsUpdateOfSupportedInterfaceOrientations() }
    }

    // MARK: UIAdaptivePresentationControllerDelegate

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        overlay?.didDismiss()
    }
}
#endif
