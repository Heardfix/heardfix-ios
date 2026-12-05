#if canImport(UIKit)
import Heardfix
import HeardfixCore
import SwiftUI
import UIKit

/// Heardfix with its screens: the report form, the photo editor and the done
/// topics, in SwiftUI. An app without screens of its own starts here; a
/// wrapper or an app with its own form uses `Heardfix`.
@available(iOS 16, *)
@MainActor
public enum HeardfixScreens {
    private static var theme = HeardfixTheme()
    private static var translations: [String: HeardfixStrings] = [:]
    private static var onUpdateApp: (() -> Void)?
    private static var activeObserver: NSObjectProtocol?

    /// Starts Heardfix, from `application(_:didFinishLaunchingWithOptions:)`
    /// or the `init` of the `App`, or leaves it off as `Heardfix.start` says.
    /// `theme` gives the screens the colors, font and corners of the app;
    /// `translations`, keyed by language code, replace or add texts;
    /// `onUpdateApp` adds an "Update the app" button to the done topics, e.g.
    /// opening the App Store.
    @discardableResult
    public static func start(
        appKey: String?,
        options: HeardfixOptions = HeardfixOptions(),
        theme: HeardfixTheme = HeardfixTheme(),
        translations: [String: HeardfixStrings] = [:],
        onUpdateApp: (() -> Void)? = nil
    ) -> Heardfix? {
        guard let heardfix = Heardfix.start(appKey: appKey, options: options) else { return nil }
        self.theme = theme
        self.translations = translations
        self.onUpdateApp = onUpdateApp
        heardfix.onShake { openAfterShake(heardfix) }
        heardfix.notices.canPresent = { topViewController() != nil }
        heardfix.notices.present = { topics in presentDoneTopics(topics, heardfix: heardfix) }
        // Started in the background, or left while the back office answered:
        // the topics show once the app is on screen.
        activeObserver.map(NotificationCenter.default.removeObserver)
        activeObserver = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { heardfix.notices.presentPending() }
        }
        return heardfix
    }

    /// Opens the form above the app. Without a `kind`, the user picks a
    /// problem or an idea; with one, the form offers no choice.
    /// `withScreenshot` pictures the screen first, for a button on the screen
    /// the problem shows on; a button in a menu leaves it off. Does nothing
    /// when Heardfix is off.
    public static func open(kind: ReportKind? = nil, withScreenshot: Bool = false) {
        guard let heardfix = Heardfix.shared else { return }
        let screenshot = withScreenshot ? encodedScreenshot(heardfix) : nil
        present(FormSession(core: heardfix, fixedKind: kind, trigger: .button, encodingScreenshot: screenshot))
    }

    /// The language the form and the report take.
    static var locale: String {
        Heardfix.shared?.languageTag ?? Locale.current.identifier
    }

    static var strings: HeardfixStrings {
        HeardfixStrings.forLanguage(locale, translations: translations)
    }

    /// A bug report with the screen pictured: a form a shake opened, closed
    /// without sending, pauses shake to report.
    private static func openAfterShake(_ heardfix: Heardfix) {
        heardfix.shake.promptOpened()
        present(FormSession(core: heardfix, fixedKind: .bug, trigger: .shake, encodingScreenshot: encodedScreenshot(heardfix)))
    }

    /// The screen pictured now, its PNG encoded while the form opens: in full
    /// resolution, the encoding would hold the opening.
    private static func encodedScreenshot(_ heardfix: Heardfix) -> Task<Data?, Never>? {
        guard let image = heardfix.captureScreenImage() else { return nil }
        return Task.detached(priority: .userInitiated) { image.pngData() }
    }

    private static func present(_ session: FormSession) {
        guard let presenter = topViewController() else { return session.close() }
        // Weak: the form holds this closure, the presentation holds the form.
        weak var hosting: UIViewController?
        let form = ReportFormView(session: session, strings: strings, theme: theme, locale: locale) { _ in
            session.close()
            hosting?.dismiss(animated: true)
        }
        let controller = UIHostingController(rootView: form)
        controller.isModalInPresentation = true
        controller.roundSheet(theme)
        hosting = controller
        presenter.present(controller, animated: true)
    }

    private static func presentDoneTopics(_ topics: [DoneTopic], heardfix: Heardfix) {
        guard let presenter = topViewController() else { return heardfix.notices.dismissed() }
        weak var hosting: UIViewController?
        let close: () -> Void = { hosting?.dismiss(animated: true) }
        let update = onUpdateApp.map { update in { close(); update() } }
        let sheet = DoneTopicsSheet(topics: topics, strings: strings, theme: theme, onDismiss: close, onUpdate: update)
            // Closed by its buttons or swiped down: the next topics may show.
            .onDisappear { heardfix.notices.dismissed() }
        let controller = UIHostingController(rootView: sheet)
        // The whole sheet in the surface of the theme, under the safe area too.
        controller.view.backgroundColor = UIColor(theme.surface)
        // The sheet takes the height of its content: the button never hides
        // below the fold.
        let fitted = UISheetPresentationController.Detent.custom { [weak controller] context in
            guard let controller else { return context.maximumDetentValue }
            let width = controller.view.bounds.width > 0 ? controller.view.bounds.width : UIScreen.main.bounds.width
            let height = controller.sizeThatFits(in: CGSize(width: width, height: .greatestFiniteMagnitude)).height
            return min(height, context.maximumDetentValue)
        }
        controller.sheetPresentationController?.detents = [fitted, .large()]
        controller.roundSheet(theme)
        hosting = controller
        presenter.present(controller, animated: true)
    }

    private static func topViewController() -> UIViewController? {
        var top = Heardfix.keyWindow()?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}

/// The row of a settings screen that opens the form: "A problem or an idea?".
@available(iOS 16, *)
public struct HeardfixReportRow: View {
    public init() {}

    public var body: some View {
        let strings = HeardfixScreens.strings
        Button { HeardfixScreens.open() } label: {
            VStack(alignment: .leading) {
                Text(strings.reportTileTitle)
                Text(strings.reportTileSubtitle).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("heardfix.reportRow")
    }
}

/// The switch of shake to report, for the settings of the app: shaking is a
/// motion gesture the user must be able to turn off (WCAG 2.5.4).
@available(iOS 16, *)
public struct HeardfixShakeToggle: View {
    @State private var isOn = Heardfix.shared?.shake.isEnabled ?? true

    public init() {}

    public var body: some View {
        let strings = HeardfixScreens.strings
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading) {
                Text(strings.shakeSettingTitle)
                Text(strings.shakeSettingDescription).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .onChange(of: isOn) { Heardfix.shared?.shake.setEnabled($0) }
        .accessibilityIdentifier("heardfix.shakeToggle")
    }
}

/// The done topics, told once each, as on Android and Flutter: a check
/// drawn in a disc, the title, then a card for each topic that says more.
@available(iOS 16, *)
struct DoneTopicsSheet: View {
    let topics: [DoneTopic]
    let strings: HeardfixStrings
    let theme: HeardfixTheme
    let onDismiss: () -> Void
    let onUpdate: (() -> Void)?

    private static let spacing: CGFloat = 16
    private static let smallSpacing: CGFloat = 8
    /// As the sheet of Android: room on the sides, more above and below.
    private static let sideMargin: CGFloat = 24
    private static let edgeMargin: CGFloat = 32
    private static let cardPadding: CGFloat = 16
    private static let cardRadius: CGFloat = 12

    /// As tall as its content, scrolling only when the topics fill the screen.
    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .font(theme.font(.body))
        .foregroundStyle(theme.onSurface)
        .background(theme.surface)
        .tint(theme.primary)
        .onAppear { UIAccessibility.post(notification: .screenChanged, argument: title) }
    }

    private var content: some View {
        VStack(spacing: Self.spacing) {
            DoneMark(theme: theme)
            VStack(spacing: Self.smallSpacing) {
                Text(title).font(theme.font(.title2)).bold()
                    .accessibilityAddTraits(.isHeader)
                Text(message).foregroundStyle(theme.onSurfaceVariant)
            }
            .multilineTextAlignment(.center)
            ForEach(topicsWithText) { topic in card(topic) }
            buttons
        }
        .padding(.horizontal, Self.sideMargin)
        .padding(.vertical, Self.edgeMargin)
    }

    /// A single topic without public text says nothing more than the title:
    /// it has no card.
    private var topicsWithText: [DoneTopic] {
        topics.filter { $0.title != nil || $0.description != nil || topics.count > 1 }
    }

    private func card(_ topic: DoneTopic) -> some View {
        HStack(alignment: .top, spacing: Self.cardPadding) {
            Image(systemName: topic.kind == .bug ? "wrench.and.screwdriver" : "sparkles")
                .foregroundStyle(theme.primary)
                .accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(topic.title ?? done(topic.kind).message).bold()
                if let description = topic.description { Text(description).foregroundStyle(theme.onSurfaceVariant) }
            }
            Spacer(minLength: 0)
        }
        .padding(Self.cardPadding)
        // The background of the app stands out on the surface of the sheet,
        // as the cards of Flutter do.
        .background(theme.background, in: RoundedRectangle(cornerRadius: Self.cardRadius))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var buttons: some View {
        VStack(spacing: Self.smallSpacing) {
            if let onUpdate {
                Button(action: onUpdate) { Text(strings.doneUpdate).frame(maxWidth: .infinity).foregroundStyle(theme.onPrimary) }
                    .buttonStyle(.borderedProminent)
                Button(action: onDismiss) { Text(strings.doneDismiss).frame(maxWidth: .infinity) }
                    .accessibilityIdentifier("heardfix.doneDismiss")
            } else {
                Button(action: onDismiss) { Text(strings.doneDismiss).frame(maxWidth: .infinity).foregroundStyle(theme.onPrimary) }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("heardfix.doneDismiss")
            }
        }
        .buttonBorderShape(.roundedRectangle(radius: theme.radius))
        .controlSize(.large)
    }

    private func done(_ kind: ReportKind) -> HeardfixStrings.DoneStrings {
        kind == .bug ? strings.bugDone : strings.featureDone
    }

    private var title: String {
        guard let only = topics.first, topics.count == 1 else { return strings.severalDoneTitle }
        return done(only.kind).title
    }

    private var message: String {
        guard let only = topics.first, topics.count == 1 else { return strings.severalDoneMessage }
        return done(only.kind).message
    }
}

/// A check drawn in a disc of the primary color: the disc springs in, then
/// the check is drawn. Shown drawn at once when the user reduces motion.
@available(iOS 16, *)
private struct DoneMark: View {
    let theme: HeardfixTheme

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var discScale: CGFloat = 0
    @State private var checkShare: CGFloat = 0

    private static let side: CGFloat = 72
    private static let checkWidthShare: CGFloat = 0.08
    private static let discSeconds = 0.5
    private static let checkSeconds = 0.4
    private static let springBounce = 0.4
    /// The corners of the check, as shares of the side, as on Android.
    private static let corners = [CGPoint(x: 0.29, y: 0.52), CGPoint(x: 0.44, y: 0.67), CGPoint(x: 0.72, y: 0.37)]

    var body: some View {
        ZStack {
            Circle().fill(theme.primary).scaleEffect(discScale)
            Path { path in path.addLines(Self.corners.map { CGPoint(x: $0.x * Self.side, y: $0.y * Self.side) }) }
                .trim(from: 0, to: checkShare)
                .stroke(theme.onPrimary, style: StrokeStyle(lineWidth: Self.side * Self.checkWidthShare, lineCap: .round, lineJoin: .round))
        }
        .frame(width: Self.side, height: Self.side)
        .accessibilityHidden(true)
        .onAppear(perform: draw)
    }

    private func draw() {
        guard !reduceMotion else {
            discScale = 1
            checkShare = 1
            return
        }
        withAnimation(.spring(duration: Self.discSeconds, bounce: Self.springBounce)) { discScale = 1 }
        withAnimation(.easeOut(duration: Self.checkSeconds).delay(Self.discSeconds)) { checkShare = 1 }
    }
}
#endif
