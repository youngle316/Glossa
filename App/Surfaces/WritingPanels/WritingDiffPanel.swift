import AppKit
import GlossaCore
import SwiftUI

public enum WritingDiffOption: Int, CaseIterable, Identifiable {
    case minimal = 0
    case natural = 1

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .minimal: return "Minimal Fix"
        case .natural: return "More Natural"
        }
    }

    public var subtitle: String {
        switch self {
        case .minimal: return "Grammar & collocations only — keeps your voice"
        case .natural: return "Smoother, idiomatic phrasing"
        }
    }
}

@MainActor
public final class WritingDiffPanelModel: ObservableObject {
    public enum State: Equatable {
        case awaitingInput
        case loading(draftPreview: String)
        case loaded(WritingDiffSessionOutput)
        case error(String)
    }

    @Published public var state: State = .awaitingInput
    @Published public var manualDraft: String = ""
    @Published public var selectedOption: WritingDiffOption = .minimal
    @Published public var showInlineDiff: Bool = true
    @Published public var modelLabel: String = GlossaConfiguration.defaultModelID
    @Published public var sourceAppName: String?
    @Published public var canInjectIntoTarget: Bool = true
}

@MainActor
public final class WritingDiffPanelController {
    private let model = WritingDiffPanelModel()
    private var panel: SpotlightPanel?
    private var hostingView: NSHostingView<WritingDiffPanelView>?
    nonisolated(unsafe) private var keyMonitor: Any?
    nonisolated(unsafe) private var activeTask: Task<Void, Never>?

    private var targetApp: NSRunningApplication?
    private var appContext: AppContext?
    private var onApplySelection: ((String, WritingDiffSessionOutput, Bool, NSRunningApplication?) -> Void)?
    private var onRunManualDraft: ((String) -> Void)?

    public init() {}

    deinit {
        activeTask?.cancel()
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    public var isVisible: Bool {
        panel?.isVisible ?? false
    }

    public func open(
        capture: SelectionCapture,
        modelID: String,
        canInjectIntoTarget: Bool,
        runPolish: @escaping @MainActor (String, AppContext?) async throws -> WritingDiffSessionOutput,
        onApply: @escaping @MainActor (String, WritingDiffSessionOutput, Bool, NSRunningApplication?) -> Void
    ) {
        activeTask?.cancel()
        targetApp = capture.targetApplication
        appContext = capture.appContext
        onApplySelection = onApply

        model.modelLabel = modelID
        model.sourceAppName = capture.appContext.appName
        model.selectedOption = .minimal
        model.showInlineDiff = true
        model.canInjectIntoTarget = canInjectIntoTarget

        onRunManualDraft = { [weak self] text in
            guard let self else { return }
            self.startPolish(text: text, runPolish: runPolish)
        }

        if let selected = capture.selectedText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !selected.isEmpty {
            model.manualDraft = selected
            startPolish(text: selected, runPolish: runPolish)
        } else {
            model.manualDraft = ""
            model.state = .awaitingInput
        }

        presentPanel()
    }

    public func close(returnFocusToTarget: Bool = false) {
        activeTask?.cancel()
        activeTask = nil
        removeKeyMonitor()
        panel?.cancelPendingDismiss()
        panel?.orderOut(nil)
        if returnFocusToTarget, let app = targetApp,
           !app.isTerminated,
           app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            NSApp.yieldActivation(to: app)
            app.activate()
        }
    }

    private func startPolish(
        text: String,
        runPolish: @escaping @MainActor (String, AppContext?) async throws -> WritingDiffSessionOutput
    ) {
        activeTask?.cancel()
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        model.state = .loading(draftPreview: trimmed)
        resizePanel()

        let context = appContext
        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let output = try await runPolish(trimmed, context)
                guard !Task.isCancelled else { return }
                self.model.state = .loaded(output)
                self.resizePanel()
            } catch {
                guard !Task.isCancelled else { return }
                self.model.state = .error(error.localizedDescription)
                self.resizePanel()
            }
        }
    }

    private func applyCurrentSelection(replaceInTargetApp: Bool) {
        guard case .loaded(let output) = model.state else { return }
        let chosen = model.selectedOption == .minimal ? output.result.minimalText : output.result.naturalText
        let app = targetApp
        let callback = onApplySelection
        let shouldReplace = replaceInTargetApp && model.canInjectIntoTarget
        close(returnFocusToTarget: !shouldReplace)
        callback?(chosen, output, shouldReplace, app)
    }

    private func presentPanel() {
        let view = WritingDiffPanelView(
            model: model,
            onSubmitManual: { [weak self] in
                guard let self else { return }
                self.onRunManualDraft?(self.model.manualDraft)
            },
            onApply: { [weak self] replaceInTarget in
                self?.applyCurrentSelection(replaceInTargetApp: replaceInTarget)
            },
            onClose: { [weak self] in
                self?.close(returnFocusToTarget: true)
            }
        )

        let wasVisible = panel?.isVisible ?? false
        if panel == nil {
            let newPanel = SpotlightPanel(contentRect: NSRect(x: 0, y: 0, width: 580, height: 340))
            newPanel.onResignKeyDismiss = { [weak self] in
                self?.close(returnFocusToTarget: false)
            }
            hostingView = newPanel.installNativePopoverContent(view)
            panel = newPanel
        } else {
            hostingView?.rootView = view
        }

        resizePanel(initialPlacement: !wasVisible)
        panel?.activateAndShow()
        installKeyMonitor()
    }

    private func resizePanel(initialPlacement: Bool = false) {
        applyResize(initialPlacement: initialPlacement)
        // Re-measure after SwiftUI commits the updated @Published state on the next runloop pass
        DispatchQueue.main.async { [weak self] in
            self?.applyResize(initialPlacement: false)
        }
    }

    private func applyResize(initialPlacement: Bool) {
        guard let panel, let hostingView else { return }
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let width: CGFloat = 580
        let height = max(180, min(580, fitting.height))
        if initialPlacement || !panel.isVisible {
            panel.positionUpperCenter(width: width, height: height)
        } else {
            panel.resizeAnchoringTop(width: width, height: height)
        }
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel?.isKeyWindow == true else { return event }

            // Never interfere with active macOS IME composition (e.g. Chinese Pinyin)
            if let inputClient = self.panel?.firstResponder as? NSTextInputClient,
               inputClient.hasMarkedText() {
                return event
            }

            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])

            if event.keyCode == 53 && mods.isEmpty { // Escape
                self.close(returnFocusToTarget: true)
                return nil
            }

            guard case .loaded = self.model.state else {
                return event
            }

            if mods == .command, event.charactersIgnoringModifiers?.lowercased() == "c" {
                self.applyCurrentSelection(replaceInTargetApp: false)
                return nil
            }

            guard mods.isEmpty else {
                return event
            }

            switch event.keyCode {
            case 126: // Up arrow
                self.model.selectedOption = .minimal
                return nil
            case 125: // Down arrow
                self.model.selectedOption = .natural
                return nil
            case 18: // 1
                self.model.selectedOption = .minimal
                return nil
            case 19: // 2
                self.model.selectedOption = .natural
                return nil
            case 36, 76: // Return / Enter
                self.applyCurrentSelection(replaceInTargetApp: true)
                return nil
            default:
                return event
            }
        }
    }

    private func removeKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }
}

public struct WritingDiffPanelView: View {
    @ObservedObject var model: WritingDiffPanelModel
    let onSubmitManual: () -> Void
    let onApply: (Bool) -> Void
    let onClose: () -> Void

    @State private var lastTapOption: WritingDiffOption?
    @State private var lastTapDate: Date = .distantPast

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Header
            HStack(spacing: 8) {
                GlossaBrandMark(size: 19)
                Text("Writing Polish")
                    .font(.system(size: 13, weight: .semibold))

                if let app = model.sourceAppName, !app.isEmpty {
                    Text("· \(app)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if case .loaded = model.state {
                    Button {
                        model.showInlineDiff.toggle()
                    } label: {
                        Text(model.showInlineDiff ? "Diff On" : "Clean")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                GlossaIconButton(systemName: "xmark", helpText: "Close (Esc)") {
                    onClose()
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().opacity(0.45)

            switch model.state {
            case .awaitingInput:
                VStack(alignment: .leading, spacing: 10) {
                    Text("No text selected — paste or type English text to polish:")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)

                    TextEditor(text: $model.manualDraft)
                        .font(.system(size: 13))
                        .frame(height: 92)
                        .padding(6)
                        .scrollContentBackground(.hidden)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color(nsColor: .controlBackgroundColor))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.75)
                        )

                    HStack {
                        Spacer()
                        Button("Polish") {
                            onSubmitManual()
                        }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(model.manualDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(16)

            case .loading(let preview):
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Polishing...")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    Text(preview)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.tertiary)
                        .lineLimit(3)
                }
                .padding(18)

            case .error(let message):
                VStack(alignment: .leading, spacing: 10) {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.orange)
                    HStack {
                        Spacer()
                        Button("Close") { onClose() }
                    }
                }
                .padding(18)

            case .loaded(let output):
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        optionCard(
                            option: .minimal,
                            number: "1",
                            cleanText: output.result.minimalText,
                            diffSegments: output.minimalDiff
                        )

                        optionCard(
                            option: .natural,
                            number: "2",
                            cleanText: output.result.naturalText,
                            diffSegments: output.naturalDiff
                        )

                        if !output.result.summaryNote.isEmpty {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Image(systemName: "text.bubble")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                Text(output.result.summaryNote)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.top, 2)
                        }

                        if !output.result.corrections.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("NOTES SAVED ON APPLY")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.tertiary)

                                ForEach(Array(output.result.corrections.enumerated()), id: \.offset) { _, item in
                                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                                        Text(item.original)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(.secondary)
                                            .strikethrough(true, color: .secondary.opacity(0.5))
                                        Image(systemName: "arrow.right")
                                            .font(.system(size: 9.5))
                                            .foregroundStyle(.tertiary)
                                        Text(item.improved)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(.primary)
                                        if !item.note.isEmpty {
                                            Text("· \(item.note)")
                                                .font(.system(size: 11))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                }
                            }
                            .padding(11)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                    }
                    .padding(14)
                }
                .frame(maxHeight: 420)

                Divider().opacity(0.45)

                // Footer keyboard legend + buttons
                HStack(spacing: 10) {
                    Text(
                        model.canInjectIntoTarget
                            ? "1–2 / ↑↓ Select · ↵ Replace · ⌘C Copy · Esc Close"
                            : "1–2 / ↑↓ Select · ↵ Copy · Esc Close"
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    Spacer()
                    if model.canInjectIntoTarget {
                        Button("Copy") {
                            onApply(false)
                        }
                        .controlSize(.small)
                    }

                    Button(model.canInjectIntoTarget ? "Replace ↵" : "Copy ↵") {
                        onApply(model.canInjectIntoTarget)
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
        .frame(width: 580)
    }

    private func optionCard(
        option: WritingDiffOption,
        number: String,
        cleanText: String,
        diffSegments: [WordDiffSegment]
    ) -> some View {
        let isSelected = model.selectedOption == option
        return Button {
            let now = Date()
            let isDoubleClick = (lastTapOption == option) && (now.timeIntervalSince(lastTapDate) < 0.35)
            lastTapOption = option
            lastTapDate = now
            model.selectedOption = option
            if isDoubleClick {
                onApply(model.canInjectIntoTarget)
            }
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 7) {
                    Text(number)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(isSelected ? Color.white : Color.secondary)
                        .frame(width: 18, height: 18)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.08))
                        )
                    Text(option.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text(option.subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                }

                if model.showInlineDiff {
                    diffAttributedText(diffSegments)
                        .font(.system(size: 13.5))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(cleanText)
                        .font(.system(size: 13.5))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(isSelected ? 0.96 : 0.65))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.accentColor.opacity(0.65) : Color.primary.opacity(0.08),
                        lineWidth: isSelected ? 1.4 : 0.75
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func diffAttributedText(_ segments: [WordDiffSegment]) -> Text {
        var attributed = AttributedString()
        for (index, segment) in segments.enumerated() {
            switch segment {
            case .unchanged(let str):
                var part = AttributedString(str)
                part.foregroundColor = .primary
                attributed.append(part)
            case .removed(let str):
                var part = AttributedString(str)
                part.foregroundColor = .secondary
                part.strikethroughStyle = .single
                attributed.append(part)
                if index + 1 < segments.count, case .added = segments[index + 1] {
                    attributed.append(AttributedString(" "))
                }
            case .added(let str):
                var part = AttributedString(str)
                part.foregroundColor = .primary
                part.backgroundColor = Color.accentColor.opacity(0.16)
                part.inlinePresentationIntent = .stronglyEmphasized
                attributed.append(part)
            }
        }
        return Text(attributed)
    }
}
