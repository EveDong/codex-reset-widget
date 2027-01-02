import Foundation

enum FeedError: Error {
    case invalid
    case retry(Date)
}

/// Read-only public feed used by the desktop app and its WidgetKit extension.
/// Callers decode the returned JSON according to the selected endpoint.
enum PublicAPI {
    enum Endpoint: String, Sendable {
        case forecast
        case timeline
        case feed

        var url: URL {
            PublicAPI.homepage.appendingPathComponent("api").appendingPathComponent(rawValue)
        }
    }

    static let homepage = URL(string: "https://codex-reset.com/")!
    private static let maxBytes = 1_048_576

    static func retryTime(_ header: String?, now: Date) -> Date {
        if let value = header, let seconds = TimeInterval(value), seconds.isFinite, seconds >= 0 {
            return now.addingTimeInterval(seconds)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE',' dd MMM yyyy HH':'mm':'ss z"
        return header.flatMap(formatter.date) ?? now.addingTimeInterval(5 * 60)
    }

    static func fetch(_ endpoint: Endpoint) async throws -> Data {
        try Task.checkCancellation()
        let session = URLSession(
            configuration: configuration(), delegate: FeedDelegate(), delegateQueue: nil)
        // Also stops the transfer if a header, status or streaming size check fails.
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request(endpoint))
        try validate(response, for: endpoint, now: Date())
        return try await read(bytes)
    }

    static func configuration() -> URLSessionConfiguration {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 25
        return config
    }

    static func request(_ endpoint: Endpoint) -> URLRequest {
        var request = URLRequest(
            url: endpoint.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(
            "CodexResetDesktop/1.2 (private macOS widget)", forHTTPHeaderField: "User-Agent")
        return request
    }

    static func validate(_ raw: URLResponse, for endpoint: Endpoint, now: Date) throws {
        guard let response = raw as? HTTPURLResponse,
            response.url?.absoluteString == endpoint.url.absoluteString
        else { throw FeedError.invalid }
        switch response.statusCode {
        case 429, 503:
            throw FeedError.retry(retryTime(response.value(forHTTPHeaderField: "Retry-After"), now: now))
        case 200:
            guard response.expectedContentLength <= Int64(maxBytes) else { throw FeedError.invalid }
        default:
            throw FeedError.invalid
        }
    }

    // Count delivered bytes as well as the declared length. Compression or a missing
    // Content-Length must not let a large response through.
    static func read<Bytes: AsyncSequence>(_ bytes: Bytes) async throws -> Data
    where Bytes.Element == UInt8 {
        try Task.checkCancellation()
        var body = Data()
        for try await byte in bytes {
            guard body.count < maxBytes else { throw FeedError.invalid }
            if body.count.isMultiple(of: 4096) { try Task.checkCancellation() }
            body.append(byte)
        }
        try Task.checkCancellation()
        guard !body.isEmpty else { throw FeedError.invalid }
        return body
    }

    private final class FeedDelegate: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
        ) async -> URLRequest? {
            nil
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge
        ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
            let isTLS =
                challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
            return (isTLS ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
        }
    }
}
