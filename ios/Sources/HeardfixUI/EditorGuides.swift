#if canImport(UIKit)
import SwiftUI
import UIKit

/// What the editor draws over the photo to help editing it, in points on
/// screen, as the Flutter plugin and the Android SDK draw it: the same lines,
/// sizes and colors on every platform.
struct EditorGuides {
    /// Outlined while they matter: on a white photo, a mask is invisible.
    var masks: [CGRect] = []
    /// The selected mask, framed to be moved or resized.
    var maskFrame: CGRect?
    /// The selected text, and the handle that resizes it.
    var text: CGRect?
    var textHandle: CGPoint?
    var crop: CGRect?
}

/// Draws `guides` over a photo of `photoSize` points. Unclipped: a frame on
/// the edges of the photo keeps its corners whole.
@available(iOS 16, *)
struct EditorGuidesView: View {
    let guides: EditorGuides
    let photoSize: CGSize

    private enum Line {
        static let outline: CGFloat = 1.5
        static let dash: CGFloat = 6
        static let handleRadius: CGFloat = 7
        static let frame: CGFloat = 1.5
        static let grid: CGFloat = 1
        static let cornerWidth: CGFloat = 4
        static let cornerLength: CGFloat = 18
        static let photoOutline: CGFloat = 1
        /// Keeps the white lines visible on a white photo.
        static let shadowBlur: CGFloat = 3
        static let shadowOpacity = 0.7
        static let cropShadeOpacity = 0.55
        static let gridOpacity = 0.5
        static let thirds = 3
    }

    var body: some View {
        Canvas { context, _ in
            let photo = CGRect(origin: .zero, size: photoSize)
            context.stroke(Path(photo), with: .color(Color(uiColor: .separator)), lineWidth: Line.photoOutline)
            for area in guides.masks + [guides.text].compactMap({ $0 }) {
                Self.dashedOutline(area, in: context)
            }
            if let handle = guides.textHandle {
                let circle = Path(ellipseIn: CGRect(
                    x: handle.x - Line.handleRadius, y: handle.y - Line.handleRadius,
                    width: 2 * Line.handleRadius, height: 2 * Line.handleRadius
                ))
                context.fill(circle, with: .color(.white))
                context.stroke(circle, with: .color(.black), lineWidth: Line.outline)
            }
            if let maskFrame = guides.maskFrame { Self.frameWithCorners(maskFrame, in: context) }
            if let crop = guides.crop { Self.cropFrame(crop, photo: photo, in: context) }
        }
        .frame(width: photoSize.width, height: photoSize.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Dashes of black and white, one after the other.
    private static func dashedOutline(_ area: CGRect, in context: GraphicsContext) {
        let path = Path(area)
        context.stroke(path, with: .color(.black), lineWidth: Line.outline)
        context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: Line.outline, dash: [Line.dash, Line.dash]))
    }

    /// The frame as in photo apps: the outside shaded, thirds to place the
    /// subject, thick corners to grab.
    private static func cropFrame(_ crop: CGRect, photo: CGRect, in context: GraphicsContext) {
        var outside = Path(photo)
        outside.addRect(crop)
        context.fill(outside, with: .color(.black.opacity(Line.cropShadeOpacity)), style: FillStyle(eoFill: true))
        var grid = Path()
        for third in 1 ..< Line.thirds {
            let share = CGFloat(third) / CGFloat(Line.thirds)
            let x = crop.minX + crop.width * share
            let y = crop.minY + crop.height * share
            grid.move(to: CGPoint(x: x, y: crop.minY))
            grid.addLine(to: CGPoint(x: x, y: crop.maxY))
            grid.move(to: CGPoint(x: crop.minX, y: y))
            grid.addLine(to: CGPoint(x: crop.maxX, y: y))
        }
        strokeWithShadow(grid, width: Line.grid, opacity: Line.gridOpacity, in: context)
        frameWithCorners(crop, in: context)
    }

    /// A frame with thick corners to grab, around the crop or the selected
    /// mask.
    private static func frameWithCorners(_ frame: CGRect, in context: GraphicsContext) {
        let length = min(Line.cornerLength, min(frame.width, frame.height) / 2)
        var corners = Path()
        let towards: [(CGPoint, CGFloat, CGFloat)] = [
            (CGPoint(x: frame.minX, y: frame.minY), 1, 1),
            (CGPoint(x: frame.maxX, y: frame.minY), -1, 1),
            (CGPoint(x: frame.maxX, y: frame.maxY), -1, -1),
            (CGPoint(x: frame.minX, y: frame.maxY), 1, -1),
        ]
        for (corner, horizontal, vertical) in towards {
            corners.move(to: CGPoint(x: corner.x + horizontal * length, y: corner.y))
            corners.addLine(to: corner)
            corners.addLine(to: CGPoint(x: corner.x, y: corner.y + vertical * length))
        }
        strokeWithShadow(Path(frame), width: Line.frame, in: context)
        strokeWithShadow(corners, width: Line.cornerWidth, in: context)
    }

    private static func strokeWithShadow(_ path: Path, width: CGFloat, opacity: Double = 1, in context: GraphicsContext) {
        var shadowed = context
        shadowed.addFilter(.shadow(color: .black.opacity(Line.shadowOpacity * opacity), radius: Line.shadowBlur))
        shadowed.stroke(path, with: .color(.white.opacity(opacity)), style: StrokeStyle(lineWidth: width, lineCap: .square))
    }
}
#endif
