import Foundation

struct HTTPRequest: Sendable, Equatable {
    var method = "GET"
    var url: URL
    var headers: [String: String] = [:]
    var body: Data?
    /// Wall-clock limit for the whole exchange.
    var timeout: Duration
}

struct HTTPReply: Sendable {
    var status: Int
    var body: Data

    var isOK: Bool { (200..<300).contains(status) }
}

enum TransportError: Error, Equatable {
    case unreachable
    case timeout
}

/// Sends one request. Throws `CancellationError` when the calling task is
/// cancelled, `TransportError` when no HTTP answer arrives.
protocol HTTPTransport: Sendable {
    func send(_ request: HTTPRequest) async throws -> HTTPReply
}

/// The real transport. The session is ephemeral with no URL cache, so the
/// text being translated never touches the disk, not even as a cached reply.
struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: configuration)
    }

    func send(_ request: HTTPRequest) async throws -> HTTPReply {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        for (name, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }
        // URLRequest's own timeout is an idle timeout; the race below caps
        // the whole exchange instead.
        urlRequest.timeoutInterval = request.timeout.seconds

        let session = session
        let prepared = urlRequest
        return try await withThrowingTaskGroup(of: HTTPReply.self) { group in
            group.addTask {
                do {
                    let (data, response) = try await session.data(for: prepared)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    return HTTPReply(status: status, body: data)
                } catch let error as URLError {
                    switch error.code {
                    case .cancelled: throw CancellationError()
                    case .timedOut: throw TransportError.timeout
                    default: throw TransportError.unreachable
                    }
                }
            }
            group.addTask {
                try await Task.sleep(for: request.timeout)
                throw TransportError.timeout
            }
            defer { group.cancelAll() }
            guard let reply = try await group.next() else { throw TransportError.unreachable }
            return reply
        }
    }
}

extension Duration {
    var seconds: TimeInterval {
        let (whole, fraction) = components
        return TimeInterval(whole) + TimeInterval(fraction) / 1e18
    }
}
