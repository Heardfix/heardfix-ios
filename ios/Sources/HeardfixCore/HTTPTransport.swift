import Foundation

/// A request of the SDK to the back office.
public struct HTTPRequest: Sendable, Equatable {
    public var method: String
    public var url: URL
    public var headers: [String: String]
    public var body: Data?
    public var timeouts: Timeouts

    public init(method: String, url: URL, headers: [String: String] = [:], body: Data? = nil, timeouts: Timeouts) {
        self.method = method
        self.url = url
        self.headers = headers
        self.body = body
        self.timeouts = timeouts
    }

    /// When the transport gives up and answers a network error.
    public struct Timeouts: Sendable, Equatable {
        /// How long the body may go without a byte leaving, and how long the
        /// answer may take to arrive in full.
        public var stalledAfterSeconds: Int
        /// How long the back office may take to answer once the whole body
        /// left: the phone may still send what it buffered, and the back
        /// office processes the images before it answers.
        public var answerSeconds: Int

        public init(stalledAfterSeconds: Int, answerSeconds: Int) {
            self.stalledAfterSeconds = stalledAfterSeconds
            self.answerSeconds = answerSeconds
        }

        static let report = Timeouts(
            stalledAfterSeconds: Limits.Sending.stalledAfterSeconds,
            answerSeconds: Limits.Sending.answerTimeoutSeconds
        )

        static let videoChunk = Timeouts(
            stalledAfterSeconds: Limits.Video.requestTimeoutSeconds,
            answerSeconds: Limits.Video.requestTimeoutSeconds
        )
    }
}

public struct HTTPResponse: Sendable, Equatable {
    public var statusCode: Int
    /// Keys in lowercase.
    public var headers: [String: String]
    public var body: Data

    public init(statusCode: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.statusCode = statusCode
        self.headers = Dictionary(headers.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { _, last in last })
        self.body = body
    }

    public func header(_ name: String) -> String? {
        headers[name.lowercased()]
    }

    /// The JSON object of the body, empty when the body is not one.
    var jsonBody: JSONValue {
        (try? JSONValue.decode(body)).flatMap { $0.objectValue == nil ? nil : $0 } ?? .object([:])
    }
}

/// Receives the bytes of a body sent so far, and in all.
public typealias BytesSentListener = @Sendable (_ sentBytes: Int64, _ totalBytes: Int64) -> Void

/// What carries the requests of the SDK: `URLSession` in the app, a fake back
/// office in the tests.
public protocol HTTPTransport: Sendable {
    /// Throws on a network error or a timeout.
    func send(_ request: HTTPRequest, onBytesSent: BytesSentListener?) async throws -> HTTPResponse
}

/// A `multipart/form-data` body.
struct MultipartBody {
    let boundary = "heardfix-\(UUID().uuidString)"
    private(set) var data = Data()

    var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    mutating func addField(_ name: String, value: String) {
        appendLine("--\(boundary)")
        appendLine("Content-Disposition: form-data; name=\"\(name)\"")
        appendLine("")
        appendLine(value)
    }

    mutating func addFile(_ name: String, fileName: String, contentType: String, content: Data) {
        appendLine("--\(boundary)")
        appendLine("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(fileName)\"")
        appendLine("Content-Type: \(contentType)")
        appendLine("")
        data.append(content)
        appendLine("")
    }

    mutating func finish() -> Data {
        appendLine("--\(boundary)--")
        return data
    }

    private mutating func appendLine(_ line: String) {
        data.append(Data((line + "\r\n").utf8))
    }
}
