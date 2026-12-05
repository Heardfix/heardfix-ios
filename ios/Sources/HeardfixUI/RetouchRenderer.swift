#if canImport(UIKit)
import Heardfix
import HeardfixCore
import UIKit

/// Draws a photo and its retouches, in pixels of the original, for the screen
/// and for the report alike.
@available(iOS 16, *)
struct RetouchRenderer {
    /// The photo upright, one pixel a point.
    let image: UIImage
    let pixels: OriginalPixels
    let isPng: Bool

    static let textWeight = UIFont.Weight.semibold
    private static let channels = 4
    private static let bitsPerComponent = 8

    init?(attachment: ReportAttachment) {
        guard let decoded = UIImage(data: attachment.data) else { return nil }
        let upright = PhotoImport.redrawn(decoded, width: decoded.size.width)
        guard let pixels = Self.pixels(of: upright) else { return nil }
        image = upright
        self.pixels = pixels
        isPng = attachment.fileExtension.lowercased() == PhotoImport.pngExtension
    }

    var size: CGSize { image.size }

    /// The whole photo with its retouches, for the screen.
    func render(_ retouch: Retouch, hiding hidden: LabelMark? = nil) -> UIImage {
        Self.renderer(size: size, scale: 1).image { context in
            draw(retouch, in: context.cgContext, hiding: hidden)
        }
    }

    /// The cropped photo with its retouches, as the report carries it: in the
    /// format of the original, drawn again smaller while over 10 MB.
    func export(_ retouch: Retouch) -> ReportAttachment {
        var scale = 1.0
        var encoded = Data()
        for _ in 0 ..< PhotoExport.maxAttempts {
            encoded = encode(cropped(retouch, scale: scale))
            if encoded.count <= Limits.Report.maxImageBytes { break }
            scale = PhotoExport.nextScale(scale, encodedBytes: encoded.count)
        }
        return ReportAttachment(data: encoded, fileExtension: isPng ? PhotoImport.pngExtension : PhotoImport.jpegExtension)
    }

    /// The box a text covers, measured with the font it is drawn with.
    static func box(of label: LabelMark) -> CGRect {
        CGRect(origin: label.at, size: NSAttributedString(string: label.text, attributes: attributes(of: label)).size())
    }

    private func cropped(_ retouch: Retouch, scale: Double) -> UIImage {
        let area = retouch.crop
        let output = CGSize(width: max(1, (area.width * scale).rounded()), height: max(1, (area.height * scale).rounded()))
        return Self.renderer(size: output, scale: 1).image { context in
            let canvas = context.cgContext
            canvas.scaleBy(x: scale, y: scale)
            canvas.translateBy(x: -area.minX, y: -area.minY)
            canvas.clip(to: area)
            draw(retouch, in: canvas, hiding: nil)
        }
    }

    private func encode(_ image: UIImage) -> Data {
        (isPng ? image.pngData() : image.jpegData(compressionQuality: PhotoImport.jpegQuality)) ?? Data()
    }

    private func draw(_ retouch: Retouch, in canvas: CGContext, hiding hidden: LabelMark?) {
        image.draw(at: .zero)
        let block = PhotoEditSizes.maskBlock(size)
        // Smoothed edges would let the photo show between the blocks.
        canvas.setShouldAntialias(false)
        for mask in retouch.masks {
            for (cell, color) in pixels.blocks(of: mask, block: block) {
                canvas.setFillColor(Self.cgColor(color))
                canvas.fill(cell)
            }
        }
        canvas.setShouldAntialias(true)
        for mark in retouch.marks {
            switch mark {
            case let .stroke(stroke): Self.draw(stroke, in: canvas)
            case let .label(label) where label != hidden: Self.draw(label)
            case .label: break
            }
        }
    }

    static func draw(_ stroke: StrokeMark, in canvas: CGContext) {
        guard let first = stroke.points.first else { return }
        canvas.setStrokeColor(cgColor(stroke.color))
        canvas.setFillColor(cgColor(stroke.color))
        if stroke.points.count == 1 {
            let radius = stroke.width / 2
            canvas.fillEllipse(in: CGRect(x: first.x - radius, y: first.y - radius, width: stroke.width, height: stroke.width))
            return
        }
        canvas.setLineWidth(stroke.width)
        canvas.setLineCap(.round)
        canvas.setLineJoin(.round)
        canvas.addLines(between: stroke.points)
        canvas.strokePath()
    }

    private static func draw(_ label: LabelMark) {
        NSAttributedString(string: label.text, attributes: attributes(of: label)).draw(at: label.at)
    }

    private static func attributes(of label: LabelMark) -> [NSAttributedString.Key: Any] {
        [.font: UIFont.systemFont(ofSize: label.size, weight: textWeight), .foregroundColor: UIColor(cgColor: cgColor(label.color))]
    }

    static func cgColor(_ color: RGBColor) -> CGColor {
        let maxChannel: CGFloat = 255
        return CGColor(srgbRed: CGFloat(color.red) / maxChannel, green: CGFloat(color.green) / maxChannel, blue: CGFloat(color.blue) / maxChannel, alpha: 1)
    }

    /// At scale 1: the drawing stays in pixels of the original, whatever the
    /// screen.
    private static func renderer(size: CGSize, scale: CGFloat) -> UIGraphicsImageRenderer {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format)
    }

    /// Straight RGBA, as the masks average it.
    private static func pixels(of image: UIImage) -> OriginalPixels? {
        guard let cgImage = image.cgImage else { return nil }
        let width = cgImage.width, height = cgImage.height
        var bytes = [UInt8](repeating: 0, count: width * height * channels)
        let drawn: Bool = bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: bitsPerComponent,
                bytesPerRow: width * channels, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? OriginalPixels(bytes: bytes, width: width) : nil
    }
}
#endif
