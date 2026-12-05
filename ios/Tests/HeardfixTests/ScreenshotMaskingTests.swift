#if canImport(UIKit)
@testable import Heardfix
@testable import HeardfixCore
import SwiftUI
import UIKit
import WebKit
import XCTest

/// The boxes a screenshot gets, read in its pixels.
@MainActor
final class ScreenshotMaskingTests: XCTestCase {
    private static let windowFrame = CGRect(x: 0, y: 0, width: 320, height: 480)
    private static let fieldFrame = CGRect(x: 20, y: 40, width: 200, height: 44)
    private static let areaFrame = CGRect(x: 10, y: 100, width: 300, height: 300)
    private static let fieldInAreaFrame = CGRect(x: 10, y: 10, width: 200, height: 44)
    private static let secureFieldInAreaFrame = CGRect(x: 10, y: 80, width: 200, height: 44)
    private static let markedViewInAreaFrame = CGRect(x: 10, y: 150, width: 200, height: 44)
    private static let swiftUIFieldWidth: CGFloat = 200
    private static let channelTolerance = 1
    private static let rgbaBytes = 4
    private static let bitsPerChannel = 8

    func testCoversASecureFieldWithTheCoverColor() throws {
        let field = UITextField(frame: Self.fieldFrame)
        field.isSecureTextEntry = true
        field.text = "correct horse"

        let screenshot = capture([field], maskFields: .sensitive)

        XCTAssertTrue(try isCovered(screenshot, at: center(of: field)))
    }

    func testLeavesAPlainFieldReadableUnlessEveryFieldIsCovered() throws {
        let field = UITextField(frame: Self.fieldFrame)
        field.text = "Camille"

        XCTAssertFalse(try isCovered(capture([field], maskFields: .sensitive), at: center(of: field)))
        XCTAssertTrue(try isCovered(capture([field], maskFields: .all), at: center(of: field)))
    }

    func testCoversAFieldByItsContentTypeItsIdentifierOrItsValue() throws {
        let oneTimeCode = UITextField(frame: Self.fieldFrame)
        oneTimeCode.textContentType = .oneTimeCode
        let iban = UITextField(frame: Self.fieldFrame)
        iban.accessibilityIdentifier = "iban"
        let value = UITextField(frame: Self.fieldFrame)
        value.text = "FR76 3000 6000 0112 3456 7890 189"

        for field in [oneTimeCode, iban, value] {
            XCTAssertTrue(try isCovered(capture([field], maskFields: .sensitive), at: center(of: field)))
        }
    }

    func testCoversAMarkedViewWholeAndLeavesTheTextOfTheScreenReadable() throws {
        let marked = UILabel(frame: Self.fieldFrame)
        marked.text = "Blood pressure 12/8"
        marked.heardfixMask()
        let text = UILabel(frame: Self.areaFrame)
        text.text = "Readable"

        let screenshot = capture([marked, text], maskFields: .sensitive)

        XCTAssertTrue(try isCovered(screenshot, at: center(of: marked)))
        XCTAssertTrue(try isCovered(screenshot, at: CGPoint(x: marked.frame.minX + 1, y: marked.frame.minY + 1)))
        XCTAssertFalse(try isCovered(screenshot, at: center(of: text)))
    }

    func testLeavesTheFieldsOfAnUnmaskedViewReadableButItsSensitiveFieldsAndMarkedViews() throws {
        let area = UIView(frame: Self.areaFrame)
        area.heardfixUnmask()
        let field = UITextField(frame: Self.fieldInAreaFrame)
        field.text = "Camille"
        let secureField = UITextField(frame: Self.secureFieldInAreaFrame)
        secureField.isSecureTextEntry = true
        let marked = UIView(frame: Self.markedViewInAreaFrame)
        marked.heardfixMask()
        [field, secureField, marked].forEach(area.addSubview)
        let outside = UITextField(frame: Self.fieldFrame)

        let screenshot = capture([area, outside], maskFields: .all)

        XCTAssertFalse(try isCovered(screenshot, at: center(of: field)))
        XCTAssertTrue(try isCovered(screenshot, at: center(of: secureField)))
        XCTAssertTrue(try isCovered(screenshot, at: center(of: marked)))
        XCTAssertTrue(try isCovered(screenshot, at: center(of: outside)))
    }

    func testCoversAWebViewWholeWhenEveryFieldIsCovered() throws {
        let webView = WKWebView(frame: Self.fieldFrame)

        XCTAssertFalse(try isCovered(capture([webView], maskFields: .sensitive), at: center(of: webView)))
        XCTAssertTrue(try isCovered(capture([webView], maskFields: .all), at: center(of: webView)))
    }

    func testSkipsTheHiddenAndTransparentFields() throws {
        let hidden = UITextField(frame: Self.fieldFrame)
        hidden.isSecureTextEntry = true
        hidden.isHidden = true
        let transparent = UITextField(frame: Self.areaFrame)
        transparent.isSecureTextEntry = true
        transparent.alpha = 0

        let screenshot = capture([hidden, transparent], maskFields: .all)

        XCTAssertFalse(try isCovered(screenshot, at: center(of: hidden)))
        XCTAssertFalse(try isCovered(screenshot, at: center(of: transparent)))
    }

    /// The raw values Apple gives the content types: those of a secret or a
    /// card are sensitive hints, the others stay readable.
    func testReadsTheContentTypesOfIosAsTheRuleSays() {
        var sensitive: [UITextContentType] = [.password, .newPassword, .oneTimeCode, .creditCardNumber]
        if #available(iOS 17, *) { sensitive += [.creditCardSecurityCode, .creditCardExpiration] }
        let readable: [UITextContentType] = [.emailAddress, .username, .telephoneNumber]

        for type in sensitive { XCTAssertTrue(SensitiveFields.isSensitiveHint(type.rawValue), type.rawValue) }
        for type in readable { XCTAssertFalse(SensitiveFields.isSensitiveHint(type.rawValue), type.rawValue) }
    }

    func testCoversASwiftUISecureField() throws {
        let window = show(SecureField("Password", text: .constant("correct horse")).frame(width: Self.swiftUIFieldWidth))
        let field = try XCTUnwrap(textFields(in: window).first)
        XCTAssertTrue(field.isSecureTextEntry)

        let screenshot = Heardfix.coveredScreenshot(of: window, maskFields: .sensitive)

        XCTAssertTrue(try isCovered(screenshot, at: center(of: field)))
    }

    func testReadsTheContentTypeOfASwiftUITextField() throws {
        let window = show(
            TextField("Code", text: .constant("123456"))
                .textContentType(.oneTimeCode)
                .frame(width: Self.swiftUIFieldWidth)
        )
        let field = try XCTUnwrap(textFields(in: window).first)

        XCTAssertEqual(field.textContentType, .oneTimeCode)
        XCTAssertTrue(try isCovered(Heardfix.coveredScreenshot(of: window, maskFields: .sensitive), at: center(of: field)))
    }

    func testCoversASwiftUIViewMarkedMask() throws {
        let window = show(Text("Blood pressure 12/8").frame(width: Self.swiftUIFieldWidth).heardfixMask())
        let marker = try XCTUnwrap(allViews(in: window).first { $0.heardfixMark == .mask })

        XCTAssertTrue(try isCovered(Heardfix.coveredScreenshot(of: window, maskFields: .sensitive), at: center(of: marker)))
    }

    func testLeavesTheTextFieldsOfASwiftUIViewMarkedUnmaskReadableButItsSecureFields() throws {
        let window = show(
            VStack {
                TextField("Name", text: .constant("Camille"))
                SecureField("Password", text: .constant("correct horse"))
            }
            .frame(width: Self.swiftUIFieldWidth)
            .heardfixUnmask()
        )
        let fields = textFields(in: window)
        let plain = try XCTUnwrap(fields.first { !$0.isSecureTextEntry })
        let secure = try XCTUnwrap(fields.first { $0.isSecureTextEntry })

        let screenshot = Heardfix.coveredScreenshot(of: window, maskFields: .all)

        XCTAssertFalse(try isCovered(screenshot, at: center(of: plain)))
        XCTAssertTrue(try isCovered(screenshot, at: center(of: secure)))
    }

    /// A sheet is the root view of its own view controller, beside the
    /// screen it covers in the window.
    func testCoversTheFieldsOfASheetOverASwiftUIViewMarkedUnmask() throws {
        let window = show(Color.white.frame(maxWidth: .infinity, maxHeight: .infinity).heardfixUnmask())
        let sheet = UIViewController()
        sheet.view.frame = Self.areaFrame
        let field = UITextField(frame: Self.fieldInAreaFrame)
        field.text = "Camille"
        sheet.view.addSubview(field)
        window.addSubview(sheet.view)
        window.layoutIfNeeded()

        let screenshot = Heardfix.coveredScreenshot(of: window, maskFields: .all)

        XCTAssertTrue(try isCovered(screenshot, at: center(of: field)))
    }

    private func capture(_ views: [UIView], maskFields: HeardfixOptions.MaskFields) -> UIImage {
        let controller = UIViewController()
        controller.view.backgroundColor = .white
        views.forEach(controller.view.addSubview)
        return Heardfix.coveredScreenshot(of: window(showing: controller), maskFields: maskFields)
    }

    private func show(_ content: some View) -> UIWindow {
        window(showing: UIHostingController(rootView: content))
    }

    private func window(showing controller: UIViewController) -> UIWindow {
        let window = UIWindow(frame: Self.windowFrame)
        window.rootViewController = controller
        window.isHidden = false
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date())
        addTeardownBlock { window.isHidden = true }
        return window
    }

    private func allViews(in view: UIView) -> [UIView] {
        [view] + view.subviews.flatMap(allViews)
    }

    private func textFields(in window: UIWindow) -> [UITextField] {
        allViews(in: window).compactMap { $0 as? UITextField }
    }

    private func center(of view: UIView) -> CGPoint {
        let frame = view.convert(view.bounds, to: nil)
        return CGPoint(x: frame.midX, y: frame.midY)
    }

    /// Whether the pixel at `point`, in points of the window, has the cover
    /// color, read in 8 bit sRGB whatever the color space of the screenshot.
    private func isCovered(_ screenshot: UIImage, at point: CGPoint) throws -> Bool {
        let image = try XCTUnwrap(screenshot.cgImage)
        let pixelRect = CGRect(x: (point.x * screenshot.scale).rounded(.down), y: (point.y * screenshot.scale).rounded(.down), width: 1, height: 1)
        let pixelImage = try XCTUnwrap(image.cropping(to: pixelRect))
        var pixel = [UInt8](repeating: 0, count: Self.rgbaBytes)
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        try pixel.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: Self.bitsPerChannel, bytesPerRow: Self.rgbaBytes,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(pixelImage, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        let cover = SensitiveFields.coverColor
        let expected = [cover.red, cover.green, cover.blue, UInt8.max]
        return zip(pixel, expected).allSatisfy { abs(Int($0) - Int($1)) <= Self.channelTolerance }
    }
}
#endif
