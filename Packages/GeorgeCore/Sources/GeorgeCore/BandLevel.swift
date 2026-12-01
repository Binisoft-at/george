import Foundation

/// The strength of an elastic band, read from the free text of a set's load ("heavy band", "Red").
/// The text stays what is stored (`targetLoad`, and `load` for what was really used); this only
/// gives it a meaning for display, pickers and comparisons.
///
/// Named levels have an order (extra light < light < medium < heavy < extra heavy). Colours have
/// none – brands order them differently – so they are labels only: "Lighter band" and "Next band"
/// exist only on the named scale.
public struct BandLevel: Hashable, Sendable {
    public enum Scale: String, Hashable, Sendable {
        case named, colour, custom
    }

    /// "Medium", "Red", or the text as typed for a custom band.
    public var label: String
    public var scale: Scale
    /// 0 (extra light) … 4 (extra heavy) on the named scale; nil otherwise.
    public var rank: Int?

    public init(label: String, scale: Scale, rank: Int? = nil) {
        self.label = label
        self.scale = scale
        self.rank = rank
    }

    /// The named scale, lightest first.
    public static let named: [BandLevel] = ["Extra light", "Light", "Medium", "Heavy", "Extra heavy"]
        .enumerated().map { BandLevel(label: $0.element, scale: .named, rank: $0.offset) }

    /// Common band colours, in no particular order.
    public static let colours: [BandLevel] = ["Yellow", "Red", "Green", "Blue", "Black"]
        .map { BandLevel(label: $0, scale: .colour) }

    /// What the band picker offers: the named scale, then the colours.
    public static let presets: [BandLevel] = named + colours

    private static let namedWords: [String: Int] = [
        "extra light": 0, "x light": 0, "xlight": 0, "extralight": 0, "very light": 0,
        "light": 1, "medium": 2, "heavy": 3,
        "extra heavy": 4, "x heavy": 4, "xheavy": 4, "extraheavy": 4, "very heavy": 4,
    ]

    private static let colourWords: Set<String> = [
        "yellow", "red", "green", "blue", "black", "purple", "orange", "grey", "gray", "silver", "gold", "pink", "white", "brown",
    ]

    /// The band a load text names: a named level or a colour (with or without the word "band"), or a
    /// custom band for other text that mentions a band ("mini band"). Nil for anything else
    /// ("Level 6", "20 kg") and for no text.
    public static func parse(_ text: String?) -> BandLevel? {
        guard let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let words = raw.lowercased()
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        let core = words.filter { $0 != "band" && $0 != "bands" }.joined(separator: " ")
        if let rank = namedWords[core] { return named[rank] }
        if colourWords.contains(core) { return BandLevel(label: core.prefix(1).uppercased() + String(core.dropFirst()), scale: .colour) }
        if words.contains(where: { $0.contains("band") }) { return BandLevel(label: raw, scale: .custom) }
        return nil
    }

    /// "Medium band", "Red band", or the custom text as typed.
    public var text: String {
        scale == .custom ? label : "\(label) band"
    }

    /// One step lighter on the named scale; nil at the lightest, for colours and custom bands.
    public var lighter: BandLevel? {
        guard scale == .named, let rank, rank > 0 else { return nil }
        return BandLevel.named[rank - 1]
    }

    /// One step heavier on the named scale; nil at the heaviest, for colours and custom bands.
    public var heavier: BandLevel? {
        guard scale == .named, let rank, rank + 1 < BandLevel.named.count else { return nil }
        return BandLevel.named[rank + 1]
    }
}
