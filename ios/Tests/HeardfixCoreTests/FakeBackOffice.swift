import Foundation
@testable import HeardfixCore
import XCTest

/// The back office of the tests: answers as a scenario of `sdk-spec/scenarios/`
/// says, and holds the bytes of a video as the tus endpoint does.
actor FakeBackOffice: HTTPTransport {
    static let videoUploadURL = URL(string: "https://heardfix.example.com/api/heardfix/v1/reports/3a8d5f20-7c4b-4e19-9b6a-2d0e8f1c4a57/video?signature=abc")!
    static let retryAfterSeconds = 120

    private(set) var requests: [HTTPRequest] = []
    private var reportAnswers: [HTTPResponse] = []
    private var isOffline = false
    /// The bytes of the video received so far.
    private(set) var videoBytes = Data()
    private var videoAnswers: [HTTPResponse] = []
    private let maxChunkBytes: Int

    init(maxChunkBytes: Int = Limits.Video.defaultMaxChunkBytes) {
        self.maxChunkBytes = maxChunkBytes
    }

    /// The next report requests get the answers of these scenarios, in turn.
    func answerReports(_ scenarios: [String], file: String = "scenarios/reports.json") throws {
        reportAnswers = try scenarios.map { try Self.response(of: SdkSpec.json(file).required("scenarios").required($0)) }
    }

    /// The next video requests get these answers before the tus endpoint
    /// answers itself.
    func answerVideo(_ scenarios: [String]) throws {
        videoAnswers = try scenarios.map { try Self.response(of: SdkSpec.json("scenarios/video-upload.json").required("scenarios").required($0)) }
    }

    func goOffline() { isOffline = true }

    func send(_ request: HTTPRequest, onBytesSent: BytesSentListener?) async throws -> HTTPResponse {
        requests.append(request)
        if isOffline { throw URLError(.notConnectedToInternet) }
        let bodyBytes = Int64(request.body?.count ?? 0)
        onBytesSent?(bodyBytes, bodyBytes)
        if request.url == Self.videoUploadURL { return videoAnswer(request) }
        guard !reportAnswers.isEmpty else { throw URLError(.timedOut) }
        return reportAnswers.removeFirst()
    }

    private func videoAnswer(_ request: HTTPRequest) -> HTTPResponse {
        if !videoAnswers.isEmpty { return videoAnswers.removeFirst() }
        let offsetHeaders = ["Tus-Resumable": VideoUploadClient.tusVersion, "Upload-Offset": String(videoBytes.count)]
        guard request.method == "PATCH" else {
            return HTTPResponse(statusCode: HTTPStatus.ok, headers: offsetHeaders.merging(["Heardfix-Max-Chunk-Size": String(maxChunkBytes)]) { $1 })
        }
        let chunk = request.body ?? Data()
        guard chunk.count <= maxChunkBytes else { return HTTPResponse(statusCode: HTTPStatus.payloadTooLarge) }
        guard request.headers["Upload-Offset"] == String(videoBytes.count) else {
            return HTTPResponse(statusCode: HTTPStatus.conflict, headers: offsetHeaders)
        }
        videoBytes.append(chunk)
        return HTTPResponse(statusCode: HTTPStatus.noContent, headers: ["Tus-Resumable": VideoUploadClient.tusVersion, "Upload-Offset": String(videoBytes.count)])
    }

    /// The answer a scenario describes, its placeholders filled.
    private static func response(of scenario: JSONValue) throws -> HTTPResponse {
        let headers = (scenario["headers"]?.objectValue ?? [:]).mapValues { filled($0.stringValue ?? "") }
        let body = try scenario["body"].map { try filled($0).encoded() } ?? Data()
        return HTTPResponse(statusCode: try scenario.integer("status"), headers: headers, body: body)
    }

    private static func filled(_ value: JSONValue) -> JSONValue {
        switch value {
        case let .string(text): .string(filled(text))
        case let .array(values): .array(values.map(filled))
        case let .object(fields): .object(fields.mapValues(filled))
        default: value
        }
    }

    private static func filled(_ text: String) -> String {
        switch text {
        case "<url>": videoUploadURL.absoluteString
        case "<seconds>": String(retryAfterSeconds)
        case "<string>": "Some text"
        default: text
        }
    }
}
