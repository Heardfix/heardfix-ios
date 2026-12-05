#if canImport(UIKit)
import Foundation
@testable import HeardfixCore
@testable import HeardfixUI
import XCTest

@available(iOS 16, *)
@MainActor
final class FormSessionTests: XCTestCase {
    func testRefusesToSendATitleTooShortAndSendsOnceItIsValid() async throws {
        let core = FakeCore()
        let session = FormSession(core: core, fixedKind: nil, trigger: .button, screenshot: nil)
        session.start(locale: "fr-FR")
        session.title = "ab"
        session.description = "No sound."

        let refused = await session.submit(locale: "fr-FR")

        XCTAssertNil(refused)
        XCTAssertTrue(session.showsErrors)
        XCTAssertTrue(core.reports.isEmpty)
        session.title = "  Sound does not start  "
        let status = await session.submit(locale: "fr-FR")
        XCTAssertEqual(status, .sent)
        let report = try XCTUnwrap(core.reports.first)
        XCTAssertEqual(report.kind, .bug)
        XCTAssertEqual(report.trigger, .button)
        XCTAssertEqual(report.payload(sdk: "ios/0.1.0", timeZone: .current)["title"], "Sound does not start")
    }

    func testOffersTheEmailOfTheAppAndSendsItOnlyWhenTheUserAgrees() async throws {
        let core = FakeCore(userEmail: "marie@example.com")
        let session = FormSession(core: core, fixedKind: .feature, trigger: .button, screenshot: nil)
        session.start(locale: "en")
        session.title = "Export my sessions"
        session.description = "To a spreadsheet."

        _ = await session.submit(locale: "en")
        session.notifiesByEmail = false
        _ = await session.submit(locale: "en")

        XCTAssertEqual(session.providedEmail, "marie@example.com")
        XCTAssertEqual(core.reports.map(\.email), ["marie@example.com", nil])
        XCTAssertEqual(core.reports.first?.kind, .feature)
    }

    func testPutsAnEmailTheBackOfficeWouldRefuseInTheFieldToCorrect() async {
        let core = FakeCore(userEmail: "marie@")
        let session = FormSession(core: core, fixedKind: nil, trigger: .button, screenshot: nil)

        session.start(locale: "en")
        session.title = "Title"
        session.description = "Description"
        let status = await session.submit(locale: "en")

        XCTAssertNil(session.providedEmail)
        XCTAssertEqual(session.email, "marie@")
        XCTAssertNil(status, "the field shows why the email is refused")
    }

    func testAttachesTheScreenshotAfterAShakeAndCountsItAmongTheImages() async throws {
        let core = FakeCore()
        let session = FormSession(core: core, fixedKind: .bug, trigger: .shake, screenshot: Data([1]))
        session.start(locale: "en")
        session.title = "Title"
        session.description = "Description"
        let photo = ReportAttachment(data: Data([2]), fileExtension: "jpg")

        session.addPhoto(photo)
        session.addPhoto(photo)
        session.addPhoto(photo)
        _ = await session.submit(locale: "en")

        XCTAssertTrue(session.attachesScreenshot)
        XCTAssertEqual(session.photos.count, Limits.Report.maxImages - 1)
        XCTAssertEqual(core.attachments.first?.map(\.fileExtension), ["png", "jpg", "jpg"])
    }

    func testKeepsTheScreenshotOffAfterAButtonAndBehindItsSwitchOnceRemoved() {
        let session = FormSession(core: FakeCore(), fixedKind: nil, trigger: .button, screenshot: Data([1]))
        XCTAssertFalse(session.attachesScreenshot)

        session.attachesScreenshot = true
        session.remove(.screenshot)

        XCTAssertFalse(session.attachesScreenshot)
        XCTAssertNotNil(session.screenshot)
    }

    func testNeverLetsTheScreenshotMakeAFourthImage() {
        let session = FormSession(core: FakeCore(), fixedKind: nil, trigger: .button, screenshot: Data([1]))
        let photo = ReportAttachment(data: Data([2]), fileExtension: "jpg")
        XCTAssertTrue(session.canSwitchScreenshot)

        session.addPhoto(photo)
        session.addPhoto(photo)
        session.addPhoto(photo)

        XCTAssertFalse(session.canSwitchScreenshot, "3 photos fill the report")
        session.remove(.photo(0))
        session.attachesScreenshot = true
        XCTAssertTrue(session.canSwitchScreenshot, "the user may always turn it off")
    }

    func testOffersTheVideoOnceThePhotosAreFullAndThePhotosOnceAVideoIsThere() throws {
        let session = FormSession(core: FakeCore(), fixedKind: .bug, trigger: .shake, screenshot: Data([1]))
        let photo = ReportAttachment(data: Data([2]), fileExtension: "jpg")
        XCTAssertEqual(session.galleryContent, .photosAndVideos)

        session.addPhoto(photo)
        session.addPhoto(photo)
        XCTAssertEqual(session.galleryContent, .videos, "a screen recording is the point of a shake")

        session.remove(.photo(0))
        session.addVideo(FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov"))
        XCTAssertEqual(session.galleryContent, .photos)
        session.removeVideo()
    }

    func testKeepsSendOffWhileTheVideoIsPrepared() {
        let session = FormSession(core: FakeCore(), fixedKind: nil, trigger: .button, screenshot: nil)
        XCTAssertTrue(session.canSend)

        session.addVideo(FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov"))

        XCTAssertFalse(session.canSend)
        session.removeVideo()
        XCTAssertTrue(session.canSend)
    }

    func testKeepsWhatTheUserTypedWhenTheAppGivesNoEmail() async throws {
        let session = FormSession(core: FakeCore(userEmailDelay: 50_000_000), fixedKind: nil, trigger: .button, screenshot: nil)

        session.start(locale: "en")
        session.email = "marie@example.com"
        for _ in 0 ..< 100 where !session.isEmailKnown {
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertEqual(session.email, "marie@example.com")
    }

    func testDeletesTheFirstVideoWhenTheUserPicksAnother() throws {
        let session = FormSession(core: FakeCore(), fixedKind: nil, trigger: .button, screenshot: nil)
        let first = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
        try Data([1]).write(to: first)
        session.video = .ready(ReportVideo(path: first.path, sizeBytes: 1, durationMilliseconds: 1000))

        session.addVideo(FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov"))

        XCTAssertFalse(FileManager.default.fileExists(atPath: first.path))
        session.removeVideo()
    }

    func testShowsNoSendingWhileTheEmailOfTheAppIsAwaited() async {
        let session = FormSession(core: FakeCore(userEmailDelay: 200_000_000), fixedKind: nil, trigger: .button, screenshot: nil)
        session.start(locale: "en")
        session.title = "ab"
        session.description = "Description"

        async let status = session.submit(locale: "en")
        while !session.isSubmitting { await Task.yield() }
        XCTAssertFalse(session.canSend, "a second touch sends nothing")
        XCTAssertFalse(session.isSending, "no progress while nothing leaves")

        let refusedStatus = await status
        XCTAssertNil(refusedStatus)
        XCTAssertFalse(session.isSending)
    }

    func testShowsTheSendingOnceTheFieldsAreAccepted() async {
        let core = FakeCore()
        let session = FormSession(core: core, fixedKind: nil, trigger: .button, screenshot: nil)
        session.start(locale: "en")
        session.title = "Title"
        session.description = "Description"
        core.onSubmit = { [weak session] in session?.isSending }

        _ = await session.submit(locale: "en")

        XCTAssertEqual(core.readWhenSubmitted, true)
        XCTAssertFalse(session.isSending)
    }

    func testSendsTheReportWholeOnceTheUserClosedTheFormWhileItWaited() async throws {
        let core = FakeCore(userEmail: "marie@example.com", userEmailDelay: 200_000_000)
        let session = FormSession(core: core, fixedKind: nil, trigger: .shake, screenshot: nil)
        session.start(locale: "en")
        session.title = "Title"
        session.description = "Description"
        let video = try readyVideo()
        session.video = .ready(video)
        let photo = ReportAttachment(data: Data([2]), fileExtension: "jpg")
        session.importFromGallery { [weak session] in
            try? await Task.sleep(nanoseconds: 100_000_000)
            session?.addPhoto(photo)
        }

        async let status = session.submit(locale: "en")
        while !session.isSubmitting { await Task.yield() }
        session.close()

        let sentStatus = await status
        XCTAssertEqual(sentStatus, .sent)
        let report = try XCTUnwrap(core.reports.first)
        XCTAssertEqual(report.email, "marie@example.com", "the email of the app still arrives")
        XCTAssertEqual(report.video, video)
        XCTAssertEqual(core.attachments.first, [photo])
        XCTAssertTrue(FileManager.default.fileExists(atPath: video.path), "the queue took the video")
        XCTAssertTrue(core.shake.canPrompt, "the user meant to send it: no pause")
    }

    func testSendsWithoutAVideoStillPreparedOnceTheUserClosedTheForm() async throws {
        let core = FakeCore()
        let session = FormSession(core: core, fixedKind: nil, trigger: .button, screenshot: nil)
        session.start(locale: "en")
        session.title = "Title"
        session.description = "Description"
        session.email = "paul@example.com"
        // A video of the gallery picked right before Send, still compressed.
        session.importFromGallery { [weak session] in
            try? await Task.sleep(nanoseconds: 100_000_000)
            session?.video = .preparing(percent: 0)
        }

        async let status = session.submit(locale: "en")
        while !session.isSubmitting { await Task.yield() }
        session.close()

        let sentStatus = await status
        XCTAssertEqual(sentStatus, .sent)
        XCTAssertNil(core.reports.first?.video)
        XCTAssertEqual(session.video, VideoState.none)
    }

    func testDropsTheVideoOfAReportClosedWhileItWaitedWithFieldsRefused() async throws {
        let core = FakeCore(userEmailDelay: 200_000_000)
        let session = FormSession(core: core, fixedKind: nil, trigger: .button, screenshot: nil)
        session.start(locale: "en")
        session.title = "ab"
        session.description = "Description"
        let video = try readyVideo()
        session.video = .ready(video)

        async let status = session.submit(locale: "en")
        while !session.isSubmitting { await Task.yield() }
        session.close()

        let refusedStatus = await status
        XCTAssertNil(refusedStatus)
        XCTAssertTrue(core.reports.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: video.path), "nobody is left to correct the title")
    }

    private func readyVideo() throws -> ReportVideo {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
        try Data([0]).write(to: file)
        return ReportVideo(path: file.path, sizeBytes: 1, durationMilliseconds: 1000)
    }

    func testSendsWithoutTheEmailOfAnAppThatAnswersLate() async {
        let core = FakeCore(userEmail: "marie@example.com", userEmailDelay: 10_000_000_000, ignoresCancellation: true)
        let session = FormSession(core: core, fixedKind: nil, trigger: .button, screenshot: nil)
        session.start(locale: "en")
        session.title = "Title"
        session.description = "Description"
        session.email = "paul@example.com"
        let start = Date()

        let status = await session.submit(locale: "en")

        XCTAssertEqual(status, .sent)
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        XCTAssertNil(session.providedEmail)
    }

    func testSendsOnceWhenTheUserTouchesSendTwiceWhileTheEmailIsAwaited() async {
        let core = FakeCore(userEmailDelay: 200_000_000)
        let session = FormSession(core: core, fixedKind: nil, trigger: .button, screenshot: nil)
        session.start(locale: "en")
        session.title = "Title"
        session.description = "Description"
        session.email = "paul@example.com"

        async let first = session.submit(locale: "en")
        async let second = session.submit(locale: "en")
        let statuses = await [first, second]

        XCTAssertEqual(statuses.compactMap { $0 }, [.sent])
        XCTAssertEqual(core.reports.count, 1)
        XCTAssertFalse(session.isSubmitting)
    }

    func testSendsAPhotoStillBeingImportedWhenTheUserSends() async throws {
        let core = FakeCore()
        let session = FormSession(core: core, fixedKind: nil, trigger: .button, screenshot: nil)
        session.start(locale: "en")
        session.title = "Title"
        session.description = "Description"
        let photo = ReportAttachment(data: Data([2]), fileExtension: "jpg")

        session.importFromGallery { [weak session] in
            try? await Task.sleep(nanoseconds: 100_000_000)
            session?.addPhoto(photo)
        }
        let status = await session.submit(locale: "en")

        XCTAssertEqual(status, .sent)
        XCTAssertEqual(core.attachments, [[photo]])
    }

    func testSendsTheScreenshotOnceItsPngIsEncoded() async throws {
        let core = FakeCore()
        let png = Data([1])
        let encoding = Task<Data?, Never> {
            try? await Task.sleep(nanoseconds: 100_000_000)
            return png
        }
        let session = FormSession(core: core, fixedKind: .bug, trigger: .shake, encodingScreenshot: encoding)
        session.start(locale: "en")
        session.title = "Title"
        session.description = "Description"
        XCTAssertTrue(session.isScreenshotEncoding, "the form opens before the PNG is ready")

        let status = await session.submit(locale: "en")

        XCTAssertEqual(status, .sent)
        XCTAssertEqual(core.attachments.first?.map(\.data), [png])
        XCTAssertFalse(session.isScreenshotEncoding)
    }

    func testLeavesTheScreenshotOutWhenItsPngFails() async {
        let session = FormSession(core: FakeCore(), fixedKind: .bug, trigger: .shake, encodingScreenshot: Task { nil })
        session.start(locale: "en")
        session.title = "Title"
        session.description = "Description"

        _ = await session.submit(locale: "en")

        XCTAssertNil(session.screenshot)
        XCTAssertFalse(session.attachesScreenshot)
    }

    func testTellsHowManyPhotosOfAPickTheScreenshotLeftOut() async {
        let session = FormSession(core: FakeCore(), fixedKind: .bug, trigger: .shake, screenshot: Data([1]))
        let photo = ReportAttachment(data: Data([2]), fileExtension: "jpg")

        session.importFromGallery { [weak session] in
            for _ in 0 ..< Limits.Report.maxImages { session?.addPhoto(photo) }
        }
        _ = await session.submit(locale: "en")

        XCTAssertEqual(session.photos.count, Limits.Report.maxImages - 1)
        XCTAssertEqual(session.photosLeftOut, 1)
        XCTAssertEqual(
            HeardfixStrings.en.photosLeftOut(session.photosLeftOut, session.attachesScreenshot),
            "1 photo was not added: a report takes 3 photos at most, the screenshot included."
        )
        session.importFromGallery {}
        XCTAssertEqual(session.photosLeftOut, 0, "a new pick starts again")
    }

    func testTellsWhyTheScreenshotCannotBeIncludedBesidesThreePhotos() {
        let session = FormSession(core: FakeCore(), fixedKind: nil, trigger: .button, screenshot: Data([1]))
        let photo = ReportAttachment(data: Data([2]), fileExtension: "jpg")
        for _ in 0 ..< Limits.Report.maxImages - 1 { session.addPhoto(photo) }
        XCTAssertFalse(session.screenshotHasNoRoom)

        session.addPhoto(photo)

        XCTAssertTrue(session.screenshotHasNoRoom)
        XCTAssertFalse(session.canSwitchScreenshot)
        session.remove(.photo(0))
        XCTAssertFalse(session.screenshotHasNoRoom)
    }

    func testOpensNoPhotoWhileTheReportIsSending() async {
        let core = FakeCore()
        let session = FormSession(core: core, fixedKind: nil, trigger: .button, screenshot: Data([1]))
        session.start(locale: "en")
        session.title = "Title"
        session.description = "Description"
        core.onSubmit = { [weak session] in
            session?.open(.screenshot)
            return session?.editing != nil
        }

        _ = await session.submit(locale: "en")
        session.open(.screenshot)

        XCTAssertEqual(core.readWhenSubmitted, false, "no editor opens while the report leaves")
        XCTAssertEqual(session.editing, .screenshot)
    }

    func testPausesShakeToReportWhenAFormAShakeOpenedClosesWithoutSending() {
        let core = FakeCore()
        let session = FormSession(core: core, fixedKind: .bug, trigger: .shake, screenshot: nil)
        core.shake.promptOpened()
        session.start(locale: "en")
        XCTAssertFalse(core.shake.canPrompt)

        session.close()

        XCTAssertFalse(core.shake.canPrompt, "paused 10 minutes")
    }

    func testDeletesAVideoPickedBeforeTheFormClosedAndCopiedAfter() throws {
        let session = FormSession(core: FakeCore(), fixedKind: nil, trigger: .button, screenshot: nil)
        let picked = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        try Data([1]).write(to: picked)

        session.close()
        session.addVideo(picked)

        XCTAssertEqual(session.video, .none)
        XCTAssertFalse(FileManager.default.fileExists(atPath: picked.path))
    }

    func testLeavesTheVideoToTheQueueAndShakeOnWhenTheFormClosesWhileTheReportLeaves() async throws {
        let core = FakeCore()
        let session = FormSession(core: core, fixedKind: .bug, trigger: .shake, screenshot: nil)
        core.shake.promptOpened()
        session.start(locale: "en")
        session.title = "Title"
        session.description = "Description"
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
        try Data([1]).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        session.video = .ready(ReportVideo(path: file.path, sizeBytes: 1, durationMilliseconds: 1000))
        core.onSubmit = { [weak session] in
            session?.removeVideo()
            session?.close()
            return FileManager.default.fileExists(atPath: file.path)
        }

        let status = await session.submit(locale: "en")

        XCTAssertEqual(status, .sent)
        XCTAssertEqual(core.readWhenSubmitted, true, "the queue still finds the video")
        XCTAssertNotNil(core.reports.first?.video)
        XCTAssertTrue(core.shake.canPrompt, "the report was sent: shake to report is not paused")
    }

    func testDeletesTheVideoOnceTheSendingFailedAfterTheFormClosed() async throws {
        let core = FakeCore(failsSubmit: true)
        let session = FormSession(core: core, fixedKind: nil, trigger: .button, screenshot: nil)
        session.start(locale: "en")
        session.title = "Title"
        session.description = "Description"
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
        try Data([1]).write(to: file)
        session.video = .ready(ReportVideo(path: file.path, sizeBytes: 1, durationMilliseconds: 1000))
        core.onSubmit = { [weak session] in
            session?.close()
            return nil
        }

        let status = await session.submit(locale: "en")

        XCTAssertEqual(status, .failed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
    }

    func testTellsTheUserWhatBecameOfTheReport() {
        let session = FormSession(core: FakeCore(), fixedKind: .bug, trigger: .button, screenshot: nil)
        let strings = HeardfixStrings.en

        XCTAssertEqual(session.message(for: .sent, strings: strings, hasVideo: true), "Thank you, your report has been sent. The video finishes sending in the background.")
        XCTAssertEqual(session.message(for: .queued, strings: strings, hasVideo: false), strings.bugForm.queued)
        XCTAssertEqual(session.message(for: .receptionCeiling, strings: strings, hasVideo: false), strings.tooManyReports)
    }

    func testRefusesAFileThatIsNotAVideo() async throws {
        let session = FormSession(core: FakeCore(), fixedKind: nil, trigger: .button, screenshot: nil)
        let notAVideo = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        try Data("text".utf8).write(to: notAVideo)

        session.addVideo(notAVideo)
        for _ in 0 ..< 100 where session.video == .preparing(percent: 0) {
            try await Task.sleep(nanoseconds: 10_000_000)
        }

        XCTAssertEqual(session.video, .refused(.unreadable))
        XCTAssertFalse(FileManager.default.fileExists(atPath: notAVideo.path), "the copy of the picker goes")
    }
}

final class FakeCore: FormCore, @unchecked Sendable {
    let shake = ShakeGate(enabled: true, save: { _ in })
    private let email: String?
    private let userEmailDelay: UInt64
    private let ignoresCancellation: Bool
    private let failsSubmit: Bool
    private(set) var reports: [Report] = []
    private(set) var attachments: [[ReportAttachment]] = []

    init(userEmail: String? = nil, userEmailDelay: UInt64 = 0, ignoresCancellation: Bool = false, failsSubmit: Bool = false) {
        email = userEmail
        self.userEmailDelay = userEmailDelay
        self.ignoresCancellation = ignoresCancellation
        self.failsSubmit = failsSubmit
    }

    func userEmail() async -> String? {
        let delay = userEmailDelay
        if ignoresCancellation {
            await Task.detached { try? await Task.sleep(nanoseconds: delay) }.value
        } else {
            try? await Task.sleep(nanoseconds: delay)
        }
        return email
    }

    func attachedInformation(locale: String) -> (context: DeviceContext, diagnostics: Diagnostics) {
        (DeviceContext(appVersion: "1.0.0", buildNumber: "1", platform: "ios", osVersion: "iOS 18.5", deviceModel: "iPhone 16", locale: locale, installationId: "9c2e4a61-0d3b-4f8e-a7c5-6b1d9e3f2a80"), Diagnostics())
    }

    /// Read when a report is submitted, e.g. what the form shows then.
    var onSubmit: (@MainActor () -> Bool?)?
    private(set) var readWhenSubmitted: Bool?

    func submit(_ report: Report, attachments: [ReportAttachment], onProgress: (@Sendable (Double) -> Void)?) async throws -> SubmissionStatus {
        if let onSubmit { readWhenSubmitted = await onSubmit() }
        if failsSubmit { throw CocoaError(.fileWriteOutOfSpace) }
        reports.append(report)
        self.attachments.append(attachments)
        onProgress?(1)
        return .sent
    }

    func reportInternalError(_ error: Error, context: String) {}
}
#endif
