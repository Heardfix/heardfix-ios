import Foundation
@testable import HeardfixCore
import XCTest
#if canImport(CoreGraphics)
import CoreGraphics
#endif

final class PhotoEditsTests: XCTestCase {
    func testMeasuresAndHidesAsThePhotoEditorVectorsOfSdkSpecSay() throws {
        for testCase in try SdkSpec.cases("vectors/photo-edits.json") {
            switch try testCase.string("check") {
            case "sizes": try checkSizes(testCase)
            case "area": try checkArea(testCase)
            case "eraser": try checkEraser(testCase)
            case "mask": try checkMask(testCase)
            default: XCTFail("Unknown check of \(testCase.name)")
            }
        }
    }

    func testHidesOnlyThePixelsOfThePhotoUnderAnAreaThatGoesPastIt() {
        let gray: [UInt8] = [100, 100, 100, 255]
        let original = OriginalPixels(bytes: Array(repeating: gray, count: 4 * 4).flatMap { $0 }, width: 4)

        let blocks = original.blocks(of: CGRect(x: -2, y: 2, width: 4, height: 4), block: 2)

        XCTAssertEqual(blocks.map(\.cell), [CGRect(x: 0, y: 2, width: 2, height: 2)])
        XCTAssertEqual(blocks.first?.color, RGBColor(red: 100, green: 100, blue: 100))
    }

    func testDrawsAPhotoOverTheLimitSmaller() {
        let scale = PhotoExport.nextScale(1, encodedBytes: Limits.Report.maxImageBytes * 4)

        XCTAssertEqual(scale, 0.45, accuracy: 0.0001)
    }

    private func checkSizes(_ testCase: JSONValue) throws {
        let photo = try size(testCase.required("photo"))
        XCTAssertEqual(PhotoEditSizes.maskBlock(photo), CGFloat(try testCase.integer("mask_block")), testCase.name)
        for width in StrokeWidth.allCases {
            XCTAssertEqual(PhotoEditSizes.stroke(photo, width), CGFloat(try testCase.required("stroke").integer(width.rawValue)), testCase.name)
        }
        XCTAssertEqual(PhotoEditSizes.text(photo), CGFloat(try testCase.integer("text")), testCase.name)
    }

    private func checkArea(_ testCase: JSONValue) throws {
        let area = areaBetween(try point(testCase.required("start")), try point(testCase.required("end")), bounds: try rect(testCase.required("bounds")))

        XCTAssertEqual(area, try rect(testCase.required("area")), testCase.name)
    }

    private func checkEraser(_ testCase: JSONValue) throws {
        let stroke = try testCase.required("stroke")
        let mark = StrokeMark(
            color: RGBColor(red: 0, green: 0, blue: 0),
            width: CGFloat(try XCTUnwrap(stroke["width"]?.doubleValue)),
            points: try XCTUnwrap(stroke["points"]?.arrayValue).map(point)
        )
        let tolerance = CGFloat(try XCTUnwrap(testCase["tolerance"]?.doubleValue))

        XCTAssertEqual(touchesStroke(mark, at: try point(testCase.required("point")), tolerance: tolerance), testCase["touches"]?.boolValue, testCase.name)
    }

    private func checkMask(_ testCase: JSONValue) throws {
        let photo = try size(testCase.required("photo"))
        let original = OriginalPixels(bytes: try pixels(of: testCase, photo: photo), width: Int(photo.width))

        let blocks = original.blocks(of: try rect(testCase.required("area")), block: PhotoEditSizes.maskBlock(photo))

        let written: [JSONValue] = blocks.map { block in
            ["cell": rectJSON(block.cell), "color": [.integer(Int64(block.color.red)), .integer(Int64(block.color.green)), .integer(Int64(block.color.blue))]]
        }
        XCTAssertEqual(.array(written), try testCase.required("blocks"), testCase.name)
    }

    /// The photo of a mask case: its background, then each rectangle over it.
    private func pixels(of testCase: JSONValue, photo: CGSize) throws -> [UInt8] {
        let width = Int(photo.width)
        let channels = 4
        var bytes = [UInt8](repeating: 0, count: width * Int(photo.height) * channels)
        func paint(_ area: CGRect, _ color: JSONValue) throws {
            let rgb = try XCTUnwrap(color.arrayValue).compactMap(\.integerValue).map(UInt8.init)
            for row in Int(area.minY) ..< Int(area.maxY) {
                for column in Int(area.minX) ..< Int(area.maxX) {
                    let offset = (row * width + column) * channels
                    bytes.replaceSubrange(offset ..< offset + channels, with: rgb + [UInt8.max])
                }
            }
        }
        try paint(CGRect(origin: .zero, size: photo), testCase.required("background"))
        for painted in try XCTUnwrap(testCase["rects"]?.arrayValue) {
            try paint(rect(painted.required("rect")), painted.required("color"))
        }
        return bytes
    }

    private func numbers(_ json: JSONValue) throws -> [CGFloat] {
        try XCTUnwrap(json.arrayValue).map { CGFloat(try XCTUnwrap($0.doubleValue)) }
    }

    private func size(_ json: JSONValue) throws -> CGSize {
        let values = try numbers(json)
        return CGSize(width: values[0], height: values[1])
    }

    private func point(_ json: JSONValue) throws -> CGPoint {
        let values = try numbers(json)
        return CGPoint(x: values[0], y: values[1])
    }

    private func rect(_ json: JSONValue) throws -> CGRect {
        let values = try numbers(json)
        return CGRect(x: values[0], y: values[1], width: values[2] - values[0], height: values[3] - values[1])
    }

    private func rectJSON(_ rect: CGRect) -> JSONValue {
        .array([rect.minX, rect.minY, rect.maxX, rect.maxY].map { .integer(Int64($0)) })
    }
}
