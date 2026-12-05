import Foundation
@testable import Heardfix
import XCTest

/// Apple refuses an app whose SDKs call a required reason API without saying
/// why: each one Heardfix calls is declared.
final class PrivacyManifestTests: XCTestCase {
    func testDeclaresEachRequiredReasonApiItCalls() throws {
        let manifest = try Self.manifest()
        let accessed = try XCTUnwrap(manifest["NSPrivacyAccessedAPITypes"] as? [[String: Any]])

        let reasons = Dictionary(uniqueKeysWithValues: accessed.compactMap { entry in
            (entry["NSPrivacyAccessedAPIType"] as? String).map { ($0, entry["NSPrivacyAccessedAPITypeReasons"] as? [String] ?? []) }
        })

        XCTAssertEqual(reasons["NSPrivacyAccessedAPICategoryUserDefaults"], ["CA92.1"], "HeardfixFiles keeps the shake setting")
        XCTAssertEqual(reasons["NSPrivacyAccessedAPICategoryDiskSpace"], ["7D9E.1"], "the free storage goes with a report the user sends")
        XCTAssertEqual(reasons["NSPrivacyAccessedAPICategoryFileTimestamp"], ["C617.1"], "the dates of install and update of the app")
        XCTAssertEqual(manifest["NSPrivacyTracking"] as? Bool, false)
    }

    /// The installation id links the reports of one installation, and the
    /// email to a person: everything a report carries goes with them.
    func testLinksEveryDataOfAReportToTheUser() throws {
        let collected = try XCTUnwrap(Self.manifest()["NSPrivacyCollectedDataTypes"] as? [[String: Any]])

        for entry in collected {
            XCTAssertEqual(entry["NSPrivacyCollectedDataTypeLinked"] as? Bool, true, entry["NSPrivacyCollectedDataType"] as? String ?? "")
        }
        XCTAssertTrue(collected.contains { $0["NSPrivacyCollectedDataType"] as? String == "NSPrivacyCollectedDataTypeDeviceID" })
    }

    private static func manifest() throws -> [String: Any] {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        return try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
    }
}
