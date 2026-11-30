import Foundation

struct SnapshotStore: Sendable {
    var root: URL

    static func live() -> SnapshotStore {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return SnapshotStore(root: base.appendingPathComponent("Lumen", isDirectory: true))
    }

    func prepare() throws {
        try FileManager.default.createDirectory(at: snapshotsDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: playlistsDirectory, withIntermediateDirectories: true)
    }

    func loadAll() throws -> [SourceSnapshot] {
        try prepare()
        let files = try FileManager.default.contentsOfDirectory(at: snapshotsDirectory, includingPropertiesForKeys: nil)
        let decoder = Self.decoder
        return files.compactMap { url in
            guard url.pathExtension == "json",
                  let data = try? Data(contentsOf: url),
                  let snapshot = try? decoder.decode(SourceSnapshot.self, from: data)
            else { return nil }
            return snapshot
        }
    }

    func save(_ snapshot: SourceSnapshot) throws {
        try prepare()
        let data = try Self.encoder.encode(snapshot)
        try data.write(to: snapshotURL(snapshot.sourceID), options: .atomic)
    }

    func delete(sourceID: UUID) {
        try? FileManager.default.removeItem(at: snapshotURL(sourceID))
        try? FileManager.default.removeItem(at: playlistURL(sourceID))
    }

    func writePlaylist(_ text: String, sourceID: UUID) throws -> URL {
        try prepare()
        let url = playlistURL(sourceID)
        try Data(text.utf8).write(to: url, options: .atomic)
        return url
    }

    func playlistURL(_ sourceID: UUID) -> URL {
        playlistsDirectory.appendingPathComponent("\(sourceID.uuidString).m3u")
    }

    private func snapshotURL(_ sourceID: UUID) -> URL {
        snapshotsDirectory.appendingPathComponent("\(sourceID.uuidString).json")
    }

    private var snapshotsDirectory: URL { root.appendingPathComponent("snapshots", isDirectory: true) }
    private var playlistsDirectory: URL { root.appendingPathComponent("playlists", isDirectory: true) }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }
}
