import IPTVCore
import SwiftData
import SwiftUI

struct MoviesView: View {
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
    @State private var categoryID: String?
    @State private var selected: MovieTitle?

    private var profile: Profile? { LibraryActions.profile(in: profiles, activeID: activeProfileID) }
    private var catalog: MediaCatalog {
        store.merged(order: sources.map(\.uuid)).0.filtered(includeAdult: profile.map { !$0.hideAdultContent } ?? false)
    }

    private var movies: [MovieTitle] {
        catalog.movies.filter { categoryID == nil || $0.categoryID == categoryID }
    }

    var body: some View {
        NavigationStack {
            Group {
                if movies.isEmpty {
                    empty
                } else {
                    VStack(spacing: 0) {
                        CategoryChips(categories: catalog.movieCategories, selection: $categoryID)
                            .padding(.vertical, 8)
                        ScrollView {
                            LazyVGrid(columns: posterColumns, spacing: 14) {
                                ForEach(movies) { movie in
                                    Button { selected = movie } label: {
                                        VStack(alignment: .leading, spacing: 6) {
                                            Color.clear
                                                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                                                .overlay {
                                                    Artwork(url: movie.posterURL, systemName: "film", cornerRadius: 0)
                                                }
                                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                            PosterLabel(title: movie.name, subtitle: movie.year)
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
            .navigationTitle("Movies")
            .navigationDestination(item: $selected) { movie in
                MovieDetailView(movie: movie)
            }
            .refreshable { await refresh() }
            .onAppear { openPending() }
            .onChange(of: tabs.pendingMovieID) { _, _ in openPending() }
        }
    }

    private var empty: some View {
        EmptyState(
            title: "No movies",
            message: sources.isEmpty
                ? "Movies show up here when a playlist or Xtream server includes video on demand."
                : "This library has no movies in the categories you can see.",
            systemImage: "film",
            actionTitle: sources.isEmpty ? "Add a source" : nil,
            action: sources.isEmpty ? { addSource() } : nil
        )
    }

    private var posterColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 140, maximum: 200), spacing: 12)]
    }

    private func openPending() {
        guard let id = tabs.pendingMovieID else { return }
        selected = catalog.movies.first { $0.id == id }
        tabs.pendingMovieID = nil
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

struct MovieDetailView: View {
    @Environment(\.modelContext) private var context
    @Environment(CatalogStore.self) private var store
    @Environment(PlaybackRouter.self) private var playback
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @Query(sort: \MediaSourceRecord.addedAt) private var sources: [MediaSourceRecord]
    @Query(sort: \FavoriteItem.addedAt, order: .reverse) private var favorites: [FavoriteItem]
    @Query(sort: \WatchEntry.updatedAt, order: .reverse) private var history: [WatchEntry]
    @AppStorage(AppStorageKey.activeProfile) private var activeProfileID = ""
    @AppStorage(AppStorageKey.userAgent) private var userAgent = LumenUserAgent.fallback

    @State var movie: MovieTitle
    @State private var loading = false
    @State private var error: String?

    private var profile: Profile? { LibraryActions.profile(in: profiles, activeID: activeProfileID) }
    private var resume: Double {
        guard let profile else { return 0 }
        let entry = history.first { $0.profileID == profile.uuid && $0.mediaID == movie.id && !$0.completed }
        guard let entry, WatchProgressMath.isResumable(position: entry.positionSeconds, duration: entry.durationSeconds) else { return 0 }
        return entry.positionSeconds
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Artwork(url: movie.posterURL, systemName: "film", cornerRadius: 18)
                    .frame(width: 210, height: 315)
                    .frame(maxWidth: .infinity)
                Text(movie.name)
                    .font(.title2.weight(.bold))
                metadata
                if let plot = movie.plot, !plot.isEmpty {
                    Text(plot)
                        .font(.body)
                        .foregroundStyle(Theme.textSecondary)
                }
                if loading { ProgressView("Loading details") }
                if let error {
                    Text(error).font(.footnote).foregroundStyle(Theme.warning)
                }
                HStack(spacing: 12) {
                    Button {
                        guard let item = LibraryActions.playable(movie: movie, resume: resume) else { return }
                        playback.play(item)
                    } label: {
                        Label(resume > 0 ? "Resume" : "Play", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .disabled(movie.streamURL == nil)
                    favoriteButton
                }
            }
            .padding(20)
        }
        .lumenScreen()
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadInfo() }
    }

    private var metadata: some View {
        HStack(spacing: 8) {
            if let year = movie.year { metaChip(year) }
            if let rating = movie.rating { metaChip(rating) }
            if let genre = movie.genre { metaChip(genre) }
            if let duration = movie.duration { metaChip(duration) }
        }
    }

    private func metaChip(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Theme.surface, in: Capsule())
            .foregroundStyle(Theme.textSecondary)
    }

    private var favoriteButton: some View {
        let saved = profile.map { LibraryActions.isFavorite(favorites, profileID: $0.uuid, mediaID: movie.id) } ?? false
        return Button {
            guard let profile else { return }
            LibraryActions.toggleFavorite(
                context: context,
                favorites: favorites,
                profileID: profile.uuid,
                mediaID: movie.id,
                sourceID: movie.sourceID,
                kind: .movie,
                title: movie.name,
                artworkURL: movie.posterURL
            )
        } label: {
            Image(systemName: saved ? "heart.fill" : "heart")
                .frame(width: 48, height: 44)
        }
        .buttonStyle(.bordered)
        .tint(saved ? Theme.live : Theme.textSecondary)
    }

    private func loadInfo() async {
        guard movie.plot == nil || movie.plot?.isEmpty == true else { return }
        guard let source = sources.first(where: { $0.uuid.uuidString == movie.sourceID }), source.kind == .xtream else { return }
        let agent = userAgent.isEmpty ? LumenUserAgent.fallback : userAgent
        guard let request = LibraryActions.requests(sources: [source], userAgent: agent, disk: .live()).first else { return }
        loading = true
        defer { loading = false }
        do {
            let info = try await SourcePipeline.movieInfo(movie: movie, request: request)
            if let plot = info.plot { movie.plot = plot }
            if movie.year == nil { movie.year = info.year }
            if movie.rating == nil { movie.rating = info.rating }
            if movie.genre == nil { movie.genre = info.genre }
            if movie.duration == nil { movie.duration = info.duration }
            if movie.posterURL == nil { movie.posterURL = info.coverURL }
            if let sourceID = UUID(uuidString: movie.sourceID) {
                store.upsertMovie(sourceID: sourceID, movie: movie)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
