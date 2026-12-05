#if canImport(UIKit)
import HeardfixCore
import ImageIO
import UIKit

/// An image of the gallery as the report carries it: 2048 px wide at most,
/// turned upright, without its metadata (place, device). A PNG, often a
/// screenshot or a diagram, stays a PNG so that its text stays sharp; a photo
/// becomes a JPEG of quality 85, as the Flutter and Android SDKs do.
package enum PhotoImport {
    package static let jpegExtension = "jpg"
    package static let pngExtension = "png"
    static let maxWidth: CGFloat = 2048
    package static let jpegQuality: CGFloat = 0.85
    private static let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    /// Nil when the data is not an image, or stays over 10 MB. Image I/O reads
    /// the photo at its final size: a photo of 48 megapixels is never decoded
    /// whole in memory.
    package static func attachment(from data: Data) -> ReportAttachment? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let uprightSize = uprightPixelSize(of: source),
              let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions(for: uprightSize))
        else { return nil }
        let isPng = data.prefix(pngSignature.count).elementsEqual(pngSignature)
        let upright = UIImage(cgImage: cgImage)
        let encoded = isPng ? upright.pngData() : upright.jpegData(compressionQuality: jpegQuality)
        guard let encoded, encoded.count <= Limits.Report.maxImageBytes else { return nil }
        return ReportAttachment(data: encoded, fileExtension: isPng ? pngExtension : jpegExtension)
    }

    /// The size of the photo once turned upright, in pixels.
    private static func uprightPixelSize(of source: CGImageSource) -> CGSize? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = properties[kCGImagePropertyPixelHeight] as? CGFloat,
              width > 0, height > 0
        else { return nil }
        let orientation = (properties[kCGImagePropertyOrientation] as? UInt32).flatMap(CGImagePropertyOrientation.init) ?? .up
        let isTurned = [.left, .leftMirrored, .right, .rightMirrored].contains(orientation)
        return isTurned ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    /// Image I/O bounds the longer side: the bound that gives a width of
    /// 2048 px at most, upright.
    private static func thumbnailOptions(for upright: CGSize) -> CFDictionary {
        let width = min(upright.width, maxWidth)
        let longerSide = (width * max(upright.width, upright.height) / upright.width).rounded()
        return [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: longerSide,
        ] as CFDictionary
    }

    /// Drawn again at one pixel a point: the orientation of the photo is
    /// applied, and its metadata left behind.
    package static func redrawn(_ image: UIImage, width: CGFloat) -> UIImage {
        let size = CGSize(width: width, height: (image.size.height * width / image.size.width).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
#endif
