import Foundation
import IPTVCore
import Observation

struct SourceRefreshFailure: Error, Sendable {
    let message: String
}

@MainActor
@Observable
final class CatalogStore {
    private(set) var snapshots: [SourceSnapshot] = []
    private(set) var isRefreshing = false
    private(set) var statusLine: String?
    var lastError: String?
    private(set) var generation = 0

    private let disk: SnapshotStore
    private var cachedGeneration = -1
    private var cachedOrder: [UUID] = []
    private var cachedCatalog: MediaCatalog = .empty
    private var cachedGuide = EPGIndex(programmes: [])

    init(disk: SnapshotStore = .live()) {
        self.disk = disk
    }

    func bootstrap() {
        snapshots = (try? disk.loadAll()) ?? []
        generation += 1
    }

    func merged(order: [UUID]) -> (MediaCatalog, EPGIndex) {
        if cachedGeneration == generation, cachedOrder == order {
            return (cachedCatalog, cachedGuide)
        }
        let byID = Dictionary(snapshots.map { ($0.sourceID, $0) }, uniquingKeysWith: { first, _ in first })
        var ordered: [SourceSnapshot] = order.compactMap { byID[$0] }
        let extras = snapshots.filter { !order.contains($0.sourceID) }
        ordered.append(contentsOf: extras)
        cachedCatalog = MediaCatalog.merge(ordered.map(\.catalog))
        cachedGuide = EPGIndex(
            channels: ordered.flatMap(\.xmltvChannels),
            programmes: ordered.flatMap(\.programmes)
        )
        cachedOrder = order
        cachedGeneration = generation
        return (cachedCatalog, cachedGuide)
    }

    func refresh(_ requests: [SourceRequest]) async -> [UUID: Result<SourceRefreshInfo, SourceRefreshFailure>] {
        isRefreshing = true
        statusLine = requests.isEmpty ? nil : "Updating sources"
        var results: [UUID: Result<SourceRefreshInfo, SourceRefreshFailure>] = [:]
        for request in requests {
            statusLine = "Updating \(request.name)"
            do {
                let (snapshot, info) = try await SourcePipeline.refresh(request)
                upsert(snapshot)
                results[request.id] = .success(info)
            } catch {
                results[request.id] = .failure(SourceRefreshFailure(message: error.localizedDescription))
                lastError = "\(request.name): \(error.localizedDescription)"
            }
        }
        isRefreshing = false
        statusLine = nil
        return results
    }

    func remove(sourceID: UUID) {
        snapshots.removeAll { $0.sourceID == sourceID }
        disk.delete(sourceID: sourceID)
        generation += 1
    }

    func setSeasons(sourceID: UUID, seriesID: String, seasons: [Season], series: SeriesTitle?) {
        guard let index = snapshots.firstIndex(where: { $0.sourceID == sourceID }) else { return }
        snapshots[index].catalog.setSeasons(seasons, for: seriesID)
        if let series, let seriesIndex = snapshots[index].catalog.series.firstIndex(where: { $0.id == series.id }) {
            snapshots[index].catalog.series[seriesIndex] = series
        }
        generation += 1
        persist(snapshots[index])
    }

    func upsertMovie(sourceID: UUID, movie: MovieTitle) {
        guard let index = snapshots.firstIndex(where: { $0.sourceID == sourceID }) else { return }
        snapshots[index].catalog.upsertMovie(movie)
        generation += 1
        persist(snapshots[index])
    }

    private func upsert(_ snapshot: SourceSnapshot) {
        if let index = snapshots.firstIndex(where: { $0.sourceID == snapshot.sourceID }) {
            let previousSeasons = snapshots[index].catalog.seasonsBySeries
            var merged = snapshot
            for (key, seasons) in previousSeasons where merged.catalog.seasonsBySeries[key] == nil || merged.catalog.seasonsBySeries[key]?.isEmpty == true {
                merged.catalog.seasonsBySeries[key] = seasons
            }
            snapshots[index] = merged
            persist(merged)
        } else {
            snapshots.append(snapshot)
            persist(snapshot)
        }
        generation += 1
    }

    private func persist(_ snapshot: SourceSnapshot) {
        let disk = self.disk
        Task.detached {
            try? disk.save(snapshot)
        }
    }
}

@MainActor
@Observable
final class TabRouter {
    var tab: AppTab = .home
    var pendingSeriesID: String?
    var pendingMovieID: String?
}

@MainActor
@Observable
final class PlaybackRouter {
    var current: PlayableItem?
    var channels: [LiveChannel] = []

    func play(_ item: PlayableItem, in channels: [LiveChannel] = []) {
        self.channels = channels
        current = item
    }

    func dismiss() {
        current = nil
        channels = []
    }
}
