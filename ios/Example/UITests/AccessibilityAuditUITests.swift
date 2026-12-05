import XCTest

/// The accessibility audit of Xcode on the screens of Heardfix: labels, hit
/// regions, traits and actions. It flags Dynamic Type, clipped text and
/// contrast on the system fonts and colors of SwiftUI too: those three are
/// checked by hand on an iPhone, with VoiceOver. The audit came with iOS 17.
@available(iOS 17, *)
@MainActor
final class AccessibilityAuditUITests: XCTestCase {
    private var app: XCUIApplication!
    private let timeout: TimeInterval = 10
    private static let audited = XCUIAccessibilityAuditType.all.subtracting([.dynamicType, .textClipped, .contrast])

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-heardfix-ui-test", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
    }

    func testTheFormPassesTheAudit() throws {
        app.launch()
        app.buttons["example.reportScreen"].tap()
        XCTAssertTrue(app.textFields["heardfix.title"].waitForExistence(timeout: timeout))

        try app.performAccessibilityAudit(for: Self.audited)
    }

    func testThePhotoEditorPassesTheAudit() throws {
        app.launch()
        app.buttons["example.reportScreen"].tap()
        let screenshot = app.buttons["heardfix.screenshot"]
        XCTAssertTrue(screenshot.waitForExistence(timeout: timeout))
        screenshot.tap()
        XCTAssertTrue(app.buttons["heardfix.editor.done"].waitForExistence(timeout: timeout))

        try app.performAccessibilityAudit(for: Self.audited)
    }

    func testTheDoneTopicsPassTheAudit() throws {
        app.launchArguments.append("-heardfix-done-topics")
        app.launch()
        XCTAssertTrue(app.buttons["heardfix.doneDismiss"].waitForExistence(timeout: timeout))

        // The check and the icons of the cards look like text to the audit: decorations, hidden from VoiceOver.
        try app.performAccessibilityAudit(for: Self.audited) { issue in
            issue.auditType == .elementDetection && issue.element == nil
        }
    }
}
