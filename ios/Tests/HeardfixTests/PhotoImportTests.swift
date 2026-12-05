#if canImport(UIKit)
@testable import Heardfix
import ImageIO
import UIKit
import XCTest

final class PhotoImportTests: XCTestCase {
    func testKeepsAScreenshotAsAPng() throws {
        let png = try XCTUnwrap(image(width: 300, height: 600).pngData())

        let attachment = try XCTUnwrap(PhotoImport.attachment(from: png))

        XCTAssertEqual(attachment.fileExtension, "png")
        XCTAssertEqual(UIImage(data: attachment.data)?.size, CGSize(width: 300, height: 600))
    }

    func testBringsALargePhotoTo2048PixelsWideAsAJpeg() throws {
        let jpeg = try XCTUnwrap(image(width: 4000, height: 3000).jpegData(compressionQuality: 1))

        let attachment = try XCTUnwrap(PhotoImport.attachment(from: jpeg))

        XCTAssertEqual(attachment.fileExtension, "jpg")
        XCTAssertEqual(UIImage(data: attachment.data)?.size, CGSize(width: 2048, height: 1536))
    }

    func testBringsALargePortraitPhotoTo2048PixelsWide() throws {
        let jpeg = try XCTUnwrap(image(width: 3000, height: 4000).jpegData(compressionQuality: 1))

        let attachment = try XCTUnwrap(PhotoImport.attachment(from: jpeg))

        let imported = try XCTUnwrap(UIImage(data: attachment.data))
        XCTAssertEqual(imported.size.width, 2048)
        XCTAssertEqual(imported.size.height, 2731, accuracy: 1)
    }

    func testTurnsAPhotoUpright() throws {
        let landscape = image(width: 40, height: 20)
        let rotated = UIImage(cgImage: try XCTUnwrap(landscape.cgImage), scale: 1, orientation: .right)
        let jpeg = try XCTUnwrap(rotated.jpegData(compressionQuality: 1))

        let attachment = try XCTUnwrap(PhotoImport.attachment(from: jpeg))

        let upright = try XCTUnwrap(UIImage(data: attachment.data))
        XCTAssertEqual(upright.imageOrientation, .up)
        XCTAssertEqual(upright.size, CGSize(width: 20, height: 40))
    }

    func testLeavesThePlaceOfThePhotoBehind() throws {
        let cgImage = try XCTUnwrap(image(width: 40, height: 20).cgImage)
        let withPlace = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(withPlace, "public.jpeg" as CFString, 1, nil))
        let gps: [CFString: Any] = [kCGImagePropertyGPSLatitude: 48.85, kCGImagePropertyGPSLatitudeRef: "N"]
        CGImageDestinationAddImage(destination, cgImage, [kCGImagePropertyGPSDictionary: gps] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))

        let attachment = try XCTUnwrap(PhotoImport.attachment(from: withPlace as Data))

        let source = try XCTUnwrap(CGImageSourceCreateWithData(attachment.data as CFData, nil))
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        XCTAssertNil(properties?[kCGImagePropertyGPSDictionary])
    }

    func testRefusesWhatIsNotAnImage() {
        XCTAssertNil(PhotoImport.attachment(from: Data("not an image".utf8)))
    }

    private func image(width: CGFloat, height: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
    }
}
#endif
