import Foundation

// Offline only. No URLSession tasks, local servers or calls to PublicAPI.fetch.
private struct Stream: AsyncSequence, AsyncIteratorProtocol, Sendable {
    var remaining: Int
    var failAtEnd = false

    mutating func next() async throws -> UInt8? {
        guard remaining > 0 else {
            if failAtEnd { throw URLError(.networkConnectionLost) }
            return nil
        }
        remaining -= 1
        return 0x61
    }
    func makeAsyncIterator() -> Self { self }
}

@main private enum TransportTests {
    static let now = Date(timeIntervalSince1970: 1_700_000_000)
    static let limit = 1_048_576

    static func response(
        _ status: Int, url: URL = PublicAPI.Endpoint.forecast.url,
        headers: [String: String] = [:]
    ) -> HTTPURLResponse {
        HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
    }

    static func expectError(_ raw: URLResponse, retry: Date? = nil) throws {
        do {
            try PublicAPI.validate(raw, for: .forecast, now: now)
            fatalError("Unexpected acceptance of test response")
        } catch FeedError.invalid {
            precondition(retry == nil)
        } catch FeedError.retry(let until) {
            precondition(retry == until)
        }
    }

    static func main() async throws {
        let config = PublicAPI.configuration()
        precondition(config.httpCookieStorage == nil && config.httpCookieAcceptPolicy == .never)
        precondition(
            !config.httpShouldSetCookies && config.urlCredentialStorage == nil && config.urlCache == nil)
        precondition(config.timeoutIntervalForRequest == 15 && config.timeoutIntervalForResource == 25)
        precondition(PublicAPI.homepage.absoluteString == "https://codex-reset.com/")
        for endpoint in [PublicAPI.Endpoint.forecast, .timeline, .feed] {
            let request = PublicAPI.request(endpoint)
            precondition(
                request.url?.absoluteString == "https://codex-reset.com/api/" + endpoint.rawValue)
            precondition(request.httpMethod == "GET" && !request.httpShouldHandleCookies)
            precondition(request.value(forHTTPHeaderField: "Accept") == "application/json")
            precondition(
                request.value(forHTTPHeaderField: "User-Agent")
                    == "CodexResetDesktop/1.2 (private macOS widget)")
            precondition(request.value(forHTTPHeaderField: "Cookie") == nil)
            precondition(request.value(forHTTPHeaderField: "Authorization") == nil)
            try PublicAPI.validate(response(200, url: endpoint.url), for: endpoint, now: now)
        }
        print("PASS fixed GET requests, cookies, credential storage, timeouts and HTTP 200")

        let date = "Sun, 06 Nov 1994 08:49:37 GMT"
        precondition(PublicAPI.retryTime(date, now: now) == Date(timeIntervalSince1970: 784_111_777))
        for value in ["-2", "invalid", "nan", "inf", nil] {
            precondition(PublicAPI.retryTime(value, now: now) == now.addingTimeInterval(300))
        }
        precondition(PublicAPI.retryTime("0", now: now) == now)
        precondition(PublicAPI.retryTime("0.5", now: now) == now.addingTimeInterval(0.5))
        try expectError(
            response(429, headers: ["retry-after": "90"]), retry: now.addingTimeInterval(90))
        try expectError(response(503), retry: now.addingTimeInterval(300))
        try expectError(
            response(503, headers: ["Retry-After": date]), retry: Date(timeIntervalSince1970: 784_111_777)
        )
        print("PASS 429 / 503, delta seconds, HTTP date and five-minute fallback")

        let basic = URLResponse(
            url: PublicAPI.Endpoint.forecast.url, mimeType: nil, expectedContentLength: 12,
            textEncodingName: nil)
        try expectError(basic)
        try expectError(response(200, url: PublicAPI.Endpoint.timeline.url))
        try expectError(
            response(200, url: URL(string: "https://codex-reset.com/api/forecast?extra=1")!))
        for status in [204, 206, 301, 302, 303, 307, 308, 404, 500] {
            try expectError(response(status))
        }
        try expectError(response(200, headers: ["Content-Length": String(limit + 1)]))
        try PublicAPI.validate(
            response(200, headers: ["Content-Length": String(limit)]), for: .forecast, now: now)
        print("PASS wrong URL, non-HTTP, redirect and oversized Content-Length rejection")

        let body = try await PublicAPI.read(Stream(remaining: limit))
        precondition(body == Data(repeating: 0x61, count: limit))
        for count in [0, limit + 1] {
            do {
                _ = try await PublicAPI.read(Stream(remaining: count, failAtEnd: count > limit))
                fatalError("Unexpected stream acceptance")
            } catch FeedError.invalid {}
        }
        do {
            _ = try await PublicAPI.read(Stream(remaining: 50, failAtEnd: true))
            fatalError("Unexpected acceptance of incomplete stream")
        } catch let error as URLError {
            precondition(error.code == .networkConnectionLost)
        }
        let operation = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await PublicAPI.read(Stream(remaining: 10))
        }
        do {
            _ = try await operation.value
            fatalError("Unexpected acceptance of cancelled transfer")
        } catch is CancellationError {}
        print("PASS exact 1 MiB, early stop on excess, empty, truncated and cancelled streams")
    }
}
