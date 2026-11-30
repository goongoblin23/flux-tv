import Foundation

public enum PlaybackEngineKind: String, Sendable, Equatable {
    /// HLS and progressive MP4/MOV. AVPlayer supplies Picture in Picture and AirPlay.
    case avPlayer
    /// Raw MPEG-TS and containers AVPlayer does not decode. See Docs/VLCKit.md.
    case vlcFallback
}

public enum PlaybackStrategy {
    /// Chooses a playback engine from the URL extension and, when present, the HTTP MIME type.
    ///
    /// AVPlayer plays HLS (`.m3u8`) and common progressive files (`.mp4`, `.mov`, `.m4v`).
    /// Raw MPEG-TS (`.ts`, `video/mp2t`) and Matroska/AVI are routed to the VLC fallback.
    /// Unknown extensions stay on AVPlayer so the app can try them before showing the fallback.
    public static func engine(for url: URL, declaredMIME: String? = nil) -> PlaybackEngineKind {
        if let mime = declaredMIME?.lowercased() {
            if mime.contains("mpegurl") || mime.contains("mp4") || mime.contains("quicktime") {
                return .avPlayer
            }
            if mime.contains("mp2t") || mime.contains("mpegts") || mime.contains("matroska") || mime.contains("x-msvideo") {
                return .vlcFallback
            }
        }
        switch url.pathExtension.lowercased() {
        case "m3u8", "m3u", "mp4", "mov", "m4v":
            return .avPlayer
        case "ts", "mts", "m2ts", "mpeg", "mpg", "mkv", "avi", "wmv", "flv", "mpd":
            return .vlcFallback
        default:
            return .avPlayer
        }
    }
}

public enum WatchProgressMath {
    public static func fraction(position: Double, duration: Double) -> Double {
        guard duration.isFinite, duration > 0, position.isFinite else { return 0 }
        return min(1, max(0, position / duration))
    }

    public static func isResumable(position: Double, duration: Double) -> Bool {
        guard position.isFinite, position >= 15 else { return false }
        if duration.isFinite, duration > 0 {
            return position / duration < 0.92
        }
        return true
    }

    public static func isCompleted(position: Double, duration: Double) -> Bool {
        guard duration.isFinite, duration > 0, position.isFinite else { return false }
        return position / duration >= 0.92
    }
}
