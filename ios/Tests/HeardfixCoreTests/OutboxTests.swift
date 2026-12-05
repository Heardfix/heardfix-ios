import Foundation
@testable import HeardfixCore
import XCTest

final class OutboxTests: XCTestCase {
    private var directory: URL!
    private let endpoint = URL(string: "https://heardfix.example.com")!
    private let appKey = "hf_0123456789abcdef0123456789abcdef"
    private let now = IsoTime.parse("2026-09-03T08:15:00Z")!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("heardfix-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testTellsTheUserWhatBecameOfTheReportAfterEachScenarioOfSdkSpec() async throws {
        let expectations: [(scenario: String, status: SubmissionStatus, isKept: Bool)] = [
            ("received", .sent, false),
            ("received_again", .sent, false),
            ("invalid", .failed, false),
            ("authentication_refused", .notAccepted, true),
            ("unknown_app_key", .failed, false),
            ("attachment_too_large", .failed, false),
            ("rate_limited", .rateLimited, true),
            ("reception_ceiling_free_plan", .receptionCeiling, false),
            ("reception_ceiling_paid_plan", .receptionCeiling, true),
            ("storage_ceiling", .receptionCeiling, false),
        ]
        for expected in expectations {
            let backOffice = FakeBackOffice()
            try await backOffice.answerReports([expected.scenario])
            let (outbox, queue) = makeOutbox(backOffice, folder: expected.scenario)

            let status = try await outbox.submit(id: "report", payload: payload("report"))

            XCTAssertEqual(status, expected.status, expected.scenario)
            XCTAssertEqual(queue.pending().map(\.id), expected.isKept ? ["report"] : [], expected.scenario)
            await outbox.stop()
        }
    }

    func testSendsTheReportWithItsKeyItsIdempotencyKeyAndItsImages() async throws {
        let backOffice = FakeBackOffice()
        try await backOffice.answerReports(["received"])
        let authentication = Authentication(requestHeaders: { ["Authorization": "Bearer token"] }, appCheckToken: { "app-check-token" })
        let (outbox, _) = makeOutbox(backOffice, authentication: authentication)
        let image = Data([0x89, 0x50, 0x4E, 0x47])

        _ = try await outbox.submit(id: "report", payload: payload("report"), attachments: [ReportAttachment(data: image, fileExtension: "png")])

        let request = try await XCTUnwrapAsync(await backOffice.requests.first)
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.url.absoluteString, "https://heardfix.example.com/api/heardfix/v1/reports")
        XCTAssertEqual(request.headers["X-Heardfix-App"], appKey)
        XCTAssertEqual(request.headers["Idempotency-Key"], "report")
        XCTAssertEqual(request.headers["Accept"], "application/json")
        XCTAssertEqual(request.headers["Authorization"], "Bearer token")
        XCTAssertEqual(request.headers["X-Firebase-AppCheck"], "app-check-token")
        let body = String(decoding: try XCTUnwrap(request.body), as: UTF8.self)
        XCTAssertTrue(body.contains("name=\"payload\"\r\n\r\n{\"id\":\"report\"}\r\n"))
        XCTAssertTrue(body.contains("name=\"attachments[]\"; filename=\"attachment_0.png\"\r\nContent-Type: image/png"))
        XCTAssertTrue(try XCTUnwrap(request.headers["Content-Type"]).hasPrefix("multipart/form-data; boundary="))
    }

    func testKeepsTheReportAndRetriesAfterTheDelayOfA429() async throws {
        let backOffice = FakeBackOffice()
        try await backOffice.answerReports(["rate_limited"])
        let (outbox, queue) = makeOutbox(backOffice)

        _ = try await outbox.submit(id: "report", payload: payload("report"))

        let report = try XCTUnwrap(queue.pending().first)
        XCTAssertEqual(report.attempts, 1)
        XCTAssertTrue(report.isRateLimited)
        XCTAssertEqual(report.nextAttemptAt, now.addingTimeInterval(TimeInterval(FakeBackOffice.retryAfterSeconds)))
        // At app start, a report answered 429 still waits for its delay.
        let outcomes = await outbox.flush(ignoreSchedule: true)
        XCTAssertTrue(outcomes.isEmpty)
        await outbox.stop()
    }

    func testQueuesTheReportOffline() async throws {
        let backOffice = FakeBackOffice()
        await backOffice.goOffline()
        let (outbox, queue) = makeOutbox(backOffice)

        let status = try await outbox.submit(id: "report", payload: payload("report"))

        XCTAssertEqual(status, .queued)
        XCTAssertEqual(queue.pending().first?.nextAttemptAt, now.addingTimeInterval(TimeInterval(Limits.Retry.firstDelaySeconds)))
        await outbox.stop()
    }

    func testRemovesTheFolderOfAnInterruptedWriteWhenItFlushes() async throws {
        let (outbox, queue) = makeOutbox(FakeBackOffice())
        let interrupted = queue.directory.appendingPathComponent("interrupted", isDirectory: true)
        try FileManager.default.createDirectory(at: interrupted, withIntermediateDirectories: true)
        try Data([7]).write(to: interrupted.appendingPathComponent("attachment_0.png"))

        await outbox.flush()

        XCTAssertFalse(FileManager.default.fileExists(atPath: interrupted.path))
        await outbox.stop()
    }

    func testUploadsTheVideoOfAReceivedReportInChunksTheBackOfficeAnnounces() async throws {
        let announcedChunkBytes = 1000
        let backOffice = FakeBackOffice(maxChunkBytes: announcedChunkBytes)
        try await backOffice.answerReports(["received_with_video"])
        let (outbox, queue) = makeOutbox(backOffice)
        let video = Data((0 ..< 2500).map { UInt8($0 % 251) })
        let videoURL = directory.appendingPathComponent("compressed.mp4")
        try video.write(to: videoURL)

        let status = try await outbox.submit(id: "report", payload: payload("report", declaresVideo: true), videoURL: videoURL)
        await outbox.uploadsSettled()

        XCTAssertEqual(status, .sent)
        let uploaded = await backOffice.videoBytes
        XCTAssertEqual(uploaded, video)
        let patches = await backOffice.requests.filter { $0.method == "PATCH" }
        XCTAssertEqual(patches.map { $0.body?.count }, [1000, 1000, 500])
        XCTAssertEqual(patches.first?.headers["Content-Type"], "application/offset+octet-stream")
        XCTAssertEqual(patches.last?.headers["Upload-Offset"], "2000")
        XCTAssertTrue(queue.pendingVideos().isEmpty)
        XCTAssertTrue(queue.pending().isEmpty)
        await outbox.stop()
    }

    func testDropsTheVideoWhoseSignatureExpired() async throws {
        let backOffice = FakeBackOffice()
        try await backOffice.answerReports(["received_with_video"])
        try await backOffice.answerVideo(["invalid_signature"])
        let (outbox, queue) = makeOutbox(backOffice)
        let videoURL = directory.appendingPathComponent("compressed.mp4")
        try Data([1, 2, 3]).write(to: videoURL)

        _ = try await outbox.submit(id: "report", payload: payload("report", declaresVideo: true), videoURL: videoURL)
        await outbox.uploadsSettled()

        XCTAssertTrue(queue.pendingVideos().isEmpty)
        await outbox.stop()
    }

    func testStopsSendingTheVideoWhenTheBackOfficeAdvertisesChunksOfNoByte() async throws {
        let backOffice = FakeBackOffice(maxChunkBytes: 0)
        try await backOffice.answerReports(["received_with_video"])
        let (outbox, _) = makeOutbox(backOffice)
        let videoURL = directory.appendingPathComponent("compressed.mp4")
        try Data([1, 2, 3]).write(to: videoURL)
        let fewRequests = 5

        _ = try await outbox.submit(id: "report", payload: payload("report", declaresVideo: true), videoURL: videoURL)
        await outbox.uploadsSettled()

        let requestCount = await backOffice.requests.count
        XCTAssertLessThan(requestCount, fewRequests, "an offset that never moves ends the attempt")
        await outbox.stop()
    }

    func testResumesTheVideoLaterWhenTheBackOfficeAcceptsAChunkWithoutMovingTheOffset() async throws {
        let backOffice = FakeBackOffice()
        try await backOffice.answerReports(["received_with_video"])
        try await backOffice.answerVideo(["offset", "offset"])
        let (outbox, queue) = makeOutbox(backOffice)
        let videoURL = directory.appendingPathComponent("compressed.mp4")
        try Data([1, 2, 3]).write(to: videoURL)

        _ = try await outbox.submit(id: "report", payload: payload("report", declaresVideo: true), videoURL: videoURL)
        await outbox.uploadsSettled()

        let video = try XCTUnwrap(queue.pendingVideos().first)
        XCTAssertEqual(video.attempts, 1)
        await outbox.stop()
    }

    func testResumesTheVideoLaterWhenTheBackOfficeRefusesTheOffsetItGives() async throws {
        let backOffice = FakeBackOffice()
        try await backOffice.answerReports(["received_with_video"])
        try await backOffice.answerVideo(["offset", "offset_conflict", "offset_conflict"])
        let (outbox, queue) = makeOutbox(backOffice)
        let videoURL = directory.appendingPathComponent("compressed.mp4")
        try Data([1, 2, 3]).write(to: videoURL)

        _ = try await outbox.submit(id: "report", payload: payload("report", declaresVideo: true), videoURL: videoURL)
        await outbox.uploadsSettled()

        let video = try XCTUnwrap(queue.pendingVideos().first)
        XCTAssertEqual(video.attempts, 1)
        XCTAssertEqual(video.nextAttemptAt, now.addingTimeInterval(TimeInterval(Limits.Retry.firstDelaySeconds)))
        await outbox.stop()
    }

    func testAsksTheDoneTopicsOfTheReportsSentAndForgetsTheUnknownOnes() async throws {
        let backOffice = FakeBackOffice()
        try await backOffice.answerReports(["received", "status"])
        let (outbox, _) = makeOutbox(backOffice)
        let received = "6f1c2a4e-1b2c-4d5e-8f90-123456789abc"
        _ = try await outbox.submit(id: received, payload: payload(received))

        let untold = await outbox.checkDoneTopics()

        XCTAssertEqual(untold, [received: []])
        let statusRequest = try await XCTUnwrapAsync(await backOffice.requests.last)
        XCTAssertEqual(statusRequest.url.absoluteString, "https://heardfix.example.com/api/heardfix/v1/reports/status")
        XCTAssertEqual(try JSONValue.decode(XCTUnwrap(statusRequest.body)), ["ids": [.string(received)]])
        // Once a day.
        let again = await outbox.checkDoneTopics()
        XCTAssertNil(again)
        await outbox.stop()
    }

    private func makeOutbox(_ backOffice: FakeBackOffice, folder: String = "state", authentication: Authentication = Authentication()) -> (Outbox, ReportQueue) {
        let now = now
        let state = directory.appendingPathComponent(folder)
        let queue = ReportQueue(directory: state.appendingPathComponent("queue"), now: { now })
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let outbox = Outbox(
            queue: queue,
            sentReports: SentReports.load(file: state.appendingPathComponent("sent_reports.json"), calendar: calendar, now: { now }),
            client: ReportClient(endpoint: endpoint, appKey: appKey, authentication: authentication, transport: backOffice),
            videoClient: VideoUploadClient(transport: backOffice),
            now: { now }
        )
        return (outbox, queue)
    }

    private func payload(_ id: String, declaresVideo: Bool = false) -> JSONValue {
        guard declaresVideo else { return ["id": .string(id)] }
        return ["id": .string(id), "video": ["size_bytes": 3, "duration_seconds": 1.5, "mime_type": "video/mp4"]]
    }
}

func XCTUnwrapAsync<T>(_ value: @autoclosure () async throws -> T?, file: StaticString = #filePath, line: UInt = #line) async throws -> T {
    let unwrapped = try await value()
    return try XCTUnwrap(unwrapped, file: file, line: line)
}
