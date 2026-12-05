import HeardfixUI
import SwiftUI
import WebKit

/// The screenshot masking demo, opened instead of the home with
/// `-HeardfixMaskingDemo YES`, to check by hand what a screenshot covers: the
/// same rows in UIKit and in SwiftUI, each saying what the screenshot should
/// show of it.
enum MaskingDemo {
    static let isRequested = UserDefaults.standard.bool(forKey: "HeardfixMaskingDemo")
    /// `-HeardfixMaskFields all` covers every field; any other value, or none,
    /// keeps the default.
    static let maskFields: HeardfixOptions.MaskFields =
        UserDefaults.standard.string(forKey: "HeardfixMaskFields") == "all" ? .all : .sensitive
    /// `-HeardfixMaskingDemoTab SwiftUI` opens on the SwiftUI tab, so that a
    /// script takes its screenshot without a tap.
    static let firstTab = MaskingDemoToolkit(rawValue: UserDefaults.standard.string(forKey: "HeardfixMaskingDemoTab") ?? "") ?? .uiKit

    static let modeName = maskFields == .all ? ".all" : ".sensitive"
    static let reportScreen = "Report this screen"
    static let hint = """
        The button pictures the part of the page on screen: scroll, then report again to check the other rows. \
        Shaking opens the form too, in the simulator with Device, Shake.
        """

    static func title(_ toolkit: MaskingDemoToolkit) -> String {
        "\(toolkit.rawValue) (\(modeName))"
    }

    @MainActor
    static func openForm() {
        HeardfixScreens.open(kind: .bug, withScreenshot: true)
    }

    /// The page of row 11, loaded from a string: the demo needs no network.
    @MainActor
    static func makeWebView() -> WKWebView {
        let webView = WKWebView()
        // Inside a scrolling page, it would catch the scroll.
        webView.scrollView.isScrollEnabled = false
        webView.loadHTMLString(MaskingDemoValues.html, baseURL: nil)
        return webView
    }
}

enum MaskingDemoToolkit: String {
    case uiKit = "UIKit"
    case swiftUI = "SwiftUI"
}

/// What the fields of the demo hold. The card, the IBAN and the social
/// security number are made up.
enum MaskingDemoValues {
    static let firstName = "Camille"
    static let password = "secret"
    static let smsCode = "123456"
    static let cardNumber = "4111 1111 1111 1111"
    static let iban = "FR76 3000 6000 0112 3456 7890 189"
    static let socialSecurityNumber = "1 85 05 78 006 084 36"
    static let secretIdentifier = "mdp"
    static let identifiedValue = "abc"
    static let treatment = "Traitement : 20 mg"
    static let search = "Recherche"
    static let html = """
        <!doctype html>
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="color-scheme" content="light dark">
        <style>body { font: -apple-system-body; } input { font: inherit; }</style>
        <label>Name<br><input type="text" value="Camille"></label>
        """
}

/// The spacing and the sizes both pages share.
enum MaskingDemoLayout {
    static let rowSpacing: CGFloat = 24
    static let labelSpacing: CGFloat = 6
    static let boxPadding: CGFloat = 12
    static let cornerRadius: CGFloat = 8
    static let borderWidth: CGFloat = 1
    static let webViewHeight: CGFloat = 96
}

/// The rows of the demo, in the order both pages show them.
enum MaskingDemoRow: Int, CaseIterable {
    case firstName = 1
    case password
    case passwordInClear
    case smsCode
    case cardNumber
    case iban
    case socialSecurityNumber
    case identifier
    case masked
    case unmasked
    case webView

    /// What the screenshot should show of the row, with `.sensitive` then
    /// with `.all`.
    struct Expectation {
        let sensitive: String
        let all: String
    }

    func title(_ toolkit: MaskingDemoToolkit) -> String {
        let isUIKit = toolkit == .uiKit
        let name = switch self {
        case .firstName: "First name"
        case .password: isUIKit ? "Password, isSecureTextEntry" : "Password, SecureField"
        case .passwordInClear: "Password shown in clear: plain field, textContentType .password"
        case .smsCode: "SMS code, textContentType .oneTimeCode"
        case .cardNumber: "Card number, textContentType .creditCardNumber"
        case .iban: "Plain field holding an IBAN"
        case .socialSecurityNumber: "Plain field holding a French social security number"
        case .identifier: "Plain field, accessibilityIdentifier \"\(MaskingDemoValues.secretIdentifier)\""
        case .masked: "View marked heardfixMask()"
        case .unmasked: "View marked heardfixUnmask(): a plain field and a secure field"
        case .webView: isUIKit ? "WKWebView, inline HTML with a text input" : "WKWebView in a UIViewRepresentable, inline HTML with a text input"
        }
        return "\(rawValue). \(name)"
    }

    func expectation(_ toolkit: MaskingDemoToolkit) -> Expectation {
        let readable = "readable"
        let covered = "covered"
        let coveredWhole = "covered whole"
        return switch self {
        case .firstName: Expectation(sensitive: readable, all: covered)
        case .password, .passwordInClear, .smsCode, .cardNumber, .iban, .socialSecurityNumber:
            Expectation(sensitive: covered, all: covered)
        case .identifier where toolkit == .swiftUI:
            Expectation(sensitive: "readable, since a SwiftUI field never gets its identifier", all: covered)
        case .identifier: Expectation(sensitive: covered, all: covered)
        case .masked: Expectation(sensitive: coveredWhole, all: coveredWhole)
        case .unmasked:
            Expectation(sensitive: "plain field readable, secure field covered", all: "plain field readable, secure field covered")
        case .webView: Expectation(sensitive: readable, all: coveredWhole)
        }
    }
}

extension MaskingDemoRow.Expectation {
    /// The line of each mode, the active one set apart.
    var lines: [(text: String, isActive: Bool)] {
        let sensitiveLine = (text: "With .sensitive: \(sensitive)", isActive: MaskingDemo.maskFields == .sensitive)
        let allLine = (text: "With .all: \(all)", isActive: MaskingDemo.maskFields == .all)
        return [sensitiveLine, allLine]
    }
}

struct MaskingDemoView: View {
    @State private var tab = MaskingDemo.firstTab

    var body: some View {
        TabView(selection: $tab) {
            UIKitMaskingPage()
                .ignoresSafeArea()
                .tabItem { Label(MaskingDemoToolkit.uiKit.rawValue, systemImage: "square.stack.3d.up") }
                .tag(MaskingDemoToolkit.uiKit)
            SwiftUIMaskingPage()
                .tabItem { Label(MaskingDemoToolkit.swiftUI.rawValue, systemImage: "swift") }
                .tag(MaskingDemoToolkit.swiftUI)
        }
    }
}

struct SwiftUIMaskingPage: View {
    @State private var firstName = MaskingDemoValues.firstName
    @State private var password = MaskingDemoValues.password
    @State private var passwordInClear = MaskingDemoValues.password
    @State private var smsCode = MaskingDemoValues.smsCode
    @State private var cardNumber = MaskingDemoValues.cardNumber
    @State private var iban = MaskingDemoValues.iban
    @State private var socialSecurityNumber = MaskingDemoValues.socialSecurityNumber
    @State private var identified = MaskingDemoValues.identifiedValue
    @State private var search = MaskingDemoValues.search
    @State private var unmaskedPassword = MaskingDemoValues.password

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: MaskingDemoLayout.rowSpacing) {
                    reportButton
                    Text(MaskingDemo.hint).font(.footnote).foregroundStyle(.secondary)
                    row(.firstName) { TextField("First name", text: $firstName) }
                    row(.password) { SecureField("Password", text: $password) }
                    row(.passwordInClear) {
                        TextField("Password", text: $passwordInClear).textContentType(.password)
                    }
                    row(.smsCode) { TextField("Code", text: $smsCode).textContentType(.oneTimeCode) }
                    row(.cardNumber) { TextField("Card", text: $cardNumber).textContentType(.creditCardNumber) }
                    row(.iban) { TextField("IBAN", text: $iban) }
                    row(.socialSecurityNumber) { TextField("Number", text: $socialSecurityNumber) }
                    row(.identifier) {
                        TextField("Value", text: $identified).accessibilityIdentifier(MaskingDemoValues.secretIdentifier)
                    }
                    row(.masked) {
                        Text(MaskingDemoValues.treatment).boxed().heardfixMask()
                    }
                    row(.unmasked) {
                        VStack(spacing: MaskingDemoLayout.labelSpacing) {
                            TextField("Search", text: $search)
                            SecureField("Password", text: $unmaskedPassword)
                        }
                        .boxed()
                        .heardfixUnmask()
                    }
                    row(.webView) {
                        InlineWebView().frame(height: MaskingDemoLayout.webViewHeight)
                    }
                    reportButton
                }
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(MaskingDemo.title(.swiftUI))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var reportButton: some View {
        Button { MaskingDemo.openForm() } label: {
            Text(MaskingDemo.reportScreen).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
    }

    private func row(_ row: MaskingDemoRow, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: MaskingDemoLayout.labelSpacing) {
            Text(row.title(.swiftUI)).font(.headline)
            ForEach(row.expectation(.swiftUI).lines, id: \.text) { line in
                Text(line.text)
                    .font(.footnote)
                    .fontWeight(line.isActive ? .semibold : .regular)
                    .foregroundStyle(line.isActive ? .primary : .secondary)
            }
            content()
        }
    }
}

private extension View {
    /// Outlines a marked view, so that its area shows on screen.
    func boxed() -> some View {
        padding(MaskingDemoLayout.boxPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(
                RoundedRectangle(cornerRadius: MaskingDemoLayout.cornerRadius)
                    .stroke(.secondary, lineWidth: MaskingDemoLayout.borderWidth)
            )
    }
}

private struct InlineWebView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        MaskingDemo.makeWebView()
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}
}
