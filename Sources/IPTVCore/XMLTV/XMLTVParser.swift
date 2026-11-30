import Foundation

public struct XMLTVParser: Sendable {
    public init() {}

    public func parse(_ data: Data) throws -> XMLTVGuide {
        try CompressedPayload.rejectGzip(data)
        guard let text = Self.decode(data) else { throw XMLTVError.malformed }
        return try parse(text)
    }

    public func parse(_ text: String) throws -> XMLTVGuide {
        var body = text
        if body.hasPrefix("\u{FEFF}") { body.removeFirst() }
        var parser = EventParser(text: body)
        return try parser.parse()
    }

    private static func decode(_ data: Data) -> String? {
        if let text = String(data: data, encoding: .utf8) { return text }
        if let text = String(data: data, encoding: .utf16) { return text }
        if let text = String(data: data, encoding: .isoLatin1) { return text }
        return nil
    }
}

private struct XMLChild {
    var name: String
    var attributes: [String: String]
    var text: String
    var children: [XMLChild] = []

    var flattened: String {
        var value = text
        for child in children {
            value += child.flattened
        }
        return value
    }
}

private struct EventParser {
    let text: String
    var index: String.Index
    var channels: [XMLTVChannel] = []
    var programmes: [Programme] = []
    var sawGuide = false

    init(text: String) {
        self.text = text
        self.index = text.startIndex
    }

    mutating func parse() throws -> XMLTVGuide {
        var stack: [XMLChild] = [XMLChild(name: "", attributes: [:], text: "")]
        while index < text.endIndex {
            if text[index] != "<" {
                let chunk = readUntil("<")
                if var parent = stack.last {
                    parent.text += XMLEntities.decode(chunk)
                    stack[stack.count - 1] = parent
                }
                continue
            }
            if hasPrefix("<!--") {
                try skipUntil("-->")
                continue
            }
            if hasPrefix("<![CDATA[") {
                advance(9)
                let raw = readUntilMarker("]]>")
                if var parent = stack.last {
                    parent.text += raw
                    stack[stack.count - 1] = parent
                }
                continue
            }
            if hasPrefix("<?") {
                try skipUntil("?>")
                continue
            }
            if hasPrefix("<!") {
                try skipDeclaration()
                continue
            }
            if hasPrefix("</") {
                advance(2)
                let name = readName().lowercased()
                skipWhitespace()
                guard consume(">") else { throw XMLTVError.malformed }
                guard stack.count > 1 else { throw XMLTVError.malformed }
                let frame = stack.removeLast()
                guard frame.name == name || name.isEmpty else {
                    // Tolerant: a mismatched closer still ends the current element.
                    try close(frame, stack: &stack)
                    continue
                }
                try close(frame, stack: &stack)
                continue
            }

            advance(1)
            let name = readName().lowercased()
            guard !name.isEmpty else { throw XMLTVError.malformed }
            let attributes = try readAttributes()
            skipWhitespace()
            let selfClosing = consume("/")
            guard consume(">") else { throw XMLTVError.malformed }
            note(name)
            let frame = XMLChild(name: name, attributes: attributes, text: "")
            if selfClosing {
                try close(frame, stack: &stack)
            } else {
                stack.append(frame)
            }
        }
        guard sawGuide else { throw XMLTVError.malformed }
        return XMLTVGuide(channels: channels, programmes: programmes)
    }

    private mutating func close(_ frame: XMLChild, stack: inout [XMLChild]) throws {
        switch frame.name {
        case "channel":
            if let channel = makeChannel(frame) {
                channels.append(channel)
            }
        case "programme", "program":
            if let programme = makeProgramme(frame) {
                programmes.append(programme)
            }
        default:
            guard var parent = stack.last else { return }
            parent.children.append(frame)
            stack[stack.count - 1] = parent
        }
    }

    private mutating func note(_ name: String) {
        if name == "tv" || name == "channel" || name == "programme" || name == "program" {
            sawGuide = true
        }
    }

    private func makeChannel(_ frame: XMLChild) -> XMLTVChannel? {
        guard let id = nonEmpty(frame.attributes["id"]) else { return nil }
        let names = frame.children.compactMap { child -> String? in
            guard child.name == "display-name" else { return nil }
            return nonEmpty(child.flattened.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let icon = frame.children.first { $0.name == "icon" }.flatMap { LenientURL.make($0.attributes["src"]) }
        return XMLTVChannel(id: id, names: names.isEmpty ? [id] : names, iconURL: icon)
    }

    private func makeProgramme(_ frame: XMLChild) -> Programme? {
        guard let channel = nonEmpty(frame.attributes["channel"]) else { return nil }
        let startRaw = frame.attributes["start"] ?? ""
        let stopRaw = frame.attributes["stop"] ?? frame.attributes["end"] ?? ""
        guard let start = XMLTVDateParser.parse(startRaw), let end = XMLTVDateParser.parse(stopRaw), end > start else {
            return nil
        }
        let title = preferredText(frame, names: ["title"]) ?? "Untitled"
        let subtitle = preferredText(frame, names: ["sub-title", "subtitle"])
        let summary = preferredText(frame, names: ["desc", "description"])
        let category = preferredText(frame, names: ["category"])
        let icon = frame.children.first { $0.name == "icon" }.flatMap { LenientURL.make($0.attributes["src"]) }
        let id = "\(channel)|\(Int(start.timeIntervalSince1970))|\(title)"
        return Programme(
            id: id,
            channelID: channel,
            title: title,
            subtitle: subtitle,
            summary: summary,
            start: start,
            end: end,
            category: category,
            iconURL: icon
        )
    }

    private func preferredText(_ frame: XMLChild, names: [String]) -> String? {
        let matches = frame.children.filter { names.contains($0.name) }
        guard !matches.isEmpty else { return nil }
        let english = matches.first { child in
            let lang = (child.attributes["lang"] ?? "").lowercased()
            return lang.hasPrefix("en")
        }
        let chosen = english ?? matches[0]
        return nonEmpty(chosen.flattened.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func nonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private mutating func readAttributes() throws -> [String: String] {
        var attributes: [String: String] = [:]
        while index < text.endIndex {
            skipWhitespace()
            if index >= text.endIndex { break }
            let character = text[index]
            if character == ">" || character == "/" { break }
            let name = readName()
            guard !name.isEmpty else { throw XMLTVError.malformed }
            skipWhitespace()
            guard consume("=") else { throw XMLTVError.malformed }
            skipWhitespace()
            let value = try readAttributeValue()
            attributes[name] = XMLEntities.decode(value)
        }
        return attributes
    }

    private mutating func readAttributeValue() throws -> String {
        guard index < text.endIndex else { throw XMLTVError.malformed }
        let quote = text[index]
        if quote == "\"" || quote == "'" {
            advance(1)
            var value = ""
            while index < text.endIndex, text[index] != quote {
                value.append(text[index])
                advance(1)
            }
            guard consume(quote) else { throw XMLTVError.malformed }
            return value
        }
        var value = ""
        while index < text.endIndex {
            let character = text[index]
            if character.isWhitespace || character == ">" || character == "/" { break }
            value.append(character)
            advance(1)
        }
        return value
    }

    private mutating func readName() -> String {
        var name = ""
        while index < text.endIndex {
            let character = text[index]
            if character.isLetter || character.isNumber || character == ":" || character == "-" || character == "_" || character == "." {
                name.append(character)
                advance(1)
            } else {
                break
            }
        }
        return name
    }

    private mutating func skipDeclaration() throws {
        advance(2)
        let name = readName().lowercased()
        guard name == "doctype" else {
            try skipUntil(">")
            return
        }
        var inSubset = false
        var quote: Character?
        while index < text.endIndex {
            let character = text[index]
            if let activeQuote = quote {
                if character == activeQuote { quote = nil }
                advance(1)
                continue
            }
            if character == "\"" || character == "'" {
                quote = character
                advance(1)
                continue
            }
            if !inSubset, character == "[" {
                inSubset = true
                advance(1)
                continue
            }
            if inSubset, character == "]" {
                let saved = index
                advance(1)
                skipWhitespace()
                if consume(">") { return }
                index = saved
            }
            if !inSubset, character == ">" {
                advance(1)
                return
            }
            advance(1)
        }
        throw XMLTVError.malformed
    }

    private mutating func skipUntil(_ marker: String) throws {
        guard let range = text.range(of: marker, range: index..<text.endIndex) else {
            throw XMLTVError.malformed
        }
        index = range.upperBound
    }

    private mutating func readUntil(_ marker: Character) -> String {
        var value = ""
        while index < text.endIndex, text[index] != marker {
            value.append(text[index])
            advance(1)
        }
        return value
    }

    private mutating func readUntilMarker(_ marker: String) -> String {
        guard let range = text.range(of: marker, range: index..<text.endIndex) else {
            let rest = String(text[index...])
            index = text.endIndex
            return rest
        }
        let value = String(text[index..<range.lowerBound])
        index = range.upperBound
        return value
    }

    private mutating func skipWhitespace() {
        while index < text.endIndex, text[index].isWhitespace {
            advance(1)
        }
    }

    private func hasPrefix(_ prefix: String) -> Bool {
        text[index...].hasPrefix(prefix)
    }

    @discardableResult
    private mutating func consume(_ character: Character) -> Bool {
        guard index < text.endIndex, text[index] == character else { return false }
        advance(1)
        return true
    }

    private mutating func advance(_ count: Int = 1) {
        var remaining = count
        while remaining > 0, index < text.endIndex {
            index = text.index(after: index)
            remaining -= 1
        }
    }
}

enum XMLEntities {
    static func decode(_ raw: String) -> String {
        guard raw.contains("&") else { return raw }
        var result = ""
        var index = raw.startIndex
        while index < raw.endIndex {
            if raw[index] == "&",
               let semicolon = raw[raw.index(after: index)...].firstIndex(of: ";"),
               raw.distance(from: index, to: semicolon) <= 32
            {
                let token = String(raw[raw.index(after: index)..<semicolon])
                if let decoded = decodeToken(token) {
                    result.append(decoded)
                    index = raw.index(after: semicolon)
                    continue
                }
            }
            result.append(raw[index])
            index = raw.index(after: index)
        }
        return result
    }

    private static func decodeToken(_ token: String) -> String? {
        switch token {
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "quot": return "\""
        case "apos": return "'"
        default:
            if token.hasPrefix("#x") || token.hasPrefix("#X") {
                let hex = token.dropFirst(2)
                guard let value = UInt32(hex, radix: 16), let scalar = UnicodeScalar(value) else { return nil }
                return String(Character(scalar))
            }
            if token.hasPrefix("#") {
                let digits = token.dropFirst()
                guard let value = UInt32(digits), let scalar = UnicodeScalar(value) else { return nil }
                return String(Character(scalar))
            }
            return nil
        }
    }
}
