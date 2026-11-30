import Foundation
import IPTVCore
import SwiftData

@MainActor
enum LibraryActions {
    static func ensureProfile(context: ModelContext, profiles: [Profile], activeID: inout String) {
        if profiles.isEmpty {
            let profile = Profile(name: "Main", hideAdultContent: true, sortIndex: 0)
            context.insert(profile)
            activeID = profile.uuid.uuidString
            try? context.save()
            return
        }
        if profiles.contains(where: { $0.uuid.uuidString == activeID }) { return }
        activeID = profiles[0].uuid.uuidString
    }

    static func profile(in profiles: [Profile], activeID: String) -> Profile? {
        profiles.first { $0.uuid.uuidString == activeID } ?? profiles.first
    }

    static func requests(sources: [MediaSourceRecord], userAgent: String, disk: SnapshotStore) -> [SourceRequest] {
        sources.compactMap { source in
            let password = try? KeychainStore.secret(account: KeychainStore.sourceAccount(source.uuid))
            let file = source.fileName == nil ? nil : disk.playlistURL(source.uuid)
            return source.makeRequest(password: password, userAgent: userAgent, playlistFile: file)
        }
    }

    static func refreshAll(
        context: ModelContext,
        store: CatalogStore,
        sources: [MediaSourceRecord],
        userAgent: String
    ) async {
        let disk = SnapshotStore.live()
        let requests = self.requests(sources: sources, userAgent: userAgent, disk: disk)
        let results = await store.refresh(requests)
        for source in sources {
            guard let result = results[source.uuid] else { continue }
            switch result {
            case .success(let info):
                source.lastRefreshedAt = Date()
                source.lastError = nil
                source.accountStatus = info.status
                source.accountExpiration = info.expiration
            case .failure(let failure):
                source.lastError = failure.message
            }
        }
        try? context.save()
        await SeriesFollowCenter.sync(context: context, store: store, sources: sources, userAgent: userAgent)
    }

    static func toggleFavorite(
        context: ModelContext,
        favorites: [FavoriteItem],
        profileID: UUID,
        mediaID: String,
        sourceID: String,
        kind: MediaKind,
        title: String,
        artworkURL: URL?
    ) {
        if let existing = favorites.first(where: { $0.profileID == profileID && $0.mediaID == mediaID }) {
            context.delete(existing)
        } else {
            context.insert(
                FavoriteItem(
                    profileID: profileID,
                    mediaID: mediaID,
                    sourceID: sourceID,
                    kindRaw: kind.rawValue,
                    title: title,
                    artworkURL: artworkURL?.absoluteString
                )
            )
        }
        try? context.save()
    }

    static func isFavorite(_ favorites: [FavoriteItem], profileID: UUID, mediaID: String) -> Bool {
        favorites.contains { $0.profileID == profileID && $0.mediaID == mediaID }
    }

    static func recordProgress(
        context: ModelContext,
        profileID: UUID,
        item: PlayableItem,
        position: Double,
        duration: Double
    ) {
        let completed = item.isLive ? false : WatchProgressMath.isCompleted(position: position, duration: duration)
        let storedPosition = item.isLive ? 0 : position
        let history = (try? context.fetch(FetchDescriptor<WatchEntry>())) ?? []
        if let existing = history.first(where: { $0.profileID == profileID && $0.mediaID == item.mediaID }) {
            existing.positionSeconds = storedPosition
            existing.durationSeconds = item.isLive ? 0 : duration
            existing.updatedAt = Date()
            existing.completed = completed
            existing.streamURL = item.streamURL.absoluteString
            existing.title = item.title
            existing.subtitle = item.subtitle
            existing.artworkURL = item.artworkURL?.absoluteString
        } else {
            context.insert(
                WatchEntry(
                    profileID: profileID,
                    mediaID: item.mediaID,
                    sourceID: item.sourceID,
                    kindRaw: item.kind.rawValue,
                    title: item.title,
                    subtitle: item.subtitle,
                    artworkURL: item.artworkURL?.absoluteString,
                    streamURL: item.streamURL.absoluteString,
                    positionSeconds: storedPosition,
                    durationSeconds: item.isLive ? 0 : duration,
                    completed: completed,
                    seriesID: item.seriesID,
                    seasonNumber: item.seasonNumber,
                    episodeNumber: item.episodeNumber
                )
            )
        }
        try? context.save()
    }

    static func deleteProfile(_ profile: Profile, context: ModelContext, favorites: [FavoriteItem], history: [WatchEntry], follows: [SeriesFollow]) {
        let id = profile.uuid
        for item in favorites where item.profileID == id { context.delete(item) }
        for item in history where item.profileID == id { context.delete(item) }
        for item in follows where item.profileID == id { context.delete(item) }
        KeychainStore.delete(account: KeychainStore.pinAccount(id))
        context.delete(profile)
        try? context.save()
    }

    static func clearHistory(context: ModelContext, history: [WatchEntry], profileID: UUID) {
        for item in history where item.profileID == profileID { context.delete(item) }
        try? context.save()
    }

    static func playable(from entry: WatchEntry, catalog: MediaCatalog) -> PlayableItem? {
        if let channel = catalog.channels.first(where: { $0.id == entry.mediaID }) {
            return PlayableItem(
                mediaID: channel.id,
                sourceID: channel.sourceID,
                title: channel.name,
                subtitle: entry.subtitle,
                streamURL: channel.streamURL,
                artworkURL: channel.logoURL,
                kind: .live,
                isLive: true
            )
        }
        if let movie = catalog.movies.first(where: { $0.id == entry.mediaID }), let url = movie.streamURL {
            return PlayableItem(
                mediaID: movie.id,
                sourceID: movie.sourceID,
                title: movie.name,
                subtitle: movie.year,
                streamURL: url,
                artworkURL: movie.posterURL,
                kind: .movie,
                isLive: false,
                resumeSeconds: entry.completed ? 0 : entry.positionSeconds
            )
        }
        if let url = URL(string: entry.streamURL) {
            let kind = MediaKind(rawValue: entry.kindRaw) ?? .movie
            return PlayableItem(
                mediaID: entry.mediaID,
                sourceID: entry.sourceID,
                title: entry.title,
                subtitle: entry.subtitle,
                streamURL: url,
                artworkURL: entry.artworkURL.flatMap(URL.init(string:)),
                kind: kind,
                isLive: kind == .live,
                seriesID: entry.seriesID,
                seasonNumber: entry.seasonNumber,
                episodeNumber: entry.episodeNumber,
                resumeSeconds: entry.completed ? 0 : entry.positionSeconds
            )
        }
        return nil
    }

    static func playable(channel: LiveChannel, guide: EPGIndex, at date: Date = .now) -> PlayableItem {
        let now = guide.nowNext(epgID: channel.epgChannelID, displayName: channel.name, at: date).now
        return PlayableItem(
            mediaID: channel.id,
            sourceID: channel.sourceID,
            title: channel.name,
            subtitle: now?.title,
            streamURL: channel.streamURL,
            artworkURL: channel.logoURL,
            kind: .live,
            isLive: true
        )
    }

    static func playable(movie: MovieTitle, resume: Double = 0) -> PlayableItem? {
        guard let url = movie.streamURL else { return nil }
        return PlayableItem(
            mediaID: movie.id,
            sourceID: movie.sourceID,
            title: movie.name,
            subtitle: movie.year,
            streamURL: url,
            artworkURL: movie.posterURL,
            kind: .movie,
            isLive: false,
            resumeSeconds: resume
        )
    }

    static func playable(episode: Episode, series: SeriesTitle, resume: Double = 0) -> PlayableItem {
        PlayableItem(
            mediaID: episode.id,
            sourceID: series.sourceID,
            title: episode.name,
            subtitle: "\(series.name) · S\(episode.seasonNumber)E\(episode.episodeNumber)",
            streamURL: episode.streamURL,
            artworkURL: episode.stillURL ?? series.posterURL,
            kind: .episode,
            isLive: false,
            seriesID: series.id,
            seasonNumber: episode.seasonNumber,
            episodeNumber: episode.episodeNumber,
            resumeSeconds: resume
        )
    }
}
