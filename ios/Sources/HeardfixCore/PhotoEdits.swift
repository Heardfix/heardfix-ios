import Foundation
// The geometry of CGRect lives in CoreGraphics on Apple systems, in
// Foundation on Linux.
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// An opaque color, as a mask block or a retouch draws it.
package struct RGBColor: Sendable, Equatable, Hashable {
    package var red: UInt8
    package var green: UInt8
    package var blue: UInt8

    package init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }
}

package enum StrokeWidth: String, Sendable, CaseIterable {
    case thin, medium, thick

    var factor: CGFloat {
        switch self {
        case .thin: 1
        case .medium: 2
        case .thick: 4
        }
    }
}

/// A line the user drew, or a text the user wrote, in pixels of the original.
package enum Mark: Sendable, Equatable {
    case stroke(StrokeMark)
    case label(LabelMark)
}

package struct StrokeMark: Sendable, Equatable {
    package var color: RGBColor
    package var width: CGFloat
    package var points: [CGPoint]

    package init(color: RGBColor, width: CGFloat, points: [CGPoint]) {
        self.color = color
        self.width = width
        self.points = points
    }
}

/// A text, which stays an object: it can be moved, resized and typed again.
package struct LabelMark: Sendable, Equatable {
    package var color: RGBColor
    /// Its top left corner.
    package var at: CGPoint
    package var size: CGFloat
    package var text: String

    package init(color: RGBColor, at: CGPoint, size: CGFloat, text: String) {
        self.color = color
        self.at = at
        self.size = size
        self.text = text
    }
}

/// Every retouch of a photo, in pixels of the original, so that a crop never
/// moves the others. Masks hide the original only: what the user draws or
/// writes stays on top.
package struct Retouch: Sendable, Equatable {
    package var crop: CGRect
    package var masks: [CGRect]
    package var marks: [Mark]

    init(crop: CGRect, masks: [CGRect] = [], marks: [Mark] = []) {
        self.crop = crop
        self.masks = masks
        self.marks = marks
    }

    package init(untouched photo: CGSize) {
        self.init(crop: CGRect(origin: .zero, size: photo))
    }

    package func isUntouched(for photo: CGSize) -> Bool {
        crop == CGRect(origin: .zero, size: photo) && masks.isEmpty && marks.isEmpty
    }
}

/// The sizes of a retouch follow the photo, so that it looks the same on any
/// screen. See "Photo editor" in the appendix of the contract.
package enum PhotoEditSizes {
    // Blocks about half a line of text on a phone screenshot: larger ones turn
    // a masked word into one flat color, smaller ones let tools like Depix read
    // the text back.
    private static let maskBlocksOnShortSide: CGFloat = 40
    private static let minMaskBlock: CGFloat = 12
    private static let strokesOnShortSide: CGFloat = 150
    private static let minStroke: CGFloat = 3
    private static let textLinesOnShortSide: CGFloat = 22
    private static let minText: CGFloat = 16

    package static func maskBlock(_ photo: CGSize) -> CGFloat {
        max(minMaskBlock, (shortSide(photo) / maskBlocksOnShortSide).rounded())
    }

    package static func stroke(_ photo: CGSize, _ width: StrokeWidth) -> CGFloat {
        max(minStroke, (shortSide(photo) / strokesOnShortSide).rounded()) * width.factor
    }

    package static func text(_ photo: CGSize) -> CGFloat {
        max(minText, (shortSide(photo) / textLinesOnShortSide).rounded())
    }

    private static func shortSide(_ photo: CGSize) -> CGFloat {
        min(photo.width, photo.height)
    }
}

/// The area between two points the user dragged, kept inside `bounds`, each
/// corner rounded to a whole pixel.
package func areaBetween(_ start: CGPoint, _ end: CGPoint, bounds: CGRect) -> CGRect {
    func clamped(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: min(max(point.x, bounds.minX), bounds.maxX).rounded(),
            y: min(max(point.y, bounds.minY), bounds.maxY).rounded()
        )
    }
    let first = clamped(start)
    let second = clamped(end)
    return CGRect(x: min(first.x, second.x), y: min(first.y, second.y), width: abs(first.x - second.x), height: abs(first.y - second.y))
}

/// Whether the eraser at `point` touches `stroke`: within half its width,
/// plus `tolerance`, of its line.
package func touchesStroke(_ stroke: StrokeMark, at point: CGPoint, tolerance: CGFloat) -> Bool {
    let reach = stroke.width / 2 + tolerance
    let points = stroke.points
    guard let first = points.first else { return false }
    if points.count == 1 { return distance(point, first) <= reach }
    return zip(points, points.dropFirst()).contains { start, end in
        distanceToSegment(point, start, end) <= reach
    }
}

private func distance(_ first: CGPoint, _ second: CGPoint) -> CGFloat {
    hypot(first.x - second.x, first.y - second.y)
}

private func distanceToSegment(_ point: CGPoint, _ start: CGPoint, _ end: CGPoint) -> CGFloat {
    let segment = CGPoint(x: end.x - start.x, y: end.y - start.y)
    let lengthSquared = segment.x * segment.x + segment.y * segment.y
    if lengthSquared == 0 { return distance(point, start) }
    let along = min(1, max(0, ((point.x - start.x) * segment.x + (point.y - start.y) * segment.y) / lengthSquared))
    return distance(point, CGPoint(x: start.x + segment.x * along, y: start.y + segment.y * along))
}

/// The pixels of the photo before any retouch, which the masks average:
/// straight RGBA, 4 bytes a pixel, row after row.
package struct OriginalPixels: Sendable {
    let bytes: [UInt8]
    let width: Int

    private static let channels = 4

    package init(bytes: [UInt8], width: Int) {
        self.bytes = bytes
        self.width = width
    }

    private var height: Int { width == 0 ? 0 : bytes.count / Self.channels / width }

    /// The blocks a mask hides `area` under, each of one opaque color. Only
    /// the part of `area` inside the photo counts.
    package func blocks(of area: CGRect, block: CGFloat) -> [(cell: CGRect, color: RGBColor)] {
        let area = area.intersection(CGRect(x: 0, y: 0, width: width, height: height))
        guard !area.isNull, !area.isEmpty else { return [] }
        let columns = Self.edges(from: area.minX, to: area.maxX, block: block)
        let rows = Self.edges(from: area.minY, to: area.maxY, block: block)
        return zip(rows, rows.dropFirst()).flatMap { top, bottom in
            zip(columns, columns.dropFirst()).map { left, right in
                averaged(CGRect(x: left, y: top, width: right - left, height: bottom - top))
            }
        }
    }

    /// The edges of the blocks from `start` to `end`. The last block takes what
    /// is left, so that each is at least `block` long, unless the area is
    /// shorter.
    private static func edges(from start: CGFloat, to end: CGFloat, block: CGFloat) -> [CGFloat] {
        let count = max(1, Int(((end - start) / block).rounded(.down)))
        return (0 ..< count).map { start + CGFloat($0) * block } + [end]
    }

    /// The integer part of the average of the pixels of the cell, opaque.
    private func averaged(_ cell: CGRect) -> (cell: CGRect, color: RGBColor) {
        let left = Int(cell.minX), right = Int(cell.maxX), top = Int(cell.minY), bottom = Int(cell.maxY)
        var red = 0, green = 0, blue = 0
        for row in top ..< bottom {
            for column in left ..< right {
                let offset = (row * width + column) * Self.channels
                red += Int(bytes[offset])
                green += Int(bytes[offset + 1])
                blue += Int(bytes[offset + 2])
            }
        }
        let count = max(1, (right - left) * (bottom - top))
        return (cell, RGBColor(red: UInt8(red / count), green: UInt8(green / count), blue: UInt8(blue / count)))
    }
}

/// How much smaller a retouched photo over the image limit is drawn again:
/// its sides times the square root of the ratio of the limit to its size,
/// then 0.9, since the size of a PNG does not follow its pixel count exactly.
package enum PhotoExport {
    package static let maxAttempts = 3
    private static let margin = 0.9

    package static func nextScale(_ scale: Double, encodedBytes: Int, maxBytes: Int = Limits.Report.maxImageBytes) -> Double {
        scale * (Double(maxBytes) / Double(encodedBytes)).squareRoot() * margin
    }
}
