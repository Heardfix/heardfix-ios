import Foundation

/// What became of a report right after it was sent. `queued`, `rateLimited`
/// and `notAccepted` keep the report, which leaves again later.
public enum SubmissionStatus: String, Sendable {
    case sent
    case queued
    case rateLimited
    case notAccepted
    case failed
    case receptionCeiling
}

/// The queue of the reports, their sending, the upload of their videos, and
/// the done topics of the reports sent. The only writer of the queue and of
/// the sent reports: an actor, so that two flushes never send a report twice.
package actor Outbox {
    private let queue: ReportQueue
    private var sentReports: SentReports
    private let client: ReportClient
    private let videoClient: VideoUploadClient
    private let now: @Sendable () -> Date
    /// Tells the app, in its log, why a report or a video was dropped.
    private let warn: @Sendable (String) -> Void
    /// Writes each attempt and its outcome to the console of the developer.
    private let debugLog: (@Sendable (String) -> Void)?

    private var progressListeners: [String: @Sendable (Double) -> Void] = [:]
    private var running: Task<[String: SendOutcome], Never>?
    private var uploading: Task<Void, Never>?
    private var nextAttempt: Task<Void, Never>?
    private var nextUpload: Task<Void, Never>?

    private static let nanosecondsPerSecond = 1_000_000_000.0

    package init(
        queue: ReportQueue,
        sentReports: SentReports,
        client: ReportClient,
        videoClient: VideoUploadClient,
        now: @escaping @Sendable () -> Date = Date.init,
        warn: @escaping @Sendable (String) -> Void = { _ in },
        debugLog: (@Sendable (String) -> Void)? = nil
    ) {
        self.queue = queue
        self.sentReports = sentReports
        self.client = client
        self.videoClient = videoClient
        self.now = now
        self.warn = warn
        self.debugLog = debugLog
    }

    /// Queues the report, then tries to send it right away. Its video follows
    /// once the back office received it, without holding the returned status.
    /// `onProgress` receives the share of the report and its images sent.
    package func submit(
        id: String,
        payload: JSONValue,
        attachments: [ReportAttachment] = [],
        videoURL: URL? = nil,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> SubmissionStatus {
        if let onProgress { progressListeners[id] = onProgress }
        defer { progressListeners[id] = nil }
        try queue.enqueue(id: id, payload: payload, attachments: attachments, videoURL: videoURL)
        return Self.status(of: await flush()[id])
    }

    /// Sends every due report, one at a time, and returns the outcome of each
    /// one attempted. `ignoreSchedule` also sends the reports waiting for
    /// their backoff, e.g. at app start, never one answered `429` before its
    /// delay. A call made while a flush runs waits for it, then flushes again,
    /// so that a report queued meanwhile leaves too.
    @discardableResult
    package func flush(ignoreSchedule: Bool = false) async -> [String: SendOutcome] {
        let earlierOutcomes = await running?.value ?? [:]
        let flush = running ?? Task {
            let outcomes = await flushReports(ignoreSchedule: ignoreSchedule)
            running = nil
            return outcomes
        }
        running = flush
        return earlierOutcomes.merging(await flush.value) { _, latest in latest }
    }

    /// Uploads every due video, one at a time, with the schedule rules of
    /// `flush`.
    func uploadVideos(ignoreSchedule: Bool = false) async {
        await uploading?.value
        let upload = uploading ?? Task {
            await uploadDueVideos(ignoreSchedule: ignoreSchedule)
            uploading = nil
        }
        uploading = upload
        await upload.value
    }

    /// Completes once the uploads a flush started are done.
    func uploadsSettled() async {
        await uploading?.value
    }

    /// The done topics not told yet, by report. Nil when no check is due, or
    /// when the back office did not answer.
    package func checkDoneTopics() async -> [String: [DoneTopic]]? {
        guard sentReports.isCheckDue, let answer = await client.fetchStatus(ids: sentReports.ids) else { return nil }
        return try? sentReports.record(answer)
    }

    /// The topics count as told: they never show again.
    package func markTold(_ topicsByReport: [String: [DoneTopic]]) throws {
        try sentReports.markTold(topicsByReport)
    }

    /// Cancels the next scheduled attempts, e.g. when the app stops Heardfix.
    package func stop() {
        nextAttempt?.cancel()
        nextUpload?.cancel()
    }

    private func flushReports(ignoreSchedule: Bool) async -> [String: SendOutcome] {
        nextAttempt?.cancel()
        for id in queue.prune() {
            warn("Heardfix report \(id) dropped: queue full or too old")
        }
        for id in queue.removeInterruptedWrites() {
            warn("Heardfix report \(id) dropped: its write was interrupted")
        }
        var outcomes: [String: SendOutcome] = [:]
        for report in queue.pending() where isDue(report.nextAttemptAt, isRateLimited: report.isRateLimited, ignoreSchedule: ignoreSchedule) {
            outcomes[report.id] = await attempt(report)
        }
        nextAttempt = scheduled(at: queue.pending().first?.nextAttemptAt) { outbox in await outbox.flush() }
        uploading = uploading ?? Task {
            await uploadDueVideos(ignoreSchedule: ignoreSchedule)
            uploading = nil
        }
        return outcomes
    }

    private func uploadDueVideos(ignoreSchedule: Bool) async {
        nextUpload?.cancel()
        for id in queue.pruneVideos() {
            warn("Heardfix video of report \(id) dropped: queue full or too old")
        }
        for video in queue.pendingVideos() where isDue(video.nextAttemptAt, isRateLimited: video.isRateLimited, ignoreSchedule: ignoreSchedule) {
            await upload(video)
        }
        nextUpload = scheduled(at: queue.pendingVideos().first?.nextAttemptAt) { outbox in await outbox.uploadVideos() }
    }

    /// What was answered `429` waits for its delay even when `ignoreSchedule`
    /// asks to go early.
    private func isDue(_ nextAttemptAt: Date, isRateLimited: Bool, ignoreSchedule: Bool) -> Bool {
        nextAttemptAt <= now() || (ignoreSchedule && !isRateLimited)
    }

    private func attempt(_ report: QueuedReport) async -> SendOutcome {
        let result = await client.send(report, onProgress: progressListeners[report.id])
        let outcome = RetryPolicy.outcome(of: result, attempt: report.attempts)
        debugLog?(AttemptDescription.report(report.id, result: result, outcome: outcome))
        switch outcome {
        case .delivered:
            received(report, videoUploadURL: result.videoUploadURL)
            keepSent(report.id)
        case let .dropped(statusCode, _):
            warn("Heardfix report \(report.id) dropped: HTTP \(statusCode)")
            queue.remove(report.id)
        case let .retry(later):
            reschedule(later) { try queue.reschedule(report, nextAttemptAt: $0, isRateLimited: later.isRateLimited) }
        }
        return outcome
    }

    /// The report leaves the queue, its video stays until uploaded.
    private func received(_ report: QueuedReport, videoUploadURL: URL?) {
        guard report.videoURL != nil else { return queue.remove(report.id) }
        guard let videoUploadURL else {
            warn("Heardfix video of report \(report.id) dropped: no upload URL")
            return queue.remove(report.id)
        }
        do {
            try queue.keepVideo(of: report, uploadURL: videoUploadURL)
        } catch {
            warn("Heardfix video of report \(report.id) dropped: \(type(of: error))")
            queue.remove(report.id)
        }
    }

    /// The report is received whatever happens here: a failed write only
    /// loses the done topics of this report.
    private func keepSent(_ id: String) {
        do {
            try sentReports.add(id)
        } catch {
            warn("Heardfix could not keep sent report \(id): \(type(of: error))")
        }
    }

    private func upload(_ video: QueuedVideo) async {
        let result = await videoClient.upload(video)
        let outcome = RetryPolicy.videoOutcome(of: result, attempt: video.attempts)
        debugLog?(AttemptDescription.video(video.reportId, result: result, outcome: outcome))
        switch outcome {
        case .delivered:
            queue.remove(video.reportId)
        case let .dropped(statusCode, _):
            warn("Heardfix video of report \(video.reportId) dropped: HTTP \(statusCode)")
            queue.remove(video.reportId)
        case let .retry(later):
            reschedule(later) { try queue.rescheduleVideo(video, nextAttemptAt: $0, isRateLimited: later.isRateLimited) }
        }
    }

    private func reschedule(_ later: RetryLater, write: (Date) throws -> Void) {
        do {
            try write(now().addingTimeInterval(TimeInterval(later.delaySeconds)))
        } catch {
            warn("Heardfix could not reschedule an attempt: \(type(of: error))")
        }
    }

    private func scheduled(at date: Date?, _ attempt: @escaping @Sendable (Outbox) async -> Void) -> Task<Void, Never>? {
        guard let date else { return nil }
        let delay = max(0, date.timeIntervalSince(now()))
        return Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * Self.nanosecondsPerSecond))
            guard !Task.isCancelled, let self else { return }
            await attempt(self)
        }
    }

    private static func status(of outcome: SendOutcome?) -> SubmissionStatus {
        guard let outcome else { return .queued }
        if outcome.isReceptionCeiling { return .receptionCeiling }
        switch outcome {
        case .delivered: return .sent
        case .dropped: return .failed
        case let .retry(later) where later.isRateLimited: return .rateLimited
        case let .retry(later) where later.isAuthenticationRefused: return .notAccepted
        case .retry: return .queued
        }
    }
}
