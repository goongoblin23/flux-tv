import Foundation
import IPTVCore

enum SourceError: LocalizedError {
    case missingPlaylist
    case emptyPlaylist
    case unreadable
    case http(Int)
    case message(String)

    var errorDescription: String? {
        switch self {
        case .missingPlaylist:
            return "That source has no playlist address."
        case .emptyPlaylist:
            return "The playlist did not contain any channels or titles."
        case .unreadable:
            return "The playlist could not be read."
        case .http(let code):
            return "The playlist server returned HTTP \(code)."
        case .message(let message):
            return message
        }
    }
}

enum SourcePipeline {
    static func refresh(_ request: SourceRequest) async throws -> (SourceSnapshot, SourceRefreshInfo) {
        switch request.kind {
        case .m3uURL, .m3uFile:
            return try await refreshM3U(request)
        case .xtream:
            return try await refreshXtream(request)
        }
    }

    static func movieInfo(movie: MovieTitle, request: SourceRequest) async throws -> XtreamVODInfo {
        let client = try xtreamClient(request)
        guard let nativeID = movie.nativeID else { throw SourceError.message("This movie has no provider id.") }
        return try await client.vodInfo(id: nativeID)
    }

    static func seriesDetail(series: SeriesTitle, request: SourceRequest) async throws -> XtreamSeriesDetail {
        let client = try xtreamClient(request)
        guard let nativeID = series.nativeID else { throw SourceError.message("This series has no provider id.") }
        return try await client.seriesInfo(id: nativeID)
    }

    static func shortEPG(streamID: String, request: SourceRequest) async throws -> [Programme] {
        let client = try xtreamClient(request)
        return try await client.shortEPG(streamID: streamID, limit: 6)
    }

    private static func refreshM3U(_ request: SourceRequest) async throws -> (SourceSnapshot, SourceRefreshInfo) {
        let text = try await loadPlaylist(request)
        let base = request.playlistURL
        let playlist = M3UParser().parse(text, playlistURL: base)
        guard !playlist.items.isEmpty else { throw SourceError.emptyPlaylist }
        let catalog = CatalogBuilder.catalog(from: playlist, sourceID: request.id.uuidString)
        var guide = XMLTVGuide.empty
        var urls: [URL] = []
        if let explicit = request.epgURL { urls.append(explicit) }
        for url in playlist.epgURLs where !urls.contains(url) {
            urls.append(url)
        }
        for url in urls {
            if let parsed = try? await downloadGuide(url, userAgent: request.userAgent) {
                guide = parsed
                break
            }
        }
        let snapshot = SourceSnapshot(
            sourceID: request.id,
            catalog: catalog,
            programmes: guide.programmes,
            xmltvChannels: guide.channels,
            fetchedAt: Date()
        )
        return (snapshot, SourceRefreshInfo(status: nil, expiration: nil))
    }

    private static func refreshXtream(_ request: SourceRequest) async throws -> (SourceSnapshot, SourceRefreshInfo) {
        let client = try xtreamClient(request)
        let account = try await client.authenticate()
        async let liveCategories = client.liveCategories()
        async let liveStreams = client.liveStreams()
        async let vodCategories = client.vodCategories()
        async let vodStreams = client.vodStreams()
        async let seriesCategories = client.seriesCategories()
        async let series = client.series()
        let catalog = try await XtreamCatalogAssembler.assemble(
            sourceID: request.id.uuidString,
            credentials: client.credentials,
            liveCategories: liveCategories,
            liveStreams: liveStreams,
            vodCategories: vodCategories,
            vodStreams: vodStreams,
            seriesCategories: seriesCategories,
            series: series,
            output: request.preferHLS ? .hls : .mpegTS
        )
        let guide = (try? await downloadGuide(client: client)) ?? .empty
        let snapshot = SourceSnapshot(
            sourceID: request.id,
            catalog: catalog,
            programmes: guide.programmes,
            xmltvChannels: guide.channels,
            fetchedAt: Date()
        )
        return (snapshot, SourceRefreshInfo(status: account.status, expiration: account.expiration))
    }

    private static func xtreamClient(_ request: SourceRequest) throws -> XtreamClient {
        guard let serverURL = request.serverURL, let username = request.username, let password = request.password else {
            throw XtreamError.invalidServerURL
        }
        guard let normalized = XtreamURLBuilder.normalizeServer(serverURL.absoluteString) else {
            throw XtreamError.invalidServerURL
        }
        let credentials = XtreamCredentials(serverURL: normalized, username: username, password: password)
        return XtreamClient(credentials: credentials, userAgent: request.userAgent)
    }

    private static func loadPlaylist(_ request: SourceRequest) async throws -> String {
        switch request.kind {
        case .m3uFile:
            guard let path = request.filePath else { throw SourceError.missingPlaylist }
            let url = URL(fileURLWithPath: path)
            if let text = try? String(contentsOf: url, encoding: .utf8) { return text }
            if let text = try? String(contentsOf: url, encoding: .isoLatin1) { return text }
            throw SourceError.unreadable
        case .m3uURL:
            guard let url = request.playlistURL else { throw SourceError.missingPlaylist }
            let data = try await fetch(url, userAgent: request.userAgent, timeout: 60)
            if let text = String(data: data, encoding: .utf8) { return text }
            if let text = String(data: data, encoding: .isoLatin1) { return text }
            throw SourceError.unreadable
        case .xtream:
            throw SourceError.missingPlaylist
        }
    }

    private static func downloadGuide(_ url: URL, userAgent: String) async throws -> XMLTVGuide {
        let data = try await fetch(url, userAgent: userAgent, timeout: 60)
        return try XMLTVParser().parse(data)
    }

    private static func downloadGuide(client: XtreamClient) async throws -> XMLTVGuide {
        let data = try await client.xmltvData()
        return try XMLTVParser().parse(data)
    }

    private static func fetch(_ url: URL, userAgent: String, timeout: TimeInterval) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw SourceError.http(http.statusCode)
        }
        return data
    }
}
