#if canImport(UIKit)
import HeardfixCore
import SwiftUI
import UIKit

/// A mark the app gives a view, which every screenshot reads.
enum ScreenshotMark {
    case mask
    case unmask
}

@MainActor
private enum ScreenshotMarks {
    static let masked = NSHashTable<UIView>.weakObjects()
    static let unmasked = NSHashTable<UIView>.weakObjects()
}

extension UIView {
    /// Covers this view whole in every screenshot, whatever `maskFields`
    /// says, e.g. a view showing health data.
    public func heardfixMask() {
        ScreenshotMarks.unmasked.remove(self)
        ScreenshotMarks.masked.add(self)
    }

    /// With `maskFields` set to `.all`, leaves the text fields of this view
    /// and of its subviews readable in screenshots, e.g. a search field. Its
    /// sensitive fields, its views marked `heardfixMask()` and its web views
    /// stay covered.
    public func heardfixUnmask() {
        ScreenshotMarks.masked.remove(self)
        ScreenshotMarks.unmasked.add(self)
    }

    var heardfixMark: ScreenshotMark? {
        if ScreenshotMarks.masked.contains(self) { return .mask }
        return ScreenshotMarks.unmasked.contains(self) ? .unmask : nil
    }
}

extension View {
    /// Covers this view whole in every screenshot, whatever `maskFields`
    /// says, e.g. a view showing health data.
    public func heardfixMask() -> some View {
        background(MarkerView(mark: .mask))
    }

    /// With `maskFields` set to `.all`, leaves the text fields this view
    /// holds readable in screenshots, e.g. a search field. Its sensitive
    /// fields, its views marked `heardfixMask()` and its web views stay
    /// covered.
    public func heardfixUnmask() -> some View {
        background(MarkerView(mark: .unmask))
    }
}

/// The background of a SwiftUI view marked for screenshots: its frame is the
/// area of the view, whose fields are its siblings, never its subviews.
final class SwiftUIMarker: UIView {}

private struct MarkerView: UIViewRepresentable {
    let mark: ScreenshotMark

    func makeUIView(context: Context) -> SwiftUIMarker {
        let marker = SwiftUIMarker()
        marker.isUserInteractionEnabled = false
        switch mark {
        case .mask: marker.heardfixMask()
        case .unmask: marker.heardfixUnmask()
        }
        return marker
    }

    func updateUIView(_ marker: SwiftUIMarker, context: Context) {}
}

/// The areas of a window a screenshot covers, in its coordinates, read from
/// its visible views at the moment of the capture.
@MainActor
struct ScreenshotCover {
    static let color = UIColor(
        red: channel(SensitiveFields.coverColor.red),
        green: channel(SensitiveFields.coverColor.green),
        blue: channel(SensitiveFields.coverColor.blue),
        alpha: 1
    )

    private let maskFields: HeardfixOptions.MaskFields
    // By name: the SDK does not link WebKit, and an app that does not load it
    // has no web view.
    private let webViewClass: AnyClass? = NSClassFromString("WKWebView")
    private var covered: [CGRect] = []
    private var coveredUnlessUnmasked: [(field: UIView, area: CGRect)] = []
    private var unmaskedAreas: [(screen: UIView, area: CGRect)] = []

    static func areas(of window: UIWindow, maskFields: HeardfixOptions.MaskFields) -> [CGRect] {
        var cover = ScreenshotCover(maskFields: maskFields)
        cover.visit(window, in: window, clip: window.bounds, isUnmasked: false)
        let fields = cover.coveredUnlessUnmasked.filter { !cover.isUnmasked($0) }.map(\.area)
        return cover.covered + fields
    }

    /// A SwiftUI view marked unmask frees the fields its area holds on its
    /// own screen, never those of a sheet or an alert presented over it.
    private func isUnmasked(_ field: (field: UIView, area: CGRect)) -> Bool {
        unmaskedAreas.contains { $0.area.contains(field.area) && field.field.isDescendant(of: $0.screen) }
    }

    /// The root view of the view controller showing `view`: a presented
    /// sheet or alert has its own, outside it. Found by the responder chain,
    /// since SwiftUI puts a responder of its own between its hosting view and
    /// its controller.
    private static func screen(of view: UIView) -> UIView {
        var responder: UIResponder? = view
        while let current = responder {
            if let screen = (current as? UIViewController)?.viewIfLoaded { return screen }
            responder = current.next
        }
        return view.window ?? view
    }

    private init(maskFields: HeardfixOptions.MaskFields) {
        self.maskFields = maskFields
    }

    private static func channel(_ value: UInt8) -> CGFloat {
        CGFloat(value) / CGFloat(UInt8.max)
    }

    /// A view outside the clip of its ancestors draws nothing, but its own
    /// subviews may still draw outside its bounds.
    private mutating func visit(_ view: UIView, in window: UIWindow, clip: CGRect, isUnmasked: Bool) {
        guard !view.isHidden, view.alpha > 0 else { return }
        let area = view.convert(view.bounds, to: window).intersection(clip)
        let mark = view.heardfixMark
        let isUnmasked = isUnmasked || (mark == .unmask && !(view is SwiftUIMarker))
        if !area.isEmpty { classify(view, area: area, mark: mark, isUnmasked: isUnmasked) }
        let subviewClip = view.clipsToBounds ? area : clip
        for subview in view.subviews {
            visit(subview, in: window, clip: subviewClip, isUnmasked: isUnmasked)
        }
    }

    private mutating func classify(_ view: UIView, area: CGRect, mark: ScreenshotMark?, isUnmasked: Bool) {
        if mark == .mask { covered.append(area) }
        if mark == .unmask, view is SwiftUIMarker { unmaskedAreas.append((Self.screen(of: view), area)) }
        if let field = TextFieldTraits(view) {
            if field.isSensitive {
                covered.append(area)
            } else if maskFields == .all, !isUnmasked {
                coveredUnlessUnmasked.append((view, area))
            }
        } else if maskFields == .all, let webViewClass, view.isKind(of: webViewClass) {
            covered.append(area)
        }
    }
}

/// What a text field or an editable text view tells of its content: SwiftUI
/// `TextField` and `SecureField` are drawn by them.
@MainActor
private struct TextFieldTraits {
    let isSecure: Bool
    let contentType: UITextContentType?
    let text: String?
    let identifier: String?

    init?(_ view: UIView) {
        if let field = view as? UITextField {
            (isSecure, contentType, text) = (field.isSecureTextEntry, field.textContentType, field.text)
        } else if let textView = view as? UITextView, textView.isEditable {
            (isSecure, contentType, text) = (textView.isSecureTextEntry, textView.textContentType, textView.text)
        } else {
            return nil
        }
        identifier = view.accessibilityIdentifier
    }

    var isSensitive: Bool {
        isSecure
            || contentType.map { SensitiveFields.isSensitiveHint($0.rawValue) } == true
            || identifier.map(SensitiveFields.isSensitiveIdentifier) == true
            || text.map(SensitiveFields.isSensitiveValue) == true
    }
}
#endif
