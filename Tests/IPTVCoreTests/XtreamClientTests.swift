import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import IPTVCore

final class XtreamClientTests: XCTestCase {
    func testNormalizeServerAndPercentEncodesCredentials() throws {
        let normalized = try XCTUnwrap(XtreamURLBuilder.normalizeServer("example.com:8080/iptv/player_api.php?username=old"))
        XCTAssertEqual(normalized.absoluteString, "http://example.com:8080/iptv")

        let builder = XtreamURLBuilder(
            serverURL: normalized,
            username: "user.name",
            password: "p@ss/word"
        )
        let api = try XCTUnwrap(builder.playerAPI(action: "get_live_categories"))
        let items = URLComponents(url: api, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(items.first { $0.name == "username" }?.value, "user.name")
        XCTAssertEqual(items.first { $0.name == "password" }?.value, "p@ss/word")
        XCTAssertEqual(items.first { $0.name == "action" }?.value, "get_live_categories")
        XCTAssertTrue(api.path.hasSuffix("/player_api.php"))

        let live = try XCTUnwrap(builder.live(streamID: "15", format: .hls))
        XCTAssertTrue(live.absoluteString.contains("/iptv/live/"))
        XCTAssertTrue(live.absoluteString.contains("p%40ss%2Fword"))
        XCTAssertTrue(live.absoluteString.hasSuffix("/15.m3u8"))
        XCTAssertFalse(live.absoluteString.contains("p@ss/word"))
    }

    func testAuthenticateCategoriesAndMixedIdentifiers() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(status: 200, body: """
        {"user_info":{"username":"ada","auth":"1","status":"Active","message":"Welcome","exp_date":"1796061600","is_trial":"0","max_connections":"2"}}
        """)
        transport.enqueue(status: 200, body: """
        [{"category_id":1,"category_name":"UK","parent_id":0},{"category_id":"9","category_name":"Adult","parent_id":0}]
        """)
        transport.enqueue(status: 200, body: """
        [{"num":3,"name":"BBC One","stream_id":42,"stream_icon":"http://img.example/bbc.png","epg_channel_id":"bbc1.uk","category_id":"1","direct_source":""},
         {"num":4,"name":"Direct","stream_id":"43","category_id":1,"direct_source":"https://cdn.example/direct.m3u8"}]
        """)
        let client = try makeClient(transport)
        let account = try await client.authenticate()
        XCTAssertTrue(account.isAuthorized)
        XCTAssertEqual(account.username, "ada")
        XCTAssertEqual(account.maxConnections, 2)
        XCTAssertEqual(account.expiration, Date(timeIntervalSince1970: 1_796_061_600))

        let categories = try await client.liveCategories()
        XCTAssertEqual(categories.map(\.id), ["1", "9"])
        let streams = try await client.liveStreams()
        XCTAssertEqual(streams.map(\.streamID), ["42", "43"])
        XCTAssertEqual(streams[0].epgChannelID, "bbc1.uk")
        XCTAssertNil(streams[0].directSource)
        XCTAssertEqual(streams[1].directSource?.absoluteString, "https://cdn.example/direct.m3u8")

        let catalog = XtreamCatalogAssembler.assemble(
            sourceID: "src",
            credentials: client.credentials,
            liveCategories: categories,
            liveStreams: streams,
            vodCategories: [],
            vodStreams: [],
            seriesCategories: [],
            series: [],
            output: .hls
        )
        XCTAssertEqual(catalog.channels.count, 2)
        XCTAssertTrue(catalog.channels[0].streamURL.absoluteString.hasSuffix("/42.m3u8"))
        XCTAssertEqual(catalog.channels[0].categoryName, "UK")
        XCTAssertEqual(catalog.channels[0].nativeStreamID, "42")
        XCTAssertEqual(catalog.channels[1].streamURL.absoluteString, "https://cdn.example/direct.m3u8")
        XCTAssertFalse(catalog.channels[0].isAdult)
    }

    func testUnauthorizedHTTPAndMalformedPayload() async throws {
        let unauthorized = ScriptedTransport()
        unauthorized.enqueue(status: 200, body: #"{"user_info":{"auth":0,"status":"Disabled","message":"Invalid"}}"#)
        do {
            _ = try await makeClient(unauthorized).authenticate()
            XCTFail("expected unauthorized")
        } catch let error as XtreamError {
            guard case .unauthorized(let message) = error else {
                return XCTFail("unexpected \(error)")
            }
            XCTAssertEqual(message, "Invalid")
        }

        let http = ScriptedTransport()
        http.enqueue(status: 500, body: "nope")
        do {
            _ = try await makeClient(http).liveCategories()
            XCTFail("expected http")
        } catch let error as XtreamError {
            XCTAssertEqual(error, .httpStatus(500))
        }

        let bad = ScriptedTransport()
        bad.enqueue(status: 200, body: "{")
        do {
            _ = try await makeClient(bad).vodStreams()
            XCTFail("expected payload")
        } catch let error as XtreamError {
            XCTAssertEqual(error, .badPayload)
        }
    }

    func testVODSeriesAndShortEPG() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(status: 200, body: #"[{"category_id":"2","category_name":"Action"}]"#)
        transport.enqueue(status: 200, body: """
        [{"name":"The Matrix","stream_id":12,"stream_icon":"http://img.example/matrix.jpg","category_id":"2","container_extension":"mkv","rating":"8.7"}]
        """)
        transport.enqueue(status: 200, body: """
        {"info":{"plot":"A plot","movie_image":"http://img.example/matrix.jpg","genre":"Action","releasedate":"1999-03-31","duration":"02:16:00","rating":"8.7","cast":"Keanu","director":"Wachowskis"},"movie_data":{"stream_id":12,"name":"The Matrix","container_extension":"mkv"}}
        """)
        transport.enqueue(status: 200, body: #"[{"category_id":"3","category_name":"Drama"}]"#)
        transport.enqueue(status: 200, body: """
        [{"name":"The Show","series_id":7,"cover":"http://img.example/show.jpg","plot":"Weekly","category_id":"3","rating":"9","genre":"Drama","releaseDate":"2019-01-01"}]
        """)
        transport.enqueue(status: 200, body: """
        {"info":{"name":"The Show","plot":"Weekly","cover":"http://img.example/show.jpg"},"episodes":{"1":[{"id":"10","episode_num":1,"title":"Pilot","container_extension":"mkv","season":1,"info":{"plot":"Starts","duration_secs":3600,"movie_image":"http://img.example/e.jpg"}}],"2":[{"id":11,"episode_num":"2","title":"Next","container_extension":"mp4","season":2}]}}
        """)
        transport.enqueue(status: 200, body: """
        {"epg_listings":[{"id":"1","title":"TmV3cw==","description":"V2VhdGhlcg==","start":"2026-11-30 18:00:00","end":"2026-11-30 19:00:00","start_timestamp":"1796061600","stop_timestamp":"1796065200","channel_id":"bbc1.uk"}]}
        """)

        let client = try makeClient(transport)
        let vodCategories = try await client.vodCategories()
        let movies = try await client.vodStreams()
        let info = try await client.vodInfo(id: "12")
        XCTAssertEqual(info.plot, "A plot")
        XCTAssertEqual(info.year, "1999")
        XCTAssertEqual(info.containerExtension, "mkv")
        XCTAssertEqual(info.director, "Wachowskis")

        let seriesCategories = try await client.seriesCategories()
        let shows = try await client.series()
        let detail = try await client.seriesInfo(id: "7")
        XCTAssertEqual(detail.episodes.map(\.id), ["10", "11"])
        XCTAssertEqual(detail.episodes[0].durationSeconds, 3600)
        XCTAssertEqual(detail.episodes[1].season, 2)
        XCTAssertEqual(detail.episodes[1].episode, 2)

        let guide = try await client.shortEPG(streamID: "42", limit: 4)
        XCTAssertEqual(guide.count, 1)
        XCTAssertEqual(guide[0].title, "News")
        XCTAssertEqual(guide[0].summary, "Weather")
        XCTAssertEqual(guide[0].channelID, "bbc1.uk")
        XCTAssertEqual(guide[0].start, Date(timeIntervalSince1970: 1_796_061_600))

        let catalog = XtreamCatalogAssembler.assemble(
            sourceID: "src",
            credentials: client.credentials,
            liveCategories: [],
            liveStreams: [],
            vodCategories: vodCategories,
            vodStreams: movies,
            seriesCategories: seriesCategories,
            series: shows,
            output: .mpegTS
        )
        XCTAssertEqual(catalog.movies.count, 1)
        XCTAssertTrue(catalog.movies[0].streamURL?.absoluteString.hasSuffix("/12.mkv") == true)
        XCTAssertEqual(catalog.movies[0].categoryName, "Action")
        XCTAssertEqual(catalog.series.map(\.name), ["The Show"])
        XCTAssertEqual(catalog.series[0].nativeID, "7")

        let seasons = XtreamCatalogAssembler.seasons(
            sourceID: "src",
            series: catalog.series[0],
            detail: detail,
            credentials: client.credentials
        )
        XCTAssertEqual(seasons.map(\.number), [1, 2])
        XCTAssertEqual(seasons[0].episodes[0].name, "Pilot")
        XCTAssertTrue(seasons[0].episodes[0].streamURL.absoluteString.hasSuffix("/10.mkv"))
        XCTAssertTrue(seasons[1].episodes[0].streamURL.absoluteString.hasSuffix("/11.mp4"))

        let request = try XCTUnwrap(transport.requests.last)
        XCTAssertEqual(URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "limit" }?.value, "4")
    }

    func testAdultCategoryFromXtreamAndSearch() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(status: 200, body: #"[{"category_id":"9","category_name":"XXX"}]"#)
        transport.enqueue(status: 200, body: #"[{"name":"Channel","stream_id":1,"category_id":"9"}]"#)
        let client = try makeClient(transport)
        let categories = try await client.liveCategories()
        let streams = try await client.liveStreams()
        let catalog = XtreamCatalogAssembler.assemble(
            sourceID: "src",
            credentials: client.credentials,
            liveCategories: categories,
            liveStreams: streams,
            vodCategories: [],
            vodStreams: [],
            seriesCategories: [],
            series: [],
            output: .hls
        )
        XCTAssertTrue(catalog.channels[0].isAdult)
        XCTAssertTrue(catalog.filtered(includeAdult: false).channels.isEmpty)

        var visible = catalog
        visible.channels[0].isAdult = false
        visible.channels[0].name = "Café News"
        visible.liveCategories[0].isAdult = false
        visible.liveCategories[0].name = "News"
        let found = CatalogQuery.search(catalog: visible, query: "cafe", includeAdult: false)
        XCTAssertEqual(found.channels.map(\.name), ["Café News"])
        XCTAssertTrue(CatalogQuery.search(catalog: visible, query: "c", includeAdult: true).isEmpty)
    }

    private func makeClient(_ transport: ScriptedTransport) throws -> XtreamClient {
        let server = try XCTUnwrap(XtreamURLBuilder.normalizeServer("http://example.com:8080"))
        return XtreamClient(
            credentials: XtreamCredentials(serverURL: server, username: "user.name", password: "p@ss/word"),
            transport: transport
        )
    }
}

final class ScriptedTransport: HTTPTransport, @unchecked Sendable {
    private var handlers: [(Int, Data)] = []
    private(set) var requests: [URLRequest] = []

    func enqueue(status: Int, body: String) {
        handlers.append((status, Data(body.utf8)))
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        guard !handlers.isEmpty else { throw XtreamError.badPayload }
        let next = handlers.removeFirst()
        guard let url = request.url, let response = HTTPURLResponse(url: url, statusCode: next.0, httpVersion: nil, headerFields: nil) else {
            throw XtreamError.badPayload
        }
        return (next.1, response)
    }
}
