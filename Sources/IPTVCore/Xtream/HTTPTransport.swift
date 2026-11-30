import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public protocol HTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport, @unchecked Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw XtreamError.badPayload }
            return (data, http)
        } catch let error as XtreamError {
            throw error
        } catch {
            throw XtreamError.transport(error.localizedDescription)
        }
    }
}

public enum XtreamError: Error, Equatable, LocalizedError {
    case invalidServerURL
    case unauthorized(message: String?)
    case httpStatus(Int)
    case badPayload
    case transport(String)

    public var errorDescription: String? {
        switch self {
        case .invalidServerURL:
            return "The server address is not a valid URL."
        case .unauthorized(let message):
            let detail = message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if detail.isEmpty { return "The server refused this login." }
            return "The server refused this login. \(detail)"
        case .httpStatus(let code):
            return "The server returned HTTP \(code)."
        case .badPayload:
            return "The server returned a response Lumen could not read."
        case .transport(let message):
            return message.isEmpty ? "The server could not be reached." : message
        }
    }
}

public enum XtreamOutputFormat: String, Sendable, Codable, CaseIterable {
    case hls = "m3u8"
    case mpegTS = "ts"
}
