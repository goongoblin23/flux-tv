import XCTest
@testable import IPTVCore

final class PlaybackStrategyTests: XCTestCase {
    func testSelectsAVPlayerOrVLCFromExtensionAndMIME() throws {
        let hls = try XCTUnwrap(URL(string: "http://cdn.example/live/1.m3u8"))
        let ts = try XCTUnwrap(URL(string: "http://cdn.example/live/1.ts"))
        let mp4 = try XCTUnwrap(URL(string: "http://cdn.example/movie/1.mp4"))
        let mkv = try XCTUnwrap(URL(string: "http://cdn.example/movie/1.mkv"))
        let unknown = try XCTUnwrap(URL(string: "http://cdn.example/stream"))

        XCTAssertEqual(PlaybackStrategy.engine(for: hls), .avPlayer)
        XCTAssertEqual(PlaybackStrategy.engine(for: mp4), .avPlayer)
        XCTAssertEqual(PlaybackStrategy.engine(for: ts), .vlcFallback)
        XCTAssertEqual(PlaybackStrategy.engine(for: mkv), .vlcFallback)
        XCTAssertEqual(PlaybackStrategy.engine(for: unknown), .avPlayer)
        XCTAssertEqual(PlaybackStrategy.engine(for: unknown, declaredMIME: "video/mp2t"), .vlcFallback)
        XCTAssertEqual(PlaybackStrategy.engine(for: ts, declaredMIME: "application/vnd.apple.mpegurl"), .avPlayer)
    }

    func testResumeMath() {
        XCTAssertFalse(WatchProgressMath.isResumable(position: 5, duration: 100))
        XCTAssertTrue(WatchProgressMath.isResumable(position: 20, duration: 100))
        XCTAssertFalse(WatchProgressMath.isResumable(position: 95, duration: 100))
        XCTAssertTrue(WatchProgressMath.isCompleted(position: 95, duration: 100))
        XCTAssertEqual(WatchProgressMath.fraction(position: 25, duration: 100), 0.25, accuracy: 0.001)
        XCTAssertEqual(WatchProgressMath.fraction(position: 10, duration: 0), 0)
    }
}
