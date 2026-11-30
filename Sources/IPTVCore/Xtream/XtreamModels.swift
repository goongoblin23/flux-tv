import Foundation

public struct XtreamAccount: Sendable, Equatable {
    public var username: String
    public var status: String
    public var isAuthorized: Bool
    public var message: String?
    public var expiration: Date?
    public var maxConnections: Int?
    public var isTrial: Bool
}

public struct XtreamCategory: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var parentID: String?
}

public struct XtreamLiveStream: Sendable, Equatable, Identifiable {
    public var id: String { streamID }
    public var name: String
    public var streamID: String
    public var iconURL: URL?
    public var categoryID: String
    public var epgChannelID: String?
    public var number: Int?
    public var archiveDays: Int
    public var directSource: URL?
}

public struct XtreamVODStream: Sendable, Equatable, Identifiable {
    public var id: String { streamID }
    public var name: String
    public var streamID: String
    public var iconURL: URL?
    public var categoryID: String
    public var rating: String?
    public var plot: String?
    public var containerExtension: String?
    public var year: String?
    public var directSource: URL?
}

public struct XtreamSeriesSummary: Sendable, Equatable, Identifiable {
    public var id: String { seriesID }
    public var name: String
    public var seriesID: String
    public var coverURL: URL?
    public var categoryID: String
    public var plot: String?
    public var rating: String?
    public var genre: String?
    public var year: String?
}

public struct XtreamVODInfo: Sendable, Equatable {
    public var name: String?
    public var plot: String?
    public var coverURL: URL?
    public var rating: String?
    public var genre: String?
    public var duration: String?
    public var year: String?
    public var containerExtension: String?
    public var director: String?
    public var cast: String?
}

public struct XtreamEpisodeRaw: Sendable, Equatable, Identifiable {
    public var id: String
    public var season: Int
    public var episode: Int
    public var title: String
    public var plot: String?
    public var containerExtension: String
    public var imageURL: URL?
    public var durationSeconds: Int?
    public var directSource: URL?
}

public struct XtreamSeriesDetail: Sendable, Equatable {
    public var name: String?
    public var plot: String?
    public var coverURL: URL?
    public var rating: String?
    public var genre: String?
    public var episodes: [XtreamEpisodeRaw]
}

enum XtreamDecoding {
    static func categories(_ json: JSONValue) -> [XtreamCategory] {
        array(json).compactMap { item in
            guard let object = item.object, let id = object["category_id"]?.string else { return nil }
            let name = object["category_name"]?.string ?? "Untitled"
            return XtreamCategory(id: id, name: name, parentID: object["parent_id"]?.string)
        }
    }

    static func liveStreams(_ json: JSONValue) -> [XtreamLiveStream] {
        array(json).compactMap { item in
            guard let object = item.object else { return nil }
            guard let streamID = object["stream_id"]?.string ?? object["id"]?.string else { return nil }
            let name = object["name"]?.string ?? "Untitled"
            return XtreamLiveStream(
                name: name,
                streamID: streamID,
                iconURL: LenientURL.make(object["stream_icon"]?.string),
                categoryID: object["category_id"]?.string ?? "",
                epgChannelID: emptyToNil(object["epg_channel_id"]?.string),
                number: object["num"]?.string.flatMap(Int.init),
                archiveDays: object["tv_archive_duration"]?.string.flatMap(Int.init) ?? 0,
                directSource: httpURL(object["direct_source"]?.string)
            )
        }
    }

    static func vodStreams(_ json: JSONValue) -> [XtreamVODStream] {
        array(json).compactMap { item in
            guard let object = item.object else { return nil }
            guard let streamID = object["stream_id"]?.string ?? object["id"]?.string else { return nil }
            return XtreamVODStream(
                name: object["name"]?.string ?? "Untitled",
                streamID: streamID,
                iconURL: LenientURL.make(object["stream_icon"]?.string ?? object["cover"]?.string),
                categoryID: object["category_id"]?.string ?? "",
                rating: emptyToNil(object["rating"]?.string),
                plot: emptyToNil(object["plot"]?.string),
                containerExtension: emptyToNil(object["container_extension"]?.string),
                year: year(from: object),
                directSource: httpURL(object["direct_source"]?.string)
            )
        }
    }

    static func series(_ json: JSONValue) -> [XtreamSeriesSummary] {
        array(json).compactMap { item in
            guard let object = item.object else { return nil }
            guard let seriesID = object["series_id"]?.string ?? object["id"]?.string else { return nil }
            return XtreamSeriesSummary(
                name: object["name"]?.string ?? "Untitled",
                seriesID: seriesID,
                coverURL: LenientURL.make(object["cover"]?.string ?? object["stream_icon"]?.string),
                categoryID: object["category_id"]?.string ?? "",
                plot: emptyToNil(object["plot"]?.string),
                rating: emptyToNil(object["rating"]?.string),
                genre: emptyToNil(object["genre"]?.string),
                year: year(from: object)
            )
        }
    }

    static func vodInfo(_ json: JSONValue) -> XtreamVODInfo? {
        guard let root = json.object else { return nil }
        let info = root["info"]?.object ?? root
        let movie = root["movie_data"]?.object ?? [:]
        let released = info["releasedate"]?.string ?? info["release_date"]?.string ?? info["year"]?.string
        return XtreamVODInfo(
            name: movie["name"]?.string ?? info["name"]?.string,
            plot: emptyToNil(info["plot"]?.string ?? info["description"]?.string),
            coverURL: LenientURL.make(info["movie_image"]?.string ?? info["cover"]?.string),
            rating: emptyToNil(info["rating"]?.string),
            genre: emptyToNil(info["genre"]?.string),
            duration: emptyToNil(info["duration"]?.string),
            year: released.flatMap(yearString),
            containerExtension: emptyToNil(movie["container_extension"]?.string ?? info["container_extension"]?.string),
            director: emptyToNil(info["director"]?.string),
            cast: emptyToNil(info["cast"]?.string)
        )
    }

    static func seriesDetail(_ json: JSONValue) -> XtreamSeriesDetail? {
        guard let root = json.object else { return nil }
        let info = root["info"]?.object ?? [:]
        let episodes = decodeEpisodes(root["episodes"])
        return XtreamSeriesDetail(
            name: info["name"]?.string,
            plot: emptyToNil(info["plot"]?.string),
            coverURL: LenientURL.make(info["cover"]?.string ?? info["movie_image"]?.string),
            rating: emptyToNil(info["rating"]?.string),
            genre: emptyToNil(info["genre"]?.string),
            episodes: episodes
        )
    }

    static func programmes(_ json: JSONValue, fallbackChannelID: String) -> [Programme] {
        let listings: [JSONValue]
        if let object = json.object, let rows = object["epg_listings"]?.array {
            listings = rows
        } else if let rows = json.array {
            listings = rows
        } else {
            listings = []
        }
        return listings.compactMap { item in
            guard let object = item.object else { return nil }
            let start = date(object["start_timestamp"]?.string) ?? object["start"]?.string.flatMap(XMLTVDateParser.parseServerDate)
            let end = date(object["stop_timestamp"]?.string) ?? date(object["end_timestamp"]?.string) ?? object["end"]?.string.flatMap(XMLTVDateParser.parseServerDate)
            guard let start, let end, end > start else { return nil }
            let title = XtreamText.decode(object["title"]?.string ?? "")
            let summary = XtreamText.decode(object["description"]?.string ?? "")
            let channel = object["channel_id"]?.string ?? fallbackChannelID
            let displayTitle = title.isEmpty ? "Untitled" : title
            return Programme(
                id: "\(channel)|\(Int(start.timeIntervalSince1970))|\(displayTitle)",
                channelID: channel,
                title: displayTitle,
                subtitle: nil,
                summary: summary.isEmpty ? nil : summary,
                start: start,
                end: end,
                category: nil,
                iconURL: nil
            )
        }
    }

    static func account(_ json: JSONValue) -> XtreamAccount? {
        guard let info = json.object?["user_info"]?.object ?? json.object else { return nil }
        guard info["auth"] != nil || info["status"] != nil || info["username"] != nil else { return nil }
        let auth = info["auth"]?.string?.lowercased() ?? "0"
        let status = info["status"]?.string ?? ""
        let statusOK = status.isEmpty || status.lowercased() == "active"
        let authorized = (auth == "1" || auth == "true") && statusOK
        var expiration: Date?
        if let raw = info["exp_date"]?.string, let seconds = TimeInterval(raw), seconds > 1_000_000_000 {
            expiration = Date(timeIntervalSince1970: seconds)
        }
        return XtreamAccount(
            username: info["username"]?.string ?? "",
            status: status,
            isAuthorized: authorized,
            message: emptyToNil(info["message"]?.string),
            expiration: expiration,
            maxConnections: info["max_connections"]?.string.flatMap(Int.init),
            isTrial: info["is_trial"]?.string == "1"
        )
    }

    private static func decodeEpisodes(_ value: JSONValue?) -> [XtreamEpisodeRaw] {
        guard let value, value != .null else { return [] }
        var groups: [(String, [JSONValue])] = []
        if let array = value.array {
            groups = [("", array)]
        } else if let object = value.object {
            groups = object.keys.sorted().map { key in (key, object[key]?.array ?? []) }
        } else {
            return []
        }
        var episodes: [XtreamEpisodeRaw] = []
        for (key, items) in groups {
            for item in items {
                guard let object = item.object else { continue }
                let id = object["id"]?.string ?? object["stream_id"]?.string
                guard let id, !id.isEmpty else { continue }
                let season = object["season"]?.string.flatMap(Int.init) ?? Int(key) ?? 1
                let episode = object["episode_num"]?.string.flatMap(Int.init) ?? episodes.count + 1
                let info = object["info"]?.object ?? [:]
                let title = object["title"]?.string ?? info["name"]?.string ?? "Episode \(episode)"
                episodes.append(
                    XtreamEpisodeRaw(
                        id: id,
                        season: max(season, 0),
                        episode: max(episode, 1),
                        title: title,
                        plot: emptyToNil(info["plot"]?.string ?? object["plot"]?.string),
                        containerExtension: emptyToNil(object["container_extension"]?.string) ?? "mp4",
                        imageURL: LenientURL.make(info["movie_image"]?.string ?? object["info_image"]?.string),
                        durationSeconds: XtreamText.durationSeconds(info["duration_secs"]?.string ?? info["duration"]?.string),
                        directSource: httpURL(object["direct_source"]?.string)
                    )
                )
            }
        }
        return episodes.sorted { lhs, rhs in
            if lhs.season != rhs.season { return lhs.season < rhs.season }
            if lhs.episode != rhs.episode { return lhs.episode < rhs.episode }
            return lhs.title < rhs.title
        }
    }

    private static func array(_ json: JSONValue) -> [JSONValue] {
        if let array = json.array { return array }
        if let object = json.object {
            return object.keys.sorted().compactMap { object[$0] }
        }
        return []
    }

    private static func httpURL(_ raw: String?) -> URL? {
        guard let url = LenientURL.make(raw), let scheme = url.scheme?.lowercased() else { return nil }
        return scheme == "http" || scheme == "https" ? url : nil
    }

    private static func emptyToNil(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func date(_ raw: String?) -> Date? {
        guard let raw, let seconds = TimeInterval(raw), seconds > 0 else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    private static func year(from object: [String: JSONValue]) -> String? {
        yearString(object["year"]?.string ?? object["releaseDate"]?.string ?? object["release_date"]?.string)
    }

    private static func yearString(_ raw: String?) -> String? {
        guard let raw else { return nil }
        if let match = raw.range(of: #"\b(19|20)\d{2}\b"#, options: .regularExpression) {
            return String(raw[match])
        }
        return nil
    }
}
