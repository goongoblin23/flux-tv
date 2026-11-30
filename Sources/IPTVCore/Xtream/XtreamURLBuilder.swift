import Foundation

public struct XtreamCredentials: Sendable, Equatable, Codable {
    public var serverURL: URL
    public var username: String
    public var password: String

    public init(serverURL: URL, username: String, password: String) {
        self.serverURL = serverURL
        self.username = username
        self.password = password
    }
}

public struct XtreamURLBuilder: Sendable, Equatable {
    public var serverURL: URL
    public var username: String
    public var password: String

    public init(serverURL: URL, username: String, password: String) {
        self.serverURL = serverURL
        self.username = username
        self.password = password
    }

    public init(credentials: XtreamCredentials) {
        self.init(serverURL: credentials.serverURL, username: credentials.username, password: credentials.password)
    }

    /// Accepts `host:port`, a bare URL, or a URL that already points at `player_api.php`.
    public static func normalizeServer(_ raw: String) -> URL? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if !trimmed.contains("://") {
            trimmed = "http://" + trimmed
        }
        guard var components = URLComponents(string: trimmed), components.host != nil else { return nil }
        var path = components.path
        let suffixes = ["/player_api.php", "/xmltv.php", "/get.php", "/panel_api.php"]
        for suffix in suffixes where path.lowercased().hasSuffix(suffix) {
            path.removeLast(suffix.count)
            break
        }
        while path.hasSuffix("/") { path.removeLast() }
        if path == "/" { path = "" }
        components.path = path
        components.query = nil
        components.fragment = nil
        components.user = nil
        components.password = nil
        return components.url
    }

    public func playerAPI(action: String?, query: [String: String] = [:]) -> URL? {
        var items = [
            URLQueryItem(name: "username", value: username),
            URLQueryItem(name: "password", value: password),
        ]
        if let action, !action.isEmpty {
            items.append(URLQueryItem(name: "action", value: action))
        }
        for key in query.keys.sorted() {
            items.append(URLQueryItem(name: key, value: query[key]))
        }
        return endpoint(path: ["player_api.php"], query: items)
    }

    public func live(streamID: String, format: XtreamOutputFormat) -> URL? {
        endpoint(path: ["live", username, password, "\(streamID).\(format.rawValue)"])
    }

    public func movie(streamID: String, fileExtension: String) -> URL? {
        endpoint(path: ["movie", username, password, "\(streamID).\(sanitizeExtension(fileExtension))"])
    }

    public func seriesEpisode(episodeID: String, fileExtension: String) -> URL? {
        endpoint(path: ["series", username, password, "\(episodeID).\(sanitizeExtension(fileExtension))"])
    }

    public func xmltv() -> URL? {
        let items = [
            URLQueryItem(name: "username", value: username),
            URLQueryItem(name: "password", value: password),
        ]
        return endpoint(path: ["xmltv.php"], query: items)
    }

    public static func sanitizeExtension(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleaned = trimmed.filter { $0.isLetter || $0.isNumber }
        return cleaned.isEmpty ? "mp4" : cleaned
    }

    private func sanitizeExtension(_ raw: String) -> String {
        Self.sanitizeExtension(raw)
    }

    private func endpoint(path extra: [String], query: [URLQueryItem]? = nil) -> URL? {
        guard var components = URLComponents(url: serverURL, resolvingAgainstBaseURL: false) else { return nil }
        let base = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var parts: [String] = []
        if !base.isEmpty {
            parts.append(contentsOf: base.split(separator: "/").map { Self.encodeComponent(String($0)) })
        }
        parts.append(contentsOf: extra.map(Self.encodeComponent))
        components.percentEncodedPath = "/" + parts.joined(separator: "/")
        components.percentEncodedQuery = nil
        components.queryItems = query
        components.fragment = nil
        return components.url
    }

    static func encodeComponent(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
