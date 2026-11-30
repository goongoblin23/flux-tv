import IPTVCore
import SwiftData
import SwiftUI

struct HomeView: View {
    @Environment(\.modelContext) private var context
    @Environment(CatalogStore.self) private var store
    @Environment(PlaybackRouter.self) private var playback
    @Environment(TabRouter.self) private var tabs
    @Environment(\.addSource) private var addSource
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @Query(sort: \MediaSourceRecord.addedAt) private var sources: [MediaSourceRecord]
    @Query(sort: \FavoriteItem.addedAt, order: .reverse) private var favorites: [FavoriteItem]
    @Query(sort: \WatchEntry.updatedAt, order: .reverse) private var history: [WatchEntry]
    @AppStorage(AppStorageKey.activeProfile) private var activeProfileID = ""
    @AppStorage(AppStorageKey.userAgent) private var userAgent = LumenUserAgent.fallback

    private var profile: Profile? { LibraryActions.profile(in: profiles, activeID: activeProfileID) }
    private var includeAdult: Bool { profile.map { !$0.hideAdultContent } ?? false }
    private var library: (MediaCatalog, EPGIndex) { store.merged(order: sources.map(\.uuid)) }
    private var catalog: MediaCatalog { library.0.filtered(includeAdult: includeAdult) }
    private var guide: EPGIndex { library.1 }

    private var profileFavorites: [FavoriteItem] {
        guard let profile else { return [] }
        return favorites.filter { $0.profileID == profile.uuid }
    }

    private var continueWatching: [WatchEntry] {
        guard let profile else { return [] }
        return history.filter { entry in
            entry.profileID == profile.uuid
                && entry.kindRaw != MediaKind.live.rawValue
                && !entry.completed
                && WatchProgressMath.isResumable(position: entry.positionSeconds, duration: entry.durationSeconds)
        }
    }

    private var recentChannels: [WatchEntry] {
        guard let profile else { return [] }
        var seen = Set<String>()
        return history.filter { entry in
            guard entry.profileID == profile.uuid, entry.kindRaw == MediaKind.live.rawValue else { return false }
            return seen.insert(entry.mediaID).inserted
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if let error = store.lastError {
                        ErrorBanner(message: error) { store.lastError = nil }
                    }
                    if sources.isEmpty && !store.isRefreshing {
                        empty
                            .frame(maxWidth: .infinity)
                            .padding(.top, 48)
                    } else if catalog.channels.isEmpty && catalog.movies.isEmpty && catalog.series.isEmpty {
                        if store.isRefreshing {
                            ProgressView(store.statusLine ?? "Loading your library")
                                .frame(maxWidth: .infinity)
                                .padding(.top, 80)
                        } else {
                            empty
                                .frame(maxWidth: .infinity)
                                .padding(.top, 48)
                        }
                    } else {
                        if !continueWatching.isEmpty {
                            continueRow
                        }
                        if !profileFavorites.isEmpty {
                            favoritesRow
                        }
                        if !recentChannels.isEmpty {
                            recentRow
                        }
                        if !catalog.channels.isEmpty {
                            onNowRow
                        }
                    }
                }
                .padding(.vertical, 12)
            }
            .lumenScreen()
            .navigationTitle("Home")
            .toolbar { toolbar }
            .refreshable { await refresh() }
        }
    }

    private var empty: some View {
        EmptyState(
            title: "Bring your own playlist",
            message: "Lumen does not include channels, movies, or series. Add an M3U link, a playlist file, or an Xtream login and it will sort them on this device.",
            systemImage: "dot.radiowaves.left.and.right",
            actionTitle: "Add a source",
            action: { addSource() }
        )
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                ForEach(profiles) { profile in
                    Button {
                        activeProfileID = profile.uuid.uuidString
                    } label: {
                        if profile.uuid.uuidString == activeProfileID {
                            Label(profile.name, systemImage: "checkmark")
                        } else {
                            Text(profile.name)
                        }
                    }
                }
                Button("Manage profiles") { tabs.tab = .settings }
            } label: {
                Label(profile?.name ?? "Profile", systemImage: "person.crop.circle")
                    .labelStyle(.titleAndIcon)
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button("Add source", systemImage: "plus") { addSource() }
        }
    }

    private var continueRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Continue watching")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(continueWatching.prefix(16)) { entry in
                        Button {
                            guard let item = LibraryActions.playable(from: entry, catalog: catalog) else { return }
                            playback.play(item)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Artwork(url: entry.artworkURL.flatMap(URL.init(string:)), systemName: "play.rectangle.fill", cornerRadius: 12)
                                    .frame(width: 220, height: 124)
                                    .overlay(alignment: .bottom) {
                                        WatchBar(fraction: WatchProgressMath.fraction(position: entry.positionSeconds, duration: entry.durationSeconds))
                                            .padding(8)
                                    }
                                Text(entry.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                    .frame(width: 220, alignment: .leading)
                                if let subtitle = entry.subtitle {
                                    Text(subtitle)
                                        .font(.caption)
                                        .foregroundStyle(Theme.textSecondary)
                                        .lineLimit(1)
                                        .frame(width: 220, alignment: .leading)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var favoritesRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Favorites")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(profileFavorites.prefix(20)) { favorite in
                        Button { open(favorite) } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Artwork(url: favorite.artworkURL.flatMap(URL.init(string:)), systemName: symbol(for: favorite.kindRaw))
                                    .frame(width: 112, height: 168)
                                Text(favorite.title)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(2)
                                    .frame(width: 112, alignment: .leading)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var recentRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Recent channels")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(recentChannels.prefix(12)) { entry in
                        Button {
                            guard let item = LibraryActions.playable(from: entry, catalog: catalog) else { return }
                            playback.play(item, in: catalog.channels)
                        } label: {
                            HStack(spacing: 8) {
                                Artwork(url: entry.artworkURL.flatMap(URL.init(string:)), systemName: "tv", cornerRadius: 8)
                                    .frame(width: 36, height: 36)
                                Text(entry.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Theme.surface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private var onNowRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "On now", actionTitle: "Live TV") { tabs.tab = .live }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(catalog.channels.prefix(14)) { channel in
                        let now = guide.nowNext(epgID: channel.epgChannelID, displayName: channel.name, at: .now).now
                        Button {
                            playback.play(LibraryActions.playable(channel: channel, guide: guide), in: catalog.channels)
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    Artwork(url: channel.logoURL, systemName: "tv", cornerRadius: 8)
                                        .frame(width: 36, height: 36)
                                    Text(channel.name)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                }
                                Text(now?.title ?? "No programme data")
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                                    .lineLimit(2)
                                    .frame(width: 180, alignment: .leading)
                                if let now {
                                    WatchBar(fraction: now.progress(at: .now), tint: Theme.live)
                                }
                            }
                            .padding(12)
                            .frame(width: 210, alignment: .leading)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
            }
        }
    }

    private func open(_ favorite: FavoriteItem) {
        switch MediaKind(rawValue: favorite.kindRaw) {
        case .live:
            if let channel = catalog.channels.first(where: { $0.id == favorite.mediaID }) {
                playback.play(LibraryActions.playable(channel: channel, guide: guide), in: catalog.channels)
            }
        case .movie:
            if let movie = catalog.movies.first(where: { $0.id == favorite.mediaID }),
               let item = LibraryActions.playable(movie: movie) {
                playback.play(item)
            }
        case .series:
            tabs.pendingSeriesID = favorite.mediaID
            tabs.tab = .series
        default:
            break
        }
    }

    private func symbol(for kind: String) -> String {
        switch MediaKind(rawValue: kind) {
        case .live: "tv"
        case .series: "rectangle.stack"
        default: "film"
        }
    }

    private func refresh() async {
        await LibraryActions.refreshAll(
            context: context,
            store: store,
            sources: sources,
            userAgent: userAgent.isEmpty ? LumenUserAgent.fallback : userAgent
        )
    }
}
