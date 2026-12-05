#if canImport(UIKit)
import CoreGraphics
import HeardfixCore

enum PhotoTool: String, CaseIterable {
    case draw, mask, crop, text, erase
}

/// The colors of the strokes and texts, those of the Flutter plugin.
enum PhotoPalette {
    static let colors = [
        RGBColor(red: 0xE5, green: 0x32, blue: 0x2D),
        RGBColor(red: 0xFF, green: 0xCC, blue: 0x00),
        RGBColor(red: 0x0B, green: 0x57, blue: 0xD0),
        RGBColor(red: 0x1B, green: 0x1F, blue: 0x24),
    ]
}

/// The retouches of the photo being edited, with what undo and redo give
/// back. Each change, or each erasing gesture, is one step.
@available(iOS 16, *)
struct PhotoEditorState {
    let photo: CGSize
    private(set) var retouch: Retouch
    private var undone: [Retouch] = []
    private var redone: [Retouch] = []
    private let initial: Retouch

    init(photo: CGSize, retouch: Retouch?) {
        self.photo = photo
        let start = retouch ?? Retouch(untouched: photo)
        self.retouch = start
        initial = start
    }

    var canUndo: Bool { !undone.isEmpty }
    var canRedo: Bool { !redone.isEmpty }
    var hasChanged: Bool { retouch != initial }
    var bounds: CGRect { CGRect(origin: .zero, size: photo) }

    mutating func apply(_ change: (inout Retouch) -> Void) {
        var changed = retouch
        change(&changed)
        guard changed != retouch else { return }
        undone.append(retouch)
        redone.removeAll()
        retouch = changed
    }

    mutating func undo() {
        guard let previous = undone.popLast() else { return }
        redone.append(retouch)
        retouch = previous
    }

    mutating func redo() {
        guard let next = redone.popLast() else { return }
        undone.append(retouch)
        retouch = next
    }

    /// A drag shows its change at once, and counts as one step once it ends.
    mutating func setLive(_ changed: Retouch) {
        retouch = changed
    }

    /// A drag the system cancelled, e.g. for a call: the photo goes back to
    /// how it was before, without a step to undo.
    mutating func cancelLive(from before: Retouch) {
        retouch = before
    }

    /// Ends a drag that started from `before`.
    mutating func commitLive(from before: Retouch) {
        guard retouch != before else { return }
        undone.append(before)
        redone.removeAll()
    }

    /// A hidden area once this handle moved it, inside the photo rather than
    /// the crop: a larger crop made later shows it hidden whole.
    func movingMask(_ index: Int, handle: CropHandle, from before: Retouch, by translation: CGSize, minSize: CGFloat) -> Retouch {
        var changed = before
        changed.masks[index] = handle.moved(before.masks[index], by: translation, bounds: bounds, minSize: minSize)
        return changed
    }

    /// Removes every retouch, as one step to undo.
    mutating func reset() {
        let untouched = Retouch(untouched: photo)
        apply { $0 = untouched }
    }

    /// Removes the strokes, texts and hidden areas `point` touches, within
    /// `tolerance` pixels. The first touch of a gesture is a step to undo, the
    /// next ones join it.
    mutating func erase(at point: CGPoint, tolerance: CGFloat, joiningLastStep: Bool, labelBox: (LabelMark) -> CGRect) -> Bool {
        let marks = retouch.marks.filter { !Self.touches($0, point, tolerance: tolerance, labelBox: labelBox) }
        let masks = retouch.masks.filter { !$0.insetBy(dx: -tolerance, dy: -tolerance).contains(point) }
        guard marks.count != retouch.marks.count || masks.count != retouch.masks.count else { return false }
        if !joiningLastStep {
            undone.append(retouch)
            redone.removeAll()
        }
        retouch.marks = marks
        retouch.masks = masks
        return true
    }

    /// The index in the marks of the topmost text under `point`.
    func label(at point: CGPoint, tolerance: CGFloat, labelBox: (LabelMark) -> CGRect) -> Int? {
        retouch.marks.indices.reversed().first { index in
            guard case let .label(label) = retouch.marks[index] else { return false }
            return labelBox(label).insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        }
    }

    private static func touches(_ mark: Mark, _ point: CGPoint, tolerance: CGFloat, labelBox: (LabelMark) -> CGRect) -> Bool {
        switch mark {
        case let .stroke(stroke): touchesStroke(stroke, at: point, tolerance: tolerance)
        case let .label(label): labelBox(label).insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        }
    }
}

/// What a drag on the crop frame moves.
enum CropHandle: Equatable {
    case topLeft, topRight, bottomLeft, bottomRight, top, bottom, left, right, frame

    /// The handle within `grab` pixels of `point`, corners first, then edges,
    /// then the frame itself. Nil outside.
    static func at(_ point: CGPoint, crop: CGRect, grab: CGFloat) -> CropHandle? {
        func near(_ x: CGFloat, _ y: CGFloat) -> Bool { abs(point.x - x) <= grab && abs(point.y - y) <= grab }
        let corners: [(CropHandle, CGFloat, CGFloat)] = [
            (.topLeft, crop.minX, crop.minY), (.topRight, crop.maxX, crop.minY),
            (.bottomLeft, crop.minX, crop.maxY), (.bottomRight, crop.maxX, crop.maxY),
        ]
        if let corner = corners.first(where: { near($0.1, $0.2) }) { return corner.0 }
        let withinX = point.x >= crop.minX - grab && point.x <= crop.maxX + grab
        let withinY = point.y >= crop.minY - grab && point.y <= crop.maxY + grab
        if withinX, abs(point.y - crop.minY) <= grab { return .top }
        if withinX, abs(point.y - crop.maxY) <= grab { return .bottom }
        if withinY, abs(point.x - crop.minX) <= grab { return .left }
        if withinY, abs(point.x - crop.maxX) <= grab { return .right }
        return crop.contains(point) ? .frame : nil
    }

    /// The crop once this handle moved by `translation`, inside `bounds`, at
    /// least `minSize` on each side, in whole pixels. A crop already smaller,
    /// on a narrow photo, can grow but not shrink.
    func moved(_ crop: CGRect, by translation: CGSize, bounds: CGRect, minSize: CGFloat) -> CGRect {
        if self == .frame {
            let x = min(max(crop.minX + translation.width, bounds.minX), bounds.maxX - crop.width)
            let y = min(max(crop.minY + translation.height, bounds.minY), bounds.maxY - crop.height)
            return CGRect(x: x.rounded(), y: y.rounded(), width: crop.width, height: crop.height)
        }
        let minWidth = min(minSize, crop.width), minHeight = min(minSize, crop.height)
        var left = crop.minX, top = crop.minY, right = crop.maxX, bottom = crop.maxY
        if [.topLeft, .bottomLeft, .left].contains(self) { left = min(max(left + translation.width, bounds.minX), right - minWidth) }
        if [.topRight, .bottomRight, .right].contains(self) { right = max(min(right + translation.width, bounds.maxX), left + minWidth) }
        if [.topLeft, .topRight, .top].contains(self) { top = min(max(top + translation.height, bounds.minY), bottom - minHeight) }
        if [.bottomLeft, .bottomRight, .bottom].contains(self) { bottom = max(min(bottom + translation.height, bounds.maxY), top + minHeight) }
        return CGRect(x: left.rounded(), y: top.rounded(), width: (right - left).rounded(), height: (bottom - top).rounded())
    }
}
#endif
