import Foundation
@testable import Heardfix
import XCTest

final class HeardfixFilesTests: XCTestCase {
    private var support: URL!
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUpWithError() throws {
        support = FileManager.default.temporaryDirectory.appendingPathComponent("heardfix-\(UUID().uuidString)")
        suiteName = "heardfix-tests-\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: support)
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testKeepsItsFolderOutOfTheBackupOfTheDevice() throws {
        let files = try HeardfixFiles(supportDirectory: support, defaults: defaults)

        XCTAssertEqual(files.directory.lastPathComponent, "heardfix")
        XCTAssertTrue(files.isExcludedFromBackup)
        XCTAssertEqual(files.queueDirectory.path, support.appendingPathComponent("heardfix/queue").path)
        XCTAssertEqual(files.sentReportsFile.path, support.appendingPathComponent("heardfix/sent_reports.json").path)
    }

    func testCreatesTheInstallationIdOnceInAFileOfItsFolder() throws {
        let files = try HeardfixFiles(supportDirectory: support, defaults: defaults)

        let installationId = try files.installationId()

        XCTAssertNotNil(UUID(uuidString: installationId))
        XCTAssertEqual(installationId, installationId.lowercased())
        XCTAssertEqual(try files.installationId(), installationId)
        XCTAssertEqual(try String(contentsOf: files.directory.appendingPathComponent("installation_id"), encoding: .utf8), installationId)
    }

    func testTakesOverTheInstallationIdOfTheFlutterPluginThenErasesIt() throws {
        let flutterId = "9c2e4a61-0d3b-4f8e-a7c5-6b1d9e3f2a80"
        defaults.set(flutterId, forKey: "flutter.heardfix.installation_id")
        let files = try HeardfixFiles(supportDirectory: support, defaults: defaults)

        XCTAssertEqual(try files.installationId(), flutterId)
        XCTAssertNil(defaults.object(forKey: "flutter.heardfix.installation_id"))
        XCTAssertEqual(try files.installationId(), flutterId)
    }

    func testErasesAFlutterInstallationIdTheBackupRestoredBesideItsOwn() throws {
        let files = try HeardfixFiles(supportDirectory: support, defaults: defaults)
        let installationId = try files.installationId()
        defaults.set("9c2e4a61-0d3b-4f8e-a7c5-6b1d9e3f2a80", forKey: "flutter.heardfix.installation_id")

        XCTAssertEqual(try files.installationId(), installationId)
        XCTAssertNil(defaults.object(forKey: "flutter.heardfix.installation_id"))
    }

    func testKeepsShakeToReportOnUntilTheUserTurnsItOff() throws {
        let files = try HeardfixFiles(supportDirectory: support, defaults: defaults)

        XCTAssertTrue(files.shakeEnabled)
        files.saveShakeEnabled(false)

        XCTAssertFalse(files.shakeEnabled)
        XCTAssertEqual(defaults.object(forKey: "heardfix.shake_enabled") as? Bool, false)
    }

    func testTakesOverTheShakeSettingOfTheFlutterPluginThenErasesIt() throws {
        defaults.set(false, forKey: "flutter.heardfix.shake_enabled")
        let files = try HeardfixFiles(supportDirectory: support, defaults: defaults)

        XCTAssertFalse(files.shakeEnabled)
        XCTAssertNil(defaults.object(forKey: "flutter.heardfix.shake_enabled"))
        XCTAssertEqual(defaults.object(forKey: "heardfix.shake_enabled") as? Bool, false)
    }
}
