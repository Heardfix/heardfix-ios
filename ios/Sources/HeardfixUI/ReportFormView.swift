#if canImport(UIKit)
import Heardfix
import HeardfixCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// The report form, in the components of iOS, with the theme tokens of the
/// app when it gave some.
@available(iOS 16, *)
struct ReportFormView: View {
    @ObservedObject var session: FormSession
    let strings: HeardfixStrings
    let theme: HeardfixTheme
    let locale: String
    /// Closes the form, with the message to show when the report left.
    let onClose: (String?) -> Void

    @State private var pickedItems: [PhotosPickerItem] = []
    @State private var result: String?
    @State private var shakeTurnedOff = false
    @FocusState private var focusedField: Field?

    private enum Field { case title, description, email }

    var body: some View {
        NavigationStack {
            Group {
                if let result {
                    ResultView(message: result, strings: strings, theme: theme) { onClose(result) }
                } else {
                    form
                }
            }
            .navigationTitle(strings.form(for: session.kind).formTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // Once sent, the result has its own Close button.
                if result == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        // Icons, as Mail: the title keeps its room in every
                        // language.
                        Button { onClose(nil) } label: { Image(systemName: "xmark") }
                            .accessibilityLabel(strings.close)
                            .accessibilityIdentifier("heardfix.close")
                    }
                    ToolbarItem(placement: .confirmationAction) { sendButton }
                }
            }
        }
        .tint(theme.primary)
        .onAppear { session.start(locale: locale) }
        .sheet(item: $session.editing) { target in
            if let photo = session.photo(of: target) {
                PhotoEditorView(photo: photo, strings: strings.photoEditor, theme: theme) { edited in
                    if let edited { session.replace(target, with: edited) }
                    session.editing = nil
                }
                .themedSheetCorners(theme)
            }
        }
    }

    private var form: some View {
        Form {
            if session.fixedKind == nil { kindSection }
            // Above the fields rather than among them, where it would read as
            // an empty field.
            Section {
                titleField
                descriptionField
            } header: {
                Text(strings.form(for: session.kind).intro)
                    .textCase(nil)
                    .font(theme.font(.subheadline))
                    .foregroundStyle(theme.onSurfaceVariant)
            }
            .themedRows(theme)
            emailSection
            attachmentsSection
            AttachedInformationSection(attached: session.attached, strings: strings, theme: theme)
            if session.isSending {
                Section {
                    ProgressView(value: Double(session.sentPercent ?? 0), total: Self.percent)
                }
                .themedRows(theme)
            }
            if session.trigger == .shake { shakeSection }
        }
        .spacedSections()
        .scrollContentBackground(.hidden)
        .background(theme.background)
        .font(theme.font(.body))
        .foregroundStyle(theme.onSurface)
    }

    private var kindSection: some View {
        Section {
            Picker(strings.form(for: session.kind).formTitle, selection: $session.kind) {
                ForEach(ReportKind.allCases, id: \.self) { kind in
                    Text(strings.form(for: kind).kindLabel).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("heardfix.kind")
        }
        .listRowBackground(Color.clear)
    }

    private var titleField: some View {
        FieldWithError(error: session.showsErrors && !session.isTitleValid ? strings.titleError : nil, theme: theme) {
            LabeledField(label: strings.titleLabel, theme: theme) {
                TextField("", text: $session.title)
                    .accessibilityLabel(strings.titleLabel)
                    .focused($focusedField, equals: .title)
                    .submitLabel(.next)
                    .onSubmit { focusedField = .description }
                    .accessibilityIdentifier("heardfix.title")
            }
        }
    }

    private var descriptionField: some View {
        FieldWithError(error: session.showsErrors && !session.isDescriptionValid ? strings.form(for: session.kind).descriptionError : nil, theme: theme) {
            let label = strings.form(for: session.kind).descriptionLabel
            FieldLabel(text: label, theme: theme)
            TextField("", text: $session.description, axis: .vertical)
                .accessibilityLabel(label)
                .lineLimit(FormLayout.descriptionLines)
                .focused($focusedField, equals: .description)
                .accessibilityIdentifier("heardfix.description")
        }
    }

    @ViewBuilder
    private var emailSection: some View {
        Section {
            if session.providedEmail != nil {
                Toggle(strings.notifyByEmail, isOn: $session.notifiesByEmail)
            } else {
                FieldWithError(error: session.showsErrors && !session.isEmailValid ? strings.emailError : nil, theme: theme) {
                    LabeledField(label: strings.emailLabel, theme: theme) {
                    TextField("", text: $session.email)
                        .accessibilityLabel(strings.emailLabel)
                        // The helper under the section, read on the field.
                        .accessibilityHint(strings.form(for: session.kind).emailHelper)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focusedField, equals: .email)
                        .accessibilityIdentifier("heardfix.email")
                    }
                }
            }
        } footer: {
            Text(strings.form(for: session.kind).emailHelper).foregroundStyle(theme.onSurfaceVariant)
        }
        .themedRows(theme)
    }

    private var attachmentsSection: some View {
        Section {
            if session.screenshot != nil || session.isScreenshotEncoding {
                HStack(spacing: FormLayout.thumbnailSpacing) {
                    Group {
                        if let screenshot = session.screenshot {
                            Thumbnail(photo: screenshot, label: strings.screenshot, theme: theme) { session.open(.screenshot) }
                        } else {
                            ProgressView().frame(width: Thumbnail.side, height: Thumbnail.side).accessibilityLabel(strings.screenshot)
                        }
                    }
                    .accessibilityIdentifier("heardfix.screenshot")
                    Toggle(strings.attachScreenshot, isOn: $session.attachesScreenshot)
                        .disabled(!session.canSwitchScreenshot)
                        .accessibilityHint(session.screenshotHasNoRoom ? strings.screenshotNoRoom : "")
                        .accessibilityIdentifier("heardfix.attachScreenshot")
                }
                .accessibilityElement(children: .contain)
                if session.screenshotHasNoRoom {
                    InfoLine(text: strings.screenshotNoRoom, theme: theme).accessibilityIdentifier("heardfix.screenshotNoRoom")
                }
            }
            if !session.photos.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(Array(session.photos.enumerated()), id: \.offset) { index, photo in
                            Thumbnail(photo: photo, label: strings.photo, theme: theme) { session.open(.photo(index)) }
                                .contextMenu {
                                    Button(strings.removePhoto, role: .destructive) { session.remove(.photo(index)) }
                                        .disabled(session.isSubmitting)
                                }
                        }
                    }
                }
            }
            if session.photosLeftOut > 0 {
                InfoLine(text: strings.photosLeftOut(session.photosLeftOut, session.attachesScreenshot), theme: theme)
                    .accessibilityIdentifier("heardfix.photosLeftOut")
            }
            if session.video != .none {
                VideoRow(state: session.video, strings: strings.video, theme: theme) { session.removeVideo() }
                    // The video leaves with the report.
                    .disabled(session.isSubmitting)
            }
            PhotosPicker(selection: $pickedItems, maxSelectionCount: max(1, session.gallerySelectionLimit), matching: galleryFilter) {
                Label(strings.addFromGallery, systemImage: "photo.on.rectangle")
            }
            .disabled(session.galleryContent == .nothing || session.isSubmitting)
            .accessibilityIdentifier("heardfix.addFromGallery")
            .onChange(of: pickedItems) { items in
                pickedItems = []
                session.importFromGallery { await add(items) }
            }
        } header: {
            VStack(alignment: .leading, spacing: FormLayout.tightSpacing) {
                Text(strings.attachmentsSection).font(theme.font(.headline)).foregroundStyle(theme.onSurface)
                Text(strings.attachmentsLimits).font(theme.font(.footnote)).foregroundStyle(theme.onSurfaceVariant)
            }
            .textCase(nil)
            .padding(.top, FormLayout.sectionGap)
        } footer: {
            Text(strings.video.hint).foregroundStyle(theme.onSurfaceVariant)
        }
        .themedRows(theme)
    }

    private static let percent = 100.0

    private var galleryFilter: PHPickerFilter {
        switch session.galleryContent {
        case .photosAndVideos, .nothing: .any(of: [.images, .videos])
        case .photos: .images
        case .videos: .videos
        }
    }

    /// In the navigation bar, as Mail does: always in sight, whatever the
    /// length of the form.
    private var sendButton: some View {
        Button {
            focusedField = nil
            Task { await send() }
        } label: {
            if session.isSending { ProgressView() } else { Image(systemName: "arrow.up") }
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .disabled(!session.canSend)
        .accessibilityLabel(strings.submit)
        .accessibilityIdentifier("heardfix.submit")
    }

    private var shakeSection: some View {
        Section {
            if shakeTurnedOff {
                Text(strings.shakeTurnedOff).foregroundStyle(theme.onSurfaceVariant)
            } else {
                Button(strings.stopShakeOffer) {
                    session.stopShakeOffer()
                    shakeTurnedOff = true
                }
            }
        }
        .themedRows(theme)
    }

    private func send() async {
        let hadVideo: Bool
        if case .ready = session.video { hadVideo = true } else { hadVideo = false }
        guard let status = await session.submit(locale: locale) else { return }
        result = session.message(for: status, strings: strings, hasVideo: hadVideo)
    }

    /// A video joins the report alone: a second replaces the first.
    private func add(_ items: [PhotosPickerItem]) async {
        for item in items {
            if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                if let movie = try? await item.loadTransferable(type: PickedMovie.self) { session.addVideo(movie.url) }
            } else if let data = try? await item.loadTransferable(type: Data.self), let photo = PhotoImport.attachment(from: data) {
                session.addPhoto(photo)
            }
        }
    }
}

/// The spacing of the form, in points.
enum FormLayout {
    static let descriptionLines = 4 ... 12
    static let tightSpacing: CGFloat = 4
    static let thumbnailSpacing: CGFloat = 12
    /// Between a section and the helper text of the one above.
    static let sectionGap: CGFloat = 16
    static let sectionSpacing: CGFloat = 28
    static let resultSpacing: CGFloat = 24
    static let resultIconSize: CGFloat = 48
}

/// A video of the gallery, copied to the temporary files of the app.
@available(iOS 16, *)
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("heardfix_picked_\(UUID().uuidString).\(received.file.pathExtension)")
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

@available(iOS 16, *)
private extension View {
    /// Each section apart from the helper text of the one above, from iOS 17.
    @ViewBuilder
    func spacedSections() -> some View {
        if #available(iOS 17, *) {
            listSectionSpacing(FormLayout.sectionSpacing)
        } else {
            self
        }
    }
}

/// The name of a field of several lines, always in sight above it (RGAA): a
/// placeholder would go once the user types. VoiceOver reads it on the field.
@available(iOS 16, *)
private struct FieldLabel: View {
    let text: String
    let theme: HeardfixTheme

    var body: some View {
        Text(text).font(theme.font(.footnote)).foregroundStyle(theme.onSurfaceVariant).accessibilityHidden(true)
    }
}

/// A field of one line as in Settings: its name on the left, always in sight
/// (RGAA), what the user types on the right.
@available(iOS 16, *)
private struct LabeledField<Field: View>: View {
    let label: String
    let theme: HeardfixTheme
    @ViewBuilder let field: Field

    var body: some View {
        HStack(spacing: FormLayout.thumbnailSpacing) {
            Text(label).foregroundStyle(theme.onSurface).accessibilityHidden(true)
            field
        }
    }
}

/// Why the form did not do what the user asked, in the row where it shows.
/// VoiceOver says it as soon as it appears.
@available(iOS 16, *)
private struct InfoLine: View {
    let text: String
    let theme: HeardfixTheme

    var body: some View {
        Label(text, systemImage: "info.circle")
            .font(theme.font(.footnote))
            .foregroundStyle(theme.onSurfaceVariant)
            .onAppear { UIAccessibility.post(notification: .announcement, argument: text) }
    }
}

@available(iOS 16, *)
private struct FieldWithError<Content: View>: View {
    let error: String?
    let theme: HeardfixTheme
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: FormLayout.tightSpacing) {
            content
            if let error {
                Text(error).font(theme.font(.footnote)).foregroundStyle(theme.error)
            }
        }
    }
}

@available(iOS 16, *)
private struct Thumbnail: View {
    let photo: EditablePhoto
    let label: String
    let theme: HeardfixTheme
    let onTap: () -> Void

    static let side: CGFloat = 64

    var body: some View {
        Button(action: onTap) {
            Group {
                if let image = UIImage(data: photo.sent.data) {
                    Image(uiImage: image).resizable().scaledToFill()
                } else {
                    Color.gray
                }
            }
            .frame(width: Self.side, height: Self.side)
            .clipShape(RoundedRectangle(cornerRadius: theme.radius))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

@available(iOS 16, *)
private struct VideoRow: View {
    let state: VideoState
    let strings: HeardfixStrings.VideoStrings
    let theme: HeardfixTheme
    let onRemove: () -> Void

    var body: some View {
        switch state {
        case .none:
            EmptyView()
        case let .preparing(percent):
            HStack {
                Text(strings.preparing(percent))
                Spacer()
                Button(strings.remove, role: .destructive, action: onRemove)
            }
        case .ready:
            HStack {
                Label(strings.attached, systemImage: "video")
                Spacer()
                Button(strings.remove, role: .destructive, action: onRemove)
            }
        case let .refused(refusal):
            Text(message(of: refusal)).foregroundStyle(theme.error)
        }
    }

    private func message(of refusal: VideoRefusal) -> String {
        switch refusal {
        case .tooLong: strings.tooLong
        case .tooLarge: strings.tooLarge
        case .unreadable: strings.unreadable
        }
    }
}

/// What the report carries besides what the user typed, shown before it
/// leaves.
@available(iOS 16, *)
struct AttachedInformationSection: View {
    let attached: (context: DeviceContext, diagnostics: Diagnostics)?
    let strings: HeardfixStrings
    let theme: HeardfixTheme

    var body: some View {
        if let attached {
            Section {
                DisclosureGroup(strings.attachedInformation) {
                    Text(strings.attachedInformationHint).foregroundStyle(theme.onSurfaceVariant)
                    ForEach(rows(attached.context), id: \.label) { row in
                        LabeledContent(row.label, value: row.value)
                    }
                    Text(strings.technicalLogSummary(attached.diagnostics.logs.count, attached.diagnostics.errors.count))
                        .foregroundStyle(theme.onSurfaceVariant)
                }
            }
            .themedRows(theme)
            .font(theme.font(.footnote))
        }
    }

    private func rows(_ context: DeviceContext) -> [(label: String, value: String)] {
        let optional: [(String, String?)] = [
            (strings.versionLabel, "\(context.appVersion) (\(context.buildNumber))"),
            (strings.deviceLabel, context.deviceModel),
            (strings.systemLabel, context.osVersion),
            (strings.languageLabel, context.locale),
            (strings.installationIdLabel, context.installationId),
            (strings.batteryLabel, context.batteryPercent.map { "\($0) %" }),
            (strings.freeMemoryLabel, context.freeRamMb.map(String.init)),
            (strings.freeStorageLabel, context.freeDiskMb.map(String.init)),
            (strings.installedLabel, context.installedAt),
            (strings.updatedLabel, context.updatedAt),
        ]
        return optional.compactMap { label, value in value.map { (label, $0) } }
    }
}

/// The message once the report left, in place of the form.
@available(iOS 16, *)
private struct ResultView: View {
    let message: String
    let strings: HeardfixStrings
    let theme: HeardfixTheme
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: FormLayout.resultSpacing) {
            Image(systemName: "checkmark.circle").font(.system(size: FormLayout.resultIconSize)).foregroundStyle(theme.primary)
            Text(message).multilineTextAlignment(.center).font(theme.font(.body)).foregroundStyle(theme.onSurface)
                .accessibilityIdentifier("heardfix.result")
            Button(strings.close, action: onClose)
                .buttonStyle(.borderedProminent)
                .foregroundStyle(theme.onPrimary)
                .buttonBorderShape(.roundedRectangle(radius: theme.radius))
                .accessibilityIdentifier("heardfix.resultClose")
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.background)
    }
}
#endif
