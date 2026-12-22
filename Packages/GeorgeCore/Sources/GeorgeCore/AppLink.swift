import Foundation

/// The one link scheme of George (`binisoft-george://…`), for widgets, notifications, the Live
/// Activity's Finish button and the watch. Both apps register the scheme in their Info.plist. A link
/// only ever shows something – it never starts a workout.
public enum AppLink: Equatable, Sendable {
    /// Today (the home tab on iPhone, Home on the watch).
    case today
    /// The running workout's live mode.
    case live
    /// The running workout's Finish sheet.
    case liveFinish
    /// The streak and this week.
    case streak
    /// A template's page.
    case template(UUID)

    public static let scheme = "binisoft-george"

    /// The link a URL names; nil for another scheme, an unknown host or path, or a bad id.
    public static func parse(_ url: URL) -> AppLink? {
        guard url.scheme?.lowercased() == scheme, let host = url.host?.lowercased() else { return nil }
        // "binisoft-george://today/" reads like "binisoft-george://today".
        let path = url.path.split(separator: "/").map(String.init)
        switch (host, path.count) {
        case ("today", 0): return .today
        case ("live", 0): return .live
        case ("live", 1) where path[0].lowercased() == "finish": return .liveFinish
        case ("streak", 0): return .streak
        case ("template", 1): return UUID(uuidString: path[0]).map { .template($0) }
        default: return nil
        }
    }

    public var url: URL {
        let address: String
        switch self {
        case .today: address = "today"
        case .live: address = "live"
        case .liveFinish: address = "live/finish"
        case .streak: address = "streak"
        case .template(let id): address = "template/\(id.uuidString)"
        }
        // Only letters, digits, "-" and "/" – always a valid URL.
        return URL(string: "\(Self.scheme)://\(address)")!
    }
}
