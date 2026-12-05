#if canImport(UIKit)
@testable import Heardfix
@testable import HeardfixCore
import UIKit
import XCTest

/// What only an iOS device or simulator can tell.
@MainActor
final class PlatformTests: XCTestCase {
    func testDescribesTheDeviceAsTheContractSays() throws {
        let startedAt = try XCTUnwrap(IsoTime.parse("2026-09-03T08:02:00Z"))
        let paris = try XCTUnwrap(TimeZone(secondsFromGMT: 7200))

        let context = DeviceContextCollector.collect(installationId: "9c2e4a61-0d3b-4f8e-a7c5-6b1d9e3f2a80", locale: "fr-FR", startedAt: startedAt, timeZone: paris)

        XCTAssertEqual(context.platform, "ios")
        XCTAssertTrue(context.osVersion.hasPrefix("iOS "), context.osVersion)
        XCTAssertTrue(context.deviceModel.hasPrefix("iPhone"), context.deviceModel)
        XCTAssertFalse(context.deviceModel.contains(","), "a known model has its marketing name: \(context.deviceModel)")
        XCTAssertEqual(context.startedAt, "2026-09-03T10:02:00+02:00")
        XCTAssertGreaterThan(context.totalRamMb ?? 0, 0)
        XCTAssertGreaterThan(context.totalDiskMb ?? 0, 0)
        XCTAssertNil(context.batteryPercent, "a simulator has no battery level")
        let payload = Report(
            id: "report", kind: .bug, title: "Title", description: "Description", email: nil,
            createdAt: startedAt, trigger: .shake, context: context, diagnostics: Diagnostics()
        ).payload(sdk: "ios/0.1.0", timeZone: paris)
        XCTAssertEqual(payload["context"]?["installation_id"], "9c2e4a61-0d3b-4f8e-a7c5-6b1d9e3f2a80")
    }

    func testOpensTheFormAtAShakeTheGateLetsThrough() {
        let gate = ShakeGate(enabled: true, save: { _ in })
        var opened = 0
        ShakeDetector.shared.install {
            guard gate.canPrompt else { return }
            opened += 1
        }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 10, height: 10))

        window.motionEnded(.motionShake, with: nil)
        gate.blockScreen()
        window.motionEnded(.motionShake, with: nil)
        gate.unblockScreen()
        window.motionEnded(.remoteControlPlay, with: nil)

        XCTAssertEqual(opened, 1)
    }

    func testLeavesTheShakeOfOtherRespondersAlone() {
        var opened = 0
        ShakeDetector.shared.install { opened += 1 }

        UIView().motionEnded(.motionShake, with: nil)

        XCTAssertEqual(opened, 0)
    }
}
#endif
