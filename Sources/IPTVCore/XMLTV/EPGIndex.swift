import Foundation

public struct EPGIndex: Sendable {
    private let programmesByKey: [String: [Programme]]
    private let aliasToKey: [String: String]

    public init(channels: [XMLTVChannel] = [], programmes: [Programme]) {
        var buckets: [String: [Programme]] = [:]
        for programme in programmes where programme.end > programme.start {
            let key = EPGKey.make(programme.channelID)
            buckets[key, default: []].append(programme)
        }
        for key in buckets.keys {
            buckets[key]?.sort { $0.start < $1.start }
        }

        var aliases: [String: String] = [:]
        for channel in channels {
            let key = EPGKey.make(channel.id)
            if aliases[key] == nil { aliases[key] = key }
            for name in channel.names {
                let alias = EPGKey.make(name)
                if aliases[alias] == nil { aliases[alias] = key }
            }
        }
        self.programmesByKey = buckets
        self.aliasToKey = aliases
    }

    public func nowNext(epgID: String?, displayName: String, at date: Date) -> NowNext {
        let items = lookup(epgID: epgID, displayName: displayName)
        guard !items.isEmpty else { return .empty }
        var low = 0
        var high = items.count
        while low < high {
            let mid = (low + high) / 2
            if items[mid].end <= date {
                low = mid + 1
            } else {
                high = mid
            }
        }
        guard low < items.count else { return .empty }
        if items[low].start <= date {
            let next = low + 1 < items.count ? items[low + 1] : nil
            return NowNext(now: items[low], next: next)
        }
        return NowNext(now: nil, next: items[low])
    }

    public func programmes(epgID: String?, displayName: String, from: Date, to: Date) -> [Programme] {
        lookup(epgID: epgID, displayName: displayName).filter { programme in
            programme.end > from && programme.start < to
        }
    }

    private func lookup(epgID: String?, displayName: String) -> [Programme] {
        if let epgID {
            let key = EPGKey.make(epgID)
            if !key.isEmpty, let direct = programmesByKey[key] { return direct }
            if !key.isEmpty, let alias = aliasToKey[key], let found = programmesByKey[alias] { return found }
        }
        let nameKey = EPGKey.make(displayName)
        if let direct = programmesByKey[nameKey] { return direct }
        if let alias = aliasToKey[nameKey], let found = programmesByKey[alias] { return found }
        return []
    }
}

enum EPGKey {
    static func make(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
