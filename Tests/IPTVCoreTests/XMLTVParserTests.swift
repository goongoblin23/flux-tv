import XCTest
@testable import IPTVCore

final class XMLTVParserTests: XCTestCase {
    private let parser = XMLTVParser()

    func testParsesChannelsProgrammesEntitiesAndTimezone() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE tv SYSTEM "xmltv.dtd">
        <!-- a comment that mentions <programme channel="nope"> -->
        <tv>
          <channel id="bbc1.uk">
            <display-name>BBC One</display-name>
            <display-name>BBC 1</display-name>
            <icon src="https://example.com/bbc.png"/>
          </channel>
          <programme start="20261130180000 +0000" stop="20261130190000 +0000" channel="bbc1.uk">
            <title lang="fr">Journal</title>
            <title lang="en">Evening News</title>
            <sub-title>Main bulletin</sub-title>
            <desc>The day's stories &amp; weather.</desc>
            <category>News</category>
          </programme>
          <programme start="20261130180000 +0100" stop="20261130190000 +0100" channel="other">
            <title><![CDATA[Use <b>bold</b> & such]]></title>
          </programme>
          <programme start="not-a-date" stop="20261130190000 +0000" channel="bbc1.uk">
            <title>Dropped</title>
          </programme>
        </tv>
        """
        let guide = try parser.parse(Data(xml.utf8))
        XCTAssertEqual(guide.channels.count, 1)
        XCTAssertEqual(guide.channels[0].names, ["BBC One", "BBC 1"])
        XCTAssertEqual(guide.channels[0].iconURL?.absoluteString, "https://example.com/bbc.png")
        XCTAssertEqual(guide.programmes.count, 2)

        let news = try XCTUnwrap(guide.programmes.first { $0.channelID == "bbc1.uk" })
        XCTAssertEqual(news.title, "Evening News")
        XCTAssertEqual(news.subtitle, "Main bulletin")
        XCTAssertEqual(news.summary, "The day's stories & weather.")
        XCTAssertEqual(news.category, "News")

        let utc = try XCTUnwrap(XMLTVDateParser.parse("20261130180000 +0000"))
        let plusOne = try XCTUnwrap(XMLTVDateParser.parse("20261130180000 +0100"))
        XCTAssertEqual(news.start, utc)
        XCTAssertEqual(plusOne.timeIntervalSince(utc), -3600, accuracy: 0.1)
        XCTAssertEqual(guide.programmes[1].title, "Use <b>bold</b> & such")
        XCTAssertEqual(guide.programmes[1].start, plusOne)
    }

    func testDoctypeInternalSubsetAndEmptyGuide() throws {
        let xml = """
        <!DOCTYPE tv [
        <!ELEMENT tv ANY>
        ]>
        <tv></tv>
        """
        let guide = try parser.parse(xml)
        XCTAssertTrue(guide.channels.isEmpty)
        XCTAssertTrue(guide.programmes.isEmpty)
    }

    func testRejectsPlainTextAndGzip() {
        XCTAssertThrowsError(try parser.parse(Data("hello".utf8))) { error in
            XCTAssertEqual(error as? XMLTVError, .malformed)
        }
        var gzip = Data([0x1f, 0x8b, 0x08])
        gzip.append(contentsOf: [0, 0, 0, 0, 0])
        XCTAssertThrowsError(try parser.parse(gzip)) { error in
            XCTAssertEqual(error as? XMLTVError, .compressed)
        }
    }

    func testNowNextBoundariesAliasesAndWindow() throws {
        let xml = """
        <tv>
          <channel id="id1">
            <display-name>BBC One</display-name>
          </channel>
          <programme start="20261130180000 +0000" stop="20261130190000 +0000" channel="id1">
            <title>Six</title>
          </programme>
          <programme start="20261130190000 +0000" stop="20261130200000 +0000" channel="id1">
            <title>Seven</title>
          </programme>
          <programme start="20261130180000 +0000" stop="20261130183000 +0000" channel="other">
            <title>Elsewhere</title>
          </programme>
        </tv>
        """
        let guide = try parser.parse(xml)
        let index = EPGIndex(channels: guide.channels, programmes: guide.programmes)
        let six = try XCTUnwrap(XMLTVDateParser.parse("20261130180000 +0000"))
        let seven = try XCTUnwrap(XMLTVDateParser.parse("20261130190000 +0000"))
        let during = six.addingTimeInterval(59 * 60)

        let mid = index.nowNext(epgID: "ID1", displayName: "ignored", at: during)
        XCTAssertEqual(mid.now?.title, "Six")
        XCTAssertEqual(mid.next?.title, "Seven")
        XCTAssertEqual(mid.now?.progress(at: during) ?? 0, 59.0 / 60.0, accuracy: 0.01)

        let boundary = index.nowNext(epgID: "id1", displayName: "BBC One", at: seven)
        XCTAssertEqual(boundary.now?.title, "Seven")
        XCTAssertNil(boundary.next)

        let early = index.nowNext(epgID: nil, displayName: "bbc one", at: six.addingTimeInterval(-60))
        XCTAssertNil(early.now)
        XCTAssertEqual(early.next?.title, "Six")

        let window = index.programmes(
            epgID: "id1",
            displayName: "",
            from: six,
            to: seven.addingTimeInterval(60)
        )
        XCTAssertEqual(window.map(\.title), ["Six", "Seven"])
        let other = index.nowNext(epgID: "other", displayName: "", at: six)
        XCTAssertEqual(other.now?.title, "Elsewhere")
    }
}
