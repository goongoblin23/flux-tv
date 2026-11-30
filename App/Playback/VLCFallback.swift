import Foundation

/// MobileVLCKit is intentionally not linked. AVPlayer covers HLS, MP4, and MOV,
/// including Picture in Picture and AirPlay. Raw MPEG-TS and Matroska stay on this stub.
enum VLCFallback {
    static let isLinked = false

    static let summary = """
    This stream looks like raw MPEG-TS or another container AVPlayer often cannot decode. \
    Lumen can try AVPlayer anyway. A VLC-based player is not bundled in this build.
    """
}
