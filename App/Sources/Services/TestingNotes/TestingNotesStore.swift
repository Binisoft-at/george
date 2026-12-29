import SwiftUI
import StoreKit
import BinisoftKit
import GeorgeCore
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Testing notes (docs/TESTING_NOTES.md): what someone trying a TestFlight build writes down, with
/// screenshots, until they send it all at once. Device-only: `Application Support/TestingNotes`
/// (`notes.json` and `images/`), left out of the device backup – never SwiftData, iCloud or the
/// exchange. Demo: made-up notes in memory, nothing read or written.
@MainActor
@Observable
final class TestingNotesStore {
    static let shared = TestingNotesStore(demo: LaunchOptions.current.isDemo)

    /// On without a choice in TestFlight builds. StoreKit can't tell App Review from TestFlight (both are
    /// its sandbox): a build that goes to App Review is made with `false` (docs/PUBLISHING.md §4) – testers
    /// can still switch it on in Settings → Testing Notes.
    static let onInTestBuilds = true

    /// Oldest first.
    private(set) var notes: [TestingNote] = []
    /// The kind of build, once StoreKit has said (TestFlight, Xcode or the App Store).
    private(set) var build: TestingButtonRule.Build
    /// The floating button's switch (Settings → Testing Notes); nil: the standard for this build. Set it
    /// with `setButton(on:)`.
    private(set) var buttonChoice: Bool? {
        didSet {
            guard !isDemo else { return }
            if let buttonChoice { defaults.set(buttonChoice, forKey: Self.choiceKey) } else { defaults.removeObject(forKey: Self.choiceKey) }
        }
    }
    /// Where the button rests (this device).
    var buttonSpot: TestingButtonSpot {
        didSet {
            guard !isDemo, let data = try? JSONEncoder().encode(buttonSpot) else { return }
            defaults.set(data, forKey: Self.spotKey)
        }
    }
    /// Hidden until George comes back to the front (the button's menu → Hide for Now).
    var hiddenForNow = false
    /// Mac: a note with the window's screenshot that the Testing Notes window opens (Help → New Testing
    /// Note…), once no other note is open there.
    private(set) var pendingDraft: TestingNote?
    /// Where in the app the person is, for a new note's place ("Today", "Live workout · Deadlift").
    @ObservationIgnored var placeProvider: () -> String? = { nil }

    let isDemo: Bool
    private let defaults = UserDefaults.standard
    /// The last note deleted by a swipe, until Undo or the next delete.
    private(set) var recentlyDeleted: (note: TestingNote, index: Int)?
    @ObservationIgnored private var demoImages: [String: Data] = [:]
    @ObservationIgnored private var foregroundObserver: NSObjectProtocol?

    private static let choiceKey = "testingNotes.button"
    private static let spotKey = "testingNotes.spot"
    private static let buildKey = "testingNotes.build"

    init(demo: Bool) {
        isDemo = demo
        let defaults = UserDefaults.standard
        if demo {
            // Demo: made-up notes, the standard spot, nothing read from or written to this device.
            buttonChoice = nil
            buttonSpot = .standard
            build = .development
            loadDemo()
            return
        }
        buttonChoice = defaults.object(forKey: Self.choiceKey) as? Bool
        buttonSpot = (defaults.data(forKey: Self.spotKey)).flatMap { try? JSONDecoder().decode(TestingButtonSpot.self, from: $0) } ?? .standard
        #if DEBUG || targetEnvironment(simulator)
        build = .development
        #else
        // The App Store until StoreKit says otherwise (a moment after launch), so the App Store build
        // never flashes the button – also when it was installed over a TestFlight build.
        build = .appStore
        #endif
        notes = Self.folder.map { TestingNotesFile.decode((try? Data(contentsOf: $0.appendingPathComponent("notes.json"))) ?? Data()) } ?? []
        sweepLeftovers()
        #if os(iOS)
        foregroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification,
                                                                    object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.hiddenForNow = false }
        }
        #endif
        Task { await resolveBuild() }
    }

    // MARK: State

    /// The button is on screen (not in demo mode – its demo screens show it themselves).
    var showsButton: Bool {
        !isDemo && !hiddenForNow && buttonIsOn
    }

    /// The switch in Settings → Testing Notes: the choice, else the standard for this build.
    var buttonIsOn: Bool {
        TestingButtonRule.shows(choice: buttonChoice, build: build, onInTestBuilds: Self.onInTestBuilds)
    }

    /// Switch the button on or off. A choice like the standard isn't kept, so it never carries over
    /// into the App Store build.
    func setButton(on: Bool) {
        buttonChoice = TestingButtonRule.choice(for: on, build: build, onInTestBuilds: Self.onInTestBuilds)
        if on { hiddenForNow = false }
    }

    /// Settings → Testing Notes is there.
    var offersNotes: Bool {
        isDemo || TestingButtonRule.offersNotes(choice: buttonChoice, build: build, hasNotes: !notes.isEmpty)
    }

    var unsent: [TestingNote] { notes.filter { !$0.isSent && $0.hasContent } }
    var sent: [TestingNote] { notes.filter(\.isSent) }

    /// TestFlight builds are StoreKit's sandbox, Xcode builds its own; anything else is the App Store.
    /// The last answer is kept for a launch where StoreKit can't say (offline).
    private func resolveBuild() async {
        #if !(DEBUG || targetEnvironment(simulator))
        guard let result = try? await AppTransaction.shared else {
            if let cached = defaults.string(forKey: Self.buildKey).flatMap(TestingButtonRule.Build.init(rawValue:)) {
                build = cached
            }
            return
        }
        let transaction: AppTransaction
        switch result {
        case .verified(let value), .unverified(let value, _): transaction = value
        }
        let kind: TestingButtonRule.Build
        switch transaction.environment {
        case .sandbox: kind = .testFlight
        case .xcode: kind = .development
        default: kind = .appStore
        }
        build = kind
        defaults.set(kind.rawValue, forKey: Self.buildKey)
        #endif
    }

    // MARK: Notes

    /// A new note with its place and the app's state now, and the screenshot if there is one. Not saved
    /// until it has words or a picture (`save`). `ready`: the screenshot is already a JPEG of the final
    /// size (the iPhone and iPad capture), stored as it is.
    func draft(screenshot: Data?, ready: Bool = false) -> TestingNote {
        var note = TestingNote(createdAt: Date(), kind: .bug, place: placeProvider(), context: Self.currentContext())
        if let screenshot, let name = storeImage(screenshot, asIs: ready) { note.images = [name] }
        return note
    }

    /// Mac: the Help menu's new note waits for the Testing Notes window; one waiting before is dropped.
    func offer(draft: TestingNote) {
        let previous = pendingDraft
        pendingDraft = draft
        if let previous { purge(Set(previous.images)) }
    }

    /// The waiting draft, now the editor's (its pictures are the editor's to keep or purge).
    func takePendingDraft() -> TestingNote? {
        let draft = pendingDraft
        pendingDraft = nil
        return draft
    }

    /// Adds or updates a note; an empty one is dropped. A sent note that was changed is to send again.
    /// A note deleted elsewhere while it was being edited comes back.
    func save(_ edited: TestingNote) {
        var note = edited
        var index = notes.firstIndex { $0.id == note.id }
        if index == nil, let stash = recentlyDeleted, stash.note.id == note.id {
            recentlyDeleted = nil
            notes.insert(stash.note, at: min(stash.index, notes.count))
            index = notes.firstIndex { $0.id == note.id }
        }
        let old = index.map { notes[$0] }
        if let old, old.isSent, note.differsInContent(from: old) { note.exportedAt = nil }
        if let index {
            if note.hasContent { notes[index] = note } else { notes.remove(at: index) }
        } else if note.hasContent {
            notes.append(note)
        }
        persist()
        purge(Set(old?.images ?? []).union(note.images))
    }

    /// A draft that was cancelled: its pictures go, unless a stored note still has them.
    func discard(draft: TestingNote) {
        purge(Set(draft.images))
    }

    func delete(_ note: TestingNote) {
        guard let index = notes.firstIndex(where: { $0.id == note.id }) else { return }
        let previous = recentlyDeleted
        recentlyDeleted = (notes.remove(at: index), index)
        persist()
        if let previous { purge(Set(previous.note.images)) }
    }

    func undoDelete() {
        guard let (note, index) = recentlyDeleted else { return }
        recentlyDeleted = nil
        guard !notes.contains(where: { $0.id == note.id }) else { return }
        notes.insert(note, at: min(index, notes.count))
        persist()
    }

    /// Forgets the undo (its pictures are deleted for good).
    func dropUndo() {
        guard let previous = recentlyDeleted else { return }
        recentlyDeleted = nil
        purge(Set(previous.note.images))
    }

    func deleteSent() {
        let pictures = Set(sent.flatMap(\.images))
        notes.removeAll(where: \.isSent)
        persist()
        dropUndo()
        purge(pictures)
        removeExportFiles()
    }

    func markSent(_ ids: [UUID], at date: Date = Date()) {
        let set = Set(ids)
        for index in notes.indices where set.contains(notes[index].id) && notes[index].exportedAt == nil {
            notes[index].exportedAt = date
        }
        persist()
    }

    // MARK: Pictures

    /// A picture as JPEG, at most 2,000 pixels on its long side; its file name, or nil if it isn't one.
    /// `asIs`: already such a JPEG (George's own screenshot) – written without compressing it again.
    /// Anything else is drawn again, which also drops what a photo carries along (location, camera).
    func storeImage(_ data: Data, asIs: Bool = false) -> String? {
        guard let jpeg = asIs ? data : Self.jpeg(from: data) else { return nil }
        let name = UUID().uuidString + ".jpg"
        if isDemo {
            demoImages[name] = jpeg
            return name
        }
        guard let folder = Self.imagesFolder else { return nil }
        do {
            try jpeg.write(to: folder.appendingPathComponent(name), options: .atomic)
            return name
        } catch {
            AppLog.error("Testing note picture not saved: \(error.localizedDescription)", category: "testing")
            return nil
        }
    }

    func imageData(_ name: String) -> Data? {
        if isDemo { return demoImages[name] ?? Self.demoPicture(name) }
        return Self.imagesFolder.flatMap { try? Data(contentsOf: $0.appendingPathComponent(name)) }
    }

    /// Every picture something still points to: the notes, the deleted note Undo can bring back, the
    /// Mac's waiting draft. An open editor's pictures are its own until it closes (`purge`).
    private var referencedImages: Set<String> {
        var names = Set(notes.flatMap(\.images))
        if let stash = recentlyDeleted { names.formUnion(stash.note.images) }
        if let pendingDraft { names.formUnion(pendingDraft.images) }
        return names
    }

    /// Deletes those of `names` that nothing points to any more.
    func purge(_ names: Set<String>) {
        let orphans = names.subtracting(referencedImages)
        for name in orphans {
            if isDemo {
                demoImages[name] = nil
            } else if let folder = Self.imagesFolder {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
            }
        }
    }

    /// At launch: pictures no note points to (an editor open when George was closed) and zips of earlier
    /// exports in the temporary folder.
    private func sweepLeftovers() {
        if let folder = Self.imagesFolder,
           let files = try? FileManager.default.contentsOfDirectory(atPath: folder.path) {
            let keep = Set(notes.flatMap(\.images))
            for file in files where !keep.contains(file) {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
            }
        }
        removeExportFiles()
    }

    // MARK: Export

    /// The package of the unsent notes (or all of them).
    func package(includeSent: Bool) -> TestingNotesExport.Package? {
        TestingNotesExport.package(notes, includeSent: includeSent, current: Self.currentContext(), at: Date())
    }

    /// The zip of a package in the temporary folder, for the share sheet. Deleted once the share sheet
    /// closes (`removeExportFiles`), at the next launch at the latest.
    func zipFile(for package: TestingNotesExport.Package) throws -> URL {
        removeExportFiles()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(package.fileName)
        try zipData(for: package).write(to: url, options: .atomic)
        return url
    }

    /// The zips of earlier exports (they hold copies of the screenshots).
    func removeExportFiles() {
        guard !isDemo else { return }
        let folder = FileManager.default.temporaryDirectory
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for file in files where file.hasPrefix("George-Testing-") && file.hasSuffix(".zip") {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(file))
        }
    }

    func zipData(for package: TestingNotesExport.Package) throws -> Data {
        var files: [(path: String, data: Data)] = [(TestingNotesExport.notesFileName, Data(package.markdown.utf8))]
        for picture in package.pictures {
            if let data = imageData(picture.file) { files.append((picture.path, data)) }
        }
        return try ZipWriter.archive(files, modified: Date())
    }

    // MARK: Files

    private static let folder: URL? = {
        let fm = FileManager.default
        guard var url = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("TestingNotes", isDirectory: true) else { return nil }
        do {
            try fm.createDirectory(at: url.appendingPathComponent("images", isDirectory: true), withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try url.setResourceValues(values)
        } catch {
            AppLog.error("Testing notes folder: \(error.localizedDescription)", category: "testing")
        }
        return url
    }()

    private static var imagesFolder: URL? { folder?.appendingPathComponent("images", isDirectory: true) }

    private func persist() {
        guard !isDemo, let folder = Self.folder else { return }
        do {
            try TestingNotesFile.encode(notes).write(to: folder.appendingPathComponent("notes.json"), options: .atomic)
        } catch {
            AppLog.error("Testing notes not saved: \(error.localizedDescription)", category: "testing")
        }
    }

    // MARK: Context

    /// The version, device and the look of the app right now.
    static func currentContext() -> TestingNote.Context {
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: &system.machine) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        let language = Locale.preferredLanguages.first
        #if os(iOS)
        let device = UIDevice.current
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first { $0.isKeyWindow && !($0 is TestingOverlayWindow) }
            ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { !($0 is TestingOverlayWindow) }
        let traits = window?.traitCollection ?? UITraitCollection.current
        return TestingNote.Context(
            appVersion: AppVersion.main.display,
            platform: device.userInterfaceIdiom == .pad ? "iPad" : "iPhone",
            device: ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"].map { "\($0) (Simulator)" } ?? model,
            system: "\(device.systemName) \(device.systemVersion)",
            appearance: traits.userInterfaceStyle == .dark ? "Dark" : "Light",
            textSize: textSizeName(traits.preferredContentSizeCategory),
            language: language)
        #else
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return TestingNote.Context(
            appVersion: AppVersion.main.display,
            platform: "Mac",
            device: macModel() ?? model,
            system: "macOS \(version.majorVersion).\(version.minorVersion).\(version.patchVersion)",
            appearance: dark ? "Dark" : "Light",
            textSize: nil,
            language: language)
        #endif
    }

    #if os(iOS)
    private static func textSizeName(_ size: UIContentSizeCategory) -> String {
        switch size {
        case .extraSmall: return "XS"
        case .small: return "S"
        case .medium: return "M"
        case .large: return "Large"
        case .extraLarge: return "XL"
        case .extraExtraLarge: return "XXL"
        case .extraExtraExtraLarge: return "XXXL"
        case .accessibilityMedium: return "Accessibility M"
        case .accessibilityLarge: return "Accessibility L"
        case .accessibilityExtraLarge: return "Accessibility XL"
        case .accessibilityExtraExtraLarge: return "Accessibility XXL"
        case .accessibilityExtraExtraExtraLarge: return "Accessibility XXXL"
        default: return size.rawValue
        }
    }
    #else
    private static func macModel() -> String? {
        var size = 0
        guard sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var bytes = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.model", &bytes, &size, nil, 0) == 0 else { return nil }
        return String(cString: bytes)
    }
    #endif

    // MARK: Images

    /// JPEG at 0.8, scaled down to 2,000 on the long side.
    static func jpeg(from data: Data) -> Data? {
        #if os(iOS)
        guard let image = UIImage(data: data) else { return nil }
        let longSide = max(image.size.width, image.size.height) * image.scale
        guard longSide > 2000 else { return image.jpegData(compressionQuality: 0.8) }
        let factor = 2000 / longSide
        let size = CGSize(width: image.size.width * image.scale * factor, height: image.size.height * image.scale * factor)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let scaled = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return scaled.jpegData(compressionQuality: 0.8)
        #else
        guard let source = NSBitmapImageRep(data: data) ?? NSImage(data: data)?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)) else {
            return nil
        }
        let longSide = CGFloat(max(source.pixelsWide, source.pixelsHigh))
        guard longSide > 2000, let cg = source.cgImage else {
            return source.representation(using: .jpeg, properties: [.compressionFactor: 0.8])
        }
        let factor = 2000 / longSide
        let width = Int(CGFloat(source.pixelsWide) * factor), height = Int(CGFloat(source.pixelsHigh) * factor)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return nil
        }
        context.interpolationQuality = .high
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let scaled = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: scaled).representation(using: .jpeg, properties: [.compressionFactor: 0.8])
        #endif
    }

    // MARK: Demo

    private func loadDemo() {
        let now = Date()
        let context = Self.demoContext
        notes = [
            TestingNote(createdAt: now.addingTimeInterval(-3 * 3600), kind: .bug,
                        text: "The rest timer jumped from 1:30 to 0:45 when I ticked the last set of the bench press.",
                        place: "Live workout · Bench Press", context: context, images: ["demo-live"]),
            TestingNote(createdAt: now.addingTimeInterval(-50 * 60), kind: .idea,
                        text: "Show this week's minutes next to the streak on Today.", place: "Today", context: context),
            TestingNote(createdAt: now.addingTimeInterval(-26 * 3600), kind: .note,
                        text: "Partners: the invite note reads well now.", place: "Profile & Partners", context: context,
                        exportedAt: now.addingTimeInterval(-20 * 3600)),
        ]
    }

    private static let demoContext = TestingNote.Context(appVersion: AppVersion.main.display, platform: "iPhone",
                                                         device: "iPhone17,1", system: "iOS 26.2", appearance: "Light",
                                                         textSize: "Large", language: "en-AT")

    /// A drawn stand-in for a screenshot (demo notes only).
    private static func demoPicture(_ name: String) -> Data? {
        guard name.hasPrefix("demo-") else { return nil }
        #if os(iOS)
        let size = CGSize(width: 390, height: 844)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            UIColor(red: 0.07, green: 0.09, blue: 0.15, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0.11, green: 0.14, blue: 0.22, alpha: 1).setFill()
            for (index, height) in [180.0, 120, 120, 200].enumerated() {
                let y = 120 + Double(index) * 150
                UIBezierPath(roundedRect: CGRect(x: 20, y: y, width: 350, height: min(height, 136)), cornerRadius: 24).fill()
            }
            UIColor(red: 0.98, green: 0.45, blue: 0.2, alpha: 1).setFill()
            UIBezierPath(ovalIn: CGRect(x: 145, y: 690, width: 100, height: 100)).fill()
        }
        return image.jpegData(compressionQuality: 0.8)
        #else
        return nil
        #endif
    }
}
