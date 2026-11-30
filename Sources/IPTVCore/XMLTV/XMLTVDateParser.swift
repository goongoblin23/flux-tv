import Foundation

public enum XMLTVDateParser {
    /// Parses XMLTV timestamps such as `20261130180000 +0000`, `20261130180000 +0100`, or `20261130180000`.
    /// The returned date is absolute (UTC).
    public static func parse(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let stamp = parts.first else { return nil }
        let digits = stamp.filter(\.isNumber)
        guard digits.count >= 14 else { return nil }
        let head = digits.prefix(14)

        func take(_ offset: Int, _ length: Int) -> Int {
            let start = head.index(head.startIndex, offsetBy: offset)
            let end = head.index(start, offsetBy: length)
            return Int(head[start..<end]) ?? -1
        }

        let year = take(0, 4)
        let month = take(4, 2)
        let day = take(6, 2)
        let hour = take(8, 2)
        let minute = take(10, 2)
        let second = take(12, 2)
        guard (1...12).contains(month),
              (1...31).contains(day),
              (0...23).contains(hour),
              (0...59).contains(minute),
              (0...60).contains(second)
        else { return nil }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? TimeZone(identifier: "UTC") ?? .current
        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        guard let utc = calendar.date(from: components) else { return nil }
        let offset = parts.dropFirst().first.flatMap(parseOffset) ?? 0
        return utc.addingTimeInterval(TimeInterval(-offset))
    }

    public static func parseServerDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2}):(\d{2})"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed))
        else { return nil }
        func group(_ index: Int) -> Int? {
            guard let range = Range(match.range(at: index), in: trimmed) else { return nil }
            return Int(trimmed[range])
        }
        guard let year = group(1), let month = group(2), let day = group(3),
              let hour = group(4), let minute = group(5), let second = group(6)
        else { return nil }
        let stamp = String(format: "%04d%02d%02d%02d%02d%02d", year, month, day, hour, minute, second)
        return parse(stamp + " +0000")
    }

    static func parseOffset(_ token: String) -> Int? {
        let timeZone = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let upper = timeZone.uppercased()
        if upper == "Z" || upper == "GMT" || upper == "UTC" { return 0 }
        guard timeZone.count == 5, timeZone.first == "+" || timeZone.first == "-" else { return nil }
        let sign = timeZone.first == "+" ? 1 : -1
        let hours = Int(timeZone.dropFirst().prefix(2)) ?? -1
        let minutes = Int(timeZone.suffix(2)) ?? -1
        guard (0...14).contains(hours), (0...59).contains(minutes) else { return nil }
        return sign * (hours * 3600 + minutes * 60)
    }
}

public enum XMLTVError: Error, Equatable, LocalizedError {
    case malformed
    case compressed

    public var errorDescription: String? {
        switch self {
        case .malformed:
            return "The guide file is not valid XMLTV."
        case .compressed:
            return "This guide is gzip-compressed. Use an uncompressed XMLTV URL."
        }
    }
}
