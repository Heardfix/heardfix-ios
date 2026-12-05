import Foundation
@testable import Heardfix
@testable import HeardfixCore
import XCTest

/// Sends through URLSession to a real back office, e.g. one running on your
/// computer: the multipart body and the tus upload, which the fakes of the
/// other tests only imitate. Skipped unless both variables name a back office
/// and the key of one of its apps:
///
///     HEARDFIX_LIVE_ENDPOINT=http://localhost:8000 HEARDFIX_LIVE_APP_KEY=<app key> swift test --filter LiveBackOfficeTests
final class LiveBackOfficeTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("heardfix-live-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testSendsAReportWithAnImageAndAVideoTheBackOfficeKeeps() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let endpoint = environment["HEARDFIX_LIVE_ENDPOINT"].flatMap(URL.init(string:)), let appKey = environment["HEARDFIX_LIVE_APP_KEY"] else {
            throw XCTSkip("Set HEARDFIX_LIVE_ENDPOINT and HEARDFIX_LIVE_APP_KEY to send to a real back office")
        }
        let video = folder.appendingPathComponent("source.mov")
        try await SampleVideo.write(to: video, width: 1280, height: 720, framesPerSecond: 30, seconds: 2)
        let compressed = folder.appendingPathComponent("compressed.mp4")
        try await VideoCompressor.compress(video, to: compressed)
        let size = try XCTUnwrap(FileManager.default.attributesOfItem(atPath: compressed.path)[.size] as? Int)
        let attempts = Attempts()
        let transport = URLSessionTransport()
        let queue = ReportQueue(directory: folder.appendingPathComponent("queue"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let outbox = Outbox(
            queue: queue,
            sentReports: SentReports.load(file: folder.appendingPathComponent("sent_reports.json"), calendar: calendar),
            client: ReportClient(endpoint: endpoint, appKey: appKey, transport: transport),
            videoClient: VideoUploadClient(transport: transport),
            debugLog: attempts.add
        )
        let id = UUID().uuidString.lowercased()
        let report = Report(
            id: id, kind: .bug, title: "Live test of the iOS SDK", description: "Sent by LiveBackOfficeTests, with an image and a video.",
            email: nil, createdAt: Date(), trigger: .button,
            context: DeviceContext(appVersion: "0.1.0", buildNumber: "1", platform: "ios", osVersion: "iOS 18.5", deviceModel: "iPhone 16", locale: "fr-FR", installationId: UUID().uuidString.lowercased()),
            diagnostics: Diagnostics(logs: [LogEntry(at: Date(), level: .info, message: "Live test")]),
            video: ReportVideo(path: compressed.path, sizeBytes: size, durationMilliseconds: 2000)
        )
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==")!

        let status = try await outbox.submit(
            id: id,
            payload: report.payload(sdk: "ios/\(Heardfix.version)", timeZone: .current),
            attachments: [ReportAttachment(data: png, fileExtension: "png")],
            videoURL: compressed
        )
        await outbox.uploadsSettled()
        await outbox.stop()

        XCTAssertEqual(status, .sent, attempts.lines.joined(separator: "\n"))
        XCTAssertTrue(queue.pendingVideos().isEmpty, attempts.lines.joined(separator: "\n"))
        print("Heardfix live report \(id): \(attempts.lines.joined(separator: " | "))")
    }
}

private final class Attempts: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [String] = []

    var lines: [String] { lock.lock(); defer { lock.unlock() }; return all }

    @Sendable func add(_ line: String) { lock.lock(); all.append(line); lock.unlock() }
}
