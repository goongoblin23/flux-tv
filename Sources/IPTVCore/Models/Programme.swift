import Foundation

public struct Programme: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var channelID: String
    public var title: String
    public var subtitle: String?
    public var summary: String?
    public var start: Date
    public var end: Date
    public var category: String?
    public var iconURL: URL?

    public func contains(_ date: Date) -> Bool {
        start <= date && date < end
    }

    public func progress(at date: Date) -> Double {
        let total = end.timeIntervalSince(start)
        guard total > 0 else { return 0 }
        return min(1, max(0, date.timeIntervalSince(start) / total))
    }

    public func remainingMinutes(at date: Date) -> Int {
        max(0, Int(ceil(end.timeIntervalSince(date) / 60)))
    }
}

public struct NowNext: Sendable, Equatable {
    public var now: Programme?
    public var next: Programme?

    public static let empty = NowNext(now: nil, next: nil)
}

public struct XMLTVChannel: Codable, Sendable, Equatable, Identifiable, Hashable {
    public var id: String
    public var names: [String]
    public var iconURL: URL?
}

public struct XMLTVGuide: Sendable, Equatable {
    public var channels: [XMLTVChannel]
    public var programmes: [Programme]

    public static let empty = XMLTVGuide(channels: [], programmes: [])
}
