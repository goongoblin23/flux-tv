import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct XtreamClient: Sendable {
    public var credentials: XtreamCredentials
    public var transport: any HTTPTransport
    public var userAgent: String
    public var builder: XtreamURLBuilder

    public init(
        credentials: XtreamCredentials,
        transport: any HTTPTransport = URLSessionTransport(),
        userAgent: String = "Lumen/1.0"
    ) {
        self.credentials = credentials
        self.transport = transport
        self.userAgent = userAgent
        self.builder = XtreamURLBuilder(credentials: credentials)
    }

    public func authenticate() async throws -> XtreamAccount {
        let json = try await load(action: nil)
        guard let account = XtreamDecoding.account(json) else { throw XtreamError.badPayload }
        guard account.isAuthorized else { throw XtreamError.unauthorized(message: account.message) }
        return account
    }

    public func liveCategories() async throws -> [XtreamCategory] {
        try await categories(action: "get_live_categories")
    }

    public func vodCategories() async throws -> [XtreamCategory] {
        try await categories(action: "get_vod_categories")
    }

    public func seriesCategories() async throws -> [XtreamCategory] {
        try await categories(action: "get_series_categories")
    }

    public func liveStreams(categoryID: String? = nil) async throws -> [XtreamLiveStream] {
        XtreamDecoding.liveStreams(try await load(action: "get_live_streams", query: categoryQuery(categoryID)))
    }

    public func vodStreams(categoryID: String? = nil) async throws -> [XtreamVODStream] {
        XtreamDecoding.vodStreams(try await load(action: "get_vod_streams", query: categoryQuery(categoryID)))
    }

    public func series(categoryID: String? = nil) async throws -> [XtreamSeriesSummary] {
        XtreamDecoding.series(try await load(action: "get_series", query: categoryQuery(categoryID)))
    }

    public func vodInfo(id: String) async throws -> XtreamVODInfo {
        let json = try await load(action: "get_vod_info", query: ["vod_id": id])
        guard let info = XtreamDecoding.vodInfo(json) else { throw XtreamError.badPayload }
        return info
    }

    public func seriesInfo(id: String) async throws -> XtreamSeriesDetail {
        let json = try await load(action: "get_series_info", query: ["series_id": id])
        guard let detail = XtreamDecoding.seriesDetail(json) else { throw XtreamError.badPayload }
        return detail
    }

    public func shortEPG(streamID: String, limit: Int = 8) async throws -> [Programme] {
        let json = try await load(action: "get_short_epg", query: ["stream_id": streamID, "limit": String(max(1, limit))])
        return XtreamDecoding.programmes(json, fallbackChannelID: streamID)
    }

    public func xmltvData() async throws -> Data {
        guard let url = builder.xmltv() else { throw XtreamError.invalidServerURL }
        var request = URLRequest(url: url)
        request.timeoutInterval = 60
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let (data, response) = try await transport.data(for: request)
        guard (200...299).contains(response.statusCode) else { throw XtreamError.httpStatus(response.statusCode) }
        return data
    }

    private func categories(action: String) async throws -> [XtreamCategory] {
        XtreamDecoding.categories(try await load(action: action))
    }

    private func categoryQuery(_ categoryID: String?) -> [String: String] {
        guard let categoryID, !categoryID.isEmpty else { return [:] }
        return ["category_id": categoryID]
    }

    private func load(action: String?, query: [String: String] = [:]) async throws -> JSONValue {
        guard let url = builder.playerAPI(action: action, query: query) else { throw XtreamError.invalidServerURL }
        var request = URLRequest(url: url)
        request.timeoutInterval = 45
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let (data, response) = try await transport.data(for: request)
        guard (200...299).contains(response.statusCode) else { throw XtreamError.httpStatus(response.statusCode) }
        guard !data.isEmpty else { throw XtreamError.badPayload }
        do {
            return try JSONValue.parse(data)
        } catch let error as XtreamError {
            throw error
        } catch {
            throw XtreamError.badPayload
        }
    }
}
