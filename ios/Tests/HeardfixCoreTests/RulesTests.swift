@testable import HeardfixCore
import XCTest

final class RulesTests: XCTestCase {
    func testChecksTheFieldsOfTheFormAsSdkSpecSays() throws {
        for testCase in try SdkSpec.cases("vectors/form-rules.json") {
            let value = try SdkSpec.text(testCase.required("value"))
            let isValid = switch try testCase.string("field") {
            case "title": ReportFormRules.isValidTitle(value)
            case "description": ReportFormRules.isValidDescription(value)
            default: ReportFormRules.isValidEmail(value)
            }
            XCTAssertEqual(isValid, testCase["valid"]?.boolValue, testCase.name)
        }
    }

    func testCutsTheDiagnosticTextsAsSdkSpecSays() throws {
        let limits = try SdkSpec.json("limits.json").required("diagnostics")
        for testCase in try SdkSpec.cases("vectors/truncation.json") {
            let maxLength = try limits.integer("\(try testCase.string("field"))_max_length")
            let cut = truncateToLimit(try SdkSpec.text(testCase.required("input")), maxLength: maxLength)
            XCTAssertEqual(cut, try SdkSpec.text(testCase.required("expected")), testCase.name)
        }
    }

    func testReadsTheDatesKeptOnTheDeviceAsSdkSpecSays() throws {
        for testCase in try SdkSpec.cases("vectors/dates.json") {
            let date = try XCTUnwrap(IsoTime.parse(try testCase.string("input")), testCase.name)
            XCTAssertEqual(IsoTime.milliseconds(of: date), Int64(try testCase.integer("epoch_ms")), testCase.name)
        }
    }

    func testFindsTheSensitiveFieldsAsSdkSpecSays() throws {
        let coverColor = SensitiveFields.coverColor
        let hex = String(format: "#%02x%02x%02x", coverColor.red, coverColor.green, coverColor.blue)
        XCTAssertEqual(hex, try SdkSpec.json("vectors/screenshot-masking.json").string("cover_color"))
        for testCase in try SdkSpec.cases("vectors/screenshot-masking.json") {
            let expected = testCase["sensitive"]?.boolValue
            if let identifier = testCase["identifier"]?.stringValue {
                XCTAssertEqual(SensitiveFields.isSensitiveIdentifier(identifier), expected, testCase.name)
            } else if let hint = testCase["hint"]?.stringValue {
                XCTAssertEqual(SensitiveFields.isSensitiveHint(hint), expected, testCase.name)
            } else if let value = testCase["value"]?.stringValue {
                XCTAssertEqual(SensitiveFields.isSensitiveValue(value), expected, testCase.name)
            } else {
                XCTAssertNotNil(testCase["android_input_type"], "\(testCase.name): a signal iOS does not know")
            }
        }
    }

    func testWritesTheDatesOfTheQueueInUtcWithMilliseconds() throws {
        let date = try XCTUnwrap(IsoTime.parse("2026-11-23T14:21:10.387971Z"))

        XCTAssertEqual(IsoTime.utcString(date), "2026-11-23T14:21:10.387Z")
        XCTAssertEqual(IsoTime.utcString(try XCTUnwrap(IsoTime.parse("2026-09-03T10:15:00+02:00"))), "2026-09-03T08:15:00.000Z")
    }

    func testWritesTheDatesOfThePayloadWithTheOffsetOfTheDevice() throws {
        let date = try XCTUnwrap(IsoTime.parse("2026-09-03T08:15:00.900Z"))

        XCTAssertEqual(IsoTime.offsetString(date, timeZone: try XCTUnwrap(TimeZone(secondsFromGMT: 7200))), "2026-09-03T10:15:00+02:00")
        XCTAssertEqual(IsoTime.offsetString(date, timeZone: try XCTUnwrap(TimeZone(secondsFromGMT: -16200))), "2026-09-03T03:45:00-04:30")
    }

    func testRefusesADateWithoutTimeZone() {
        XCTAssertNil(IsoTime.parse("2026-09-03T08:15:00"))
    }

    func testFollowsEachAnswerAsTheRetryTableOfSdkSpecSays() throws {
        for testCase in try SdkSpec.cases("vectors/retry.json") {
            let answer = try testCase.required("answer")
            let result = SendResult(
                statusCode: answer["status"]?.integerValue.map { Int($0) },
                retryAfterSeconds: answer["retry_after_seconds"]?.integerValue.map { Int($0) },
                isReceptionCeiling: answer["code"]?.stringValue == "reception_ceiling"
            )
            let attempt = try testCase.integer("attempt")
            let outcome = try testCase.string("request") == "video"
                ? RetryPolicy.videoOutcome(of: result, attempt: attempt)
                : RetryPolicy.outcome(of: result, attempt: attempt)

            XCTAssertEqual(describe(outcome), try withFlags(testCase.required("expected")), testCase.name)
        }
    }

    func testNormalizesTheSentryEventIds() {
        XCTAssertEqual(Diagnostics.normalizedSentryEventId("A1B2C3D4-E5F6-0718-293A-4B5C6D7E8F90"), "a1b2c3d4e5f60718293a4b5c6d7e8f90")
        XCTAssertNil(Diagnostics.normalizedSentryEventId("not-an-id"))
    }

    private func describe(_ outcome: SendOutcome) -> JSONValue {
        var fields: [String: JSONValue] = ["reception_ceiling": .bool(outcome.isReceptionCeiling)]
        switch outcome {
        case .delivered:
            fields["outcome"] = "delivered"
        case .dropped:
            fields["outcome"] = "dropped"
        case let .retry(later):
            fields["outcome"] = "retry"
            fields["delay_seconds"] = .integer(Int64(later.delaySeconds))
            fields["rate_limited"] = .bool(later.isRateLimited)
            fields["authentication_refused"] = .bool(later.isAuthenticationRefused)
        }
        return .object(fields)
    }

    /// A flag the vector leaves out is false.
    private func withFlags(_ expected: JSONValue) throws -> JSONValue {
        var fields: [String: JSONValue] = ["reception_ceiling": false]
        if expected["outcome"]?.stringValue == "retry" {
            fields["rate_limited"] = false
            fields["authentication_refused"] = false
        }
        fields.merge(try XCTUnwrap(expected.objectValue)) { _, vector in vector }
        return .object(fields)
    }
}
