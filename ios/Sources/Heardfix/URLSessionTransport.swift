import Foundation
import HeardfixCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Sends the requests of the SDK with `URLSession`, and gives up as the
/// appendix of the contract says: after `stalledAfterSeconds` without a byte
/// of the body leaving, or `answerSeconds` without an answer once the whole
/// body left. Once it starts, the answer has `stalledAfterSeconds` to arrive
/// in full. A slow network still sends large images, a dead one frees the
/// queue.
public final class URLSessionTransport: NSObject, HTTPTransport, @unchecked Sendable {
    private var session: URLSession!
    private let lock = NSLock()
    private var exchanges: [Int: Exchange] = [:]

    public init(configuration: URLSessionConfiguration = .ephemeral) {
        super.init()
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    public func send(_ request: HTTPRequest, onBytesSent: BytesSentListener?) async throws -> HTTPResponse {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method
        request.headers.forEach { urlRequest.setValue($0.value, forHTTPHeaderField: $0.key) }
        // The watchdog of the exchange gives up: the idle timeout of URLSession
        // only backs it up.
        urlRequest.timeoutInterval = TimeInterval(max(request.timeouts.stalledAfterSeconds, request.timeouts.answerSeconds))
        let task = request.body.map { session.uploadTask(with: urlRequest, from: $0) } ?? session.dataTask(with: urlRequest)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let exchange = Exchange(task: task, timeouts: request.timeouts, onBytesSent: onBytesSent, continuation: continuation)
                withLock { exchanges[task.taskIdentifier] = exchange }
                exchange.watch(for: request.body == nil ? request.timeouts.answerSeconds : request.timeouts.stalledAfterSeconds)
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    fileprivate func exchange(of task: URLSessionTask) -> Exchange? {
        withLock { exchanges[task.taskIdentifier] }
    }

    fileprivate func finish(_ task: URLSessionTask) -> Exchange? {
        withLock { exchanges.removeValue(forKey: task.taskIdentifier) }
    }

    private func withLock<Result>(_ body: () -> Result) -> Result {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}

extension URLSessionTransport: URLSessionDataDelegate {
    public func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        exchange(of: task)?.sent(totalBytesSent, of: totalBytesExpectedToSend)
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        exchange(of: dataTask)?.answered()
        completionHandler(.allow)
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        exchange(of: dataTask)?.received(data)
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        finish(task)?.complete(response: task.response, error: error)
    }
}

/// One request under way: its body, its answer and its watchdog.
private final class Exchange: @unchecked Sendable {
    private let task: URLSessionTask
    private let timeouts: HTTPRequest.Timeouts
    private let onBytesSent: BytesSentListener?
    private let continuation: CheckedContinuation<HTTPResponse, Error>
    private let lock = NSLock()
    private var body = Data()
    private var watchdog: DispatchWorkItem?

    init(task: URLSessionTask, timeouts: HTTPRequest.Timeouts, onBytesSent: BytesSentListener?, continuation: CheckedContinuation<HTTPResponse, Error>) {
        self.task = task
        self.timeouts = timeouts
        self.onBytesSent = onBytesSent
        self.continuation = continuation
    }

    /// Cancels the request unless something happens within `seconds`.
    func watch(for seconds: Int) {
        let task = task
        let watchdog = DispatchWorkItem { task.cancel() }
        lock.lock()
        self.watchdog?.cancel()
        self.watchdog = watchdog
        lock.unlock()
        DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(seconds), execute: watchdog)
    }

    func sent(_ sentBytes: Int64, of totalBytes: Int64) {
        onBytesSent?(sentBytes, totalBytes)
        watch(for: sentBytes >= totalBytes ? timeouts.answerSeconds : timeouts.stalledAfterSeconds)
    }

    /// An answer that never ends, a byte at a time, must not hold the queue
    /// either.
    func answered() {
        watch(for: timeouts.stalledAfterSeconds)
    }

    private func stopWatching() {
        lock.lock()
        watchdog?.cancel()
        lock.unlock()
    }

    func received(_ data: Data) {
        lock.lock()
        body.append(data)
        lock.unlock()
    }

    func complete(response: URLResponse?, error: Error?) {
        stopWatching()
        if let error { return continuation.resume(throwing: error) }
        guard let response = response as? HTTPURLResponse else { return continuation.resume(throwing: URLError(.badServerResponse)) }
        let headers = Dictionary(response.allHeaderFields.compactMap { key, value in
            (key as? String).map { ($0, "\(value)") }
        }, uniquingKeysWith: { _, last in last })
        lock.lock()
        let body = body
        lock.unlock()
        continuation.resume(returning: HTTPResponse(statusCode: response.statusCode, headers: headers, body: body))
    }
}
