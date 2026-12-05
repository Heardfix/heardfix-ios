#if canImport(UIKit)
@testable import HeardfixCore
@testable import HeardfixUI
import UIKit
import XCTest

@available(iOS 16, *)
final class PhotoEditorTests: XCTestCase {
    private let photo = CGSize(width: 400, height: 300)
    private let red = PhotoPalette.colors[0]

    func testTurnsPointsOfTheStageIntoPixelsOfTheCropShown() {
        let crop = CGRect(x: 100, y: 50, width: 200, height: 100)
        let margin: CGFloat = 22
        let fit = Fit(shown: crop, in: CGSize(width: 444, height: 344), margin: margin)
        let pixel = CGPoint(x: 150, y: 75)

        let onScreen = fit.onScreen(pixel)
        let onStage = CGPoint(x: onScreen.x + fit.origin.x, y: onScreen.y + fit.origin.y)

        XCTAssertEqual(fit.scale, 2)
        XCTAssertEqual(fit.onScreen(crop.origin), .zero, "the crop starts where the photo shown starts")
        XCTAssertEqual(fit.inPhoto(onStage), pixel)
        XCTAssertEqual(fit.inPhoto(fit.origin), crop.origin)
    }

    func testUndoesAndRedoesEachRetouchThenEverythingAtOnce() {
        var state = PhotoEditorState(photo: photo, retouch: nil)
        state.apply { $0.masks.append(CGRect(x: 10, y: 10, width: 50, height: 50)) }
        state.apply { $0.crop = CGRect(x: 0, y: 0, width: 200, height: 150) }

        state.undo()
        XCTAssertEqual(state.retouch.crop, CGRect(origin: .zero, size: photo))
        state.redo()
        XCTAssertEqual(state.retouch.crop.width, 200)
        state.reset()
        XCTAssertTrue(state.retouch.isUntouched(for: photo))
        state.undo()
        XCTAssertEqual(state.retouch.masks.count, 1)
    }

    func testErasesEverythingOneGestureTouchesAsOneStep() {
        var state = PhotoEditorState(photo: photo, retouch: nil)
        let stroke = StrokeMark(color: red, width: 6, points: [CGPoint(x: 0, y: 100), CGPoint(x: 400, y: 100)])
        state.apply { $0.marks.append(.stroke(stroke)) }
        state.apply { $0.masks.append(CGRect(x: 180, y: 180, width: 40, height: 40)) }

        XCTAssertTrue(state.erase(at: CGPoint(x: 50, y: 104), tolerance: 2, joiningLastStep: false, labelBox: RetouchRenderer.box))
        XCTAssertTrue(state.erase(at: CGPoint(x: 200, y: 200), tolerance: 2, joiningLastStep: true, labelBox: RetouchRenderer.box))

        XCTAssertTrue(state.retouch.marks.isEmpty)
        XCTAssertTrue(state.retouch.masks.isEmpty)
        state.undo()
        XCTAssertEqual(state.retouch.marks.count, 1)
        XCTAssertEqual(state.retouch.masks.count, 1)
    }

    func testCountsADragAsOneStepToUndo() {
        var state = PhotoEditorState(photo: photo, retouch: nil)
        let before = state.retouch
        for width in [300, 250, 200] {
            var changed = before
            changed.crop = CGRect(x: 0, y: 0, width: CGFloat(width), height: 300)
            state.setLive(changed)
        }

        state.commitLive(from: before)
        state.undo()

        XCTAssertEqual(state.retouch, before)
        XCTAssertFalse(state.canUndo)
    }

    func testLeavesNoTraceOfADragTheSystemCancelled() {
        var state = PhotoEditorState(photo: photo, retouch: nil)
        let before = state.retouch
        var changed = before
        changed.crop = CGRect(x: 100, y: 100, width: 200, height: 100)
        state.setLive(changed)

        state.cancelLive(from: before)

        XCTAssertEqual(state.retouch, before)
        XCTAssertFalse(state.canUndo)
    }

    func testMovesTheCropFrameByItsHandlesInsideThePhoto() {
        let crop = CGRect(x: 100, y: 100, width: 200, height: 100)
        let bounds = CGRect(origin: .zero, size: photo)

        XCTAssertEqual(CropHandle.at(CGPoint(x: 102, y: 98), crop: crop, grab: 10), .topLeft)
        XCTAssertEqual(CropHandle.at(CGPoint(x: 200, y: 205), crop: crop, grab: 10), .bottom)
        XCTAssertEqual(CropHandle.at(CGPoint(x: 200, y: 150), crop: crop, grab: 10), .frame)
        XCTAssertNil(CropHandle.at(CGPoint(x: 10, y: 10), crop: crop, grab: 10))
        XCTAssertEqual(CropHandle.frame.moved(crop, by: CGSize(width: 500, height: 0), bounds: bounds, minSize: 40), CGRect(x: 200, y: 100, width: 200, height: 100))
        XCTAssertEqual(CropHandle.right.moved(crop, by: CGSize(width: -190, height: 0), bounds: bounds, minSize: 40), CGRect(x: 100, y: 100, width: 40, height: 100))
    }

    /// A photo less high than the reach of a handle: the crop stays on it.
    func testKeepsTheCropOfANarrowPhotoInsideIt() {
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 40)

        let moved = CropHandle.bottom.moved(bounds, by: CGSize(width: 0, height: -10), bounds: bounds, minSize: 45)

        XCTAssertEqual(moved, bounds)
    }

    func testMovesAHiddenAreaWiderThanTheCropWholeInsideThePhoto() {
        var state = PhotoEditorState(photo: photo, retouch: nil)
        state.apply { $0.masks.append(CGRect(x: 0, y: 0, width: 400, height: 30)) }
        state.apply { $0.crop = CGRect(x: 100, y: 0, width: 200, height: 300) }

        let moved = state.movingMask(0, handle: .frame, from: state.retouch, by: CGSize(width: 10, height: 20), minSize: 40)

        XCTAssertEqual(moved.masks, [CGRect(x: 0, y: 20, width: 400, height: 30)], "a larger crop later shows it hidden whole")
    }

    func testExportsTheCroppedPhotoInPixelsOfTheOriginalAndInItsFormat() throws {
        let renderer = try XCTUnwrap(RetouchRenderer(attachment: ReportAttachment(data: try XCTUnwrap(image().pngData()), fileExtension: "png")))
        let retouch = Retouch(crop: CGRect(x: 0, y: 0, width: 200, height: 150), masks: [CGRect(x: 0, y: 0, width: 100, height: 100)])

        let exported = renderer.export(retouch)

        XCTAssertEqual(exported.fileExtension, "png")
        let decoded = try XCTUnwrap(UIImage(data: exported.data))
        XCTAssertEqual(decoded.size, CGSize(width: 200, height: 150))
        XCTAssertEqual(decoded.scale, 1)
    }

    func testHidesAnAreaUnderBlocksOfOneColorEach() throws {
        let renderer = try XCTUnwrap(RetouchRenderer(attachment: ReportAttachment(data: try XCTUnwrap(image().pngData()), fileExtension: "png")))
        let mask = CGRect(x: 180, y: 0, width: 40, height: 40)

        let rendered = renderer.render(Retouch(crop: CGRect(origin: .zero, size: photo), masks: [mask]))

        let block = renderer.pixels.blocks(of: mask, block: PhotoEditSizes.maskBlock(photo)).first
        XCTAssertEqual(try color(of: rendered, at: CGPoint(x: 181, y: 1)), block?.color)
    }

    /// Half red, half blue, so that a mask across the middle averages them.
    private func image() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: photo, format: format).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 200, height: 300))
            UIColor.blue.setFill()
            context.fill(CGRect(x: 200, y: 0, width: 200, height: 300))
        }
    }

    private func color(of image: UIImage, at point: CGPoint) throws -> RGBColor {
        let data = try XCTUnwrap(image.pngData())
        let pixels = try XCTUnwrap(RetouchRenderer(attachment: ReportAttachment(data: data, fileExtension: "png"))).pixels
        let offset = (Int(point.y) * pixels.width + Int(point.x)) * 4
        return RGBColor(red: pixels.bytes[offset], green: pixels.bytes[offset + 1], blue: pixels.bytes[offset + 2])
    }
}
#endif
