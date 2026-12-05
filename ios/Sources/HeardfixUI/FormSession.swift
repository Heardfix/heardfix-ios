#if canImport(UIKit)
import Foundation
import Heardfix
import HeardfixCore

/// What the form needs of Heardfix, which tests replace.
protocol FormCore: AnyObject, Sendable {
    var shake: ShakeGate { get }
    func userEmail() async -> String?
    func attachedInformation(locale: String) -> (context: DeviceContext, diagnostics: Diagnostics)
    func submit(_ report: Report, attachments: [ReportAttachment], onProgress: (@Sendable (Double) -> Void)?) async throws -> SubmissionStatus
    func reportInternalError(_ error: Error, context: String)
}

extension Heardfix: FormCore {
    func reportInternalError(_ error: Error, context: String) {
        log(.warning, "Heardfix failed \(context): \(type(of: error))")
    }
}

/// A photo of the report: what is sent, and the original with its retouches,
/// to edit them again.
struct EditablePhoto: Equatable {
    var sent: ReportAttachment
    var original: ReportAttachment
    var retouch: Retouch?

    init(_ attachment: ReportAttachment) {
        sent = attachment
        original = attachment
        retouch = nil
    }
}

enum VideoState: Equatable {
    case none
    case preparing(percent: Int)
    case ready(ReportVideo)
    case refused(VideoRefusal)
}

enum VideoRefusal: Equatable {
    case tooLong, tooLarge, unreadable
}

/// What "Add from gallery" may still add.
enum GalleryContent: Equatable {
    case photosAndVideos, photos, videos, nothing
}

/// Which photo the editor shows: the screenshot, or a photo by its place.
enum EditTarget: Equatable, Hashable, Identifiable {
    case screenshot
    case photo(Int)

    var id: String {
        switch self {
        case .screenshot: "screenshot"
        case let .photo(index): "photo-\(index)"
        }
    }
}

/// Everything the user filled in one form, until the form closes.
@available(iOS 16, *)
@MainActor
final class FormSession: ObservableObject {
    let core: FormCore
    /// Nil when the user picks it in the form, a problem first.
    let fixedKind: ReportKind?
    let trigger: ReportTrigger

    @Published var kind: ReportKind
    @Published var title = ""
    @Published var description = ""
    @Published var email = ""
    /// The email the app gave, which replaces the email field: nil until
    /// known, or when it gives none.
    @Published private(set) var providedEmail: String?
    @Published private(set) var isEmailKnown = false
    @Published var notifiesByEmail = true
    /// The screen the user was on, pictured before the form opened: nil while
    /// its PNG is encoded.
    @Published var screenshot: EditablePhoto?
    /// The PNG of the screenshot is still being encoded.
    @Published private(set) var isScreenshotEncoding: Bool
    /// On after a shake, where the screenshot is the point of the report.
    @Published var attachesScreenshot: Bool
    /// The photos of the gallery, the screenshot apart.
    @Published var photos: [EditablePhoto] = []
    /// The photos of the last pick from the gallery beyond the 3 images of a
    /// report: the form tells the user they were left out.
    @Published private(set) var photosLeftOut = 0
    @Published var video: VideoState = .none
    @Published private(set) var attached: (context: DeviceContext, diagnostics: Diagnostics)?
    @Published private(set) var showsErrors = false
    @Published private(set) var isSubmitting = false
    /// Once the fields are accepted, while the report leaves: the form shows
    /// its progress.
    @Published private(set) var isSending = false
    /// The share of the report sent, nil until its size is known.
    @Published private(set) var sentPercent: Int?
    @Published var editing: EditTarget?

    private var emailTask: Task<Void, Never>?
    private var videoTask: Task<Void, Never>?
    private var galleryImports: [Task<Void, Never>] = []
    private var screenshotTask: Task<Void, Never>?
    private var isStarted = false
    private var isSent = false
    private var isClosed = false

    /// How long the form waits for the email of the app before it sends.
    static let providedEmailWait: UInt64 = 2_000_000_000
    private static let percent = 100.0

    /// With the PNG of the screenshot already encoded.
    convenience init(core: FormCore, fixedKind: ReportKind?, trigger: ReportTrigger, screenshot: Data?) {
        self.init(core: core, fixedKind: fixedKind, trigger: trigger, encodingScreenshot: nil)
        self.screenshot = screenshot.map { EditablePhoto(ReportAttachment(data: $0, fileExtension: PhotoImport.pngExtension)) }
        attachesScreenshot = trigger == .shake && screenshot != nil
    }

    /// `encodingScreenshot` gives the PNG of the screen once encoded, nil
    /// without a screenshot.
    init(core: FormCore, fixedKind: ReportKind?, trigger: ReportTrigger, encodingScreenshot: Task<Data?, Never>?) {
        self.core = core
        self.fixedKind = fixedKind
        self.trigger = trigger
        kind = fixedKind ?? .bug
        isScreenshotEncoding = encodingScreenshot != nil
        attachesScreenshot = trigger == .shake && encodingScreenshot != nil
        screenshotTask = encodingScreenshot.map { encoding in
            Task { [weak self] in self?.screenshotEncoded(await encoding.value) }
        }
    }

    private func screenshotEncoded(_ png: Data?) {
        isScreenshotEncoding = false
        guard let png else { return attachesScreenshot = false }
        screenshot = EditablePhoto(ReportAttachment(data: png, fileExtension: PhotoImport.pngExtension))
    }

    /// Once per form: blocks shake to report, reads the email and the attached
    /// information.
    func start(locale: String) {
        guard !isStarted else { return }
        isStarted = true
        core.shake.blockScreen()
        emailTask = Task { await loadProvidedEmail() }
        attached = core.attachedInformation(locale: locale)
    }

    /// An email the back office would refuse goes into the field instead, for
    /// the user to correct.
    private func loadProvidedEmail() async {
        let email = await Self.providedEmail(of: core)
        let trimmed = ReportFormRules.trimmed(email ?? "")
        if !trimmed.isEmpty, ReportFormRules.isValidEmail(trimmed) {
            providedEmail = trimmed
        } else if !trimmed.isEmpty, self.email.isEmpty {
            self.email = trimmed
        }
        isEmailKnown = true
    }

    /// The email of the app, or nil after `providedEmailWait`: unlike a task
    /// group, the race never waits for an app that answers late, or never.
    /// Closing the form ends the wait too.
    private static func providedEmail(of core: FormCore) async -> String? {
        let race = EmailRace()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                race.wait(continuation)
                Task { race.end(await core.userEmail()) }
                Task {
                    try? await Task.sleep(nanoseconds: providedEmailWait)
                    race.end(nil)
                }
            }
        } onCancel: {
            race.end(nil)
        }
    }

    /// The screenshot counts among the images of the report.
    var canAddPhoto: Bool {
        photos.count + (attachesScreenshot ? 1 : 0) < Limits.Report.maxImages
    }

    /// The screenshot is off, and the photos leave it no room.
    var screenshotHasNoRoom: Bool {
        !attachesScreenshot && !canAddPhoto
    }

    /// Turning the screenshot on never makes a fourth image; off is always
    /// allowed.
    var canSwitchScreenshot: Bool {
        !isSubmitting && (attachesScreenshot || canAddPhoto)
    }

    var canAddVideo: Bool {
        switch video {
        case .none, .refused: true
        case .preparing, .ready: false
        }
    }

    var galleryContent: GalleryContent {
        switch (canAddPhoto, canAddVideo) {
        case (true, true): .photosAndVideos
        case (true, false): .photos
        case (false, true): .videos
        case (false, false): .nothing
        }
    }

    /// The photos still allowed, and the video.
    var gallerySelectionLimit: Int {
        let photosLeft = Limits.Report.maxImages - photos.count - (attachesScreenshot ? 1 : 0)
        return max(0, photosLeft) + (canAddVideo ? 1 : 0)
    }

    /// Off while the report leaves, and while its video is prepared.
    var canSend: Bool {
        if case .preparing = video { return false }
        return !isSubmitting
    }

    var isTitleValid: Bool { ReportFormRules.isValidTitle(title) }
    var isDescriptionValid: Bool { ReportFormRules.isValidDescription(description) }
    var isEmailValid: Bool { providedEmail != nil || ReportFormRules.isValidEmail(email) }

    func addPhoto(_ attachment: ReportAttachment) {
        guard canAddPhoto else { return photosLeftOut += 1 }
        photos.append(EditablePhoto(attachment))
    }

    /// The sending waits for it: a photo or a video picked right before Send
    /// leaves with the report, or holds it while the video is prepared.
    func importFromGallery(_ load: @escaping @MainActor () async -> Void) {
        photosLeftOut = 0
        galleryImports.append(Task { await load() })
    }

    /// Not while the report leaves: a retouch made then would not leave with
    /// it.
    func open(_ target: EditTarget) {
        guard !isSubmitting else { return }
        editing = target
    }

    /// `source` is the copy the picker made of a video of the gallery, GPS
    /// position included: it goes once compressed, refused or cancelled.
    /// Cancelling the compression, or closing the form, deletes its file. A
    /// video picked before the form closed, copied after, goes at once.
    func addVideo(_ source: URL) {
        guard !isClosed else {
            try? FileManager.default.removeItem(at: source)
            return
        }
        removeVideo()
        video = .preparing(percent: 0)
        videoTask = Task { [weak self] in await self?.prepare(source) }
    }

    private func prepare(_ source: URL) async {
        defer { try? FileManager.default.removeItem(at: source) }
        guard let seconds = VideoCompressor.duration(of: source) else { return video = .refused(.unreadable) }
        guard seconds <= Double(Limits.Video.maxDurationSeconds) else { return video = .refused(.tooLong) }
        let destination = VideoCompressor.newVideoURL()
        do {
            try await VideoCompressor.compress(source, to: destination) { share in
                Task { @MainActor [weak self] in
                    guard let self, case .preparing = self.video else { return }
                    self.video = .preparing(percent: Int(share * Self.percent))
                }
            }
            // Removed, or the form closed, as the compression ended.
            try Task.checkCancellation()
            video = Self.ready(destination, seconds: seconds)
        } catch is CancellationError {
            try? FileManager.default.removeItem(at: destination)
        } catch {
            core.reportInternalError(error, context: "while compressing the video")
            video = .refused(.unreadable)
        }
    }

    private static func ready(_ file: URL, seconds: Double) -> VideoState {
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int) ?? 0
        guard size <= Limits.Video.maxBytes else {
            try? FileManager.default.removeItem(at: file)
            return .refused(.tooLarge)
        }
        let millisecondsPerSecond = 1000.0
        return .ready(ReportVideo(path: file.path, sizeBytes: size, durationMilliseconds: Int((seconds * millisecondsPerSecond).rounded())))
    }

    /// The fields the back office would accept, and no video still prepared.
    private var canLeave: Bool {
        if case .preparing = video { return false }
        return isTitleValid && isDescriptionValid && isEmailValid
    }

    /// Not while the report leaves: the queue takes the file.
    func removeVideo() {
        guard !isSending else { return }
        videoTask?.cancel()
        if case let .ready(video) = video { try? FileManager.default.removeItem(atPath: video.path) }
        video = .none
    }

    func photo(of target: EditTarget) -> EditablePhoto? {
        switch target {
        case .screenshot: screenshot
        case let .photo(index): photos.indices.contains(index) ? photos[index] : nil
        }
    }

    func replace(_ target: EditTarget, with photo: EditablePhoto) {
        switch target {
        case .screenshot: screenshot = photo
        case let .photo(index): if photos.indices.contains(index) { photos[index] = photo }
        }
    }

    /// The screenshot stays behind its switch, untouched and off.
    func remove(_ target: EditTarget) {
        switch target {
        case .screenshot:
            screenshot = screenshot.map { EditablePhoto($0.original) }
            attachesScreenshot = false
        case let .photo(index):
            if photos.indices.contains(index) { photos.remove(at: index) }
        }
    }

    /// Nil when a field is refused: the form shows why. Never throws: a
    /// failure tells the user the report did not leave.
    func submit(locale: String) async -> SubmissionStatus? {
        // Taken before the first wait: a second touch on Send sends nothing.
        guard !isSubmitting else { return nil }
        isSubmitting = true
        defer { isSubmitting = false }
        // The email of the app may still come, and land in the field when the
        // back office would refuse it: it is checked with the rest.
        // Closing the form meanwhile does not stop the report, as in the
        // Flutter plugin: the user touched Send.
        await emailTask?.value
        await screenshotTask?.value
        for galleryImport in galleryImports { await galleryImport.value }
        showsErrors = true
        // Closed meanwhile, nobody waits for a video still prepared: the
        // report leaves with what is ready, as in the Flutter plugin.
        if isClosed, case .preparing = video { removeVideo() }
        guard canLeave else {
            // Closed meanwhile, nobody is left to correct the fields.
            if isClosed { removeVideo() }
            return nil
        }
        isSending = true
        let status: SubmissionStatus
        do {
            status = try await send(locale: locale)
        } catch {
            core.reportInternalError(error, context: "while sending the form")
            status = .failed
        }
        isSending = false
        // Closed while the report left: the video the queue did not take goes.
        if isClosed { removeVideo() }
        return status
    }

    private func send(locale: String) async throws -> SubmissionStatus {
        let attached = attached ?? core.attachedInformation(locale: locale)
        var readyVideo: ReportVideo?
        if case let .ready(video) = video { readyVideo = video }
        let report = Report(
            id: UUID().uuidString.lowercased(),
            kind: kind,
            title: title,
            description: description,
            email: emailToSend,
            createdAt: Date(),
            trigger: trigger,
            context: attached.context,
            diagnostics: attached.diagnostics,
            video: readyVideo
        )
        let status = try await core.submit(report, attachments: attachments) { share in
            Task { @MainActor [weak self] in self?.sentPercent = Int(share * Self.percent) }
        }
        // The queue took the video file: closing the form no longer deletes it.
        video = .none
        isSent = true
        return status
    }

    private var emailToSend: String? {
        guard let providedEmail else { return email }
        return notifiesByEmail ? providedEmail : nil
    }

    private var attachments: [ReportAttachment] {
        (attachesScreenshot ? [screenshot?.sent].compactMap { $0 } : []) + photos.map(\.sent)
    }

    /// The message the app shows once the form closed.
    func message(for status: SubmissionStatus, strings: HeardfixStrings, hasVideo: Bool) -> String {
        let form = strings.form(for: kind)
        switch status {
        case .sent: return hasVideo ? "\(form.sent) \(strings.video.uploading)" : form.sent
        case .queued: return form.queued
        case .rateLimited: return strings.rateLimited
        case .notAccepted: return strings.notAccepted
        case .failed: return form.failed
        case .receptionCeiling: return strings.tooManyReports
        }
    }

    func stopShakeOffer() {
        core.shake.setEnabled(false)
    }

    /// Once the form closed: a form a shake opened, closed without sending,
    /// pauses shake to report. Closed while the report leaves, the user
    /// meant to send it.
    func close() {
        isClosed = true
        // Touched Send: the report still leaves once what it waits for is
        // there, with the email of the app and a video already prepared.
        if !isSubmitting {
            removeVideo()
            emailTask?.cancel()
        }
        if isStarted { core.shake.unblockScreen() }
        if trigger == .shake {
            if !isSent, !isSubmitting { core.shake.pauseAfterUserDeclined() }
            core.shake.promptClosed()
        }
    }
}

/// The first answer of a race, given once: those after it are dropped.
private final class EmailRace: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<String?, Never>?
    /// Set by the first answer, which may come before the wait.
    private var answer: String??

    func wait(_ continuation: CheckedContinuation<String?, Never>) {
        lock.lock()
        guard let answer else {
            self.continuation = continuation
            return lock.unlock()
        }
        lock.unlock()
        continuation.resume(returning: answer)
    }

    func end(_ email: String?) {
        lock.lock()
        guard answer == nil else { return lock.unlock() }
        answer = .some(email)
        let continuation = continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(returning: email)
    }
}
#endif
