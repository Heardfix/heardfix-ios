import Foundation
import HeardfixCore
#if canImport(UIKit)
import UIKit
#endif

/// What the app tells Heardfix when it starts it.
public struct HeardfixOptions: Sendable {
    /// The back office: the one hosted by OwnWeb, unless the app runs its own.
    public var endpoint: URL
    public var authentication: Authentication
    /// The name and version the reports carry in `context.sdk`: a wrapper,
    /// such as Flutter or React Native, gives its own.
    public var sdk: String
    /// The email of the signed in user, which the form offers to use.
    public var userEmail: (@Sendable () async -> String?)?
    /// The language of the form and of the emails to the reporter when the
    /// app forces one, e.g. the language of the signed in user: nil keeps the
    /// language the app shows.
    public var locale: (@Sendable () -> Locale?)?
    /// Whether the app crashed during its previous run, e.g. from
    /// Crashlytics `didCrashDuringPreviousExecution`.
    public var crashedPreviousRun: (@Sendable () -> Bool?)?
    /// Receives the installation id once Heardfix started, e.g. for the
    /// `user.id` of Sentry.
    public var onInstallationId: (@Sendable (String) -> Void)?
    /// Writes each sending attempt and its outcome to the console of Xcode.
    public var debugLogs: Bool
    /// Replaces URLSession, e.g. with a fake back office in the UI tests of
    /// an app.
    public var transport: HTTPTransport?
    /// The fields a screenshot covers with opaque boxes before anyone sees
    /// it, besides the views marked `heardfixMask()`.
    public var maskFields: MaskFields

    /// The fields a screenshot covers. The text and images the screen shows
    /// stay readable in both.
    public enum MaskFields: Sendable {
        /// The fields holding a secret, a card, an IBAN or a French social
        /// security number: a secure entry, a content type of a password, a
        /// one time code or a card, an accessibility identifier naming a
        /// secret, or such a value.
        case sensitive
        /// For an app handling health data: every text field, editable text
        /// view and web view, whole. A view marked `heardfixUnmask()` leaves
        /// its fields readable, except the sensitive ones.
        case all
    }

    public init(
        endpoint: URL = Heardfix.hostedEndpoint,
        authentication: Authentication = Authentication(),
        sdk: String = "ios/\(Heardfix.version)",
        userEmail: (@Sendable () async -> String?)? = nil,
        locale: (@Sendable () -> Locale?)? = nil,
        crashedPreviousRun: (@Sendable () -> Bool?)? = nil,
        onInstallationId: (@Sendable (String) -> Void)? = nil,
        debugLogs: Bool = false,
        transport: HTTPTransport? = nil,
        maskFields: MaskFields = .sensitive
    ) {
        self.transport = transport
        self.maskFields = maskFields
        self.endpoint = endpoint
        self.authentication = authentication
        self.sdk = sdk
        self.userEmail = userEmail
        self.locale = locale
        self.crashedPreviousRun = crashedPreviousRun
        self.onInstallationId = onInstallationId
        self.debugLogs = debugLogs
    }
}

/// Heardfix without its screens: the queue, the sending, the device and the
/// shake. The screens of HeardfixUI, the Flutter and React Native wrappers,
/// and an app with a form of its own build on it.
public final class Heardfix: @unchecked Sendable {
    public static let version = "0.1.0"
    public static let hostedEndpoint = URL(string: "https://api.heardfix.fr")!

    /// The hosts a debug build reaches a back office on the Mac of the
    /// developer through, from the simulator.
    private static let localHosts: Set<String> = ["localhost", "127.0.0.1"]

    private static let lock = NSLock()
    nonisolated(unsafe) private static var instance: Heardfix?

    /// Nil until `start` starts Heardfix, and when Heardfix is off.
    public static var shared: Heardfix? {
        lock.lock()
        defer { lock.unlock() }
        return instance
    }

    /// The UUID v4 of this installation, the `user.id` of Sentry and the key
    /// of the rate limits.
    public let installationId: String
    /// When Heardfix started, the closest the SDK gets to the start of the app.
    let startedAt = Date()
    /// The latest logs, caught errors and Sentry event ids the reports carry.
    let log: HeardfixLog
    public let shake: ShakeGate
    /// Tells the reporter that a topic of their reports is done.
    public let notices: DoneTopicsNotices

    private let options: HeardfixOptions
    private let outbox: Outbox
    private let crashedPreviousRun: Bool?
    private var observers: [NSObjectProtocol] = []

    /// Starts Heardfix, or leaves it off when `appKey` is nil or empty, or when
    /// the endpoint is plain HTTP outside the Mac of the developer: reports
    /// carry screenshots and logs, they never leave unencrypted. Never throws,
    /// so that the app starts without Heardfix rather than not at all. A second
    /// call returns the first instance.
    @discardableResult
    public static func start(appKey: String?, options: HeardfixOptions = HeardfixOptions()) -> Heardfix? {
        guard let appKey, !appKey.isEmpty else { return shared ?? off("no app key") }
        guard options.endpoint.scheme == "https" || localHosts.contains(options.endpoint.host ?? "") else {
            return shared ?? off("\(options.endpoint) is not HTTPS")
        }
        if let shared { return shared }
        // Outside the lock, as `run`: a callback of the app may read `shared`.
        let crashedPreviousRun = options.crashedPreviousRun?()
        lock.lock()
        if let instance {
            lock.unlock()
            return instance
        }
        let heardfix: Heardfix
        do {
            heardfix = try Heardfix(appKey: appKey, options: options, crashedPreviousRun: crashedPreviousRun)
        } catch {
            lock.unlock()
            return off("its files could not be created (\(type(of: error)))")
        }
        instance = heardfix
        lock.unlock()
        // Outside the lock: a callback of the app may read `shared`.
        heardfix.run()
        return heardfix
    }

    /// Stops Heardfix, so that the next test starts it again.
    package static func stopForTesting() {
        lock.lock()
        let heardfix = instance
        instance = nil
        lock.unlock()
        heardfix?.stop()
    }

    private static func off(_ reason: String) -> Heardfix? {
        print("Heardfix is off: \(reason).")
        return nil
    }

    private init(appKey: String, options: HeardfixOptions, crashedPreviousRun: Bool?) throws {
        let files = try HeardfixFiles.ofTheApp()
        installationId = try files.installationId()
        shake = ShakeGate(enabled: files.shakeEnabled, save: files.saveShakeEnabled)
        self.options = options
        self.crashedPreviousRun = crashedPreviousRun
        let transport = options.transport ?? URLSessionTransport()
        // "Once a day" and "13 months" count days of the calendar of the
        // device, which an app may set to another than the Gregorian one.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let log = HeardfixLog()
        self.log = log
        let warn: @Sendable (String) -> Void = { message in log.log(.warning, message) }
        var debugLog: (@Sendable (String) -> Void)?
        if options.debugLogs { debugLog = { message in print(message) } }
        outbox = Outbox(
            queue: ReportQueue(directory: files.queueDirectory),
            sentReports: SentReports.load(file: files.sentReportsFile, calendar: calendar),
            client: ReportClient(endpoint: options.endpoint, appKey: appKey, authentication: options.authentication, transport: transport),
            videoClient: VideoUploadClient(transport: transport),
            warn: warn,
            debugLog: debugLog
        )
        notices = DoneTopicsNotices(source: outbox, warn: warn)
    }

    /// Writes a line to the technical log the reports carry. Never a
    /// personal or health data.
    public func log(_ level: LogLevel, _ message: String) {
        log.log(level, message)
    }

    /// Records an error the app caught itself.
    public func recordError(_ error: Error, stacktrace: String = Thread.callStackSymbols.joined(separator: "\n")) {
        log.recordError(type: String(describing: type(of: error)), message: String(describing: error), stacktrace: stacktrace)
    }

    /// Call from the `beforeSend` of Sentry with the id of the event.
    public func recordSentryEventId(_ eventId: String) {
        log.recordSentryEventId(eventId)
    }

    var maskFields: HeardfixOptions.MaskFields {
        options.maskFields
    }

    /// The email of the signed in user, nil when the app gives none.
    package func userEmail() async -> String? {
        await options.userEmail?()
    }

    /// The language of the form and of the report, e.g. `fr-FR`: the one the
    /// app forces, else the one the app shows, with the region of the device.
    public var languageTag: String {
        if let forced = options.locale?() { return Self.tag(forced.identifier) }
        let shown = Bundle.main.preferredLocalizations.first ?? Self.fallbackLanguage
        let hasRegion = shown.contains("-") || shown.contains("_")
        let region = hasRegion ? nil : Locale.current.regionCode
        return Self.tag(region.map { "\(shown)-\($0)" } ?? shown)
    }

    private static let fallbackLanguage = "en"

    /// BCP 47, as the contract writes a locale: `fr-FR`, never `fr_FR`.
    static func tag(_ identifier: String) -> String {
        identifier.replacingOccurrences(of: "_", with: "-")
    }

    /// What a report carries besides what the user typed, read when the form
    /// opens and shown to the user.
    public func attachedInformation(locale: String) -> (context: DeviceContext, diagnostics: Diagnostics) {
        let context = DeviceContextCollector.collect(installationId: installationId, locale: locale, startedAt: startedAt, timeZone: .current)
        return (context, log.diagnostics(crashedPreviousRun: crashedPreviousRun))
    }

    /// Queues the report, then tries to send it right away. Its video follows
    /// once the back office received it, without holding the returned status.
    /// `onProgress` receives the share of the report and its images sent.
    public func submit(
        _ report: Report,
        attachments: [ReportAttachment] = [],
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> SubmissionStatus {
        try await outbox.submit(
            id: report.id,
            payload: report.payload(sdk: options.sdk, timeZone: .current),
            attachments: attachments,
            videoURL: report.video.map { URL(fileURLWithPath: $0.path) },
            onProgress: onProgress
        )
    }

    /// The done topics not told yet, by report: at most once a day.
    func checkDoneTopics() async -> [String: [DoneTopic]]? {
        await outbox.checkDoneTopics()
    }

    /// The topics count as told: they never show again.
    func markTold(_ topicsByReport: [String: [DoneTopic]]) async throws {
        try await outbox.markTold(topicsByReport)
    }

    /// Sends the reports and videos due.
    func flush() async {
        await outbox.flush()
    }

    private func run() {
        options.onInstallationId?(installationId)
        let outbox = outbox
        let notices = notices
        Task { @MainActor in
            await notices.check { await outbox.flush(ignoreSchedule: true) }
        }
        #if canImport(UIKit)
        let observer = NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: nil) { _ in
            Task { await outbox.flush() }
        }
        observers.append(observer)
        #endif
    }

    private func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        let outbox = outbox
        Task { await outbox.stop() }
    }
}
