import IPTVCore
import SwiftData
import SwiftUI

struct SearchView: View {
    @Environment(CatalogStore.self) private var store
    @Environment(PlaybackRouter.self) private var playback
    @Environment(TabRouter.self) private var tabs
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @Query(sort: \MediaSourceRecord.addedAt) private var sources: [MediaSourceRecord]
    @AppStorage(AppStorageKey.activeProfile) private var activeProfileID = ""
    @State private var query = ""
    @State private var results = CatalogSearchResult(channels: [], movies: [], series: [])
    @State private var movie: MovieTitle?
    @State private var series: SeriesTitle?

    private var profile: Profile? { LibraryActions.profile(in: profiles, activeID: activeProfileID) }
    private var includeAdult: Bool { profile.map { !$0.hideAdultContent } ?? false }
    private var catalog: MediaCatalog { store.merged(order: sources.map(\.uuid)).0 }
    private var guide: EPGIndex { store.merged(order: sources.map(\.uuid)).1 }

    var body: some View {
        NavigationStack {
            Group {
                if query.foldedKey().count < 2 {
                    ContentUnavailableView(
                        "Search your library",
                        systemImage: "magnifyingglass",
                        description: Text("Find a channel, movie, or series in the sources on this device.")
                    )
                } else if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    List {
                        if !results.channels.isEmpty {
                            Section("Live TV") {
                                ForEach(results.channels) { channel in
                                    Button {
                                        playback.play(LibraryActions.playable(channel: channel, guide: guide), in: results.channels)
                                    } label: {
                                        resultRow(title: channel.name, subtitle: channel.categoryName, url: channel.logoURL, symbol: "tv")
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        if !results.movies.isEmpty {
                            Section("Movies") {
                                ForEach(results.movies) { item in
                                    Button { movie = item } label: {
                                        resultRow(title: item.name, subtitle: item.year, url: item.posterURL, symbol: "film")
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        if !results.series.isEmpty {
                            Section("Series") {
                                ForEach(results.series) { item in
                                    Button { series = item } label: {
                                        resultRow(title: item.name, subtitle: item.year, url: item.posterURL, symbol: "rectangle.stack")
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .lumenScreen()
            .navigationTitle("Search")
            .searchable(text: $query, prompt: "Channels, movies, series")
            .navigationDestination(item: $movie) { MovieDetailView(movie: $0) }
            .navigationDestination(item: $series) { SeriesDetailView(series: $0) }
            .task(id: query) { await runSearch() }
        }
    }

    private func resultRow(title: String, subtitle: String?, url: URL?, symbol: String) -> some View {
        HStack(spacing: 12) {
            Artwork(url: url, systemName: symbol, cornerRadius: 8)
                .frame(width: 44, height: 64)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .foregroundStyle(Theme.textPrimary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }

    private func runSearch() async {
        let current = query
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled, current == query else { return }
        let catalog = self.catalog
        let includeAdult = self.includeAdult
        let found = await Task.detached {
            CatalogQuery.search(catalog: catalog, query: current, includeAdult: includeAdult)
        }.value
        if !Task.isCancelled { results = found }
    }
}
