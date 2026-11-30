import Foundation

public enum XtreamCatalogAssembler {
    private static func nameMap(_ categories: [XtreamCategory]) -> [String: String] {
        var names: [String: String] = [:]
        for category in categories {
            names[category.id] = category.name
        }
        return names
    }

    public static func assemble(
        sourceID: String,
        credentials: XtreamCredentials,
        liveCategories: [XtreamCategory],
        liveStreams: [XtreamLiveStream],
        vodCategories: [XtreamCategory],
        vodStreams: [XtreamVODStream],
        seriesCategories: [XtreamCategory],
        series: [XtreamSeriesSummary],
        output: XtreamOutputFormat,
        now: Date = Date()
    ) -> MediaCatalog {
        let builder = XtreamURLBuilder(credentials: credentials)
        let liveMap = nameMap(liveCategories)
        let vodMap = nameMap(vodCategories)
        let seriesMap = nameMap(seriesCategories)

        var liveCategoryModels: [MediaCategory] = []
        var movieCategoryModels: [MediaCategory] = []
        var seriesCategoryModels: [MediaCategory] = []
        var seen: [String: MediaCategory] = [:]

        func category(kind: MediaKind, rawID: String, names: [String: String]) -> MediaCategory {
            let display = {
                let trimmed = names[rawID]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return trimmed.isEmpty ? "Ungrouped" : trimmed
            }()
            let id = "\(sourceID)|\(kind.rawValue)|cat|\(rawID.isEmpty ? "ungrouped" : rawID)"
            if let existing = seen[id] { return existing }
            let created = MediaCategory(
                id: id,
                name: display,
                kind: kind,
                isAdult: AdultCategoryDetector.isAdult(name: display)
            )
            seen[id] = created
            switch kind {
            case .live: liveCategoryModels.append(created)
            case .movie: movieCategoryModels.append(created)
            case .series: seriesCategoryModels.append(created)
            case .episode: break
            }
            return created
        }

        let channels: [LiveChannel] = liveStreams.compactMap { stream in
            let group = category(kind: .live, rawID: stream.categoryID, names: liveMap)
            let adult = group.isAdult || AdultCategoryDetector.isAdult(name: stream.name, group: group.name)
            let streamURL = stream.directSource ?? builder.live(streamID: stream.streamID, format: output)
            guard let streamURL else { return nil }
            return LiveChannel(
                id: "\(sourceID)|live|\(stream.streamID)",
                sourceID: sourceID,
                name: stream.name,
                number: stream.number,
                logoURL: stream.iconURL,
                streamURL: streamURL,
                categoryID: group.id,
                categoryName: group.name,
                epgChannelID: stream.epgChannelID,
                nativeStreamID: stream.streamID,
                isAdult: adult
            )
        }

        let movies: [MovieTitle] = vodStreams.compactMap { stream in
            let group = category(kind: .movie, rawID: stream.categoryID, names: vodMap)
            let adult = group.isAdult || AdultCategoryDetector.isAdult(name: stream.name, group: group.name)
            let ext = XtreamURLBuilder.sanitizeExtension(stream.containerExtension ?? "mp4")
            let streamURL = stream.directSource ?? builder.movie(streamID: stream.streamID, fileExtension: ext)
            return MovieTitle(
                id: "\(sourceID)|movie|\(stream.streamID)",
                sourceID: sourceID,
                name: stream.name,
                posterURL: stream.iconURL,
                streamURL: streamURL,
                plot: stream.plot,
                year: stream.year,
                rating: stream.rating,
                genre: nil,
                duration: nil,
                categoryID: group.id,
                categoryName: group.name,
                containerExtension: ext,
                nativeID: stream.streamID,
                isAdult: adult
            )
        }

        let shows: [SeriesTitle] = series.map { show in
            let group = category(kind: .series, rawID: show.categoryID, names: seriesMap)
            let adult = group.isAdult || AdultCategoryDetector.isAdult(name: show.name, group: group.name)
            return SeriesTitle(
                id: "\(sourceID)|series|\(show.seriesID)",
                sourceID: sourceID,
                name: show.name,
                posterURL: show.coverURL,
                plot: show.plot,
                year: show.year,
                rating: show.rating,
                genre: show.genre,
                categoryID: group.id,
                categoryName: group.name,
                nativeID: show.seriesID,
                isAdult: adult
            )
        }

        return MediaCatalog(
            liveCategories: liveCategoryModels,
            movieCategories: movieCategoryModels,
            seriesCategories: seriesCategoryModels,
            channels: channels,
            movies: movies,
            series: shows,
            seasonsBySeries: [:],
            generatedAt: now
        )
    }

    public static func seasons(
        sourceID: String,
        series: SeriesTitle,
        detail: XtreamSeriesDetail,
        credentials: XtreamCredentials
    ) -> [Season] {
        let builder = XtreamURLBuilder(credentials: credentials)
        let grouped = Dictionary(grouping: detail.episodes, by: \.season)
        return grouped.keys.sorted().compactMap { number in
            let episodes = (grouped[number] ?? []).sorted { lhs, rhs in
                if lhs.episode != rhs.episode { return lhs.episode < rhs.episode }
                return lhs.title < rhs.title
            }.compactMap { raw -> Episode? in
                let streamURL = raw.directSource ?? builder.seriesEpisode(episodeID: raw.id, fileExtension: raw.containerExtension)
                guard let streamURL else { return nil }
                return Episode(
                    id: "\(sourceID)|episode|\(raw.id)",
                    seriesID: series.id,
                    seasonNumber: number,
                    episodeNumber: raw.episode,
                    name: raw.title,
                    plot: raw.plot,
                    streamURL: streamURL,
                    stillURL: raw.imageURL ?? series.posterURL,
                    containerExtension: raw.containerExtension,
                    durationSeconds: raw.durationSeconds,
                    isAdult: series.isAdult
                )
            }
            guard !episodes.isEmpty else { return nil }
            let label = number == 0 ? "Specials" : "Season \(number)"
            return Season(seriesID: series.id, number: number, name: label, episodes: episodes)
        }
    }
}
