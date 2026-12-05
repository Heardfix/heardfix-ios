import Foundation
@testable import HeardfixCore
import XCTest

final class LogAndShakeTests: XCTestCase {
    func testKeepsTheLatestLinesErrorsAndSentryEventIdsWithinTheirLimits() {
        let log = HeardfixLog()
        for index in 0 ... Limits.Diagnostics.maxLogs {
            log.log(.info, "line \(index)")
        }
        for index in 0 ... Limits.Diagnostics.maxErrors {
            log.recordError(type: "StateError", message: "error \(index)", stacktrace: "")
        }
        log.recordSentryEventId("A1B2C3D4-E5F6-0718-293A-4B5C6D7E8F90")
        log.recordSentryEventId("not an id")

        let diagnostics = log.diagnostics(crashedPreviousRun: true)

        XCTAssertEqual(diagnostics.logs.count, Limits.Diagnostics.maxLogs)
        XCTAssertEqual(diagnostics.logs.first?.message, "line 1")
        XCTAssertEqual(diagnostics.errors.count, Limits.Diagnostics.maxErrors)
        XCTAssertEqual(diagnostics.errors.last?.message, "error \(Limits.Diagnostics.maxErrors)")
        XCTAssertEqual(diagnostics.sentryEventIds, ["a1b2c3d4e5f60718293a4b5c6d7e8f90"])
        XCTAssertEqual(diagnostics.crashedPreviousRun, true)
    }

    func testPausesShakeToReportAsSdkSpecSaysAfterTheUserDeclined() throws {
        let start = Date(timeIntervalSince1970: 0)
        let clock = Clock(start)
        let gate = ShakeGate(enabled: true, save: { _ in }, now: clock.read)
        let pauseMinutes = try SdkSpec.json("limits.json").required("shake").integer("pause_after_decline_minutes")

        gate.pauseAfterUserDeclined()

        clock.set(start.addingTimeInterval(TimeInterval(pauseMinutes * 60 - 1)))
        XCTAssertFalse(gate.canPrompt)
        clock.set(start.addingTimeInterval(TimeInterval(pauseMinutes * 60)))
        XCTAssertTrue(gate.canPrompt)
    }

    func testOpensNoFormWhenTheUserTurnedShakeOffABlockingScreenShowsOrAFormIsOpen() {
        let saved = Saved()
        let gate = ShakeGate(enabled: true, save: saved.keep)

        gate.blockScreen()
        XCTAssertFalse(gate.canPrompt)
        gate.unblockScreen()
        gate.promptOpened()
        XCTAssertFalse(gate.canPrompt)
        gate.promptClosed()
        XCTAssertTrue(gate.canPrompt)
        gate.setEnabled(false)
        XCTAssertFalse(gate.canPrompt)
        XCTAssertEqual(saved.values, [false])
    }
}

private final class Saved: @unchecked Sendable {
    private(set) var values: [Bool] = []

    @Sendable func keep(_ value: Bool) { values.append(value) }
}
