import XCTest
@testable import IPTVCore

final class M3UParserTests: XCTestCase {
    private let parser = M3UParser()

    func testHeaderAttributesQuotedCommasAndTitleCommas() {
        let text = """
        \u{FEFF}#EXTM3U url-tvg="http://epg.example/a.xml" x-tvg-url="http://epg.example/b.xml, http://epg.example/c.xml"
        #EXTINF:-1 tvg-id="nw" group-title="News, World" tvg-logo="http://img.example/nw.png" tvg-chno="4",World News
        http://cdn.example/news.ts
        #EXTINF:-1,Hello, world
        http://cdn.example/hello.ts

        """
        let playlist = parser.parse(text)
        XCTAssertEqual(playlist.epgURLs.map(\.absoluteString), [
            "http://epg.example/a.xml",
            "http://epg.example/b.xml",
            "http://epg.example/c.xml",
        ])
        XCTAssertEqual(playlist.items.count, 2)
        let first = playlist.items[0]
        XCTAssertEqual(first.name, "World News")
        XCTAssertEqual(first.group, "News, World")
        XCTAssertEqual(first.tvgID, "nw")
        XCTAssertEqual(first.channelNumber, 4)
        XCTAssertEqual(first.logoURL?.absoluteString, "http://img.example/nw.png")
        XCTAssertEqual(first.kind, .live)
        XCTAssertEqual(playlist.items[1].name, "Hello, world")
    }

    func testCRLFEXTGRPAndSkippedOptionLines() throws {
        let text = "#EXTM3U\r\n#EXTGRP:Sports\r\n#EXTINF:-1,ESPN\r\n#EXTVLCOPT:http-user-agent=Lumen\r\nhttp://cdn.example/espn.ts\r\n"
        let playlist = parser.parse(text)
        XCTAssertEqual(playlist.items.count, 1)
        XCTAssertEqual(playlist.items[0].group, "Sports")
        XCTAssertEqual(playlist.items[0].name, "ESPN")
        XCTAssertEqual(playlist.items[0].kind, .live)
    }

    func testClassifiesMoviesSeriesAndLiveFromXtreamStyleURLs() {
        let text = """
        #EXTM3U
        #EXTINF:-1 group-title="UK",BBC One
        http://cdn.example/live/user/pass/1.ts
        #EXTINF:-1 group-title="Movies",The Matrix (1999)
        http://cdn.example/movie/user/pass/12.mp4
        #EXTINF:-1 group-title="Series",Friends S01E01 - The Pilot
        http://cdn.example/series/user/pass/10.mp4
        #EXTINF:-1 group-title="Series",Friends S01E02 - The Fire
        http://cdn.example/series/user/pass/11.mp4
        #EXTINF:90,Clip
        http://cdn.example/clip.mp4
        """
        let playlist = parser.parse(text)
        let catalog = CatalogBuilder.catalog(from: playlist, sourceID: "src", now: Date(timeIntervalSince1970: 10))

        XCTAssertEqual(catalog.channels.map(\.name), ["BBC One"])
        XCTAssertEqual(catalog.channels[0].categoryName, "UK")
        XCTAssertEqual(catalog.channels[0].epgChannelID, nil)

        XCTAssertEqual(catalog.movies.map(\.name), ["The Matrix (1999)", "Clip"])
        XCTAssertEqual(catalog.movies[0].year, "1999")

        XCTAssertEqual(catalog.series.map(\.name), ["Friends"])
        let seasons = catalog.seasonsBySeries[catalog.series[0].id] ?? []
        XCTAssertEqual(seasons.count, 1)
        XCTAssertEqual(seasons[0].episodes.map(\.episodeNumber), [1, 2])
        XCTAssertEqual(seasons[0].episodes[0].seasonNumber, 1)
    }

    func testDottedEpisodeNamesAndAdultCategories() {
        let text = """
        #EXTM3U
        #EXTINF:-1 group-title="Shows",Show.Name.S02E03.720p
        http://cdn.example/show.mkv
        #EXTINF:-1 group-title="Adult | 18+",Late
        http://cdn.example/late.ts
        #EXTINF:-1 group-title="Entertainment",Adult Swim
        http://cdn.example/swim.ts
        #EXTINF:-1 group-title="Adult",Quiet
        http://cdn.example/quiet.ts
        """
        let catalog = CatalogBuilder.catalog(from: parser.parse(text), sourceID: "src")
        XCTAssertEqual(catalog.series.map(\.name), ["Show Name"])
        let episodes = catalog.seasonsBySeries[catalog.series[0].id]?.flatMap(\.episodes) ?? []
        XCTAssertEqual(episodes.first?.seasonNumber, 2)
        XCTAssertEqual(episodes.first?.episodeNumber, 3)

        let adultNames = catalog.channels.filter(\.isAdult).map(\.name).sorted()
        XCTAssertEqual(adultNames, ["Late", "Quiet"])
        XCTAssertEqual(catalog.channels.first { $0.name == "Adult Swim" }?.isAdult, false)

        let hidden = catalog.filtered(includeAdult: false)
        XCTAssertEqual(hidden.channels.map(\.name), ["Adult Swim"])
        XCTAssertFalse(hidden.liveCategories.contains { $0.name == "Adult" })
    }

    func testRelativeURLAndEmptyPlaylist() {
        let playlist = parser.parse("#EXTINF:-1,Local\nchannel.ts\n", playlistURL: URL(string: "http://cdn.example/lists/home.m3u"))
        XCTAssertEqual(playlist.items.first?.url.absoluteString, "http://cdn.example/lists/channel.ts")
        XCTAssertTrue(parser.parse("#EXTM3U\n").items.isEmpty)
    }

    func testAttributeKeyCaseAndOneByTwoEpisodePattern() {
        let text = """
        #EXTM3U
        #EXTINF:-1 TVG-ID="BBC1" GROUP-TITLE="UK",BBC
        http://cdn.example/bbc.ts
        #EXTINF:-1,Office 2x05
        http://cdn.example/office.mkv
        """
        let playlist = parser.parse(text)
        XCTAssertEqual(playlist.items[0].tvgID, "BBC1")
        XCTAssertEqual(playlist.items[0].group, "UK")
        guard case .episode(let name, let season, let episode) = playlist.items[1].kind else {
            return XCTFail("expected episode, got \(playlist.items[1].kind)")
        }
        XCTAssertEqual(name, "Office")
        XCTAssertEqual(season, 2)
        XCTAssertEqual(episode, 5)
    }
}
