import Foundation

public enum MediaKind: String, Codable, Sendable, CaseIterable, Hashable {
    case live
    case movie
    case series
    case episode
}

public struct MediaCategory: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var kind: MediaKind
    public var isAdult: Bool
}

public struct LiveChannel: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var sourceID: String
    public var name: String
    public var number: Int?
    public var logoURL: URL?
    public var streamURL: URL
    public var categoryID: String
    public var categoryName: String
    public var epgChannelID: String?
    public var nativeStreamID: String?
    public var isAdult: Bool
}

public struct MovieTitle: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var sourceID: String
    public var name: String
    public var posterURL: URL?
    public var streamURL: URL?
    public var plot: String?
    public var year: String?
    public var rating: String?
    public var genre: String?
    public var duration: String?
    public var categoryID: String
    public var categoryName: String
    public var containerExtension: String?
    public var nativeID: String?
    public var isAdult: Bool
}

public struct SeriesTitle: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var sourceID: String
    public var name: String
    public var posterURL: URL?
    public var plot: String?
    public var year: String?
    public var rating: String?
    public var genre: String?
    public var categoryID: String
    public var categoryName: String
    public var nativeID: String?
    public var isAdult: Bool
}

public struct Episode: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var seriesID: String
    public var seasonNumber: Int
    public var episodeNumber: Int
    public var name: String
    public var plot: String?
    public var streamURL: URL
    public var stillURL: URL?
    public var containerExtension: String?
    public var durationSeconds: Int?
    public var isAdult: Bool
}

public struct Season: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var seriesID: String
    public var number: Int
    public var name: String
    public var episodes: [Episode]

    public var id: String { "\(seriesID)#\(number)" }
}

public struct MediaCatalog: Codable, Sendable, Equatable {
    public var liveCategories: [MediaCategory]
    public var movieCategories: [MediaCategory]
    public var seriesCategories: [MediaCategory]
    public var channels: [LiveChannel]
    public var movies: [MovieTitle]
    public var series: [SeriesTitle]
    public var seasonsBySeries: [String: [Season]]
    public var generatedAt: Date

    public static let empty = MediaCatalog(
        liveCategories: [],
        movieCategories: [],
        seriesCategories: [],
        channels: [],
        movies: [],
        series: [],
        seasonsBySeries: [:],
        generatedAt: Date(timeIntervalSince1970: 0)
    )

    public func filtered(includeAdult: Bool) -> MediaCatalog {
        guard !includeAdult else { return self }
        let channels = channels.filter { !$0.isAdult }
        let movies = movies.filter { !$0.isAdult }
        let series = series.filter { !$0.isAdult }
        let allowedSeries = Set(series.map(\.id))
        let seasons = seasonsBySeries.filter { allowedSeries.contains($0.key) }
        let liveIDs = Set(channels.map(\.categoryID))
        let movieIDs = Set(movies.map(\.categoryID))
        let seriesIDs = Set(series.map(\.categoryID))
        return MediaCatalog(
            liveCategories: liveCategories.filter { !$0.isAdult && liveIDs.contains($0.id) },
            movieCategories: movieCategories.filter { !$0.isAdult && movieIDs.contains($0.id) },
            seriesCategories: seriesCategories.filter { !$0.isAdult && seriesIDs.contains($0.id) },
            channels: channels,
            movies: movies,
            series: series,
            seasonsBySeries: seasons,
            generatedAt: generatedAt
        )
    }

    public mutating func upsertMovie(_ movie: MovieTitle) {
        guard let index = movies.firstIndex(where: { $0.id == movie.id }) else { return }
        movies[index] = movie
    }

    public mutating func setSeasons(_ seasons: [Season], for seriesID: String) {
        seasonsBySeries[seriesID] = seasons.sorted { lhs, rhs in
            if lhs.number != rhs.number { return lhs.number < rhs.number }
            return lhs.name < rhs.name
        }
    }

    public static func merge(_ parts: [MediaCatalog], now: Date = Date()) -> MediaCatalog {
        var liveCategories: [MediaCategory] = []
        var movieCategories: [MediaCategory] = []
        var seriesCategories: [MediaCategory] = []
        var channels: [LiveChannel] = []
        var movies: [MovieTitle] = []
        var series: [SeriesTitle] = []
        var seasons: [String: [Season]] = [:]
        var seenLive = Set<String>()
        var seenMovie = Set<String>()
        var seenSeriesCat = Set<String>()
        var seenChannels = Set<String>()
        var seenMovies = Set<String>()
        var seenSeries = Set<String>()

        for part in parts {
            for category in part.liveCategories where seenLive.insert(category.id).inserted {
                liveCategories.append(category)
            }
            for category in part.movieCategories where seenMovie.insert(category.id).inserted {
                movieCategories.append(category)
            }
            for category in part.seriesCategories where seenSeriesCat.insert(category.id).inserted {
                seriesCategories.append(category)
            }
            for channel in part.channels where seenChannels.insert(channel.id).inserted {
                channels.append(channel)
            }
            for movie in part.movies where seenMovies.insert(movie.id).inserted {
                movies.append(movie)
            }
            for show in part.series where seenSeries.insert(show.id).inserted {
                series.append(show)
            }
            for (key, value) in part.seasonsBySeries {
                if let existing = seasons[key], !existing.isEmpty, value.isEmpty {
                    continue
                }
                seasons[key] = value
            }
        }

        return MediaCatalog(
            liveCategories: liveCategories,
            movieCategories: movieCategories,
            seriesCategories: seriesCategories,
            channels: channels,
            movies: movies,
            series: series,
            seasonsBySeries: seasons,
            generatedAt: now
        )
    }
}
