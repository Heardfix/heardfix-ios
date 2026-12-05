import XCTest

/// The form as a user goes through it, against the back office of the UI
/// tests of the example app.
@MainActor
final class ReportFormUITests: XCTestCase {
    private var app: XCUIApplication!
    private let timeout: TimeInterval = 10

    override func setUp() async throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-heardfix-ui-test", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
    }

    func testSendsAReportFromTheSettingsRow() {
        openProfile()
        app.buttons["heardfix.reportRow"].tap()
        let title = app.textFields["heardfix.title"]
        XCTAssertTrue(title.waitForExistence(timeout: timeout))

        title.tap()
        title.typeText("ab")
        app.buttons["heardfix.submit"].tap()
        XCTAssertTrue(app.staticTexts["Between 3 and 120 characters"].waitForExistence(timeout: timeout))

        title.tap()
        title.typeText("c sound")
        let description = app.textFields["heardfix.description"]
        description.tap()
        description.typeText("No sound after a call.")
        app.buttons["heardfix.submit"].tap()

        XCTAssertTrue(app.staticTexts["Thank you, your report has been sent."].waitForExistence(timeout: timeout))
        XCTAssertFalse(app.buttons["heardfix.close"].exists, "the result has a single Close button")
        app.buttons["heardfix.resultClose"].tap()
        XCTAssertTrue(app.buttons["heardfix.reportRow"].waitForExistence(timeout: timeout))
    }

    func testSendsAProblemWithTheScreenshotOfAButton() {
        app.buttons["example.reportScreen"].tap()
        let title = app.textFields["heardfix.title"]
        XCTAssertTrue(title.waitForExistence(timeout: timeout))
        XCTAssertFalse(app.segmentedControls["heardfix.kind"].exists, "a button asking for a bug offers no choice")

        title.tap()
        title.typeText("Sound does not start")
        app.textFields["heardfix.description"].tap()
        app.textFields["heardfix.description"].typeText("No sound.")
        app.switches["heardfix.attachScreenshot"].switches.firstMatch.tap()
        app.buttons["heardfix.submit"].tap()

        XCTAssertTrue(app.staticTexts["Thank you, your report has been sent."].waitForExistence(timeout: timeout))
    }

    func testDrawsOnTheScreenshotThenGoesBackToTheForm() {
        app.buttons["example.reportScreen"].tap()
        let screenshot = app.buttons["heardfix.screenshot"]
        XCTAssertTrue(screenshot.waitForExistence(timeout: timeout))

        screenshot.tap()
        XCTAssertTrue(app.buttons["heardfix.editor.done"].waitForExistence(timeout: timeout), "the editor opens")
        let photo = app.descendants(matching: .any)["heardfix.editor.photo"]
        XCTAssertTrue(photo.waitForExistence(timeout: timeout), app.debugDescription)
        XCTAssertFalse(app.buttons["heardfix.editor.undo"].isEnabled)
        photo.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.3))
            .press(forDuration: 0.1, thenDragTo: photo.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.6)))

        XCTAssertTrue(app.buttons["heardfix.editor.undo"].isEnabled, "the stroke is a step to undo")
        app.buttons["heardfix.editor.done"].tap()
        XCTAssertTrue(app.textFields["heardfix.title"].waitForExistence(timeout: timeout))
    }

    func testKeepsThePhotoSizeFromOneToolToTheOther() {
        let stage = openEditorOnTheScreenshot()
        let first = stage.frame

        for tool in ["draw", "mask", "crop", "text", "erase"] {
            app.buttons["heardfix.editor.tool.\(tool)"].tap()
            XCTAssertEqual(stage.frame, first, tool)
        }
    }

    func testGrabsACornerOfTheCropFrameFromOutsideThePhoto() {
        let stage = openEditorOnTheScreenshot()
        app.buttons["heardfix.editor.tool.crop"].tap()
        let photo = photoFrame(in: stage.frame)
        let outside: CGFloat = 12
        let inward: CGFloat = 60

        let origin = app.coordinate(withNormalizedOffset: .zero)
        let outsideCorner = origin.withOffset(CGVector(dx: photo.maxX + outside, dy: photo.maxY + outside))
        outsideCorner.press(forDuration: 0.1, thenDragTo: outsideCorner.withOffset(CGVector(dx: -inward, dy: -inward)))

        XCTAssertTrue(app.buttons["heardfix.editor.undo"].isEnabled, "the crop moved")
    }

    func testTypesATextInPlaceOnThePhoto() {
        let stage = openEditorOnTheScreenshot()
        app.buttons["heardfix.editor.tool.text"].tap()
        let photo = photoFrame(in: stage.frame)
        let origin = app.coordinate(withNormalizedOffset: .zero)

        origin.withOffset(CGVector(dx: photo.midX, dy: photo.midY)).tap()
        let entry = app.textFields["heardfix.editor.textEntry"]
        XCTAssertTrue(entry.waitForExistence(timeout: timeout), "the text is typed on the photo, without a dialog")
        XCTAssertEqual(app.alerts.count, 0)
        entry.typeText("Here")
        origin.withOffset(CGVector(dx: photo.midX, dy: photo.minY + photo.height / 4)).tap()

        XCTAssertFalse(entry.exists, "touching the photo elsewhere adds the text")
        XCTAssertTrue(app.buttons["heardfix.editor.undo"].isEnabled)
    }

    func testAsksBeforeDiscardingATextStillTyped() {
        let stage = openEditorOnTheScreenshot()
        app.buttons["heardfix.editor.tool.text"].tap()
        let photo = photoFrame(in: stage.frame)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: photo.midX, dy: photo.midY)).tap()
        let entry = app.textFields["heardfix.editor.textEntry"]
        XCTAssertTrue(entry.waitForExistence(timeout: timeout))
        entry.typeText("Here")

        app.buttons["heardfix.editor.discard"].tap()

        XCTAssertTrue(app.staticTexts["Discard your retouches?"].waitForExistence(timeout: timeout), "the text typed is a retouch to lose")
    }

    /// The second tab of the example app holds the entries of Heardfix.
    private func openProfile() {
        let profileTab = 1
        app.tabBars.buttons.element(boundBy: profileTab).tap()
    }

    /// The editor of the screenshot: the photo has the shape of the screen.
    private func openEditorOnTheScreenshot() -> XCUIElement {
        app.buttons["example.reportScreen"].tap()
        let screenshot = app.buttons["heardfix.screenshot"]
        XCTAssertTrue(screenshot.waitForExistence(timeout: timeout))
        screenshot.tap()
        let stage = app.descendants(matching: .any)["heardfix.editor.photo"]
        XCTAssertTrue(stage.waitForExistence(timeout: timeout), app.debugDescription)
        return stage
    }

    /// The photo fitted in the stage, inside its margin.
    private func photoFrame(in stage: CGRect) -> CGRect {
        let editorMargin: CGFloat = 22
        let screen = app.windows.firstMatch.frame.size
        let room = stage.insetBy(dx: editorMargin, dy: editorMargin)
        let scale = min(room.width / screen.width, room.height / screen.height)
        let size = CGSize(width: screen.width * scale, height: screen.height * scale)
        return CGRect(x: room.midX - size.width / 2, y: room.midY - size.height / 2, width: size.width, height: size.height)
    }

    func testClosesWithoutSending() {
        openProfile()
        app.buttons["heardfix.reportRow"].tap()
        XCTAssertTrue(app.segmentedControls["heardfix.kind"].waitForExistence(timeout: timeout))

        app.segmentedControls["heardfix.kind"].buttons["An idea"].tap()
        XCTAssertTrue(app.navigationBars["Suggest an idea"].exists)
        app.buttons["heardfix.close"].tap()

        XCTAssertTrue(app.buttons["heardfix.reportRow"].waitForExistence(timeout: timeout))
    }
}
