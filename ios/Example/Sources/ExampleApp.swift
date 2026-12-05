import HeardfixUI
import SwiftUI

@main
struct ExampleApp: App {
    init() {
        let isUITest = ProcessInfo.processInfo.arguments.contains(UITestBackOffice.launchArgument)
        let info = Bundle.main.infoDictionary ?? [:]
        let endpoint = (info["HeardfixEndpoint"] as? String).flatMap(URL.init(string:)) ?? Heardfix.hostedEndpoint
        let options = HeardfixOptions(
            endpoint: endpoint,
            debugLogs: true,
            transport: isUITest ? UITestBackOffice() : nil,
            maskFields: MaskingDemo.maskFields
        )
        let appKey = isUITest ? UITestBackOffice.appKey : info["HeardfixAppKey"] as? String
        HeardfixScreens.start(appKey: appKey, options: options)
        if ProcessInfo.processInfo.arguments.contains(Self.doneTopicsArgument) { Self.showDoneTopics() }
        if ProcessInfo.processInfo.arguments.contains(Self.sampleDiagnosticsArgument) { Self.recordSampleDiagnostics() }
    }

    /// Shows the done topics sheet at once, for its screenshot in the guide:
    /// the back office is asked at most once a day.
    static let doneTopicsArgument = "-heardfix-done-topics"
    private static let sheetDelay: TimeInterval = 1

    private static func showDoneTopics() {
        DispatchQueue.main.asyncAfter(deadline: .now() + sheetDelay) {
            Heardfix.shared?.notices.present?(ExampleTexts.doneTopics)
        }
    }

    /// Fills every kind of diagnostics, for the frozen payload scripts/freeze-payload.sh captures.
    static let sampleDiagnosticsArgument = "-heardfix-sample-diagnostics"
    private static let sampleSentryEventId = "a1b2c3d4e5f60718293a4b5c6d7e8f90"

    private static func recordSampleDiagnostics() {
        Heardfix.shared?.log(.info, "Cart opened")
        Heardfix.shared?.recordError(URLError(.notConnectedToInternet))
        Heardfix.shared?.recordSentryEventId(sampleSentryEventId)
    }

    var body: some Scene {
        WindowGroup {
            if MaskingDemo.isRequested {
                MaskingDemoView()
            } else {
                TabView {
                    CartView().tabItem { Label(ExampleTexts.cart, systemImage: "cart") }
                    ProfileView().tabItem { Label(ExampleTexts.profile, systemImage: "person.crop.circle") }
                }
            }
        }
    }
}

/// A cart whose payment fails: a screen worth reporting, with an address to
/// hide in the screenshot.
struct CartView: View {
    @State private var paymentFailed = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(ExampleTexts.items, id: \.name) { item in
                        LabeledContent(item.name, value: item.price)
                    }
                    LabeledContent(ExampleTexts.total, value: ExampleTexts.totalPrice).bold()
                }
                Section(ExampleTexts.delivery) {
                    Text(ExampleTexts.address).accessibilityIdentifier("example.address")
                }
                Section {
                    Button(ExampleTexts.pay) { paymentFailed = true }
                        .accessibilityIdentifier("example.pay")
                    if paymentFailed {
                        Label(ExampleTexts.paymentError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .accessibilityIdentifier("example.paymentError")
                    }
                }
            }
            .navigationTitle(ExampleTexts.cart)
            .toolbar {
                Button { HeardfixScreens.open(kind: .bug, withScreenshot: true) } label: {
                    Image(systemName: "exclamationmark.bubble")
                }
                .accessibilityLabel(ExampleTexts.reportScreen)
                .accessibilityIdentifier("example.reportScreen")
            }
        }
    }
}

/// The settings of the app, where the entries of Heardfix sit.
struct ProfileView: View {
    var body: some View {
        NavigationStack {
            List {
                Section(ExampleTexts.settings) {
                    HeardfixReportRow()
                    HeardfixShakeToggle()
                }
            }
            .navigationTitle(ExampleTexts.profile)
        }
    }
}

/// The texts of the example app, in French too: the screenshots of the
/// French guide show it. The address is made up.
enum ExampleTexts {
    struct Item {
        let name: String
        let price: String
    }

    private static let isFrench = Locale.preferredLanguages.first?.hasPrefix("fr") == true

    static let cart = isFrench ? "Panier" : "Cart"
    static let profile = isFrench ? "Profil" : "Profile"
    static let settings = isFrench ? "Réglages" : "Settings"
    static let reportScreen = isFrench ? "Signaler cet écran" : "Report this screen"
    static let items = isFrench
        ? [Item(name: "Tasse en grès", price: "18,00\u{00A0}€"), Item(name: "Théière en fonte", price: "35,00\u{00A0}€")]
        : [Item(name: "Stoneware mug", price: "€18.00"), Item(name: "Cast iron teapot", price: "€35.00")]
    static let total = "Total"
    static let totalPrice = isFrench ? "53,00\u{00A0}€" : "€53.00"
    static let delivery = isFrench ? "Livraison" : "Delivery"
    static let address = "Camille Martin\n12 rue des Lilas\n69003 Lyon"
    static let pay = isFrench ? "Payer 53,00\u{00A0}€" : "Pay €53.00"
    static let doneTopics = [
        DoneTopic(id: 1, kind: .bug, title: isFrench ? "Le paiement échouait" : "The payment failed", description: isFrench ? "Corrigé dans la version 2.4." : "Fixed in version 2.4."),
        DoneTopic(id: 2, kind: .feature, title: isFrench ? "Payer avec Apple Pay" : "Pay with Apple Pay", description: nil),
    ]
    static let paymentError = isFrench ? "Le paiement a échoué." : "The payment failed."
}

/// The back office of the UI tests: it receives every report, and knows of
/// no done topic.
final class UITestBackOffice: HTTPTransport {
    static let launchArgument = "-heardfix-ui-test"
    static let appKey = "hf_0123456789abcdef0123456789abcdef"

    func send(_ request: HTTPRequest, onBytesSent: BytesSentListener?) async throws -> HTTPResponse {
        let bytes = Int64(request.body?.count ?? 0)
        onBytesSent?(bytes, bytes)
        if request.url.path.hasSuffix("/status") {
            return HTTPResponse(statusCode: HTTPStatus.ok, body: Data(#"{"reports":{},"unknown":[]}"#.utf8))
        }
        return HTTPResponse(statusCode: HTTPStatus.created, body: Data(#"{"status":"received"}"#.utf8))
    }
}
