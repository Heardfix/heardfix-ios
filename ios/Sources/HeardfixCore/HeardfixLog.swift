import Foundation

/// The latest log lines, errors and Sentry event ids, which the app feeds and
/// each report carries. Safe to feed from any thread.
package final class HeardfixLog: @unchecked Sendable {
    private let lock = NSLock()
    private var logs: [LogEntry] = []
    private var errors: [CapturedError] = []
    private var sentryEventIds: [String] = []
    private let now: @Sendable () -> Date

    package init(now: @escaping @Sendable () -> Date = Date.init) {
        self.now = now
    }

    /// Writes a line to the technical log. Never a personal or health data.
    package func log(_ level: LogLevel, _ message: String) {
        let entry = LogEntry(at: now(), level: level, message: message)
        withLock { Self.append(entry, to: &logs, keeping: Limits.Diagnostics.maxLogs) }
    }

    /// Records an error the app caught, or the SDK saw.
    package func recordError(type: String, message: String, stacktrace: String) {
        let error = CapturedError(at: now(), type: type, message: message, stacktrace: stacktrace)
        withLock { Self.append(error, to: &errors, keeping: Limits.Diagnostics.maxErrors) }
    }

    /// Records the id of a Sentry event, e.g. from its `beforeSend`. An id the
    /// back office would refuse is left out.
    package func recordSentryEventId(_ eventId: String) {
        guard let normalized = Diagnostics.normalizedSentryEventId(eventId) else { return }
        withLock { Self.append(normalized, to: &sentryEventIds, keeping: Limits.Diagnostics.maxSentryEventIds) }
    }

    /// What a report opened now carries.
    package func diagnostics(crashedPreviousRun: Bool?) -> Diagnostics {
        withLock {
            Diagnostics(logs: logs, errors: errors, sentryEventIds: sentryEventIds, crashedPreviousRun: crashedPreviousRun)
        }
    }

    private func withLock<Result>(_ body: () -> Result) -> Result {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    private static func append<Item>(_ item: Item, to items: inout [Item], keeping capacity: Int) {
        items.append(item)
        if items.count > capacity { items.removeFirst(items.count - capacity) }
    }
}

/// Decides whether a shake may open the report form.
public final class ShakeGate: @unchecked Sendable {
    private let lock = NSLock()
    private var enabled: Bool
    private var blockingScreens = 0
    private var pausedUntil: Date?
    private var isPromptOpen = false
    private let save: @Sendable (Bool) -> Void
    private let now: @Sendable () -> Date

    /// `enabled` is the setting the user chose, `save` keeps a new one.
    package init(enabled: Bool, save: @escaping @Sendable (Bool) -> Void, now: @escaping @Sendable () -> Date = Date.init) {
        self.enabled = enabled
        self.save = save
        self.now = now
    }

    /// The setting of the user: shaking is a motion gesture that must be
    /// possible to turn off (WCAG 2.5.4). The report button stays.
    public var isEnabled: Bool { withLock { enabled } }

    package var canPrompt: Bool {
        withLock {
            let isPaused = pausedUntil.map { now() < $0 } ?? false
            return enabled && blockingScreens == 0 && !isPaused && !isPromptOpen
        }
    }

    public func setEnabled(_ value: Bool) {
        withLock { enabled = value }
        save(value)
    }

    /// A screen where a shake must never open the form, e.g. a breathing
    /// session. Each call needs its `unblockScreen`.
    public func blockScreen() { withLock { blockingScreens += 1 } }

    public func unblockScreen() { withLock { blockingScreens = max(0, blockingScreens - 1) } }

    package func promptOpened() { withLock { isPromptOpen = true } }

    package func promptClosed() { withLock { isPromptOpen = false } }

    /// A form a shake opened, closed without sending.
    package func pauseAfterUserDeclined() {
        let pause = TimeInterval(Limits.Shake.pauseAfterDeclineMinutes * Self.secondsPerMinute)
        withLock { pausedUntil = now().addingTimeInterval(pause) }
    }

    private static let secondsPerMinute = 60

    private func withLock<Result>(_ body: () -> Result) -> Result {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}
