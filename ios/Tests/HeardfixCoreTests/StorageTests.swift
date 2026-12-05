import Foundation
@testable import HeardfixCore
import XCTest

final class StorageTests: XCTestCase {
    private var directory: URL!
    private let utc = TimeZone(secondsFromGMT: 0)!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("heardfix-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testKeepsTheReportsAndVideosAsTheQueueVectorOfSdkSpecSays() throws {
        let checkedAt = try XCTUnwrap(IsoTime.parse("2026-09-03T10:00:00Z"))
        let uploadURL = try XCTUnwrap(URL(string: "https://heardfix.example.com/video"))
        for testCase in try SdkSpec.cases("vectors/queue.json") {
            let folder = directory.appendingPathComponent(UUID().uuidString)
            let clock = Clock(checkedAt)
            let queue = ReportQueue(directory: folder, now: clock.read)
            let isVideo = try testCase.string("items") == "videos"
            for item in try XCTUnwrap(testCase["queued"]?.arrayValue) {
                let id = try item.string("id")
                clock.set(checkedAt.addingTimeInterval(-TimeInterval(try item.integer("minutes_ago") * 60)))
                let video = directory.appendingPathComponent("\(id).mp4")
                try Data([1]).write(to: video)
                try queue.enqueue(id: id, payload: ["id": .string(id)], videoURL: isVideo ? video : nil)
                if isVideo {
                    try queue.keepVideo(of: XCTUnwrap(queue.pending().first { $0.id == id }), uploadURL: uploadURL)
                }
            }
            clock.set(checkedAt)
            _ = isVideo ? queue.pruneVideos() : queue.prune()

            let kept = isVideo ? queue.pendingVideos().map(\.reportId) : queue.pending().map(\.id)
            let expected = try XCTUnwrap(testCase["kept"]?.arrayValue).compactMap(\.stringValue)
            XCTAssertEqual(Set(kept), Set(expected), testCase.name)
        }
    }

    func testKeepsThePayloadOfAQueuedReportUntouched() throws {
        let queue = ReportQueue(directory: directory, now: Date.init)
        let payload: JSONValue = ["id": "a", "flag": false, "count": 3, "seconds": 61.5, "missing": nil, "nested": ["list": [1, "two"]]]
        try queue.enqueue(id: "a", payload: payload, attachments: [ReportAttachment(data: Data([7]), fileExtension: "png")])

        try queue.reschedule(XCTUnwrap(queue.pending().first), nextAttemptAt: Date(), isRateLimited: true)

        let report = try XCTUnwrap(queue.pending().first)
        XCTAssertEqual(report.payload, payload)
        XCTAssertEqual(report.attempts, 1)
        XCTAssertTrue(report.isRateLimited)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(report.attachmentURLs.first)), Data([7]))
    }

    func testLeavesNoImageOnTheDeviceWhenAReportCannotBeQueued() throws {
        let queue = ReportQueue(directory: directory, now: Date.init)
        let deletedVideo = directory.appendingPathComponent("deleted.mp4")

        XCTAssertThrowsError(try queue.enqueue(id: "a", payload: ["id": "a"], attachments: [ReportAttachment(data: Data([7]), fileExtension: "png")], videoURL: deletedVideo))

        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("a").path), "a report holds health data")
    }

    func testRefusesAReportIdThatIsAPath() throws {
        let queue = ReportQueue(directory: directory, now: Date.init)

        XCTAssertThrowsError(try queue.enqueue(id: "../outside", payload: ["id": "../outside"]))

        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.deletingLastPathComponent().appendingPathComponent("outside").path))
    }

    func testRemovesTheFolderOfAnInterruptedWriteAndKeepsTheOthers() throws {
        let queue = ReportQueue(directory: directory, now: Date.init)
        let interrupted = directory.appendingPathComponent("a", isDirectory: true)
        try FileManager.default.createDirectory(at: interrupted, withIntermediateDirectories: true)
        try Data([7]).write(to: interrupted.appendingPathComponent("attachment_0.png"))
        let video = directory.appendingPathComponent("compressed.mp4")
        try Data([1]).write(to: video)
        try queue.enqueue(id: "b", payload: ["id": "b"], videoURL: video)
        try queue.keepVideo(of: XCTUnwrap(queue.pending().first), uploadURL: XCTUnwrap(URL(string: "https://heardfix.example.com/video")))
        try queue.enqueue(id: "c", payload: ["id": "c"])

        XCTAssertEqual(queue.removeInterruptedWrites(), ["a"])

        XCTAssertFalse(FileManager.default.fileExists(atPath: interrupted.path), "its images may hold health data")
        XCTAssertEqual(queue.pendingVideos().map(\.reportId), ["b"])
        XCTAssertEqual(queue.pending().map(\.id), ["c"])
    }

    func testKeepsTheSentReportsAndTellsTheDoneTopicsAsSdkSpecSays() throws {
        let now = try XCTUnwrap(IsoTime.parse("2026-09-03T12:00:00Z"))
        for testCase in try SdkSpec.cases("vectors/done-topics.json") {
            let file = directory.appendingPathComponent(UUID().uuidString).appendingPathComponent("sent_reports.json")
            try write(stored: testCase.required("stored"), to: file, now: now)

            var sentReports = SentReports.load(file: file, calendar: calendar, now: { now })

            XCTAssertEqual(sentReports.ids, try XCTUnwrap(testCase["ids"]?.arrayValue).compactMap(\.stringValue), testCase.name)
            XCTAssertEqual(sentReports.isCheckDue, testCase["check_due"]?.boolValue, testCase.name)
            guard let answer = testCase["answer"] else { continue }
            let untold = try sentReports.record(XCTUnwrap(ReportStatusAnswer(answer)))
            XCTAssertEqual(JSONValue.object(untold.mapValues { .array($0.map { .integer($0.id) }) }), try testCase.required("untold"), testCase.name)
            let saved = try JSONValue.decode(Data(contentsOf: file))
            let told = try XCTUnwrap(saved["reports"]?.arrayValue).map { report in
                (report["id"]?.stringValue ?? "", report["told_topic_ids"] ?? .null)
            }
            XCTAssertEqual(JSONValue.object(Dictionary(uniqueKeysWithValues: told)), try testCase.required("told_topic_ids"), testCase.name)
        }
    }

    func testReadsTheQueueThePlugin040Wrote() throws {
        let expected = try SdkSpec.json("state/flutter-0.4.0.json").required("queue")
        let queue = ReportQueue(directory: try copyOfTheState().appendingPathComponent("queue"))

        let reports = try queue.pending().map { report -> JSONValue in
            [
                "id": .string(report.id),
                "payload": report.payload,
                "attachments": .array(try report.attachmentURLs.map { url in
                    ["file": .string(url.lastPathComponent), "base64": .string(try Data(contentsOf: url).base64EncodedString())]
                }),
                "attempts": .integer(Int64(report.attempts)),
                "enqueued_at": .string(IsoTime.utcString(report.enqueuedAt)),
                "next_attempt_at": .string(IsoTime.utcString(report.nextAttemptAt)),
                "rate_limited": .bool(report.isRateLimited),
            ]
        }
        XCTAssertEqual(.array(reports), try withUtcDates(expected.required("reports"), keys: ["enqueued_at", "next_attempt_at"]))
    }

    func testReadsTheVideosThePlugin040LeftToUpload() throws {
        let expected = try SdkSpec.json("state/flutter-0.4.0.json").required("queue")
        let queue = ReportQueue(directory: try copyOfTheState().appendingPathComponent("queue"))

        let videos = try queue.pendingVideos().map { video -> JSONValue in
            [
                "report_id": .string(video.reportId),
                "upload_url": .string(video.uploadURL.absoluteString),
                "size_bytes": .integer(Int64(try Data(contentsOf: video.fileURL).count)),
                "attempts": .integer(Int64(video.attempts)),
                "received_at": .string(IsoTime.utcString(video.receivedAt)),
                "next_attempt_at": .string(IsoTime.utcString(video.nextAttemptAt)),
                "rate_limited": .bool(video.isRateLimited),
            ]
        }
        XCTAssertEqual(.array(videos), try withUtcDates(expected.required("videos"), keys: ["received_at", "next_attempt_at"]))
    }

    func testIgnoresAReportThePlugin040StoppedWriting() throws {
        let expected = try SdkSpec.json("state/flutter-0.4.0.json").required("queue")
        let state = try copyOfTheState()
        let queue = ReportQueue(directory: state.appendingPathComponent("queue"))
        let interrupted = try XCTUnwrap(expected["interrupted"]?.arrayValue).compactMap(\.stringValue)

        for id in interrupted {
            XCTAssertTrue(FileManager.default.fileExists(atPath: state.appendingPathComponent("queue/\(id)").path))
        }
        let read = queue.pending().map(\.id) + queue.pendingVideos().map(\.reportId)
        XCTAssertTrue(Set(read).isDisjoint(with: interrupted))
    }

    func testReadsTheSentReportsThePlugin040Kept() throws {
        let expected = try SdkSpec.json("state/flutter-0.4.0.json").required("sent_reports")
        let checkedAt = try XCTUnwrap(IsoTime.parse(try expected.string("checked_at")))
        let stored = try XCTUnwrap(expected["reports"]?.arrayValue)

        var sentReports = SentReports.load(
            file: try copyOfTheState().appendingPathComponent("sent_reports.json"),
            calendar: calendar,
            now: { checkedAt.addingTimeInterval(60) }
        )

        XCTAssertEqual(sentReports.ids, stored.compactMap { $0["id"]?.stringValue })
        XCTAssertFalse(sentReports.isCheckDue)
        let toldTopicIds = stored.flatMap { $0["told_topic_ids"]?.arrayValue ?? [] }.compactMap(\.integerValue)
        let untold = try sentReports.record(ReportStatusAnswer(
            doneTopicsByReport: Dictionary(uniqueKeysWithValues: sentReports.ids.map { id in
                (id, toldTopicIds.map { DoneTopic(id: $0, kind: .bug) })
            }),
            unknownIds: []
        ))
        XCTAssertTrue(untold.values.allSatisfy(\.isEmpty))
    }

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar
    }

    private func copyOfTheState() throws -> URL {
        let state = directory.appendingPathComponent("state")
        try FileManager.default.copyItem(at: SdkSpec.directory.appendingPathComponent("state/flutter-0.4.0"), to: state)
        return state
    }

    /// The dates of the state file, as the queue writes them back.
    private func withUtcDates(_ items: JSONValue, keys: Set<String>) throws -> JSONValue {
        .array(try XCTUnwrap(items.arrayValue).map { item in
            var fields = try XCTUnwrap(item.objectValue)
            for key in keys {
                let date = try XCTUnwrap(fields[key]?.stringValue.flatMap(IsoTime.parse))
                fields[key] = .string(IsoTime.utcString(date))
            }
            return .object(fields)
        })
    }

    private func write(stored: JSONValue, to file: URL, now: Date) throws {
        let secondsPerDay = 86400.0
        func daysAgo(_ days: Int) -> JSONValue { .string(IsoTime.utcString(now.addingTimeInterval(-Double(days) * secondsPerDay))) }
        let reports: [JSONValue] = try XCTUnwrap(stored["reports"]?.arrayValue).map { report in
            ["id": report["id"] ?? .null, "sent_at": daysAgo(try report.integer("sent_days_ago")), "told_topic_ids": report["told_topic_ids"] ?? .null]
        }
        let checkedAt = stored["checked_days_ago"]?.integerValue.map { daysAgo(Int($0)) } ?? .null
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONValue.object(["reports": .array(reports), "checked_at": checkedAt]).encoded().write(to: file)
    }
}

/// A clock the test moves.
final class Clock: @unchecked Sendable {
    private var date: Date
    private let lock = NSLock()

    init(_ date: Date) { self.date = date }

    func set(_ date: Date) { lock.lock(); self.date = date; lock.unlock() }

    @Sendable func read() -> Date { lock.lock(); defer { lock.unlock() }; return date }
}
