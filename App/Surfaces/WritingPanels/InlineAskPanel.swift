import AppKit
import GlossaCore
import SwiftUI

@MainActor
public final class InlineAskPanelModel: ObservableObject {
    public enum State: Equatable {
        case idle
        case loading
        case loaded(InlineAskSessionOutput)
        case error(String)
    }

    @Published public var query: String = ""
    @Published public var lastSubmittedQuery: String = ""
    @Published public var contextText: String? = nil
    @Published public var state: State = .idle
    @Published public var selectedIndex: Int = 0
    @Published public var modelLabel: String = GlossaConfiguration.defaultModelID
    @Published public var sourceAppName: String?
    @Published public var focusNonce: Int = 0
    @Published public var canInjectIntoTarget: Bool = true
}

@MainActor
public final class InlineAskPanelController {
    private let model = InlineAskPanelModel()
    private var panel: SpotlightPanel?
    private var hostingView: NSHostingView<InlineAskPanelView>?
    nonisolated(unsafe) private var keyMonitor: Any?
    nonisolated(unsafe) private var activeTask: Task<Void, Never>?

    private var targetApp: NSRunningApplication?
    private var baseAppContext: AppContext?
    private var runAskHandler: ((String, AppContext?) async throws -> InlineAskSessionOutput)?
    private var onApplyHandler: ((String, InlineAskSuggestion, InlineAskSessionOutput, Bool, NSRunningApplication?) -> Void)?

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
        runAsk: @escaping @MainActor (String, AppContext?) async throws -> InlineAskSessionOutput,
        onApply: @escaping @MainActor (String, InlineAskSuggestion, InlineAskSessionOutput, Bool, NSRunningApplication?) -> Void
    ) {
        activeTask?.cancel()
        targetApp = capture.targetApplication
        baseAppContext = capture.appContext
        runAskHandler = runAsk
        onApplyHandler = onApply

        model.query = ""
        model.lastSubmittedQuery = ""
        model.contextText = capture.selectedText
        model.state = .idle
        model.selectedIndex = 0
        model.modelLabel = modelID
        model.sourceAppName = capture.appContext.appName
        model.canInjectIntoTarget = canInjectIntoTarget
        model.focusNonce &+= 1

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

    private func submitQuery() {
        let trimmed = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let runAskHandler else { return }

        // If results are already loaded for this exact query, Enter applies the selected suggestion!
        if case .loaded(let output) = model.state, trimmed == model.lastSubmittedQuery, !output.result.suggestions.isEmpty {
            applySelected(insertIntoTargetApp: true)
            return
        }

        activeTask?.cancel()
        model.lastSubmittedQuery = trimmed
        model.state = .loading
        model.selectedIndex = 0
        resizePanel()

        let enrichedContext = AppContext(
            bundleIdentifier: baseAppContext?.bundleIdentifier,
            appName: baseAppContext?.appName,
            selectedText: model.contextText
        )

        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let output = try await runAskHandler(trimmed, enrichedContext)
                guard !Task.isCancelled else { return }
                self.model.state = .loaded(output)
                self.model.selectedIndex = 0
                self.resizePanel()
            } catch {
                guard !Task.isCancelled else { return }
                self.model.state = .error(error.localizedDescription)
                self.resizePanel()
            }
        }
    }

    private func applySelected(insertIntoTargetApp: Bool) {
        guard case .loaded(let output) = model.state else { return }
        let suggestions = output.result.suggestions
        guard !suggestions.isEmpty else { return }
        let idx = max(0, min(model.selectedIndex, suggestions.count - 1))
        let chosen = suggestions[idx]
        let submittedQuery = model.lastSubmittedQuery
        let app = targetApp
        let callback = onApplyHandler
        let shouldInsert = insertIntoTargetApp && model.canInjectIntoTarget
        close(returnFocusToTarget: !shouldInsert)
        callback?(submittedQuery, chosen, output, shouldInsert, app)
    }

    private func presentPanel() {
        let view = InlineAskPanelView(
            model: model,
            onSubmit: { [weak self] in
                self?.submitQuery()
            },
            onSelectAndApply: { [weak self] index, insert in
                self?.model.selectedIndex = index
                self?.applySelected(insertIntoTargetApp: insert)
            },
            onClearContext: { [weak self] in
                self?.model.contextText = nil
                self?.resizePanel()
            },
            onClose: { [weak self] in
                self?.close(returnFocusToTarget: true)
            }
        )

        let wasVisible = panel?.isVisible ?? false
        if panel == nil {
            let newPanel = SpotlightPanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 110))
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
        DispatchQueue.main.async { [weak self] in
            self?.applyResize(initialPlacement: false)
        }
    }

    private func applyResize(initialPlacement: Bool) {
        guard let panel, let hostingView else { return }
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let width: CGFloat = 560
        let height = max(72, min(520, fitting.height))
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

            // Never interfere with active macOS IME composition (e.g. Chinese Pinyin candidate selection)
            if let inputClient = self.panel?.firstResponder as? NSTextInputClient,
               inputClient.hasMarkedText() {
                return event
            }

            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])

            if event.keyCode == 53 && mods.isEmpty { // Escape
                self.close(returnFocusToTarget: true)
                return nil
            }

            guard case .loaded(let output) = self.model.state, !output.result.suggestions.isEmpty else {
                return event
            }

            let count = output.result.suggestions.count
            if mods == .command {
                if event.charactersIgnoringModifiers?.lowercased() == "c" {
                    // If user highlighted text inside the input box, let normal Cmd+C copy it
                    if let textView = self.panel?.firstResponder as? NSTextView,
                       textView.selectedRange().length > 0 {
                        return event
                    }
                    self.applySelected(insertIntoTargetApp: false)
                    return nil
                }
                if event.keyCode == 18 && count >= 1 {
                    self.model.selectedIndex = 0
                    self.applySelected(insertIntoTargetApp: true)
                    return nil
                }
                if event.keyCode == 19 && count >= 2 {
                    self.model.selectedIndex = 1
                    self.applySelected(insertIntoTargetApp: true)
                    return nil
                }
                if event.keyCode == 20 && count >= 3 {
                    self.model.selectedIndex = 2
                    self.applySelected(insertIntoTargetApp: true)
                    return nil
                }
            }

            guard mods.isEmpty else {
                return event
            }

            switch event.keyCode {
            case 126: // Up arrow
                self.model.selectedIndex = max(0, self.model.selectedIndex - 1)
                return nil
            case 125: // Down arrow
                self.model.selectedIndex = min(count - 1, self.model.selectedIndex + 1)
                return nil
            case 36, 76: // Return / Enter (when input isn't focused or query unchanged)
                let trimmed = self.model.query.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed == self.model.lastSubmittedQuery {
                    self.applySelected(insertIntoTargetApp: true)
                    return nil
                }
                return event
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

public struct InlineAskPanelView: View {
    @ObservedObject var model: InlineAskPanelModel
    let onSubmit: () -> Void
    let onSelectAndApply: (Int, Bool) -> Void
    let onClearContext: () -> Void
    let onClose: () -> Void

    @FocusState private var isInputFocused: Bool
    @State private var lastTapIndex: Int?
    @State private var lastTapDate: Date = .distantPast

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Spotlight-style search bar
            HStack(spacing: 10) {
                GlossaBrandMark(size: 20)

                TextField("Describe what you want to say...", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($isInputFocused)
                    .onSubmit {
                        onSubmit()
                    }

                if model.state == .loading {
                    ProgressView().controlSize(.small)
                } else if !model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        onSubmit()
                    } label: {
                        Image(systemName: "return")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            if let context = model.contextText, !context.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "text.quote")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Text(context)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer()
                    Button(action: onClearContext) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .help("Remove surrounding context")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }

            switch model.state {
            case .idle:
                EmptyView()

            case .loading:
                Divider().opacity(0.45)
                HStack(spacing: 8) {
                    Text("Finding idiomatic expressions...")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

            case .error(let message):
                Divider().opacity(0.45)
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
                    .padding(14)

            case .loaded(let output):
                Divider().opacity(0.45)
                if output.result.suggestions.isEmpty {
                    Text("No expressions found. Try rephrasing your Chinese prompt.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(14)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(Array(output.result.suggestions.enumerated()), id: \.offset) { index, item in
                                suggestionRow(index: index, item: item)
                            }
                        }
                        .padding(12)
                    }
                    .frame(maxHeight: 340)

                    Divider().opacity(0.45)

                    HStack {
                        Text(
                            model.canInjectIntoTarget
                                ? "↑↓ Select · ↵ Insert · ⌘1–3 Quick Insert · ⌘C Copy · Esc Close"
                                : "↑↓ Select · ↵ Copy · ⌘1–3 Quick Copy · Esc Close"
                        )
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        Spacer()
                        Button(model.canInjectIntoTarget ? "Insert ↵" : "Copy ↵") {
                            onSelectAndApply(model.selectedIndex, model.canInjectIntoTarget)
                        }
                        .controlSize(.small)
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 9)
                }
            }
        }
        .frame(width: 560)
        .onAppear {
            DispatchQueue.main.async {
                isInputFocused = true
            }
        }
        .onChange(of: model.focusNonce) { _, _ in
            DispatchQueue.main.async {
                isInputFocused = true
            }
        }
    }

    private func suggestionRow(index: Int, item: InlineAskSuggestion) -> some View {
        let isSelected = model.selectedIndex == index
        return Button {
            let now = Date()
            let isDoubleClick = (lastTapIndex == index) && (now.timeIntervalSince(lastTapDate) < 0.35)
            lastTapIndex = index
            lastTapDate = now
            model.selectedIndex = index
            if isDoubleClick {
                onSelectAndApply(index, model.canInjectIntoTarget)
            }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 7) {
                    Text("\(index + 1)")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(isSelected ? Color.white : Color.secondary)
                        .frame(width: 18, height: 18)
                        .background(
                            RoundedRectangle(cornerRadius: 5, style: .continuous)
                                .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.08))
                        )

                    Text(item.expression)
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundStyle(.primary)

                    Spacer()

                    if !item.register.isEmpty {
                        Text(item.register)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.06), in: Capsule())
                    }
                }

                if !item.note.isEmpty {
                    Text(item.note)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .padding(.leading, 25)
                }

                if !item.example.isEmpty {
                    Text("“\(item.example)”")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.leading)
                        .padding(.leading, 25)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(nsColor: .controlBackgroundColor).opacity(isSelected ? 0.96 : 0.6))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.accentColor.opacity(0.65) : Color.primary.opacity(0.08),
                        lineWidth: isSelected ? 1.3 : 0.75
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
