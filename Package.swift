// swift-tools-version: 6.0
import PackageDescription

// The paths are explicit: the public mirror, github.com/Heardfix/heardfix-ios,
// keeps this folder as ios/ beside sdk-spec/, and its manifest at its root
// prefixes them with ios/.
var products: [Product] = [
    .library(name: "HeardfixCore", targets: ["HeardfixCore"]),
]
var targets: [Target] = [
    .target(name: "HeardfixCore", path: "ios/Sources/HeardfixCore"),
    .testTarget(name: "HeardfixCoreTests", dependencies: ["HeardfixCore"], path: "ios/Tests/HeardfixCoreTests"),
]

// The platform needs AVFoundation and the system calls of Apple: Linux, where
// the CI runs the tests of HeardfixCore, builds HeardfixCore alone.
#if !os(Linux)
products += [
    .library(name: "Heardfix", targets: ["Heardfix"]),
    .library(name: "HeardfixUI", targets: ["HeardfixUI"]),
]
targets += [
    .target(
        name: "Heardfix",
        dependencies: ["HeardfixCore"],
        path: "ios/Sources/Heardfix",
        resources: [.copy("PrivacyInfo.xcprivacy")]
    ),
    // SwiftUI screens, from iOS 16: every public symbol says so, the package
    // stays on iOS 13 for the Flutter plugin.
    .target(name: "HeardfixUI", dependencies: ["Heardfix"], path: "ios/Sources/HeardfixUI"),
    .testTarget(name: "HeardfixTests", dependencies: ["Heardfix"], path: "ios/Tests/HeardfixTests"),
    .testTarget(name: "HeardfixUITests", dependencies: ["HeardfixUI"], path: "ios/Tests/HeardfixUITests"),
]
#endif

let package = Package(
    name: "Heardfix",
    // iOS 13 is what a Flutter 3.41 app targets: the Flutter plugin builds on
    // HeardfixCore and Heardfix. macOS only runs the tests.
    platforms: [.iOS(.v13), .macOS(.v10_15)],
    products: products,
    targets: targets
)
