import Foundation

extension String {
    /// Case- and diacritic-insensitive key used for search and EPG name matching.
    public func foldedKey() -> String {
        folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum LenientURL {
    static func make(_ string: String?) -> URL? {
        guard let raw = string?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let url = URL(string: raw), url.scheme != nil {
            return url
        }
        let spaced = raw.replacingOccurrences(of: " ", with: "%20")
        if let url = URL(string: spaced), url.scheme != nil {
            return url
        }
        return nil
    }
}

enum CompressedPayload {
    static func rejectGzip(_ data: Data) throws {
        if data.count >= 2, data[0] == 0x1f, data[1] == 0x8b {
            throw XMLTVError.compressed
        }
    }
}
