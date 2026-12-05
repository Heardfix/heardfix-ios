import Foundation
@testable import Heardfix
@testable import HeardfixCore
import XCTest

final class URLSessionTransportTests: XCTestCase {
    private let url = URL(string: "https://heardfix.example.com/api/heardfix/v1/reports")!
    private let quickTimeouts = HTTPRequest.Timeouts(stalledAfterSeconds: 1, answerSeconds: 1)

    override func tearDown() {
        StubProtocol.answer = nil
    }

    func testSendsTheRequestAndReadsTheAnswer() async throws {
        StubProtocol.answer = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Heardfix-App"), "hf_key")
            return .respond(status: 429, headers: ["Retry-After": "120"], body: Data(#"{"code":"reception_ceiling"}"#.utf8))
        }

        let response = try await transport().send(
            HTTPRequest(method: "POST", url: url, headers: ["X-Heardfix-App": "hf_key"], body: Data("body".utf8), timeouts: .report),
            onBytesSent: nil
        )

        XCTAssertEqual(response.statusCode, 429)
        XCTAssertEqual(response.header("retry-after"), "120")
        XCTAssertEqual(response.body, Data(#"{"code":"reception_ceiling"}"#.utf8))
    }

    func testFailsOnANetworkError() async {
        StubProtocol.answer = { _ in .fail(URLError(.notConnectedToInternet)) }

        do {
            _ = try await transport().send(HTTPRequest(method: "HEAD", url: url, timeouts: .videoChunk), onBytesSent: nil)
            XCTFail("A network error must throw")
        } catch {}
    }

    func testGivesUpWhenTheBackOfficeNeverAnswers() async {
        StubProtocol.answer = { _ in .hang }
        let start = Date()

        do {
            _ = try await transport().send(HTTPRequest(method: "HEAD", url: url, timeouts: quickTimeouts), onBytesSent: nil)
            XCTFail("A request without answer must throw")
        } catch {}
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    func testGivesUpOnAnAnswerThatNeverEnds() async {
        StubProtocol.answer = { _ in .trickle }
        // The back office may take long to start answering, not to end.
        let timeouts = HTTPRequest.Timeouts(stalledAfterSeconds: 1, answerSeconds: 30)
        let start = Date()

        do {
            _ = try await transport().send(HTTPRequest(method: "GET", url: url, timeouts: timeouts), onBytesSent: nil)
            XCTFail("An answer that never ends must throw")
        } catch {}
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    private func transport() -> URLSessionTransport {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubProtocol.self]
        return URLSessionTransport(configuration: configuration)
    }
}

/// Answers the requests of the tests without a network.
final class StubProtocol: URLProtocol, @unchecked Sendable {
    enum Answer {
        case respond(status: Int, headers: [String: String], body: Data)
        case fail(Error)
        /// Never answers, as a dead network.
        case hang
        /// Answers, then sends its body a byte at a time, without end.
        case trickle
    }

    nonisolated(unsafe) static var answer: ((URLRequest) -> Answer)?

    private static let trickleInterval = 0.2
    /// Sends the bytes on the thread of the loading, as URLSession expects.
    private var trickle: Timer?

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        switch Self.answer?(request) ?? .hang {
        case let .respond(status, headers, body):
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        case let .fail(error):
            client?.urlProtocol(self, didFailWithError: error)
        case .hang:
            break
        case .trickle:
            let headers = ["Content-Type": "application/json"]
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            let timer = Timer(timeInterval: Self.trickleInterval, repeats: true) { [self] _ in
                client?.urlProtocol(self, didLoad: Data("{".utf8))
            }
            RunLoop.current.add(timer, forMode: .common)
            trickle = timer
        }
    }

    override func stopLoading() {
        trickle?.invalidate()
    }
}
