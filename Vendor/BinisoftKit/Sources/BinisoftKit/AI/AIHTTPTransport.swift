#if os(iOS) || os(macOS)
import Foundation
import BinisoftKitCore

/// Talks to the Anthropic API with URLSession: chat answers stream in line by line
/// (`bytes(for:)` → `lines`), the model list is a plain GET.
///
/// The session is ephemeral (no cookies, no cache on disk) and waits up to 10 minutes for data:
/// a careful answer can think for minutes before the first word arrives. Requests carry the key
/// in their headers – this type never logs a request.
public final class AIHTTPTransport: AITransport, Sendable {
    private let session: URLSession

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 600
            configuration.timeoutIntervalForResource = 3_600
            configuration.waitsForConnectivity = false
            configuration.httpCookieAcceptPolicy = .never
            configuration.httpShouldSetCookies = false
            configuration.urlCache = nil
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            self.session = URLSession(configuration: configuration)
        }
    }

    public func send(_ request: AIHTTPRequest) async throws -> AIHTTPResponse {
        do {
            let (data, response) = try await session.data(for: Self.urlRequest(request))
            let http = response as? HTTPURLResponse
            return AIHTTPResponse(status: http?.statusCode ?? 0, headers: Self.headers(of: http), body: data)
        } catch {
            throw Self.map(error)
        }
    }

    public func stream(_ request: AIHTTPRequest) async throws -> AIStreamingResponse {
        let opened: (URLSession.AsyncBytes, URLResponse)
        do {
            opened = try await session.bytes(for: Self.urlRequest(request))
        } catch {
            throw Self.map(error)
        }
        let bytes = opened.0
        let http = opened.1 as? HTTPURLResponse
        let lines = AsyncThrowingStream<String, Error> { continuation in
            let reader = Task {
                do {
                    for try await line in bytes.lines {
                        continuation.yield(line)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: Self.map(error))
                }
            }
            continuation.onTermination = { _ in reader.cancel() }
        }
        return AIStreamingResponse(status: http?.statusCode ?? 0, headers: Self.headers(of: http), lines: lines)
    }

    private static func urlRequest(_ request: AIHTTPRequest) -> URLRequest {
        var urlRequest = URLRequest(url: request.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 600)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        for (name, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }
        return urlRequest
    }

    private static func headers(of response: HTTPURLResponse?) -> [String: String] {
        var headers: [String: String] = [:]
        for (key, value) in response?.allHeaderFields ?? [:] {
            guard let name = key as? String else { continue }
            headers[name.lowercased()] = "\(value)"
        }
        return headers
    }

    /// URLSession errors → `AIError` (cancellation stays `CancellationError`).
    static func map(_ error: Error) -> Error {
        if error is CancellationError || error is AIError { return error }
        guard let urlError = error as? URLError else {
            return AIError.transport(detail: String(describing: type(of: error)))
        }
        switch urlError.code {
        case .cancelled:
            return CancellationError()
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .callIsActive,
             .cannotFindHost, .dnsLookupFailed:
            return AIError.offline
        case .timedOut:
            return AIError.timedOut
        case .networkConnectionLost, .cannotConnectToHost, .cannotParseResponse, .badServerResponse:
            return AIError.connectionLost
        default:
            return AIError.transport(detail: "URLError \(urlError.code.rawValue)")
        }
    }
}
#endif
