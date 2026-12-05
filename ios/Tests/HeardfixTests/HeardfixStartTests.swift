import Foundation
import Heardfix
import HeardfixCore
import XCTest

final class HeardfixStartTests: XCTestCase {
    override func tearDown() {
        Heardfix.stopForTesting()
    }

    func testStaysOffWithoutAnAppKey() {
        XCTAssertNil(Heardfix.start(appKey: nil))
        XCTAssertNil(Heardfix.start(appKey: ""))
        XCTAssertNil(Heardfix.shared)
    }

    func testStaysOffOnPlainHttpOutsideTheMacOfTheDeveloper() throws {
        let options = HeardfixOptions(endpoint: try XCTUnwrap(URL(string: "http://heardfix.example.com")))

        XCTAssertNil(Heardfix.start(appKey: "hf_0123456789abcdef0123456789abcdef", options: options))
    }

    func testLetsTheCrashCallbackOfTheAppReadTheSharedInstance() {
        let options = HeardfixOptions(
            crashedPreviousRun: { Heardfix.shared == nil ? false : nil },
            transport: OfflineTransport()
        )
        let started = expectation(description: "start returns")

        Thread.detachNewThread {
            _ = Heardfix.start(appKey: "hf_0123456789abcdef0123456789abcdef", options: options)
            started.fulfill()
        }

        wait(for: [started], timeout: 5)
    }

    func testAsksTheAppWhetherItCrashedOnlyWhenItStarts() {
        let asked = Counter()
        let options = HeardfixOptions(crashedPreviousRun: { asked.increment(); return false }, transport: OfflineTransport())

        Heardfix.start(appKey: "hf_0123456789abcdef0123456789abcdef", options: options)
        Heardfix.start(appKey: "hf_0123456789abcdef0123456789abcdef", options: options)

        XCTAssertEqual(asked.value, 1)
    }

    func testNamesItselfInTheReportsAsTheIosSdk() {
        XCTAssertEqual(HeardfixOptions().sdk, "ios/\(Heardfix.version)")
        XCTAssertEqual(HeardfixOptions().endpoint, Heardfix.hostedEndpoint)
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int { lock.withLock { count } }

    func increment() { lock.withLock { count += 1 } }
}

/// A network that is never there: the reports of a test stay queued.
private struct OfflineTransport: HTTPTransport {
    func send(_ request: HTTPRequest, onBytesSent: BytesSentListener?) async throws -> HTTPResponse {
        throw URLError(.notConnectedToInternet)
    }
}
