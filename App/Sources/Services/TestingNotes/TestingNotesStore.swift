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

    /// Oldest first.
    private(set) var notes: [TestingNote] = []
    /// The kind of build, once StoreKit has said (TestFlight, Xcode or the App Store).
    private(set) var build: TestingButtonRule.Build
    /// The floating button's switch (Settings → Testing Notes); nil until the person chooses.
    var buttonChoice: Bool? {
        didSet {
            if let buttonChoice { defaults.set(buttonChoice, forKey: Self.choiceKey) } else { defaults.removeObject(forKey: Self.choiceKey) }
        }
    }
    /// Where the button rests (this device).
    var buttonSpot: TestingButtonSpot {
        didSet { if let data = try? JSONEncoder().encode(buttonSpot) { defaults.set(data, forKey: Self.spotKey) } }
    }
    /// Hidden for this launch only (the button's menu → Hide for Now).
    var hiddenForNow = false
    /// Mac: a note with the window's screenshot that the Testing Notes window opens (Help → New Testing Note…).
    var pendingDraft: TestingNote?
    /// Where in the app the person is, for a new note's place ("Today", "Live workout · Deadlift").
    @ObservationIgnored var placeProvider: () -> String? = { nil }

    let isDemo: Bool
    private let defaults = UserDefaults.standard
    /// The last note deleted by a swipe, until Undo or the next delete.
    private(set) var recentlyDeleted: (note: TestingNote, index: Int)?
    @ObservationIgnored private var demoImages: [String: Data] = [:]

    private static let choiceKey = "testingNotes.button"
    private static let spotKey = "testingNotes.spot"
    private static let buildKey = "testingNotes.build"

    init(demo: Bool) {
        isDemo = demo
        let defaults = UserDefaults.standard
        buttonChoice = demo ? nil : defaults.object(forKey: Self.choiceKey) as? Bool
        buttonSpot = (defaults.data(forKey: Self.spotKey)).flatMap { try? JSONDecoder().decode(TestingButtonSpot.self, from: $0) } ?? .standard
        #if DEBUG || targetEnvironment(simulator)
        build = .development
        #else
        build = (defaults.string(forKey: Self.buildKey)).flatMap(TestingButtonRule.Build.init(rawValue:)) ?? .appStore
        #endif
        if demo {
            loadDemo()
        } else {
            notes = Self.folder.map { TestingNotesFile.decode((try? Data(contentsOf: $0.appendingPathComponent("notes.json"))) ?? Data()) } ?? []
            Task { await resolveBuild() }
        }
    }

    // MARK: State

    /// The button is on screen (not in demo mode – its demo screens show it themselves).
    var showsButton: Bool {
        !isDemo && !hiddenForNow && TestingButtonRule.shows(choice: buttonChoice, build: build)
    }

    /// Settings → Testing Notes is there.
    var offersNotes: Bool {
        isDemo || TestingButtonRule.offersNotes(choice: buttonChoice, build: build, hasNotes: !notes.isEmpty)
    }

    var unsent: [TestingNote] { notes.filter { !$0.isSent && $0.hasContent } }
    var sent: [TestingNote] { notes.filter(\.isSent) }

    /// TestFlight builds are StoreKit's sandbox, Xcode builds its own; anything else is the App Store.
    /// Remembered, so an offline launch keeps the last answer.
    private func resolveBuild() async {
        #if !(DEBUG || targetEnvironment(simulator))
        guard let result = try? await AppTransaction.shared else { return }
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
    /// until it has words or a picture (`save`).
    func draft(screenshot: Data?) -> TestingNote {
        var note = TestingNote(createdAt: Date(), kind: .bug, place: placeProvider(), context: Self.currentContext())
        if let screenshot, let name = storeImage(screenshot) { note.images = [name] }
        return note
    }

    /// Adds or updates a note; an empty one is dropped (with its pictures).
    func save(_ note: TestingNote) {
        let index = notes.firstIndex { $0.id == note.id }
        guard note.hasContent else {
            if let index { notes.remove(at: index) }
            discardImages(of: note, keeping: [])
            persist()
            return
        }
        if let index {
            discardImages(of: notes[index], keeping: Set(note.images))
            notes[index] = note
        } else {
            notes.append(note)
        }
        persist()
    }

    /// A draft that was cancelled: its new pictures go too.
    func discard(draft: TestingNote) {
        let kept = Set(notes.first { $0.id == draft.id }?.images ?? [])
        discardImages(of: draft, keeping: kept)
    }

    func delete(_ note: TestingNote) {
        guard let index = notes.firstIndex(where: { $0.id == note.id }) else { return }
        if let previous = recentlyDeleted { discardImages(of: previous.note, keeping: []) }
        recentlyDeleted = (notes.remove(at: index), index)
        persist()
    }

    func undoDelete() {
        guard let (note, index) = recentlyDeleted else { return }
        notes.insert(note, at: min(index, notes.count))
        recentlyDeleted = nil
        persist()
    }

    /// Forgets the undo (its pictures are deleted for good).
    func dropUndo() {
        if let previous = recentlyDeleted { discardImages(of: previous.note, keeping: []) }
        recentlyDeleted = nil
    }

    func deleteSent() {
        dropUndo()
        for note in sent { discardImages(of: note, keeping: []) }
        notes.removeAll(where: \.isSent)
        persist()
    }

    func markSent(_ ids: [UUID], at date: Date = Date()) {
        let set = Set(ids)
        for index in notes.indices where set.contains(notes[index].id) && notes[index].exportedAt == nil {
            notes[index].exportedAt = date
        }
        persist()
    }

    // MARK: Pictures

    /// A picture as JPEG, at most 2,000 points on its long side; its file name, or nil if it isn't one.
    func storeImage(_ data: Data) -> String? {
        guard let jpeg = Self.jpeg(from: data) else { return nil }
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

    private func discardImages(of note: TestingNote, keeping: Set<String>) {
        let others = Set(notes.filter { $0.id != note.id }.flatMap(\.images)).union(keeping)
        for name in note.images where !others.contains(name) {
            if isDemo {
                demoImages[name] = nil
            } else if let folder = Self.imagesFolder {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
            }
        }
    }

    // MARK: Export

    /// The package of the unsent notes (or all of them).
    func package(includeSent: Bool) -> TestingNotesExport.Package? {
        TestingNotesExport.package(notes, includeSent: includeSent, current: Self.currentContext(), at: Date())
    }

    /// The zip of a package in the temporary folder, for the share sheet or the file exporter.
    func zipFile(for package: TestingNotesExport.Package) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(package.fileName)
        try zipData(for: package).write(to: url, options: .atomic)
        return url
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
