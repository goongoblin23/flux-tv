import Foundation

public enum CatalogBuilder {
    public static func catalog(from playlist: M3UPlaylist, sourceID: String, now: Date = Date()) -> MediaCatalog {
        var liveCategories: [MediaCategory] = []
        var movieCategories: [MediaCategory] = []
        var seriesCategories: [MediaCategory] = []
        var channels: [LiveChannel] = []
        var movies: [MovieTitle] = []
        var seriesByKey: [String: SeriesTitle] = [:]
        var seriesOrder: [String] = []
        var seasons: [String: [Int: [Episode]]] = [:]
        var looseCounts: [String: Int] = [:]
        var seenCategory: [String: MediaCategory] = [:]

        func category(kind: MediaKind, name: String?) -> MediaCategory {
            let display = {
                let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return trimmed.isEmpty ? "Ungrouped" : trimmed
            }()
            let slug = display.foldedKey().replacingOccurrences(of: " ", with: "-")
            let id = "\(sourceID)|\(kind.rawValue)|cat|\(slug)"
            if let existing = seenCategory[id] { return existing }
            let created = MediaCategory(
                id: id,
                name: display,
                kind: kind,
                isAdult: AdultCategoryDetector.isAdult(name: display)
            )
            seenCategory[id] = created
            switch kind {
            case .live: liveCategories.append(created)
            case .movie: movieCategories.append(created)
            case .series: seriesCategories.append(created)
            case .episode: break
            }
            return created
        }

        for (offset, item) in playlist.items.enumerated() {
            let adult = AdultCategoryDetector.isAdult(name: item.name, group: item.group)
                || AdultCategoryDetector.isAdult(name: item.group ?? "")
            switch item.kind {
            case .live:
                let group = category(kind: .live, name: item.group)
                channels.append(
                    LiveChannel(
                        id: "\(sourceID)|live|\(offset + 1)",
                        sourceID: sourceID,
                        name: item.name,
                        number: item.channelNumber,
                        logoURL: item.logoURL,
                        streamURL: item.url,
                        categoryID: group.id,
                        categoryName: group.name,
                        epgChannelID: item.tvgID,
                        nativeStreamID: nil,
                        isAdult: adult || group.isAdult
                    )
                )
            case .movie(let year):
                let group = category(kind: .movie, name: item.group)
                movies.append(
                    MovieTitle(
                        id: "\(sourceID)|movie|\(offset + 1)",
                        sourceID: sourceID,
                        name: item.name,
                        posterURL: item.logoURL,
                        streamURL: item.url,
                        plot: nil,
                        year: year.map(String.init),
                        rating: nil,
                        genre: nil,
                        duration: item.duration.flatMap { $0 > 0 ? String($0) : nil },
                        categoryID: group.id,
                        categoryName: group.name,
                        containerExtension: item.url.pathExtension.isEmpty ? nil : item.url.pathExtension,
                        nativeID: nil,
                        isAdult: adult || group.isAdult
                    )
                )
            case .episode(let seriesName, let seasonNumber, let episodeNumber):
                let group = category(kind: .series, name: item.group)
                let key = seriesName.foldedKey()
                let seriesID = "\(sourceID)|series|\(key)"
                if seriesByKey[key] == nil {
                    seriesOrder.append(key)
                    seriesByKey[key] = SeriesTitle(
                        id: seriesID,
                        sourceID: sourceID,
                        name: seriesName,
                        posterURL: item.logoURL,
                        plot: nil,
                        year: nil,
                        rating: nil,
                        genre: nil,
                        categoryID: group.id,
                        categoryName: group.name,
                        nativeID: nil,
                        isAdult: adult || group.isAdult
                    )
                } else if item.logoURL != nil, seriesByKey[key]?.posterURL == nil {
                    seriesByKey[key]?.posterURL = item.logoURL
                }
                let episode = Episode(
                    id: "\(sourceID)|episode|\(offset + 1)",
                    seriesID: seriesID,
                    seasonNumber: seasonNumber,
                    episodeNumber: episodeNumber,
                    name: item.name,
                    plot: nil,
                    streamURL: item.url,
                    stillURL: item.logoURL,
                    containerExtension: item.url.pathExtension.isEmpty ? nil : item.url.pathExtension,
                    durationSeconds: item.duration.flatMap { $0 > 0 ? $0 : nil },
                    isAdult: adult || group.isAdult
                )
                seasons[seriesID, default: [:]][seasonNumber, default: []].append(episode)
            case .seriesLoose(let name):
                let group = category(kind: .series, name: item.group)
                let key = name.foldedKey()
                let seriesID = "\(sourceID)|series|\(key)"
                if seriesByKey[key] == nil {
                    seriesOrder.append(key)
                    seriesByKey[key] = SeriesTitle(
                        id: seriesID,
                        sourceID: sourceID,
                        name: name,
                        posterURL: item.logoURL,
                        plot: nil,
                        year: nil,
                        rating: nil,
                        genre: nil,
                        categoryID: group.id,
                        categoryName: group.name,
                        nativeID: nil,
                        isAdult: adult || group.isAdult
                    )
                }
                let next = (looseCounts[seriesID] ?? 0) + 1
                looseCounts[seriesID] = next
                let episode = Episode(
                    id: "\(sourceID)|episode|\(offset + 1)",
                    seriesID: seriesID,
                    seasonNumber: 1,
                    episodeNumber: next,
                    name: item.name,
                    plot: nil,
                    streamURL: item.url,
                    stillURL: item.logoURL,
                    containerExtension: item.url.pathExtension.isEmpty ? nil : item.url.pathExtension,
                    durationSeconds: item.duration.flatMap { $0 > 0 ? $0 : nil },
                    isAdult: adult || group.isAdult
                )
                seasons[seriesID, default: [:]][1, default: []].append(episode)
            }
        }

        var seasonMap: [String: [Season]] = [:]
        for (seriesID, bySeason) in seasons {
            let built = bySeason.keys.sorted().map { number in
                let episodes = (bySeason[number] ?? []).sorted { lhs, rhs in
                    if lhs.episodeNumber != rhs.episodeNumber { return lhs.episodeNumber < rhs.episodeNumber }
                    return lhs.name < rhs.name
                }
                return Season(seriesID: seriesID, number: number, name: "Season \(number)", episodes: episodes)
            }
            seasonMap[seriesID] = built
        }

        let series = seriesOrder.compactMap { seriesByKey[$0] }
        return MediaCatalog(
            liveCategories: liveCategories,
            movieCategories: movieCategories,
            seriesCategories: seriesCategories,
            channels: channels,
            movies: movies,
            series: series,
            seasonsBySeries: seasonMap,
            generatedAt: now
        )
    }
}
