#if canImport(UIKit)
import HeardfixCore
import ObjectiveC
import UIKit

extension Heardfix {
    /// A PNG of the window on screen, its fields covered as `maskFields`
    /// says, nil when there is none. Take it before the form covers the
    /// screen.
    @MainActor
    public func captureScreen() -> Data? {
        captureScreenImage()?.pngData()
    }

    /// The window on screen, its fields covered as `maskFields` says, nil
    /// when there is none: quicker than its PNG, which may then be encoded
    /// away from the main thread.
    @MainActor
    public func captureScreenImage() -> UIImage? {
        guard let window = Self.keyWindow() else { return nil }
        return Self.coveredScreenshot(of: window, maskFields: maskFields)
    }

    /// The boxes are drawn in the renderer that draws the window: no image
    /// of the window without them ever exists.
    @MainActor
    static func coveredScreenshot(of window: UIWindow, maskFields: HeardfixOptions.MaskFields) -> UIImage {
        let areas = ScreenshotCover.areas(of: window, maskFields: maskFields)
        return UIGraphicsImageRenderer(bounds: window.bounds).image { context in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
            ScreenshotCover.color.setFill()
            context.cgContext.fill(areas)
        }
    }

    /// Called at each shake the gate lets through: HeardfixUI opens the form.
    /// The system shake gesture of iOS, which walking or running never
    /// triggers.
    @MainActor
    public func onShake(_ action: @escaping @MainActor () -> Void) {
        let shake = shake
        ShakeDetector.shared.install { [shake] in
            guard shake.canPrompt else { return }
            action()
        }
    }

    @MainActor
    package static func keyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
    }
}

/// Hears the shake gesture iOS delivers to the windows of the app.
@MainActor
final class ShakeDetector {
    static let shared = ShakeDetector()
    private var action: (@MainActor () -> Void)?
    private var isInstalled = false

    func install(_ action: @escaping @MainActor () -> Void) {
        self.action = action
        guard !isInstalled else { return }
        isInstalled = true
        Self.swizzleMotionEnded()
    }

    func shook() {
        action?()
    }

    private typealias MotionEnded = @convention(c) (AnyObject, Selector, UIEvent.EventSubtype, UIEvent?) -> Void

    /// Gives UIWindow a `motionEnded` that calls the one it had, then hears the
    /// shake. UIWindow inherits it from UIResponder, so the method is added to
    /// UIWindow alone: no other responder changes. The original is called
    /// under its own selector, which UIResponder passes up the chain.
    private static func swizzleMotionEnded() {
        let selector = #selector(UIResponder.motionEnded(_:with:))
        guard let method = class_getInstanceMethod(UIWindow.self, selector) else { return }
        let original = unsafeBitCast(method_getImplementation(method), to: MotionEnded.self)
        let replacement: @convention(block) (UIWindow, UIEvent.EventSubtype, UIEvent?) -> Void = { window, motion, event in
            original(window, selector, motion, event)
            if motion == .motionShake { MainActor.assumeIsolated { ShakeDetector.shared.shook() } }
        }
        let implementation = imp_implementationWithBlock(replacement)
        if !class_addMethod(UIWindow.self, selector, implementation, method_getTypeEncoding(method)) {
            method_setImplementation(method, implementation)
        }
    }
}
#endif
