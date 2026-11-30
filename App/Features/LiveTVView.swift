import IPTVCore
import SwiftData
import SwiftUI

struct LiveTVView: View {
    @Environment(\.modelContext) private var context
    @Environment(CatalogStore.self) private var store
    @Environment(PlaybackRouter.self) private var playback
    @Environment(\.addSource) private var addSource
    @Query(sort: \Profile.createdAt) private var profiles: [Profile]
    @Query(sort: \MediaSourceRecord.addedAt) private var sources: [MediaSourceRecord]
    @AppStorage(AppStorageKey.activeProfile) private var activeProfileID = ""
    @AppStorage(AppStorageKey.userAgent) private var userAgent = LumenUserAgent.fallback
    @State private var categoryID: String?
    @State private var filter = ""
    @State private var showGuide = false

    private var profile: Profile? { LibraryActions.profile(in: profiles, activeID: activeProfileID) }
    private var catalog: MediaCatalog {
        store.merged(order: sources.map(\.uuid)).0.filtered(includeAdult: profile.map { !$0.hideAdultContent } ?? false)
    }
    private var guide: EPGIndex { store.merged(order: sources.map(\.uuid)).1 }

    private var channels: [LiveChannel] {
        catalog.channels.filter { channel in
            let matchesCategory = categoryID == nil || channel.categoryID == categoryID
            let folded = filter.foldedKey()
            let matchesText = folded.count < 2 || channel.name.foldedKey().contains(folded)
            return matchesCategory && matchesText
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if catalog.channels.isEmpty {
                    Spacer()
                    empty
                    Spacer()
                } else {
                    CategoryChips(categories: catalog.liveCategories, selection: $categoryID)
                        .padding(.vertical, 8)
                    HStack {
                        Text(channels.count == 1 ? "1 channel" : "\(channels.count) channels")
                            .font(.caption)
                            .foregroundStyle(Theme.textTertiary)
                        Spacer()
                        Button {
                            showGuide = true
                        } label: {
                            Label("Guide", systemImage: "calendar")
                                .font(.subheadline.weight(.semibold))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 6)
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            ForEach(channels) { channel in
                                ChannelRow(channel: channel, guide: guide) {
                                    playback.play(LibraryActions.playable(channel: channel, guide: guide), in: channels)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)
                    }
                }
            }
            .lumenScreen()
            .navigationTitle("Live TV")
            .searchable(text: $filter, prompt: "Filter channels")
            .navigationDestination(isPresented: $showGuide) {
                GuideView(channels: Array(channels.prefix(80)), guide: guide) { channel in
                    playback.play(LibraryActions.playable(channel: channel, guide: guide), in: channels)
                }
            }
            .refreshable { await refresh() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add source", systemImage: "plus") { addSource() }
                }
            }
        }
    }

    private var empty: some View {
        EmptyState(
            title: sources.isEmpty ? "No live channels yet" : "Nothing in this library",
            message: sources.isEmpty
                ? "Add a playlist to see channels, what’s on now, and the guide."
                : "This source did not include live channels, or adult categories are hidden for this profile.",
            systemImage: "tv",
            actionTitle: sources.isEmpty ? "Add a source" : nil,
            action: sources.isEmpty ? { addSource() } : nil
        )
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

private struct ChannelRow: View {
    var channel: LiveChannel
    var guide: EPGIndex
    var play: () -> Void

    var body: some View {
        let slot = guide.nowNext(epgID: channel.epgChannelID, displayName: channel.name, at: .now)
        Button(action: play) {
            HStack(alignment: .top, spacing: 12) {
                Artwork(url: channel.logoURL, systemName: "tv", cornerRadius: 10)
                    .frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(channel.name)
                            .font(.body.weight(.semibold))
                            .lineLimit(1)
                        Spacer()
                        if let number = channel.number {
                            Text("\(number)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(Theme.textTertiary)
                        }
                    }
                    Text(slot.now?.title ?? "No programme data")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                    if let now = slot.now {
                        WatchBar(fraction: now.progress(at: .now), tint: Theme.live)
                        Text("\(now.remainingMinutes(at: .now))m left")
                            .font(.caption2)
                            .foregroundStyle(Theme.textTertiary)
                    }
                    if let next = slot.next {
                        Text("Next · \(next.title)")
                            .font(.caption)
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                    }
                }
            }
            .padding(12)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
