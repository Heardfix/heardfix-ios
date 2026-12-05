import Foundation

/// How the app proves its reports come from it, besides its key.
public struct Authentication: Sendable {
    /// Headers added to every request, e.g. `Authorization`.
    public var requestHeaders: (@Sendable () async -> [String: String])?
    /// A fresh Firebase App Check token, sent as `X-Firebase-AppCheck`. Nil
    /// when App Check gives none: the report waits in the queue.
    public var appCheckToken: (@Sendable () async -> String?)?

    public init(
        requestHeaders: (@Sendable () async -> [String: String])? = nil,
        appCheckToken: (@Sendable () async -> String?)? = nil
    ) {
        self.requestHeaders = requestHeaders
        self.appCheckToken = appCheckToken
    }
}

/// Sends a queued report to `POST {endpoint}/api/heardfix/v1/reports`, and
/// asks the done topics of the reports sent.
package struct ReportClient: Sendable {
    let endpoint: URL
    let appKey: String
    private let authentication: Authentication
    private let transport: HTTPTransport

    static let reportsPath = "api/heardfix/v1/reports"
    static let appCheckHeader = "X-Firebase-AppCheck"
    private static let receptionCeilingCode = "reception_ceiling"

    package init(endpoint: URL, appKey: String, authentication: Authentication = Authentication(), transport: HTTPTransport) {
        self.endpoint = endpoint
        self.appKey = appKey
        self.authentication = authentication
        self.transport = transport
    }

    var reportsURL: URL {
        endpoint.appendingPathComponent(Self.reportsPath)
    }

    var statusURL: URL {
        reportsURL.appendingPathComponent("status")
    }

    /// `onProgress` receives the share of the report sent, from 0 to 1.
    func send(_ report: QueuedReport, onProgress: (@Sendable (Double) -> Void)? = nil) async -> SendResult {
        do {
            let response = try await transport.send(try await request(for: report)) { sentBytes, totalBytes in
                guard totalBytes > 0 else { return }
                onProgress?(Double(sentBytes) / Double(totalBytes))
            }
            let body = response.jsonBody
            return SendResult(
                statusCode: response.statusCode,
                retryAfterSeconds: SendResult.retryAfterSeconds(header: response.header("Retry-After")),
                isReceptionCeiling: body["code"]?.stringValue == Self.receptionCeilingCode,
                videoUploadURL: body["video_upload_url"]?.stringValue.flatMap(URL.init(string:))
            )
        } catch {
            return .networkError
        }
    }

    /// The done topics of the reports `ids`, nil unless the back office
    /// answered `200`: offline, the app tells nothing and asks again later.
    func fetchStatus(ids: [String]) async -> ReportStatusAnswer? {
        do {
            var headers = try await commonHeaders()
            headers["Content-Type"] = "application/json"
            let body = try JSONValue.object(["ids": .array(ids.map(JSONValue.string))]).encoded()
            let request = HTTPRequest(method: "POST", url: statusURL, headers: headers, body: body, timeouts: .report)
            let response = try await transport.send(request, onBytesSent: nil)
            guard response.statusCode == HTTPStatus.ok else { return nil }
            return ReportStatusAnswer(try JSONValue.decode(response.body))
        } catch {
            return nil
        }
    }

    private func request(for report: QueuedReport) async throws -> HTTPRequest {
        var body = MultipartBody()
        body.addField("payload", value: String(decoding: try report.payload.encoded(), as: UTF8.self))
        for attachment in report.attachmentURLs {
            body.addFile(
                "attachments[]",
                fileName: attachment.lastPathComponent,
                contentType: Self.imageContentType(attachment.pathExtension),
                content: try Data(contentsOf: attachment)
            )
        }
        var headers = try await commonHeaders()
        headers["Idempotency-Key"] = report.id
        headers["Content-Type"] = body.contentType
        return HTTPRequest(method: "POST", url: reportsURL, headers: headers, body: body.finish(), timeouts: .report)
    }

    /// No App Check header without a token: the back office answers `401` and
    /// the report waits in the queue until App Check gives one.
    private func commonHeaders() async throws -> [String: String] {
        var headers = await authentication.requestHeaders?() ?? [:]
        if let token = await authentication.appCheckToken?() {
            headers[Self.appCheckHeader] = token
        }
        headers["Accept"] = "application/json"
        headers["X-Heardfix-App"] = appKey
        return headers
    }

    private static func imageContentType(_ fileExtension: String) -> String {
        let lowercased = fileExtension.lowercased()
        return "image/" + (lowercased == "jpg" ? "jpeg" : lowercased)
    }
}
