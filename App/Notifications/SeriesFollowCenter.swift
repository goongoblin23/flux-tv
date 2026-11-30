import Foundation
import IPTVCore
import SwiftData
import UserNotifications

@MainActor
enum SeriesFollowCenter {
    static func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        case .notDetermined:
            return (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        @unknown default:
            return false
        }
    }

    static func isFollowing(_ follows: [SeriesFollow], profileID: UUID, seriesID: String) -> Bool {
        follows.contains { $0.profileID == profileID && $0.seriesID == seriesID }
    }

    static func setFollowing(
        _ following: Bool,
        context: ModelContext,
        follows: [SeriesFollow],
        profileID: UUID,
        series: SeriesTitle,
        episodeIDs: [String]
    ) async {
        if following {
            _ = await requestAuthorization()
            if let existing = follows.first(where: { $0.profileID == profileID && $0.seriesID == series.id }) {
                existing.knownEpisodeIDs = episodeIDs
                existing.title = series.name
                existing.updatedAt = Date()
            } else {
                context.insert(
                    SeriesFollow(
                        profileID: profileID,
                        sourceID: series.sourceID,
                        seriesID: series.id,
                        title: series.name,
                        knownEpisodeIDs: episodeIDs
                    )
                )
            }
        } else if let existing = follows.first(where: { $0.profileID == profileID && $0.seriesID == series.id }) {
            context.delete(existing)
        }
        try? context.save()
    }

    static func sync(
        context: ModelContext,
        store: CatalogStore,
        sources: [MediaSourceRecord],
        userAgent: String
    ) async {
        let follows = (try? context.fetch(FetchDescriptor<SeriesFollow>())) ?? []
        guard !follows.isEmpty else { return }
        let disk = SnapshotStore.live()
        let requests = LibraryActions.requests(sources: sources, userAgent: userAgent, disk: disk)
        let catalog = store.merged(order: sources.map(\.uuid)).0
        for follow in follows {
            guard let series = catalog.series.first(where: { $0.id == follow.seriesID }) else { continue }
            var episodeIDs = catalog.seasonsBySeries[series.id]?.flatMap(\.episodes).map(\.id) ?? []
            if episodeIDs.isEmpty,
               let request = requests.first(where: { $0.id.uuidString == series.sourceID }),
               request.kind == .xtream,
               let serverURL = request.serverURL {
                if let detail = try? await SourcePipeline.seriesDetail(series: series, request: request) {
                    let seasons = XtreamCatalogAssembler.seasons(
                        sourceID: series.sourceID,
                        series: series,
                        detail: detail,
                        credentials: XtreamCredentials(
                            serverURL: serverURL,
                            username: request.username ?? "",
                            password: request.password ?? ""
                        )
                    )
                    if let sourceUUID = UUID(uuidString: series.sourceID) {
                        store.setSeasons(sourceID: sourceUUID, seriesID: series.id, seasons: seasons, series: nil)
                    }
                    episodeIDs = seasons.flatMap(\.episodes).map(\.id)
                }
            }
            let known = Set(follow.knownEpisodeIDs)
            if !known.isEmpty {
                let fresh = episodeIDs.filter { !known.contains($0) }
                if !fresh.isEmpty {
                    await notify(series: series.name, count: fresh.count)
                }
            }
            if follow.knownEpisodeIDs != episodeIDs && !episodeIDs.isEmpty {
                follow.knownEpisodeIDs = episodeIDs
                follow.updatedAt = Date()
            }
        }
        try? context.save()
    }

    private static func notify(series: String, count: Int) async {
        let granted = await requestAuthorization()
        guard granted else { return }
        let content = UNMutableNotificationContent()
        content.title = "New episode"
        content.body = count == 1 ? "\(series) has a new episode in your playlist." : "\(series) has \(count) new episodes in your playlist."
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(identifier: "series.\(series).\(UUID().uuidString)", content: content, trigger: trigger)
        try? await UNUserNotificationCenter.current().add(request)
    }
}
