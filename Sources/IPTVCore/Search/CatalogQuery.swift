import Foundation

public struct CatalogSearchResult: Sendable, Equatable {
    public var channels: [LiveChannel]
    public var movies: [MovieTitle]
    public var series: [SeriesTitle]

    public init(channels: [LiveChannel] = [], movies: [MovieTitle] = [], series: [SeriesTitle] = []) {
        self.channels = channels
        self.movies = movies
        self.series = series
    }

    public var isEmpty: Bool { channels.isEmpty && movies.isEmpty && series.isEmpty }
}

public enum CatalogQuery {
    public static func search(
        catalog: MediaCatalog,
        query: String,
        includeAdult: Bool,
        limit: Int = 40
    ) -> CatalogSearchResult {
        let folded = query.foldedKey()
        guard folded.count >= 2 else {
            return CatalogSearchResult(channels: [], movies: [], series: [])
        }
        let source = catalog.filtered(includeAdult: includeAdult)
        let channels = ranked(source.channels, limit: limit) { score(name: $0.name, query: folded) }
        let movies = ranked(source.movies, limit: limit) { score(name: $0.name, query: folded) }
        let series = ranked(source.series, limit: limit) { score(name: $0.name, query: folded) }
        return CatalogSearchResult(channels: channels, movies: movies, series: series)
    }

    private static func score(name: String, query: String) -> Int? {
        let folded = name.foldedKey()
        if folded == query { return 0 }
        if folded.hasPrefix(query) { return 1 }
        if folded.contains(query) { return 2 }
        return nil
    }

    private static func ranked<T>(_ items: [T], limit: Int, score: (T) -> Int?) -> [T] {
        items.enumerated().compactMap { index, item -> (Int, Int, T)? in
            guard let value = score(item) else { return nil }
            return (value, index, item)
        }
        .sorted { lhs, rhs in
            if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
            return lhs.1 < rhs.1
        }
        .prefix(limit)
        .map(\.2)
    }
}
