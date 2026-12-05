import Foundation
@testable import HeardfixCore
import XCTest

final class PayloadTests: XCTestCase {
    private let sdk = "ios/0.1.0"

    func testWritesThePayloadsOfSdkSpecTheBackOfficeAccepts() throws {
        for platform in ["android", "ios"] {
            let payload = try SdkSpec.json("payloads/\(platform).json")

            let written = try report(from: payload).payload(sdk: sdk, timeZone: try timeZone(of: payload))

            XCTAssertEqual(written, try writtenByThisSdk(payload), platform)
        }
    }

    func testWritesTheFieldsTheUserTypedAsSdkSpecSays() throws {
        let android = try SdkSpec.json("payloads/android.json")
        for testCase in try SdkSpec.cases("vectors/payload.json") {
            let input = try XCTUnwrap(testCase["input"]?.objectValue)
            let typed = JSONValue.object(try XCTUnwrap(android.objectValue).merging(input) { _, typed in typed })

            let payload = try report(from: typed).payload(sdk: sdk, timeZone: try timeZone(of: android))

            let written = JSONValue.object(Dictionary(uniqueKeysWithValues: input.keys.map { ($0, payload[$0] ?? .null) }))
            XCTAssertEqual(written, try testCase.required("expected"), testCase.name)
        }
    }

    func testChecksItsLimitsAgainstSdkSpec() throws {
        let limits = try SdkSpec.json("limits.json")
        let report = try limits.required("report")
        let video = try limits.required("video")
        let diagnostics = try limits.required("diagnostics")

        XCTAssertEqual(Limits.Report.titleMinLength, try report.integer("title_min_length"))
        XCTAssertEqual(Limits.Report.titleMaxLength, try report.integer("title_max_length"))
        XCTAssertEqual(Limits.Report.descriptionMaxLength, try report.integer("description_max_length"))
        XCTAssertEqual(Limits.Report.emailMaxBytes, try report.integer("email_max_bytes"))
        XCTAssertEqual(Limits.Report.maxImages, try report.integer("max_images"))
        XCTAssertEqual(Limits.Report.maxImageBytes, try report.integer("max_image_bytes"))
        XCTAssertEqual(Limits.Video.maxBytes, try video.integer("max_bytes"))
        XCTAssertEqual(Limits.Video.maxDurationSeconds, try video.integer("max_duration_seconds"))
        XCTAssertEqual(Limits.Video.defaultMaxChunkBytes, try video.integer("default_max_chunk_bytes"))
        XCTAssertEqual(Limits.Video.requestTimeoutSeconds, try video.integer("request_timeout_seconds"))
        XCTAssertEqual(Limits.Diagnostics.maxLogs, try diagnostics.integer("max_logs"))
        XCTAssertEqual(Limits.Diagnostics.maxErrors, try diagnostics.integer("max_errors"))
        XCTAssertEqual(Limits.Diagnostics.maxSentryEventIds, try diagnostics.integer("max_sentry_event_ids"))
        XCTAssertEqual(Limits.Diagnostics.messageMaxLength, try diagnostics.integer("message_max_length"))
        XCTAssertEqual(Limits.Diagnostics.stacktraceMaxLength, try diagnostics.integer("stacktrace_max_length"))
        XCTAssertEqual(Limits.Diagnostics.truncationMarker, try diagnostics.string("truncation_marker"))
        try checkTheOtherLimits(limits)
    }

    private func checkTheOtherLimits(_ limits: JSONValue) throws {
        XCTAssertEqual(Limits.Queue.maxReports, try limits.required("queue").integer("max_reports"))
        XCTAssertEqual(Limits.Queue.maxAgeDays, try limits.required("queue").integer("max_age_days"))
        XCTAssertEqual(Limits.Retry.firstDelaySeconds, try limits.required("retry").integer("first_delay_seconds"))
        XCTAssertEqual(Limits.Retry.maxDelaySeconds, try limits.required("retry").integer("max_delay_seconds"))
        XCTAssertEqual(Limits.Sending.stalledAfterSeconds, try limits.required("sending").integer("stalled_after_seconds"))
        XCTAssertEqual(Limits.Sending.answerTimeoutSeconds, try limits.required("sending").integer("answer_timeout_seconds"))
        XCTAssertEqual(Limits.SentReports.maxReports, try limits.required("sent_reports").integer("max_reports"))
        XCTAssertEqual(Limits.SentReports.retentionMonths, try limits.required("sent_reports").integer("retention_months"))
        XCTAssertEqual(Limits.Shake.pauseAfterDeclineMinutes, try limits.required("shake").integer("pause_after_decline_minutes"))
    }

    /// The payloads of sdk-spec name an example SDK in `context.sdk`.
    private func writtenByThisSdk(_ payload: JSONValue) throws -> JSONValue {
        var fields = try XCTUnwrap(payload.objectValue)
        var context = try XCTUnwrap(payload["context"]?.objectValue)
        context["sdk"] = .string(sdk)
        fields["context"] = .object(context)
        return .object(fields)
    }

    /// The payloads of sdk-spec were written in one time zone.
    private func timeZone(of payload: JSONValue) throws -> TimeZone {
        let createdAt = try payload.string("created_at")
        let offset = String(createdAt.suffix("+02:00".count))
        let sign = offset.hasPrefix("-") ? -1 : 1
        let hours = try XCTUnwrap(Int(offset.dropFirst().prefix(2)))
        let minutes = try XCTUnwrap(Int(offset.suffix(2)))
        return try XCTUnwrap(TimeZone(secondsFromGMT: sign * (hours * 3600 + minutes * 60)))
    }

    private func report(from payload: JSONValue) throws -> Report {
        let video = payload["video"]
        return Report(
            id: try payload.string("id"),
            kind: try XCTUnwrap(ReportKind(rawValue: try payload.string("kind"))),
            title: try payload.string("title"),
            description: try payload.string("description"),
            email: payload["email"]?.stringValue,
            createdAt: try date(payload.string("created_at")),
            trigger: try XCTUnwrap(ReportTrigger(rawValue: try payload.string("trigger"))),
            context: try context(from: payload.required("context")),
            diagnostics: try diagnostics(from: payload.required("diagnostics")),
            video: try video.map { video in
                ReportVideo(
                    path: "video.mp4",
                    sizeBytes: try video.integer("size_bytes"),
                    durationMilliseconds: Int((try XCTUnwrap(video["duration_seconds"]?.doubleValue) * 1000).rounded())
                )
            }
        )
    }

    private func context(from context: JSONValue) throws -> DeviceContext {
        DeviceContext(
            appVersion: try context.string("app_version"),
            buildNumber: try context.string("build_number"),
            platform: try context.string("platform"),
            osVersion: try context.string("os_version"),
            deviceModel: try context.string("device_model"),
            locale: try context.string("locale"),
            installationId: try context.string("installation_id"),
            batteryPercent: context["battery_percent"]?.integerValue.map { Int($0) },
            freeRamMb: context["free_ram_mb"]?.integerValue.map { Int($0) },
            totalRamMb: context["total_ram_mb"]?.integerValue.map { Int($0) },
            freeDiskMb: context["free_disk_mb"]?.integerValue.map { Int($0) },
            totalDiskMb: context["total_disk_mb"]?.integerValue.map { Int($0) },
            installedAt: context["app_installed_at"]?.stringValue,
            updatedAt: context["app_updated_at"]?.stringValue,
            startedAt: context["app_started_at"]?.stringValue
        )
    }

    private func diagnostics(from diagnostics: JSONValue) throws -> Diagnostics {
        Diagnostics(
            logs: try XCTUnwrap(diagnostics["logs"]?.arrayValue).map { log in
                LogEntry(
                    at: try date(log.string("at")),
                    level: try XCTUnwrap(LogLevel(rawValue: try log.string("level"))),
                    message: try log.string("message")
                )
            },
            errors: try XCTUnwrap(diagnostics["errors"]?.arrayValue).map { error in
                CapturedError(
                    at: try date(error.string("at")),
                    type: try error.string("type"),
                    message: try error.string("message"),
                    stacktrace: try error.string("stacktrace")
                )
            },
            sentryEventIds: try XCTUnwrap(diagnostics["sentry_event_ids"]?.arrayValue).compactMap(\.stringValue),
            crashedPreviousRun: diagnostics["crashed_previous_run"]?.boolValue
        )
    }

    private func date(_ text: String) throws -> Date {
        try XCTUnwrap(IsoTime.parse(text), text)
    }
}
