import Foundation

enum HTTPTransport {
    struct Failure: LocalizedError {
        let status: Int
        var retryAfter: String? = nil
        var errorDescription: String? {
            switch status {
            case 401: return "Authentication required or rejected (401). Check the saved API token."
            case 403: return "Access denied (403). Check provider permissions."
            case 404: return "Endpoint or model not found (404). Check the API URL and model."
            case 429: return "Provider rate limit reached (429). Wait before retrying."
            case 300..<400: return "Redirect refused. Configure the final API URL."
            default: return "Provider returned HTTP \(status)."
            }
        }
    }

    static func receive(_ request: URLRequest, timeout: TimeInterval = 14,
                        maxBytes: Int = 4 * 1024 * 1024, redirects: Bool = false) async throws -> (Data, HTTPURLResponse) {
        try SourceAttempt.current?.check()
        do { return try await transfer(request, timeout: timeout, maxBytes: maxBytes, redirects: redirects) }
        catch {
            if !Task.isCancelled {
                if let failure = error as? Failure { SourceAttempt.current?.record("http_\(failure.status)", retryAfter: failure.retryAfter) }
                else { SourceAttempt.current?.record("transport") }
            }
            throw error
        }
    }

    private static func transfer(_ request: URLRequest, timeout: TimeInterval,
                                 maxBytes: Int, redirects: Bool) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""),
              url.host != nil, url.user == nil, url.password == nil else { throw URLError(.badURL) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = max(0.1, timeout)
        configuration.timeoutIntervalForResource = max(0.1, timeout)
        let start = ProcessInfo.processInfo.systemUptime
        let channel = AsyncThrowingStream<(Data, HTTPURLResponse), Error>.makeStream()
        let receiver = ResponseBuffer(limit: maxBytes, result: channel.continuation)
        let session = URLSession(configuration: configuration, delegate: receiver, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        try Task.checkCancellation()
        session.dataTask(with: request).resume()
        var iterator = channel.stream.makeAsyncIterator()
        let response = try await iterator.next()
        try Task.checkCancellation()
        guard let (data, http) = response else { throw URLError(.badServerResponse) }
        if (200..<300).contains(http.statusCode) || http.statusCode == 304 { return (data, http) }
        if redirects, request.httpMethod == "GET", maxBytes == 4 * 1024 * 1024,
           let target = redirectTarget(http) {
            // Rebuild a public GET without cookies, credentials or origin validators.
            // Each new socket is checked by the existing feed adapter.
            let remaining = timeout - (ProcessInfo.processInfo.systemUptime - start)
            let redirected = try await PublicFeedTransport.redirected(target, remaining: remaining)
            var fields = [String: String]()
            fields["ETag"] = redirected.etag
            fields["Last-Modified"] = redirected.lastModified
            guard !redirected.notModified,
                  let final = HTTPURLResponse(url: target, statusCode: 200, httpVersion: nil, headerFields: fields)
            else { throw URLError(.badServerResponse) }
            return (redirected.data, final)
        }
        throw Failure(status: http.statusCode, retryAfter: http.value(forHTTPHeaderField: "Retry-After"))
    }

    static func redirectTarget(_ response: HTTPURLResponse) -> URL? {
        guard [301, 302, 303, 307, 308].contains(response.statusCode),
              let origin = response.url, origin.scheme?.lowercased() == "https",
              let location = response.value(forHTTPHeaderField: "Location"), !location.isEmpty,
              let url = URL(string: location, relativeTo: origin)?.absoluteURL,
              url.scheme?.lowercased() == "https", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443, let host = url.host, CustomFeed.isDomain(host)
        else { return nil }
        return url
    }
}

/// One serial URLSession delegate queue owns the bytes. Only the finished
/// response crosses into Swift concurrency, so a slow consumer cannot queue chunks.
private final class ResponseBuffer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    typealias Output = AsyncThrowingStream<(Data, HTTPURLResponse), Error>.Continuation
    private let limit: Int
    private let result: Output
    private var body = Data()
    private var response: HTTPURLResponse?

    init(limit: Int, result: Output) {
        self.limit = limit
        self.result = result
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else {
            result.finish(throwing: URLError(.badServerResponse))
            completionHandler(.cancel)
            return
        }
        guard (200..<300).contains(http.statusCode) else {
            result.yield((Data(), http))
            result.finish()
            completionHandler(.cancel)
            return
        }
        self.response = http
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard limit >= body.count, data.count <= limit - body.count else {
            result.finish(throwing: URLError(.dataLengthExceedsMaximum))
            dataTask.cancel()
            return
        }
        body.append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error { result.finish(throwing: error) }
        else if let response {
            result.yield((body, response))
            result.finish()
        } else { result.finish(throwing: URLError(.badServerResponse)) }
    }
}
