import IPTVCore
import SwiftData
import SwiftUI

struct SeriesView: View {
    @Environment(\.modelContext) private var context
    @Environment(CatalogStore.self) private var store
    @Environment(TabRouter.self) private var tabs
    @Environment(\.addSource) private var addSource
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @Query(sort: \MediaSourceRecord.addedAt) private var sources: [MediaSourceRecord]
    @AppStorage(AppStorageKey.activeProfile) private var activeProfileID = ""
    @AppStorage(AppStorageKey.userAgent) private var userAgent = LumenUserAgent.fallback
    @State private var categoryID: String?
    @State private var selected: SeriesTitle?

    private var profile: Profile? { LibraryActions.profile(in: profiles, activeID: activeProfileID) }
    private var catalog: MediaCatalog {
        store.merged(order: sources.map(\.uuid)).0.filtered(includeAdult: profile.map { !$0.hideAdultContent } ?? false)
    }
    private var shows: [SeriesTitle] {
        catalog.series.filter { categoryID == nil || $0.categoryID == categoryID }
    }

    var body: some View {
        NavigationStack {
            Group {
                if shows.isEmpty {
                    EmptyState(
                        title: "No series",
                        message: sources.isEmpty
                            ? "Series and episodes appear when your playlist or Xtream server includes them."
                            : "This library has no series in the categories you can see.",
                        systemImage: "rectangle.stack",
                        actionTitle: sources.isEmpty ? "Add a source" : nil,
                        action: sources.isEmpty ? { addSource() } : nil
                    )
                } else {
                    VStack(spacing: 0) {
                        CategoryChips(categories: catalog.seriesCategories, selection: $categoryID)
                            .padding(.vertical, 8)
                        ScrollView {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140, maximum: 200), spacing: 12)], spacing: 14) {
                                ForEach(shows) { show in
                                    Button { selected = show } label: {
VStack(alignment: .leading, spacing: 6) {
                                                Color.clear
                                                    .aspectRatio(2.0 / 3.0, contentMode: .fit)
                                                    .overlay {
                                                        Artwork(url: show.posterURL, systemName: "rectangle.stack", cornerRadius: 0)
                                                    }
                                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                                PosterLabel(title: show.name, subtitle: show.year)
                                            }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(16)
                        }
                    }
                }
            }
            .lumenScreen()
            .navigationTitle("Series")
            .navigationDestination(item: $selected) { show in
                SeriesDetailView(series: show)
            }
            .refreshable {
                await LibraryActions.refreshAll(
                    context: context,
                    store: store,
                    sources: sources,
                    userAgent: userAgent.isEmpty ? LumenUserAgent.fallback : userAgent
                )
            }
            .onAppear { openPending() }
            .onChange(of: tabs.pendingSeriesID) { _, _ in openPending() }
        }
    }

    private func openPending() {
        guard let id = tabs.pendingSeriesID else { return }
        selected = catalog.series.first { $0.id == id }
        tabs.pendingSeriesID = nil
    }
}

struct SeriesDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(CatalogStore.self) private var store
    @Environment(PlaybackRouter.self) private var playback
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @Query(sort: \MediaSourceRecord.addedAt) private var sources: [MediaSourceRecord]
    @Query(sort: \FavoriteItem.addedAt, order: .reverse) private var favorites: [FavoriteItem]
    @Query(sort: \SeriesFollow.updatedAt, order: .reverse) private var follows: [SeriesFollow]
    @Query(sort: \WatchEntry.updatedAt, order: .reverse) private var history: [WatchEntry]
    @AppStorage(AppStorageKey.activeProfile) private var activeProfileID = ""
    @AppStorage(AppStorageKey.userAgent) private var userAgent = LumenUserAgent.fallback

    @State var series: SeriesTitle
    @State private var seasons: [Season] = []
    @State private var seasonNumber: Int?
    @State private var loading = false
    @State private var error: String?
    @State private var notifying = false

    private var profile: Profile? { LibraryActions.profile(in: profiles, activeID: activeProfileID) }
    private var currentSeason: Season? {
        if let seasonNumber, let match = seasons.first(where: { $0.number == seasonNumber }) { return match }
        return seasons.first
    }
    private var following: Bool {
        guard let profile else { return false }
        return SeriesFollowCenter.isFollowing(follows, profileID: profile.uuid, seriesID: series.id)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top, spacing: 14) {
                    Artwork(url: series.posterURL, systemName: "rectangle.stack", cornerRadius: 14)
                        .frame(width: 110, height: 165)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(series.name)
                            .font(.title3.weight(.bold))
                        if let year = series.year { Text(year).foregroundStyle(Theme.textSecondary) }
                        if let genre = series.genre {
                            Text(genre).font(.subheadline).foregroundStyle(Theme.textSecondary)
                        }
                        HStack {
                            favoriteButton
                            Button {
                                Task { await toggleFollow() }
                            } label: {
                                Label(following ? "Following" : "Follow", systemImage: following ? "bell.fill" : "bell")
                            }
                            .buttonStyle(.bordered)
                            .disabled(notifying)
                        }
                    }
                }
                if let plot = series.plot, !plot.isEmpty {
                    Text(plot)
                        .font(.body)
                        .foregroundStyle(Theme.textSecondary)
                }
                if loading { ProgressView("Loading episodes") }
                if let error { Text(error).font(.footnote).foregroundStyle(Theme.warning) }
                if seasons.count > 1 {
                    Picker("Season", selection: Binding(get: { currentSeason?.number ?? 0 }, set: { seasonNumber = $0 })) {
                        ForEach(seasons) { season in
                            Text(season.name).tag(season.number)
                        }
                    }
                    .pickerStyle(.menu)
                }
                if let currentSeason {
                    VStack(spacing: 8) {
                        ForEach(currentSeason.episodes) { episode in
                            Button {
                                let resume = resumeSeconds(for: episode)
                                playback.play(LibraryActions.playable(episode: episode, series: series, resume: resume))
                            } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Text("\(episode.episodeNumber)")
                                        .font(.subheadline.monospacedDigit().weight(.bold))
                                        .frame(width: 28, alignment: .leading)
                                        .foregroundStyle(Theme.textTertiary)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(episode.name)
                                            .font(.subheadline.weight(.semibold))
                                            .multilineTextAlignment(.leading)
                                        if let plot = episode.plot, !plot.isEmpty {
                                            Text(plot)
                                                .font(.caption)
                                                .foregroundStyle(Theme.textSecondary)
                                                .lineLimit(2)
                                                .multilineTextAlignment(.leading)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: "play.fill")
                                        .foregroundStyle(Theme.accent)
                                }
                                .padding(12)
                                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else if !loading && error == nil {
                    Text("No episodes were found for this series.")
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            .padding(16)
        }
        .lumenScreen()
        .navigationTitle(series.name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: series.id) { await load() }
    }

    private var favoriteButton: some View {
        let saved = profile.map { LibraryActions.isFavorite(favorites, profileID: $0.uuid, mediaID: series.id) } ?? false
        return Button {
            guard let profile else { return }
            LibraryActions.toggleFavorite(
                context: context,
                favorites: favorites,
                profileID: profile.uuid,
                mediaID: series.id,
                sourceID: series.sourceID,
                kind: .series,
                title: series.name,
                artworkURL: series.posterURL
            )
        } label: {
            Image(systemName: saved ? "heart.fill" : "heart")
        }
        .buttonStyle(.bordered)
        .tint(saved ? Theme.live : Theme.textSecondary)
    }

    private func resumeSeconds(for episode: Episode) -> Double {
        guard let profile else { return 0 }
        guard let entry = history.first(where: { $0.profileID == profile.uuid && $0.mediaID == episode.id && !$0.completed }) else { return 0 }
        return WatchProgressMath.isResumable(position: entry.positionSeconds, duration: entry.durationSeconds) ? entry.positionSeconds : 0
    }

    private func load() async {
        let cached = store.merged(order: sources.map(\.uuid)).0.seasonsBySeries[series.id] ?? []
        if !cached.isEmpty {
            seasons = cached
            return
        }
        guard let source = sources.first(where: { $0.uuid.uuidString == series.sourceID }), source.kind == .xtream else {
            seasons = cached
            return
        }
        let agent = userAgent.isEmpty ? LumenUserAgent.fallback : userAgent
        guard let request = LibraryActions.requests(sources: [source], userAgent: agent, disk: .live()).first,
              let serverURL = request.serverURL
        else { return }
        loading = true
        defer { loading = false }
        do {
            let detail = try await SourcePipeline.seriesDetail(series: series, request: request)
            let built = XtreamCatalogAssembler.seasons(
                sourceID: series.sourceID,
                series: series,
                detail: detail,
                credentials: XtreamCredentials(
                    serverURL: serverURL,
                    username: request.username ?? "",
                    password: request.password ?? ""
                )
            )
            seasons = built
            if let sourceID = UUID(uuidString: series.sourceID) {
                var updated = series
                if updated.plot == nil { updated.plot = detail.plot }
                if updated.posterURL == nil { updated.posterURL = detail.coverURL }
                series = updated
                store.setSeasons(sourceID: sourceID, seriesID: series.id, seasons: built, series: updated)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func toggleFollow() async {
        guard let profile else { return }
        notifying = true
        defer { notifying = false }
        let ids = seasons.flatMap(\.episodes).map(\.id)
        await SeriesFollowCenter.setFollowing(
            !following,
            context: context,
            follows: follows,
            profileID: profile.uuid,
            series: series,
            episodeIDs: ids
        )
    }
}
