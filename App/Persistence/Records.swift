import Foundation
import IPTVCore
import SwiftData

@Model
final class Profile {
    var uuid: UUID
    var name: String
    var createdAt: Date
    var hideAdultContent: Bool
    var sortIndex: Int

    init(uuid: UUID = UUID(), name: String, createdAt: Date = .now, hideAdultContent: Bool = true, sortIndex: Int = 0) {
        self.uuid = uuid
        self.name = name
        self.createdAt = createdAt
        self.hideAdultContent = hideAdultContent
        self.sortIndex = sortIndex
    }
}

@Model
final class MediaSourceRecord {
    var uuid: UUID
    var name: String
    var kindRaw: String
    var playlistURL: String?
    var fileName: String?
    var epgURL: String?
    var serverURL: String?
    var username: String?
    var preferHLS: Bool
    var addedAt: Date
    var lastRefreshedAt: Date?
    var lastError: String?
    var accountStatus: String?
    var accountExpiration: Date?

    init(
        uuid: UUID = UUID(),
        name: String,
        kind: SourceKind,
        playlistURL: String? = nil,
        fileName: String? = nil,
        epgURL: String? = nil,
        serverURL: String? = nil,
        username: String? = nil,
        preferHLS: Bool = true,
        addedAt: Date = .now
    ) {
        self.uuid = uuid
        self.name = name
        self.kindRaw = kind.rawValue
        self.playlistURL = playlistURL
        self.fileName = fileName
        self.epgURL = epgURL
        self.serverURL = serverURL
        self.username = username
        self.preferHLS = preferHLS
        self.addedAt = addedAt
    }

    var kind: SourceKind { SourceKind(rawValue: kindRaw) ?? .m3uURL }

    func makeRequest(password: String?, userAgent: String, playlistFile: URL?) -> SourceRequest? {
        switch kind {
        case .m3uURL:
            guard let playlistURL, let url = URL(string: playlistURL) else { return nil }
            return SourceRequest(
                id: uuid,
                name: name,
                kind: .m3uURL,
                playlistURL: url,
                filePath: nil,
                epgURL: epgURL.flatMap(URL.init(string:)),
                serverURL: nil,
                username: nil,
                password: nil,
                preferHLS: preferHLS,
                userAgent: userAgent
            )
        case .m3uFile:
            guard let playlistFile else { return nil }
            return SourceRequest(
                id: uuid,
                name: name,
                kind: .m3uFile,
                playlistURL: nil,
                filePath: playlistFile.path,
                epgURL: epgURL.flatMap(URL.init(string:)),
                serverURL: nil,
                username: nil,
                password: nil,
                preferHLS: preferHLS,
                userAgent: userAgent
            )
        case .xtream:
            guard let serverURL, let url = URL(string: serverURL), let username, let password, !password.isEmpty else {
                return nil
            }
            return SourceRequest(
                id: uuid,
                name: name,
                kind: .xtream,
                playlistURL: nil,
                filePath: nil,
                epgURL: nil,
                serverURL: url,
                username: username,
                password: password,
                preferHLS: preferHLS,
                userAgent: userAgent
            )
        }
    }
}

@Model
final class FavoriteItem {
    var uuid: UUID
    var profileID: UUID
    var mediaID: String
    var sourceID: String
    var kindRaw: String
    var title: String
    var artworkURL: String?
    var addedAt: Date

    init(
        uuid: UUID = UUID(),
        profileID: UUID,
        mediaID: String,
        sourceID: String,
        kindRaw: String,
        title: String,
        artworkURL: String?,
        addedAt: Date = .now
    ) {
        self.uuid = uuid
        self.profileID = profileID
        self.mediaID = mediaID
        self.sourceID = sourceID
        self.kindRaw = kindRaw
        self.title = title
        self.artworkURL = artworkURL
        self.addedAt = addedAt
    }
}

@Model
final class WatchEntry {
    var uuid: UUID
    var profileID: UUID
    var mediaID: String
    var sourceID: String
    var kindRaw: String
    var title: String
    var subtitle: String?
    var artworkURL: String?
    var streamURL: String
    var positionSeconds: Double
    var durationSeconds: Double
    var updatedAt: Date
    var completed: Bool
    var seriesID: String?
    var seasonNumber: Int?
    var episodeNumber: Int?

    init(
        uuid: UUID = UUID(),
        profileID: UUID,
        mediaID: String,
        sourceID: String,
        kindRaw: String,
        title: String,
        subtitle: String? = nil,
        artworkURL: String? = nil,
        streamURL: String,
        positionSeconds: Double = 0,
        durationSeconds: Double = 0,
        updatedAt: Date = .now,
        completed: Bool = false,
        seriesID: String? = nil,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil
    ) {
        self.uuid = uuid
        self.profileID = profileID
        self.mediaID = mediaID
        self.sourceID = sourceID
        self.kindRaw = kindRaw
        self.title = title
        self.subtitle = subtitle
        self.artworkURL = artworkURL
        self.streamURL = streamURL
        self.positionSeconds = positionSeconds
        self.durationSeconds = durationSeconds
        self.updatedAt = updatedAt
        self.completed = completed
        self.seriesID = seriesID
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
    }
}

@Model
final class SeriesFollow {
    var uuid: UUID
    var profileID: UUID
    var sourceID: String
    var seriesID: String
    var title: String
    var knownEpisodeIDs: [String]
    var updatedAt: Date

    init(
        uuid: UUID = UUID(),
        profileID: UUID,
        sourceID: String,
        seriesID: String,
        title: String,
        knownEpisodeIDs: [String] = [],
        updatedAt: Date = .now
    ) {
        self.uuid = uuid
        self.profileID = profileID
        self.sourceID = sourceID
        self.seriesID = seriesID
        self.title = title
        self.knownEpisodeIDs = knownEpisodeIDs
        self.updatedAt = updatedAt
    }
}

enum SourceKind: String, Codable, Sendable {
    case m3uURL
    case m3uFile
    case xtream

    var label: String {
        switch self {
        case .m3uURL: "M3U link"
        case .m3uFile: "M3U file"
        case .xtream: "Xtream Codes"
        }
    }
}

struct SourceRequest: Sendable, Identifiable {
    var id: UUID
    var name: String
    var kind: SourceKind
    var playlistURL: URL?
    var filePath: String?
    var epgURL: URL?
    var serverURL: URL?
    var username: String?
    var password: String?
    var preferHLS: Bool
    var userAgent: String
}

struct SourceRefreshInfo: Sendable {
    var status: String?
    var expiration: Date?
}

struct SourceSnapshot: Codable, Sendable, Identifiable {
    var id: UUID { sourceID }
    var sourceID: UUID
    var catalog: MediaCatalog
    var programmes: [Programme]
    var xmltvChannels: [XMLTVChannel]
    var fetchedAt: Date
}

struct PlayableItem: Identifiable, Hashable {
    var id: String
    var mediaID: String
    var sourceID: String
    var title: String
    var subtitle: String?
    var streamURL: URL
    var artworkURL: URL?
    var kind: MediaKind
    var isLive: Bool
    var seriesID: String?
    var seasonNumber: Int?
    var episodeNumber: Int?
    var resumeSeconds: Double

    init(
        mediaID: String,
        sourceID: String,
        title: String,
        subtitle: String? = nil,
        streamURL: URL,
        artworkURL: URL? = nil,
        kind: MediaKind,
        isLive: Bool,
        seriesID: String? = nil,
        seasonNumber: Int? = nil,
        episodeNumber: Int? = nil,
        resumeSeconds: Double = 0
    ) {
        self.id = mediaID
        self.mediaID = mediaID
        self.sourceID = sourceID
        self.title = title
        self.subtitle = subtitle
        self.streamURL = streamURL
        self.artworkURL = artworkURL
        self.kind = kind
        self.isLive = isLive
        self.seriesID = seriesID
        self.seasonNumber = seasonNumber
        self.episodeNumber = episodeNumber
        self.resumeSeconds = resumeSeconds
    }
}
