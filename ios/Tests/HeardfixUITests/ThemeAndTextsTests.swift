#if canImport(UIKit)
import Foundation
@testable import HeardfixUI
import XCTest

@available(iOS 16, *)
final class ThemeAndTextsTests: XCTestCase {
    private let tokens = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("sdk-spec/theme-tokens.json")

    func testNamesTheColorRolesAsTheThemeTokensOfSdkSpec() throws {
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: tokens)) as? [String: Any])
        let roles = try XCTUnwrap(json["colors"] as? [String: Any])

        XCTAssertEqual(Set(HeardfixTheme.Colors().byTokenName.keys), Set(roles.keys))
    }

    func testReadsTheColorsOfTheExampleOfSdkSpec() throws {
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: tokens)) as? [String: Any])
        let example = try XCTUnwrap(json["example"] as? [String: Any])
        for appearance in ["light", "dark"] {
            for (role, hex) in try XCTUnwrap(example[appearance] as? [String: String]) {
                XCTAssertNotNil(HeardfixTheme.uiColor(hex), "\(appearance) \(role)")
            }
        }
        XCTAssertNil(HeardfixTheme.uiColor("1F6FEB"))
        XCTAssertNil(HeardfixTheme.uiColor("#1F6FEBFF"))
    }

    func testShowsTheLanguageOfTheAppThenEnglish() {
        let custom = HeardfixStrings.fr.with(\.submit, "Valider")

        XCTAssertEqual(HeardfixStrings.forLanguage("fr-FR").submit, "Envoyer")
        XCTAssertEqual(HeardfixStrings.forLanguage("fr_CA", translations: ["fr": custom]).submit, "Valider")
        XCTAssertEqual(HeardfixStrings.forLanguage("de-DE").submit, "Send")
    }

    func testSummarizesTheTechnicalLogInEachLanguage() {
        XCTAssertEqual(HeardfixStrings.en.technicalLogSummary(1, 2), "Technical log: 1 line, 2 errors")
        XCTAssertEqual(HeardfixStrings.fr.technicalLogSummary(2, 1), "Journal technique : 2 lignes, 1 erreur")
    }
}

extension HeardfixStrings {
    func with<Value>(_ key: WritableKeyPath<HeardfixStrings, Value>, _ value: Value) -> HeardfixStrings {
        var strings = self
        strings[keyPath: key] = value
        return strings
    }
}
#endif
