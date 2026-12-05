#if canImport(UIKit)
import Heardfix
import HeardfixCore
import SwiftUI

/// The photo editor: crop, hide, draw, write and erase, every retouch in
/// pixels of the original, editable again until the report leaves. Its
/// gestures follow those of the editor of the Flutter plugin.
@available(iOS 16, *)
struct PhotoEditorView: View {
    let photo: EditablePhoto
    let strings: HeardfixStrings.PhotoEditorStrings
    let theme: HeardfixTheme
    /// The edited photo, or nil when the user discards the changes.
    let onDone: (EditablePhoto?) -> Void

    @State private var renderer: RetouchRenderer?
    @State private var state: PhotoEditorState?
    @State private var tool: PhotoTool = .draw
    @State private var color = PhotoPalette.colors[0]
    @State private var width: StrokeWidth = .medium
    @State private var gesture: EditorGesture?
    /// Back to false when the drag ends, and when the system cancels it,
    /// which `onEnded` never hears of.
    @GestureState private var isDragging = false
    /// Follows the text size of the user, as the icons do.
    @ScaledMetric(relativeTo: .title3) private var iconBox = Layout.toolIconBox
    @State private var textEntry: TextEntry?
    @FocusState private var isTyping: Bool
    @State private var confirmsDiscard = false
    /// The text whose handle resizes it, and whose color a swatch changes.
    @State private var selectedLabel: Int?
    /// The hidden area whose handles move and resize it.
    @State private var selectedMask: Int?

    /// Distances on screen, in points, turned into pixels of the photo.
    private enum Reach {
        static let eraser: CGFloat = 12
        static let grab: CGFloat = 22
        static let handleGrab: CGFloat = 16
        static let handleOffset: CGFloat = 7
        static let minCrop: CGFloat = 40
        static let tapSlop: CGFloat = 6
        static let minArea: CGFloat = 8
    }

    private enum Layout {
        static let toolbarSpacing: CGFloat = 12
        static let swatchSpacing: CGFloat = 12
        static let swatchSize: CGFloat = 28
        static let chosenSwatchBorder: CGFloat = 2
        static let chosenSwatchGap: CGFloat = 3
        static let widthSampleLength: CGFloat = 22
        static let toolLabelSpacing: CGFloat = 4
        static let toolLabelMinScale = 0.8
        static let toolHeight: CGFloat = 52
        static let toolIconBox: CGFloat = 26
        /// Half the thick corner of a frame, and its shadow.
        static let guidesBleed: CGFloat = 5
        static let toolsPadding: CGFloat = 8
        static let textEntryWidth: CGFloat = 200
        static let textEntryPadding: CGFloat = 4
        static let textEntryCorner: CGFloat = 4
        static let textEntryBorder: CGFloat = 1
        static let textEntryBackgroundOpacity = 0.38
        static let textHintOpacity = 0.6

        static func widthSample(_ width: StrokeWidth) -> CGFloat {
            switch width {
            case .thin: 2
            case .medium: 4
            case .thick: 7
            }
        }
    }

    /// A text is never smaller, in pixels of the photo.
    private static let minTextSize: CGFloat = 8
    /// Inside a small hidden area, its handles leave its middle to move it.
    private static let maskHandleShareOfSide: CGFloat = 4
    private static let textMaxLength = 80
    private static let stageSpace = "heardfix.editor.stage"
    /// The hint of the longest tool, so that the tool bar keeps its height.
    private static let hintLines = 2

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let renderer, let state {
                    stage(renderer, state)
                    toolbar(state)
                }
            }
            // The system background, light or dark, as the editor of Photos.
            .background(Color(uiColor: .systemBackground))
            // The keyboard of a text covers the tools: the photo keeps its
            // size, and the text its place on it.
            .ignoresSafeArea(.keyboard)
            .toolbar { topBar }
            .confirmationDialog(strings.confirmDiscardTitle, isPresented: $confirmsDiscard, titleVisibility: .visible) {
                Button(strings.confirmDiscard, role: .destructive) { onDone(nil) }
                Button(strings.keepEditing, role: .cancel) {}
            }
        }
        .tint(theme.primary)
        .onAppear(perform: load)
        .onChange(of: tool) { _ in
            commitText()
            clearSelection()
        }
    }

    private func load() {
        guard renderer == nil, let loaded = RetouchRenderer(attachment: photo.original) else { return }
        renderer = loaded
        state = PhotoEditorState(photo: loaded.size, retouch: photo.retouch)
    }

    // MARK: The photo

    private func stage(_ renderer: RetouchRenderer, _ state: PhotoEditorState) -> some View {
        // The margin around the photo, the same for every tool, lets the
        // corners of the crop frame be grabbed from outside the photo.
        GeometryReader { geometry in
            let fit = Fit(shown: shownArea(state), in: geometry.size, margin: Reach.grab)
            ZStack(alignment: .topLeading) {
                Image(uiImage: renderer.render(state.retouch, hiding: textEntry?.index.flatMap { label(at: $0, in: state.retouch) }))
                    .resizable()
                    .frame(width: state.photo.width * fit.scale, height: state.photo.height * fit.scale)
                    .offset(x: -fit.shown.minX * fit.scale, y: -fit.shown.minY * fit.scale)
                    .frame(width: fit.size.width, height: fit.size.height, alignment: .topLeading)
                    .clipped()
                    .accessibilityLabel(hint)
                overlay(state, fit: fit)
                if let entry = textEntry { textField(entry, fit: fit) }
            }
            .offset(x: fit.origin.x, y: fit.origin.y)
            .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
            .coordinateSpace(name: Self.stageSpace)
            .contentShape(Rectangle())
            .gesture(drag(fit: fit))
            .onChange(of: isDragging) { dragging in
                if !dragging { dragCancelled() }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("heardfix.editor.photo")
        }
    }

    @ViewBuilder
    private func overlay(_ state: PhotoEditorState, fit: Fit) -> some View {
        // Outside the crop tool, only the crop shows: a guide beyond it would
        // float off the photo. The bleed keeps whole the corners of a frame on
        // its edge.
        let guidesView = EditorGuidesView(guides: guides(state, fit: fit), photoSize: fit.size)
        if tool == .crop {
            guidesView
        } else {
            guidesView.clipShape(Rectangle().inset(by: -Layout.guidesBleed))
        }
        if case let .stroke(points) = gesture {
            Path { path in path.addLines(points.map(fit.onScreen)) }
                .stroke(Color(RetouchRenderer.cgColor(color)), style: StrokeStyle(lineWidth: PhotoEditSizes.stroke(state.photo, width) * fit.scale, lineCap: .round, lineJoin: .round))
        }
    }

    /// The guides of the tool in use, as the Flutter plugin and the Android
    /// SDK show them.
    private func guides(_ state: PhotoEditorState, fit: Fit) -> EditorGuides {
        var guides = EditorGuides()
        let retouch = state.retouch
        if tool == .mask || tool == .erase { guides.masks = retouch.masks.map(fit.onScreen) }
        if case let .mask(_, area) = gesture { guides.masks.append(fit.onScreen(area)) }
        if tool == .mask, let index = selectedMask, retouch.masks.indices.contains(index) {
            guides.maskFrame = fit.onScreen(retouch.masks[index])
        }
        if tool == .text, textEntry == nil, let label = label(at: selectedLabel, in: retouch) {
            let box = RetouchRenderer.box(of: label)
            guides.text = fit.onScreen(box)
            guides.textHandle = fit.onScreen(resizeHandle(of: box, pixel: 1 / fit.scale))
        }
        if tool == .crop { guides.crop = fit.onScreen(retouch.crop) }
        return guides
    }

    /// The text typed in place, on the photo, in the color and size it will
    /// have: touching the photo elsewhere, or Return, adds it.
    private func textField(_ entry: TextEntry, fit: Fit) -> some View {
        let origin = fit.onScreen(entry.at)
        let textColor = Color(RetouchRenderer.cgColor(entry.color))
        let shape = RoundedRectangle(cornerRadius: Layout.textEntryCorner)
        return TextField(
            strings.textEntry,
            text: Binding(get: { textEntry?.text ?? "" }, set: { textEntry?.text = String($0.prefix(Self.textMaxLength)) }),
            prompt: Text(strings.textEntry).foregroundColor(textColor.opacity(Layout.textHintOpacity))
        )
        .font(.system(size: entry.size * fit.scale, weight: .semibold))
        .foregroundStyle(textColor)
        .tint(textColor)
        .focused($isTyping)
        .submitLabel(.done)
        .onSubmit(commitText)
        .padding(Layout.textEntryPadding)
        .frame(width: Layout.textEntryWidth, alignment: .leading)
        .background(Color.black.opacity(Layout.textEntryBackgroundOpacity), in: shape)
        .overlay(shape.stroke(Color.white, lineWidth: Layout.textEntryBorder))
        .offset(x: origin.x - Layout.textEntryPadding, y: origin.y - Layout.textEntryPadding)
        .onAppear { isTyping = true }
        .accessibilityIdentifier("heardfix.editor.textEntry")
    }

    private func drag(fit: Fit) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.stageSpace))
            .updating($isDragging) { _, dragging, _ in dragging = true }
            .onChanged { value in dragChanged(photoPoint(value.location, fit), start: photoPoint(value.startLocation, fit), pixel: 1 / fit.scale) }
            .onEnded { value in dragEnded(photoPoint(value.location, fit), start: photoPoint(value.startLocation, fit), pixel: 1 / fit.scale) }
    }

    /// Only the crop frame is grabbed from the margin: the other tools draw,
    /// hide and write on the photo.
    private func photoPoint(_ location: CGPoint, _ fit: Fit) -> CGPoint {
        let point = fit.inPhoto(location)
        guard tool != .crop else { return point }
        let shown = fit.shown
        return CGPoint(x: min(max(point.x, shown.minX), shown.maxX), y: min(max(point.y, shown.minY), shown.maxY))
    }

    /// The whole photo while cropping, its crop with the other tools: as in
    /// Photos and the Flutter plugin, the user edits what will be sent.
    private func shownArea(_ state: PhotoEditorState) -> CGRect {
        tool == .crop ? state.bounds : state.retouch.crop
    }

    private func dragChanged(_ point: CGPoint, start: CGPoint, pixel: CGFloat) {
        // A touch while a text is typed adds it, and does nothing else.
        if gesture == nil, textEntry != nil {
            commitText()
            gesture = .idle
            return
        }
        guard var state else { return }
        let translation = CGSize(width: point.x - start.x, height: point.y - start.y)
        switch tool {
        case .draw:
            gesture = .stroke((gesture?.strokePoints ?? []) + [point])
        case .mask:
            if gesture == nil { gesture = maskGesture(at: start, retouch: state.retouch, pixel: pixel) }
            if case let .maskFrame(index, handle, before) = gesture {
                state.setLive(state.movingMask(index, handle: handle, from: before, by: translation, minSize: Reach.minArea * pixel))
            } else {
                gesture = .mask(start, areaBetween(start, point, bounds: state.retouch.crop))
            }
        case .crop:
            if gesture == nil, let handle = CropHandle.at(start, crop: state.retouch.crop, grab: Reach.grab * pixel) {
                gesture = .crop(handle, state.retouch)
            }
            if case let .crop(handle, before) = gesture {
                var changed = before
                changed.crop = handle.moved(before.crop, by: translation, bounds: state.bounds, minSize: Reach.minCrop * pixel)
                state.setLive(changed)
            }
        case .text:
            if gesture == nil { gesture = textGesture(at: start, retouch: state.retouch, pixel: pixel) }
            changeText(to: point, start: start, pixel: pixel, state: &state)
        case .erase:
            let joining = gesture == .erase(touched: true)
            let erased = state.erase(at: point, tolerance: Reach.eraser * pixel, joiningLastStep: joining, labelBox: RetouchRenderer.box)
            if erased { clearSelection() }
            gesture = .erase(touched: erased || joining)
        }
        self.state = state
    }

    /// Once `dragEnded` ran, there is no gesture left to cancel.
    private func dragCancelled() {
        guard let cancelled = gesture else { return }
        gesture = nil
        guard var state, let before = cancelled.liveBefore else { return }
        state.cancelLive(from: before)
        self.state = state
    }

    private func dragEnded(_ point: CGPoint, start: CGPoint, pixel: CGFloat) {
        defer { gesture = nil }
        guard var state else { return }
        let isTap = hypot(point.x - start.x, point.y - start.y) <= Reach.tapSlop * pixel
        switch gesture {
        case let .stroke(points):
            let stroke = StrokeMark(color: color, width: PhotoEditSizes.stroke(state.photo, width), points: points)
            state.apply { $0.marks.append(.stroke(stroke)) }
        case let .mask(_, area) where area.width >= Reach.minArea * pixel && area.height >= Reach.minArea * pixel:
            state.apply { $0.masks.append(area) }
            selectedMask = state.retouch.masks.count - 1
        case let .maskFrame(_, _, before), let .crop(_, before), let .resizeLabel(_, before):
            state.commitLive(from: before)
        case let .moveLabel(index, before, wasSelected, moved):
            if moved {
                state.commitLive(from: before)
            } else if wasSelected {
                textEntry = TextEntry(index: index, retouch: state.retouch)
            }
        case .newText where isTap:
            // The first line is centered where the user touched.
            let at = CGPoint(x: point.x, y: point.y - PhotoEditSizes.text(state.photo) / 2)
            textEntry = TextEntry(newAt: at, color: color, size: PhotoEditSizes.text(state.photo))
        default:
            break
        }
        self.state = state
    }

    /// Grabs the handle of the selected text, or a text, or prepares a new
    /// text. A touch that leaves a text selected only lets it go.
    private func textGesture(at start: CGPoint, retouch: Retouch, pixel: CGFloat) -> EditorGesture {
        if let index = selectedLabel, let label = label(at: index, in: retouch) {
            let box = RetouchRenderer.box(of: label)
            let handle = resizeHandle(of: box, pixel: pixel)
            // A short text is smaller than the handle around it: touching the
            // text moves it.
            if hypot(start.x - handle.x, start.y - handle.y) <= Reach.handleGrab * pixel, !box.contains(start) {
                return .resizeLabel(index, retouch)
            }
        }
        let labelBox: (LabelMark) -> CGRect = RetouchRenderer.box
        let touched = retouch.marks.indices.reversed().first { index in
            guard case let .label(label) = retouch.marks[index] else { return false }
            return labelBox(label).insetBy(dx: -Reach.grab * pixel / 2, dy: -Reach.grab * pixel / 2).contains(start)
        }
        if let touched {
            let wasSelected = touched == selectedLabel
            selectedLabel = touched
            return .moveLabel(touched, retouch, wasSelected: wasSelected, moved: false)
        }
        let hadSelection = selectedLabel != nil
        selectedLabel = nil
        return hadSelection ? .idle : .newText
    }

    private func changeText(to point: CGPoint, start: CGPoint, pixel: CGFloat, state: inout PhotoEditorState) {
        switch gesture {
        case let .moveLabel(index, before, wasSelected, moved):
            let isMoving = moved || hypot(point.x - start.x, point.y - start.y) > Reach.tapSlop * pixel
            guard isMoving, var label = label(at: index, in: before) else { return }
            gesture = .moveLabel(index, before, wasSelected: wasSelected, moved: true)
            label.at = CGPoint(x: (label.at.x + point.x - start.x).rounded(), y: (label.at.y + point.y - start.y).rounded())
            var changed = before
            changed.marks[index] = .label(label)
            state.setLive(changed)
        case let .resizeLabel(index, before):
            guard var label = label(at: index, in: before) else { return }
            // The text grows as its handle moves away from where it starts.
            let ratio = hypot(point.x - label.at.x, point.y - label.at.y) / max(1, hypot(start.x - label.at.x, start.y - label.at.y))
            label.size = max(Self.minTextSize, (label.size * ratio).rounded())
            var changed = before
            changed.marks[index] = .label(label)
            state.setLive(changed)
        default:
            break
        }
    }

    /// Grabs a handle of the selected hidden area, or a hidden area to move
    /// it, or starts a new one.
    private func maskGesture(at start: CGPoint, retouch: Retouch, pixel: CGFloat) -> EditorGesture {
        if let index = selectedMask, retouch.masks.indices.contains(index) {
            let mask = retouch.masks[index]
            // Around the area, its handles are as easy to grab as the crop
            // frame's.
            let grab = mask.contains(start) ? min(Reach.grab * pixel, min(mask.width, mask.height) / Self.maskHandleShareOfSide) : Reach.grab * pixel
            if let handle = CropHandle.at(start, crop: mask, grab: grab) { return .maskFrame(index, handle, retouch) }
        }
        if let index = retouch.masks.indices.reversed().first(where: { retouch.masks[$0].contains(start) }) {
            selectedMask = index
            return .maskFrame(index, .frame, retouch)
        }
        selectedMask = nil
        return .mask(start, CGRect(origin: start, size: .zero))
    }

    /// Off the corner of the text, so that it never covers a short one.
    private func resizeHandle(of box: CGRect, pixel: CGFloat) -> CGPoint {
        CGPoint(x: box.maxX + Reach.handleOffset * pixel, y: box.maxY + Reach.handleOffset * pixel)
    }

    private func label(at index: Int?, in retouch: Retouch) -> LabelMark? {
        guard let index, retouch.marks.indices.contains(index), case let .label(label) = retouch.marks[index] else { return nil }
        return label
    }

    private func clearSelection() {
        selectedLabel = nil
        selectedMask = nil
    }

    private func commitText() {
        guard let entry = textEntry, var state else { return }
        textEntry = nil
        isTyping = false
        let text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
        state.apply { retouch in
            if let index = entry.index {
                if text.isEmpty { retouch.marks.remove(at: index) } else if case var .label(label) = retouch.marks[index] {
                    label.text = text
                    retouch.marks[index] = .label(label)
                }
            } else if !text.isEmpty {
                retouch.marks.append(.label(LabelMark(color: entry.color, at: entry.at, size: entry.size, text: text)))
            }
        }
        selectedLabel = entry.index == nil && !text.isEmpty ? state.retouch.marks.count - 1 : (text.isEmpty ? nil : entry.index)
        self.state = state
    }

    /// The selected text takes the color the user picks.
    private func pick(_ swatch: RGBColor) {
        color = swatch
        textEntry?.color = swatch
        guard tool == .text, var state, let index = selectedLabel, var label = label(at: index, in: state.retouch) else { return }
        label.color = swatch
        state.apply { $0.marks[index] = .label(label) }
        self.state = state
    }

    /// The text being typed counts among the changes to confirm.
    private func discard() {
        commitText()
        state?.hasChanged == true ? (confirmsDiscard = true) : onDone(nil)
    }

    private func finish() {
        commitText()
        guard let renderer, let state, state.hasChanged else { return onDone(nil) }
        var edited = photo
        if state.retouch.isUntouched(for: state.photo) {
            edited.sent = photo.original
            edited.retouch = nil
        } else {
            edited.sent = renderer.export(state.retouch)
            edited.retouch = state.retouch
        }
        onDone(edited)
    }

    // MARK: The tools

    /// As in Photos: discard, then undo and redo, on the left; reset and
    /// done on the right.
    @ToolbarContentBuilder
    private var topBar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarLeading) {
            Button { discard() } label: { Image(systemName: "xmark") }
                .accessibilityLabel(strings.discard)
                .accessibilityIdentifier("heardfix.editor.discard")
            Button { change { $0.undo() } } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(state?.canUndo != true)
                .accessibilityLabel(strings.undo)
                .accessibilityIdentifier("heardfix.editor.undo")
            Button { change { $0.redo() } } label: { Image(systemName: "arrow.uturn.forward") }
                .disabled(state?.canRedo != true)
                .accessibilityLabel(strings.redo)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button { change { $0.reset() } } label: { Image(systemName: "arrow.counterclockwise") }
                .disabled(state.map { $0.retouch.isUntouched(for: $0.photo) } ?? true)
                .accessibilityLabel(strings.reset)
        }
        ToolbarItem(placement: .confirmationAction) {
            Button { finish() } label: { Image(systemName: "checkmark") }
                .accessibilityLabel(strings.done)
                .accessibilityIdentifier("heardfix.editor.done")
        }
    }

    /// The options of the tool in use above the tools, as in Photos.
    private func toolbar(_ state: PhotoEditorState) -> some View {
        VStack(spacing: Layout.toolbarSpacing) {
            Text(hint).font(theme.font(.footnote)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .lineLimit(Self.hintLines, reservesSpace: true)
            // Kept in place, hidden, by the tools without them: the photo
            // keeps its size from one tool to the other.
            HStack(spacing: Layout.swatchSpacing) {
                palette
                widths.shownOnly(when: tool == .draw)
            }
            .shownOnly(when: tool == .draw || tool == .text)
            tools
        }
        .padding()
    }

    /// Each tool by its icon and its name, in a capsule, as the tabs of the
    /// editor of Photos.
    private var tools: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(PhotoTool.allCases, id: \.self) { each in
                let isChosen = each == tool
                Button { tool = each } label: {
                    VStack(spacing: Layout.toolLabelSpacing) {
                        // Every icon in the same box: the names share a baseline.
                        Image(systemName: icon(of: each)).font(.title3).frame(height: iconBox)
                        Text(label(of: each)).font(theme.font(.caption2)).lineLimit(1).minimumScaleFactor(Layout.toolLabelMinScale)
                    }
                    .frame(maxWidth: .infinity, minHeight: Layout.toolHeight)
                    .foregroundStyle(isChosen ? AnyShapeStyle(theme.primary) : AnyShapeStyle(.secondary))
                    .fontWeight(isChosen ? .semibold : .regular)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
                .accessibilityIdentifier("heardfix.editor.tool.\(each.rawValue)")
            }
        }
        .padding(.horizontal, Layout.toolsPadding)
        .background(Color(uiColor: .secondarySystemBackground), in: Capsule())
    }

    /// Undo, redo and reset may remove what is selected.
    private func change(_ step: (inout PhotoEditorState) -> Void) {
        commitText()
        guard var state else { return }
        step(&state)
        self.state = state
        clearSelection()
    }

    private var palette: some View {
        ForEach(Array(zip(PhotoPalette.colors, [strings.red, strings.yellow, strings.blue, strings.black])), id: \.1) { swatch, name in
            Circle().fill(Color(RetouchRenderer.cgColor(swatch)))
                .frame(width: Layout.swatchSize, height: Layout.swatchSize)
                // Black stays visible on the dark background.
                .overlay(Circle().stroke(Color(uiColor: .separator)))
                .padding(Layout.chosenSwatchGap)
                .overlay(Circle().stroke(theme.primary, lineWidth: swatch == color ? Layout.chosenSwatchBorder : 0))
                .onTapGesture { pick(swatch) }
                .accessibilityLabel(name)
                .accessibilityAddTraits(swatch == color ? [.isButton, .isSelected] : .isButton)
        }
    }

    /// The three widths, each a line of its own width.
    private var widths: some View {
        HStack(spacing: Layout.swatchSpacing) {
            ForEach([(StrokeWidth.thin, strings.thinLine), (.medium, strings.mediumLine), (.thick, strings.thickLine)], id: \.1) { each, name in
                let isChosen = each == width
                Capsule()
                    .frame(width: Layout.widthSampleLength, height: Layout.widthSample(each))
                    .foregroundStyle(isChosen ? AnyShapeStyle(theme.primary) : AnyShapeStyle(.secondary))
                    .frame(width: Layout.swatchSize, height: Layout.swatchSize)
                    .contentShape(Rectangle())
                    .onTapGesture { width = each }
                    .accessibilityLabel(name)
                    .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
            }
        }
    }

    private var hint: String {
        switch tool {
        case .draw: strings.drawHint
        case .mask: strings.maskHint
        case .crop: strings.cropHint
        case .text: strings.textHint
        case .erase: strings.eraseHint
        }
    }

    private func label(of tool: PhotoTool) -> String {
        switch tool {
        case .draw: strings.draw
        case .mask: strings.mask
        case .crop: strings.crop
        case .text: strings.text
        case .erase: strings.erase
        }
    }

    private func icon(of tool: PhotoTool) -> String {
        switch tool {
        case .draw: "scribble"
        case .mask: "square.grid.3x3.fill"
        case .crop: "crop"
        case .text: "textformat"
        case .erase: "eraser"
        }
    }
}

/// What the finger is doing on the photo. A retouch held by a case is the one
/// the drag began from, to undo the drag as one step.
private enum EditorGesture: Equatable {
    case stroke([CGPoint])
    case mask(CGPoint, CGRect)
    case maskFrame(Int, CropHandle, Retouch)
    case crop(CropHandle, Retouch)
    case moveLabel(Int, Retouch, wasSelected: Bool, moved: Bool)
    case resizeLabel(Int, Retouch)
    case newText
    /// A touch that only lets the selected text go.
    case idle
    case erase(touched: Bool)

    var strokePoints: [CGPoint]? { if case let .stroke(points) = self { points } else { nil } }

    /// The retouch a drag that changes the photo as it goes started from.
    var liveBefore: Retouch? {
        switch self {
        case let .maskFrame(_, _, before), let .crop(_, before), let .moveLabel(_, before, _, _), let .resizeLabel(_, before): before
        case .stroke, .mask, .newText, .idle, .erase: nil
        }
    }
}

/// A text being typed: a new one at `at`, or the one at `index` again, where
/// it stands, in its color and size.
private struct TextEntry {
    let at: CGPoint
    let index: Int?
    var text: String
    /// The swatch picked while typing changes it.
    var color: RGBColor
    let size: CGFloat

    init(newAt at: CGPoint, color: RGBColor, size: CGFloat) {
        self.at = at
        index = nil
        text = ""
        self.color = color
        self.size = size
    }

    /// Nil when there is no text at `index`.
    init?(index: Int, retouch: Retouch) {
        guard retouch.marks.indices.contains(index), case let .label(label) = retouch.marks[index] else { return nil }
        at = label.at
        self.index = index
        text = label.text
        self.color = label.color
        size = label.size
    }
}

@available(iOS 16, *)
private extension View {
    func shownOnly(when isShown: Bool) -> some View {
        opacity(isShown ? 1 : 0).disabled(!isShown).accessibilityHidden(!isShown)
    }
}

/// The photo fitted in the stage: from points on screen to pixels of the
/// photo, and back.
struct Fit {
    /// The part of the photo shown, in its pixels.
    let shown: CGRect
    let scale: CGFloat
    let size: CGSize
    let origin: CGPoint

    /// `margin` stays free on every side of the part shown.
    init(shown: CGRect, in stage: CGSize, margin: CGFloat) {
        self.shown = shown
        let room = CGSize(width: max(1, stage.width - 2 * margin), height: max(1, stage.height - 2 * margin))
        scale = min(room.width / max(1, shown.width), room.height / max(1, shown.height))
        size = CGSize(width: shown.width * scale, height: shown.height * scale)
        origin = CGPoint(x: margin + (room.width - size.width) / 2, y: margin + (room.height - size.height) / 2)
    }

    /// From the stage, its margin included, to pixels of the photo.
    func inPhoto(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - origin.x) / scale + shown.minX, y: (point.y - origin.y) / scale + shown.minY)
    }

    /// From pixels of the photo to points over the part shown.
    func onScreen(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - shown.minX) * scale, y: (point.y - shown.minY) * scale)
    }

    func onScreen(_ rect: CGRect) -> CGRect {
        CGRect(origin: onScreen(rect.origin), size: CGSize(width: rect.width * scale, height: rect.height * scale))
    }
}
#endif
