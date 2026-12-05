import HeardfixUI
import SwiftUI
import UIKit

/// The UIKit tab of the masking demo, in a navigation controller of its own.
struct UIKitMaskingPage: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UINavigationController {
        UINavigationController(rootViewController: UIKitMaskingViewController())
    }

    func updateUIViewController(_ controller: UINavigationController, context: Context) {}
}

final class UIKitMaskingViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        title = MaskingDemo.title(.uiKit)
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = .systemBackground

        let hint = label(MaskingDemo.hint, font: .preferredFont(forTextStyle: .footnote), color: .secondaryLabel)
        let page = UIStackView(arrangedSubviews: [reportButton(), hint] + rows() + [reportButton()])
        page.axis = .vertical
        page.spacing = MaskingDemoLayout.rowSpacing
        page.translatesAutoresizingMaskIntoConstraints = false

        let scrollView = UIScrollView()
        scrollView.keyboardDismissMode = .interactive
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(page)
        view.addSubview(scrollView)
        let content = scrollView.contentLayoutGuide
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            page.topAnchor.constraint(equalTo: content.topAnchor, constant: MaskingDemoLayout.boxPadding),
            page.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -MaskingDemoLayout.boxPadding),
            page.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            page.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
        ])
    }

    private func rows() -> [UIView] {
        let values = MaskingDemoValues.self
        let treatment = label(values.treatment, font: .preferredFont(forTextStyle: .body), color: .label)
        let masked = boxed([treatment])
        masked.heardfixMask()
        let unmasked = boxed([textField(values.search), textField(values.password) { $0.isSecureTextEntry = true }])
        unmasked.heardfixUnmask()
        let webView = MaskingDemo.makeWebView()
        webView.heightAnchor.constraint(equalToConstant: MaskingDemoLayout.webViewHeight).isActive = true

        return [
            row(.firstName, textField(values.firstName)),
            row(.password, textField(values.password) { $0.isSecureTextEntry = true }),
            row(.passwordInClear, textField(values.password) { $0.textContentType = .password }),
            row(.smsCode, textField(values.smsCode) { $0.textContentType = .oneTimeCode }),
            row(.cardNumber, textField(values.cardNumber) { $0.textContentType = .creditCardNumber }),
            row(.iban, textField(values.iban)),
            row(.socialSecurityNumber, textField(values.socialSecurityNumber)),
            row(.identifier, textField(values.identifiedValue) { $0.accessibilityIdentifier = values.secretIdentifier }),
            row(.masked, masked),
            row(.unmasked, unmasked),
            row(.webView, webView),
        ]
    }

    private func row(_ row: MaskingDemoRow, _ content: UIView) -> UIView {
        let title = label(row.title(.uiKit), font: .preferredFont(forTextStyle: .headline), color: .label)
        let expectations = row.expectation(.uiKit).lines.map { line in
            let style = UIFont.preferredFont(forTextStyle: .footnote)
            let font = line.isActive ? UIFont.systemFont(ofSize: style.pointSize, weight: .semibold) : style
            return label(line.text, font: font, color: line.isActive ? .label : .secondaryLabel)
        }
        let stack = UIStackView(arrangedSubviews: [title] + expectations + [content])
        stack.axis = .vertical
        stack.spacing = MaskingDemoLayout.labelSpacing
        return stack
    }

    private func reportButton() -> UIButton {
        UIButton(configuration: .borderedProminent(), primaryAction: UIAction(title: MaskingDemo.reportScreen) { _ in
            MaskingDemo.openForm()
        })
    }

    private func label(_ text: String, font: UIFont, color: UIColor) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = font
        label.textColor = color
        label.numberOfLines = 0
        return label
    }

    private func textField(_ text: String, configure: (UITextField) -> Void = { _ in }) -> UITextField {
        let field = UITextField()
        field.text = text
        field.borderStyle = .roundedRect
        field.autocorrectionType = .no
        configure(field)
        return field
    }

    /// Outlines a marked view, so that its area shows on screen.
    private func boxed(_ views: [UIView]) -> UIStackView {
        let box = UIStackView(arrangedSubviews: views)
        box.axis = .vertical
        box.spacing = MaskingDemoLayout.labelSpacing
        box.isLayoutMarginsRelativeArrangement = true
        let padding = MaskingDemoLayout.boxPadding
        box.directionalLayoutMargins = NSDirectionalEdgeInsets(top: padding, leading: padding, bottom: padding, trailing: padding)
        box.layer.borderWidth = MaskingDemoLayout.borderWidth
        box.layer.borderColor = UIColor.separator.cgColor
        box.layer.cornerRadius = MaskingDemoLayout.cornerRadius
        return box
    }
}
