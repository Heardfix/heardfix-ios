import Foundation
@testable import HeardfixCore
import XCTest

/// The shared test set of the SDKs, `sdk-spec/` at the root of the
/// repository, beside `ios/`, and of its public mirror.
enum SdkSpec {
    static let directory = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // HeardfixCoreTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // ios
        .deletingLastPathComponent()
        .appendingPathComponent("sdk-spec")

    static func json(_ path: String) throws -> JSONValue {
        try JSONValue.decode(Data(contentsOf: directory.appendingPathComponent(path)))
    }

    static func cases(_ path: String) throws -> [JSONValue] {
        try XCTUnwrap(json(path)["cases"]?.arrayValue)
    }

    /// A text of a vector: a string, or `repeat` written `times` times then
    /// `then`.
    static func text(_ value: JSONValue) throws -> String {
        if let text = value.stringValue { return text }
        let pattern = try XCTUnwrap(value["repeat"]?.stringValue)
        let times = try XCTUnwrap(value["times"]?.integerValue)
        return String(repeating: pattern, count: Int(times)) + (value["then"]?.stringValue ?? "")
    }
}

extension JSONValue {
    /// The name of a case of a vector, for the message of a failed assertion.
    var name: String { self["name"]?.stringValue ?? "unnamed case" }

    func required(_ key: String, file: StaticString = #filePath, line: UInt = #line) throws -> JSONValue {
        try XCTUnwrap(self[key], "missing \(key)", file: file, line: line)
    }

    func string(_ key: String) throws -> String {
        try XCTUnwrap(self[key]?.stringValue, "missing \(key)")
    }

    func integer(_ key: String) throws -> Int {
        Int(try XCTUnwrap(self[key]?.integerValue, "missing \(key)"))
    }
}
