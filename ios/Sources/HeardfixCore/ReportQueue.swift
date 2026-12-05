import Foundation

/// An image of a report, as the form gives it.
public struct ReportAttachment: Sendable, Equatable {
    public var data: Data
    /// `jpg`, `jpeg`, `png` or `heic`.
    public var fileExtension: String

    public init(data: Data, fileExtension: String) {
        self.data = data
        self.fileExtension = fileExtension
    }
}

struct QueuedReport: Sendable, Equatable {
    var id: String
    /// The report as it is sent, kept untouched.
    var payload: JSONValue
    var attachmentURLs: [URL]
    var attempts: Int
    var enqueuedAt: Date
    var nextAttemptAt: Date
    /// The last attempt was answered `429`: `nextAttemptAt` holds even at app
    /// start.
    var isRateLimited: Bool
    /// The video the payload declares, nil when it declares none.
    var videoURL: URL?
}

/// The video of a received report, waiting for its upload to `uploadURL`.
struct QueuedVideo: Sendable, Equatable {
    var reportId: String
    var fileURL: URL
    var uploadURL: URL
    /// Failed uploads. The bytes already sent never count: the back office
    /// tells them before each attempt.
    var attempts: Int
    /// When the back office received the report: the video goes 7 days later.
    var receivedAt: Date
    var nextAttemptAt: Date
    var isRateLimited: Bool
}

/// The reports waiting to leave, one folder per report, in the format the
/// appendix of the contract sets and the Flutter plugin 0.4.0 wrote. The
/// entry file is written last: a folder with no entry is an interrupted
/// write, removed when the queue is pruned. Once the back office received a
/// report that declares a video, its folder keeps only the video and its
/// upload entry.
///
/// Not safe to share between threads: its owner, the queue processor, is the
/// only writer.
package struct ReportQueue: Sendable {
    let directory: URL
    private let now: @Sendable () -> Date

    package init(directory: URL, now: @escaping @Sendable () -> Date = Date.init) {
        self.directory = directory
        self.now = now
    }

    private static let entryFileName = "entry.json"
    private static let videoFileName = "video.mp4"
    private static let videoEntryFileName = "video_upload.json"

    /// `videoURL` is the compressed video, moved into the queue. A report that
    /// fails to be queued leaves nothing behind at once: its images may hold
    /// health data, and a folder without its entry is never sent.
    func enqueue(id: String, payload: JSONValue, attachments: [ReportAttachment] = [], videoURL: URL? = nil) throws {
        guard Self.isSafe(id: id) else { throw CocoaError(.fileWriteInvalidFileName) }
        let folder = folderOf(id)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            try write(payload: payload, attachments: attachments, videoURL: videoURL, in: folder)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    private func write(payload: JSONValue, attachments: [ReportAttachment], videoURL: URL?, in folder: URL) throws {
        var attachmentNames: [JSONValue] = []
        for (index, attachment) in attachments.enumerated() {
            let name = "attachment_\(index).\(attachment.fileExtension)"
            try attachment.data.write(to: folder.appendingPathComponent(name))
            attachmentNames.append(.string(name))
        }
        if let videoURL {
            try FileManager.default.moveItem(at: videoURL, to: folder.appendingPathComponent(Self.videoFileName))
        }
        let enqueuedAt = JSONValue.string(IsoTime.utcString(now()))
        try FileEntry.write([
            "payload": payload,
            "attachments": .array(attachmentNames),
            "attempts": 0,
            "enqueued_at": enqueuedAt,
            "next_attempt_at": enqueuedAt,
        ], named: Self.entryFileName, in: folder)
    }

    /// Removes the reports older than 7 days, then the oldest beyond 10.
    /// Returns the ids removed.
    func prune() -> [String] {
        let removed = Self.expired(pending().map { ($0.id, $0.enqueuedAt) }, now: now())
        removed.forEach(remove)
        return removed
    }

    /// Removes the folders with neither a report nor a video entry, left by a
    /// write a crash interrupted: their images may hold health data. Only the
    /// queue processor calls it, never while it queues a report. Returns their
    /// ids.
    func removeInterruptedWrites() -> [String] {
        let interrupted = readFolders { folder -> String? in
            let hasEntry = [Self.entryFileName, Self.videoEntryFileName].contains {
                FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
            }
            return hasEntry ? nil : folder.lastPathComponent
        }
        interrupted.forEach(remove)
        return interrupted
    }

    /// Removes the videos received more than 7 days ago, then the oldest
    /// beyond 10. Returns the ids of their reports.
    func pruneVideos() -> [String] {
        let removed = Self.expired(pendingVideos().map { ($0.reportId, $0.receivedAt) }, now: now())
        removed.forEach(remove)
        return removed
    }

    /// The reports, the next one to attempt first.
    func pending() -> [QueuedReport] {
        readFolders(readEntry).sorted { $0.nextAttemptAt < $1.nextAttemptAt }
    }

    /// The videos, the next one to attempt first.
    func pendingVideos() -> [QueuedVideo] {
        readFolders(readVideoEntry).sorted { $0.nextAttemptAt < $1.nextAttemptAt }
    }

    /// Removes the folder of a report, with its video.
    func remove(_ id: String) {
        try? FileManager.default.removeItem(at: folderOf(id))
    }

    /// Counts a failed attempt and sets when to try again.
    func reschedule(_ report: QueuedReport, nextAttemptAt: Date, isRateLimited: Bool) throws {
        try FileEntry.write([
            "payload": report.payload,
            "attachments": .array(report.attachmentURLs.map { .string($0.lastPathComponent) }),
            "attempts": .integer(Int64(report.attempts + 1)),
            "enqueued_at": .string(IsoTime.utcString(report.enqueuedAt)),
            "next_attempt_at": .string(IsoTime.utcString(nextAttemptAt)),
            "rate_limited": .bool(isRateLimited),
        ], named: Self.entryFileName, in: folderOf(report.id))
    }

    /// The back office received `report`: its folder keeps the video and where
    /// to upload it, and lets the report and its images go.
    func keepVideo(of report: QueuedReport, uploadURL: URL) throws {
        let folder = folderOf(report.id)
        let receivedAt = JSONValue.string(IsoTime.utcString(now()))
        try FileEntry.write([
            "report_id": .string(report.id),
            "upload_url": .string(uploadURL.absoluteString),
            "attempts": 0,
            "received_at": receivedAt,
            "next_attempt_at": receivedAt,
        ], named: Self.videoEntryFileName, in: folder)
        try FileManager.default.removeItem(at: folder.appendingPathComponent(Self.entryFileName))
        for attachment in report.attachmentURLs {
            try? FileManager.default.removeItem(at: attachment)
        }
    }

    /// Counts a failed upload and sets when to try again.
    func rescheduleVideo(_ video: QueuedVideo, nextAttemptAt: Date, isRateLimited: Bool) throws {
        try FileEntry.write([
            "report_id": .string(video.reportId),
            "upload_url": .string(video.uploadURL.absoluteString),
            "attempts": .integer(Int64(video.attempts + 1)),
            "received_at": .string(IsoTime.utcString(video.receivedAt)),
            "next_attempt_at": .string(IsoTime.utcString(nextAttemptAt)),
            "rate_limited": .bool(isRateLimited),
        ], named: Self.videoEntryFileName, in: folderOf(video.reportId))
    }

    /// The ids older than the queue keeps, then the oldest beyond its size.
    private static func expired(_ items: [(id: String, since: Date)], now: Date) -> [String] {
        let expiredBefore = now.addingTimeInterval(-Limits.Queue.maxAge)
        let newestFirst = items.sorted { $0.since > $1.since }
        return newestFirst.enumerated()
            .filter { index, item in index >= Limits.Queue.maxReports || item.since < expiredBefore }
            .map { $0.element.id }
    }

    /// A report id names its folder: letters, digits and dashes only, as a
    /// UUID, never a path out of the queue.
    private static func isSafe(id: String) -> Bool {
        !id.isEmpty && id.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "-") }
    }

    private func folderOf(_ id: String) -> URL {
        directory.appendingPathComponent(id, isDirectory: true)
    }

    /// The folder may go while it is read, e.g. when the app data is cleared:
    /// what was read so far is all there is.
    private func readFolders<Item>(_ read: (URL) -> Item?) -> [Item] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return folders
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .compactMap(read)
    }

    private func readEntry(in folder: URL) -> QueuedReport? {
        guard let entry = FileEntry.read(named: Self.entryFileName, in: folder),
              let payload = entry["payload"],
              let id = payload["id"]?.stringValue,
              let enqueuedAt = entry["enqueued_at"]?.stringValue.flatMap(IsoTime.parse),
              let nextAttemptAt = entry["next_attempt_at"]?.stringValue.flatMap(IsoTime.parse)
        else { return nil }
        let attachments = entry["attachments"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let declaresVideo = payload["video"].map { !$0.isNull } ?? false
        return QueuedReport(
            id: id,
            payload: payload,
            attachmentURLs: attachments.map { folder.appendingPathComponent($0) },
            attempts: Int(entry["attempts"]?.integerValue ?? 0),
            enqueuedAt: enqueuedAt,
            nextAttemptAt: nextAttemptAt,
            isRateLimited: entry["rate_limited"]?.boolValue ?? false,
            videoURL: declaresVideo ? folder.appendingPathComponent(Self.videoFileName) : nil
        )
    }

    private func readVideoEntry(in folder: URL) -> QueuedVideo? {
        guard let entry = FileEntry.read(named: Self.videoEntryFileName, in: folder),
              let reportId = entry["report_id"]?.stringValue,
              let uploadURL = entry["upload_url"]?.stringValue.flatMap(URL.init(string:)),
              let receivedAt = entry["received_at"]?.stringValue.flatMap(IsoTime.parse),
              let nextAttemptAt = entry["next_attempt_at"]?.stringValue.flatMap(IsoTime.parse)
        else { return nil }
        return QueuedVideo(
            reportId: reportId,
            fileURL: folder.appendingPathComponent(Self.videoFileName),
            uploadURL: uploadURL,
            attempts: Int(entry["attempts"]?.integerValue ?? 0),
            receivedAt: receivedAt,
            nextAttemptAt: nextAttemptAt,
            isRateLimited: entry["rate_limited"]?.boolValue ?? false
        )
    }
}
