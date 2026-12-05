#if canImport(UIKit)
import SwiftUI
import UIKit

/// The theme tokens an app may give the screens, all optional: a token left
/// out keeps the look of iOS, in light and dark. See "Theme" in the appendix
/// of the contract and `sdk-spec/theme-tokens.json`.
@available(iOS 16, *)
public struct HeardfixTheme: Sendable {
    public var light: Colors
    public var dark: Colors
    /// A font the app registered.
    public var fontFamily: String?
    /// Rounds the buttons, the photos and the sheets, in points: the form and
    /// the done topics, and the photo editor from iOS 16.4. The sections of
    /// the form keep the corners of iOS.
    public var cornerRadius: CGFloat?

    public init(light: Colors = Colors(), dark: Colors = Colors(), fontFamily: String? = nil, cornerRadius: CGFloat? = nil) {
        self.light = light
        self.dark = dark
        self.fontFamily = fontFamily
        self.cornerRadius = cornerRadius
    }

    /// The colors of the eight roles, `#RRGGBB`.
    public struct Colors: Sendable {
        /// The buttons, the switches and the chosen kind.
        public var primary: String?
        /// The texts and icons on primary.
        public var onPrimary: String?
        /// The background of the screens.
        public var background: String?
        /// The rows of the form and the sheets.
        public var surface: String?
        /// The texts.
        public var onSurface: String?
        /// The secondary texts: hints, help, attached information.
        public var onSurfaceVariant: String?
        /// The separators between the rows of the form.
        public var outline: String?
        /// A refused field, a failed sending.
        public var error: String?

        public init(
            primary: String? = nil, onPrimary: String? = nil, background: String? = nil, surface: String? = nil,
            onSurface: String? = nil, onSurfaceVariant: String? = nil, outline: String? = nil, error: String? = nil
        ) {
            self.primary = primary
            self.onPrimary = onPrimary
            self.background = background
            self.surface = surface
            self.onSurface = onSurface
            self.onSurfaceVariant = onSurfaceVariant
            self.outline = outline
            self.error = error
        }

        /// The tokens by their name in `sdk-spec/theme-tokens.json`.
        var byTokenName: [String: String?] {
            [
                "primary": primary, "on_primary": onPrimary, "background": background, "surface": surface,
                "on_surface": onSurface, "on_surface_variant": onSurfaceVariant, "outline": outline, "error": error,
            ]
        }
    }

    /// The color of a role, from the token of the appearance on screen, or the
    /// one of iOS when the app gave none.
    func color(_ role: KeyPath<Colors, String?>, otherwise system: UIColor) -> Color {
        let light = self.light[keyPath: role].flatMap(Self.uiColor) ?? system
        let dark = self.dark[keyPath: role].flatMap(Self.uiColor) ?? system
        return Color(UIColor { traits in traits.userInterfaceStyle == .dark ? dark : light })
    }

    var primary: Color { color(\.primary, otherwise: .tintColor) }
    var onPrimary: Color { color(\.onPrimary, otherwise: .white) }
    var background: Color { color(\.background, otherwise: .systemGroupedBackground) }
    var surface: Color { color(\.surface, otherwise: .secondarySystemGroupedBackground) }
    var onSurface: Color { color(\.onSurface, otherwise: .label) }
    var onSurfaceVariant: Color { color(\.onSurfaceVariant, otherwise: .secondaryLabel) }
    var outline: Color { color(\.outline, otherwise: .separator) }
    var error: Color { color(\.error, otherwise: .systemRed) }
    var radius: CGFloat { cornerRadius ?? Self.systemCornerRadius }

    private static let systemCornerRadius: CGFloat = 10

    /// A font of the app scales with Dynamic Type from its size at the default
    /// text size, as `.custom(_:size:relativeTo:)` expects.
    func font(_ style: Font.TextStyle) -> Font {
        guard let fontFamily else { return .system(style) }
        let defaultTextSize = UITraitCollection(preferredContentSizeCategory: .large)
        return .custom(fontFamily, size: UIFont.preferredFont(forTextStyle: style.uiKit, compatibleWith: defaultTextSize).pointSize, relativeTo: style)
    }

    private static let hexDigits = 6
    private static let hexRadix = 16
    private static let bitsPerChannel: UInt32 = 8
    private static let byteMask: UInt32 = 0xFF
    private static let maxChannel: CGFloat = 255

    /// `#RRGGBB`, nil for anything else.
    static func uiColor(_ hex: String) -> UIColor? {
        guard hex.hasPrefix("#"), hex.count == hexDigits + 1, let value = UInt32(hex.dropFirst(), radix: hexRadix) else { return nil }
        func channel(_ fromTheRight: UInt32) -> CGFloat { CGFloat((value >> (fromTheRight * bitsPerChannel)) & byteMask) / maxChannel }
        return UIColor(red: channel(2), green: channel(1), blue: channel(0), alpha: 1)
    }
}

@available(iOS 16, *)
extension View {
    /// The rows of a section of the form, on the surface of the theme.
    func themedRows(_ theme: HeardfixTheme) -> some View {
        listRowBackground(theme.surface).listRowSeparatorTint(theme.outline)
    }

    /// The photo editor, a sheet SwiftUI presents, rounded from iOS 16.4.
    @ViewBuilder
    func themedSheetCorners(_ theme: HeardfixTheme) -> some View {
        if #available(iOS 16.4, *), let radius = theme.cornerRadius {
            presentationCornerRadius(radius)
        } else {
            self
        }
    }
}

@available(iOS 16, *)
extension UIViewController {
    /// A sheet of Heardfix, rounded as the theme says, or as iOS does.
    func roundSheet(_ theme: HeardfixTheme) {
        guard let radius = theme.cornerRadius else { return }
        sheetPresentationController?.preferredCornerRadius = radius
    }
}

@available(iOS 16, *)
private extension Font.TextStyle {
    var uiKit: UIFont.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
}
#endif
