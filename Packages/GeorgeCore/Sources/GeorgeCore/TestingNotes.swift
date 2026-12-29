import Foundation

/// One testing note: what someone trying a TestFlight build writes down – a few words, where in the
/// app it happened, how the app looked and screenshots. Notes stay on the device until they are
/// exported (`TestingNotesExport`) and sent by hand (docs/TESTING_NOTES.md).
public struct TestingNote: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case bug, idea, note

        public var title: String {
            switch self {
            case .bug: return "Bug"
            case .idea: return "Idea"
            case .note: return "Note"
            }
        }

        public var symbol: String {
            switch self {
            case .bug: return "ladybug"
            case .idea: return "lightbulb"
            case .note: return "text.bubble"
            }
        }
    }

    /// How the app was when the note was made: version, device and the settings that change how
    /// screens look. Everything is optional except the version, so a note from an older build reads.
    public struct Context: Codable, Equatable, Sendable {
        /// "2.0.0 (119)".
        public var appVersion: String
        /// "iPhone", "iPad", "Mac".
        public var platform: String?
        /// "iPhone17,1" (the model identifier).
        public var device: String?
        /// "iOS 26.2".
        public var system: String?
        /// "Light" or "Dark".
        public var appearance: String?
        /// "Large" (the default), "Accessibility XL" …
        public var textSize: String?
        /// "de-AT".
        public var language: String?

        public init(appVersion: String, platform: String? = nil, device: String? = nil, system: String? = nil,
                    appearance: String? = nil, textSize: String? = nil, language: String? = nil) {
            self.appVersion = appVersion
            self.platform = platform
            self.device = device
            self.system = system
            self.appearance = appearance
            self.textSize = textSize
            self.language = language
        }
    }

    public var id: UUID
    public var createdAt: Date
    public var kind: Kind
    public var text: String
    /// Where it happened, filled in by the app and editable ("Today", "Live workout · Deadlift").
    public var place: String?
    public var context: Context
    /// The pictures' file names in the notes folder, in order.
    public var images: [String]
    /// When the note went into an export that was shared or saved (nil: not sent yet).
    public var exportedAt: Date?

    public init(id: UUID = UUID(), createdAt: Date, kind: Kind = .bug, text: String = "", place: String? = nil,
                context: Context, images: [String] = [], exportedAt: Date? = nil) {
        self.id = id
        self.createdAt = createdAt
        self.kind = kind
        self.text = text
        self.place = place
        self.context = context
        self.images = images
        self.exportedAt = exportedAt
    }

    /// Something to send: words or a picture.
    public var hasContent: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !images.isEmpty
    }

    public var isSent: Bool { exportedAt != nil }

    /// What the person wrote or attached differs (kind, words, place, pictures) – an edited sent note
    /// is to send again.
    public func differsInContent(from other: TestingNote) -> Bool {
        kind != other.kind || text != other.text || place != other.place || images != other.images
    }

    private enum CodingKeys: String, CodingKey {
        case id, createdAt, kind, text, place, context, images, exportedAt
    }

    /// Tolerant: an unknown kind becomes a note and missing lists are empty, so a file written by a
    /// newer build still opens.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        kind = (try? c.decodeIfPresent(Kind.self, forKey: .kind)).flatMap { $0 } ?? .note
        text = (try? c.decodeIfPresent(String.self, forKey: .text)).flatMap { $0 } ?? ""
        place = (try? c.decodeIfPresent(String.self, forKey: .place)).flatMap { $0 }
        context = (try? c.decodeIfPresent(Context.self, forKey: .context)).flatMap { $0 } ?? Context(appVersion: "?")
        images = (try? c.decodeIfPresent([String].self, forKey: .images)).flatMap { $0 } ?? []
        exportedAt = (try? c.decodeIfPresent(Date.self, forKey: .exportedAt)).flatMap { $0 }
    }
}

/// The notes file on the device: `{"v":1,"notes":[…]}`. Reading skips a broken note instead of
/// losing all of them.
public enum TestingNotesFile {
    public static let version = 1

    private struct Envelope: Encodable {
        let v: Int
        let notes: [TestingNote]
    }

    private struct LossyEnvelope: Decodable {
        let notes: [TestingNote]

        private enum CodingKeys: String, CodingKey { case notes }
        private struct Skip: Decodable {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            var list = try c.nestedUnkeyedContainer(forKey: .notes)
            var notes: [TestingNote] = []
            while !list.isAtEnd {
                if let note = try? list.decode(TestingNote.self) {
                    notes.append(note)
                } else {
                    _ = try? list.decode(Skip.self)
                }
            }
            self.notes = notes
        }
    }

    public static func encode(_ notes: [TestingNote]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        return try encoder.encode(Envelope(v: version, notes: notes))
    }

    /// The notes in the file; none for a file that isn't one.
    public static func decode(_ data: Data) -> [TestingNote] {
        decodeIfValid(data) ?? []
    }

    /// The notes, or nil when this isn't a notes file at all – so a damaged file is never taken for an
    /// empty one (whose pictures could then be cleared away).
    public static func decodeIfValid(_ data: Data) -> [TestingNote]? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(LossyEnvelope.self, from: data))?.notes
    }
}

/// Whether the floating testing button shows: what the person chose, else on in test builds
/// (TestFlight, Xcode) and off in the App Store build. `onInTestBuilds` false (a build for App Review,
/// which StoreKit can't tell from TestFlight): off in TestFlight too unless switched on.
public enum TestingButtonRule {
    public enum Build: String, Sendable {
        case testFlight, development, appStore
    }

    public static func shows(choice: Bool?, build: Build, onInTestBuilds: Bool = true) -> Bool {
        choice ?? standard(build: build, onInTestBuilds: onInTestBuilds)
    }

    /// Without a choice: on in Xcode builds, in TestFlight as `onInTestBuilds` says, off in the App Store.
    public static func standard(build: Build, onInTestBuilds: Bool = true) -> Bool {
        switch build {
        case .development: return true
        case .testFlight: return onInTestBuilds
        case .appStore: return false
        }
    }

    /// What to remember when the switch is set to `on`: nothing when that is the standard. The app keeps
    /// the choice per kind of build, so one made in TestFlight never reaches the App Store build
    /// installed over it.
    public static func choice(for on: Bool, build: Build, onInTestBuilds: Bool = true) -> Bool? {
        on == standard(build: build, onInTestBuilds: onInTestBuilds) ? nil : on
    }

    /// Settings → Testing Notes (and the Mac's Help items) are there: with notes or the button switched
    /// on; otherwise in Xcode builds, and in TestFlight when the button is on there by standard or the
    /// platform has the switch to turn it on (`hasSwitch`: iPhone and iPad).
    public static func offersNotes(choice: Bool?, build: Build, hasNotes: Bool, onInTestBuilds: Bool = true,
                                   hasSwitch: Bool = true) -> Bool {
        if choice == true || hasNotes { return true }
        switch build {
        case .development: return true
        case .testFlight: return onInTestBuilds || hasSwitch
        case .appStore: return false
        }
    }
}

/// Where the floating button rests: against the left or right edge, at a height between the top
/// and bottom of the space it may use (0 = top, 1 = bottom). A drop anywhere snaps to the nearer
/// edge.
public struct TestingButtonSpot: Codable, Equatable, Sendable {
    public enum Side: String, Codable, Sendable { case leading, trailing }

    public var side: Side
    /// 0…1 of the usable height.
    public var height: Double

    public init(side: Side, height: Double) {
        self.side = side
        self.height = min(1, max(0, height))
    }

    /// Right edge, a bit below the middle – clear of the navigation bar, the tab bar and the live
    /// screen's bottom panel.
    public static let standard = TestingButtonSpot(side: .trailing, height: 0.62)

    /// The spot for a button dropped with its centre at `x`, `y` in an area `width` wide whose usable
    /// height runs from `top` to `bottom`.
    public static func dropped(x: Double, y: Double, width: Double, top: Double, bottom: Double) -> TestingButtonSpot {
        let side: Side = x < width / 2 ? .leading : .trailing
        let span = bottom - top
        let height = span > 0 ? (y - top) / span : 0.5
        return TestingButtonSpot(side: side, height: height)
    }

    /// The button's centre for this spot: `inset` from the edge, inside `top`…`bottom`.
    public func center(width: Double, top: Double, bottom: Double, inset: Double) -> (x: Double, y: Double) {
        let x = side == .leading ? inset : width - inset
        return (x, top + (bottom - top) * height)
    }
}
