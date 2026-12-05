import XCTest

/// Takes the screenshots of the iOS guide, in English and in French, into
/// docs/sdks/images and docs/fr/sdks/images. Skipped unless
/// `composer docs:ios-screenshots` runs it.
@MainActor
final class GuideScreenshotsUITests: XCTestCase {
    private static let repository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private let timeout: TimeInterval = 10
    /// Lets an animation end before the screenshot.
    private let settleSeconds: UInt32 = 1
    /// The margin of the editor around the photo, in points.
    private let editorMargin: CGFloat = 22
    private let profileTab = 1
    private let dragSeconds = 0.3
    /// Between the error and the line that underlines it, in points of the
    /// app.
    private let underlineGap: CGFloat = 6

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HEARDFIX_DOCS_SCREENSHOTS"] == "1", "composer docs:ios-screenshots takes them")
        continueAfterFailure = false
    }

    func testTakesTheScreenshotsOfTheGuideInEnglish() throws {
        try takeScreenshots(language: "en", locale: "en_US", folder: "docs/sdks/images")
    }

    func testTakesTheScreenshotsOfTheGuideInFrench() throws {
        try takeScreenshots(language: "fr", locale: "fr_FR", folder: "docs/fr/sdks/images")
    }

    private func takeScreenshots(language: String, locale: String, folder: String) throws {
        let directory = Self.repository.appendingPathComponent(folder)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let app = XCUIApplication()
        app.launchArguments = ["-heardfix-ui-test", "-AppleLanguages", "(\(language))", "-AppleLocale", locale]
        app.launch()

        app.tabBars.buttons.element(boundBy: profileTab).tap()
        XCTAssertTrue(app.buttons["heardfix.reportRow"].waitForExistence(timeout: timeout))
        try save(app, as: "ios-entries", in: directory)

        app.buttons["heardfix.reportRow"].tap()
        XCTAssertTrue(app.textFields["heardfix.title"].waitForExistence(timeout: timeout))
        try save(app, as: "ios-form", in: directory)
        app.buttons["heardfix.close"].tap()

        app.tabBars.buttons.element(boundBy: 0).tap()
        try editTheFailedPayment(app)
        try save(app, as: "ios-editor", in: directory)

        app.terminate()
        app.launchArguments.append("-heardfix-done-topics")
        app.launch()
        XCTAssertTrue(app.buttons["heardfix.doneDismiss"].waitForExistence(timeout: timeout))
        try save(app, as: "ios-done-topics", in: directory)
    }

    /// Reports the cart once its payment failed, hides the address and
    /// underlines the error, as a user would.
    private func editTheFailedPayment(_ app: XCUIApplication) throws {
        app.buttons["example.pay"].tap()
        let error = app.descendants(matching: .any).matching(identifier: "example.paymentError").firstMatch
        XCTAssertTrue(error.waitForExistence(timeout: timeout))
        let address = app.staticTexts["example.address"].frame
        let errorFrame = error.frame
        let screen = app.windows.firstMatch.frame.size

        app.buttons["example.reportScreen"].tap()
        let screenshot = app.buttons["heardfix.screenshot"]
        XCTAssertTrue(screenshot.waitForExistence(timeout: timeout))
        screenshot.tap()
        let stage = app.descendants(matching: .any)["heardfix.editor.photo"]
        XCTAssertTrue(stage.waitForExistence(timeout: timeout))
        let photo = photoFrame(in: stage.frame, screen: screen)
        let origin = app.coordinate(withNormalizedOffset: .zero)
        func onPhoto(_ point: CGPoint) -> XCUICoordinate {
            origin.withOffset(CGVector(
                dx: photo.minX + point.x * photo.width / screen.width,
                dy: photo.minY + point.y * photo.height / screen.height
            ))
        }

        app.buttons["heardfix.editor.tool.mask"].tap()
        onPhoto(CGPoint(x: address.minX, y: address.minY))
            .press(forDuration: dragSeconds, thenDragTo: onPhoto(CGPoint(x: address.maxX, y: address.maxY)))
        app.buttons["heardfix.editor.tool.draw"].tap()
        let underline = errorFrame.maxY + underlineGap
        onPhoto(CGPoint(x: errorFrame.minX, y: underline))
            // To the margin on the right, as far as the margin on the left:
            // the query finds the icon of the error, not its text.
            .press(forDuration: dragSeconds, thenDragTo: onPhoto(CGPoint(x: screen.width - errorFrame.minX, y: underline)))
    }

    /// The photo fitted in the stage of the editor, inside its margin.
    private func photoFrame(in stage: CGRect, screen: CGSize) -> CGRect {
        let room = stage.insetBy(dx: editorMargin, dy: editorMargin)
        let scale = min(room.width / screen.width, room.height / screen.height)
        let size = CGSize(width: screen.width * scale, height: screen.height * scale)
        return CGRect(x: room.midX - size.width / 2, y: room.midY - size.height / 2, width: size.width, height: size.height)
    }

    private func save(_ app: XCUIApplication, as name: String, in directory: URL) throws {
        sleep(settleSeconds)
        try app.screenshot().pngRepresentation.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
