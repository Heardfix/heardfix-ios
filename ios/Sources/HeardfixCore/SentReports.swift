import Foundation

/// A bug fixed or a feature built that holds a report sent from this device:
/// only the public texts the team wrote for the users, never a report.
public struct DoneTopic: Sendable, Equatable, Identifiable {
    public var id: Int64
    public var kind: ReportKind
    public var title: String?
    public var description: String?

    public init(id: Int64, kind: ReportKind, title: String? = nil, description: String? = nil) {
        self.id = id
        self.kind = kind
        self.title = title
        self.description = description
    }

    init?(_ json: JSONValue) {
        guard let id = json["id"]?.integerValue,
              let kind = json["kind"]?.stringValue.flatMap(ReportKind.init(rawValue:))
        else { return nil }
        self.init(id: id, kind: kind, title: json["title"]?.stringValue, description: json["description"]?.stringValue)
    }
}

/// The answer of `POST /api/heardfix/v1/reports/status`.
struct ReportStatusAnswer: Sendable, Equatable {
    var doneTopicsByReport: [String: [DoneTopic]]
    /// Never received, purged, erased or sent to another app.
    var unknownIds: [String]

    init(doneTopicsByReport: [String: [DoneTopic]], unknownIds: [String]) {
        self.doneTopicsByReport = doneTopicsByReport
        self.unknownIds = unknownIds
    }

    init?(_ json: JSONValue) {
        guard let reports = json["reports"]?.objectValue, let unknown = json["unknown"]?.arrayValue else { return nil }
        doneTopicsByReport = reports.mapValues { status in
            (status["done_topics"]?.arrayValue ?? []).compactMap(DoneTopic.init)
        }
        unknownIds = unknown.compactMap(\.stringValue)
    }
}

/// The reports the back office received from this device, with the done
/// topics already told for each, so that a reporter without an email still
/// hears that their problem is fixed. Written whole after each change.
package struct SentReports: Sendable {
    private(set) var reports: [SentReport]
    private(set) var checkedAt: Date?
    private let file: URL
    private let now: @Sendable () -> Date
    /// Holds the time zone of the device: "once a day" and "13 months" are
    /// days of its calendar.
    private let calendar: Calendar

    struct SentReport: Sendable, Equatable {
        var id: String
        var sentAt: Date
        var toldTopicIds: [Int64]
    }

    /// A damaged file starts over empty, after `onDamaged`: the reporter only
    /// misses the topics of the reports it held, and can still report.
    /// `onDamaged` never receives the file, whose ids prove who reported.
    package static func load(
        file: URL,
        calendar: Calendar,
        now: @escaping @Sendable () -> Date = Date.init,
        onDamaged: (Error) -> Void = { _ in }
    ) -> SentReports {
        var sentReports = SentReports(reports: [], checkedAt: nil, file: file, now: now, calendar: calendar)
        guard FileManager.default.fileExists(atPath: file.path) else { return sentReports }
        guard let json = FileEntry.read(file), let stored = json["reports"]?.arrayValue else {
            onDamaged(CocoaError(.fileReadCorruptFile))
            return sentReports
        }
        sentReports.reports = stored.compactMap(Self.sentReport)
        sentReports.checkedAt = json["checked_at"]?.stringValue.flatMap(IsoTime.parse)
        // Written at once: an expired id leaves the device even when no check
        // is due any more. A failed write waits for the next change.
        if sentReports.forgetExpired() { try? sentReports.save() }
        return sentReports
    }

    var ids: [String] { reports.map(\.id) }

    /// At most once a day, and only with a report to ask about.
    var isCheckDue: Bool {
        let checkedToday = checkedAt.map { calendar.isDate($0, inSameDayAs: now()) } ?? false
        return !reports.isEmpty && !checkedToday
    }

    mutating func add(_ id: String) throws {
        reports.removeAll { $0.id == id }
        reports.append(SentReport(id: id, sentAt: now(), toldTopicIds: []))
        forgetExpired()
        try save()
    }

    /// Forgets the unknown ids, counts the check of the day, and returns the
    /// done topics not told yet, by report.
    mutating func record(_ answer: ReportStatusAnswer) throws -> [String: [DoneTopic]] {
        // Once per device: a report grouped later into a topic already told
        // does not tell it again, even in the answer that forgets the first.
        let toldTopicIds = Set(reports.flatMap(\.toldTopicIds))
        let unknownIds = Set(answer.unknownIds)
        reports.removeAll { unknownIds.contains($0.id) }
        checkedAt = now()
        var untold: [String: [DoneTopic]] = [:]
        for index in reports.indices {
            let doneTopics = answer.doneTopicsByReport[reports[index].id] ?? []
            let alreadyTold = doneTopics.map(\.id).filter(toldTopicIds.contains)
            reports[index].toldTopicIds.append(contentsOf: alreadyTold.filter { !reports[index].toldTopicIds.contains($0) })
            untold[reports[index].id] = doneTopics.filter { !toldTopicIds.contains($0.id) }
        }
        try save()
        return untold
    }

    /// Written when the topics show: a topic reopened then closed again is
    /// never told twice.
    mutating func markTold(_ topicsByReport: [String: [DoneTopic]]) throws {
        for index in reports.indices {
            for topic in topicsByReport[reports[index].id] ?? [] where !reports[index].toldTopicIds.contains(topic.id) {
                reports[index].toldTopicIds.append(topic.id)
            }
        }
        try save()
    }

    /// The oldest come first: beyond the 100 latest, they go. True when a
    /// report went.
    @discardableResult
    private mutating func forgetExpired() -> Bool {
        let count = reports.count
        let startOfToday = calendar.startOfDay(for: now())
        if let expiredBefore = calendar.date(byAdding: .month, value: -Limits.SentReports.retentionMonths, to: startOfToday) {
            reports.removeAll { $0.sentAt < expiredBefore }
        }
        reports.removeFirst(max(0, reports.count - Limits.SentReports.maxReports))
        return reports.count < count
    }

    private func save() throws {
        let stored: [JSONValue] = reports.map { report in
            [
                "id": .string(report.id),
                "sent_at": .string(IsoTime.utcString(report.sentAt)),
                "told_topic_ids": .array(report.toldTopicIds.map(JSONValue.integer)),
            ]
        }
        try FileEntry.write(
            ["reports": .array(stored), "checked_at": JSONValue(checkedAt.map(IsoTime.utcString))],
            named: file.lastPathComponent,
            in: file.deletingLastPathComponent()
        )
    }

    private static func sentReport(_ json: JSONValue) -> SentReport? {
        guard let id = json["id"]?.stringValue, let sentAt = json["sent_at"]?.stringValue.flatMap(IsoTime.parse) else { return nil }
        return SentReport(id: id, sentAt: sentAt, toldTopicIds: json["told_topic_ids"]?.arrayValue?.compactMap(\.integerValue) ?? [])
    }
}
