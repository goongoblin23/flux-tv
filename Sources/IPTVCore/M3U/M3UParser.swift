import Foundation

public struct M3UItem: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var url: URL
    public var duration: Int?
    public var attributes: [String: String]
    public var group: String?
    public var tvgID: String?
    public var logoURL: URL?
    public var channelNumber: Int?
    public var kind: Classification
}

public struct M3UPlaylist: Sendable, Equatable {
    public var epgURLs: [URL]
    public var items: [M3UItem]
}

public struct M3UParser: Sendable {
    public init() {}

    public func parse(_ text: String, playlistURL: URL? = nil) -> M3UPlaylist {
        var body = text
        if body.hasPrefix("\u{FEFF}") {
            body.removeFirst()
        }
        body = body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")

        var epgURLs: [URL] = []
        var seenEPG = Set<String>()
        var items: [M3UItem] = []
        var currentGroup: String?
        var pending: Pending?
        var index = 0

        func appendEPG(_ raw: String) {
            let pieces = raw.split { character in
                character == "," || character == " " || character == "\n" || character == "\t" || character == ";"
            }
            for piece in pieces {
                let token = String(piece).trimmingCharacters(in: .whitespacesAndNewlines)
                guard let url = resolve(token, base: playlistURL) else { continue }
                if seenEPG.insert(url.absoluteString).inserted {
                    epgURLs.append(url)
                }
            }
        }

        for line in body.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { continue }
            let lower = trimmed.lowercased()

            if lower.hasPrefix("#extm3u") {
                let payload = String(trimmed.dropFirst(7))
                let attributes = AttributeScanner.attributes(in: payload)
                for key in ["url-tvg", "x-tvg-url", "tvg-url", "url-xmltv"] {
                    if let value = attributes[key] {
                        appendEPG(value)
                    }
                }
                continue
            }

            if lower.hasPrefix("#extgrp:") {
                let name = String(trimmed.dropFirst(8)).trimmingCharacters(in: .whitespaces)
                currentGroup = name.isEmpty ? nil : name
                continue
            }

            if lower.hasPrefix("#extinf:") {
                pending = nil
                let payload = String(trimmed.dropFirst(8))
                let parsed = AttributeScanner.splitEXTINF(payload)
                let group = nonEmpty(parsed.attributes["group-title"]) ?? currentGroup
                let title = nonEmpty(parsed.title) ?? nonEmpty(parsed.attributes["tvg-name"]) ?? "Untitled"
                pending = Pending(
                    duration: parsed.duration,
                    attributes: parsed.attributes,
                    title: title,
                    group: group
                )
                continue
            }

            if trimmed.hasPrefix("#") {
                continue
            }

            guard let item = pending, let url = resolve(trimmed, base: playlistURL) else {
                pending = nil
                continue
            }
            pending = nil
            index += 1
            let tvgID = nonEmpty(item.attributes["tvg-id"])
            let logo = LenientURL.make(item.attributes["tvg-logo"])
            let number = item.attributes["tvg-chno"].flatMap(Int.init)
                ?? item.attributes["channel-number"].flatMap(Int.init)
                ?? item.attributes["tvg-ch"].flatMap(Int.init)
            let kind = MediaClassifier.classify(name: item.title, group: item.group, url: url, duration: item.duration)
            items.append(
                M3UItem(
                    id: "item-\(index)",
                    name: item.title,
                    url: url,
                    duration: item.duration,
                    attributes: item.attributes,
                    group: item.group,
                    tvgID: tvgID,
                    logoURL: logo,
                    channelNumber: number,
                    kind: kind
                )
            )
        }

        return M3UPlaylist(epgURLs: epgURLs, items: items)
    }

    private func resolve(_ raw: String, base: URL?) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let absolute = URL(string: trimmed), absolute.scheme != nil {
            return absolute
        }
        if let base, let relative = URL(string: trimmed, relativeTo: base)?.absoluteURL, relative.scheme != nil {
            return relative
        }
        return LenientURL.make(trimmed)
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

private struct Pending {
    var duration: Int?
    var attributes: [String: String]
    var title: String
    var group: String?
}

enum AttributeScanner {
    static func attributes(in payload: String) -> [String: String] {
        splitEXTINF(payload).attributes
    }

    static func splitEXTINF(_ payload: String) -> (duration: Int?, attributes: [String: String], title: String) {
        var index = payload.startIndex
        func skipSpace() {
            while index < payload.endIndex, payload[index].isWhitespace {
                index = payload.index(after: index)
            }
        }

        skipSpace()
        let durationStart = index
        if index < payload.endIndex, payload[index] == "-" {
            index = payload.index(after: index)
        }
        var sawDigit = false
        while index < payload.endIndex, payload[index].isNumber || payload[index] == "." {
            if payload[index].isNumber { sawDigit = true }
            index = payload.index(after: index)
        }
        var duration: Int?
        if sawDigit, let value = Double(payload[durationStart..<index]) {
            duration = Int(value)
        } else {
            index = durationStart
        }

        skipSpace()
        if index < payload.endIndex, payload[index] == "," {
            index = payload.index(after: index)
            let title = String(payload[index...]).trimmingCharacters(in: .whitespaces)
            return (duration, [:], title)
        }

        var attributes: [String: String] = [:]
        while index < payload.endIndex {
            skipSpace()
            if index >= payload.endIndex { break }
            if payload[index] == "," {
                index = payload.index(after: index)
                let title = String(payload[index...]).trimmingCharacters(in: .whitespaces)
                return (duration, attributes, title)
            }

            let keyStart = index
            while index < payload.endIndex {
                let character = payload[index]
                if character == "=" || character == "," || character.isWhitespace { break }
                index = payload.index(after: index)
            }
            let key = String(payload[keyStart..<index])
            skipSpace()
            guard index < payload.endIndex, payload[index] == "=" else {
                let title = String(payload[keyStart...]).trimmingCharacters(in: .whitespaces)
                return (duration, attributes, title)
            }
            index = payload.index(after: index)
            skipSpace()
            guard index < payload.endIndex else { break }

            let value: String
            let quote = payload[index]
            if quote == "\"" || quote == "'" {
                index = payload.index(after: index)
                var characters = ""
                while index < payload.endIndex {
                    let character = payload[index]
                    if character == "\\" {
                        let next = payload.index(after: index)
                        if next < payload.endIndex {
                            characters.append(payload[next])
                            index = payload.index(after: next)
                            continue
                        }
                    }
                    if character == quote {
                        index = payload.index(after: index)
                        break
                    }
                    characters.append(character)
                    index = payload.index(after: index)
                }
                value = characters
            } else {
                let valueStart = index
                while index < payload.endIndex, !payload[index].isWhitespace, payload[index] != "," {
                    index = payload.index(after: index)
                }
                value = String(payload[valueStart..<index])
            }
            if !key.isEmpty {
                attributes[key.lowercased()] = value
            }
        }
        return (duration, attributes, "")
    }
}
