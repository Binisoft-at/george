import Foundation

// George's additions to the Binisoft exchange format. `ExchangeFormat.swift` is Thalia's reference file,
// copied verbatim; everything George needs on top of it lives here, so the next copy replaces that file
// again without touching George's code (docs/THALIA.md).

extension BinisoftExchange {
    /// `<appFolder>/exchange/source.json`
    public static func sourceFileURL(appFolder: URL) -> URL {
        exchangeFolder(appFolder: appFolder).appendingPathComponent(sourceFileName, isDirectory: false)
    }
}

extension ExchangeFact {
    /// The fixed order of George's day files: by `at` (facts without `at` first), then by `id`.
    public static func sorted(_ facts: [ExchangeFact]) -> [ExchangeFact] {
        facts.sorted { lhs, rhs in
            let l = lhs.at.flatMap(ExchangeDate.parse) ?? .distantPast
            let r = rhs.at.flatMap(ExchangeDate.parse) ?? .distantPast
            if l != r { return l < r }
            if lhs.at != rhs.at { return (lhs.at ?? "") < (rhs.at ?? "") }
            return lhs.id < rhs.id
        }
    }
}

extension ExchangeSourceInfo {
    /// The file as the exchange writes it.
    public func encoded() throws -> Data { try BinisoftExchange.encode(self) }

    /// Equal apart from `generatedAt` (nothing new to tell).
    public func sameContent(as other: ExchangeSourceInfo) -> Bool {
        v == other.v && source == other.source && app == other.app && appVersion == other.appVersion && refs == other.refs
    }
}

extension ExchangeCatalog {
    /// Measures whose source is exactly `link` ("app:george:workout=<id>").
    public func measures(linkedTo link: String) -> [MeasureEntry] {
        measures.filter { $0.link == link }
    }
}
