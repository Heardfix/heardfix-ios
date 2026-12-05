import Foundation
@testable import Heardfix
@testable import HeardfixCore
import XCTest

@MainActor
final class DoneTopicsNoticesTests: XCTestCase {
    private let fixed = DoneTopic(id: 42, kind: .bug, title: "Sound does not start after a call")
    private let built = DoneTopic(id: 43, kind: .feature, title: "Export my sessions")

    func testTellsEachTopicOnceAfterTheQueueLeftAndCountsItToldFirst() async throws {
        let source = FakeDoneTopics(["report-a": [fixed, built], "report-b": [fixed]])
        let notices = DoneTopicsNotices(source: source)
        let shown = Shown()
        notices.present = shown.add
        let flushed = Flag()

        await notices.check { await flushed.set() }
        try await waitUntil { !shown.batches.isEmpty }

        let wasFlushed = await flushed.isSet
        XCTAssertTrue(wasFlushed)
        XCTAssertEqual(shown.batches, [[fixed, built]])
        let told = await source.told
        XCTAssertEqual(told.count, 1)
    }

    func testHoldsTheTopicsBackWhileTheAppPausesThem() async throws {
        let notices = DoneTopicsNotices(source: FakeDoneTopics(["report-a": [fixed]]))
        let shown = Shown()
        notices.present = shown.add
        notices.pause()
        notices.pause()

        await notices.check {}
        notices.resume()
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(shown.batches.isEmpty)
        notices.resume()

        try await waitUntil { !shown.batches.isEmpty }
        XCTAssertEqual(shown.batches, [[fixed]])
    }

    func testKeepsTheTopicsUntoldUntilSomethingCanShowThem() async throws {
        let source = FakeDoneTopics(["report-a": [fixed]])
        let notices = DoneTopicsNotices(source: source)
        let shown = Shown()
        notices.present = shown.add
        notices.canPresent = { false }

        await notices.check {}
        try await Task.sleep(nanoseconds: 50_000_000)
        let toldWhileHidden = await source.told
        XCTAssertTrue(toldWhileHidden.isEmpty, "no window: the app may be in the background")
        notices.canPresent = { true }
        notices.presentPending()

        try await waitUntil { !shown.batches.isEmpty }
        XCTAssertEqual(shown.batches, [[fixed]])
    }

    func testHoldsBackTheTopicsTheAppPausedWhileTheyWereKeptTold() async throws {
        let source = FakeDoneTopics(["report-a": [fixed]])
        let pausing = DoneTopicsNotices(source: source)
        let shown = Shown()
        pausing.present = shown.add
        await source.onMarkTold { await MainActor.run { pausing.pause() } }

        await pausing.check {}
        try await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertTrue(shown.batches.isEmpty)
        pausing.resume()

        try await waitUntil { !shown.batches.isEmpty }
        XCTAssertEqual(shown.batches, [[fixed]])
    }

    func testShowsNothingWhenNoCheckIsDue() async throws {
        let notices = DoneTopicsNotices(source: FakeDoneTopics(nil))
        let shown = Shown()
        notices.present = shown.add

        await notices.check {}
        try await Task.sleep(nanoseconds: 50_000_000)

        XCTAssertTrue(shown.batches.isEmpty)
    }

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0 ..< 100 where !condition() {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertTrue(condition())
    }
}

private actor FakeDoneTopics: DoneTopicsSource {
    private let answer: [String: [DoneTopic]]?
    private var whileMarkingTold: (@Sendable () async -> Void)?
    private(set) var told: [[String: [DoneTopic]]] = []

    init(_ answer: [String: [DoneTopic]]?) { self.answer = answer }

    func onMarkTold(_ action: @escaping @Sendable () async -> Void) { whileMarkingTold = action }

    func checkDoneTopics() async -> [String: [DoneTopic]]? { answer }

    /// Runs the action of `onMarkTold` once.
    func markTold(_ topicsByReport: [String: [DoneTopic]]) async throws {
        let action = whileMarkingTold
        whileMarkingTold = nil
        await action?()
        told.append(topicsByReport)
    }
}

@MainActor
private final class Shown {
    private(set) var batches: [[DoneTopic]] = []

    func add(_ topics: [DoneTopic]) { batches.append(topics) }
}

private actor Flag {
    private(set) var isSet = false

    func set() { isSet = true }
}
