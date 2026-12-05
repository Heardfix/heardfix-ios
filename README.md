<img src="https://www.heardfix.fr/vendor/heardfix/heardfix-icon-192.png" width="64" alt="Heardfix logo">

# Heardfix for iOS

[Website](https://www.heardfix.fr) · [Documentation](https://www.heardfix.fr/docs/ios/) · [Concepts](https://www.heardfix.fr/docs/concepts/)

Users report a problem or suggest an improvement from your iOS app. Your team groups the reports in the Heardfix back office, publishes what it plans on a public roadmap, and every reporter hears back when it is done.

The Swift package adds a report form in SwiftUI with photos and a video, a photo editor, shake to report, the capture of the screen, the app context and the last log lines, and an offline queue. Reports only go to the Heardfix back office. In a health app their content is health data, which needs an HDS certified host.

## Install

In Xcode, choose File, Add Package Dependencies, enter `https://github.com/Heardfix/heardfix-ios`, and set the rule to "Up to Next Minor Version". Of the three libraries Xcode offers, keep `HeardfixUI` for the target of your app and set the two others to None: `HeardfixUI` brings them. In a `Package.swift`, from its [latest version](https://github.com/Heardfix/heardfix-ios/tags):

```swift
.package(url: "https://github.com/Heardfix/heardfix-ios", .upToNextMinor(from: "<latest version>"))
```

Before 1.0, a minor version may change the API, for instance add a case to `SubmissionStatus` that a `switch` of your app then has to handle: this rule takes the fixes of your version, and you move to the next minor version when you choose.

The screens need iOS 16, Xcode 16 and Swift 6. The package has no third party dependency.

## Send a first report

1. Copy the initialisation from the page of your app in the Heardfix back office (Apps). It holds your app key. Call it when the app launches:

```swift
import HeardfixUI
import SwiftUI

@main
struct MyApp: App {
    init() {
        HeardfixScreens.start(appKey: "hf_xxxxxxxxxx")
    }

    var body: some Scene {
        WindowGroup { ContentView() }
    }
}
```

2. Place the entries in your profile or settings screen:

```swift
Section {
    HeardfixReportRow()
    HeardfixShakeToggle()
}
```

3. Run the app and send a report. It shows in the back office under Reports. If it does not, pass `options: HeardfixOptions(debugLogs: true)`: the Xcode console says why.

The gallery opens through the photo picker of iOS: no usage description to add to `Info.plist`. The package ships its privacy manifest.

Without an app key, Heardfix stays off: give `nil` to the builds that have no app in the back office.

A runnable app is in [`ios/Example`](https://github.com/Heardfix/heardfix-ios/tree/main/ios/Example).

## Place the entries one by one

`HeardfixReportRow` opens the form where the user picks a problem or an idea, and `HeardfixShakeToggle` turns shake to report on or off. To use the rows of your app, call Heardfix from your own views. With a `kind`, the form opens without the choice; with `withScreenshot`, it pictures the screen first:

```swift
Button("Suggest an idea") {
    HeardfixScreens.open(kind: .feature)
}
Button("Report this screen") {
    HeardfixScreens.open(kind: .bug, withScreenshot: true)
}
```

Keep at least one button that opens the form, since shaking is a shortcut, never the only way in, and keep the shake toggle, so a user who cannot shake, or shakes by accident, turns it off (WCAG 2.5.4). [Entries of your own](https://www.heardfix.fr/docs/ios/#entr%C3%A9es-personnalis%C3%A9es) shows how to hide them while Heardfix is off, and the texts in the language of Heardfix.

## Theme

The screens take the look of iOS, in light and dark. To give them the look of your app, pass theme tokens, all optional:

```swift
HeardfixScreens.start(
    appKey: "hf_xxxxxxxxxx",
    theme: HeardfixTheme(
        light: .init(primary: "#0B6E4F"),
        dark: .init(primary: "#5FD3A8"),
        fontFamily: "Inter",
        cornerRadius: 12
    )
)
```

See [Theme](https://www.heardfix.fr/docs/ios/#th%C3%A8me) for the eight color roles.

## More security: Firebase App Check

The key ships inside the app, so anyone who extracts it can send reports in its name: the back office contains it with rate limits and a daily limit. To prove that each report comes from your genuine app, add [Firebase App Check](https://www.heardfix.fr/docs/ios/#ajouter-firebase-app-check).

## Documentation

- [Concepts](https://www.heardfix.fr/docs/concepts/): app key, endpoint, App Check and its debug provider, kinds, offline behaviour.
- [iOS guide](https://www.heardfix.fr/docs/ios/): turning Heardfix off, troubleshooting, App Store declarations, logger, Sentry and Crashlytics correlation, screenshot masking, shake to report, done topics, video, translations, theme, tests.

## Develop the SDK

The package holds three libraries: `HeardfixCore`, the logic in Foundation alone, which builds on Linux; `Heardfix`, the platform; `HeardfixUI`, the screens. `sdk-spec/`, beside `ios/`, holds the limits, the texts and the test vectors every Heardfix SDK follows.

```bash
swift test
xcodebuild test -scheme Heardfix-Package -destination 'platform=iOS Simulator,name=iPhone 17'
```

This repository is a mirror: the SDK is developed with the Heardfix back office, and each version lands here as one commit.

## License

MIT. `ios/THIRD_PARTY_NOTICES.md` lists the code of others it holds.
