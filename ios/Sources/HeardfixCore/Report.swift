import Foundation

/// What the user sends: a problem to fix or an improvement to build.
public enum ReportKind: String, Sendable, CaseIterable {
    case bug
    case feature
}

/// How the form opened.
public enum ReportTrigger: String, Sendable {
    case button
    case shake
}

/// What the device and the app are, read when the form opens.
public struct DeviceContext: Sendable, Equatable {
    public var appVersion: String
    public var buildNumber: String
    /// `ios` or `android`, the only two the contract knows.
    public var platform: String
    public var osVersion: String
    public var deviceModel: String
    public var locale: String
    public var installationId: String
    public var batteryPercent: Int?
    public var freeRamMb: Int?
    public var totalRamMb: Int?
    public var freeDiskMb: Int?
    public var totalDiskMb: Int?
    /// ISO 8601 with the offset of the device, like the next two.
    public var installedAt: String?
    public var updatedAt: String?
    /// When the SDK started: how long the app had run before the report.
    public var startedAt: String?

    public init(
        appVersion: String, buildNumber: String, platform: String, osVersion: String,
        deviceModel: String, locale: String, installationId: String,
        batteryPercent: Int? = nil, freeRamMb: Int? = nil, totalRamMb: Int? = nil,
        freeDiskMb: Int? = nil, totalDiskMb: Int? = nil,
        installedAt: String? = nil, updatedAt: String? = nil, startedAt: String? = nil
    ) {
        self.appVersion = appVersion
        self.buildNumber = buildNumber
        self.platform = platform
        self.osVersion = osVersion
        self.deviceModel = deviceModel
        self.locale = locale
        self.installationId = installationId
        self.batteryPercent = batteryPercent
        self.freeRamMb = freeRamMb
        self.totalRamMb = totalRamMb
        self.freeDiskMb = freeDiskMb
        self.totalDiskMb = totalDiskMb
        self.installedAt = installedAt
        self.updatedAt = updatedAt
        self.startedAt = startedAt
    }

    /// The `context` of the payload, `sdk` included.
    func payload(sdk: String) -> JSONValue {
        [
            "app_version": .string(appVersion),
            "build_number": .string(buildNumber),
            "platform": .string(platform),
            "os_version": .string(osVersion),
            "device_model": .string(deviceModel),
            "locale": .string(locale),
            "installation_id": .string(installationId),
            "battery_percent": JSONValue(batteryPercent),
            "free_ram_mb": JSONValue(freeRamMb),
            "total_ram_mb": JSONValue(totalRamMb),
            "free_disk_mb": JSONValue(freeDiskMb),
            "total_disk_mb": JSONValue(totalDiskMb),
            "app_installed_at": JSONValue(installedAt),
            "app_updated_at": JSONValue(updatedAt),
            "app_started_at": JSONValue(startedAt),
            "sdk": .string(sdk),
        ]
    }
}

public enum LogLevel: String, Sendable, CaseIterable {
    case debug, info, warning, error
}

/// A line of the technical log a report carries.
public struct LogEntry: Sendable, Equatable {
    public var at: Date
    public var level: LogLevel
    public var message: String

    public init(at: Date, level: LogLevel, message: String) {
        self.at = at
        self.level = level
        self.message = message
    }
}

/// An error the app caught, or the SDK saw.
public struct CapturedError: Sendable, Equatable {
    public var at: Date
    public var type: String
    public var message: String
    public var stacktrace: String

    public init(at: Date, type: String, message: String, stacktrace: String) {
        self.at = at
        self.type = type
        self.message = message
        self.stacktrace = stacktrace
    }
}

/// What the app knew when the form opened.
public struct Diagnostics: Sendable, Equatable {
    public var logs: [LogEntry]
    public var errors: [CapturedError]
    public var sentryEventIds: [String]
    public var crashedPreviousRun: Bool?

    public init(logs: [LogEntry] = [], errors: [CapturedError] = [], sentryEventIds: [String] = [], crashedPreviousRun: Bool? = nil) {
        self.logs = logs
        self.errors = errors
        self.sentryEventIds = sentryEventIds
        self.crashedPreviousRun = crashedPreviousRun
    }

    /// The back office only accepts 32 lowercase hexadecimal characters: a
    /// dashed or uppercase id is brought to that form, anything else is nil.
    static func normalizedSentryEventId(_ eventId: String) -> String? {
        let normalized = eventId.replacingOccurrences(of: "-", with: "").lowercased()
        let isHexadecimal = normalized.unicodeScalars.allSatisfy { hexadecimalDigits.contains($0) }
        return normalized.count == sentryEventIdLength && isHexadecimal ? normalized : nil
    }

    private static let sentryEventIdLength = 32
    private static let hexadecimalDigits = CharacterSet(charactersIn: "0123456789abcdef")

    /// The latest lines and errors within the limits, texts cut to theirs.
    func payload(timeZone: TimeZone) -> JSONValue {
        let logs = logs.suffix(Limits.Diagnostics.maxLogs).map { log -> JSONValue in
            [
                "at": .string(IsoTime.offsetString(log.at, timeZone: timeZone)),
                "level": .string(log.level.rawValue),
                "message": .string(truncateToLimit(log.message, maxLength: Limits.Diagnostics.messageMaxLength)),
            ]
        }
        let errors = errors.suffix(Limits.Diagnostics.maxErrors).map { error -> JSONValue in
            [
                "at": .string(IsoTime.offsetString(error.at, timeZone: timeZone)),
                "type": .string(error.type),
                "message": .string(truncateToLimit(error.message, maxLength: Limits.Diagnostics.messageMaxLength)),
                "stacktrace": .string(truncateToLimit(error.stacktrace, maxLength: Limits.Diagnostics.stacktraceMaxLength)),
            ]
        }
        return [
            "logs": .array(Array(logs)),
            "errors": .array(Array(errors)),
            "sentry_event_ids": .array(sentryEventIds.suffix(Limits.Diagnostics.maxSentryEventIds).map(JSONValue.string)),
            "crashed_previous_run": JSONValue(crashedPreviousRun),
        ]
    }
}

/// The compressed video a report declares. Its file follows the report once
/// the back office received it.
public struct ReportVideo: Sendable, Equatable {
    static let mimeType = "video/mp4"

    public var path: String
    public var sizeBytes: Int
    public var durationMilliseconds: Int

    public init(path: String, sizeBytes: Int, durationMilliseconds: Int) {
        self.path = path
        self.sizeBytes = sizeBytes
        self.durationMilliseconds = durationMilliseconds
    }

    private static let millisecondsPerSecond = 1000.0

    var payload: JSONValue {
        [
            "size_bytes": .integer(Int64(sizeBytes)),
            "duration_seconds": .number(Double(durationMilliseconds) / Self.millisecondsPerSecond),
            "mime_type": .string(Self.mimeType),
        ]
    }
}

/// A report as the user wrote it, with what the device and the app attach.
public struct Report: Sendable, Equatable {
    public var id: String
    public var kind: ReportKind
    public var title: String
    public var description: String
    public var email: String?
    public var createdAt: Date
    public var trigger: ReportTrigger
    public var context: DeviceContext
    public var diagnostics: Diagnostics
    public var video: ReportVideo?

    public init(
        id: String, kind: ReportKind, title: String, description: String, email: String?,
        createdAt: Date, trigger: ReportTrigger, context: DeviceContext,
        diagnostics: Diagnostics, video: ReportVideo? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.description = description
        self.email = email
        self.createdAt = createdAt
        self.trigger = trigger
        self.context = context
        self.diagnostics = diagnostics
        self.video = video
    }

    /// The `payload` of the contract. `sdk` is the name and version of the
    /// SDK the app embeds, e.g. `ios/0.1.0`: a wrapper gives its own.
    /// `timeZone` is the one of the device, whose offset the dates carry.
    package func payload(sdk: String, timeZone: TimeZone) -> JSONValue {
        var fields: [String: JSONValue] = [
            "id": .string(id),
            "kind": .string(kind.rawValue),
            "title": .string(ReportFormRules.trimmed(title)),
            "description": .string(ReportFormRules.trimmed(description)),
            "email": JSONValue(email.map(ReportFormRules.trimmed).flatMap { $0.isEmpty ? nil : $0 }),
            "created_at": .string(IsoTime.offsetString(createdAt, timeZone: timeZone)),
            "trigger": .string(trigger.rawValue),
            "context": context.payload(sdk: sdk),
            "diagnostics": diagnostics.payload(timeZone: timeZone),
        ]
        if let video { fields["video"] = video.payload }
        return .object(fields)
    }
}
