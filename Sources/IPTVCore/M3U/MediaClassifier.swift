import Foundation

public enum Classification: Sendable, Equatable {
    case live
    case movie(year: Int?)
    case episode(seriesName: String, season: Int, episode: Int)
    /// A video-on-demand item that belongs with series but has no season or episode number.
    case seriesLoose(name: String)
}

public enum MediaClassifier {
    private static let seasonEpisode = try? NSRegularExpression(
        pattern: #"^(.*?)\s*[-\|]?\s*S(\d{1,2})\s*E(\d{1,3})\b"#,
        options: [.caseInsensitive]
    )
    private static let xPattern = try? NSRegularExpression(
        pattern: #"^(.*?)\s*[-\|]?\s*(\d{1,2})x(\d{2,3})\b"#,
        options: [.caseInsensitive]
    )
    private static let yearPattern = try? NSRegularExpression(
        pattern: #"\((19\d{2}|20\d{2})\)|\b(19\d{2}|20\d{2})\b"#,
        options: []
    )

    private static let videoExtensions: Set<String> = ["mp4", "mkv", "avi", "mov", "m4v", "wmv", "flv", "webm"]

    public static func classify(name: String, group: String?, url: URL, duration: Int?) -> Classification {
        if let marker = episodeMarker(in: name) {
            return .episode(seriesName: marker.seriesName, season: marker.season, episode: marker.episode)
        }

        let path = url.path.lowercased()
        if path.contains("/series/") || path.contains("/serie/") {
            return .seriesLoose(name: cleaned(name))
        }
        if path.contains("/movie/") || path.contains("/vod/") {
            return .movie(year: year(in: name))
        }

        let ext = url.pathExtension.lowercased()
        let positiveDuration = (duration ?? -1) > 0
        if videoExtensions.contains(ext) || (positiveDuration && (groupLooksLikeMovie(group) || groupLooksLikeSeries(group))) {
            if groupLooksLikeSeries(group) {
                return .seriesLoose(name: cleaned(name))
            }
            return .movie(year: year(in: name))
        }
        return .live
    }

    public static func year(in name: String) -> Int? {
        guard let yearPattern else { return nil }
        let range = NSRange(name.startIndex..., in: name)
        guard let match = yearPattern.firstMatch(in: name, options: [], range: range) else { return nil }
        for index in 1..<match.numberOfRanges {
            let matchRange = match.range(at: index)
            guard matchRange.location != NSNotFound, let swiftRange = Range(matchRange, in: name) else { continue }
            if let year = Int(name[swiftRange]), (1900...2099).contains(year) {
                return year
            }
        }
        return nil
    }

    private static func episodeMarker(in name: String) -> (seriesName: String, season: Int, episode: Int)? {
        let normalized = name
            .replacingOccurrences(of: ".", with: " ")
            .replacingOccurrences(of: "_", with: " ")
        for pattern in [seasonEpisode, xPattern] {
            guard let pattern else { continue }
            let range = NSRange(normalized.startIndex..., in: normalized)
            guard let match = pattern.firstMatch(in: normalized, options: [], range: range),
                  match.numberOfRanges == 4,
                  let nameRange = Range(match.range(at: 1), in: normalized),
                  let seasonRange = Range(match.range(at: 2), in: normalized),
                  let episodeRange = Range(match.range(at: 3), in: normalized),
                  let season = Int(normalized[seasonRange]),
                  let episode = Int(normalized[episodeRange]),
                  (1...80).contains(season),
                  (1...500).contains(episode)
            else { continue }
            let seriesName = cleaned(String(normalized[nameRange]))
            guard seriesName.count >= 2 else { continue }
            guard seriesName.range(of: #"^\d+$"#, options: .regularExpression) == nil else { continue }
            return (seriesName, season, episode)
        }
        return nil
    }

    private static func cleaned(_ name: String) -> String {
        let collapsed = name.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return collapsed.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-|:")))
    }

    private static func groupLooksLikeMovie(_ group: String?) -> Bool {
        guard let group else { return false }
        let value = group.foldedKey()
        let needles = ["movie", "movies", "vod", "film", "films", "cinema", "pelicula", "filme"]
        return needles.contains { value.contains($0) }
    }

    private static func groupLooksLikeSeries(_ group: String?) -> Bool {
        guard let group else { return false }
        let value = group.foldedKey()
        let needles = ["series", "serie", "tv show", "tv shows"]
        return needles.contains { value.contains($0) }
    }
}
