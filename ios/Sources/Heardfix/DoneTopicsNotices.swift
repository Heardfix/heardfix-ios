import Foundation
import HeardfixCore

/// Where the done topics of the reports sent come from, which tests replace.
protocol DoneTopicsSource: Sendable {
    /// The topics not told yet, by report; nil when no check is due, or when
    /// the back office did not answer.
    func checkDoneTopics() async -> [String: [DoneTopic]]?
    /// The topics count as told: they never show again.
    func markTold(_ topicsByReport: [String: [DoneTopic]]) async throws
}

extension Outbox: DoneTopicsSource {}

/// Tells the reporter, once per topic, that a topic of their reports is done:
/// the back office cannot email a reporter without an email. Asks once the
/// queue left at start, at most once a day, and shows unless paused.
@MainActor
public final class DoneTopicsNotices {
    /// Shows the topics, e.g. in a sheet of HeardfixUI or a banner of the app.
    public var present: (([DoneTopic]) -> Void)? {
        didSet { showWhenPossible() }
    }

    /// Whether `present` can show the topics now: HeardfixUI needs a window
    /// on screen. The topics wait until it can.
    public var canPresent: () -> Bool = { true }

    private let source: DoneTopicsSource
    private let warn: @Sendable (String) -> Void
    private var untold: [String: [DoneTopic]] = [:]
    private var pauses = 0
    private var isShowing = false

    nonisolated init(source: DoneTopicsSource, warn: @escaping @Sendable (String) -> Void = { _ in }) {
        self.source = source
        self.warn = warn
    }

    /// Holds the message back, e.g. on a splash screen, a sign in or a
    /// breathing session. Each call needs its `resume`.
    public func pause() {
        pauses += 1
    }

    /// Shows what was held back, once every `pause` is resumed.
    public func resume() {
        pauses = max(0, pauses - 1)
        showWhenPossible()
    }

    /// The presented topics are closed: the next ones may show.
    public func dismissed() {
        isShowing = false
        showWhenPossible()
    }

    /// Shows the topics that waited for `canPresent`, e.g. once the app is
    /// active again.
    package func presentPending() {
        showWhenPossible()
    }

    /// Asks the back office, once the queue that `queueFlushed` sends left: a
    /// report queued offline and sent at start counts.
    func check(after queueFlushed: @escaping @Sendable () async -> Void) async {
        await queueFlushed()
        guard let found = await source.checkDoneTopics() else { return }
        untold = found
        showWhenPossible()
    }

    /// The topics count as told before they show: a crash while they show
    /// never shows them twice. Paused or hidden while they were kept told,
    /// they wait for the next chance, in this run of the app.
    private func showWhenPossible() {
        let hasUntold = untold.values.contains { !$0.isEmpty }
        guard pauses == 0, !isShowing, hasUntold, present != nil, canPresent() else { return }
        let shown = untold
        untold = [:]
        isShowing = true
        Task {
            do {
                try await source.markTold(shown)
            } catch {
                warn("Heardfix could not keep the done topics told: \(type(of: error))")
                isShowing = false
                return
            }
            guard pauses == 0, canPresent(), let present else {
                untold.merge(shown) { waiting, _ in waiting }
                isShowing = false
                return
            }
            present(Self.distinct(shown))
        }
    }

    /// Two reports of the same topic tell it once.
    static func distinct(_ byReport: [String: [DoneTopic]]) -> [DoneTopic] {
        var seen = Set<Int64>()
        return byReport.keys.sorted().flatMap { byReport[$0] ?? [] }.filter { seen.insert($0.id).inserted }
    }
}
